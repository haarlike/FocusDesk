import SwiftUI

extension ContentView {
  func addSampleProject() {
    guard commandsAvailable, !store.saveFailed,
      let root = store.data.addExample()
    else { return }
    filter = .all
    select(.project(root))
    selectedTask = store.data.actions.first(where: { $0.flag })?.id
  }

  var welcome: some View {
    VStack(spacing: 16) {
      Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
        .accessibilityHidden(true)
      Text("FocusDesk").font(.system(size: 28, weight: .bold))
      Text(tr("项目、任务和附件都保存在这台 Mac 上。"))
        .foregroundStyle(.secondary).multilineTextAlignment(.center)
      Button(tr("创建第一个项目")) { naming = Sidebar.NameEdit() }
        .buttonStyle(.borderedProminent).controlSize(.large).disabled(naming != nil)
      HStack(spacing: 20) {
        Button(tr("添加示例项目")) {
          addSampleProject()
        }.disabled(!commandsAvailable || store.saveFailed)
        Button(tr("导入与导出")) { showBackups(transfer: true) }.disabled(!commandsAvailable)
      }.buttonStyle(.link)
    }.padding(24)
  }
}

extension Library {
  /// Insert the entire example as one undoable change. Never replace existing data.
  mutating func addExample() -> UUID? {
    guard projects.isEmpty, actions.isEmpty else { return nil }
    let root = Project(name: tr("FocusDesk 修复版"), symbol: "paperplane.fill")
    let preview = Project(name: tr("附件预览"), parent: root.id, color: 6)
    let release = Project(name: tr("发布准备"), parent: root.id, color: 4)
    let review = Action(
      title: tr("修复 ⌘A 误选所有任务的问题"), project: preview.id, flag: true,
      note: tr("预览附件 → 另存为 → 点击文件名 → 按 ⌘A。应只选中文件名，预览保持打开。") + "\n\n"
        + tr("试试把“撰写版本说明”拖到“发布修复版”中央，再按 ⌘Z 撤销。"))
    let tag = tr("待确认")
    if !tags.contains(tag) { tags.append(tag) }
    projects = [root, preview, release]
    actions = [
      Action(title: tr("复现另存为时的快捷键冲突"), project: preview.id, finished: Date()),
      review,
      Action(title: tr("用 PNG 和 RTF 附件回归测试"), project: preview.id, parent: review.id, tags: [tag]),
      Action(title: tr("关闭预览后检查任务全选"), project: preview.id, parent: review.id),
      Action(title: tr("发布修复版"), project: release.id, tags: [tag], flag: true),
      Action(title: tr("撰写版本说明"), project: release.id),
      Action(title: tr("请反馈者验证修复效果"), project: root.id),
    ]
    return root.id
  }
}
