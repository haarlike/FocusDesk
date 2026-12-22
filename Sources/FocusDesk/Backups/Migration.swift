import Foundation

struct MigrationData: Codable {
  static let toggles = [
    "showProgress", "showTaskNumbers", "continuous", "appendAtEnd", "hideDividers", "quickLook",
    "quitOnClose", "hideSidebar", "foldDone", "strikeFinished", "guides", "sink",
  ]
  static let numbers = [
    "appearance": 0...2, "theme": 0...9, "taskFont": 10...32, "rowSpace": 0...30,
    "thumbnail": 48...180,
  ]
  var flags: [String: Bool] = [:]
  var values: [String: Int] = [:]
  var dim: Double
  var workspace: WorkspaceState
  var history: [String: [TaskVersion]] = [:]

  init(_ store: Store) throws {
    workspace = store.workspace.load()
    let defaults = UserDefaults.standard
    dim = defaults.object(forKey: "dimFinished") as? Double ?? 1
    for key in Self.toggles { flags[key] = defaults.object(forKey: key) as? Bool }
    for key in Self.numbers.keys { values[key] = defaults.object(forKey: key) as? Int }
    store.history.flush()
    for task in store.data.actions + (store.data.trash ?? []).map(\.task) {
      let versions = try store.history.versions(task.id)
      if !versions.isEmpty { history[task.id.uuidString] = versions }
    }
  }
  func apply(_ store: Store) throws {
    let defaults = UserDefaults.standard
    let folder = store.backups.home.appending(path: "History")
    try store.backups.engine.directory(folder)
    store.history.flush()
    for task in store.data.actions + (store.data.trash ?? []).map(\.task) {
      guard let versions = history[task.id.uuidString] else { continue }
      let file = folder.appending(path: task.id.uuidString + ".json")
      try BackupFormat.checkPath(file, under: store.backups.home)
      let old = try store.history.versions(task.id)
      var seen = Set<UUID>()
      let merged = (versions + old).filter { seen.insert($0.id).inserted }
      try JSONEncoder().encode(Array(merged.prefix(30))).write(to: file, options: .atomic)
    }
    for key in Self.toggles { defaults.set(flags[key], forKey: key) }
    for (key, range) in Self.numbers {
      if let value = values[key], range.contains(value) {
        defaults.set(value, forKey: key)
      } else {
        defaults.removeObject(forKey: key)
      }
    }
    defaults.set(min(1, max(0.1, dim)), forKey: "dimFinished")
    store.workspace.save(workspace, immediately: true)
    store.backups.workspaceToken = UUID()
  }
}

struct TaskDifference: Identifiable {
  let id: UUID
  let title: String
  let change: String
  let current: Action?
  let saved: Action?
  static func compare(_ live: Library, _ backup: Library) -> [Self] {
    let current = Dictionary(live.actions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let ids = Set(backup.actions.map(\.id))
    var rows = backup.actions.map { item -> Self in
      let old = current[item.id]
      return Self(
        id: item.id, title: item.title, change: old == nil ? "新增" : old == item ? "相同" : "修改",
        current: old, saved: item)
    }
    rows += live.actions.filter { !ids.contains($0.id) }.map {
      Self(id: $0.id, title: $0.title, change: "移除", current: $0, saved: nil)
    }
    return rows
  }
}

extension Library {
  mutating func recoverItem(_ saved: Action, file: UUID?, destination: UUID?) throws {
    if let file {
      guard let attachment = saved.attachments?.first(where: { $0.id == file }),
        let index = actions.firstIndex(where: { $0.id == saved.id })
      else { throw BackupError(tr("请先恢复所属任务")) }
      var list = actions[index].attachments ?? []
      if !list.contains(attachment) { list.append(attachment) }
      actions[index].attachments = list
    } else {
      var item = saved
      item.id = UUID()
      item.parent = nil
      item.project = destination
      if project(destination) == nil {
        let p = Project(name: tr("已恢复"))
        projects.insert(p, at: 0)
        item.project = p.id
      }
      tags += item.tags.subtracting(tags).sorted()
      actions.append(item)
    }
    _ = try checkedFiles()
  }
}
