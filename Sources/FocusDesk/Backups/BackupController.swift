import SwiftUI

@Observable final class BackupController {
  let home: URL
  private let queue = DispatchQueue(label: "local.wl.FocusDesk.backup", qos: .utility)
  private var checked: Date?
  private var generation = 0
  private var backedUpRevision: Int?
  private var mirroredRevision: Int?
  private var config: URL { home.appending(path: "backup-settings.json") }
  var engine: BackupEngine { BackupEngine(home: home, options: options) }
  private(set) var options = BackupOptions()
  private(set) var records: [BackupRecord] = []
  private(set) var bytes: Int64 = 0
  private(set) var busy = false
  var message: String?
  var failure: String?
  var preview: RestorePreview?
  var presented = false
  var workspaceToken = UUID()

  init(home: URL) {
    self.home = home
    guard FileManager.default.fileExists(atPath: config.path) else { return }
    do {
      options = try JSONDecoder().decode(BackupOptions.self, from: Data(contentsOf: config))
    } catch {
      options.automatic = false
      failure = tr("无法读取备份设置，已暂停自动备份。")
    }
  }

  private func perform<T>(
    _ work: @escaping (BackupEngine) throws -> T,
    success: @escaping (T) throws -> Void
  ) {
    guard !busy else { return }
    busy = true
    message = nil
    failure = nil
    let worker = engine
    queue.async {
      let result = Result { try work(worker) }
      let list = Result { try worker.history() }
      let size = worker.size()
      DispatchQueue.main.async {
        self.busy = false
        self.records = (try? list.get()) ?? []
        self.bytes = size
        do {
          try success(result.get())
          _ = try list.get()
        } catch { self.failure = error.localizedDescription }
      }
    }
  }

  func update(_ change: (inout BackupOptions) -> Void, store: Store) {
    var next = options
    change(&next)
    do {
      try BackupEngine(home: home, options: next).validateLocations()
      try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
      try JSONEncoder().encode(next).write(to: config, options: .atomic)
      let sync = options.mirror != next.mirror && next.mirror != nil
      options = next
      checked = nil
      backedUpRevision = nil
      mirroredRevision = nil
      let data = store.data
      let canSync = !store.locked && !store.saveFailed
      perform { engine in
        if sync && canSync { try engine.syncMirror(data) }
      } success: {
        self.message = tr("设置已保存")
      }
    } catch { failure = error.localizedDescription }
  }

  func refresh() {
    perform { _ in
      ()
    } success: {
    }
  }

  func verifyHistory() {
    perform { engine in
      let rows = try engine.history()
      var problems: [String] = []
      if FileManager.default.fileExists(atPath: engine.root.path) {
        let folders = try FileManager.default.contentsOfDirectory(atPath: engine.root.path)
        let known = Set(rows.map(\.folder))
        problems = folders.filter { $0.first?.isNumber == true && !known.contains($0) }
      }
      for row in rows {
        do { _ = try engine.inspect(.history(row)) } catch {
          problems.append(row.folder + " " + error.localizedDescription)
        }
      }
      if !problems.isEmpty {
        throw BackupError(
          tr("发现 {0} 个异常备份，", "\(problems.count)")
            + problems.joined(separator: Localization.listSeparator))
      }
      return rows.count
    } success: { count in
      self.message = count == 0 ? tr("暂无可检查的备份") : tr("已通过 {0} 份备份的数据和附件校验", "\(count)")
    }
  }
  func manual(_ data: Library) {
    perform {
      try $0.snapshot(data, kind: .manual)
    } success: { _ in
      self.message = tr("已创建手动备份")
    }
  }

  func export(
    _ data: Library, scope: ExportScope, format: ExportFormat, to url: URL,
    migration: MigrationData? = nil
  ) {
    perform {
      try $0.export(data, scope: scope, format: format, to: url, migration: migration)
    } success: {
      self.message = tr("已导出 {0}", "\(url.lastPathComponent)")
      NSWorkspace.shared.activateFileViewerSelecting([url])
    }
  }

  func inspect(_ source: RestoreSource) {
    perform {
      try $0.inspect(source, previewSubset: true)
    } success: {
      self.preview = $0
    }
  }

  func restore(
    _ view: RestorePreview, store: Store, project: UUID? = nil, migrate: Bool = false,
    done: @escaping () -> Void
  ) {
    let revision = store.revision
    let current = store.data
    let locked = store.locked
    guard !store.saveFailed, !locked || project == nil else {
      failure = tr("请先处理任务库保存错误。")
      return
    }
    preview = nil
    perform { worker in
      if locked {
        let raw = worker.home.appending(path: "library.json")
        try FileManager.default.copyItem(
          at: raw, to: worker.home.appending(path: "unreadable-\(UUID()).json"))
      } else {
        guard let safety = try worker.snapshot(current, kind: .safety) else {
          throw BackupError(tr("无法保存恢复前备份"))
        }
        _ = try worker.inspect(.history(safety))
      }
      let checked = try worker.inspect(view.source, install: true, project: project)
      guard checked.record.id == view.id, checked.record.libraryHash == view.record.libraryHash,
        checked.record.files == view.record.files,
        checked.record.migrationHash == view.record.migrationHash
      else { throw BackupError(tr("备份发生变化，请重新预览。")) }
      if let project {
        var merged = current
        try merged.appendProjectCopy(checked.library, root: project)
        return merged
      }
      return checked.library
    } success: { library in
      try store.install(library, expectedRevision: revision)
      self.checked = nil
      self.message = project == nil ? tr("恢复完成") : tr("已导入顶层项目副本")
      if project == nil {
        done()
        if migrate, let migration = view.migration {
          try migration.apply(store)
          self.message = tr("已恢复数据和个人设置")
        }
      }
    }
  }

  // Coalesce edits without delaying the live library's normal atomic save.
  func changed(_ store: Store) {
    generation += 1
    let token = generation
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak store] in
      guard let self, let store, self.generation == token else { return }
      if self.busy {
        self.changed(store)
        return
      }
      self.check(store, mirror: true)
    }
  }

  func check(_ store: Store, mirror: Bool = false, exiting: Bool = false) {
    guard !store.locked, !store.saveFailed,
      !store.data.projects.isEmpty || !store.data.tags.isEmpty || store.data.trash?.isEmpty == false
        || store.revision > 0
    else { return }
    let revision = store.revision
    let minutes = min(1440, max(0, options.interval ?? 0))
    let due =
      checked.map {
        !Calendar.current.isDateInToday($0)
          || (minutes > 0 && revision != backedUpRevision
            && -$0.timeIntervalSinceNow >= Double(minutes) * 60)
      } ?? true
    let auto = options.automatic && (due || (exiting && revision != backedUpRevision))
    let sync = mirror && options.mirror != nil && revision != mirroredRevision
    guard auto || sync else { return }
    let data = store.data
    if exiting {
      let worker = engine
      queue.sync {
        if auto { _ = try? worker.snapshot(data, kind: .automatic) }
        if sync { try? worker.syncMirror(data) }
      }
      return
    }
    guard !busy else { return }
    perform { worker in
      if auto { try worker.snapshot(data, kind: .automatic) }
      if sync { try worker.syncMirror(data) }
    } success: {
      if auto {
        self.checked = Date()
        self.backedUpRevision = revision
      }
      if sync { self.mirroredRevision = revision }
    }
  }
}

extension BackupController {
  func recover(
    _ view: RestorePreview, task: Action, file: Attachment?, destination: UUID?, store: Store
  ) {
    guard !store.locked, !store.saveFailed, !busy else { return }
    let revision = store.revision
    let files = Set((file.map { [$0] } ?? task.attachments ?? []).map(\.id))
    preview = nil
    perform { worker in
      let restored = try worker.inspect(view.source, install: true, selectedFiles: files)
      guard restored.id == view.id, restored.record.libraryHash == view.record.libraryHash,
        restored.record.files == view.record.files, let item = restored.library.action(task.id)
      else { throw BackupError(tr("备份发生变化，请重新检查。")) }
      return item
    } success: { item in
      guard store.revision == revision, !store.locked, !store.saveFailed else {
        throw BackupError(tr("任务库已变化，请重试。"))
      }
      let remapped = file.flatMap { original in task.attachments?.firstIndex(of: original) }.flatMap
      { item.attachments?[$0] }
      var next = store.data
      try next.recoverItem(item, file: remapped?.id, destination: destination)
      store.data = next
      self.message = file == nil ? tr("已恢复为独立任务副本") : tr("已找回附件")
    }
  }
}
