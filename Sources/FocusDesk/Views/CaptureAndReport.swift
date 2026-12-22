import Carbon.HIToolbox
import SwiftUI

@MainActor final class CaptureKey {
  static let shared = CaptureKey()
  private var key: EventHotKeyRef?
  private var handler: EventHandlerRef?
  func register(_ code: Int) -> Bool {
    if let key {
      UnregisterEventHotKey(key)
      self.key = nil
    }
    guard code >= 0 else { return true }
    if handler == nil {
      var spec = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      let result = InstallEventHandler(
        GetApplicationEventTarget(),
        { _, event, _ in
          var id = EventHotKeyID()
          guard
            GetEventParameter(
              event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
              nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x4644_4350
          else { return OSStatus(eventNotHandledErr) }
          DispatchQueue.main.async {
            NotificationCenter.default.post(name: .captureAction, object: nil)
          }
          return noErr
        }, 1, &spec, nil, &handler)
      guard result == noErr else { return false }
    }
    return RegisterEventHotKey(
      UInt32(code), UInt32(cmdKey | optionKey), EventHotKeyID(signature: 0x4644_4350, id: 1),
      GetApplicationEventTarget(), 0, &key) == noErr
  }
}
extension Notification.Name { static let captureAction = Notification.Name("FocusDesk.capture") }
struct QuickEntry: View {
  let store: Store
  let project: UUID?
  @Environment(\.dismiss) var dismiss
  @State private var title = ""
  @State private var note = ""
  @State private var folder: UUID?
  @State private var files: [Attachment] = []
  @State private var waiting = 0
  @State private var error = ""
  @FocusState private var focus: Bool
  func add(_ input: IncomingAttachment) {
    waiting += 1
    Task { @MainActor in
      defer { waiting -= 1 }
      do {
        let file = try await store.prepare(input)
        if !files.contains(file) { files.append(file) }
      } catch { self.error = error.localizedDescription }
    }
  }
  var body: some View {
    let projects = store.index.active.projects
    VStack(alignment: .leading, spacing: 12) {
      Text(tr("快速记录")).font(.headline)
      TextField(tr("任务内容"), text: $title).textFieldStyle(.roundedBorder).focused($focus)
      TextField(tr("备注"), text: $note, axis: .vertical).lineLimit(2...6).textFieldStyle(
        .roundedBorder)
      Picker(tr("保存到"), selection: $folder) {
        if projects.isEmpty { Text(tr("未归类")).tag(UUID?.none) }
        ForEach(projects) { p in Text(store.data.path(p.id)).tag(Optional(p.id)) }
      }
      if !files.isEmpty {
        Text(files.map(\.name).joined(separator: Localization.listSeparator)).lineLimit(3)
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        Button(tr("添加附件…")) {
          let panel = NSOpenPanel()
          panel.allowsMultipleSelection = true
          if panel.runModal() == .OK { for url in panel.urls { add(.file(url)) } }
        }
        if waiting > 0 { ProgressView().controlSize(.small) }
        Spacer()
        Button(tr("取消")) {
          store.discard(files)
          dismiss()
        }.keyboardShortcut(.cancelAction).disabled(waiting > 0)
        Button(tr("创建")) {
          var next = store.data
          var id = folder
          if id == nil {
            let p = Project(name: tr("未归类"))
            next.projects.insert(p, at: 0)
            id = p.id
          }
          next.actions.append(
            Action(title: title, project: id, note: note, attachments: files.isEmpty ? nil : files))
          store.data = next
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(
          title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || waiting > 0
            || store.locked || (!projects.isEmpty && folder == nil))
      }
    }.padding(20).frame(width: 460).interactiveDismissDisabled()
      .modifier(AttachmentDrop(receive: add, failed: { error = $0 }))
      .onAppear {
        folder = project ?? projects.first?.id
        focus = true
      }
  }
}
extension Library {
  func report(
    project: UUID?, start: Date, end: Date, notes: Bool, pending: Bool,
    calendar: Calendar = .current
  ) -> String {
    let lower = calendar.startOfDay(for: start)
    let upper = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end))!
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    let days =
      formatter.string(from: start)
      + (calendar.isDate(start, inSameDayAs: end)
        ? tr(" 工作日报") : tr(" 至 ") + formatter.string(from: end) + tr(" 工作报告"))
    var lines = ["# " + days]
    var done = 0
    var open = 0
    let groups = Dictionary(grouping: actions, by: \.project)
    for p in projects
    where project == nil || p.id == project || (project.map(ancestors(p.id).contains) ?? false) {
      let rows = groups[p.id] ?? []
      let completed = rows.filter { $0.finished.map { lower <= $0 && $0 < upper } ?? false }
      let remaining = pending ? rows.filter { $0.finished == nil } : []
      if completed.isEmpty && remaining.isEmpty { continue }
      lines += ["", "## " + path(p.id)]
      done += completed.count
      open += remaining.count
      for group in [completed, remaining] where !group.isEmpty {
        lines += ["", group[0].finished == nil ? tr("### 当前未完成") : tr("### 已完成")]
        for item in group {
          lines.append(
            (item.finished == nil ? "- [ ] " : "- [x] ")
              + item.title.replacingOccurrences(of: "\n", with: "\n  "))
          if notes && !item.note.isEmpty {
            lines.append("  " + item.note.replacingOccurrences(of: "\n", with: "\n  "))
          }
        }
      }
    }
    lines.append(tr("\n共完成 {0} 项", "\(done)") + (pending ? tr("，当前未完成 {0} 项", "\(open)") : ""))
    return lines.joined(separator: "\n")
  }
}
struct ReportView: View {
  let data: Library
  @State var project: UUID?
  @Environment(\.dismiss) var dismiss
  @State private var start = Date()
  @State private var end = Date()
  @State private var notes = false
  @State private var pending = true
  @State private var status = ""
  var body: some View {
    let text = data.report(project: project, start: start, end: end, notes: notes, pending: pending)
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(tr("工作报告")).font(.title2.bold())
        Spacer()
        Button(tr("今天")) {
          start = Date()
          end = start
        }
        Button(tr("本周")) {
          end = Date()
          start = Calendar.current.dateInterval(of: .weekOfYear, for: end)?.start ?? end
        }
        Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      HStack {
        DatePicker(tr("从"), selection: $start, in: ...end, displayedComponents: .date)
        DatePicker(tr("到"), selection: $end, in: start..., displayedComponents: .date)
        Picker(tr("范围"), selection: $project) {
          Text(tr("全部活动项目")).tag(UUID?.none)
          ForEach(data.projects) { p in Text(data.path(p.id)).tag(Optional(p.id)) }
        }.labelsHidden()
      }
      HStack {
        Toggle(tr("包含备注"), isOn: $notes)
        Toggle(tr("包含当前未完成任务"), isOn: $pending)
      }
      ScrollView {
        Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding()
      }.background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
      HStack {
        Text(status)
        Spacer()
        Button(tr("复制 Markdown")) {
          copyText(text)
          status = tr("已复制")
        }
        Button(tr("导出…")) {
          let panel = NSSavePanel()
          panel.nameFieldStringValue = tr("工作报告.md")
          if panel.runModal() == .OK, let url = panel.url {
            do {
              try text.write(to: url, atomically: true, encoding: .utf8)
              status = tr("已导出")
            } catch { status = error.localizedDescription }
          }
        }
      }
    }.padding(20).frame(width: 640, height: 500)
  }
}
