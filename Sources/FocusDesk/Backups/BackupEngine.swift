import Foundation

struct BackupOptions: Codable, Equatable {
  var automatic = true
  var interval: Int?
  var days = 30
  var markdown = true
  var destination: URL?
  var mirror: URL?
}

enum ExportFormat: String, CaseIterable {
  case zip = "ZIP"
  case markdown = "Markdown"
  case json = "JSON"
}

struct BackupEngine {
  let home: URL
  let options: BackupOptions
  private let fm = FileManager.default
  var root: URL { (options.destination ?? home).appending(path: "FocusDesk-Backups") }
  var mirror: URL? { options.mirror?.appending(path: "FocusDesk-Markdown") }

  func directory(_ url: URL) throws {
    if !fm.fileExists(atPath: url.path) {
      try fm.createDirectory(at: url, withIntermediateDirectories: true)
    }
    let flags = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard flags.isDirectory == true, flags.isSymbolicLink != true else {
      throw BackupError(tr("目录无效：{0}", "\(url.path)"))
    }
  }

  private func checkParent(_ url: URL?) throws {
    guard let url else { return }
    guard fm.fileExists(atPath: url.path)
    else { throw BackupError(tr("所选目录不可用，请检查磁盘连接。")) }
  }

  func history() throws -> [BackupRecord] {
    try checkParent(options.destination)
    guard fm.fileExists(atPath: root.path) else { return [] }
    try directory(root)
    return try fm.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
    )
    .compactMap { url -> BackupRecord? in
      guard
        url.lastPathComponent.range(
          of: #"^\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}Z_[0-9A-F]{8}$"#, options: .regularExpression)
          != nil,
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
        let item = try? BackupFormat.decode(
          BackupRecord.self, from: url.appending(path: "backup.json")),
        item.format == 1, item.folder == url.lastPathComponent
      else { return nil }
      return item
    }.sorted { $0.created > $1.created }
  }

  func size() -> Int64 {
    guard
      let entries = fm.enumerator(
        at: root, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)
    else { return 0 }
    var total: Int64 = 0
    for case let url as URL in entries {
      total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
    return total
  }

  private func sharedFile(_ file: Attachment, digest: String) -> URL {
    root.appending(path: "Attachments").appending(path: file.id.uuidString).appending(path: digest)
      .appendingPathComponent(file.name)
  }

  private func copy(_ source: URL, to url: URL, hash: String) throws {
    try directory(url.deletingLastPathComponent())
    if !fm.fileExists(atPath: url.path) {
      let temp = url.deletingLastPathComponent().appending(path: ".copy-\(UUID())")
      defer { try? fm.removeItem(at: temp) }
      try fm.copyItem(at: source, to: temp)
      guard try BackupFormat.hash(temp) == hash else { throw BackupError(tr("复制时附件发生变化，请重试。")) }
      try fm.moveItem(at: temp, to: url)
    } else if try BackupFormat.hash(url) != hash {
      throw BackupError(tr("附件校验失败：{0}", "\(url.lastPathComponent)"))
    }
  }

  private func attachments(_ data: Library, into folder: URL, shared: Bool) throws -> [String:
    String]
  {
    var hashes: [String: String] = [:]
    try directory(folder.appending(path: "Attachments"))
    for file in try data.checkedFiles() {
      let source = file.location(in: home)
      try BackupFormat.checkPath(source, under: home)
      let hash = try BackupFormat.hash(source)
      hashes[file.id.uuidString] = hash
      if shared {
        try directory(folder.appending(path: "Attachments").appending(path: file.id.uuidString))
      }
      let target = shared ? sharedFile(file, digest: hash) : file.location(in: folder)
      try copy(source, to: target, hash: hash)
    }
    return hashes
  }

  @discardableResult
  func snapshot(_ data: Library, kind: BackupKind, now: Date = Date()) throws -> BackupRecord? {
    try validateLocations()
    try checkParent(options.destination)
    try directory(root)
    let bytes = try BackupFormat.libraryData(data)
    let previous = try history()
    let hash = BackupFormat.hash(bytes)
    let files = try attachments(data, into: root, shared: true)
    if kind == .automatic, let latest = previous.first, latest.kind != .safety,
      latest.libraryHash == hash, latest.files == files,
      (try? BackupFormat.hash(root.appending(path: latest.folder).appending(path: "library.json")))
        == hash,
      !options.markdown
        || fm.fileExists(atPath: root.appending(path: latest.folder + "/Projects/README.md").path)
    {
      return nil
    }
    let record = BackupRecord(
      created: now, kind: kind, projects: data.projects.count, tasks: data.actions.count,
      libraryHash: hash, files: files)
    let temp = root.appending(path: ".pending-\(record.id)")
    try directory(temp)
    defer { try? fm.removeItem(at: temp) }
    try bytes.write(to: temp.appending(path: "library.json"))
    if options.markdown {
      try MarkdownExport(library: data, folder: temp, shared: true, hashes: files).write()
    }
    try BackupFormat.encode(record).write(to: temp.appending(path: "backup.json"))
    try fm.moveItem(at: temp, to: root.appending(path: record.folder))
    if kind == .automatic { try prune([record] + previous, now: now) }
    return record
  }

  static func expired(_ records: [BackupRecord], now: Date, days: Int, interval: Int = 0)
    -> [BackupRecord]
  {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: now)
    let cutoff = calendar.date(byAdding: .day, value: 1 - min(365, max(1, days)), to: today)!
    let month = calendar.dateInterval(of: .month, for: today)!.start
    let yearly = calendar.date(byAdding: .month, value: -11, to: month)!
    var months = Set<Date>()
    var dates = Set<Date>()
    return records.sorted { $0.created > $1.created }.filter { item in
      guard item.kind == .automatic, item.created <= now else { return false }
      let first = months.insert(calendar.dateInterval(of: .month, for: item.created)!.start)
        .inserted
      if item.created >= cutoff {
        let day = calendar.startOfDay(for: item.created)
        if interval > 0 && item.created > now.addingTimeInterval(-86400) {
          let slot = floor(item.created.timeIntervalSince1970 / Double(interval * 60))
          return !dates.insert(Date(timeIntervalSince1970: slot * Double(interval * 60))).inserted
        }
        return !dates.insert(day).inserted
      }
      return item.created < yearly || !first
    }
  }

  private func prune(_ records: [BackupRecord], now: Date) throws {
    let expired = Self.expired(
      records, now: now, days: options.days, interval: min(1440, options.interval ?? 0))
    guard !expired.isEmpty else { return }
    let old = Set(expired.map(\.id))
    let retained = Set(
      records.filter { !old.contains($0.id) }.flatMap { $0.files.map { $0.key + "/" + $0.value } })
    // Do not collect blobs if an unreadable snapshot might still reference them.
    let folders = try fm.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    let canCollect = folders.allSatisfy { url in
      url.lastPathComponent == "Attachments"
        || records.contains { $0.folder == url.lastPathComponent }
    }
    for item in expired {
      let folder = root.appending(path: item.folder)
      guard try BackupFormat.hash(folder.appending(path: "library.json")) == item.libraryHash else {
        return
      }
      try fm.removeItem(at: folder)
    }
    guard canCollect else { return }
    for item in expired {
      for (key, digest) in item.files where !retained.contains(key + "/" + digest) {
        guard UUID(uuidString: key) != nil,
          digest.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil
        else { continue }
        let dir = root.appending(path: "Attachments").appending(path: key).appending(path: digest)
        try BackupFormat.checkPath(dir, under: root)
        try? fm.removeItem(at: dir)
      }
    }
  }

  func export(
    _ data: Library, scope: ExportScope, format: ExportFormat, to url: URL,
    migration: MigrationData? = nil
  ) throws {
    var library = try data.subset(scope)
    if format == .markdown { library.trash = nil }
    let bytes = try BackupFormat.libraryData(library)
    guard !fm.fileExists(atPath: url.path) else { throw BackupError(tr("目标已存在，请选择一个新名称。")) }
    if format == .json {
      try bytes.write(to: url, options: .withoutOverwriting)
      return
    }
    let temp = url.deletingLastPathComponent().appending(path: ".export-\(UUID())")
    try directory(temp)
    defer { try? fm.removeItem(at: temp) }
    let files = try attachments(library, into: temp, shared: false)
    try MarkdownExport(library: library, folder: temp, shared: false, hashes: files).write()
    if format == .markdown {
      try fm.moveItem(at: temp, to: url)
      return
    }
    var item = BackupRecord(
      created: Date(), kind: scope == .all ? .portable : .subset, projects: library.projects.count,
      tasks: library.actions.count, libraryHash: BackupFormat.hash(bytes), files: files)
    if let migration, scope == .all {
      let extra = try BackupFormat.encode(migration)
      item.migrationHash = BackupFormat.hash(extra)
      try extra.write(to: temp.appending(path: "Migration.json"))
    }
    try BackupFormat.encode(item).write(to: temp.appending(path: "backup.json"))
    try bytes.write(to: temp.appending(path: "library.json"))
    let zip = temp.appending(path: "complete.zip")
    try BackupArchive.pack(temp, to: zip)
    try fm.moveItem(at: zip, to: url)
  }

  func validateLocations() throws {
    guard let mirror else { return }
    let output = mirror.resolvingSymlinksInPath().standardizedFileURL.path + "/"
    let backup = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
    let library = home.resolvingSymlinksInPath().standardizedFileURL.path + "/"
    guard !backup.hasPrefix(output), !output.hasPrefix(backup), !library.hasPrefix(output),
      !output.hasPrefix(library + "Attachments/")
    else {
      throw BackupError(tr("镜像目录不能与任务库或备份目录重叠。"))
    }
  }

  private func inventory(_ directory: URL) throws -> [String: String] {
    let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
    var result: [String: String] = [:]
    func visit(_ url: URL, prefix: String) throws {
      for child in try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys) {
        let name = prefix + child.lastPathComponent
        if name == ".focusdesk-mirror" || child.lastPathComponent == ".DS_Store" { continue }
        let flags = try child.resourceValues(forKeys: Set(keys))
        guard flags.isSymbolicLink != true else { throw BackupError(tr("镜像中含有符号链接，已暂停更新。")) }
        if flags.isDirectory == true {
          result[name] = "directory"
          try visit(child, prefix: name + "/")
        } else {
          result[name] = try BackupFormat.hash(child)
        }
      }
    }
    try visit(directory, prefix: "")
    return result
  }

  func syncMirror(_ data: Library) throws {
    guard let mirror else { return }
    try validateLocations()
    try checkParent(options.mirror)
    let staging = mirror.deletingLastPathComponent().appending(path: ".mirror-\(UUID())")
    defer { try? fm.removeItem(at: staging) }
    let marker = ".focusdesk-mirror"
    let exists = fm.fileExists(atPath: mirror.path)
    var previous: [String: String] = [:]
    if exists {
      try directory(mirror)
      guard
        let index = try? BackupFormat.decode(
          [String: String].self, from: mirror.appending(path: marker))
      else {
        throw BackupError(tr("镜像目录已有其他内容，请选择另一个位置。"))
      }
      previous = index
    }
    try directory(staging)
    // Reuse unchanged files within the mirror volume, never hard-link live attachments.
    var visible = data
    visible.trash = nil
    for file in try visible.checkedFiles() {
      let source = file.location(in: home)
      try BackupFormat.checkPath(source, under: home)
      let digest = try BackupFormat.hash(source)
      let location = file.location(in: staging)
      let relative = "Attachments/" + file.id.uuidString + "/" + file.name
      try directory(location.deletingLastPathComponent())
      if previous[relative] == digest {
        let old = file.location(in: mirror)
        try BackupFormat.checkPath(old, under: mirror)
        if (try? fm.linkItem(at: old, to: location)) != nil { continue }
      }
      try copy(source, to: location, hash: digest)
    }
    try MarkdownExport(library: data, folder: staging, shared: false, hashes: [:]).write()
    let index = try inventory(staging)
    try BackupFormat.encode(index).write(to: staging.appending(path: marker))
    if exists {
      guard try inventory(mirror) == previous else {
        throw BackupError(tr("检测到镜像目录有外部改动，已停止覆盖。请移走修改后的目录或选择新位置。"))
      }
      if previous == index { return }
      _ = try fm.replaceItemAt(mirror, withItemAt: staging)
    } else {
      try fm.moveItem(at: staging, to: mirror)
    }
  }
}
