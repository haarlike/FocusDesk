import Foundation

// A single writer orders normal saves with synchronous restore and shutdown barriers.
final class LibraryWriter {
  private let queue = DispatchQueue(label: "local.wl.FocusDesk.write", qos: .userInitiated)
  private var scheduled: DispatchWorkItem?
  private var failure: Error?
  private let write: (Data, URL) throws -> Void

  init(write: @escaping (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) {
    self.write = write
  }

  func enqueue(_ library: Library, to url: URL, failed: @escaping (Error) -> Void) {
    scheduled?.cancel()
    let item = DispatchWorkItem { [self] in
      do {
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(JSONEncoder().encode(library), url)
        failure = nil
      } catch {
        failure = error
        DispatchQueue.main.async { failed(error) }
      }
    }
    scheduled = item
    queue.async(execute: item)
  }

  func flush() throws {
    scheduled = nil
    if let failure = queue.sync(execute: { failure }) { throw failure }
  }
}

final class TreeCache {
  struct Key: Equatable {
    let revision: Int
    let selection: Selection?
    let filter: Filter
    let tasks: Set<UUID>
    let folders: Set<UUID>
    let draft: UUID?
    let parent: UUID?
    var draftProject: UUID?
    var sink = false
  }
  private var key: Key?
  private(set) var ids: [UUID] = []
  private(set) var previous: [UUID: UUID] = [:]
  static func neighbors(_ rows: [TaskSection]) -> [UUID: UUID] {
    var result: [UUID: UUID] = [:]
    var last: UUID?
    for section in rows {
      if section.depth > 0 { last = nil }
      for task in section.tasks {
        result[task.id] = last
        last = task.id
      }
    }
    return result
  }
  private var rows: [TaskSection] = []
  func read(_ request: Key, build: () -> [TaskSection]) -> [TaskSection] {
    if request != key {
      rows = build()
      previous = Self.neighbors(rows)
      ids = rows.flatMap { $0.tasks.map(\.id) }
      key = request
    }
    return rows
  }
}
