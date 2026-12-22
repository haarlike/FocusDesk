import Foundation

enum TaskPosition { case before, inside, after }

extension Library {
  func action(_ id: UUID?) -> Action? { actions.first { $0.id == id } }

  mutating func insertTask(_ task: Action, after anchor: UUID?) {
    guard let anchor, let index = actions.firstIndex(where: { $0.id == anchor }) else {
      actions.append(task)
      return
    }
    var sibling = task
    sibling.project = actions[index].project
    sibling.parent = actions[index].parent
    actions.insert(sibling, at: index + 1)
  }

  func previousTask(_ task: Action, visible: Set<UUID>) -> UUID? {
    actions.prefix { $0.id != task.id }.last {
      $0.project == task.project && $0.parent == task.parent && visible.contains($0.id)
    }?.id
  }

  func canMoveTask(_ id: UUID, relativeTo target: UUID) -> Bool {
    var cursor: UUID? = target
    while let current = cursor {
      if current == id { return false }
      cursor = action(current)?.parent
    }
    return true
  }

  @discardableResult
  mutating func moveTask(_ id: UUID, relativeTo target: UUID, position: TaskPosition) -> Bool {
    guard let destination = action(target), canMoveTask(id, relativeTo: target) else {
      return false
    }
    return relocate(
      id, project: destination.project,
      parent: position == .inside ? target : destination.parent,
      anchor: position == .inside ? nil : target, after: position == .after)
  }

  // Dropping onto a folder or the middle of a task opens the first child slot.
  @discardableResult
  mutating func insertFirst(_ id: UUID, in project: UUID?, under parent: UUID?) -> Bool {
    if let parent {
      guard let task = action(parent), task.project == project, canMoveTask(id, relativeTo: parent)
      else { return false }
    } else if self.project(project) == nil {
      return false
    }
    let first = actions.first { $0.id != id && $0.project == project && $0.parent == parent }
    return relocate(id, project: project, parent: parent, anchor: first?.id, after: false)
  }

  mutating func moveTask(_ id: UUID, toProject projectID: UUID) {
    guard project(projectID) != nil else { return }
    _ = relocate(id, project: projectID, parent: nil, anchor: nil, after: false)
  }

  // Array order determines sibling order. Descendants stay linked by their parent IDs.
  private mutating func relocate(
    _ id: UUID, project: UUID?, parent: UUID?, anchor: UUID?, after: Bool
  ) -> Bool {
    guard let index = actions.firstIndex(where: { $0.id == id }) else { return false }
    var item = actions.remove(at: index)
    if item.project != project {
      let children = Dictionary(grouping: actions.indices, by: { actions[$0].parent })
      var stack = [id]
      while let current = stack.popLast() {
        for i in children[current] ?? [] {
          actions[i].project = project
          stack.append(actions[i].id)
        }
      }
      item.project = project
    }
    item.parent = parent
    if let anchor, let i = actions.firstIndex(where: { $0.id == anchor }) {
      actions.insert(item, at: i + (after ? 1 : 0))
    } else {
      actions.append(item)
    }
    return true
  }

  mutating func removeTask(_ id: UUID) {
    guard let task = action(id) else { return }
    let children = actions.filter { $0.parent == id }
    actions.removeAll { $0.parent == id }
    guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
    actions.replaceSubrange(
      index...index,
      with: children.map {
        var child = $0
        child.parent = task.parent
        return child
      })
  }
}
