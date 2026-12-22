import AppKit

final class LibraryLease {
  private let descriptor: Int32
  init(home: URL) throws {
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    let fd = open(home.appending(path: ".writer.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
      let code = errno
      close(fd)
      throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
    descriptor = fd
  }
  deinit { close(descriptor) }
}

struct DraftRecord: Codable, Equatable {
  var task: Action
  var after: UUID?
  var imports: [Attachment]
}

extension Store {
  static func live() -> Store {
    let url = defaultURL
    do {
      let lease = try LibraryLease(home: url.deletingLastPathComponent())
      let store = Store(url: url, background: true)
      store.lease = lease
      return store
    } catch {
      if (error as? POSIXError)?.code == .EAGAIN,
        let app = NSRunningApplication.runningApplications(
          withBundleIdentifier: "local.wl.FocusDesk"
        )
        .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier })
      {
        app.activate(options: [])
      } else {
        let alert = NSAlert(error: error)
        alert.messageText = tr("无法独占打开任务库")
        alert.runModal()
      }
      exit(1)
    }
  }

  var draftURL: URL { backups.home.appending(path: "draft.json") }
  func saveDraft(_ record: DraftRecord?) {
    guard !locked else { return }
    do {
      if let record {
        try FileManager.default.createDirectory(at: backups.home, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: draftURL, options: .atomic)
      } else if !saveFailed && FileManager.default.fileExists(atPath: draftURL.path) {
        try FileManager.default.removeItem(at: draftURL)
      }
      draftFailure = nil
    } catch {
      draftFailure = tr("草稿保存失败，") + error.localizedDescription
      self.error = draftFailure
    }
  }

  func readDraft() -> DraftRecord? {
    guard !locked, FileManager.default.fileExists(atPath: draftURL.path) else { return nil }
    do {
      let record = try JSONDecoder().decode(DraftRecord.self, from: Data(contentsOf: draftURL))
      if index.tasks[record.task.id] == record.task {
        saveDraft(nil)
        return nil
      }
      return record
    } catch {
      self.error = tr("无法读取草稿，") + error.localizedDescription
      return nil
    }
  }
}
