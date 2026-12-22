import SwiftUI

enum OutlineSource {
  case task(Action)
  case directory(Project)

  var id: UUID {
    switch self {
    case .task(let a): a.id
    case .directory(let p): p.id
    }
  }
  var title: String {
    switch self {
    case .task(let a): a.title
    case .directory(let p): p.name
    }
  }
}

struct TaskLanding: Equatable {
  let id: UUID
  let position: TaskPosition
  let folder: Bool
  let slot: CGRect
  let hint: String
  var movingDirectory = false
  static let height: CGFloat = 36

  @discardableResult
  func apply(_ source: UUID, to library: inout Library) -> Bool {
    if movingDirectory {
      guard folder, let target = library.project(id), source != id else { return false }
      switch position {
      case .inside:
        return library.move(
          source, into: id, before: library.children(id).first { $0.id != source }?.id)
      case .before:
        return library.move(source, into: target.parent, before: id)
      case .after:
        let next = library.children(target.parent).drop(while: { $0.id != id }).dropFirst().first {
          $0.id != source
        }
        return library.move(source, into: target.parent, before: next?.id)
      }
    }
    if folder {
      if position == .after {
        guard library.project(id) != nil, library.action(source) != nil else { return false }
        library.moveTask(source, toProject: id)
        return true
      }
      return library.insertFirst(source, in: id, under: nil)
    }
    if position == .inside {
      return library.insertFirst(source, in: library.action(id)?.project, under: id)
    }
    return library.moveTask(source, relativeTo: id, position: position)
  }
}

@Observable final class TaskDrag {
  var side: Selection?
  var copying = false
  @ObservationIgnored var cancelled = false
  @ObservationIgnored var origin = CGPoint.zero
  @ObservationIgnored var destinations: [Selection: CGRect] = [:]
  var hoverID: UUID? { side?.project ?? (landing?.position == .inside ? landing?.id : nil) }
  var source: OutlineSource?
  var point = CGPoint.zero
  var landing: TaskLanding?
  var bounds = CGRect.zero
  private var excluded: Set<UUID> = []
  private var tasks: [UUID: Action] = [:]

  func track(
    _ task: Action, location: CGPoint, library: Library, frames: [UUID: CGRect],
    folders: [UUID: CGRect] = [:], root: UUID? = nil, addFrame: CGRect = .zero
  ) {
    if source?.id != task.id {
      source = .task(task)
      tasks = Dictionary(uniqueKeysWithValues: library.actions.map { ($0.id, $0) })
      let children = Dictionary(grouping: library.actions, by: \.parent)
      excluded = [task.id]
      var stack = [task.id]
      while let current = stack.popLast() {
        for child in children[current] ?? [] where excluded.insert(child.id).inserted {
          stack.append(child.id)
        }
      }
    }
    point = location
    let next: TaskLanding?
    if let root, let project = library.project(root), bounds.contains(location),
      !addFrame.isEmpty, location.y >= addFrame.minY, location.y <= addFrame.maxY
    {
      next = TaskLanding(
        id: root, position: .after, folder: true,
        slot: CGRect(
          x: addFrame.minX, y: addFrame.minY, width: max(0, bounds.width - 28),
          height: TaskLanding.height),
        hint: tr("移至「{0}」末尾", "\(project.name)"))
    } else {
      next = destination(location, library: library, frames: frames, folders: folders)
    }
    if landing != next { landing = next }
  }

  func trackDirectory(
    _ project: Project, location: CGPoint, library: Library,
    frames: [UUID: CGRect], folders: [UUID: CGRect], root: UUID?
  ) {
    if source?.id != project.id { source = .directory(project) }
    point = location
    let next = directoryDestination(
      project.id, at: location, library: library,
      frames: frames, folders: folders, root: root)
    if landing != next { landing = next }
  }

  private func directoryDestination(
    _ source: UUID, at p: CGPoint, library: Library,
    frames: [UUID: CGRect], folders: [UUID: CGRect], root: UUID?
  ) -> TaskLanding? {
    guard bounds.contains(p),
      let (id, frame) = folders.first(where: { p.y >= $0.value.minY - 5 && p.y < $0.value.maxY + 5 }
      ),
      id != source, !library.ancestors(id).contains(source), let target = library.project(id)
    else { return nil }
    let position: TaskPosition =
      id == root
      ? .inside : p.y < frame.minY + 12 ? .before : p.y >= frame.maxY - 12 ? .after : .inside
    let x = frame.minX + (position == .inside && id != root ? OutlineIndent.step : 0)
    var y = frame.minY
    let hint: String
    switch position {
    case .before: hint = tr("排在「{0}」之前", "\(target.name)")
    case .inside, .after:
      // A section lists its tasks before any subdirectories.
      var branch: Set<UUID> = [id]
      y = frame.maxY
      if position == .after {
        for (child, rect) in folders where library.ancestors(child).contains(id) {
          branch.insert(child)
          y = max(y, rect.maxY)
        }
      }
      for task in library.actions {
        if let owner = task.project, branch.contains(owner), let rect = frames[task.id] {
          y = max(y, rect.maxY)
        }
      }
      // The root footer inserts a directory before the first directory header.
      if id == root {
        y = folders.filter { $0.key != root }.values.map(\.minY).min() ?? frame.minY
      }
      hint =
        position == .inside ? tr("移入「{0}」", "\(target.name)") : tr("排在「{0}」之后", "\(target.name)")
    }
    return TaskLanding(
      id: id, position: position, folder: true,
      slot: CGRect(x: x, y: y, width: max(0, bounds.maxX - 14 - x), height: TaskLanding.height),
      hint: hint, movingDirectory: true)
  }

  private func destination(
    _ p: CGPoint, library: Library, frames: [UUID: CGRect], folders: [UUID: CGRect]
  ) -> TaskLanding? {
    guard bounds.contains(p) else { return nil }
    if let (id, frame) = folders.first(where: { p.y >= $0.value.minY - 4 && p.y < $0.value.maxY }),
      let folder = library.project(id)
    {
      return TaskLanding(
        id: id, position: .inside, folder: true,
        slot: CGRect(
          x: frame.minX + OutlineIndent.step, y: frame.maxY,
          width: max(0, frame.width - OutlineIndent.step),
          height: TaskLanding.height),
        hint: tr("移入「{0}」", "\(folder.name)"))
    }
    // Give the divider a full-width hit band, even to the left of the title.
    // Resolve equal distances towards the following row regardless of dictionary order.
    let rows = frames.filter { tasks[$0.key] != nil }
    guard
      let (id, frame) = rows.min(by: {
        let a = max($0.value.minY - p.y, p.y - $0.value.maxY)
        let b = max($1.value.minY - p.y, p.y - $1.value.maxY)
        return a == b ? $0.value.minY > $1.value.minY : a < b
      }), let target = tasks[id], p.y >= frame.minY - 9, p.y <= frame.maxY + 22
    else { return nil }
    if let (next, rect) = rows.first(where: {
      abs($0.value.minY - p.y) <= 9 && !excluded.contains($0.key)
    }), let following = tasks[next],
      rows.values.contains(where: {
        abs($0.maxY - rect.minY) < 3 && $0.minX == rect.minX
      })
    {
      return TaskLanding(
        id: next, position: .before, folder: false,
        slot: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: TaskLanding.height),
        hint: tr("排在「{0}」之前", "\(following.title)"))
    }
    guard !excluded.contains(id) else { return nil }
    let edge = min(21, frame.height * 0.35)
    let position: TaskPosition =
      p.y < frame.minY + edge ? .before : p.y >= frame.maxY - edge ? .after : .inside
    var x = frame.minX
    var y = frame.minY
    let hint: String
    switch position {
    case .before: hint = tr("排在「{0}」之前", "\(target.title)")
    case .inside:
      x += OutlineIndent.step
      y = frame.maxY
      hint = tr("成为「{0}」的子任务", "\(target.title)")
    case .after:
      y = frame.maxY
      // A sibling follows the complete visible branch, including its descendants.
      for (other, row) in frames where row.minY > frame.minY {
        var cursor = tasks[other]?.parent
        while let ancestor = cursor {
          if ancestor == id {
            y = max(y, row.maxY)
            break
          }
          cursor = tasks[ancestor]?.parent
        }
      }
      hint = tr("排在「{0}」之后", "\(target.title)")
    }
    return TaskLanding(
      id: id, position: position, folder: false,
      slot: CGRect(x: x, y: y, width: max(0, frame.maxX - x), height: TaskLanding.height),
      hint: hint)
  }

  func reset() {
    side = nil
    copying = false
    source = nil
    landing = nil
    excluded = []
    tasks = [:]
  }
}

struct FolderFrames: PreferenceKey {
  static let defaultValue: [UUID: CGRect] = [:]
  static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}

// Only shift the painted content. Geometry preferences outside this modifier remain stationary.
struct InsertionSpace: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduced
  let drag: TaskDrag
  let id: UUID?
  let frame: CGRect?
  func body(content: Content) -> some View {
    let shift = (frame?.midY ?? -.infinity) > (drag.landing?.slot.minY ?? .infinity)
    content.opacity(id != nil && drag.source?.id == id ? 0.32 : 1)
      .offset(y: shift ? TaskLanding.height : 0)
      .animation(reduced ? nil : .snappy(duration: 0.16, extraBounce: 0), value: shift)
  }
}

struct TaskDragOverlay: View {
  let drag: TaskDrag
  var body: some View {
    GeometryReader { geo in
      let bounds = geo.frame(in: .named("taskOutline"))
      ZStack(alignment: .topLeading) {
        Color.clear
        if let task = drag.source {
          if let target = drag.landing {
            let slot = target.slot.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            HStack(spacing: 9) {
              if drag.copying { Image(systemName: "plus.circle.fill") }
              Image(
                systemName: target.position == .inside ? "arrow.turn.down.right" : "arrow.right")
              Text(task.title).lineLimit(1).font(.system(size: 13, weight: .semibold))
              Spacer(minLength: 6)
              Text(target.hint).lineLimit(1).truncationMode(.middle).font(.caption)
            }
            .foregroundStyle(Color.accentColor).padding(.horizontal, 12)
            .frame(width: slot.width, height: slot.height - 3)
            .background(.background, in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.08)) }
            .overlay {
              RoundedRectangle(cornerRadius: 7).stroke(
                Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            }
            .position(x: slot.midX, y: slot.midY)
          }
          Label(
            (drag.copying ? tr("复制 · ") : "") + task.title,
            systemImage: drag.landing == nil ? "line.3.horizontal" : "arrow.down.to.line"
          )
          .font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
          .padding(.horizontal, 11).padding(.vertical, 7)
          .background(.regularMaterial, in: Capsule())
          .overlay { Capsule().stroke(Color.accentColor.opacity(0.45)) }
          .shadow(color: .black.opacity(0.16), radius: 5, y: 3)
          .frame(width: 260, alignment: .leading)
          .offset(
            x: max(6, min(drag.point.x - bounds.minX + 15, bounds.width - 268)),
            y: drag.point.y - bounds.minY > 65
              ? drag.point.y - bounds.minY - 62 : drag.point.y - bounds.minY + 68)
        }
      }
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .named("taskOutline"))
      } action: {
        drag.bounds = $0
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}
