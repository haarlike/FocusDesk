import SwiftUI

struct RestoreItems: View {
  let view: RestorePreview
  let store: Store
  @State var destination: UUID?
  @State private var query = ""
  @State private var changes = false
  private func files(_ task: Action) -> String {
    (task.attachments ?? []).map { $0.name + " · " + $0.id.uuidString.prefix(8) }.joined(
      separator: "\n")
  }
  private func difference(_ field: String, _ before: String, _ after: String) -> some View {
    GridRow {
      Text(tr(field)).foregroundStyle(.secondary)
      Text(verbatim: before.isEmpty ? "—" : before).frame(maxWidth: .infinity, alignment: .leading)
      Text(verbatim: after.isEmpty ? "—" : after).frame(maxWidth: .infinity, alignment: .leading)
    }
  }
  var body: some View {
    let rows = TaskDifference.compare(store.data, view.library)
    let subset = view.record.kind == .subset
    let visible = rows.filter { row in
      (!subset || row.saved != nil) && (!changes || row.change != "相同")
        && (query.isEmpty
          || [row.current, row.saved].compactMap { $0 }.contains { item in
            item.searchFields.contains { $0.localizedCaseInsensitiveContains(query) }
          })
    }
    VStack(alignment: .leading) {
      HStack {
        TextField(tr("查找任务或附件"), text: $query).textFieldStyle(.roundedBorder)
        Toggle(tr("仅差异"), isOn: $changes)
        Button(tr("重置")) {
          query = ""
          changes = false
        }.disabled(query.isEmpty && !changes)
      }
      if !subset {
        Text(
          tr("全库恢复后 · ")
            + ["新增", "修改", "移除"].map { key in "\(tr(key)) \(rows.filter{$0.change==key}.count)" }
            .joined(separator: " · ")
        ).font(.caption)
      }
      Picker(tr("单条副本保存到"), selection: $destination) {
        Text(tr("新建「已恢复」项目")).tag(UUID?.none)
        ForEach(store.index.active.projects) { p in Text(store.data.path(p.id)).tag(Optional(p.id))
        }
      }
      List(visible) { row in
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(tr(row.change)).foregroundStyle(row.change == "移除" ? Color.red : Color.secondary)
              .font(
                .caption)
            Text(row.title).lineLimit(2)
            Spacer()
            if let task = row.saved {
              Button(tr("恢复为副本")) {
                store.backups.recover(
                  view, task: task, file: nil, destination: destination, store: store)
              }
            }
          }
          if let current = row.current, let saved = row.saved, current != saved {
            DisclosureGroup(tr("前后对比")) {
              Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                  Text("")
                  Text(tr("当前版本"))
                  Text(tr("备份版本"))
                }.bold()
                if current.title != saved.title { difference("任务内容", current.title, saved.title) }
                if current.project != saved.project || current.parent != saved.parent {
                  difference("项目与目录", store.data.location(current), view.library.location(saved))
                }
                if current.note != saved.note { difference("描述", current.note, saved.note) }
                if current.tags != saved.tags {
                  difference(
                    "标签", current.tags.sorted().joined(separator: ", "),
                    saved.tags.sorted().joined(separator: ", "))
                }
                if current.flag != saved.flag {
                  difference("已标记", current.flag ? "✓" : "—", saved.flag ? "✓" : "—")
                }
                if current.finished != saved.finished {
                  difference(
                    "已完成", current.finished?.formatted() ?? tr("未完成"),
                    saved.finished?.formatted() ?? tr("未完成"))
                }
                if current.attachments != saved.attachments {
                  difference("附件", files(current), files(saved))
                }
              }.font(.caption).textSelection(.enabled).padding(.vertical, 5)
            }
          }
          if let task = row.saved {
            Text(task.project.map(view.library.path) ?? "").font(.caption).foregroundStyle(
              .secondary)
            ForEach(task.attachments ?? []) { file in
              HStack {
                Label(file.name, systemImage: "paperclip").lineLimit(1)
                Spacer()
                Button(tr("找回到原任务")) {
                  store.backups.recover(
                    view, task: task, file: file, destination: nil, store: store)
                }
                .disabled(store.index.tasks[task.id] == nil)
              }
            }
          }
        }.buttonStyle(.bordered)
      }
    }
  }
}
