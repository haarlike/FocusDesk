import ServiceManagement
import SwiftUI

struct StorageReport {
  var bytes: Int64 = 0
  var count = 0
  var issues: [String] = []

  static func inspect(_ data: Library, home: URL) throws -> Self {
    var report = Self()
    var paths = Set<String>()
    for file in try data.checkedFiles() {
      let url = file.location(in: home)
      paths.insert(url.standardizedFileURL.path)
      do {
        try BackupFormat.checkPath(url, under: home)
        try BackupFormat.regular(url)
      } catch { report.issues.append(tr("缺失或不可读 · ") + file.name) }
    }
    let fm = FileManager.default
    let folder = home.appending(path: "Attachments")
    if let files = fm.enumerator(
      at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
      options: .skipsHiddenFiles)
    {
      for case let url as URL in files {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true else { continue }
        report.bytes += Int64(values.fileSize ?? 0)
        report.count += 1
        if !paths.contains(url.standardizedFileURL.path) {
          report.issues.append(tr("未引用 · ") + url.lastPathComponent)
        }
      }
    }
    return report
  }
}

struct Preferences: View {
  @AppStorage("captureKey") private var captureKey = -1
  @AppStorage("showProgress") private var showProgress = true
  let store: Store
  @Environment(\.dismiss) private var dismiss
  @AppStorage("appearance") private var appearance = 0
  @AppStorage("strikeFinished") private var strikeFinished = true
  @AppStorage("theme") private var theme = 0
  @AppStorage("taskFont") private var font = 15
  @AppStorage("rowSpace") private var gap = 0
  @AppStorage("dimFinished") private var dim = 1.0
  @AppStorage("showTaskNumbers") private var numbers = false
  @AppStorage("continuous") private var continuous = false
  @AppStorage("appendAtEnd") private var append = false
  @AppStorage("hideDividers") private var hide = false
  @AppStorage("thumbnail") private var thumb = 120
  @AppStorage("quickLook") private var quick = false
  @AppStorage("quitOnClose") private var quit = false
  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var report: StorageReport?
  @State private var message = ""
  var body: some View {
    VStack {
      HStack {
        Text(tr("偏好设置")).font(.title2.bold())
        Spacer()
        Button(tr("完成")) { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(.horizontal, 20).padding(.top, 16)
      Form {
        Section(tr("外观")) {
          LanguagePicker()
          Picker(tr("外观"), selection: $appearance) {
            Text(tr("跟随系统")).tag(0)
            Text(tr("浅色")).tag(1)
            Text(tr("深色")).tag(2)
          }.pickerStyle(.segmented)
          HStack {
            Text(tr("主题色"))
            Spacer()
            Button {
              theme = 9
            } label: {
              Image(systemName: theme == 9 ? "checkmark.circle.fill" : "circle.lefthalf.filled")
                .font(.system(size: 22)).foregroundStyle(Color(nsColor: .controlAccentColor))
            }.buttonStyle(.plain).help(tr("跟随系统")).accessibilityLabel(tr("跟随系统"))
            ForEach(TagPalette.colors.indices, id: \.self) { i in
              Button {
                theme = i
              } label: {
                Circle().fill(TagPalette.colors[i]).frame(width: 22, height: 22)
                  .overlay {
                    if theme == i {
                      Image(systemName: "checkmark").foregroundStyle(.white).font(.caption.bold())
                    }
                  }
              }.buttonStyle(.plain).help(TagPalette.labels[i]).accessibilityLabel(
                TagPalette.labels[i]
              ).accessibilityAddTraits(theme == i ? .isSelected : [])
            }
          }
        }
        Section(tr("任务列表")) {
          Stepper(tr("标题字号  {0} pt", "\(font)"), value: $font, in: 12...21)
          Stepper(tr("额外行距  {0} pt", "\(gap)"), value: $gap, in: 0...12, step: 2)
          Slider(value: $dim, in: 0.4...1, step: 0.1) {
            Text(tr("已完成标题不透明度  {0}%", "\(Int((100*dim).rounded()))"))
          }
          Toggle(tr("显示编号"), isOn: $numbers)
          Toggle(tr("已完成任务删除线"), isOn: $strikeFinished)
          Toggle(tr("隐藏任务分割线"), isOn: $hide)
        }
        Section(tr("录入")) {
          Toggle(tr("子任务进度"), isOn: $showProgress)
          Toggle(tr("连续录入新任务"), isOn: $continuous)
          Toggle(tr("用加号或 ⌘N 新建时始终追加到末尾"), isOn: $append)
          Text(tr("连续录入时按回车保存并新建下一条，空行回车结束。⇧Enter 仍可在编辑时换行。")).font(.caption).foregroundStyle(
            .secondary)
        }
        Section(tr("附件")) {
          Picker(tr("缩略图"), selection: $thumb) {
            Text(tr("小")).tag(64)
            Text(tr("中")).tag(96)
            Text(tr("大")).tag(120)
          }
          Toggle(tr("默认使用系统快速查看"), isOn: $quick)
        }
        Section(tr("通用")) {
          Picker(tr("快速记录全局快捷键"), selection: $captureKey) {
            Text(tr("关闭")).tag(-1)
            Text("⌥⌘N").tag(45)
            Text("⌥⌘J").tag(38)
            Text("⌥⌘K").tag(40)
          }.onChange(of: captureKey) { old, new in
            if !CaptureKey.shared.register(new) {
              captureKey = old
              message = tr("快捷键已被占用")
            }
          }

          Toggle(tr("关闭主窗口时退出应用"), isOn: $quit)
          Toggle(
            tr("登录时启动"),
            isOn: Binding(
              get: { login },
              set: { value in
                do {
                  if value {
                    try SMAppService.mainApp.register()
                  } else {
                    try SMAppService.mainApp.unregister()
                  }
                  login = SMAppService.mainApp.status == .enabled
                  if SMAppService.mainApp.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                  }
                } catch { message = error.localizedDescription }
              })
          ).disabled(CommandLine.arguments.contains("--demo"))
        }
        Section(tr("本地数据")) {
          Button(tr("在访达中打开数据目录")) { NSWorkspace.shared.open(store.backups.home) }
          Text(store.backups.home.path).font(.caption).textSelection(.enabled)
          if let report {
            Text(
              tr("{0} 个附件 · ", "\(report.count)")
                + ByteCountFormatter.string(fromByteCount: report.bytes, countStyle: .file))
            Text(
              report.issues.isEmpty
                ? tr("未发现缺失或未引用的附件")
                : tr("发现 {0} 项异常，仅检查，不删除文件。撤销记录可能仍在使用未引用文件。", "\(report.issues.count)")
            ).font(.caption)
            ForEach(Array(report.issues.prefix(30).enumerated()), id: \.offset) { _, issue in
              Text(issue).font(.caption).textSelection(.enabled)
            }
          } else if message.isEmpty {
            ProgressView(tr("检查附件…"))
          }
          Button(tr("自动备份与完整性检查…")) {
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
              store.flush()
              store.backups.presented = true
            }
          }
          if !message.isEmpty { Text(message).foregroundStyle(.red) }
        }
      }.formStyle(.grouped)
    }.frame(width: 510, height: 535).task {
      let data = store.data
      let home = store.backups.home
      do {
        report = try await Task.detached(priority: .utility) {
          try StorageReport.inspect(data, home: home)
        }.value
      } catch { message = error.localizedDescription }
    }
  }
}

struct LanguagePicker: View {
  var body: some View {
    @Bindable var localization = Localization.shared
    Picker(selection: $localization.language) {
      ForEach(AppLanguage.allCases) { language in Text(verbatim: language.name).tag(language) }
    } label: {
      Label(tr("语言"), systemImage: "globe")
    }.accessibilityIdentifier("interfaceLanguage")
  }
}

struct LanguageMenu: View {
  var body: some View {
    Menu {
      LanguagePicker().pickerStyle(.inline).labelsHidden()
    } label: {
      Label(tr("语言") + " · " + Localization.current.name, systemImage: "globe")
    }
  }
}
