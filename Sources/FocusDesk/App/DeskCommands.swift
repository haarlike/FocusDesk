import SwiftUI

private struct DeskFocus: FocusedValueKey {
  typealias Value = ContentView
}
extension FocusedValues {
  var desk: ContentView? {
    get { self[DeskFocus.self] }
    set { self[DeskFocus.self] = newValue }
  }
}

/// Dispatch through the same workspace operations used by the toolbar and keyboard.
struct DeskCommands: Commands {
  @FocusedValue(\.desk) private var desk
  var body: some Commands {
    CommandGroup(replacing: .appSettings) {
      Button(tr("偏好设置…")) { desk?.dialog = .preferences }
        .keyboardShortcut(",").disabled(desk == nil)
    }
    CommandGroup(replacing: .newItem) {
      Button(tr("添加任务")) { desk?.create() }.keyboardShortcut("n")
        .disabled(desk?.selection == nil)
      Button(tr("添加项目")) { desk?.naming = Sidebar.NameEdit() }
        .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(desk == nil)
      Button(tr("从模板新建项目…")) { desk?.dialog = .templates(nil) }.disabled(desk == nil)
      Divider()
      Button(tr("导入与导出")) { desk?.showBackups(transfer: true) }.disabled(desk == nil)
    }
    CommandGroup(after: .toolbar) {
      Button(tr("切换侧栏")) { desk?.hideSidebar.toggle() }
        .keyboardShortcut("s", modifiers: [.option, .command]).disabled(desk == nil)
      if let desk {
        desk.displayOptions
      }
    }
    CommandMenu(tr("任务")) {
      Group {
        Button(tr("切换完成")) { if let desk { desk.toggle(desk.chosen, flag: false) } }
          .keyboardShortcut(.return)
        Button(tr("切换标记")) { if let desk { desk.toggle(desk.chosen, flag: true) } }
          .keyboardShortcut("l", modifiers: [.command, .shift])
        Button(tr("设置标签")) { desk?.dialog = .tags }.keyboardShortcut("t")
        Divider()
        Button(tr("增加缩进")) { desk?.adjustIndent(false) }
        Button(tr("减少缩进")) { desk?.adjustIndent(true) }
      }.disabled(desk?.selectedTask == nil)
    }
    CommandMenu(tr("工具")) {
      Group {
        Button(tr("快速记录…")) { desk?.dialog = .quick }
        Button(tr("全部附件…")) { desk?.dialog = .files }
        Button(tr("完成记录")) { desk?.panel = .completed }
        Button(tr("工作日报与周报…")) { desk?.dialog = .report }
        Divider()
        Button(tr("数据与备份")) { desk?.showBackups() }
          .keyboardShortcut(",", modifiers: [.command, .shift])
        Button(tr("回收站")) { desk?.panel = .trash }
      }.disabled(desk == nil)
    }
    CommandGroup(replacing: .help) {
      Button(tr("快捷键")) { desk?.panel = .shortcuts }.disabled(desk == nil)
    }
  }
}
