import SwiftUI

extension Library {
  func styled(_ p: Project) -> Project {
    var item = p
    if p.color == nil { item.color = ancestors(p.id).compactMap { project($0)?.color }.first }
    return item
  }
  mutating func shiftGroup(_ ids: [UUID], visible: Set<UUID>, out: Bool) -> Set<UUID> {
    let group = roots(ids)
    let targets = group.compactMap { id -> (UUID, UUID)? in
      guard let row = action(id),
        let target = out ? row.parent : previousTask(row, visible: visible.subtracting(group))
      else { return nil }
      return (id, target)
    }
    guard targets.count == group.count else { return [] }
    // Indent appends children. Outdent inserts each row immediately after its parent.
    for (id, target) in out ? Array(targets.reversed()) : targets {
      moveTask(id, relativeTo: target, position: out ? .after : .inside)
    }
    return Set(targets.map { $0.1 })
  }
}
extension LibraryIndex {
  func summary(_ id: UUID) -> String {
    let n = total[id] ?? 0
    let done = n - (remaining[id] ?? 0)
    return n == 0 ? tr("暂无任务") : tr("已完成 {0} / {1} · {2}%", "\(done)", "\(n)", "\(done*100/n)")
  }
}
extension ContentView {
  func batchIndent(_ out: Bool) {
    var next = store.data
    let targets = next.shiftGroup(orderedIDs.filter(chosen.contains), visible: visibleIDs, out: out)
    if targets.isEmpty {
      store.error = tr("所选任务无法一起调整层级。")
      return
    }
    if !out { foldedTasks.subtract(targets) }
    store.data = next
  }
  func batchCopy() {
    var next = store.data
    let ids = next.roots(orderedIDs.filter(chosen.contains))
    let copies = ids.compactMap { next.duplicate($0) }
    store.data = next
    selectedTask = copies.first
    extras = Set(copies.dropFirst())
  }
}

struct ArchiveReader: View {
  let store: Store
  let root: UUID
  @Environment(\.dismiss) var dismiss
  @State private var query = ""
  @State private var preview: Attachment?
  @State private var message = ""
  var body: some View {
    let data = store.data
    let rows = data.matching(query, selection: .project(root))
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label(data.path(root) + tr(" · 只读"), systemImage: "archivebox").font(.headline)
        Spacer()
        Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      TextField(tr("搜索归档任务、描述和附件"), text: $query).textFieldStyle(.roundedBorder)
      List(rows) { task in
        VStack(alignment: .leading, spacing: 6) {
          Text(task.project.map(data.path) ?? "").font(.caption).foregroundStyle(.secondary)
          HStack {
            Label(
              task.title, systemImage: task.finished == nil ? "circle" : "checkmark.circle.fill"
            ).font(.headline)
            Spacer()
            Menu(tr("复制到")) {
              ForEach(store.index.active.projects) { p in
                Button(data.path(p.id)) {
                  var next = store.data
                  if let id = next.duplicate(task.id) {
                    next.moveTask(id, toProject: p.id)
                    store.data = next
                    message = tr("已复制到 ") + data.path(p.id)
                  }
                }
              }
            }.fixedSize()
          }
          if !task.note.isEmpty { Text(task.note).textSelection(.enabled) }
          ForEach(task.attachments ?? []) { file in
            Button(file.name) { preview = file }.buttonStyle(.link)
          }
        }.padding(.vertical, 6)
      }
      Text(message).foregroundStyle(.secondary)
    }.padding(20).frame(width: 640, height: 490)
      .sheet(item: $preview) { file in AttachmentViewer(file: file, store: store, files: [file]) }
  }
}

struct FileScan {
  struct Row: Identifiable {
    let task: Action
    let file: Attachment
    let size: Int
    let hash: String?
    var id: String { task.id.uuidString + file.id.uuidString }
  }
  var rows: [Row] = []
  var duplicates = Set<String>()
  var unused: [URL] = []
  static func scan(_ data: Library, home: URL, protected: Set<UUID>) throws -> Self {
    let files = try data.checkedFiles()
    var hashes = [UUID: String]()
    var sizes = [UUID: Int]()
    var result = Self()
    for file in files {
      let url = file.location(in: home)
      try BackupFormat.checkPath(url, under: home)
      if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
        sizes[file.id] = size
        hashes[file.id] = try? BackupFormat.hash(url)
      }
    }
    result.duplicates = Set(
      Dictionary(grouping: hashes.values, by: { $0 }).filter { $0.value.count > 1 }.keys)
    for task in data.actions {
      for f in task.attachments ?? [] {
        result.rows.append(Row(task: task, file: f, size: sizes[f.id] ?? 0, hash: hashes[f.id]))
      }
    }
    let dir = home.appending(path: "Attachments")
    let retained = protected.union(files.map(\.id))
    let fm = FileManager.default
    if fm.fileExists(atPath: dir.path) {
      try BackupFormat.checkPath(dir, under: home)
      for folder in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
        guard let id = UUID(uuidString: folder.lastPathComponent), !retained.contains(id) else {
          continue
        }
        try BackupFormat.checkPath(folder, under: home)
        for url in try fm.contentsOfDirectory(
          at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        {
          try BackupFormat.checkPath(url, under: home)
          try BackupFormat.regular(url)
          result.unused.append(url)
        }
      }
    }
    return result
  }
}
struct FileLibrary: View {
  let store: Store
  let locate: (Action) -> Void
  @State private var scan = FileScan()
  @State private var query = ""
  @State private var mode = 0
  @State private var largest = false
  @State private var loading = true
  @State private var confirm = false
  @State private var preview: Attachment?
  @State private var status = ""
  @Environment(\.dismiss) var dismiss
  var rows: [FileScan.Row] {
    let items = scan.rows.filter { row in
      (query.isEmpty || row.file.name.localizedCaseInsensitiveContains(query))
        && (mode == 0 || (mode == 1 && row.hash == nil)
          || (mode == 2 && scan.duplicates.contains(row.hash ?? "")))
    }
    return largest ? items.sorted { $0.size > $1.size } : items
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(tr("全部附件")).font(.title2.bold())
        Button(tr("重新扫描")) { store.attachmentScan += 1 }.disabled(loading)
        if !query.isEmpty || mode != 0 || largest {
          Button(tr("重置")) {
            query = ""
            mode = 0
            largest = false
          }
        }
        Spacer()
        Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      HStack {
        TextField(tr("文件名称"), text: $query).textFieldStyle(.roundedBorder)
        Picker(tr("范围"), selection: $mode) {
          Text(tr("全部")).tag(0)
          Text(tr("缺失")).tag(1)
          Text(tr("内容重复")).tag(2)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
        Toggle(tr("大文件优先"), isOn: $largest)
      }
      List(rows) { row in
        HStack {
          Preview(url: store.file(row.file)).frame(width: 46, height: 42)
          VStack(alignment: .leading) {
            Button(row.file.name) { preview = row.file }.buttonStyle(.link).disabled(
              row.hash == nil)
            Text((row.task.project.map(store.data.path) ?? "") + " › " + row.task.title).lineLimit(
              1
            ).font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          FileSize(url: store.file(row.file))
          if store.index.tasks[row.task.id] != nil {
            Button(tr("定位")) { locate(row.task) }
          } else {
            Text(tr("已归档"))
          }
        }
      }.id(store.attachmentScan).overlay {
        if !loading && rows.isEmpty {
          if scan.rows.isEmpty {
            ContentUnavailableView(tr("暂无附件"), systemImage: "paperclip")
          } else {
            ContentUnavailableView.search(text: query)
          }
        }
      }
      HStack {
        if loading {
          ProgressView().controlSize(.small)
          Text(tr("校验文件内容…"))
        }
        Text(status).lineLimit(2)
        Spacer()
        Button(tr("清理未引用文件（{0}）", "\(scan.unused.count)")) { confirm = true }.disabled(
          scan.unused.isEmpty || loading || store.saveFailed)
      }
    }.padding(20).frame(width: 690, height: 480)
      .sheet(item: $preview) { file in AttachmentViewer(file: file, store: store, files: [file]) }
      .task(id: [store.revision, store.attachmentScan]) {
        loading = true
        let data = store.data
        let home = store.backups.home
        let protected = store.protectedFiles
        do {
          let result = try await Task.detached(priority: .utility) {
            try FileScan.scan(data, home: home, protected: protected)
          }.value
          guard !Task.isCancelled else { return }
          scan = result
          status = tr("已检查 {0} 条附件引用", "\(result.rows.count)")
        } catch {
          scan = FileScan()
          status = error.localizedDescription
        }
        loading = false
      }
      .alert(tr("将未引用文件移到访达废纸篓？"), isPresented: $confirm) {
        Button(tr("取消"), role: .cancel) {}
        Button(tr("移到废纸篓"), role: .destructive) {
          do {
            try store.cleanUnused(scan.unused)
            scan.unused = []
            status = tr("清理完成")
          } catch { status = error.localizedDescription }
        }
      } message: {
        Text(
          scan.unused.prefix(6).map(\.lastPathComponent).joined(
            separator: Localization.listSeparator))
      }
  }
}
