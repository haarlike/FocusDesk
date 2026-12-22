import SwiftUI
import XCTest

@testable import FocusDesk

final class StageTests: XCTestCase {
  let home = URL.temporaryDirectory.appending(path: "stage-\(UUID())")
  var engine: BackupEngine { BackupEngine(home: home, options: BackupOptions()) }
  override func setUpWithError() throws { try engine.directory(home) }
  override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }
  func fixture() -> Library {
    let p = Project(name: "A", color: 2)
    let child = Project(name: "B", parent: p.id)
    return Library(
      actions: ["a", "b", "c"].map { Action(title: $0, project: child.id) }, projects: [p, child],
      version: 2)
  }
  func testBatchRoundTrip() {
    var data = fixture()
    let original = data
    let keys = data.actions.map(\.id)
    let ids = Array(keys.dropFirst())
    XCTAssertEqual(data.shiftGroup(ids, visible: Set(keys), out: false), [keys[0]])
    XCTAssertEqual(data.actions.compactMap(\.parent), [keys[0], keys[0]])
    XCTAssertEqual(data.actions.filter { $0.parent == keys[0] }.map(\.id), ids)
    XCTAssertEqual(data.shiftGroup(ids, visible: Set(keys), out: true), [keys[0]])
    XCTAssertEqual(data, original)
    XCTAssertTrue(data.shiftGroup(keys, visible: Set(keys), out: false).isEmpty)
    XCTAssertEqual(data, original)
  }
  func testStructureCopy() throws {
    var data = fixture()
    let id = try data.copyBranch(data.projects[0].id, reset: false, structure: true)
    let copy = try data.subset(.project(id))
    XCTAssertTrue(copy.actions.isEmpty)
    XCTAssertEqual(copy.projects.count, 2)
    XCTAssertEqual(data.styled(try XCTUnwrap(data.children(id).first)).color, 2)
    XCTAssertEqual(data.actions.count, 3)
  }
  func testReport() {
    var data = fixture()
    let date = Date()
    data.actions[0].finished = date
    data.actions[0].note = "备注内容"
    data.actions[1].finished = date.addingTimeInterval(-172800)
    let report = data.report(
      project: data.projects.first?.id, start: date, end: date, notes: false, pending: true)
    XCTAssertTrue(report.contains("[x] a"))
    XCTAssertFalse(report.contains("[x] b"))
    XCTAssertTrue(report.contains("[ ] c"))
    XCTAssertFalse(report.contains("备注内容"))
  }
  func testTimedRetention() throws {
    var data = fixture()
    let date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(5400)
    let a = try XCTUnwrap(engine.snapshot(data, kind: .automatic, now: date))
    data.actions[0].note = "update"
    var timed = engine.options
    timed.interval = 30
    let worker = BackupEngine(home: home, options: timed)
    let b = try XCTUnwrap(
      worker.snapshot(data, kind: .automatic, now: date.addingTimeInterval(1801)))
    XCTAssertEqual(try engine.history().map(\.id), [b.id, a.id])
    XCTAssertEqual(
      BackupEngine.expired([a, b], now: date.addingTimeInterval(100000), days: 30, interval: 30)
        .map(\.id), [a.id])
  }
  func testMigrationAndSingleFile() throws {
    let store = Store(url: home.appending(path: "library.json"))
    var data = fixture()
    let f = Attachment(name: "read.txt")
    let url = store.file(f)
    try engine.directory(url.deletingLastPathComponent())
    try Data("sample".utf8).write(to: url)
    data.actions[0].attachments = [f]
    store.data = data
    store.workspace.save(WorkspaceState(selected: data.actions[0].id), immediately: true)
    let zip = home.appending(path: "migration.zip")
    try engine.export(data, scope: .all, format: .zip, to: zip, migration: MigrationData(store))
    let preview = try engine.inspect(.zip(zip))
    XCTAssertEqual(preview.migration?.workspace.selected, data.actions[0].id)
    try FileManager.default.removeItem(at: url)
    var live = data
    live.actions[0].attachments = []
    let saved = try engine.inspect(.zip(zip), install: true, selectedFiles: [f.id])
    XCTAssertEqual(try Data(contentsOf: url), Data("sample".utf8))
    try live.recoverItem(saved.library.actions[0], file: f.id, destination: nil)
    XCTAssertEqual(live, data)
    try live.recoverItem(saved.library.actions[0], file: nil, destination: live.projects.first?.id)
    XCTAssertEqual(live.actions.count, 4)
    XCTAssertEqual(TaskDifference.compare(live, data).filter { $0.change == "移除" }.count, 1)
  }
  func testProtectedOrphans() throws {
    let store = Store(url: home.appending(path: "library.json"))
    let file = Attachment(name: "file.txt")
    let url = store.file(file)
    try engine.directory(url.deletingLastPathComponent())
    try Data("hello".utf8).write(to: url)
    var data = fixture()
    data.actions[0].attachments = [file]
    store.data = data
    store.removeAttachments([file.id], from: data.actions[0].id)
    XCTAssertTrue(
      try FileScan.scan(store.data, home: home, protected: store.protectedFiles).unused.isEmpty)
    try store.cleanUnused([url])
    XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
  }
}

extension StageTests {
  @MainActor func testAttachmentAndReportLayouts() throws {
    let store = Store(url: home.appending(path: "library.json"))
    var data = fixture()
    let file = Attachment(name: String(repeating: "很长的文件名称", count: 12) + ".txt")
    data.actions[0].attachments = [file]
    store.data = data
    let manager = NSHostingView(
      rootView: AttachmentManager(store: store, taskID: data.actions[0].id, initial: file.id))
    manager.frame = CGRect(origin: .zero, size: manager.fittingSize)
    let window = NSWindow(
      contentRect: manager.bounds, styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = manager
    manager.layoutSubtreeIfNeeded()
    func findTable(_ view: NSView) -> NSTableView? {
      if let table = view as? NSTableView { return table }
      for child in view.subviews { if let table = findTable(child) { return table } }
      return nil
    }
    XCTAssertLessThanOrEqual(manager.fittingSize.width, 640)
    XCTAssertGreaterThan(manager.fittingSize.height, 300)
    let table = try XCTUnwrap(findTable(manager))
    XCTAssertEqual(table.numberOfRows, 1)
    let row = table.rect(ofRow: 0)
    let point = table.convert(NSPoint(x: row.midX, y: row.midY), to: manager.superview)
    XCTAssertNotNil(manager.hitTest(point))
    XCTAssertEqual(table.selectedRow, 0)
    withExtendedLifetime(window) {}
    let report = NSHostingView(rootView: ReportView(data: data, project: nil))
    XCTAssertLessThanOrEqual(report.fittingSize.width, 700)
    XCTAssertGreaterThan(report.fittingSize.height, 300)
  }

  func testSameFileReusedWithoutOverwriting() async throws {
    let store = Store(url: home.appending(path: "library.json"))
    let url = home.appending(path: "test.txt")
    try Data("one".utf8).write(to: url)
    let file = try await store.prepare(.file(url))
    var data = fixture()
    data.actions[0].attachments = [file]
    store.data = data
    let reused = try await store.prepare(.file(url))
    XCTAssertEqual(file, reused)
    try Data("two".utf8).write(to: url)
    let changed = try await store.prepare(.file(url))
    XCTAssertNotEqual(file, changed)
    XCTAssertEqual(try Data(contentsOf: store.file(file)), Data("one".utf8))
  }
}
