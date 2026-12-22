import SwiftUI

struct Sidebar: View {
  @Bindable var store: Store
  let selection: Selection?
  let taskEditing: Bool
  let select: (Selection?) -> Void
  let tools: (DeskDialog) -> Void
  @Binding var naming: NameEdit?
  @State private var hovered: UUID?
  @Binding var folded: Set<UUID>
  let drag: TaskDrag
  let deleteTag: (String) -> Void
  let openTrash: () -> Void
  @State private var showArchive = false
  @State private var monitor: Any?
  @State private var reorder = SidebarDrag()
  @FocusState private var focus: Bool
  var data: Library { store.index.active }

  struct NameEdit {
    var id = UUID()
    var name = ""
    var original: Selection?
    var tag = false
    var parent: UUID?

    func prompt(in data: Library) -> String {
      if tag { return original == nil ? tr("添加标签") : tr("标签名称") }
      if let id = original?.project {
        return data.project(id)?.parent == nil ? tr("项目名称") : tr("目录名称")
      }
      return parent == nil ? tr("添加项目") : tr("添加子目录")
    }
  }
  struct Node: Identifiable {
    let item: Project
    let depth: Int
    var continues = false
    var id: UUID { item.id }
  }

  func nodes(_ parent: UUID? = nil, _ depth: Int = 0) -> [Node] {
    let items = store.index.groups[parent] ?? []
    let adding = parent != nil && naming?.parent == parent && naming?.original == nil
    var rows = items.flatMap { item in
      [Node(item: item, depth: depth, continues: adding || item.id != items.last?.id)]
        + (folded.contains(item.id) ? [] : nodes(item.id, depth + 1))
    }
    if let parent, let edit = naming, edit.parent == parent, edit.original == nil {
      // Keep the draft out of the library until Return commits it.
      rows.append(Node(item: Project(id: edit.id, name: "", parent: parent), depth: depth))
    }
    return rows
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 2) {
          section(tr("我的项目"), tag: false)

          if let edit = naming, !edit.tag, edit.original == nil, edit.parent == nil {
            directoryField(Node(item: Project(id: edit.id, name: ""), depth: 0)).id(edit.id)
          }
          ForEach(nodes()) { node in
            if naming?.id == node.id || naming?.original == .project(node.id) {
              directoryField(node)
            } else {
              projectRow(node)
            }
          }
          section(tr("我的标签"), tag: true).padding(.top, 22)
          if let edit = naming, edit.tag, edit.original == nil { tagField.id(edit.id) }
          ForEach(data.tags, id: \.self) { tag in
            if naming?.original == .tag(tag) {
              tagField
            } else {
              HStack {
                Circle().fill(TagPalette.color(tag, data)).frame(width: 9, height: 9)
                Text(tag).lineLimit(1)
                Spacer()
                if let n = store.index.tags[tag], n > 0 {
                  Text("\(n)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
              }.padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
                .background(background(.tag(tag)))
                .onTapGesture { select(.tag(tag)) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(
                  selection == .tag(tag) ? [.isSelected, .isButton] : .isButton
                )
                .accessibilityAction { select(.tag(tag)) }
                .gesture(reorderGesture(.tag(tag)))
                .opacity(reorder.source == .tag(tag) ? 0.35 : 1)
                .modifier(SidebarSpacing(move: reorder, drag: drag, item: .tag(tag)))
                .modifier(SideDestination(drag: drag, item: .tag(tag)))
                .overlay {
                  OutlineContextMenu { anchor in
                    anchor.tagMenu(selected: data.tagColors?[tag] ?? 0) { index in
                      var colors = store.data.tagColors ?? [:]
                      colors[tag] = index
                      store.data.tagColors = colors
                    } rename: {
                      begin(NameEdit(name: tag, original: .tag(tag), tag: true))
                    } remove: {
                      deleteTag(tag)
                    }
                  }
                }
            }
          }
          Divider().padding(.vertical, 12)
          if !store.index.archived.isEmpty {
            DisclosureGroup(
              tr("已归档 · {0}", "\(store.index.archived.count)"), isExpanded: $showArchive
            ) {
              ForEach(store.index.archived) { p in
                HStack {
                  Button(store.data.path(p.id)) { tools(.archive(p.id)) }.buttonStyle(.plain).help(
                    tr("只读查看归档")
                  ).lineLimit(1).truncationMode(.middle)
                  Spacer()
                  Button(tr("恢复")) {
                    store.data.archive(p.id, false)
                    select(.project(p.id))
                  }.buttonStyle(.link)
                }.padding(.vertical, 5)
              }
            }.padding(.horizontal, 8)
          }
          Button(action: openTrash) {
            HStack {
              Label(tr("回收站"), systemImage: "trash")
              Spacer()
              if let n = store.data.trash?.count, n > 0 { Text("\(n)").font(.caption) }
            }.padding(8).contentShape(Rectangle())
          }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(
            taskEditing && selection == nil)
        }.padding(10)
          .background { SidebarScrollProbe(move: reorder).allowsHitTesting(false) }
      }
      .task(id: reorder.hoverFolder) {
        guard let id = reorder.hoverFolder, folded.contains(id) else { return }
        do { try await Task.sleep(for: .milliseconds(570)) } catch { return }
        guard reorder.hoverFolder == id else { return }
        reorder.opened.insert(id)
        folded.remove(id)
      }
      .task(id: reorder.source) {
        guard reorder.source != nil else { return }
        while !Task.isCancelled {
          do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
          reorder.scroll(drag.destinations, data)
        }
      }
      .task(id: drag.source?.id) {
        guard case .task = drag.source else { return }
        while !Task.isCancelled {
          do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
          reorder.scrollTask(drag)
        }
      }
      .onChange(of: selection) {
        if let id = selection?.project { DispatchQueue.main.async { proxy.scrollTo(id) } }
      }
      .onChange(of: naming?.id) {
        if let edit = naming, edit.original == nil {
          DispatchQueue.main.async { proxy.scrollTo(edit.id) }
        } else if let tag = naming?.original?.tag {
          DispatchQueue.main.async { proxy.scrollTo(tag, anchor: .center) }
        } else if let id = naming?.original?.project {
          DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
        }
      }
    }
    .background {
      GeometryReader { geo in
        Color.clear.onChange(of: geo.frame(in: .named("desk")), initial: true) {
          reorder.bounds = geo.frame(in: .named("desk"))
        }
      }
    }
    .overlay { SidebarPreview(move: reorder, data: data) }
    .coordinateSpace(name: "sidebarList")
    .frame(minWidth: 190, idealWidth: 245, maxWidth: 290, maxHeight: .infinity).background(
      .regularMaterial
    )
    .onChange(of: naming != nil) { if naming != nil { focus = true } }
    .onChange(of: selection) { folded.subtract(data.ancestors(selection?.project)) }
    .onAppear { install() }
    .onChange(of: selection) { install() }
    .onChange(of: taskEditing) { install() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification))
    { _ in
      if reorder.source != nil { cancelReorder() }
    }
    .onDisappear {
      if let monitor { NSEvent.removeMonitor(monitor) }
      reorder.reset()
    }
  }

  private func cancelReorder() {
    reorder.cancelled = true
    folded.formUnion(reorder.opened)
    reorder.reset()
  }

  // Tab is normally consumed by macOS focus traversal before SwiftUI commands.
  func install() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
      if event.type == .leftMouseDown {
        if reorder.source != nil { cancelReorder() }
        reorder.cancelled = false
        return event
      }
      if event.keyCode == 53, reorder.source != nil {
        cancelReorder()
        return nil
      }
      guard !store.savingAttachment, event.belongsToWorkspace, !store.backups.presented,
        event.keyCode == 48,
        event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
        event.window?.isMainWindow == true, !(event.window?.firstResponder is NSTextView),
        !taskEditing, naming == nil, let id = selection?.project
      else { return event }
      indent(id, out: event.modifierFlags.contains(.shift))
      return nil
    }
  }

  func begin(_ edit: NameEdit) {
    if let id = edit.parent { folded.remove(id) }
    naming = edit
    focus = true
  }

  func section(_ text: String, tag: Bool) -> some View {
    HStack {
      Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
      Spacer()
      Button {
        begin(NameEdit(tag: tag))
      } label: {
        Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).frame(
          width: 24, height: 24
        ).background(.primary.opacity(0.055), in: Circle()).contentShape(Rectangle())
      }.buttonStyle(.plain).help(tag ? tr("添加标签") : tr("添加项目") + " ⇧⌘N")
        .accessibilityLabel(tag ? tr("添加标签") : tr("添加项目"))
    }.padding(.horizontal, 8).padding(.bottom, 4)
  }

  private var tagField: some View {
    HStack {
      Circle().fill(TagPalette.color(naming?.original?.tag ?? "", data)).frame(width: 9, height: 9)
      nameInput
    }.padding(.horizontal, 10).frame(height: 32)
  }

  private var nameInput: some View {
    TextField(
      naming?.prompt(in: data) ?? "",
      text: Binding(get: { naming?.name ?? "" }, set: { naming?.name = $0 })
    )
    .textFieldStyle(.plain)
    .padding(.vertical, 5)
    .background {
      RoundedRectangle(cornerRadius: 5).fill(.background)
        .stroke(.tint, lineWidth: 1.5).padding(.horizontal, -5)
    }
    .focused($focus)
    .onSubmit { finish() }.onExitCommand { naming = nil }
    .onAppear {
      DispatchQueue.main.async { if naming != nil { focus = true } }
    }
  }

  func finish() {
    guard let edit = naming else { return }
    let name = edit.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else {
      naming = nil
      return
    }
    if edit.tag {
      if data.tags.contains(name) && name != edit.original?.tag {
        store.error = tr("标签名称已存在")
        return
      }
      if let old = edit.original?.tag {
        select(nil)
        store.data.changeTag(old, to: name)
      } else {
        store.data.tags.insert(name, at: 0)
      }
      select(.tag(name))
    } else if let id = edit.original?.project {
      store.data.customize(id) { $0.name = name }
      select(.project(id))
    } else {
      let p = Project(name: name, parent: edit.parent)
      if edit.parent == nil {
        store.data.projects.insert(p, at: 0)
      } else {
        store.data.projects.append(p)
      }
      select(.project(p.id))
    }
    naming = nil
  }

  func background(_ item: Selection) -> some View {
    RoundedRectangle(cornerRadius: 7).fill(
      selection == item ? Color.accentColor.opacity(0.17) : Color.clear)
  }

  @ViewBuilder private func guides(_ node: Node) -> some View {
    if node.depth > 0 {
      // Draw only the immediate parent link, matching the task outline.
      GeometryReader { geometry in
        let x = CGFloat(node.depth - 1) * 15 + 12
        let y = geometry.size.height / 2
        Path { path in
          path.move(to: CGPoint(x: x, y: -1))
          if node.continues {
            path.addLine(to: CGPoint(x: x, y: geometry.size.height + 1))
            path.move(to: CGPoint(x: x, y: y))
          } else {
            path.addLine(to: CGPoint(x: x, y: y - 4))
            path.addQuadCurve(to: CGPoint(x: x + 4, y: y), control: CGPoint(x: x, y: y))
          }
          path.addLine(to: CGPoint(x: x + 6, y: y))
        }.stroke(Color.secondary.opacity(0.29), style: StrokeStyle(lineWidth: 1, lineCap: .round))
      }.allowsHitTesting(false).accessibilityHidden(true)
    }
  }

  private func directoryField(_ node: Node) -> some View {
    var icon = data.styled(node.item)
    if let parent = node.item.parent, let folder = data.project(parent), node.id == naming?.id {
      icon.color = data.styled(folder).color
    }
    return HStack(spacing: 7) {
      DirectoryIcon(active: false, nested: node.depth > 0, project: icon)
      nameInput
    }
    .frame(height: 35)
    .padding(.leading, CGFloat(node.depth) * 15 + 25)
    .padding(.trailing, 8)
    .background { guides(node) }
  }

  func projectRow(_ node: Node) -> some View {
    let p = node.item
    let children = store.index.groups[p.id] != nil
    return HStack(spacing: 6) {
      Button {
        if folded.contains(p.id) { folded.remove(p.id) } else { folded.insert(p.id) }
      } label: {
        Image(systemName: "chevron.right").font(.caption.bold())
          .rotationEffect(.degrees(folded.contains(p.id) ? 0 : 90)).frame(width: 14, height: 22)
      }.opacity(children ? 1 : 0).disabled(!children)
        .accessibilityHidden(!children)
        .accessibilityLabel(folded.contains(p.id) ? tr("展开") : tr("收起"))
        .accessibilityValue(p.name)
      HStack(spacing: 7) {
        DirectoryIcon(
          active: selection == .project(p.id), nested: node.depth > 0, project: data.styled(p))
        Text(p.name).lineLimit(1).font(
          .system(size: 13, weight: selection == .project(p.id) ? .semibold : .regular))
        if p.pinned == true {
          Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if (store.index.total[p.id] ?? 0) > 0 && (store.index.remaining[p.id] ?? 0) == 0 {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else if let n = store.index.remaining[p.id], n > 0 {
          Text("\(n)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(
            .trailing, 7)
        }
      }.frame(height: 35).contentShape(Rectangle()).help(store.index.summary(p.id))
        .onTapGesture { select(.project(p.id)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(p.name)
        .accessibilityValue(store.index.summary(p.id))
        .accessibilityAddTraits(selection == .project(p.id) ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction { select(.project(p.id)) }
        .gesture(reorderGesture(.project(p.id)))
    }.buttonStyle(.plain)
      .padding(.leading, CGFloat(node.depth) * 15 + 5).padding(.trailing, 8)
      .background {
        RoundedRectangle(cornerRadius: 8).fill(
          selection == .project(p.id)
            ? Color.accentColor.opacity(0.14) : Color.primary.opacity(hovered == p.id ? 0.05 : 0))
        guides(node)
      }
      .modifier(SidebarSpacing(move: reorder, drag: drag, item: .project(p.id)))
      .modifier(SideDestination(drag: drag, item: .project(p.id)))
      .onHover { hovered = $0 ? p.id : nil }
      .opacity(reorder.source == .project(p.id) ? 0.35 : 1)
      .contentShape(Rectangle())
      .overlay {
        OutlineContextMenu { anchor in
          let menu = NSMenu()
          menu.command(tr("添加子目录")) { begin(NameEdit(parent: p.id)) }
          menu.command(tr("重命名")) { begin(NameEdit(name: p.name, original: .project(p.id))) }
          anchor.addProjectTools(to: menu, store: store, project: p, show: tools)
          menu.command(tr("增加缩进    ⇥")) { indent(p.id, out: false) }.isEnabled =
            data.previous(p.id) != nil
          menu.command(tr("减少缩进    ⇧⇥")) { indent(p.id, out: true) }.isEnabled = p.parent != nil
          menu.command(tr("移到顶层")) { store.data.move(p.id, into: nil) }.isEnabled = p.parent != nil
          menu.addItem(.separator())
          menu.command(tr("归档")) {
            if selection == .project(p.id) { select(p.parent.map(Selection.project)) }
            store.data.archive(p.id, true)
          }
          menu.command(p.parent == nil ? tr("删除空项目") : tr("删除空目录")) {
            guard store.data.isEmptyProject(p.id) else { return }
            if selection == .project(p.id) { select(p.parent.map(Selection.project)) }
            store.data.projects.removeAll { $0.id == p.id }
          }.isEnabled = store.data.isEmptyProject(p.id)
          return menu
        }
      }
  }

  func indent(_ id: UUID, out: Bool) {
    if out {
      store.data.outdent(id)
    } else if let parent = data.previous(id) {
      store.data.move(id, into: parent)
      folded.remove(parent)
    }
    select(.project(id))
  }

  private func reorderGesture(_ item: Selection) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named("sidebarList"))
      .onChanged { value in
        guard !reorder.cancelled else { return }
        if reorder.source == nil { reorder.source = item }
        reorder.track(value, frames: drag.destinations, data: data)
      }
      .onEnded { value in
        defer {
          folded.formUnion(reorder.opened)
          reorder.reset()
          reorder.cancelled = false
        }
        guard reorder.source == item else { return }
        // Commit the displayed preview, unless the final event actually moved.
        let final = CGPoint(
          x: value.location.x + reorder.bounds.minX, y: value.location.y + reorder.bounds.minY)
        if final != reorder.point { reorder.track(value, frames: drag.destinations, data: data) }
        guard reorder.bounds.contains(final), let landing = reorder.landing else { return }
        var next = store.data
        guard landing.apply(item, to: &next) else { return }
        withAnimation(.snappy(duration: 0.18)) {
          store.data = next
          if case .project(let parent, _) = landing.destination {
            if let parent {
              let path = Set(next.ancestors(parent) + [parent])
              reorder.opened.subtract(path)
              folded.subtract(path)
            }
            select(item)
          }
        }
      }
  }

}
