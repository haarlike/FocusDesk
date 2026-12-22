import SwiftUI

extension ContentView {
  var orderedIDs: [UUID] {
    _ = sections
    return store.tree.ids
  }
  var chosen: Set<UUID> {
    guard let selectedTask else { return [] }
    return extras.union([selectedTask])
  }
  var stateSnapshot: WorkspaceState {
    WorkspaceState(
      selection: selection, selected: newTask ? nil : selectedTask, filter: filter,
      foldedTasks: foldedTasks, foldedFolders: foldedFolders, sidebar: sidebarFolded,
      positions: positions, compact: compact)
  }
  func restoreState() {
    let saved = store.workspace.load()
    selection =
      valid(saved.selection) ? saved.selection : data.children(nil).first.map { .project($0.id) }
    filter = saved.filter
    foldedTasks = saved.foldedTasks
    foldedFolders = saved.foldedFolders
    sidebarFolded = saved.sidebar
    positions = saved.positions
    compact = saved.compact
    if let id = saved.selected, visibleIDs.contains(id) { selectedTask = id }
  }
  func valid(_ target: Selection?) -> Bool {
    data.project(target?.project) != nil || target?.tag.map(data.tags.contains) == true
  }
  func locate(_ task: Action) {
    guard let project = task.project else { return }
    select(.project(project))
    filter = .all
    sidebarFolded.subtract(data.ancestors(project))
    var id = task.parent
    while let parent = id {
      foldedTasks.remove(parent)
      id = store.index.tasks[parent]?.parent
    }
    selectedTask = task.id
    reveal = task.id
  }

  func choose(_ id: UUID) {
    let flags = (NSApp.currentEvent?.modifierFlags ?? []).union(NSEvent.modifierFlags).union(
      clickFlags)
    if flags.contains(.shift), let start = selectedTask {
      let ids = orderedIDs
      if let a = ids.firstIndex(of: start), let b = ids.firstIndex(of: id) {
        extras = Set(ids[min(a, b)...max(a, b)]).subtracting([start])
      }
    } else if flags.contains(.command) {
      if selectedTask == id {
        selectedTask = extras.popFirst()
      } else if selectedTask == nil {
        selectedTask = id
      } else if !extras.insert(id).inserted {
        extras.remove(id)
      }
    } else {
      extras = []
      selectedTask = selectedTask == id ? nil : id
    }
  }

  func mutate(_ ids: Set<UUID>, _ change: (inout Action) -> Void) {
    var library = store.data
    for i in library.actions.indices where ids.contains(library.actions[i].id) {
      change(&library.actions[i])
    }
    store.data = library
  }

  func toggle(_ ids: Set<UUID>, flag: Bool) {
    let all = ids.allSatisfy { id in
      flag ? store.index.tasks[id]?.flag == true : store.index.tasks[id]?.finished != nil
    }
    let now = Date()
    mutate(ids) { task in
      if flag { task.flag = !all } else { task.finished = all ? nil : now }
    }
  }

  func duplicate(_ id: UUID) {
    guard finish() else { return }
    extras = []
    selectedTask = store.data.duplicate(id)
    reveal = selectedTask
  }
  func newChild(_ task: Action) {
    guard finish() else { return }
    foldedTasks.remove(task.id)
    create(task.project)
    draft?.parent = task.id
  }
  func pasteRows(_ split: Bool) {
    guard let text = pasted, let selection else { return }
    pasted = nil
    let anchor = data.action(selectedTask)
    var library = store.data
    var template = Action(
      title: "", project: anchor?.project ?? selection.project, parent: anchor?.parent,
      flag: filter == .flagged)
    if let tag = selection.tag {
      template.tags.insert(tag)
      if template.project == nil {
        if let first = data.children(nil).first {
          template.project = first.id
        } else {
          let other = Project(name: tr("未归类"))
          library.projects.append(other)
          template.project = other.id
        }
      }
    }
    let ids = library.pasteTasks(text, template: template, after: anchor?.id, split: split)
    guard let last = ids.last else { return }
    store.data = library
    filter = .all
    extras = []
    selectedTask = last
    reveal = last
  }

  func navigate(_ code: UInt16, command: Bool) {
    let rows = orderedIDs
    let down = code == 125
    guard let current = selectedTask, let item = data.action(current) else {
      selectedTask = down ? rows.first : rows.last
      reveal = selectedTask
      return
    }
    let siblings =
      command
      ? rows.filter {
        guard let other = store.index.tasks[$0] else { return false }
        return other.parent == item.parent && other.project == item.project
      } : rows
    guard let i = siblings.firstIndex(of: current) else { return }
    let delta = i + (down ? 1 : -1)
    guard siblings.indices.contains(delta) else { return }
    extras = []
    if command {
      store.data.moveTask(current, relativeTo: siblings[delta], position: down ? .after : .before)
    } else {
      selectedTask = siblings[delta]
    }
    reveal = selectedTask
  }

  func taskShortcut(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
    let key = event.charactersIgnoringModifiers?.lowercased()
    let code = event.keyCode
    let enter = code == 36 || code == 76
    if flags == .command || flags == [.command, .shift] {
      if key == "f" {
        panel = flags.contains(.shift) ? .global : .search
        return true
      }
      if key == "z" {
        store.replay(redo: flags.contains(.shift))
        return true
      }
    }
    if flags.isEmpty && code == 53 {
      selectedTask = nil
      extras = []
      return true
    }
    if (flags.isEmpty || flags == .command) && (code == 125 || code == 126) {
      navigate(code, command: flags == .command)
      return true
    }
    if flags == .command && key == "a" {
      let ids = orderedIDs
      selectedTask = ids.first
      extras = Set(ids.dropFirst())
      return true
    }
    if flags == .command && key == "v", selection != nil,
      let text = NSPasteboard.general.string(forType: .string),
      text.components(separatedBy: .newlines).filter({ !$0.isEmpty }).count > 1
    {
      pasted = text
      return true
    }
    guard let id = selectedTask, let task = store.index.tasks[id] else { return false }
    if flags == [.command, .shift] {
      if enter {
        newChild(task)
        return true
      }
      if key == "l" {
        toggle(chosen, flag: true)
        return true
      }
    }
    if flags == .command {
      if enter {
        toggle(chosen, flag: false)
        return true
      }
      if key == "d" {
        if chosen.count > 1 { batchCopy() } else { duplicate(id) }
        return true
      }
      if code == 51 || code == 117 {
        pending = chosen
        return true
      }
    }
    if flags.isEmpty {
      if code == 123 || code == 124 {
        if code == 123 { foldedTasks.insert(id) } else { foldedTasks.remove(id) }
        return true
      }
      if code == 49, let file = task.attachments?.first {
        quickFile = file
        return true
      }
    }
    return false
  }

  @ViewBuilder var batchBar: some View {
    if chosen.count > 1 && draft == nil {
      HStack(spacing: 12) {
        Text(tr("已选 {0} 项", "\(chosen.count)")).font(.headline)
        Button {
          toggle(chosen, flag: false)
        } label: {
          Image(systemName: "checkmark.circle")
        }.help(tr("切换完成"))
        Button {
          toggle(chosen, flag: true)
        } label: {
          Image(systemName: "flag")
        }.help(tr("切换标记"))
        Menu(tr("标签")) { tagItems(chosen) }.fixedSize()
        Menu(tr("整理")) {
          Button(tr("增加缩进")) { batchIndent(false) }
          Button(tr("减少缩进")) { batchIndent(true) }
          Button(tr("创建副本")) { batchCopy() }
          Button(tr("展开")) { foldedTasks.subtract(chosen) }
          Button(tr("折叠")) { foldedTasks.formUnion(chosen) }
        }.fixedSize()
        Menu(tr("移动")) {
          Button(tr("搜索目录…")) { dialog = .move(orderedIDs.filter(chosen.contains)) }
          ForEach(data.projects) { p in
            Button(data.path(p.id)) {
              sendTo(.project(p.id), ids: orderedIDs.filter(chosen.contains), copy: false)
            }
          }
        }.fixedSize()
        Button(role: .destructive) {
          pending = chosen
        } label: {
          Image(systemName: "trash")
        }
        Button {
          selectedTask = nil
          extras = []
        } label: {
          Image(systemName: "xmark.circle.fill")
        }
      }.buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule()).shadow(
          color: .black.opacity(0.12), radius: 6, y: 2
        ).padding(8)
    }
  }
  @ViewBuilder func tagItems(_ ids: Set<UUID>) -> some View {
    if data.tags.isEmpty { Text(tr("请先在侧栏新建标签")) }
    ForEach(data.tags, id: \.self) { tag in
      let marked = ids.allSatisfy { store.index.tasks[$0]?.tags.contains(tag) == true }
      Button {
        mutate(ids) { task in
          if marked { task.tags.remove(tag) } else { task.tags.insert(tag) }
        }
      } label: {
        if marked { Label(tag, systemImage: "checkmark") } else { Text(tag) }
      }
    }
  }

  @ViewBuilder var displayOptions: some View {
    Toggle(tr("紧凑模式"), isOn: $compact)
    Menu(tr("任务显示")) {
      Toggle(tr("层级连接线"), isOn: $guides)
      Toggle(tr("已完成任务沉底"), isOn: $sink)
      Toggle(tr("完成时折叠子任务"), isOn: $foldDone)
    }
    Button(tr("展开全部")) {
      foldedTasks = []
      foldedFolders = []
    }
    Button(tr("折叠全部")) {
      foldedTasks = Set(data.actions.map(\.id))
      foldedFolders = Set(data.projects.map(\.id))
    }
  }

  @ViewBuilder var optionsMenu: some View {
    Menu {
      Button(tr("返回    ⌘[")) { travel(forward: false) }.disabled(
        !history.back.contains(where: valid))
      Button(tr("前进    ⌘]")) { travel(forward: true) }.disabled(
        !history.forward.contains(where: valid))
      Button(tr("快速切换    ⌘K")) { dialog = .jump }
      Button(tr("从模板新建项目…")) { dialog = .templates(nil) }
      Button(tr("快速记录…")) { dialog = .quick }
      Button(tr("全部附件…")) { dialog = .files }.disabled(importing > 0)
      Menu(tr("工作报告")) {
        Button(tr("完成记录")) { panel = .completed }
        Button(tr("工作日报与周报…")) { dialog = .report }
      }
      Divider()
      Button(tr("查找当前项目    ⌘F")) { panel = .search }
      Button(tr("搜索全部项目    ⇧⌘F")) { panel = .global }
      Divider()
      Button(tr("撤销    ⌘Z")) { store.replay(redo: false) }.disabled(!store.canUndo)
      Button(tr("重做    ⇧⌘Z")) { store.replay(redo: true) }.disabled(!store.canRedo)
      Divider()
      displayOptions
      Divider()
      Button(tr("回收站")) { panel = .trash }
      Button(tr("快捷键")) { panel = .shortcuts }
      Divider()
      Button {
        dialog = .preferences
      } label: {
        Label(tr("偏好设置…"), systemImage: "gearshape")
      }
      LanguageMenu()
    } label: {
      Label(tr("更多操作"), systemImage: "ellipsis.circle")
    }.disabled(draft != nil || naming != nil || importing > 0)
  }
}
