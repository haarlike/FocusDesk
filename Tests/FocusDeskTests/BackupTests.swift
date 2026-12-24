import XCTest

@testable import FocusDesk

final class BackupTests: XCTestCase {
  private let home = FileManager.default.temporaryDirectory.appending(path: "BackupTests-\(UUID())")
  private var engine: BackupEngine { BackupEngine(home: home, options: BackupOptions()) }
  private var database: URL { home.appending(path: "library.json") }
  private let date = Date(timeIntervalSince1970: 1_771_000_000)
  override func setUpWithError() throws { try engine.directory(home) }
  override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

  private func sample() throws -> Library {
    let root = Project(name: "产品 A")
    let a = Project(name: "PC端", parent: root.id)
    let b = Project(name: "PC端", parent: root.id)
    let file = Attachment(name: "截图 [1] #100%.png")
    let task = Action(
      title: "修复登录", project: a.id, tags: ["Bug", "中文"], flag: true, note: "一行\n第二行",
      finished: date, attachments: [file])
    let sub = Action(title: "验证", project: a.id, parent: task.id)
    try engine.directory(file.location(in: home).deletingLastPathComponent())
    try Data("sample".utf8).write(to: file.location(in: home))
    return Library(
      actions: [task, sub], projects: [root, a, b], tags: ["Bug", "中文", "其他"], version: 2)
  }

  func testReadableHistoryAndIncrementalFiles() throws {
    let data = try sample()
    let a = try XCTUnwrap(engine.snapshot(data, kind: .automatic, now: date))
    XCTAssertNil(try engine.snapshot(data, kind: .automatic, now: date.addingTimeInterval(3)))
    let b = try XCTUnwrap(engine.snapshot(data, kind: .manual, now: date.addingTimeInterval(4)))
    XCTAssertEqual(a.files, b.files)
    XCTAssertEqual(try engine.history().map(\.id), [b.id, a.id])
    let path = engine.root.appending(path: a.folder)
    let json = try String(contentsOf: path.appending(path: "library.json"), encoding: .utf8)
    XCTAssertTrue(json.contains("修复登录"))
    XCTAssertTrue(json.contains(date.ISO8601Format()))
    let md = try String(
      contentsOf: path.appending(path: "Projects/产品 A/PC端/README.md"), encoding: .utf8)
    XCTAssertTrue(md.contains("- [x] 🚩 修复登录"))
    XCTAssertTrue(md.contains("  - [ ] 验证"))
    XCTAssertTrue(md.contains("../../../../Attachments/"))
    XCTAssertTrue(
      FileManager.default.fileExists(
        atPath: path.appending(path: "Projects/产品 A/PC端 (2)/README.md").path))
    XCTAssertEqual(try engine.inspect(.history(a)).library, data)
    let file = try XCTUnwrap(data.actions[0].attachments?.first)
    try Data("changed".utf8).write(to: file.location(in: home))
    let c = try XCTUnwrap(engine.snapshot(data, kind: .manual))
    XCTAssertNotEqual(a.files, c.files)
    let recovered = try engine.inspect(.history(a), install: true).library
    let old = try XCTUnwrap(recovered.actions[0].attachments?.first)
    XCTAssertEqual(try Data(contentsOf: old.location(in: home)), Data("sample".utf8))
    XCTAssertEqual(try Data(contentsOf: file.location(in: home)), Data("changed".utf8))
  }

  func testStandaloneZipToFreshLibrary() throws {
    let data = try sample()
    let archive = home.appending(path: "全部.zip")
    try engine.export(data, scope: .all, format: .zip, to: archive)
    let fresh = home.appending(path: "new")
    let target = BackupEngine(home: fresh, options: BackupOptions())
    let store = Store(url: fresh.appending(path: "library.json"))
    XCTAssertEqual(try target.inspect(.zip(archive)).library, data)
    let restored = try target.inspect(.zip(archive), install: true)
    try store.install(restored.library, expectedRevision: store.revision)
    XCTAssertEqual(Store(url: fresh.appending(path: "library.json")).data, data)
    XCTAssertEqual(
      try Data(contentsOf: store.file(data.actions[0].attachments![0])), Data("sample".utf8))
    let partial = home.appending(path: "部分.zip")
    try engine.export(data, scope: .task(data.actions[0].id), format: .zip, to: partial)
    XCTAssertThrowsError(try target.inspect(.zip(partial)))
  }

  func testSubsetAndMirror() throws {
    var data = try sample()
    let json = home.appending(path: "one.json")
    try engine.export(data, scope: .task(data.actions[1].id), format: .json, to: json)
    let task = try BackupFormat.decode(Library.self, from: json)
    XCTAssertEqual(task.actions.count, 1)
    XCTAssertNil(task.actions.first?.parent)
    XCTAssertTrue(task.tags.isEmpty)
    let folder = try data.subset(.project(data.projects[1].id))
    XCTAssertEqual(folder.projects.count, 1)
    XCTAssertEqual(folder.actions.count, 2)
    XCTAssertNil(folder.projects[0].parent)
    let worker = BackupEngine(home: home, options: BackupOptions(mirror: home))
    try worker.syncMirror(data)
    data.actions[1].title = "修改成功"
    try worker.syncMirror(data)
    let path = try XCTUnwrap(worker.mirror).appending(path: "Projects/产品 A/PC端/README.md")
    XCTAssertTrue(try String(contentsOf: path, encoding: .utf8).contains("修改成功"))
    XCTAssertTrue(try String(contentsOf: path, encoding: .utf8).contains("../../../Attachments/"))
  }

  func testCorruptionAndStaleWriteDoNotReplaceLibrary() throws {
    let data = try sample()
    let store = Store(url: database)
    store.data = data
    let version = store.revision
    let item = try XCTUnwrap(engine.snapshot(data, kind: .manual))
    let file = data.actions[0].attachments![0]
    let hash = try XCTUnwrap(item.files[file.id.uuidString])
    let blob = engine.root.appending(path: "Attachments/\(file.id.uuidString)/\(hash)/\(file.name)")
    try Data("bad".utf8).write(to: blob)
    XCTAssertThrowsError(try engine.inspect(.history(item), install: true))
    try Data().write(to: engine.root.appending(path: item.folder + "/library.json"))
    XCTAssertThrowsError(try engine.inspect(.history(item)))
    store.data.actions[0].title = "新修改"
    XCTAssertThrowsError(try store.install(data, expectedRevision: version))
    XCTAssertEqual(Store(url: database).data.actions[0].title, "新修改")
  }

  func testRejectBrokenLinksAndUnsafeNames() throws {
    let original = try sample()
    var data = original
    data.actions[0].parent = data.actions[1].id
    XCTAssertThrowsError(try data.checkedFiles())
    data = original
    data.projects[0].parent = data.projects[1].id
    XCTAssertThrowsError(try data.checkedFiles())
    data = original
    data.actions[1].project = data.projects[0].id
    XCTAssertThrowsError(try data.checkedFiles())
    data = original
    data.actions[0].attachments?[0].name = "../library.json"
    XCTAssertThrowsError(try data.checkedFiles())
    data = original
    data.actions.append(data.actions[0])
    XCTAssertThrowsError(try data.checkedFiles())
  }

  func testRetentionKeepsManualSafetyAndMonthlyCopies() throws {
    let data = try sample()
    let old = Calendar.current.date(byAdding: .month, value: -15, to: date)!
    let january = Calendar.current.date(byAdding: .month, value: -1, to: date)!
    let manual = try XCTUnwrap(engine.snapshot(data, kind: .manual, now: old))
    let safety = try XCTUnwrap(engine.snapshot(data, kind: .safety, now: old))
    var changed = data
    for time in [old, january, january.addingTimeInterval(3), date, date.addingTimeInterval(5)] {
      changed.actions[0].title = time.description
      try engine.snapshot(changed, kind: .automatic, now: time)
    }
    let records = try engine.history()
    XCTAssertEqual(records.count, 4)
    XCTAssertEqual(try engine.inspect(.history(manual)).library, data)
    XCTAssertEqual(try engine.inspect(.history(safety)).library, data)
    XCTAssertEqual(try engine.inspect(.history(records[0])).library, changed)
  }
}

extension BackupTests {
  func testMirrorRefusesForeignChangesAndNestedBackups() throws {
    let data = try sample()
    let worker = BackupEngine(home: home, options: BackupOptions(mirror: home))
    try worker.syncMirror(data)
    let mirror = try XCTUnwrap(worker.mirror)
    let extra = mirror.appending(path: "私人文档.md")
    try Data("保留".utf8).write(to: extra)
    XCTAssertThrowsError(try worker.syncMirror(data))
    XCTAssertEqual(try Data(contentsOf: extra), Data("保留".utf8))
    let nested = BackupEngine(home: home, options: BackupOptions(destination: mirror, mirror: home))
    XCTAssertThrowsError(try nested.snapshot(data, kind: .manual))
  }

  func testFractionalDatesAndAutomaticExit() throws {
    let store = Store(url: database)
    var data = try sample()
    data.actions[0].finished = Date(timeIntervalSinceReferenceDate: 812345678.123456)
    store.data = data
    store.backups.check(store, exiting: true)
    store.backups.check(store, exiting: true)
    let records = try engine.history()
    XCTAssertEqual(records.count, 1)
    XCTAssertEqual(try engine.inspect(.history(XCTUnwrap(records.first))).library, data)
    XCTAssertEqual(Store(url: database).data, data)
  }

  func testDisabledMarkdownAndMissingVolume() throws {
    let data = try sample()
    let worker = BackupEngine(home: home, options: BackupOptions(markdown: false))
    let record = try XCTUnwrap(worker.snapshot(data, kind: .manual))
    XCTAssertFalse(
      FileManager.default.fileExists(
        atPath: worker.root.appending(path: record.folder + "/Projects").path))
    XCTAssertEqual(try worker.inspect(.history(record)).library, data)
    let missing = home.appending(path: "missing")
    let offline = BackupEngine(home: home, options: BackupOptions(destination: missing))
    XCTAssertThrowsError(try offline.snapshot(data, kind: .manual))
    XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
  }
}

extension BackupTests {
  func testImportProjectFromPartialZip() throws {
    let data = try sample()
    let zip = home.appending(path: "项目.zip")
    let id = data.projects[1].id
    try engine.export(data, scope: .project(id), format: .zip, to: zip)
    let target = BackupEngine(home: home.appending(path: "import"), options: BackupOptions())
    let view = try target.inspect(.zip(zip), previewSubset: true)
    XCTAssertEqual(view.library.projects.count, 1)
    XCTAssertThrowsError(try target.inspect(.zip(zip), install: true, previewSubset: true))
    let branch = try target.inspect(.zip(zip), install: true, project: id)
    var merged = data
    try merged.appendProjectCopy(branch.library, root: id)
    XCTAssertEqual(Array(merged.actions.prefix(data.actions.count)), data.actions)
    XCTAssertEqual(merged.actions.last?.parent, merged.actions[2].id)
    XCTAssertNotEqual(merged.actions.last?.project, id)
    XCTAssertEqual(merged.projects.last?.name, "PC端" + tr("（导入）"))
    let file = try XCTUnwrap(merged.actions[2].attachments?.first)
    XCTAssertEqual(try Data(contentsOf: file.location(in: target.home)), Data("sample".utf8))
    XCTAssertNoThrow(try merged.checkedFiles())
  }
}
