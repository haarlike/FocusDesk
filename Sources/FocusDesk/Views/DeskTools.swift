import SwiftUI

struct NavigationHistory {
  var back: [Selection] = []
  var forward: [Selection] = []
  var recent: [Selection] = []
  var traveling = false
  mutating func record(_ old: Selection?, _ next: Selection?) {
    defer { traveling = false }
    guard let next else { return }
    recent.removeAll { $0 == next }
    recent = [next] + recent.prefix(11)
    if !traveling, let old, old != next {
      back = back.suffix(49) + [old]
      forward = []
    }
  }
}

struct TaskClipboard {
  let change: Int
  let roots: [UUID]
  let cut: Bool
}

enum DeskDialog: Identifiable {
  case jump, tags, files, report, quick
  case archive(UUID)
  case move([UUID])
  case copy(Project)
  case templates(Project?)
  case preferences
  case versions(UUID)
  var id: String { String(describing: self) }
}

struct PathButton: View {
  let name: String
  let go: () -> Void
  @State private var hover = false
  var body: some View {
    Button(name, action: go).buttonStyle(.plain)
      .foregroundStyle(hover ? Color.accentColor : .secondary)
      .underline(hover).onHover { hover = $0 }
  }
}

extension ContentView {
  func travel(forward: Bool) {
    var list = forward ? history.forward : history.back
    while let target = list.popLast() {
      guard valid(target), target != selection else { continue }
      if forward {
        history.forward = list
        if let selection { history.back.append(selection) }
      } else {
        history.back = list
        if let selection { history.forward.append(selection) }
      }
      history.traveling = true
      select(target)
      break
    }
  }

  func deskKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags) -> Bool {
    let key = event.charactersIgnoringModifiers?.lowercased()
    if flags == [.command, .option], key == "s" {
      hideSidebar.toggle()
      return true
    }
    if flags.isEmpty, event.keyCode == 120, let selection {
      sidebarFolded.subtract(data.ancestors(selection.project))
      naming = Sidebar.NameEdit(name: title, original: selection, tag: selection.tag != nil)
      return true
    }
    if flags == [.command, .shift], key == "n" {
      naming = Sidebar.NameEdit()
      return true
    }
    if flags == .command {
      if key == "k" {
        dialog = .jump
        return true
      }
      if key == "[" || key == "]" || event.keyCode == 33 || event.keyCode == 30 {
        travel(forward: key == "]" || event.keyCode == 30)
        return true
      }
      if key == "t", !chosen.isEmpty {
        dialog = .tags
        return true
      }
      if key == "v", let clip = clipboard, clip.change == NSPasteboard.general.changeCount {
        pasteClipboard(clip)
        return true
      }
    }
    guard !chosen.isEmpty, key == "c" || key == "x" else { return false }
    let ids = orderedIDs.filter(chosen.contains)
    if flags == [.command, .shift], key == "c" {
      copyText(data.taskMarkdown(ids))
      return true
    }
    guard flags == .command else { return false }
    copyText(
      ids.compactMap { store.index.tasks[$0] }.map {
        [$0.title, $0.note].filter { !$0.isEmpty }.joined(separator: "\n")
      }.joined(separator: "\n"))
    clipboard = TaskClipboard(
      change: NSPasteboard.general.changeCount, roots: data.roots(ids), cut: key == "x")
    return true
  }

  func pasteClipboard(_ clip: TaskClipboard) {
    let anchor = data.action(selectedTask)
    guard
      let project = anchor?.project ?? selection?.project
        ?? (selection?.tag == nil ? nil : data.children(nil).first?.id),
      clip.roots.allSatisfy({ store.index.tasks[$0] != nil })
    else {
      store.error = tr("请选择目标项目，并确认原任务仍然可用。")
      return
    }
    let ids = store.data.pasteBranch(
      clip.roots, moving: clip.cut, project: project, after: anchor?.id, tag: selection?.tag)
    guard let first = ids.first else {
      store.error = tr("不能将任务移入自身或其子任务。")
      return
    }
    if clip.cut { clipboard = nil }
    filter = .all
    extras = Set(ids.dropFirst())
    selectedTask = first
    reveal = first
  }
}

struct DeskTools: ViewModifier {
  let owner: ContentView
  @Binding var dialog: DeskDialog?
  func body(content: Content) -> some View {
    content.sheet(item: $dialog) { item in
      switch item {
      case .archive(let id): ArchiveReader(store: owner.store, root: id)
      case .report: ReportView(data: owner.data, project: owner.selection?.project)
      case .files:
        FileLibrary(store: owner.store) { task in
          dialog = nil
          owner.locate(task)
        }
      case .quick: QuickEntry(store: owner.store, project: owner.selection?.project)
      case .move(let ids):
        Switcher(
          data: Library(projects: owner.data.projects), recent: owner.history.recent,
          prompt: tr("移动到项目或目录")
        ) { target in
          dialog = nil
          owner.sendTo(target, ids: ids, copy: false)
        }
      case .jump:
        Switcher(data: owner.data, recent: owner.history.recent) { target in
          dialog = nil
          owner.select(target)
        }
      case .tags:
        VStack(alignment: .leading, spacing: 12) {
          Text(tr("设置标签")).font(.title2.bold())
          ScrollView {
            VStack(alignment: .leading, spacing: 8) { owner.tagItems(owner.chosen) }
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          Button(tr("完成")) { dialog = nil }.keyboardShortcut(.cancelAction)
        }.padding(20).frame(width: 300, height: 340)
      case .copy, .templates:
        ProjectSheet(store: owner.store, mode: item) { id in
          dialog = nil
          owner.select(.project(id))
        }
      case .preferences: Preferences(store: owner.store)
      case .versions(let id): VersionList(store: owner.store, id: id)
      }
    }
  }
}

struct Switcher: View {
  let data: Library
  let recent: [Selection]
  var prompt = tr("快速切换项目、目录或标签")
  let go: (Selection) -> Void
  @State private var query = ""
  @State private var index = 0
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    let all = data.projects.map { Selection.project($0.id) } + data.tags.map(Selection.tag)
    let valid = Set(all)
    let top = recent.filter(valid.contains)
    let rows = (top + all.filter { !top.contains($0) }).filter {
      query.isEmpty || name($0).localizedCaseInsensitiveContains(query)
    }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(prompt, text: $query).textFieldStyle(.plain).font(.title3).focused(
          $focused
        )
        .onSubmit { if rows.indices.contains(index) { go(rows[index]) } }
        .onKeyPress(.downArrow) {
          index = min(max(0, rows.count - 1), index + 1)
          return .handled
        }
        .onKeyPress(.upArrow) {
          index = max(0, index - 1)
          return .handled
        }
        Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Divider()
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 3) {
            ForEach(rows.indices, id: \.self) { i in
              let row = rows[i]
              Button {
                go(row)
              } label: {
                HStack {
                  Image(systemName: row.tag == nil ? "folder" : "tag").foregroundStyle(.tint)
                  Text(name(row)).lineLimit(1).truncationMode(.middle)
                  Spacer()
                  if query.isEmpty && top.contains(row) {
                    Text(tr("最近")).font(.caption).foregroundStyle(.secondary)
                  }
                }.padding(9).contentShape(Rectangle()).background(
                  Color.accentColor.opacity(index == i ? 0.15 : 0),
                  in: RoundedRectangle(cornerRadius: 7))
              }.buttonStyle(.plain).id(i)
            }
          }
        }.onChange(of: index) { proxy.scrollTo(index) }.onChange(of: query) {
          index = 0
          proxy.scrollTo(0)
        }
        .overlay { if rows.isEmpty { Text(tr("没有匹配的项目或标签")).foregroundStyle(.secondary) } }
      }
    }.padding(18).frame(width: 480, height: 360).onAppear { focused = true }
  }
  func name(_ row: Selection) -> String { row.tag ?? row.project.map(data.path) ?? "" }
}

struct ProjectSheet: View {
  let store: Store
  let mode: DeskDialog
  let created: (UUID) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var reset = false
  @State private var structure = false
  @State var name = ""
  @State private var selected: UUID?
  @State private var failure: String?
  var body: some View {
    let templates = store.data.templates ?? []
    VStack(alignment: .leading, spacing: 16) {
      switch mode {
      case .copy(let p):
        Text(tr("复制「{0}」", "\(p.name)")).font(.title2.bold()).lineLimit(2)
        Toggle(tr("仅复制目录结构"), isOn: $structure)
        Toggle(tr("将副本中的任务重置为未完成"), isOn: $reset).disabled(structure)
      case .templates(let p):
        Text(p == nil ? tr("从模板新建项目") : tr("保存目录结构为模板")).font(.title2.bold())
        if p == nil {
          if templates.isEmpty {
            Text(tr("右键项目，选择「保存为项目模板」即可添加模板。"))
          } else {
            Picker(tr("模板"), selection: $selected) {
              ForEach(templates) { item in Text(item.name).tag(Optional(item.id)) }
            }
            Button(tr("删除所选模板"), role: .destructive) {
              store.data.templates?.removeAll { $0.id == selected }
              selected = store.data.templates?.first?.id
            }
          }
        } else {
          Text(tr("只保留目录结构、图标和颜色。")).foregroundStyle(.secondary)
        }
        TextField(p == nil ? tr("项目名称") : tr("模板名称"), text: $name)
          .onSubmit(commit)
          .onAppear {
            name = p?.name ?? ""
            selected = templates.first?.id
          }
      default: EmptyView()
      }
      if let failure { Text(failure).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button(tr("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("确定"), action: commit).keyboardShortcut(.defaultAction).disabled(
          {
            if case .templates(let p) = mode {
              return clean.isEmpty || (p == nil && selected == nil)
            }
            return false
          }())
      }
    }.padding(22).frame(width: 400)
  }

  @State private var submitted = false
  private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  func commit() {
    guard !submitted else { return }
    if case .templates(let project) = mode {
      guard !clean.isEmpty, project != nil || selected != nil else { return }
    }
    do {
      var next = store.data
      var id: UUID?
      switch mode {
      case .copy(let p): id = try next.copyBranch(p.id, reset: reset, structure: structure)
      case .templates(let p):
        if let p {
          try next.saveTemplate(p.id, name: clean)
        } else if let item = (store.data.templates ?? []).first(where: { $0.id == selected }) {
          id = try next.instantiate(item, name: clean)
        }
      default: break
      }
      submitted = true
      store.data = next
      if let id { created(id) } else { dismiss() }
    } catch { failure = error.localizedDescription }
  }
}
