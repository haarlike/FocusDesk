import Foundation

enum BackupArchive {
  private static func run(_ arguments: [String], output: FileHandle? = nil) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
    task.arguments = arguments
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = output ?? FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw BackupError(tr("ZIP 文件无法读写，或缺少必要的备份文件。")) }
  }

  static func pack(_ folder: URL, to url: URL) throws {
    let extras =
      FileManager.default.fileExists(atPath: folder.appending(path: "Migration.json").path)
      ? ["Migration.json"] : []
    try run(
      [
        "--format", "zip", "--no-mac-metadata", "-cf", url.path, "-C", folder.path, "backup.json",
        "library.json", "Projects", "Attachments",
      ] + extras)
  }

  // Stream only known entries. Archive paths are never used as filesystem destinations.
  static func read(_ entry: String, from zip: URL, to url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: url, options: .withoutOverwriting)
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    guard FileManager.default.isReadableFile(atPath: zip.path) else {
      throw BackupError(tr("无法读取 ZIP：{0}", zip.lastPathComponent))
    }
    do {
      try run(["-xOf", zip.path, "--", entry], output: handle)
    } catch {
      throw BackupError(
        tr(
          "无法提取 {0}。请检查 ZIP 是否完整、未加密，并确认磁盘空间充足。",
          entry.hasPrefix("Attachments/") ? url.lastPathComponent : entry))
    }
  }
}

enum RestoreSource {
  case history(BackupRecord)
  case zip(URL)
}

struct RestorePreview: Identifiable {
  let source: RestoreSource
  let record: BackupRecord
  let library: Library
  var migration: MigrationData?
  var id: UUID { record.id }
}

extension BackupEngine {
  func inspect(
    _ source: RestoreSource, install: Bool = false, previewSubset: Bool = false,
    project: UUID? = nil, selectedFiles: Set<UUID>? = nil
  ) throws -> RestorePreview {
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.appending(path: "FocusDesk-Restore-\(UUID())")
    defer { try? fm.removeItem(at: temp) }
    let folder: URL
    switch source {
    case .history(let item):
      folder = root.appending(path: item.folder)
      try BackupFormat.checkPath(folder, under: root)
    case .zip(let url):
      folder = temp
      for name in ["backup.json", "library.json"] {
        try BackupArchive.read(name, from: url, to: temp.appending(path: name))
      }
    }
    let record = try BackupFormat.decode(
      BackupRecord.self, from: folder.appending(path: "backup.json"))
    guard record.format == 1 else { throw BackupError(tr("不支持此版本的备份")) }
    switch source {
    case .history(let expected):
      guard record.id == expected.id, record.libraryHash == expected.libraryHash,
        record.files == expected.files
      else {
        throw BackupError(tr("备份记录已经变化，请重新打开预览。"))
      }
    case .zip:
      guard
        record.kind == .portable
          || (record.kind == .subset
            && (selectedFiles != nil || project != nil || (previewSubset && !install)))
      else { throw BackupError(tr("请使用全部数据的完整 ZIP。部分导出不能替换整个任务库。")) }
    }
    let url = folder.appending(path: "library.json")
    try BackupFormat.regular(url)
    let bytes = try Data(contentsOf: url)
    guard BackupFormat.hash(bytes) == record.libraryHash else { throw BackupError(tr("任务库校验失败")) }
    let data = try BackupFormat.decode(Library.self, bytes: bytes)
    let files = try data.checkedFiles()
    guard record.projects == data.projects.count, record.tasks == data.actions.count,
      record.files.count == files.count
    else {
      throw BackupError(tr("备份清单与任务库不一致"))
    }
    var migration: MigrationData?
    if let hash = record.migrationHash, case .zip(let zip) = source {
      let extra = temp.appending(path: "Migration.json")
      try BackupArchive.read("Migration.json", from: zip, to: extra)
      guard try BackupFormat.hash(extra) == hash else { throw BackupError(tr("迁移设置校验失败")) }
      migration = try BackupFormat.decode(MigrationData.self, from: extra)
    }
    var sources: [UUID: URL] = [:]
    for file in files {
      let key = file.id.uuidString
      guard let digest = record.files[key],
        digest.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil
      else {
        throw BackupError(tr("附件清单异常"))
      }
      let location: URL
      switch source {
      case .zip(let zip):
        location = file.location(in: temp)
        try BackupArchive.read("Attachments/" + key, from: zip, to: location)
      case .history:
        location = root.appending(path: "Attachments").appending(path: key).appending(path: digest)
          .appendingPathComponent(file.name)
        try BackupFormat.checkPath(location, under: root)
      }
      guard try BackupFormat.hash(location) == digest else {
        throw BackupError(tr("附件校验失败：{0}", "\(file.name)"))
      }
      sources[file.id] = location
    }
    var result = try project.map { try data.subset(.project($0)) } ?? data
    if install {
      // A changed attachment may still be referenced by the live database. Never overwrite it.
      var mapped: [UUID: Attachment] = [:]
      for file in try result.checkedFiles() {
        if let selectedFiles, !selectedFiles.contains(file.id) { continue }
        guard let source = sources[file.id], let digest = record.files[file.id.uuidString] else {
          throw BackupError(tr("附件缺失"))
        }
        var destination = file
        let current = file.location(in: home)
        try BackupFormat.checkPath(current, under: home)
        if fm.fileExists(atPath: current.path) {
          if try BackupFormat.hash(current) == digest { continue }
          destination.id = UUID()
          mapped[file.id] = destination
        }
        let target = destination.location(in: home)
        try directory(target.deletingLastPathComponent())
        try fm.copyItem(at: source, to: target)
        guard try BackupFormat.hash(target) == digest else { throw BackupError(tr("恢复附件校验失败")) }
      }
      for i in (result.trash ?? []).indices {
        let old = result.trash?[i].task.attachments
        result.trash?[i].task.attachments = old?.map { mapped[$0.id] ?? $0 }
      }
      for i in result.actions.indices {
        result.actions[i].attachments = result.actions[i].attachments?.map { mapped[$0.id] ?? $0 }
      }
    }
    return RestorePreview(source: source, record: record, library: result, migration: migration)
  }
}

extension BackupFormat {
  static func checkPath(_ file: URL, under base: URL) throws {
    guard file.standardizedFileURL.path.hasPrefix(base.standardizedFileURL.path + "/") else {
      throw BackupError(tr("文件路径超出了指定目录"))
    }
    let relative = file.standardizedFileURL.path.dropFirst(base.standardizedFileURL.path.count)
    guard relative.first == "/",
      file.resolvingSymlinksInPath().path == base.resolvingSymlinksInPath().path + relative
    else {
      throw BackupError(tr("不安全的附件或备份路径"))
    }
  }
}

extension Library {
  // Import as a separate top-level tree, even when restoring into the original library.
  @discardableResult mutating func appendProjectCopy(
    _ source: Library, root: UUID, name: String? = nil, reset: Bool = false
  ) throws -> UUID {
    let branch = try source.subset(.project(root))
    let projectsMap = Dictionary(uniqueKeysWithValues: branch.projects.map { ($0.id, UUID()) })
    let tasksMap = Dictionary(uniqueKeysWithValues: branch.actions.map { ($0.id, UUID()) })
    for var p in branch.projects {
      if p.id == root {
        let base = name ?? (p.name + tr("（导入）"))
        p.name = base
        var suffix = 1
        while projects.contains(where: { $0.parent == nil && $0.name == p.name }) {
          suffix += 1
          p.name = base + " \(suffix)"
        }
        p.archived = nil
        p.pinned = nil
      }
      guard let id = projectsMap[p.id] else { throw BackupError(tr("缺少项目编号")) }
      p.id = id
      p.parent = p.parent.flatMap { projectsMap[$0] }
      projects.append(p)
    }
    for var task in branch.actions {
      guard let id = tasksMap[task.id], let owner = task.project.flatMap({ projectsMap[$0] }) else {
        throw BackupError(tr("任务归属异常"))
      }
      if reset { task.finished = nil }
      task.id = id
      task.project = owner
      task.parent = task.parent.flatMap { tasksMap[$0] }
      actions.append(task)
    }
    for tag in branch.tags where !tags.contains(tag) {
      tags.append(tag)
      if let color = branch.tagColors?[tag] {
        if tagColors == nil { tagColors = [:] }
        tagColors?[tag] = color
      }
    }
    guard let copy = projectsMap[root] else { throw BackupError(tr("缺少项目编号")) }
    return copy
  }
}
