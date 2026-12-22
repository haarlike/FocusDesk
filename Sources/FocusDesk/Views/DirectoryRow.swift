import SwiftUI

// Folder and task disclosure buttons share the same 4pt inset and 22pt column.
struct OutlineIndent: ViewModifier {
  static let step: CGFloat = 24
  static func guideX(_ level: Int) -> CGFloat? {
    level > 0 ? CGFloat(level - 1) * step + 15 : nil
  }
  let level: Int
  let enabled: Bool
  let continues: Bool
  var directory = false
  @Environment(\.denseRows) private var dense
  @AppStorage("rowSpace") private var gap = 0

  func body(content: Content) -> some View {
    content.padding(.leading, CGFloat(level) * Self.step)
      .overlay(alignment: .leading) {
        if enabled, let x = Self.guideX(level) {
          GeometryReader { geometry in
            let y: CGFloat = directory ? 29 : (dense ? 18 : 23) + CGFloat(gap) / 2
            Path { path in
              path.move(to: CGPoint(x: x, y: 0))
              if continues {
                path.addLine(to: CGPoint(x: x, y: geometry.size.height + 0.5))
                path.move(to: CGPoint(x: x, y: y))
              } else {
                path.addLine(to: CGPoint(x: x, y: y - 5))
                path.addQuadCurve(to: CGPoint(x: x + 5, y: y), control: CGPoint(x: x, y: y))
              }
              path.addLine(to: CGPoint(x: x + 12, y: y))
            }.stroke(
              Color.secondary.opacity(0.29), style: StrokeStyle(lineWidth: 1, lineCap: .round))
          }.allowsHitTesting(false).accessibilityHidden(true)
        }
      }
  }
}

struct FoldButton: View {
  let folded: Bool
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
        .rotationEffect(.degrees(folded ? 0 : 90))
        .frame(width: 22, height: 24).contentShape(Rectangle())
    }.buttonStyle(.plain).foregroundStyle(.secondary)
      .accessibilityLabel(folded ? tr("展开") : tr("收起")).help(folded ? tr("展开") : tr("收起"))
  }
}

struct DirectoryIcon: View {
  var active: Bool
  var nested: Bool = false
  var project: Project? = nil
  var color: Color {
    if let i = project?.color, TagPalette.colors.indices.contains(i) { return TagPalette.colors[i] }
    return active ? .accentColor : .indigo
  }
  var body: some View {
    Image(systemName: project?.symbol ?? (active ? "folder.fill" : "folder"))
      .symbolRenderingMode(.hierarchical)
      .font(.system(size: nested ? 14 : 16, weight: .semibold))
      .foregroundStyle(color)
      .frame(width: 21, height: 22).accessibilityHidden(true)
  }
}

struct DirectoryRow: View {
  let project: Project
  let section: TaskSection
  let count: Int
  let summary: String
  let folded: Bool
  let toggle: () -> Void
  let create: () -> Void
  let drag: (CGPoint, Bool) -> Void
  @State private var hover = false
  var body: some View {
    HStack(spacing: 7) {
      FoldButton(folded: folded, action: toggle)
        .opacity(section.hasContents ? 1 : 0).disabled(!section.hasContents).accessibilityHidden(
          !section.hasContents
        )
        .accessibilityValue(project.name)
      HStack(spacing: 7) {
        DirectoryIcon(
          active: !folded && section.depth < 3, nested: section.depth > 1, project: project
        ).opacity(
          section.depth > 1 ? 0.74 : 1)
        Text(project.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
        Spacer(minLength: 8)
        if count > 0 {
          Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(
            .trailing, 6)
        }
      }.frame(height: 42).contentShape(Rectangle()).help(summary)
        .accessibilityElement(children: .combine)
        .highPriorityGesture(
          DragGesture(minimumDistance: 3, coordinateSpace: .named("taskOutline"))
            .onChanged { drag($0.location, false) }
            .onEnded { drag($0.location, true) })
      Button(action: create) {
        Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
          .frame(width: 25, height: 25).contentShape(Circle())
          .background(Color.accentColor.opacity(hover ? 0.16 : 0.07), in: Circle())
      }.buttonStyle(.plain).foregroundStyle(Color.accentColor).opacity(hover ? 1 : 0.8).help(
        tr("在此目录添加任务")
      )
      .accessibilityLabel(tr("在此目录添加任务")).accessibilityValue(project.name)
    }
    .padding(.leading, 4).padding(.trailing, 9).frame(height: 42)
    .background(Color.primary.opacity(hover ? 0.055 : 0.022), in: RoundedRectangle(cornerRadius: 8))
    .onHover { hover = $0 }
  }
}
