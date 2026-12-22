import SwiftUI
import UniformTypeIdentifiers

extension Store {
  func removeAttachments(_ ids: Set<UUID>, from taskID: UUID) {
    guard !locked, let i = data.actions.firstIndex(where: { $0.id == taskID }),
      let files = data.actions[i].attachments
    else { return }
    let removed = files.filter { ids.contains($0.id) }
    guard !removed.isEmpty else { return }
    retire(removed)
    data.actions[i].attachments = files.filter { !ids.contains($0.id) }
  }

  func renamedFile(_ old: Attachment, name: String) throws -> Attachment {
    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty, clean != ".", clean != "..", !clean.contains("/"), !clean.contains("\0"),
      !clean.contains(":")
    else {
      throw BackupError(tr("请输入有效的文件名"))
    }
    let item = Attachment(name: clean)
    let url = file(item)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: file(old), to: url)
    return item
  }
}

struct AttachmentManager: View {
  let store: Store
  let taskID: UUID
  @Environment(\.dismiss) private var dismiss
  @State private var selected: Set<UUID>
  init(store: Store, taskID: UUID, initial: UUID?) {
    self.store = store
    self.taskID = taskID
    _selected = State(initialValue: initial.map { [$0] } ?? [])
  }
  @State private var renaming: Attachment?
  @State private var name = ""
  @State private var confirm = false
  @State private var query = ""
  @State private var grid = false
  @State private var order = 0
  @State private var preview: Attachment?
  @State private var pending = Set<UUID>()
  @State private var sizes: [UUID: Int] = [:]
  @State private var importing = 0
  @State private var retry: [IncomingAttachment] = []
  var visible: [Attachment] {
    let items = files.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    switch order {
    case 1: return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    case 2: return items.sorted { sizes[$0.id, default: 0] > sizes[$1.id, default: 0] }
    case 3:
      return items.sorted {
        store.file($0).pathExtension.lowercased() < store.file($1).pathExtension.lowercased()
      }
    default: return items
    }
  }
  func request(_ ids: Set<UUID>) {
    guard !ids.isEmpty else { return }
    pending = ids
    confirm = true
  }
  func add(_ input: IncomingAttachment) {
    importing += 1
    Task { @MainActor in
      defer { importing -= 1 }
      do {
        let file = try await store.prepare(input)
        guard !files.contains(file) else {
          status = tr("附件已存在")
          return
        }
        change { $0.append(file) }
        query = ""
        selected = [file.id]
      } catch {
        status = error.localizedDescription
        retry.append(input)
      }
    }
  }
  @ViewBuilder func menu(_ ids: Set<UUID>) -> some View {
    let items = files.filter { ids.contains($0.id) }
    if let item = items.first {
      if items.count == 1 {
        Button(tr("预览")) { preview = item }
        Button(tr("重命名")) {
          name = item.name
          renaming = item
        }
      }
      Button(tr("复制文件")) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(items.map { store.file($0) as NSURL })
      }
      Button(tr("另存为…")) { export(ids) }
      Button(tr("在访达中显示")) { NSWorkspace.shared.activateFileViewerSelecting(items.map(store.file)) }
      Divider()
      Button(tr("移除"), role: .destructive) {
        if ids.count == 1 { remove(ids) } else { request(ids) }
      }
    }
  }
  var gridView: some View {
    ScrollView {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 124))]) {
        ForEach(visible) { file in
          VStack {
            Preview(url: store.file(file)).frame(height: 80)
            Text(file.name).lineLimit(1).truncationMode(.middle)
            FileSize(url: store.file(file))
          }.padding(8).frame(maxWidth: .infinity).background(
            selected.contains(file.id) ? Color.accentColor.opacity(0.2) : .clear,
            in: RoundedRectangle(cornerRadius: 8)
          )
          .contentShape(Rectangle()).onTapGesture(count: 2) { preview = file }.onTapGesture {
            if NSEvent.modifierFlags.contains(.command) {
              if !selected.insert(file.id).inserted { selected.remove(file.id) }
            } else {
              selected = [file.id]
            }
          }.contextMenu { menu(selected.contains(file.id) ? selected : [file.id]) }
        }
      }
    }.focusable()
  }
  @State private var status = ""
  var files: [Attachment] { store.index.tasks[taskID]?.attachments ?? [] }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(tr("管理附件")).font(.title2.bold())
        Button(tr("重新扫描")) { store.attachmentScan += 1 }
        if !query.isEmpty { Button(tr("重置")) { query = "" } }
        Spacer()
        Button(tr("完成")) { dismiss() }.disabled(importing > 0).keyboardShortcut(.cancelAction)
      }
      HStack {
        TextField(tr("搜索附件"), text: $query).textFieldStyle(.roundedBorder)
        Picker(tr("排序"), selection: $order) {
          Text(tr("默认")).tag(0)
          Text(tr("名称")).tag(1)
          Text(tr("大小")).tag(2)
          Text(tr("类型")).tag(3)
        }.fixedSize()
        Picker(tr("视图"), selection: $grid) {
          Image(systemName: "list.bullet").tag(false)
          Image(systemName: "square.grid.2x2").tag(true)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
      }
      browser.id(store.attachmentScan).overlay {
        if files.isEmpty {
          ContentUnavailableView(tr("暂无附件"), systemImage: "paperclip")
        } else if visible.isEmpty {
          ContentUnavailableView.search(text: query)
        }
      }
      if importing > 0 { ProgressView(tr("正在导入 {0} 项", "\(importing)")).controlSize(.small) }
      if !retry.isEmpty {
        Button(tr("重试失败项")) {
          let batch = retry
          retry = []
          batch.forEach(add)
        }
      }
      HStack {
        Button(tr("全选")) { selected = Set(visible.map(\.id)) }
        Text(
          tr("已选 {0} 项 · ", "\(selected.count)")
            + ByteCountFormatter.string(
              fromByteCount: Int64(selected.reduce(0) { $0 + sizes[$1, default: 0] }),
              countStyle: .file)
        ).foregroundStyle(.secondary)
        Spacer()
        Button(tr("另存为…")) { export(selected) }.disabled(selected.isEmpty)
        Button(tr("移除"), role: .destructive) { request(selected) }.disabled(selected.isEmpty)
      }
      if !status.isEmpty { Text(status).lineLimit(3).help(status) }
    }.padding(20).frame(width: 610, height: 460).interactiveDismissDisabled(importing > 0)
      .alert(tr("从此任务移除所选附件？"), isPresented: $confirm) {
        Button(tr("取消"), role: .cancel) {}
        Button(tr("移除"), role: .destructive) {
          remove(pending)
        }
      }
      .alert(
        tr("重命名附件"),
        isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
        presenting: renaming
      ) { item in
        TextField(tr("文件名"), text: $name)
        Button(tr("取消"), role: .cancel) {}
        Button(tr("保存")) {
          change { list in
            if let i = list.firstIndex(of: item), name != item.name {
              list[i] = try store.renamedFile(item, name: name)
              selected.remove(item.id)
              selected.insert(list[i].id)
            }
          }
        }
      }
  }

  private var browser: some View {
    Group {
      if grid {
        gridView
      } else {
        ScrollViewReader { proxy in
          List(visible, selection: $selected) { file in
            let url = store.file(file)
            HStack {
              Preview(url: url).frame(width: 50, height: 42).clipped()
              Text(file.name).lineLimit(1).truncationMode(.middle)
              Spacer()
              FileSize(url: url)
              Button(tr("重命名")) {
                name = file.name
                renaming = file
              }.buttonStyle(.borderless)
            }
            .tag(file.id)
            .itemProvider { fileProvider(url) }
          }
          .contextMenu(forSelectionType: UUID.self) { ids in
            menu(ids)
          } primaryAction: { ids in
            preview = visible.first { ids.contains($0.id) }
          }
          .onAppear { if let id = selected.first { proxy.scrollTo(id) } }
        }
      }
    }
    .onKeyPress(.space) {
      guard let file = visible.first(where: { selected.contains($0.id) }) else { return .ignored }
      preview = file
      return .handled
    }
    .onKeyPress("a", phases: .down) { key in
      guard key.modifiers.contains(.command) else { return .ignored }
      selected = Set(visible.map(\.id))
      return .handled
    }
    .onDeleteCommand { request(selected) }
    .modifier(AttachmentDrop(receive: add, failed: { status = $0 }))
    .onChange(of: query) { selected.formIntersection(visible.map(\.id)) }
    .task(id: files.map(\.id)) {
      let entries = files.map { ($0.id, store.file($0)) }
      let result = await Task.detached {
        Dictionary(
          uniqueKeysWithValues: entries.map {
            ($0.0, (try? $0.1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
          })
      }.value
      if !Task.isCancelled { sizes = result }
    }
    .sheet(item: $preview) { file in AttachmentViewer(file: file, store: store, files: visible) }
  }
  private func remove(_ ids: Set<UUID>) {
    store.removeAttachments(ids, from: taskID)
    selected.subtract(ids)
    if files.isEmpty && importing == 0 { dismiss() }
  }

  func change(_ mutate: (inout [Attachment]) throws -> Void) {
    guard let i = store.data.actions.firstIndex(where: { $0.id == taskID }) else { return }
    var list = files
    do {
      try mutate(&list)
      store.retire(files.filter { !list.contains($0) })
      store.data.actions[i].attachments = list
      status = ""
      if list.isEmpty { dismiss() }
    } catch { status = error.localizedDescription }
  }

  func export(_ selected: Set<UUID>) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    let urls = files.filter { selected.contains($0.id) }.map(store.file)
    Task {
      do {
        try await Task.detached {
          for source in urls {
            var target = folder.appendingPathComponent(source.lastPathComponent)
            var n = 1
            while FileManager.default.fileExists(atPath: target.path) {
              n += 1
              target = folder.appendingPathComponent(
                source.deletingPathExtension().lastPathComponent + " \(n)")
              if !source.pathExtension.isEmpty { target.appendPathExtension(source.pathExtension) }
            }
            try FileManager.default.copyItem(at: source, to: target)
          }
        }.value
        status = tr("已另存 {0} 个附件", "\(urls.count)")
      } catch { status = error.localizedDescription }
    }
  }
}

struct FileSize: View {
  let url: URL
  @State private var label = ""
  var body: some View {
    Text(label).font(.caption).foregroundStyle(.secondary)
      .task(id: url) {
        if let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
          label = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        } else {
          label = tr("文件缺失")
        }
      }
  }
}

func fileProvider(_ url: URL) -> NSItemProvider {
  let item = NSItemProvider()
  item.suggestedName = url.lastPathComponent
  let type = UTType(filenameExtension: url.pathExtension) ?? .data
  item.registerFileRepresentation(
    forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all
  ) { complete in
    complete(url, false, nil)
    return nil
  }
  return item
}
