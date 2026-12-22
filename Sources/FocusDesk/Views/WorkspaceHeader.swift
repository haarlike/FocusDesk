import SwiftUI

extension ContentView {
  var commandsAvailable: Bool {
    draft == nil && naming == nil && importing == 0 && dialog == nil && panel == nil
      && !store.backups.presented && quickFile == nil && pasted == nil && pending.isEmpty
      && pendingTag == nil
      && store.error == nil && !store.locked
  }

  func showBackups(transfer: Bool = false) {
    store.flush()
    store.workspace.save(stateSnapshot, immediately: true)
    openTransfer = transfer
    store.backups.presented = true
  }

  func adjustIndent(_ out: Bool) {
    guard let selectedTask else { return }
    if chosen.count > 1 { batchIndent(out) } else { indentTask(selectedTask, out: out) }
  }

  @ViewBuilder var workspaceTools: some View {
    Button {
      panel = .search
    } label: {
      Label(tr("搜索"), systemImage: "magnifyingglass")
    }.help(tr("搜索 ⌘F")).disabled(!commandsAvailable)
    optionsMenu
    Button {
      showBackups()
    } label: {
      Label(
        tr("数据与备份"),
        systemImage: store.backups.failure == nil
          ? "externaldrive.badge.timemachine" : "exclamationmark.triangle")
    }.help(store.backups.failure ?? tr("数据与备份") + " ⇧⌘,")
      .disabled(draft != nil || naming != nil || importing > 0)
  }

  var workspaceHeader: some View {
    HStack {
      Button {
        hideSidebar.toggle()
      } label: {
        Image(systemName: "sidebar.left")
      }.buttonStyle(.plain).help(tr("切换侧栏 ⌥⌘S")).accessibilityLabel(tr("切换侧栏"))
      HStack(spacing: 8) {
        outlineTitle
        if let id = selection?.project, let total = store.index.total[id], total > 0 {
          Text("\(total - (store.index.remaining[id] ?? 0)) / \(total)").font(
            .caption.monospacedDigit()
          ).foregroundStyle(.secondary).fixedSize().help(tr("已完成 / 全部"))
        }
      }.frame(minWidth: 165, alignment: .leading)
      Spacer()
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 14) {
          numberToggle
          filterControl.pickerStyle(.segmented)
        }.fixedSize()
        HStack(spacing: 12) {
          Image(systemName: "list.number").foregroundStyle(.secondary).help(tr("显示编号"))
          numberToggle.labelsHidden()
          filterControl.pickerStyle(.menu).frame(width: 135)
        }
      }
    }.padding(.horizontal, 22).padding(.vertical, 17)
  }
  private var numberToggle: some View {
    Toggle(tr("显示编号"), isOn: $showNumbers)
      .toggleStyle(.switch).controlSize(.small).help(tr("显示编号"))
  }

  @ViewBuilder var undoNotice: some View {
    if let notice,
      notice.revision == store.revision && store.canUndo && commandsAvailable && !store.saveFailed
    {
      HStack(spacing: 12) {
        Text(notice.message)
        Button(tr("撤销    ⌘Z")) {
          guard store.revision == notice.revision else { return }
          store.replay(redo: false)
        }.buttonStyle(.link)
      }
      .padding(.horizontal, 16).padding(.vertical, 9)
      .background(.regularMaterial, in: Capsule()).shadow(
        color: .black.opacity(0.1), radius: 5, y: 2
      )
      .padding(.bottom, 14)
      .task(id: notice.revision) {
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
        if self.notice?.revision == notice.revision { self.notice = nil }
      }
    }
  }

  private var filterControl: some View {
    Picker(
      tr("筛选"),
      selection: Binding(
        get: { filter },
        set: { next in
          if finish() {
            selectedTask = nil
            filter = next
          }
        })
    ) {
      ForEach(Filter.allCases, id: \.self) { Text(tr($0.rawValue)) }
    }.labelsHidden()
  }

  private var outlineTitle: some View {
    let ancestors = data.ancestors(selection?.project).reversed()
    return HStack(spacing: 6) {
      if !ancestors.isEmpty {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 5) {
            ForEach(Array(ancestors), id: \.self) { id in
              PathButton(name: data.project(id)?.name ?? "") { select(.project(id)) }
              Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }
          }.fixedSize()
          Menu("…") {
            ForEach(Array(ancestors), id: \.self) { id in
              Button(data.project(id)?.name ?? "") { select(.project(id)) }
            }
          }.fixedSize()
        }
      }
      Text(title).font(.title2.bold()).layoutPriority(1)
    }
    .lineLimit(1)
    .help(selection?.project.map(data.path) ?? title).contextMenu {
      Button(tr("复制完整路径")) { copyText(selection?.project.map(data.path) ?? title) }
    }
  }

}
