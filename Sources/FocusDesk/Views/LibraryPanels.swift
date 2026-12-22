import SwiftUI

enum Panel: String, Identifiable {
  case search, global, trash, completed, shortcuts
  var id: String { rawValue }
}

func copyText(_ text: String) {
  NSPasteboard.general.clearContents()
  NSPasteboard.general.setString(text, forType: .string)
}

struct LibraryPanel: View {
  let panel: Panel
  let store: Store
  let selection: Selection?
  let locate: (Action) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var cursor = 0
  @State private var query = ""
  @State private var everywhere = false
  @State private var restoring = Set<UUID>()
  @State private var purge = Set<UUID>()
  @State private var copied = false
  @FocusState private var focus: Bool
  var data: Library { store.index.active }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(
          panel == .trash
            ? tr("回收站")
            : panel == .completed ? tr("完成记录") : panel == .shortcuts ? tr("快捷键") : tr("查找任务")
        ).font(.title2.bold())
        Spacer()
        Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      switch panel {
      case .search, .global: search
      case .completed: completed
      case .trash: trash
      case .shortcuts: shortcuts
      }
    }.padding(20).frame(width: 590, height: 480)
  }

  private var search: some View {
    let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let results = data.matching(phrase, selection: everywhere ? nil : selection)
    return VStack {
      HStack {
        TextField(tr("标题、描述、标签或附件名称"), text: $query).textFieldStyle(.roundedBorder)
          .focused($focus).onSubmit {
            if results.indices.contains(cursor) { jump(results[cursor]) }
          }
          .onKeyPress(.downArrow) {
            cursor = min(max(0, results.count - 1), cursor + 1)
            return .handled
          }
          .onKeyPress(.upArrow) {
            cursor = max(0, cursor - 1)
            return .handled
          }
          .onChange(of: query) { cursor = 0 }
          .onChange(of: everywhere) { cursor = 0 }
        Button(tr("重置")) {
          query = ""
          everywhere = panel == .global || selection == nil
          focus = true
        }.disabled(query.isEmpty && everywhere == (panel == .global || selection == nil))
        Picker(tr("范围"), selection: $everywhere) {
          Text(selection?.tag != nil ? tr("当前标签") : tr("当前项目")).tag(false)
          Text(tr("全部项目")).tag(true)
        }.labelsHidden().pickerStyle(.segmented).fixedSize().disabled(selection == nil)
      }
      ScrollViewReader { proxy in
        List(results) { item in
          Button {
            jump(item)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              highlighted(item.title).font(.headline).lineLimit(2)
              if !phrase.isEmpty,
                let field = item.searchFields.dropFirst().first(where: {
                  $0.localizedCaseInsensitiveContains(phrase)
                })
              {
                highlighted(field).lineLimit(2)
              }
              if item.project != nil {
                Text(store.index.location(item)).font(.caption).foregroundStyle(.secondary)
              }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5).contentShape(
              Rectangle())
          }.buttonStyle(.plain).id(item.id)
            .listRowBackground(
              results.indices.contains(cursor) && results[cursor].id == item.id
                ? Color.accentColor.opacity(0.16) : Color.clear)
        }.onChange(of: results.indices.contains(cursor) ? results[cursor].id : nil) { _, id in
          if let id { proxy.scrollTo(id) }
        }
      }.overlay { if results.isEmpty { ContentUnavailableView.search(text: query) } }
      Text(tr("找到 {0} 条任务 · ↑ ↓ 选择 · 回车定位", "\(results.count)")).font(.caption).foregroundStyle(
        .secondary)
    }.onAppear {
      everywhere = panel == .global || selection == nil
      focus = true
    }
  }

  nonisolated static func snippet(_ text: String, phrase: String) -> String {
    guard !phrase.isEmpty,
      let hit = text.range(of: phrase, options: [.caseInsensitive], locale: .current)
    else { return text }
    let start =
      text.index(hit.lowerBound, offsetBy: -18, limitedBy: text.startIndex) ?? text.startIndex
    let end = text.index(hit.upperBound, offsetBy: 46, limitedBy: text.endIndex) ?? text.endIndex
    return (start == text.startIndex ? "" : "…")
      + String(text[start..<end]).replacingOccurrences(of: "\n", with: " ")
      + (end == text.endIndex ? "" : "…")
  }

  func highlighted(_ source: String) -> Text {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let text = Self.snippet(source, phrase: query)
    var value = AttributedString(text)
    if !query.isEmpty {
      var start = text.startIndex
      while start < text.endIndex,
        let range = text.range(
          of: query, options: [.caseInsensitive], range: start..<text.endIndex, locale: .current),
        !range.isEmpty, let lower = AttributedString.Index(range.lowerBound, within: value),
        let upper = AttributedString.Index(range.upperBound, within: value)
      {
        value[lower..<upper].backgroundColor = .yellow.opacity(0.42)
        start = range.upperBound
      }
    }
    return Text(value)
  }

  func jump(_ item: Action) {
    dismiss()
    locate(item)
  }

  private var completed: some View {
    let calendar = Calendar.current
    let tasks = data.matching("", selection: everywhere ? nil : selection).filter {
      $0.finished != nil
    }.sorted { $0.finished! > $1.finished! }
    let days = Dictionary(grouping: tasks) { calendar.startOfDay(for: $0.finished!) }
    let week = tasks.filter {
      calendar.isDate($0.finished!, equalTo: Date(), toGranularity: .weekOfYear)
    }
    return VStack {
      HStack {
        Toggle(tr("全部项目"), isOn: $everywhere).disabled(selection == nil).onChange(of: everywhere) {
          copied = false
        }
        Spacer()
        Button(copied ? tr("已复制") : tr("复制本周完成记录")) {
          let rows = week.map { "- [x] " + $0.title + " · " + ($0.project.map(data.path) ?? "") }
          copyText(([tr("# 本周完成记录")] + rows).joined(separator: "\n"))
          copied = true
        }.disabled(week.isEmpty)
      }
      List {
        ForEach(days.keys.sorted(by: >), id: \.self) { day in
          Section(
            calendar.isDateInToday(day)
              ? tr("今天")
              : calendar.isDateInYesterday(day)
                ? tr("昨天")
                : day.formatted(
                  Date.FormatStyle(date: .long, time: .omitted).locale(Localization.locale))
          ) {
            ForEach(days[day] ?? []) { task in
              Button {
                jump(task)
              } label: {
                HStack {
                  Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                  Text(task.title).lineLimit(2)
                  Spacer()
                  Text(task.finished!, style: .time).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
              }.buttonStyle(.plain)
            }
          }
        }
      }.overlay {
        if tasks.isEmpty { ContentUnavailableView(tr("暂无完成记录"), systemImage: "checkmark.circle") }
      }
    }
  }

  private var trash: some View {
    let items = store.data.trash ?? []
    return VStack {
      HStack {
        Text(tr("保留 30 天，恢复后可在原目录查看。")).font(.caption).foregroundStyle(.secondary)
        Button(tr("全选")) { restoring = Set(items.map(\.id)) }.disabled(items.isEmpty)
        Button(tr("恢复所选") + " (\(restoring.count))") {
          store.data.recoverSelection(restoring)
          restoring = []
        }.disabled(restoring.isEmpty)
        Spacer()
        Button(tr("清空回收站"), role: .destructive) { purge = Set(items.map(\.id)) }.disabled(
          items.isEmpty)
      }
      List(items, selection: $restoring) { entry in
        HStack {
          VStack(alignment: .leading) {
            Text(entry.task.title).font(.headline).lineLimit(2)
            Text(
              (entry.task.project.flatMap {
                store.data.project($0) == nil ? nil : store.data.path($0)
              } ?? tr("原目录已删除")) + " · "
                + entry.removed.formatted(
                  Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localization.locale)
                )
            )
            .font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          Button(tr("恢复")) { store.data.recover(entry.id) }
          Button(tr("彻底删除"), role: .destructive) { purge = [entry.id] }
        }.padding(.vertical, 5).buttonStyle(.bordered)
      }.overlay { if items.isEmpty { ContentUnavailableView(tr("回收站为空"), systemImage: "trash") } }
        .onChange(of: items.map(\.id)) { restoring.formIntersection(items.map(\.id)) }
    }.alert(
      tr("彻底删除这 {0} 条任务？", "\(purge.count)"),
      isPresented: Binding(get: { !purge.isEmpty }, set: { if !$0 { purge = [] } })
    ) {
      Button(tr("取消"), role: .cancel) {}
      Button(tr("彻底删除"), role: .destructive) { store.purge(purge) }
    } message: {
      Text(tr("同时删除没有其他任务使用的附件，清除撤销历史。此操作无法撤销。"))
    }
  }

  private var shortcuts: some View {
    let entries = [
      tr("查找当前项目 / 全部项目|⌘F / ⇧⌘F"), tr("撤销 / 重做|⌘Z / ⇧⌘Z"), tr("上一条 / 下一条|↑ / ↓"),
      tr("收起 / 展开|← / →"),
      tr("上下移动同级任务|⌘↑ / ⌘↓"), tr("增加 / 减少缩进|Tab / ⇧Tab"), tr("编辑 / 取消选择|Enter / Esc"),
      tr("新建同级 / 子任务|⇧Enter / ⇧⌘Enter"), tr("切换完成 / 标记|⌘Enter / ⇧⌘L"),
      tr("复制任务 / 移入回收站|⌘D / ⌘Delete"),
      tr("全选 / 多选 / 连选|⌘A / ⌘单击 / ⇧单击"), tr("预览附件 / 切换附件|空格 / ← →"), tr("复制并拖动|⌥拖动"),
      tr("粘贴任务清单或附件|⌘V"),
      tr("快速切换 / 返回 / 前进|⌘K / ⌘[ / ⌘]"), tr("切换侧栏 / 重命名|⌥⌘S / F2"),
      tr("复制 / 剪切 / 粘贴任务|⌘C / ⌘X / ⌘V"),
      tr("复制 Markdown / 设置标签|⇧⌘C / ⌘T"), tr("偏好设置") + "|⌘,", tr("数据与备份") + "|⇧⌘,",
    ]
    return List(entries, id: \.self) { row in
      let pair = row.components(separatedBy: "|")
      HStack {
        Text(pair[0])
        Spacer()
        Text(pair[1]).foregroundStyle(.secondary).monospacedDigit()
      }
    }
  }
}
