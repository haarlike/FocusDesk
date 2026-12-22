import CryptoKit
import Foundation

struct BackupError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

enum BackupKind: String, Codable {
  case automatic = "自动"
  case manual = "手动"
  case safety = "恢复前"
  case portable = "完整导出"
  case subset = "部分导出"
}

struct BackupRecord: Codable, Identifiable {
  var format = 1
  var id = UUID()
  let created: Date
  let kind: BackupKind
  let projects: Int
  let tasks: Int
  let libraryHash: String
  let files: [String: String]
  var migrationHash: String?
  var summary: String {
    tr("{0} 个项目及目录 · {1} 条任务 · {2} 个附件", "\(projects)", "\(tasks)", "\(files.count)")
  }
  var folder: String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss'Z'"
    return formatter.string(from: created) + "_" + id.uuidString.prefix(8)
  }
}

enum ExportScope: Hashable {
  case all
  case project(UUID)
  case task(UUID)
}

extension Library {
  func subset(_ scope: ExportScope) throws -> Library {
    var result = self
    switch scope {
    case .all: return self
    case .project(let id):
      guard project(id) != nil else { throw BackupError(tr("找不到导出目录")) }
      result.projects = projects.filter { $0.id == id || ancestors($0.id).contains(id) }
      for i in result.projects.indices where result.projects[i].id == id {
        result.projects[i].parent = nil
      }
      let ids = Set(result.projects.map(\.id))
      result.actions = actions.filter { $0.project.map(ids.contains) == true }
    case .task(let id):
      guard let item = action(id), var owner = project(item.project) else {
        throw BackupError(tr("找不到导出任务"))
      }
      owner.parent = nil
      result.projects = [owner]
      result.actions = actions.filter { !canMoveTask(id, relativeTo: $0.id) }
      for i in result.actions.indices where result.actions[i].id == id {
        result.actions[i].parent = nil
      }
    }
    result.templates = nil
    result.trash = nil
    let used = Set(result.actions.flatMap(\.tags))
    result.tags = tags.filter(used.contains)
    result.tagColors = tagColors?.filter { used.contains($0.key) }
    return result
  }

  func checkedFiles() throws -> [Attachment] {
    guard version == 2, Set(tags).count == tags.count,
      Set(projects.map(\.id) + actions.map(\.id)).count == projects.count + actions.count
    else { throw BackupError(tr("数据版本不兼容或存在重复编号")) }
    let owners = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
    let tasks = Dictionary(uniqueKeysWithValues: actions.map { ($0.id, $0) })
    func checkPath(_ id: UUID, _ next: (UUID) -> UUID?) throws {
      var visited = Set<UUID>()
      var cursor: UUID? = id
      while let node = cursor {
        guard visited.insert(node).inserted, visited.count <= 512 else {
          throw BackupError(tr("目录或任务存在循环或层级过深"))
        }
        cursor = next(node)
      }
    }
    for p in projects {
      if let parent = p.parent, owners[parent] == nil { throw BackupError(tr("缺少上级目录")) }
      try checkPath(p.id) { owners[$0]?.parent }
    }
    var files: [UUID: Attachment] = [:]
    let removed = (trash ?? []).map(\.task)
    guard Set(removed.map(\.id)).count == removed.count, removed.allSatisfy({ tasks[$0.id] == nil })
    else { throw BackupError(tr("回收站编号重复")) }
    for task in actions {
      guard let pid = task.project, owners[pid] != nil,
        task.parent == nil || task.parent.flatMap({ tasks[$0]?.project }) == pid
      else { throw BackupError(tr("任务归属或父子关系异常")) }
      try checkPath(task.id) { tasks[$0]?.parent }
    }
    for task in actions + removed {
      var seen = Set<UUID>()
      for file in task.attachments ?? [] {
        guard !file.name.isEmpty, ![".", ".."].contains(file.name), !file.name.contains("/"),
          !file.name.contains("\0"), seen.insert(file.id).inserted,
          files[file.id] == nil || files[file.id] == file
        else { throw BackupError(tr("附件名称或编号异常")) }
        files[file.id] = file
      }
    }
    return Array(files.values)
  }
}

enum BackupFormat {
  static func encode<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var field = encoder.singleValueContainer()
      let seconds = floor(date.timeIntervalSinceReferenceDate)
      let nanos = Int(((date.timeIntervalSinceReferenceDate - seconds) * 1_000_000_000).rounded())
      let whole = Date(timeIntervalSinceReferenceDate: seconds)
      if nanos == 0 {
        try field.encode(whole.ISO8601Format())
      } else {
        try field.encode(whole.ISO8601Format().dropLast() + String(format: ".%09dZ", nanos))
      }
    }
    return try encoder.encode(value)
  }

  // Codable encodes a Set in arbitrary order. Sort only task tags for stable snapshots.
  static func libraryData(_ library: Library) throws -> Data {
    let bytes = try encode(library)
    guard var json = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
      var actions = json["actions"] as? [[String: Any]]
    else { throw BackupError(tr("无法生成任务数据")) }
    for i in actions.indices { actions[i]["tags"] = library.actions[i].tags.sorted() }
    json["actions"] = actions
    return try JSONSerialization.data(
      withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
  }

  static func decode<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
    try regular(url)
    return try decode(type, bytes: Data(contentsOf: url))
  }

  static func decode<T: Decodable>(_ type: T.Type, bytes: Data) throws -> T {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let value = try decoder.singleValueContainer().decode(String.self)
      if let dot = value.firstIndex(of: "."), value.hasSuffix("Z"),
        let fraction = Double("0" + value[dot...].dropLast()), (0..<1).contains(fraction)
      {
        return try Date(String(value[..<dot]) + "Z", strategy: .iso8601).addingTimeInterval(
          fraction)
      }
      return try Date(value, strategy: .iso8601)
    }
    return try decoder.decode(type, from: bytes)
  }

  static func regular(_ url: URL) throws {
    let flags = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    guard flags.isRegularFile == true, flags.isSymbolicLink != true else {
      throw BackupError(tr("备份文件无效：{0}", "\(url.lastPathComponent)"))
    }
  }

  static func hash(_ bytes: Data) -> String { hex(SHA256.hash(data: bytes)) }
  static func hash(_ url: URL) throws -> String {
    try regular(url)
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var digest = SHA256()
    while let chunk = try file.read(upToCount: 1024 * 1024), !chunk.isEmpty {
      digest.update(data: chunk)
    }
    return hex(digest.finalize())
  }

  private static func hex(_ digest: SHA256.Digest) -> String {
    digest.map { String(format: "%02x", $0) }.joined()
  }
}

extension Attachment {
  func location(in folder: URL) -> URL {
    folder.appending(path: "Attachments").appending(path: id.uuidString).appendingPathComponent(
      (name as NSString).lastPathComponent)
  }
}
