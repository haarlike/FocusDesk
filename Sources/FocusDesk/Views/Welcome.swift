import SwiftUI

extension ContentView {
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
          guard commandsAvailable, !store.saveFailed,
            let root = store.data.addExample()
          else { return }
          filter = .all
          select(.project(root))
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
    let root = Project(name: tr("独立应用发布"), symbol: "paperplane.fill")
    let design = Project(name: tr("产品设计"), parent: root.id, color: 6)
    let release = Project(name: tr("发布准备"), parent: root.id, color: 4)
    let review = Action(
      title: tr("检查首次使用体验"), project: design.id, flag: true,
      note: tr("按 Enter 编辑，按 Tab 缩进。试试拖动任务调整顺序。"))
    let tag = tr("待确认")
    if !tags.contains(tag) { tags.append(tag) }
    projects = [root, design, release]
    actions = [
      Action(title: tr("确定应用图标"), project: design.id, finished: Date()),
      review,
      Action(title: tr("检查深色与浅色模式"), project: design.id, parent: review.id, tags: [tag]),
      Action(title: tr("测试键盘操作"), project: design.id, parent: review.id),
      Action(title: tr("录制产品演示"), project: release.id, tags: [tag], flag: true),
      Action(title: tr("撰写版本说明"), project: release.id),
      Action(title: tr("邀请朋友试用"), project: root.id),
    ]
    return root.id
  }
}
