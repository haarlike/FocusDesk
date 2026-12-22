import SwiftUI

extension NSEvent {
  @MainActor var belongsToWorkspace: Bool {
    guard let window, NSApp.modalWindow == nil, window === NSApp.keyWindow,
      window.isMainWindow, window.sheetParent == nil, window.attachedSheet == nil,
      !(window is NSPanel)
    else { return false }
    return true
  }
}

struct ContentView: View {
  @Bindable var store: Store
  @State var history = NavigationHistory()
  @State var openTransfer = false
  @State var dialog: DeskDialog?
  @State var clipboard: TaskClipboard?
  @AppStorage("hideSidebar") var hideSidebar = false
  @AppStorage("continuous") var continuous = false
  @AppStorage("appendAtEnd") var appendAtEnd = false
  @AppStorage("rowSpace") var gap = 0
  @AppStorage("hideDividers") var hideDividers = false
  @State var selection: Selection?
  @State var filter = Filter.all
  @State var draft: Action?
  @State var insertAfter: UUID?
  @AppStorage("showTaskNumbers") var showNumbers = false
  @State var imports: [Attachment] = []
  @State var naming: Sidebar.NameEdit?
  @State var notice: (revision: Int, message: String)?
  @State var pendingTag: String?
  @State var pending = Set<UUID>()
  @State var extras = Set<UUID>()
  @State var sidebarFolded = Set<UUID>()
  @State var panel: Panel?
  @State var quickFile: Attachment?
  @State var pasted: String?
  @State var compact = false
  @State var positions: [Selection: UUID] = [:]
  @State var reveal: UUID?
  @State var restored = false
  @State var importing = 0
  @State private var viewportHeight: CGFloat = 0
  @AppStorage("captureKey") var captureKey = -1
  @State var failedImports: [(IncomingAttachment, UUID)] = []
  var data: Library { store.index.active }
  var title: String { data.project(selection?.project)?.name ?? selection?.tag ?? tr("我的项目") }
  @State private var hoveredTask: UUID?
  @State var selectedTask: UUID?
  @State var keyboard: Any?
  @State var clickFlags: NSEvent.ModifierFlags = []
  @State var taskFrames: [UUID: CGRect] = [:]
  var addFrame: CGRect { selection?.project.flatMap { folderFrames[$0] } ?? .zero }
  @State var folderFrames: [UUID: CGRect] = [:]
  @State var dragTarget: UUID?
  @State var move = TaskDrag()
  @AppStorage("sink") var sink = false
  @AppStorage("guides") var guides = true
  @AppStorage("foldDone") var foldDone = false
  @State var foldedTasks: Set<UUID> = []
  @State var foldedFolders: Set<UUID> = []
  var visibleIDs: Set<UUID> { Set(orderedIDs) }
  var sections: [TaskSection] {
    let key = TreeCache.Key(
      revision: store.revision, selection: selection, filter: filter, tasks: foldedTasks,
      folders: foldedFolders, draft: newTask ? draft?.id : nil, parent: draft?.parent,
      draftProject: draft?.project, sink: sink)
    return store.tree.read(key) {
      var preview = data
      if sink {
        preview.actions =
          data.actions.filter { $0.finished == nil } + data.actions.filter { $0.finished != nil }
      }
      if newTask, var task = draft {
        // Keep the editor visible if its tag is unchecked before saving.
        if let tag = selection?.tag { task.tags.insert(tag) }
        preview.insertTask(task, after: insertAfter)
      }
      let tree = preview.outline(
        selection, filter, foldedTasks: foldedTasks, foldedFolders: foldedFolders)
      return Array(tree.dropFirst() + tree.prefix(1))
    }
  }
  var newTask: Bool { draft.map { store.index.tasks[$0.id] == nil } ?? false }

  private var presentedWorkspace: some View {
    @Bindable var backups = store.backups
    return
      workspace
      .coordinateSpace(name: "desk")
      .modifier(DeskTools(owner: self, dialog: $dialog))
      .onChange(of: naming?.id) { if naming != nil { hideSidebar = false } }
      .onChange(of: selection) { old, next in history.record(old, next) }
      .environment(\.denseRows, compact)
      .focusedSceneValue(\.desk, commandsAvailable ? self : nil)
      .toolbar { workspaceTools }
      .sheet(isPresented: $backups.presented) {
        BackupView(
          store: store, model: backups, openTransfer: openTransfer, project: selection?.project,
          selected: selectedTask
        ) {
          selectedTask = nil
          clipboard = nil
          history = NavigationHistory()
          extras = []
          sidebarFolded = []
          positions = [:]
          foldedTasks = []
          foldedFolders = []
          filter = .all
          selection = data.children(nil).first.map { .project($0.id) }
          move.reset()
        }
      }
      .modifier(PanelHost(contentView: self, panel: $panel, quickFile: $quickFile, pasted: $pasted))
  }

  var body: some View {
    let backups = store.backups
    return
      presentedWorkspace
      .onReceive(NotificationCenter.default.publisher(for: .captureAction)) { _ in
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        guard dialog == nil, panel == nil, !backups.presented, !store.locked, draft == nil,
          naming == nil, importing == 0, NSApp.mainWindow?.attachedSheet == nil
        else {
          NSSound.beep()
          return
        }
        dialog = .quick
      }
      .onAppear {
        if !CaptureKey.shared.register(captureKey) { store.error = tr("全局快捷键已被占用，请在偏好设置中更换。") }
        store.expireTrash()
        backups.check(store, mirror: true)
      }
      .onChange(of: draft) { _, value in
        if let value {
          store.saveDraft(DraftRecord(task: value, after: insertAfter, imports: imports))
        } else {
          store.flush()
          store.saveDraft(nil)
        }
      }
      .onChange(of: backups.workspaceToken) { restoreState() }
      .onChange(of: stateSnapshot) { _, snapshot in if restored { store.workspace.save(snapshot) } }
      .onChange(of: move.hoverID) { _, id in hoverExpand(id) }
      .onChange(of: store.revision) { backups.changed(store) }
      .onChange(of: store.index.active.actions.compactMap { $0.finished == nil ? nil : $0.id }) {
        old, new in
        if foldDone { foldedTasks.formUnion(Set(new).subtracting(old)) }
      }
      .onReceive(Timer.publish(every: 300, on: .main, in: .common).autoconnect()) { _ in
        if !backups.presented {
          if draft == nil { store.expireTrash() }
          backups.check(store)
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification))
    { _ in
      store.flush()
      store.workspace.save(stateSnapshot, immediately: true)
      backups.check(store, mirror: true, exiting: true)
      store.history.flush()
    }
  }

  private var workspace: some View {
    HSplitView {
      if !hideSidebar {
        Sidebar(
          store: store, selection: selection, taskEditing: draft != nil || selectedTask != nil,
          select: select, tools: { dialog = $0 },
          naming: $naming, folded: $sidebarFolded, drag: move,
          deleteTag: { tag in if finish() { pendingTag = tag } }, openTrash: { panel = .trash }
        )
        .background(SplitAutosave())
      }

      VStack(spacing: 0) {
        workspaceHeader
        Divider()
        if filter == .done {
          Button(tr("按时间查看完成记录")) { panel = .completed }.buttonStyle(.link).padding(.top, 8)
        }
        if store.draftFailure != nil {
          HStack {
            Text(tr("草稿尚未保存")).foregroundStyle(.orange)
            Button(tr("重试")) {
              store.saveDraft(
                draft.map { DraftRecord(task: $0, after: insertAfter, imports: imports) })
            }
          }
        }
        if store.saveFailed {
          HStack {
            Label(tr("最新修改尚未写入磁盘"), systemImage: "exclamationmark.triangle").foregroundStyle(
              .orange)
            Button(tr("重试保存")) {
              store.retrySave()
              if !store.saveFailed && draft == nil { store.saveDraft(nil) }
            }
          }.padding(6)
        }
        list.frame(maxWidth: .infinity, maxHeight: .infinity)
          .overlay(alignment: .bottom) { undoNotice }
        if !failedImports.isEmpty {
          HStack {
            Button(tr("重试失败附件")) {
              let batch = failedImports
              failedImports = []
              for (input, id) in batch { attach(input, to: id) }
            }
            Button(tr("忽略")) { failedImports = [] }
          }
        }
        if importing > 0 {
          ProgressView(tr("正在导入 {0} 个附件…", "\(importing)")).controlSize(.small).padding(6)
        }
        batchBar
      }.frame(minWidth: 500)
        .toolbar {
          Button(action: { create() }) { Label(tr("添加任务"), systemImage: "plus") }
            .help(tr("添加任务 ⌘N")).disabled(selection == nil || naming != nil || importing > 0)
        }.navigationTitle("FocusDesk")
    }
    .frame(minWidth: 760, minHeight: 450)
    .onAppear {
      if !restored {
        restoreState()
        recoverDraft()
        restored = true
      }
      keyboard = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
        if event.type == .leftMouseDown {
          move.cancelled = false
          clickFlags = event.modifierFlags.intersection([.command, .shift])
          return event
        }
        return handleKey(event)
      }
    }
    .onDisappear {
      store.flush()
      store.workspace.save(stateSnapshot, immediately: true)
      if let keyboard { NSEvent.removeMonitor(keyboard) }
    }
    .onChange(of: orderedIDs) { _, ids in
      extras.formIntersection(ids)
      if draft == nil, let selectedTask, !ids.contains(selectedTask) {
        self.selectedTask = extras.popFirst()
      }
    }
    .onChange(of: store.revision) {
      if (selection != nil && !valid(selection))
        || (selection == nil && naming == nil && !data.projects.isEmpty)
      {
        select(data.children(nil).first.map { .project($0.id) })
      }
    }
    .onChange(of: selectedTask) { if selectedTask == nil { extras = [] } }
    .disabled(store.locked)
    .alert(
      tr("将 {0} 条任务移入回收站？", "\(pending.count)"),
      isPresented: Binding(get: { !pending.isEmpty }, set: { if !$0 { pending = [] } })
    ) {
      Button(tr("移入回收站"), role: .destructive) {
        store.data.recycle(pending)
        notice = (store.revision, tr("已移入回收站"))
        pending = []
      }
      Button(tr("取消"), role: .cancel) {}
    } message: {
      if !pending.isEmpty
        && data.actions.contains(where: { task in
          !pending.contains(task.id) && task.parent.map(pending.contains) == true
        })
      {
        Text(tr("未选中的子任务会保留并提升到最近的上级。"))
      }
    }
    .alert(
      tr("删除标签"),
      isPresented: Binding(get: { pendingTag != nil }, set: { if !$0 { pendingTag = nil } }),
      presenting: pendingTag
    ) { tag in
      Button(tr("删除标签"), role: .destructive) {
        if selection == .tag(tag) { select(nil) }
        store.data.changeTag(tag, to: nil)
        notice = (store.revision, tr("已删除标签"))
      }
      Button(tr("取消"), role: .cancel) {}
    } message: { tag in
      let count =
        store.data.actions.filter { $0.tags.contains(tag) }.count
        + (store.data.trash ?? []).filter { $0.task.tags.contains(tag) }.count
      Text(tr("将从 {0} 条任务中移除「{1}」，任务会保留。", String(count), tag))
    }
    .alert(
      tr("操作未完成"),
      isPresented: Binding(get: { store.error != nil }, set: { _ in store.error = nil })
    ) {
      Button(tr("好")) {}
    } message: {
      Text(store.error ?? "")
    }
  }

  // Each separator belongs to the task above it. A directory header breaks adjacency.
  nonisolated static func hiddenDividers(
    in tree: [TaskSection], chosen: Set<UUID>, hoveredTask: UUID?, editing: UUID? = nil,
    previous: [UUID: UUID]? = nil
  ) -> Set<UUID> {
    var highlighted = chosen
    if let hoveredTask { highlighted.insert(hoveredTask) }
    if let editing { highlighted.insert(editing) }
    guard !highlighted.isEmpty else { return [] }
    let neighbors = previous ?? TreeCache.neighbors(tree)
    return highlighted.union(highlighted.compactMap { neighbors[$0] })
  }

  @ViewBuilder var list: some View {
    if selection == nil && store.data.projects.isEmpty && !store.locked {
      welcome
    } else if selection == nil {
      ContentUnavailableView {
        Label(
          data.projects.isEmpty ? tr("可从侧栏恢复归档项目") : tr("选择项目或标签"),
          systemImage: "folder")
      } actions: {
        Button(tr("添加项目")) { naming = Sidebar.NameEdit() }.buttonStyle(.borderedProminent)
      }
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          let tree = sections
          let hidden = Self.hiddenDividers(
            in: tree, chosen: chosen, hoveredTask: hoveredTask, editing: draft?.id,
            previous: store.tree.previous)
          OutlineStack(lazy: tree.reduce(0) { $0 + $1.tasks.count } > 250) {
            if tree.allSatisfy({ $0.tasks.isEmpty }) && (filter != .all || tree.count == 1) {
              if filter != .all {
                Button(tr("重置")) { if finish() { filter = .all } }.buttonStyle(.link)
              }
              Text(filter == .all ? tr("暂无任务") : tr("没有符合筛选条件的任务")).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.top, 18)
            }
            ForEach(Array(tree.enumerated()), id: \.element.id) { index, section in
              let nextDepth = index + 1 < tree.count ? tree[index + 1].depth : -1
              if section.depth > 0, let project = data.project(section.id.project) {
                DirectoryRow(
                  project: data.styled(project), section: section,
                  count: store.index.remaining[project.id] ?? 0,
                  summary: store.index.summary(project.id),
                  folded: foldedFolders.contains(project.id),
                  toggle: { toggleFold(project.id, folder: true) }, create: { create(project.id) },
                  drag: { dragItem(.directory(project), to: $0, ended: $1) }
                )
                .overlay { directoryMenu(project) }
                .id(project.id)
                .modifier(
                  InsertionSpace(drag: move, id: project.id, frame: folderFrames[project.id])
                )
                .background {
                  GeometryReader { geo in
                    Color.clear.preference(
                      key: FolderFrames.self,
                      value: [project.id: geo.frame(in: .named("taskOutline"))])
                  }
                }
                .padding(.top, 8)
                .modifier(
                  OutlineIndent(
                    level: section.depth - 1, enabled: guides,
                    continues: section.tasks.isEmpty && nextDepth == section.depth, directory: true)
                )
              }
              ForEach(Array(section.tasks.enumerated()), id: \.element.id) { position, task in
                let level = section.depth + (section.levels[task.id] ?? 0)
                let inset = CGFloat(level) * OutlineIndent.step
                let nextLevel =
                  position + 1 < section.tasks.count
                  ? section.depth + (section.levels[section.tasks[position + 1].id] ?? 0)
                  : nextDepth - 1
                taskView(
                  task, expandable: section.expandable.contains(task.id),
                  number: showNumbers ? section.numbers[task.id] : nil
                )
                .padding(.vertical, CGFloat(gap) / 2)
                .modifier(InsertionSpace(drag: move, id: task.id, frame: taskFrames[task.id]))
                .modifier(
                  rowTarget(task.id)
                )
                .modifier(
                  OutlineIndent(level: level, enabled: guides, continues: nextLevel == level)
                )
                .id(task.id)
                Divider().opacity(hideDividers || hidden.contains(task.id) ? 0 : 1).padding(
                  .leading, 61 + inset
                )
                .modifier(
                  InsertionSpace(drag: move, id: task.id, frame: taskFrames[task.id]))
              }
            }
            Button(action: { create() }) {
              Label(tr("添加任务"), systemImage: "plus.circle").padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .modifier(InsertionSpace(drag: move, id: selection?.project, frame: addFrame))
            .background {
              if let id = selection?.project {
                GeometryReader { geo in
                  Color.clear.preference(
                    key: FolderFrames.self,
                    value: [id: geo.frame(in: .named("taskOutline"))])
                }
              }
            }
          }.padding(.horizontal, 14).padding(.vertical, 6)
            .containerRelativeFrame(.horizontal)
            .frame(minHeight: viewportHeight, alignment: .top)
            .background(blankArea)
        }
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          viewportHeight = $0
        }
        .overlay { TaskDragOverlay(drag: move) }
        .onGeometryChange(for: CGPoint.self) {
          $0.frame(in: .named("desk")).origin
        } action: {
          move.origin = $0
        }
        .modifier(ScrollCommands(owner: self, proxy: proxy))
        .coordinateSpace(name: "taskOutline")
        .onDisappear { move.reset() }
        .onPreferenceChange(FolderFrames.self) { frames in
          folderFrames = frames
          rememberPosition()
        }
        .onPreferenceChange(TaskFrames.self) { frames in
          taskFrames = frames
          rememberPosition()
        }
        .environment(
          \.attachmentDrag,
          { url, location, ended in
            let target = taskFrames.first { $0.value.contains(location) }?.key
            dragTarget = ended ? nil : target
            if ended, let target,
              !((draft?.id == target ? draft : data.actions.first { $0.id == target })?.attachments
                ?? []).contains(where: { store.file($0) == url })
            {
              attach(.file(url), to: target)
            }
          }
        )
        .onChange(of: draft?.id) {
          if let id = draft?.id {
            DispatchQueue.main.async { proxy.scrollTo(id, anchor: newTask ? .bottom : nil) }
          }
        }
      }
    }
  }

  private var blankArea: some View {
    Color.clear.contentShape(Rectangle()).onTapGesture {
      if NSApp.currentEvent?.clickCount == 2 {
        if finish() {
          selectedTask = nil
          extras = []
          create()
        }
      } else if finish() {
        selectedTask = nil
        extras = []
      }
    }
  }

  func rememberPosition() {
    guard let selection, move.source == nil, draft == nil else { return }
    let frames = taskFrames.merging(folderFrames) { a, _ in a }
    if let first = frames.filter({ $0.key != selection.project && $0.value.maxY > 0 }).min(by: {
      $0.value.minY < $1.value.minY
    })?.key,
      positions[selection] != first
    {
      positions[selection] = first
    }
  }

  func rowTarget(_ id: UUID) -> TaskTarget {
    TaskTarget(id: id, active: dragTarget == id)
  }

  @ViewBuilder func taskView(_ task: Action, expandable: Bool, number: Int?) -> some View {
    if draft?.id == task.id {
      editor(task, number: number)
    } else {
      TaskRow(
        task: task, number: number, store: store, hoveredTask: $hoveredTask,
        showProject: selection?.tag != nil || filter != .all,
        selected: selectedTask == task.id || extras.contains(task.id),
        primary: selectedTask == task.id && extras.isEmpty,
        expandable: expandable, folded: foldedTasks.contains(task.id),
        toggleFold: { toggleFold(task.id, folder: false) },
        select: {
          if finish() {
            naming = nil
            choose(task.id)
          }
        },
        edit: {
          if finish() {
            naming = nil
            extras = []
            selectedTask = task.id
            draft = task
          }
        },
        versions: { if finish() { dialog = .versions(task.id) } },
        follow: { id in
          if let other = store.index.tasks[id] {
            locate(other)
          } else {
            store.error = tr("关联任务已归档或删除。")
          }
        },
        update: update, delete: { pending = chosen.contains(task.id) ? chosen : [task.id] },
        sibling: {
          extras = []
          selectedTask = task.id
          create(forceSibling: true)
        }, child: { newChild(task) }, duplicate: { duplicate(task.id) },
        canIndent: { data.previousTask(task, visible: visibleIDs) != nil },
        indent: { indentTask(task.id, out: $0) },
        searchMove: {
          if finish() {
            dialog = .move(
              chosen.contains(task.id) ? orderedIDs.filter(chosen.contains) : [task.id])
          }
        },
        moveToProject: { project in
          if finish() { store.data.moveTask(task.id, toProject: project) }
        },
        drag: { point, ended in dragItem(.task(task), to: point, ended: ended) }
      )
      .modifier(AttachmentDrop(receive: { attach($0, to: task.id) }, failed: { store.error = $0 }))
    }
  }

  func toggleFold(_ id: UUID, folder: Bool) {
    guard finish() else { return }
    withAnimation(.easeInOut(duration: 0.16)) {
      if folder {
        if !foldedFolders.insert(id).inserted { foldedFolders.remove(id) }
      } else {
        if !foldedTasks.insert(id).inserted { foldedTasks.remove(id) }
      }
    }
  }

  func indentTask(_ id: UUID, out: Bool) {
    guard finish(), let task = data.action(id) else { return }
    let target = out ? task.parent : data.previousTask(task, visible: visibleIDs)
    guard let target else { return }
    if !out { foldedTasks.remove(target) }
    store.data.moveTask(id, relativeTo: target, position: out ? .after : .inside)
    selectedTask = id
  }

  func handleKey(_ event: NSEvent) -> NSEvent? {
    guard !store.savingAttachment, event.belongsToWorkspace,
      draft != nil || !(event.window?.firstResponder is NSTextView)
    else { return event }
    if event.keyCode == 53, move.source != nil {
      move.cancelled = true
      move.reset()
      return nil
    }
    guard dialog == nil, !store.backups.presented, pending.isEmpty, pendingTag == nil,
      naming == nil, !store.locked, panel == nil, quickFile == nil, pasted == nil
    else { return event }
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
    if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "v",
      let id = draft?.id ?? selectedTask
    {
      let inputs = IncomingAttachment.read(.general)
      if !inputs.isEmpty {
        for input in inputs { attach(input, to: id) }
        return nil
      }
    }
    if draft == nil && deskKey(event, flags) { return nil }
    if draft == nil && taskShortcut(event, flags: flags) { return nil }
    guard let id = draft?.id ?? selectedTask else { return event }
    if event.keyCode == 48, draft == nil, flags.isEmpty || flags == .shift {
      adjustIndent(flags == .shift)
      return nil
    }
    if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "v" {
      if draft?.title.isEmpty == true,
        !(event.window?.firstResponder is NSTextView),
        let text = NSPasteboard.general.string(forType: .string)
      {
        draft?.title = text
        return nil
      }
      return event
    }
    if flags == .shift, draft == nil, event.keyCode == 36 || event.keyCode == 76 {
      create(forceSibling: true)
      return nil
    }
    if flags.isEmpty, event.keyCode == 36 || event.keyCode == 76, draft == nil,
      let task = sections.flatMap(\.tasks).first(where: { $0.id == id })
    {
      extras = []
      draft = task
      return nil
    }
    return event
  }

  func editor(_ task: Action, number: Int?) -> some View {
    InlineEditor(
      task: Binding(get: { draft ?? task }, set: { if draft?.id == $0.id { draft = $0 } }),
      number: number, store: store, creating: newTask,
      changeProject: selection?.tag != nil && newTask ? changeDestination : nil,
      save: { _ = finish() },
      submit: {
        let again =
          continuous && newTask
          && draft?.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        if finish() && again { create(forceSibling: true) }
      }, cancel: cancel,
      attach: { attach($0, to: task.id) }
    ).id(task.id)
  }

  func changeDestination(_ id: UUID) {
    guard selection?.tag != nil, newTask, draft?.project != id, data.project(id) != nil else {
      return
    }
    // An insertion anchor inherits its sibling's project and would undo this choice.
    insertAfter = nil
    draft?.parent = nil
    draft?.project = id
  }

  func select(_ next: Selection?) {
    guard finish() else { return }
    sidebarFolded.subtract(data.ancestors(next?.project))
    naming = nil
    selectedTask = nil
    extras = []
    selection = next
  }

  func create(_ project: UUID? = nil, forceSibling: Bool = false) {
    guard finish(), let selection else { return }
    naming = nil
    let anchor = project == nil && (!appendAtEnd || forceSibling) ? data.action(selectedTask) : nil
    insertAfter = anchor?.id
    if filter == .done { filter = .all }
    if let project { foldedFolders.remove(project) }
    var a = Action(
      title: "", project: anchor?.project ?? project ?? selection.project, parent: anchor?.parent,
      flag: filter == .flagged)
    if let tag = selection.tag {
      if data.projects.isEmpty { store.data.projects.append(Project(name: tr("未归类"))) }
      if a.project == nil { a.project = data.children(nil).first?.id }
      a.tags.insert(tag)
    }
    extras = []
    selectedTask = a.id
    draft = a
  }

  func attach(_ input: IncomingAttachment, to id: UUID) {
    guard draft?.id == id || store.index.tasks[id] != nil else { return }
    let editing = draft?.id == id
    importing += 1
    Task { @MainActor in
      defer { importing -= 1 }
      do {
        let file = try await store.prepare(input)
        if editing && draft?.id != id {
          store.discard([file])
          return
        }
        if !editing && store.index.tasks[id] == nil {
          store.retire([file])
          return
        }
        receive(file, to: id)
      } catch {
        failedImports.append((input, id))
        store.error = error.localizedDescription
      }
    }
  }

  func receive(_ file: Attachment, to id: UUID) {
    if draft?.id == id {
      guard draft?.attachments?.contains(file) != true else { return }
      imports.append(file)
      draft?.attachments = (draft?.attachments ?? []) + [file]
    } else if let index = store.data.actions.firstIndex(where: { $0.id == id }) {
      if draft == nil && (selectedTask == nil || selectedTask == id) { selectedTask = id }
      let files = store.data.actions[index].attachments ?? []
      if !files.contains(file) { store.data.actions[index].attachments = files + [file] }
    } else {
      store.discard([file])
    }
  }

  func recoverDraft() {
    guard let record = store.readDraft(), let project = record.task.project,
      data.project(project) != nil
    else { return }
    selection = .project(project)
    filter = .all
    sidebarFolded.subtract(data.ancestors(project))
    var cursor = record.task.parent
    while let id = cursor {
      foldedTasks.remove(id)
      cursor = store.index.tasks[id]?.parent
    }
    insertAfter = record.after
    imports = record.imports
    selectedTask = record.task.id
    draft = record.task
    reveal = record.task.id
  }

  func cancel() {
    if newTask { selectedTask = nil }
    if let id = draft?.id { failedImports.removeAll { $0.1 == id } }
    draft = nil
    insertAfter = nil
    store.discard(imports)
    imports = []
  }

  @discardableResult func finish() -> Bool {
    guard let draft else { return true }
    if importing > 0 {
      store.error = tr("附件仍在导入，请稍后保存。")
      return false
    }
    if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      if !draft.note.isEmpty || draft.attachments?.isEmpty == false {
        store.error = tr("请填写任务内容，或取消本次编辑。")
        return false
      }
    } else {
      update(draft)
    }
    cancel()
    return true
  }

  func update(_ task: Action) {
    if let i = store.data.actions.firstIndex(where: { $0.id == task.id }) {
      if let old = store.data.actions[i].attachments {
        store.retire(old.filter { !(task.attachments ?? []).contains($0) })
      }
      store.data.actions[i] = task
    } else {
      store.data.insertTask(task, after: insertAfter)
    }
  }
}
