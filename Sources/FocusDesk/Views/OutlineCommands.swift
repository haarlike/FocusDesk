import SwiftUI

extension ContentView {
  func sendTo(_ target: Selection, ids: [UUID], copy: Bool) {
    var next = store.data
    let roots = next.roots(ids)
    let moving = copy ? roots.compactMap { next.duplicate($0) } : roots
    if let p = target.project {
      for id in moving { next.moveTask(id, toProject: p) }
      foldedFolders.remove(p)
    } else if let tag = target.tag {
      let tagged = Set(copy ? moving : ids)
      for i in next.actions.indices where tagged.contains(next.actions[i].id) {
        next.actions[i].tags.insert(tag)
      }
    }
    store.data = next
  }

  func dragItem(_ item: OutlineSource, to point: CGPoint, ended: Bool) {
    guard !move.cancelled else {
      if ended { move.cancelled = false }
      return
    }
    guard !ended || move.source?.id == item.id else { return }
    let copying =
      NSEvent.modifierFlags.contains(.option)
      || NSApp.currentEvent?.modifierFlags.contains(.option) == true
    switch item {
    case .task(let task):
      move.track(
        task, location: point, library: data, frames: taskFrames, folders: folderFrames,
        root: selection?.project, addFrame: addFrame)
      let sidePoint = CGPoint(x: point.x + move.origin.x, y: point.y + move.origin.y)
      move.side = move.destinations.first { $0.value.contains(sidePoint) }?.key
      move.copying = copying
      let group = chosen.contains(task.id) && chosen.count > 1
      if group, let landing = move.landing, !landing.folder {
        var cursor: UUID? = landing.id
        while let id = cursor {
          if chosen.contains(id) {
            move.landing = nil
            break
          }
          cursor = store.index.tasks[id]?.parent
        }
      }
    case .directory(let p):
      move.trackDirectory(
        p, location: point, library: data, frames: taskFrames, folders: folderFrames,
        root: selection?.project)
    }
    guard ended else { return }
    let side = move.side
    let landing = move.landing
    move.reset()
    guard side != nil || landing != nil, finish() else { return }
    let oldRevision = store.revision
    let isCopy: Bool
    if case .task = item { isCopy = copying } else { isCopy = false }
    withAnimation(.snappy(duration: 0.18)) {
      if case .task = item {
        let ids =
          chosen.contains(item.id) && chosen.count > 1
          ? orderedIDs.filter(chosen.contains) : [item.id]
        if let side {
          sendTo(side, ids: ids, copy: copying)
          return
        }
        guard let landing else { return }
        let moved = store.data.moveTogether(ids, to: landing, copying: copying)
        guard let first = moved.first else { return }
        selectedTask = first
        extras = Set(moved.dropFirst())
      } else if let landing {
        guard landing.apply(item.id, to: &store.data) else { return }
      }
      if let landing, landing.position == .inside {
        if landing.folder {
          foldedFolders.remove(landing.id)
        } else {
          foldedTasks.remove(landing.id)
        }
      }
    }
    if oldRevision != store.revision {
      notice = (store.revision, side?.tag != nil ? tr("已更新标签") : isCopy ? tr("已复制") : tr("已移动"))
    }
  }

  func hoverExpand(_ key: UUID?) {
    guard let key else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
      guard move.source != nil, move.hoverID == key else { return }
      if move.side != nil {
        sidebarFolded.remove(key)
      } else {
        foldedFolders.remove(key)
        foldedTasks.remove(key)
      }
    }
  }

  func scrollDrag(_ proxy: ScrollViewProxy) {
    guard let item = move.source, move.bounds.contains(move.point) else { return }
    let point = move.point
    let rows = taskFrames.merging(folderFrames) { a, _ in a }
    if point.y < 28,
      let row = rows.filter({ $0.value.minY < -1 }).max(by: { $0.value.minY < $1.value.minY })
    {
      proxy.scrollTo(row.key, anchor: .top)
    } else if point.y > move.bounds.height - 28,
      let row = rows.filter({ $0.value.maxY > move.bounds.height + 1 }).min(by: {
        $0.value.maxY < $1.value.maxY
      })
    {
      proxy.scrollTo(row.key, anchor: .bottom)
    }
    dragItem(item, to: point, ended: false)
  }

  func folderFold(_ id: UUID, _ fold: Bool) {
    let tree = data.outline(.project(id), .all)
    let projects = tree.compactMap(\.id.project)
    let tasks = tree.flatMap(\.tasks).map(\.id)
    if fold {
      foldedFolders.formUnion(projects)
      foldedTasks.formUnion(tasks)
    } else {
      foldedFolders.subtract(projects)
      foldedTasks.subtract(tasks)
    }
  }

  func directoryMenu(_ p: Project) -> some View {
    OutlineContextMenu { anchor in
      let menu = NSMenu()
      menu.command(tr("添加任务")) { create(p.id) }
      menu.command(tr("添加子目录")) {
        if finish() {
          sidebarFolded.subtract(data.ancestors(p.id) + [p.id])
          naming = Sidebar.NameEdit(parent: p.id)
        }
      }
      menu.command(tr("重命名")) {
        if finish() {
          sidebarFolded.subtract(data.ancestors(p.id))
          naming = Sidebar.NameEdit(name: p.name, original: .project(p.id))
        }
      }
      menu.command(tr("在侧栏中定位")) {
        hideSidebar = false
        select(.project(p.id))
      }
      anchor.addProjectTools(to: menu, store: store, project: p) { dialog = $0 }
      menu.command(tr("展开全部")) { folderFold(p.id, false) }
      menu.command(tr("折叠全部")) { folderFold(p.id, true) }
      let move = menu.branch(tr("移动到"))
      move.command(tr("顶层")) { store.data.move(p.id, into: nil) }.isEnabled = p.parent != nil
      for other in data.projects where other.id != p.id && !data.ancestors(other.id).contains(p.id)
      {
        let target = move.command(data.path(other.id)) { store.data.move(p.id, into: other.id) }
        if other.id == p.parent {
          target.state = .on
          target.isEnabled = false
        }
      }
      menu.addItem(.separator())
      menu.command(tr("归档")) { if finish() { store.data.archive(p.id, true) } }
      return menu
    }
  }
}

private struct DenseRows: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
  var denseRows: Bool {
    get { self[DenseRows.self] }
    set { self[DenseRows.self] = newValue }
  }
}

struct OutlineStack<Rows: View>: View {
  let lazy: Bool
  @ViewBuilder let rows: () -> Rows
  var body: some View {
    if lazy {
      LazyVStack(alignment: .leading, spacing: 0, content: rows)
    } else {
      VStack(alignment: .leading, spacing: 0, content: rows)
    }
  }
}

struct ScrollCommands: ViewModifier {
  let owner: ContentView
  let proxy: ScrollViewProxy
  func restore() {
    if let selection = owner.selection,
      let id = owner.positions[selection] ?? owner.selectedTask
        ?? (owner.sections.first?.depth == 0 ? nil : owner.sections.first?.id.project)
        ?? owner.orderedIDs.first
    {
      DispatchQueue.main.async { proxy.scrollTo(id, anchor: .top) }
    }
  }
  func body(content: Content) -> some View {
    content.onAppear { restore() }
      .onChange(of: owner.selection) { restore() }
      .onChange(of: owner.reveal) { _, id in
        if let id {
          DispatchQueue.main.async {
            proxy.scrollTo(id)
            owner.reveal = nil
          }
        }
      }
      .task(id: owner.move.source?.id) {
        guard owner.move.source != nil else { return }
        while !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(90))
          if !Task.isCancelled { owner.scrollDrag(proxy) }
        }
      }
  }
}

struct PanelHost: ViewModifier {
  let contentView: ContentView
  @Binding var panel: Panel?
  @Binding var quickFile: Attachment?
  @Binding var pasted: String?
  func body(content: Content) -> some View {
    content.sheet(item: $panel) { item in
      LibraryPanel(
        panel: item, store: contentView.store, selection: contentView.selection,
        locate: contentView.locate)
    }.sheet(item: $quickFile) { file in
      AttachmentViewer(
        file: file, store: contentView.store,
        files: contentView.data.action(contentView.selectedTask)?.attachments ?? [file])
    }.alert(
      tr("如何粘贴多行文本？"),
      isPresented: Binding(get: { pasted != nil }, set: { if !$0 { pasted = nil } })
    ) {
      Button(tr("拆分为多条任务")) { contentView.pasteRows(true) }
      Button(tr("作为一条任务")) { contentView.pasteRows(false) }
      Button(tr("取消"), role: .cancel) {}
    } message: {
      Text(tr("拆分时识别 Markdown 复选框和缩进层级。"))
    }
  }
}

struct SideDestination: ViewModifier {
  let drag: TaskDrag
  let item: Selection
  func body(content: Content) -> some View {
    content.background(
      RoundedRectangle(cornerRadius: 7).fill(
        Color.accentColor.opacity(drag.side == item ? 0.18 : 0))
    )
    .overlay {
      if drag.side == item {
        RoundedRectangle(cornerRadius: 7).stroke(
          Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
        ).allowsHitTesting(false)
      }
    }
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named("desk"))
    } action: {
      drag.destinations[item] = $0
    }
    .onDisappear { drag.destinations[item] = nil }
  }
}

enum TagPalette {
  static let colors: [Color] = [
    .purple, .red, .orange, .yellow, .green, .cyan, .blue, .pink, .gray,
  ]
  static var labels: [String] {
    [tr("紫色"), tr("红色"), tr("橙色"), tr("黄色"), tr("绿色"), tr("青色"), tr("蓝色"), tr("粉色"), tr("灰色")]
  }
  static func color(_ tag: String, _ data: Library) -> Color {
    let index = data.tagColors?[tag] ?? 0
    return colors.indices.contains(index) ? colors[index] : .purple
  }
}
