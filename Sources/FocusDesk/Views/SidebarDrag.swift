import SwiftUI

struct SidebarLanding: Equatable {
  enum Destination: Equatable {
    case project(parent: UUID?, before: UUID?)
    case tag(before: String?)
  }

  let destination: Destination
  let line: CGPoint
  let hint: String
  var outline: CGRect?

  static func resolve(
    _ source: Selection, at point: CGPoint, dx: CGFloat,
    frames: [Selection: CGRect], data: Library, previous: Self? = nil, edge: Bool = false
  ) -> Self? {
    let rows = frames.filter { ($0.key.tag != nil) == (source.tag != nil) }
    guard
      let (target, rect) = rows.min(by: {
        let a = abs($0.value.midY - point.y)
        let b = abs($1.value.midY - point.y)
        return a == b ? $0.value.midY > $1.value.midY : a < b
      }), rect.insetBy(dx: -10, dy: -16).contains(point)
    else { return nil }
    let dy = point.y - rect.midY
    if let name = source.tag, let tag = target.tag {
      let others = data.tags.filter { $0 != name }
      guard let index = others.firstIndex(of: tag) else { return nil }
      // Keep the current side of the midpoint through small pointer jitter.
      let after: Bool
      if abs(dy) < 3, let previous {
        after = previous.line.y > rect.midY
      } else {
        after = dy >= 0
      }
      let slot = index + (after ? 1 : 0)
      guard slot != data.tags.firstIndex(of: name) else { return nil }
      return Self(
        destination: .tag(before: slot < others.count ? others[slot] : nil),
        line: CGPoint(x: rect.minX + 8, y: after ? rect.maxY + 1 : rect.minY - 1),
        hint: after ? tr("放在「{0}」之后", "\(tag)") : tr("放在「{0}」之前", "\(tag)"))
    }

    guard let id = source.project, let item = data.project(id),
      var row = data.project(target.project), !data.ancestors(row.id).contains(id)
    else { return nil }
    var parent = row.parent
    var before: UUID?
    var outline: CGRect?
    var y = rect.minY - 1
    var hint: String
    let centerBand: CGFloat = previous?.outline == rect ? 8 : 5
    if edge && row.id == id { return nil }
    if row.id == id && dx >= 15, let previous = data.previous(id), let p = data.project(previous) {
      parent = previous
      hint = tr("缩进到「{0}」", "\(p.name)")
      outline = frames[.project(previous)]
      y = rect.minY - 1
    } else if row.id == id {
      // Horizontal motion on the source changes its level without vertical targeting.
      guard dx <= -15, let ancestor = data.project(row.parent) else { return nil }
      row = ancestor
      parent = row.parent
      hint = tr("移到「{0}」之后", "\(row.name)")
      y = branchBottom(row.id, frames, data) + 1
      before = nextSibling(row, excluding: id, data)
    } else if !edge && abs(dy) <= centerBand {
      parent = row.id
      before = data.children(parent).first { $0.id != id }?.id
      outline = rect
      y = rect.maxY + 1
      hint = tr("移入「{0}」", "\(row.name)")
    } else if dy < 0 {
      before = row.id
      hint = tr("放在「{0}」之前", "\(row.name)")
    } else if let first = data.children(row.id).first, frames[.project(first.id)] != nil {
      // Both halves of the visible gap above the first child mean the same slot.
      parent = row.id
      before = data.children(parent).first { $0.id != id }?.id
      y = rect.maxY + 1
      hint = tr("移到「{0}」首位", "\(row.name)")
    } else {
      // At the end of a branch the same gap can belong to multiple levels.
      // Only an intentional left drag promotes the insertion to an ancestor.
      var shift = edge ? 0 : dx
      while shift <= -18, let ancestor = data.project(row.parent),
        nextSibling(row, excluding: id, data) == nil
      {
        row = ancestor
        parent = row.parent
        shift += 15
      }
      before = nextSibling(row, excluding: id, data)
      y = rect.maxY + 1
      hint = tr("放在「{0}」之后", "\(row.name)")
    }
    if parent == item.parent && before == nextSibling(item, excluding: id, data) { return nil }
    let depth = parent.map { data.ancestors($0).count + 1 } ?? 0
    return Self(
      destination: .project(parent: parent, before: before),
      line: CGPoint(x: rect.minX + 10 + CGFloat(depth) * 15, y: y),
      hint: hint, outline: outline)
  }

  private static func nextSibling(_ row: Project, excluding id: UUID, _ data: Library) -> UUID? {
    data.children(row.parent).drop(while: { $0.id != row.id }).dropFirst().first { $0.id != id }?.id
  }

  private static func branchBottom(_ id: UUID, _ frames: [Selection: CGRect], _ data: Library)
    -> CGFloat
  {
    var bottom = frames[.project(id)]?.maxY ?? 0
    let children = Dictionary(grouping: data.projects, by: \.parent)
    func visit(_ parent: UUID) {
      for child in children[parent] ?? [] {
        guard let frame = frames[.project(child.id)] else { continue }
        bottom = max(bottom, frame.maxY)
        visit(child.id)
      }
    }
    visit(id)
    return bottom
  }

  func apply(_ source: Selection, to data: inout Library) -> Bool {
    switch (source, destination) {
    case (.project(let id), .project(let parent, let before)):
      return data.move(id, into: parent, before: before)
    case (.tag(let tag), .tag(let before)):
      guard let index = data.tags.firstIndex(of: tag), before != tag,
        before.map(data.tags.contains) ?? true
      else { return false }
      data.tags.remove(at: index)
      data.tags.insert(tag, at: before.flatMap(data.tags.firstIndex(of:)) ?? data.tags.endIndex)
      return true
    default: return false
    }
  }
}

@Observable final class SidebarDrag {
  @ObservationIgnored var cancelled = false
  @ObservationIgnored var opened = Set<UUID>()
  var source: Selection?
  var point = CGPoint.zero
  var landing: SidebarLanding?
  @ObservationIgnored weak var probe: NSView?
  var hoverFolder: UUID? {
    guard let landing, landing.outline != nil, case .project(let parent, _) = landing.destination
    else { return nil }
    return parent
  }
  @ObservationIgnored var dx: CGFloat = 0
  @ObservationIgnored var bounds = CGRect.zero

  // The split view provides sidebar-local gesture coordinates. SideDestination uses desk coordinates.
  func track(_ value: DragGesture.Value, frames: [Selection: CGRect], data: Library) {
    point = CGPoint(x: value.location.x + bounds.minX, y: value.location.y + bounds.minY)
    dx = value.translation.width
    update(frames, data)
  }

  func update(_ frames: [Selection: CGRect], _ data: Library) {
    guard let source else { return }
    // At the viewport edge rows travel beneath a stationary cursor. Prefer a visible
    // insertion gap so a passing row cannot accidentally absorb the dragged project.
    let edge = min(point.y - bounds.minY, bounds.maxY - point.y) < 18
    var target = point
    if edge, source.project != nil, bounds.contains(point) {
      let gaps = frames.filter { $0.key.project != nil }.values.flatMap {
        [$0.minY - 1, $0.maxY + 1]
      }
      let visible = gaps.filter { $0 >= bounds.minY && $0 < bounds.maxY }
      if let y = visible.min(by: { abs($0 - point.y) < abs($1 - point.y) }), abs(y - point.y) <= 36
      {
        target.y = y
      }
    }
    let next =
      bounds.contains(point)
      ? SidebarLanding.resolve(
        source, at: target, dx: dx, frames: frames, data: data, previous: landing, edge: edge) : nil
    if next != landing { landing = next }
  }

  func reset() {
    source = nil
    landing = nil
    dx = 0
    opened.removeAll()
  }
}

struct SidebarPreview: View {
  let move: SidebarDrag
  let data: Library
  var body: some View {
    GeometryReader { geo in
      let bounds = geo.frame(in: .named("desk"))
      if let source = move.source {
        let x = move.point.x - bounds.minX
        let y = move.point.y - bounds.minY
        if let landing = move.landing {
          if let rect = landing.outline {
            RoundedRectangle(cornerRadius: 7)
              .fill(Color.accentColor.opacity(0.1))
              .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
              .frame(width: rect.width, height: rect.height)
              .offset(x: rect.minX - bounds.minX, y: rect.minY - bounds.minY)
          }
          let start = landing.line.x - bounds.minX
          Capsule().fill(Color.accentColor).frame(
            width: max(0, bounds.width - start - 12), height: 2
          )
          .overlay(alignment: .leading) {
            Circle().fill(Color.accentColor).frame(width: 7, height: 7)
          }
          .offset(x: start, y: landing.line.y - bounds.minY - 1)
        }
        VStack(alignment: .leading, spacing: 3) {
          Label(
            source.tag ?? data.project(source.project)?.name ?? "",
            systemImage: source.tag == nil ? "folder.fill" : "tag.fill"
          ).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.accentColor)
          Text(move.landing?.hint ?? (move.bounds.contains(move.point) ? tr("保持原位") : tr("松开取消")))
            .font(
              .caption
            ).foregroundStyle(.secondary)
        }.lineLimit(1).truncationMode(.middle).padding(8)
          .frame(width: max(0, min(164, bounds.width - 14)), alignment: .leading)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
          .overlay {
            RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.12), lineWidth: 0.75)
          }
          .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
          .offset(
            x: max(6, min(x + 12, bounds.width - 171)), y: y > bounds.height - 95 ? y - 90 : y + 34)
      }
    }.clipped().allowsHitTesting(false).accessibilityHidden(true)
  }
}

// SwiftUI 5 scrollTo jumps by whole rows. Keep a weak probe inside the document
// to scroll the native clip view by small increments without owning the scroll view.
struct SidebarScrollProbe: NSViewRepresentable {
  let move: SidebarDrag
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    move.probe = view
    return view
  }
  func updateNSView(_ view: NSView, context: Context) { move.probe = view }
}

extension SidebarDrag {
  static func step(at point: CGPoint, in bounds: CGRect) -> CGFloat {
    guard bounds.contains(point) else { return 0 }
    let edge = min(40, bounds.height / 4)
    guard edge > 0 else { return 0 }
    let distance = min(point.y - bounds.minY, bounds.maxY - point.y)
    guard distance < edge else { return 0 }
    let ratio = 1 - distance / edge
    return (point.y < bounds.midY ? -1 : 1) * (1 + 9 * ratio * ratio)
  }
  @MainActor func scroll(_ frames: [Selection: CGRect], _ data: Library) {
    guard let source else { return }
    let delta = Self.step(at: point, in: bounds)
    guard delta != 0 else { return }
    // Stop once the first or last legal destination is fully visible.
    guard
      frames.contains(where: { item, rect in
        (source.tag != nil) == (item.tag != nil)
          && (delta < 0 ? rect.minY < bounds.minY : rect.maxY > bounds.maxY)
      })
    else { return }
    guard let displacement = scrollDocument(by: delta) else { return }
    // Geometry callbacks arrive on the next layout pass.
    update(frames.mapValues { $0.offsetBy(dx: 0, dy: displacement) }, data)
  }

  @MainActor func scrollTask(_ drag: TaskDrag) {
    guard case .task = drag.source else { return }
    let cursor = CGPoint(x: drag.point.x + drag.origin.x, y: drag.point.y + drag.origin.y)
    let delta = Self.step(at: cursor, in: bounds)
    guard delta != 0 else { return }
    let frames = drag.destinations
    guard let displacement = scrollDocument(by: delta) else { return }
    // A mouse-up may arrive before SwiftUI reports the new geometry. Use the
    // same shifted frames for preview and drop until layout catches up.
    drag.destinations = frames.mapValues { $0.offsetBy(dx: 0, dy: displacement) }
    drag.side = drag.destinations.first { $0.value.contains(cursor) }?.key
  }

  @MainActor private func scrollDocument(by delta: CGFloat) -> CGFloat? {
    guard let scroll = probe?.enclosingScrollView else { return nil }
    let clip = scroll.contentView
    var rect = clip.bounds
    rect.origin.y += clip.isFlipped ? delta : -delta
    rect = clip.constrainBoundsRect(rect)
    guard rect.origin != clip.bounds.origin else { return nil }
    let displacement = (clip.bounds.minY - rect.minY) * (clip.isFlipped ? 1 : -1)
    clip.scroll(to: rect.origin)
    scroll.reflectScrolledClipView(clip)
    return displacement
  }
}

struct SidebarSpacing: ViewModifier {
  let move: SidebarDrag
  let drag: TaskDrag
  let item: Selection
  @Environment(\.accessibilityReduceMotion) var reduced
  private var shift: CGFloat {
    guard let source = move.source, (source.tag != nil) == (item.tag != nil),
      let landing = move.landing, landing.outline == nil,
      let rect = drag.destinations[item]
    else { return 0 }
    return rect.midY < landing.line.y ? -4 : 4
  }
  func body(content: Content) -> some View {
    // Apply visual displacement inside the stationary SideDestination frame.
    content.offset(y: shift).animation(reduced ? nil : .easeOut(duration: 0.12), value: shift)
  }
}
