import Foundation

struct DeletedTask: Codable, Equatable, Identifiable {
  var task: Action
  let removed: Date
  let index: Int
  let children: [UUID]
  var nextSibling: UUID?
  var id: UUID { task.id }
}

struct LibraryIndex {
  let active: Library
  let groups: [UUID?: [Project]]
  let progress: [UUID: (done: Int, total: Int)]
  let archived: [Project]
  let tasks: [UUID: Action]
  let remaining: [UUID: Int]
  let total: [UUID: Int]
  let tags: [String: Int]

  func location(_ task: Action) -> String {
    active.location(task) { tasks[$0] }
  }

  init(_ source: Library) {
    var data = source
    let groups = Dictionary(grouping: source.projects, by: \.parent)
    var hidden = Set<UUID>()
    var archived: [Project] = []
    var remaining: [UUID: Int] = [:]
    var total: [UUID: Int] = [:]
    var tags: [String: Int] = [:]
    func collect(_ parent: UUID?, _ excluded: Bool) {
      for project in groups[parent] ?? [] {
        let hide = excluded || project.archived == true
        if hide { hidden.insert(project.id) }
        if !excluded && hide { archived.append(project) }
        collect(project.id, hide)
      }
    }
    collect(nil, false)
    if !hidden.isEmpty {
      data.projects.removeAll { hidden.contains($0.id) }
      data.actions.removeAll { $0.project.map(hidden.contains) == true }
    }
    for task in data.actions {
      if let owner = task.project {
        total[owner, default: 0] += 1
        if task.finished == nil { remaining[owner, default: 0] += 1 }
      }
      if task.finished == nil { for tag in task.tags { tags[tag, default: 0] += 1 } }
    }
    func sum(_ parent: UUID?) {
      for p in groups[parent] ?? [] where !hidden.contains(p.id) {
        sum(p.id)
        if let parent {
          total[parent, default: 0] += total[p.id] ?? 0
          remaining[parent, default: 0] += remaining[p.id] ?? 0
        }
      }
    }
    sum(nil)
    self.total = total
    self.remaining = remaining
    self.tags = tags
    self.archived = archived
    self.tasks = Dictionary(data.actions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    if data.projects.contains(where: { $0.parent == nil && $0.pinned == true }) {
      let pinned = data.projects.filter { $0.parent == nil && $0.pinned == true }
      data.projects.removeAll { $0.parent == nil && $0.pinned == true }
      data.projects.insert(contentsOf: pinned, at: 0)
    }
    self.groups = Dictionary(grouping: data.projects, by: \.parent)
    var progress: [UUID: (done: Int, total: Int)] = [:]
    for task in data.actions {
      if let p = task.parent {
        progress[p, default: (0, 0)].total += 1
        if task.finished != nil { progress[p, default: (0, 0)].done += 1 }
      }
    }
    self.progress = progress
    self.active = data
  }
}

extension Library {
  var allFiles: [Attachment] {
    (actions + (trash ?? []).map(\.task)).flatMap { $0.attachments ?? [] }
  }

  mutating func archive(_ id: UUID, _ on: Bool) {
    if let index = projects.firstIndex(where: { $0.id == id }) {
      projects[index].archived = on ? true : nil
    }
  }

  mutating func recycle(_ ids: Set<UUID>, at date: Date = Date()) {
    let groups = Dictionary(grouping: actions, by: \.parent)
    var next: [UUID: UUID] = [:]
    for siblings in groups.values {
      var latest: [UUID: UUID] = [:]
      for item in siblings.reversed() {
        if let project = item.project {
          next[item.id] = latest[project]
          latest[project] = item.id
        }
      }
    }
    let entries = actions.enumerated().compactMap { i, item -> DeletedTask? in
      guard ids.contains(item.id) else { return nil }
      return DeletedTask(
        task: item, removed: date, index: i,
        children: (groups[item.id] ?? []).map(\.id), nextSibling: next[item.id])
    }
    guard !entries.isEmpty else { return }
    var remaining: [Action] = []
    func emit(_ group: UUID?, parent: UUID?) {
      for var row in groups[group] ?? [] {
        if ids.contains(row.id) {
          emit(row.id, parent: parent)
        } else {
          row.parent = parent
          remaining.append(row)
          emit(row.id, parent: row.id)
        }
      }
    }
    emit(nil, parent: nil)
    guard remaining.count + entries.count == actions.count else { return }
    trash = entries + (trash ?? [])
    actions = remaining
  }

  mutating func recoverSelection(_ ids: Set<UUID>) {
    // Restore older deletions first. Within a deletion, restore following siblings
    // and children before the rows that refer to them.
    let entries = (trash ?? []).reversed().filter { ids.contains($0.id) }
    var destinations = [UUID: UUID]()
    for entry in entries {
      if let original = entry.task.project, project(original) == nil,
        let destination = destinations[original],
        let index = trash?.firstIndex(where: { $0.id == entry.id })
      {
        trash?[index].task.project = destination
      }
      recover(entry.id)
      if let original = entry.task.project, let restored = action(entry.id)?.project {
        destinations[original] = restored
      }
    }
  }

  mutating func recover(_ id: UUID) {
    guard let entry = trash?.first(where: { $0.id == id }), action(id) == nil else { return }
    var task = entry.task
    if project(task.project) == nil {
      let p = Project(name: tr("已恢复"))
      projects.append(p)
      task.project = p.id
    }
    if action(task.parent)?.project != task.project { task.parent = nil }
    let children = Set(entry.children)
    for i in actions.indices
    where children.contains(actions[i].id) && actions[i].parent == task.parent
      && actions[i].project == task.project
    {
      actions[i].parent = id
    }
    let position = actions.firstIndex {
      $0.id == entry.nextSibling && $0.parent == task.parent && $0.project == task.project
    }
    actions.insert(
      task,
      at: position
        ?? (entry.nextSibling == nil ? actions.endIndex : min(max(0, entry.index), actions.count)))
    trash?.removeAll { $0.id == id }
    for tag in task.tags where !tags.contains(tag) { tags.append(tag) }
  }

  func roots(_ ordered: [UUID]) -> [UUID] {
    let selected = Set(ordered)
    let parents = Dictionary(uniqueKeysWithValues: actions.map { ($0.id, $0.parent) })
    return ordered.filter { id in
      var current = parents[id] ?? nil
      while let parent = current {
        if selected.contains(parent) { return false }
        current = parents[parent] ?? nil
      }
      return parents.keys.contains(id)
    }
  }

  // Attachments are immutable. Copies share their file until the last reference disappears.
  mutating func duplicate(_ id: UUID) -> UUID? {
    guard let task = action(id) else { return nil }
    let groups = Dictionary(grouping: actions, by: \.parent)
    func copy(_ task: Action, parent: UUID?) -> UUID {
      var new = task
      new.id = UUID()
      new.parent = parent
      actions.append(new)
      for child in groups[task.id] ?? [] { _ = copy(child, parent: new.id) }
      return new.id
    }
    let new = copy(task, parent: task.parent)
    moveTask(new, relativeTo: id, position: .after)
    return new
  }

  mutating func moveTogether(_ ordered: [UUID], to target: TaskLanding, copying: Bool) -> [UUID] {
    let roots = roots(ordered)
    guard !roots.isEmpty,
      target.folder || roots.allSatisfy({ canMoveTask($0, relativeTo: target.id) })
    else { return [] }
    var next = self
    let ids = copying ? roots.compactMap { next.duplicate($0) } : roots
    let reverse = target.position == .inside || (!target.folder && target.position == .after)
    for id in reverse ? Array(ids.reversed()) : ids {
      guard target.apply(id, to: &next) else { return [] }
    }
    self = next
    return ids
  }

  func matching(_ query: String, selection: Selection?) -> [Action] {
    let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let scoped = selection == nil ? actions : outline(selection, .all).flatMap(\.tasks)
    return scoped.filter { task in
      phrase.isEmpty || task.searchFields.contains { $0.localizedCaseInsensitiveContains(phrase) }
    }
  }

  func taskMarkdown(_ ids: [UUID]) -> String {
    let groups = Dictionary(grouping: actions, by: \.parent)
    var lines: [String] = []
    func append(_ task: Action, _ pad: String) {
      lines.append(
        pad + (task.finished == nil ? "- [ ] " : "- [x] ")
          + task.title.replacingOccurrences(of: "\n", with: " "))
      if !task.note.isEmpty {
        lines.append(pad + "  " + task.note.replacingOccurrences(of: "\n", with: "\n" + pad + "  "))
      }
      for child in groups[task.id] ?? [] { append(child, pad + "  ") }
    }
    for id in roots(ids) { if let row = action(id) { append(row, "") } }
    return lines.joined(separator: "\n")
  }

  mutating func pasteTasks(_ text: String, template: Action, after anchor: UUID?, split: Bool)
    -> [UUID]
  {
    var stack: [(indent: Int, id: UUID)] = []
    let index = anchor.flatMap { id in actions.firstIndex { $0.id == id } }
    var rows: [Action] = []
    for raw in split ? text.components(separatedBy: .newlines) : [text] {
      var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !title.isEmpty else { continue }
      var task = template
      task.id = UUID()
      let indent = raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) {
        $0 + ($1 == "\t" ? 4 : 1)
      }
      if split {
        title = title.replacingOccurrences(
          of: #"^(?:[-+*]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        if title.hasPrefix("[ ] ") || title.lowercased().hasPrefix("[x] ") {
          if title.lowercased().hasPrefix("[x] ") { task.finished = Date() }
          title = String(title.dropFirst(4)).trimmingCharacters(in: .whitespaces)
        }
      }
      guard !title.isEmpty else { continue }
      while let last = stack.last, last.indent >= indent { stack.removeLast() }
      task.title = title
      if let index {
        task.parent = actions[index].parent
        task.project = actions[index].project
      }
      if let parent = stack.last?.id { task.parent = parent }
      stack.append((indent, task.id))
      rows.append(task)
    }
    actions.insert(contentsOf: rows, at: index.map { $0 + 1 } ?? actions.endIndex)
    return rows.map(\.id)
  }
}

extension Action {
  var searchFields: [String] { [title, note] + tags.sorted() + (attachments ?? []).map(\.name) }
}

extension Library {
  func location(_ task: Action) -> String {
    location(task) { action($0) }
  }
  func location(_ task: Action, lookup: (UUID) -> Action?) -> String {
    var path = [String]()
    var parent = task.parent
    var visited = Set<UUID>()
    while let id = parent, visited.insert(id).inserted, let row = lookup(id) {
      path.append(row.title)
      parent = row.parent
    }
    if let project = task.project { path.append(self.path(project)) }
    return path.reversed().joined(separator: " › ")
  }

}
