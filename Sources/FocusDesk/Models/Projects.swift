import Foundation

struct ProjectTemplate: Codable, Identifiable, Equatable {
  var id = UUID()
  var name: String
  var folders: [Project]
}

extension Library {
  func isEmptyProject(_ id: UUID) -> Bool {
    !projects.contains { $0.parent == id } && !actions.contains { $0.project == id }
  }

  mutating func customize(_ id: UUID, _ change: (inout Project) -> Void) {
    if let i = projects.firstIndex(where: { $0.id == id }) { change(&projects[i]) }
  }

  mutating func saveTemplate(_ id: UUID, name: String) throws {
    let folders = try LibraryIndex(self).active.subset(.project(id)).projects
    if templates == nil { templates = [] }
    templates?.append(ProjectTemplate(name: name, folders: folders))
  }

  mutating func instantiate(_ template: ProjectTemplate, name: String) throws -> UUID {
    let source = Library(projects: template.folders, version: 2)
    _ = try source.checkedFiles()
    guard source.children(nil).count == 1, let root = source.children(nil).first else {
      throw BackupError(tr("模板需要且只能有一个顶层目录"))
    }
    let id = try appendProjectCopy(source, root: root.id, name: name)
    if let i = projects.firstIndex(where: { $0.id == id }) {
      let item = projects.remove(at: i)
      projects.insert(item, at: 0)
    }
    return id
  }

  mutating func copyBranch(_ id: UUID, reset: Bool, structure: Bool = false) throws -> UUID {
    var source = LibraryIndex(self).active
    if structure { source.actions = [] }
    guard let p = source.project(id) else { throw BackupError(tr("未找到目录")) }
    let next = source.children(p.parent).drop(while: { $0.id != id }).dropFirst().first
    let copy = try appendProjectCopy(source, root: id, name: p.name + tr("（副本）"), reset: reset)
    move(copy, into: p.parent, before: next?.id)
    customize(copy) { $0.pinned = p.pinned }
    return copy
  }

  mutating func pasteBranch(
    _ ids: [UUID], moving: Bool, project: UUID, after anchor: UUID?, tag: String?
  ) -> [UUID] {
    let roots = roots(ids)
    guard self.project(project) != nil, !roots.isEmpty,
      anchor == nil || action(anchor)?.project == project,
      !moving
        || anchor.map({ target in roots.allSatisfy { canMoveTask($0, relativeTo: target) } })
          != false
    else { return [] }
    var next = self
    var inserted: [UUID] = []
    var cursor = anchor
    for id in roots {
      guard let newID = moving ? id : next.duplicate(id) else { return [] }
      if let cursor {
        guard next.moveTask(newID, relativeTo: cursor, position: .after) else { return [] }
      } else {
        next.moveTask(newID, toProject: project)
      }
      if let tag, let i = next.actions.firstIndex(where: { $0.id == newID }) {
        next.actions[i].tags.insert(tag)
      }
      inserted.append(newID)
      cursor = newID
    }
    self = next
    return inserted
  }
}
