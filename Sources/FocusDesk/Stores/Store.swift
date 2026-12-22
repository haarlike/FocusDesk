import SwiftUI

@Observable final class Store {
  static var defaultURL: URL {
    #if DEBUG
      if let index = CommandLine.arguments.firstIndex(of: "--demo") {
        // An optional UUID allows restart tests to reopen only an isolated demo library.
        let id =
          CommandLine.arguments.dropFirst(index + 1).first.flatMap(UUID.init(uuidString:)) ?? UUID()
        return URL.temporaryDirectory.appending(path: "FocusDesk-\(id)/library.json")
      }
    #endif
    return URL.applicationSupportDirectory.appending(path: "FocusDesk/library.json")
  }
  var lease: LibraryLease?
  @ObservationIgnored var savingAttachment = false
  var attachmentScan = 0
  var draftFailure: String?
  func retrySave() {
    guard saveFailed, !locked else { return }
    if let writer {
      revision += 1
      writer.enqueue(data, to: url) { _ in }
      saveFailed = false
      flush()
    } else {
      do {
        try FileManager.default.createDirectory(at: backups.home, withIntermediateDirectories: true)
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
        saveFailed = false
      } catch { self.error = error.localizedDescription }
    }
    if !saveFailed { error = nil }
  }
  private let url: URL
  let backups: BackupController
  let workspace: WorkspaceCache
  let history: TaskHistory
  let tree = TreeCache()
  private let writer: LibraryWriter?
  func flush() {
    do { try writer?.flush() } catch {
      saveFailed = true
      self.error = error.localizedDescription
    }
  }
  private var undoStack: [Library] = []
  private var redoStack: [Library] = []
  @ObservationIgnored private var detachedFiles: [UUID: Attachment] = [:]
  // Keep removed files available for undo until the edit session ends.
  func retire(_ files: [Attachment]) {
    for file in files { detachedFiles[file.id] = file }
  }
  func finishSession() {
    flush()
    history.flush()
    guard !locked, !saveFailed else { return }
    discard(Array(detachedFiles.values))
    detachedFiles.removeAll()
  }
  private var replaying = false
  private var installing = false
  private(set) var index = LibraryIndex(Library())
  var canUndo: Bool { !undoStack.isEmpty }
  var canRedo: Bool { !redoStack.isEmpty }

  func replay(redo: Bool) {
    guard !locked, !saveFailed else { return }
    replaying = true
    defer { replaying = false }
    if redo, let next = redoStack.popLast() {
      undoStack.append(data)
      data = next
    } else if !redo, let last = undoStack.popLast() {
      redoStack.append(data)
      retire(data.allFiles)
      data = last
    }
  }

  func purge(_ ids: Set<UUID>) {
    let doomed = (data.trash ?? []).filter { ids.contains($0.id) }
    guard !doomed.isEmpty, !locked else { return }
    data.trash?.removeAll { ids.contains($0.id) }
    flush()
    guard !saveFailed else { return }
    undoStack.removeAll()
    redoStack.removeAll()
    discard(doomed.flatMap { $0.task.attachments ?? [] })
  }

  func expireTrash(now: Date = Date()) {
    let limit = Calendar.current.date(byAdding: .day, value: -30, to: now)!
    purge(Set((data.trash ?? []).filter { $0.removed <= limit }.map(\.id)))
  }
  private(set) var revision = 0
  private(set) var saveFailed = false
  var error: String?
  private(set) var locked = false
  var data = Library(version: 2) {
    didSet {
      index = LibraryIndex(data)
      guard !locked, !installing, oldValue != data else { return }
      if lease != nil {
        history.record(from: oldValue, to: data) { [weak self] message in
          self?.error = tr("任务历史写入失败，") + message
        }
      }
      if !replaying {
        undoStack.append(oldValue)
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
      }
      if let writer {
        revision += 1
        saveFailed = false
        let token = revision
        writer.enqueue(data, to: url) { [weak self] error in
          guard let self, self.revision == token else { return }
          self.saveFailed = true
          self.error = error.localizedDescription
        }
        return
      }
      do {
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
        saveFailed = false
        revision += 1
      } catch {
        saveFailed = true
        self.error = error.localizedDescription
      }
    }
  }

  init(url: URL = Store.defaultURL, background: Bool = false) {
    writer = background ? LibraryWriter() : nil
    self.url = url
    history = TaskHistory(home: url.deletingLastPathComponent())
    workspace = WorkspaceCache(home: url.deletingLastPathComponent())
    backups = BackupController(home: url.deletingLastPathComponent())
    guard FileManager.default.fileExists(atPath: url.path) else { return }
    do {
      let bytes = try Data(contentsOf: url)
      var library = try JSONDecoder().decode(Library.self, from: bytes)
      if library.version == nil {
        try bytes.write(
          to: url.deletingLastPathComponent().appending(path: "library-v1-\(UUID()).json"),
          options: .withoutOverwriting)
        library.migrate()
        try JSONEncoder().encode(library).write(to: url, options: .atomic)
      }
      installing = true
      data = library
      index = LibraryIndex(library)
      installing = false
    } catch {
      locked = true
      self.error = error.localizedDescription
    }
  }

  func file(_ attachment: Attachment) -> URL {
    attachment.location(in: url.deletingLastPathComponent())
  }

  func install(_ replacement: Library, expectedRevision: Int) throws {
    flush()
    guard revision == expectedRevision, !saveFailed else {
      throw BackupError(tr("任务库已发生变化或尚未保存，请重新检查后恢复。"))
    }
    _ = try replacement.checkedFiles()
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let bytes = try JSONEncoder().encode(replacement)
    try bytes.write(to: url, options: .atomic)
    installing = true
    defer { installing = false }
    undoStack.removeAll()
    redoStack.removeAll()
    data = replacement
    locked = false
    saveDraft(nil)
    revision += 1
  }

  func importFile(_ source: URL) throws -> Attachment {
    let access = source.startAccessingSecurityScopedResource()
    defer { if access { source.stopAccessingSecurityScopedResource() } }
    guard source.isFileURL,
      try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
    else { throw CocoaError(.fileReadUnsupportedScheme) }
    let attachment = Attachment(name: source.lastPathComponent)
    let target = file(attachment)
    try FileManager.default.createDirectory(
      at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: source, to: target)
    return attachment
  }

  func discard(_ attachments: [Attachment]) {
    guard error == nil else { return }
    guard !attachments.isEmpty else { return }
    let live = Set(data.allFiles.map(\.id))
    for a in attachments where !live.contains(a.id) {
      try? FileManager.default.removeItem(at: file(a))
    }
  }
}

extension Store {
  var protectedFiles: Set<UUID> {
    Set((undoStack + redoStack).flatMap { $0.allFiles.map(\.id) }).union(detachedFiles.keys)
  }
  func cleanUnused(_ urls: [URL]) throws {
    flush()
    guard !locked, !saveFailed, !FileManager.default.fileExists(atPath: draftURL.path),
      !backups.busy
    else { throw BackupError(tr("请等待备份或草稿保存完成。")) }
    let retained = protectedFiles.union(data.allFiles.map(\.id))
    for file in urls {
      let folder = file.deletingLastPathComponent()
      guard
        folder.deletingLastPathComponent().standardizedFileURL.path
          == backups.home.appending(path: "Attachments").standardizedFileURL.path,
        let key = UUID(uuidString: folder.lastPathComponent), !retained.contains(key)
      else { continue }
      try BackupFormat.checkPath(file, under: backups.home)
      try BackupFormat.regular(file)
      try FileManager.default.trashItem(at: file, resultingItemURL: nil)
    }
  }
}
