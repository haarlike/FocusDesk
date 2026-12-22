import Foundation

struct Attachment: Identifiable, Codable, Equatable {
  var id = UUID()
  var name: String
}

struct Action: Identifiable, Codable, Equatable {
  var id = UUID()
  var title: String
  var project: UUID?
  var parent: UUID?
  var tags: Set<String> = []
  var flag = false
  var note = ""
  var finished: Date?
  var attachments: [Attachment]?
}

struct Project: Identifiable, Codable, Equatable {
  var id = UUID()
  var name: String
  var parent: UUID?
  var pinned: Bool?
  var symbol: String?
  var color: Int?
  var archived: Bool?
  var folder: String?  // Legacy single-level folder, consumed during migration.
}

enum Selection: Hashable, Codable {
  case project(UUID)
  case tag(String)
  var project: UUID? {
    if case .project(let id) = self { return id }
    return nil
  }
  var tag: String? {
    if case .tag(let name) = self { return name }
    return nil
  }
}

enum Filter: String, CaseIterable, Codable {
  case all = "全部"
  case remaining = "未完成"
  case done = "已完成"
  case flagged = "已标记"
  func matches(_ task: Action) -> Bool {
    switch self {
    case .all: return true
    case .remaining: return task.finished == nil
    case .done: return task.finished != nil
    case .flagged: return task.flag
    }
  }
}

struct Library: Codable, Equatable {
  var actions: [Action] = []
  var projects: [Project] = []
  var tags: [String] = []
  var version: Int?
  var trash: [DeletedTask]?
  var tagColors: [String: Int]?
  var templates: [ProjectTemplate]?

  mutating func migrate() {
    guard version == nil else { return }
    var roots: [String: UUID] = [:]
    for i in projects.indices {
      guard let folder = projects[i].folder, !folder.isEmpty else { continue }
      if roots[folder] == nil {
        let root = Project(name: folder)
        roots[folder] = root.id
        projects.append(root)
      }
      projects[i].parent = roots[folder]
      projects[i].folder = nil
    }
    let ids = Set(projects.map(\.id))
    let other = Project(name: tr("未归类"))
    for i in actions.indices where actions[i].project.map(ids.contains) != true {
      if project(other.id) == nil { projects.append(other) }
      actions[i].project = other.id
    }
    version = 2
  }

  func tasks(_ selection: Selection?, _ filter: Filter) -> [Action] {
    actions.filter { a in
      guard filter.matches(a) else { return false }
      switch selection {
      case .project(let id): return a.project == id
      case .tag(let t): return a.tags.contains(t)
      case nil: return false
      }
    }
  }

  func project(_ id: UUID?) -> Project? { projects.first { $0.id == id } }
  func children(_ parent: UUID?) -> [Project] { projects.filter { $0.parent == parent } }

  func ancestors(_ id: UUID?) -> [UUID] {
    var path: [UUID] = []
    var next = project(id)?.parent
    while let p = next, !path.contains(p) {
      path.append(p)
      next = project(p)?.parent
    }
    return path
  }

  func previous(_ id: UUID) -> UUID? {
    let siblings = children(project(id)?.parent)
    guard let i = siblings.firstIndex(where: { $0.id == id }), i > 0 else { return nil }
    return siblings[i - 1].id
  }

  @discardableResult mutating func move(_ id: UUID, into parent: UUID?, before target: UUID? = nil)
    -> Bool
  {
    guard var item = project(id), parent != id, !ancestors(parent).contains(id),
      parent == nil || project(parent) != nil
    else { return false }
    if let target, target == id || project(target) == nil || project(target)?.parent != parent {
      return false
    }
    projects.removeAll { $0.id == id }
    item.parent = parent
    if parent != nil {
      item.pinned = nil
    } else if let target {
      item.pinned = project(target)?.pinned
    } else {
      item.pinned = nil
    }
    let index = projects.firstIndex { $0.id == target } ?? projects.endIndex
    projects.insert(item, at: index)
    return true
  }

  mutating func outdent(_ id: UUID) {
    guard let parent = project(project(id)?.parent) else { return }
    let next = children(parent.parent).drop(while: { $0.id != parent.id }).dropFirst().first
    move(id, into: parent.parent, before: next?.id)
  }

  mutating func changeTag(_ old: String, to new: String?) {
    if let color = tagColors?.removeValue(forKey: old), let new { tagColors?[new] = color }
    for i in (trash ?? []).indices where trash?[i].task.tags.contains(old) == true {
      trash?[i].task.tags.remove(old)
      if let new { trash?[i].task.tags.insert(new) }
    }
    let position = tags.firstIndex(of: old) ?? tags.endIndex
    tags.removeAll { $0 == old }
    if let new, !tags.contains(new) { tags.insert(new, at: position) }
    for i in actions.indices where actions[i].tags.contains(old) {
      actions[i].tags.remove(old)
      if let new { actions[i].tags.insert(new) }
    }
  }
}

extension Library {
  func path(_ id: UUID) -> String {
    (ancestors(id).reversed() + [id]).compactMap { project($0)?.name }.joined(separator: " / ")
  }
}

struct TaskSection: Identifiable {
  let id: Selection
  let depth: Int
  let tasks: [Action]
  let levels: [UUID: Int]
  let numbers: [UUID: Int]
  let expandable: Set<UUID>
  let hasContents: Bool

  init(
    id: Selection, depth: Int, tasks: [Action], filter: Filter, foldedTasks: Set<UUID>,
    folded: Bool = false, hasFolders: Bool = false
  ) {
    self.id = id
    self.depth = depth
    let children = Dictionary(grouping: tasks, by: \.parent)
    var ordered: [Action] = []
    var levels: [UUID: Int] = [:]
    func visit(_ parent: UUID?, level: Int) {
      for task in children[parent] ?? [] {
        let shown = filter.matches(task) && (id.tag.map(task.tags.contains) ?? true)
        if shown {
          ordered.append(task)
          levels[task.id] = level
        }
        visit(task.id, level: level + (shown ? 1 : 0))
      }
    }
    visit(nil, level: 0)
    self.hasContents = hasFolders || !tasks.isEmpty
    var expandable: Set<UUID> = []
    var visible: [Action] = []
    var hiddenBelow: Int?
    for (index, task) in ordered.enumerated() {
      let level = levels[task.id] ?? 0
      if let hiddenBelow, level > hiddenBelow { continue }
      hiddenBelow = nil
      visible.append(task)
      if index + 1 < ordered.count, (levels[ordered[index + 1].id] ?? 0) > level {
        expandable.insert(task.id)
        if foldedTasks.contains(task.id) { hiddenBelow = level }
      }
    }
    self.expandable = expandable
    self.tasks = folded ? [] : visible
    var counters: [Int] = []
    var numbers: [UUID: Int] = [:]
    for task in self.tasks {
      let level = levels[task.id] ?? 0
      if counters.count > level + 1 { counters.removeSubrange((level + 1)...) }
      if counters.count == level { counters.append(0) }
      counters[level] += 1
      numbers[task.id] = counters[level]
    }
    self.numbers = numbers
    self.levels = levels
  }
}

extension Library {
  func outline(
    _ selection: Selection?, _ filter: Filter, foldedTasks: Set<UUID> = [],
    foldedFolders: Set<UUID> = []
  ) -> [TaskSection] {
    guard let selection else { return [] }
    guard let root = selection.project else {
      return [
        TaskSection(
          id: selection, depth: 0, tasks: actions, filter: filter, foldedTasks: foldedTasks)
      ]
    }
    let groups = Dictionary(grouping: actions, by: \.project)
    let tree = Dictionary(grouping: projects, by: \.parent)
    var result: [TaskSection] = []
    func append(_ id: UUID, _ depth: Int) {
      let folded = depth > 0 && foldedFolders.contains(id)
      result.append(
        TaskSection(
          id: .project(id), depth: depth, tasks: groups[id] ?? [], filter: filter,
          foldedTasks: foldedTasks, folded: folded, hasFolders: tree[id] != nil))
      if folded { return }
      for child in tree[id] ?? [] { append(child.id, depth + 1) }
    }
    append(root, 0)
    return result
  }
}
