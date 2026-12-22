import SwiftUI

struct TaskVersion: Codable, Identifiable, Equatable {
  var id = UUID()
  var time = Date()
  let reason: String
  let title: String
  let note: String
  let path: String
}

final class TaskHistory {
  private let queue = DispatchQueue(label: "local.wl.FocusDesk.versions", qos: .utility)
  private let home: URL
  init(home: URL) { self.home = home.appending(path: "History") }
  private func url(_ id: UUID) -> URL { home.appending(path: id.uuidString + ".json") }
  private func read(_ id: UUID) throws -> [TaskVersion] {
    guard FileManager.default.fileExists(atPath: url(id).path) else { return [] }
    return try JSONDecoder().decode([TaskVersion].self, from: Data(contentsOf: url(id)))
  }
  func versions(_ id: UUID) throws -> [TaskVersion] { try queue.sync { try read(id) } }
  func flush() { queue.sync {} }
  func record(from old: Library, to new: Library, failed: @escaping (String) -> Void) {
    queue.async { [self] in
      do {
        let previous = Dictionary(old.actions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let recycled = Set((old.trash ?? []).map(\.id))
        let retained = Set(new.actions.map(\.id) + (new.trash ?? []).map(\.id))
        for id in recycled.subtracting(retained)
        where FileManager.default.fileExists(atPath: url(id).path) {
          try FileManager.default.removeItem(at: url(id))
        }
        for task in new.actions where previous[task.id] != task {
          try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
          var list = try read(task.id)
          func append(_ value: Action, _ reason: String, _ data: Library) {
            list.insert(
              TaskVersion(
                reason: reason, title: value.title, note: value.note,
                path: value.project.map(data.path) ?? ""), at: 0)
          }
          var reason = recycled.contains(task.id) ? "恢复" : "创建"
          if let before = previous[task.id] {
            if list.first?.title != before.title || list.first?.note != before.note {
              append(before, "修改前", old)
            }
            if before.parent != task.parent || before.project != task.project {
              reason = "移动"
            } else if before.finished != task.finished {
              reason = task.finished == nil ? "重新打开" : "完成"
            } else {
              reason = "修改"
            }
          }
          append(task, reason, new)
          try JSONEncoder().encode(Array(list.prefix(30))).write(to: url(task.id), options: .atomic)
        }
      } catch { DispatchQueue.main.async { failed(error.localizedDescription) } }
    }
  }
}

struct VersionList: View {
  let store: Store
  let id: UUID
  @State private var versions: [TaskVersion] = []
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(tr("任务历史")).font(.title2.bold())
        Spacer()
        Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Text(tr("在本机保留最近 30 条记录。恢复只替换标题和描述，可撤销。")).foregroundStyle(.secondary)
      List(versions) { item in
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(tr(item.reason)).font(.headline)
            Text(item.time.formatted(Date.FormatStyle().locale(Localization.locale)))
              .foregroundStyle(.secondary)
            Spacer()
            Button(tr("恢复文字")) {
              if let i = store.data.actions.firstIndex(where: { $0.id == id }) {
                var task = store.data.actions[i]
                task.title = item.title
                task.note = item.note
                store.data.actions[i] = task
                dismiss()
              }
            }.disabled(
              store.index.tasks[id]?.title == item.title && store.index.tasks[id]?.note == item.note
            )
          }
          Text(item.path).font(.caption).foregroundStyle(.secondary)
          Text(item.title).textSelection(.enabled)
          if !item.note.isEmpty {
            Text(item.note).foregroundStyle(.secondary).textSelection(.enabled)
          }
        }.padding(.vertical, 6)
      }.overlay { if versions.isEmpty { Text(error ?? tr("暂无历史，下一次修改后开始记录。")) } }
    }.padding(18).frame(width: 520, height: 420).onAppear {
      do { versions = try store.history.versions(id) } catch {
        self.error = error.localizedDescription
      }
    }
  }
}
