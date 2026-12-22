import XCTest

@testable import FocusDesk

final class ReleaseSafetyTests: XCTestCase {
  private let home = FileManager.default.temporaryDirectory.appending(
    path: "ReleaseTests-\(UUID())")
  private var engine: BackupEngine { BackupEngine(home: home, options: BackupOptions()) }
  private let project = Project(name: "Offline project")
  private var library: Library {
    Library(actions: [], projects: [project], tags: [], version: 2)
  }

  override func setUpWithError() throws { try engine.directory(home) }
  override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

  func testMissingAttachmentDoesNotReplaceLastGoodSnapshot() throws {
    let original = try XCTUnwrap(engine.snapshot(library, kind: .manual))
    var changed = library
    changed.actions.append(
      Action(title: "Draft", project: project.id, attachments: [Attachment(name: "missing.png")]))
    XCTAssertThrowsError(try engine.snapshot(changed, kind: .automatic))
    XCTAssertEqual(try engine.history().map(\.id), [original.id])
    XCTAssertEqual(try engine.inspect(.history(original)).library, library)
  }

  func testBlockedBackupDirectoryPreservesExistingFileAndAllowsRetry() throws {
    let sentinel = Data("keep".utf8)
    try sentinel.write(to: engine.root)
    XCTAssertThrowsError(try engine.snapshot(library, kind: .manual))
    XCTAssertEqual(try Data(contentsOf: engine.root), sentinel)
    try FileManager.default.moveItem(at: engine.root, to: home.appending(path: "saved-file"))
    let record = try XCTUnwrap(engine.snapshot(library, kind: .manual))
    XCTAssertEqual(try engine.inspect(.history(record)).library, library)
  }

  func testTruncatedSnapshotIsNotReusedForIdenticalData() throws {
    let original = try XCTUnwrap(engine.snapshot(library, kind: .manual))
    let broken = engine.root.appending(path: original.folder).appending(path: "library.json")
    try Data("{".utf8).write(to: broken)
    XCTAssertThrowsError(try engine.inspect(.history(original)))
    let replacement = try XCTUnwrap(engine.snapshot(library, kind: .automatic))
    XCTAssertNotEqual(replacement.id, original.id)
    XCTAssertEqual(try engine.inspect(.history(replacement)).library, library)
  }

  func testVolumeFullPreservesLastSaveAndPropagatesErrorUntilRetry() throws {
    let url = home.appending(path: "library.json")
    try JSONEncoder().encode(library).write(to: url)
    let writer = LibraryWriter { bytes, target in
      if try JSONDecoder().decode(Library.self, from: bytes).tags == ["full"] {
        throw CocoaError(.fileWriteOutOfSpace)
      }
      try bytes.write(to: target, options: .atomic)
    }
    var change = library
    change.tags = ["full"]
    let error = expectation(description: "Save failed on main queue")
    writer.enqueue(change, to: url) { reason in
      XCTAssertEqual((reason as? CocoaError)?.code, .fileWriteOutOfSpace)
      error.fulfill()
    }
    XCTAssertThrowsError(try writer.flush())
    wait(for: [error], timeout: 2)
    XCTAssertEqual(try JSONDecoder().decode(Library.self, from: Data(contentsOf: url)), library)
    change.tags = ["retry"]
    writer.enqueue(change, to: url) { _ in XCTFail("Retry failed") }
    try writer.flush()
    XCTAssertEqual(try JSONDecoder().decode(Library.self, from: Data(contentsOf: url)), change)
  }
}
