import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
  let store: Store
  @Bindable var model: BackupController
  var openTransfer = false
  let project: UUID?
  let selected: UUID?
  let restored: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var details = false
  @State private var migrate = false
  @State private var extras = false
  @State private var page = 0
  @State private var scope = ExportScope.all
  @State private var format = ExportFormat.zip
  @State private var confirming = false
  @State private var importing: Project?
  private var canSave: Bool { !store.locked && !store.saveFailed }

  var body: some View {
    VStack(spacing: 16) {
      HStack {
        Image(systemName: "externaldrive.badge.timemachine").font(.title).foregroundStyle(
          Color.accentColor)
        Text(tr("数据与备份")).font(.title2.bold())
        Spacer()
        if model.busy { ProgressView().controlSize(.small) }
        Button(tr("完成")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.busy)
      }
      Picker(tr("页面"), selection: $page) {
        Text(tr("备份设置")).tag(0)
        Text(tr("备份历史")).tag(1)
        Text(tr("导入与导出")).tag(2)
      }.labelsHidden().pickerStyle(.segmented)
      Group {
        switch page {
        case 1: history
        case 2: transfer
        default: settings
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).disabled(model.busy)
      Divider()
      HStack {
        if let error = model.failure {
          Text(error).foregroundStyle(.red).lineLimit(3).help(error).textSelection(.enabled)
        } else if model.busy {
          Text(tr("正在处理，请稍候…")).foregroundStyle(.secondary)
        } else {
          Text(
            model.message ?? (canSave ? tr("仅备份已保存的内容，附件保留原格式。") : tr("当前库不可写，请检查备份历史或导入完整 ZIP。"))
          )
          .foregroundStyle(.secondary).lineLimit(2)
        }
        Spacer()
        Button(tr("校验历史")) { model.verifyHistory() }.disabled(model.busy)
        Button(tr("立即备份")) { model.manual(store.data) }.buttonStyle(.borderedProminent).disabled(
          model.busy || !canSave)
      }
    }.padding(22).frame(width: 610, height: 530)
      .interactiveDismissDisabled(model.busy)
      .onAppear {
        if openTransfer { page = 2 }
        if model.failure == nil { model.refresh() }
      }
      .sheet(item: $model.preview) { preview in
        VStack(alignment: .leading, spacing: 14) {
          Text(tr("备份预览")).font(.title2.bold())
          Text(
            preview.record.created.formatted(
              Date.FormatStyle(date: .long, time: .standard).locale(Localization.locale)))
          Label(preview.record.summary, systemImage: "checkmark.shield").foregroundStyle(.green)
          Picker(tr("查看"), selection: $details) {
            Text(tr("项目与目录")).tag(false)
            Text(tr("任务差异与单条恢复")).tag(true)
          }.pickerStyle(.segmented).labelsHidden()
          if details {
            RestoreItems(view: preview, store: store, destination: project).disabled(!canSave)
          } else {
            List(preview.library.projects) { p in
              HStack {
                Label(preview.library.path(p.id), systemImage: "folder").lineLimit(1)
                  .truncationMode(
                    .middle)
                Spacer()
                Text(
                  tr("{0} 条直属任务", "\(preview.library.actions.filter { $0.project == p.id }.count)")
                )
                .foregroundStyle(.secondary)
                Button(tr("导入副本…")) { importing = p }.buttonStyle(.bordered).disabled(!canSave)
              }
            }.overlay {
              if preview.library.projects.isEmpty {
                Text(tr("此备份没有项目")).foregroundStyle(.secondary)
              }
            }
          }
          if preview.migration != nil { Toggle(tr("全库恢复时同时迁移历史、偏好和界面状态"), isOn: $migrate) }
          Text(tr("导入副本保留当前数据。仅完整恢复会替换整个任务库。")).font(.callout)
          HStack {
            Button(tr("关闭")) { model.preview = nil }.keyboardShortcut(.cancelAction)
            Spacer()
            if preview.record.kind != .subset {
              Button(tr("恢复此备份…")) { confirming = true }.disabled(store.saveFailed)
            }
          }
        }.padding(22).frame(width: 590, height: 490).onAppear {
          migrate = false
          details = false
        }
        .alert(
          tr("导入项目副本？"),
          isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }),
          presenting: importing
        ) { project in
          Button(tr("取消"), role: .cancel) {}
          Button(tr("导入副本")) {
            model.restore(preview, store: store, project: project.id, done: restored)
          }
        } message: { project in
          Text(tr("将「{0}」及下级任务、目录和附件导入为新的顶层项目，原项目保持不变。", "\(project.name)"))
        }
        .alert(tr("确认替换当前任务库？"), isPresented: $confirming) {
          Button(tr("取消"), role: .cancel) {}
          Button(tr("确认恢复"), role: .destructive) {
            model.restore(preview, store: store, migrate: migrate, done: restored)
          }
        } message: {
          Text(store.locked ? tr("会先保留无法读取的原始数据库文件。") : tr("恢复前将自动备份当前数据。若备份失败，恢复将停止。"))
        }
      }
  }

  private func option<T>(_ key: WritableKeyPath<BackupOptions, T>) -> Binding<T> {
    Binding(
      get: { model.options[keyPath: key] },
      set: { value in model.update({ $0[keyPath: key] = value }, store: store) })
  }

  private var settings: some View {
    Form {
      Section {
        Toggle(tr("自动备份"), isOn: option(\.automatic))
        Picker(tr("检查间隔"), selection: option(\.interval)) {
          Text(tr("每天")).tag(Int?.none)
          Text(tr("30 分钟")).tag(Optional(30))
          Text(tr("1 小时")).tag(Optional(60))
        }.disabled(!model.options.automatic)
        Picker(tr("保留每日备份"), selection: option(\.days)) {
          ForEach([7, 30, 90], id: \.self) { Text(tr("{0} 天", "\($0)")).tag($0) }
        }.disabled(!model.options.automatic)
        Toggle(tr("同时生成 Markdown 文档"), isOn: option(\.markdown))
      } footer: {
        Text(tr("定时版本保留 24 小时，此后每天保留一份。另保留近 12 个月每月一份，手动和恢复前备份长期保留。"))
      }
      Section {
        HStack {
          Text(model.engine.root.path).lineLimit(1).truncationMode(.middle).help(
            model.engine.root.path)
          Spacer()
          if model.options.destination != nil {
            Button(tr("默认")) { model.update({ $0.destination = nil }, store: store) }
          }
          Button(tr("选择目录…")) { choose(mirror: false) }
        }
        HStack {
          Text(
            model.records.first.map {
              tr("最近备份  ")
                + $0.created.formatted(
                  Date.FormatStyle(date: .numeric, time: .shortened).locale(Localization.locale))
            } ?? tr("暂无备份"))
          Spacer()
          Text(ByteCountFormatter.string(fromByteCount: model.bytes, countStyle: .file))
            .foregroundStyle(.secondary)
          Button(tr("打开目录")) { NSWorkspace.shared.open(model.engine.root) }.disabled(
            model.records.isEmpty)
        }
      } header: {
        Text(tr("备份位置"))
      }
      Section {
        HStack {
          Text(model.engine.mirror?.path ?? tr("未启用")).lineLimit(1).truncationMode(.middle).help(
            model.engine.mirror?.path ?? "")
          Spacer()
          if model.options.mirror != nil {
            Button(tr("停用")) { model.update({ $0.mirror = nil }, store: store) }
          }
          Button(tr("选择位置…")) { choose(mirror: true) }.disabled(!canSave)
        }
      } header: {
        Text(tr("单向 Markdown 镜像"))
      } footer: {
        Text(tr("保存后更新所选位置下的 FocusDesk-Markdown 专用目录。该目录会被重新生成，请勿在其中存放其他文件。"))
      }
    }.formStyle(.grouped).toggleStyle(.switch).controlSize(.small)
  }

  private var history: some View {
    List(model.records) { item in
      HStack(spacing: 12) {
        Image(systemName: item.kind == .automatic ? "clock.arrow.circlepath" : "archivebox")
          .foregroundStyle(Color.accentColor)
        VStack(alignment: .leading, spacing: 4) {
          Text(
            item.created.formatted(
              Date.FormatStyle(date: .numeric, time: .standard).locale(Localization.locale)) + " · "
              + tr(item.kind.rawValue)
          )
          .font(.headline)
          Text(item.summary).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button(tr("打开")) { NSWorkspace.shared.open(model.engine.root.appending(path: item.folder)) }
        Button(tr("预览与恢复")) { model.inspect(.history(item)) }
      }.padding(.vertical, 5).buttonStyle(.bordered)
    }.overlay {
      if model.records.isEmpty && !model.busy {
        ContentUnavailableView(
          tr("暂无备份"), systemImage: "clock.arrow.circlepath",
          description: Text(tr("点击“立即备份”保存第一个版本。"))
        )
      }
    }
  }

  private var transfer: some View {
    Form {
      Section(tr("导出")) {
        Picker(tr("范围"), selection: $scope) {
          Text(tr("全部数据")).tag(ExportScope.all)
          if let project, let p = store.data.project(project) {
            Text(tr("当前目录及下级 · ") + p.name).tag(ExportScope.project(project))
          }
          if let selected, let t = store.data.action(selected) {
            Text(tr("选中任务及子任务 · ") + t.title).tag(ExportScope.task(selected))
          }
        }.lineLimit(1)
        Picker(tr("格式"), selection: $format) {
          ForEach(ExportFormat.allCases, id: \.self) { Text(tr($0.rawValue)).tag($0) }
        }.pickerStyle(.segmented)
        Text(
          format == .json
            ? tr("可读 JSON，包含附件索引，不包含文件。")
            : format == .markdown
              ? tr("文档目录包含原始附件和相对链接。")
              : scope == .all
                ? tr("完整 ZIP 包含 JSON、Markdown 和原始附件，可在另一台 Mac 上恢复。")
                : tr("部分 ZIP 用于查看和迁移，不能覆盖整个任务库。")
        )
        .foregroundStyle(.secondary)
        if format == .zip && scope == .all { Toggle(tr("迁移包 · 包含任务历史、界面偏好及位置"), isOn: $extras) }
        Button(tr("导出…")) { export() }
      }.disabled(!canSave)
      Section(tr("从 ZIP 导入项目或恢复完整备份")) {
        Button(tr("选择 ZIP 并预览…")) {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.zip]
          if panel.runModal() == .OK, let url = panel.url { model.inspect(.zip(url)) }
        }
      }
    }.formStyle(.grouped)
  }

  private func choose(mirror: Bool) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.message =
      mirror
      ? tr("将在这里创建并管理 FocusDesk-Markdown 文件夹。") : tr("将在这里创建 FocusDesk-Backups 文件夹。旧备份保留在原位置。")
    if panel.runModal() == .OK, let url = panel.url {
      model.update({ if mirror { $0.mirror = url } else { $0.destination = url } }, store: store)
    }
  }

  private func export() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = tr("导出到此处")
    if panel.runModal() == .OK, let folder = panel.url {
      let suffix = format == .markdown ? "" : "." + format.rawValue.lowercased()
      let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
      do {
        let migration = extras && format == .zip && scope == .all ? try MigrationData(store) : nil
        model.export(
          store.data, scope: scope, format: format,
          to: folder.appending(path: "FocusDesk_\(stamp)\(suffix)"), migration: migration)
      } catch { model.failure = error.localizedDescription }
    }
  }
}
