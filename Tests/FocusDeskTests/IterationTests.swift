import XCTest

@testable import FocusDesk

final class IterationTests: XCTestCase {
  let home = FileManager.default.temporaryDirectory.appending(path: "FocusDesk-Iteration-\(UUID())")
  var url: URL { home.appending(path: "library.json") }
  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: home.path) {
      try FileManager.default.removeItem(at: home)
    }
  }
  func testLeaseAndDraft() throws {
    var lease: LibraryLease? = try LibraryLease(home: home)
    XCTAssertNotNil(lease)
    XCTAssertThrowsError(try LibraryLease(home: home))
    lease = nil
    let second = try LibraryLease(home: home)
    let store = Store(url: url)
    store.lease = second
    let p = Project(name: "A")
    store.data.projects = [p]
    let draft = DraftRecord(
      task: Action(title: "草稿", project: p.id, note: "正文"), after: nil, imports: [])
    store.saveDraft(draft)
    XCTAssertEqual(Store(url: url).readDraft(), draft)
    store.data.actions = [draft.task]
    XCTAssertNil(store.readDraft())
    var task = draft.task
    task.note = "新版"
    store.data.actions = [task]
    XCTAssertEqual(try store.history.versions(task.id).map(\.note), ["新版", "正文"])
    store.data.recycle([task.id])
    store.purge([task.id])
    XCTAssertTrue(try store.history.versions(task.id).isEmpty)
  }

  func testBranchesAndTemplates() throws {
    let a = Project(name: "A")
    let b = Project(name: "B", parent: a.id)
    let c = Project(name: "C", parent: b.id)
    let d = Project(name: "D", parent: b.id, archived: true)
    let f = Attachment(name: "file.txt")
    let t = Action(
      title: "T", project: c.id, tags: ["Tag"], note: "Note", finished: Date(), attachments: [f])
    let sub = Action(title: "sub", project: c.id, parent: t.id)
    var data = Library(actions: [t, sub], projects: [a, b, c, d], tags: ["Tag"], version: 2)
    let copy = try data.copyBranch(b.id, reset: true)
    XCTAssertEqual(data.children(a.id).map(\.id), [b.id, copy])
    XCTAssertEqual(data.children(copy).count, 1)
    let copied = try XCTUnwrap(data.children(copy).first)
    let tasks = data.actions.filter { $0.project == copied.id }
    XCTAssertEqual(tasks.count, 2)
    XCTAssertEqual(tasks.last?.parent, tasks.first?.id)
    XCTAssertNil(tasks.first?.finished)
    XCTAssertEqual(tasks.first?.attachments, [f])
    XCTAssertEqual(tasks.first?.tags, t.tags)
    XCTAssertEqual(data.action(t.id), t)
    try data.saveTemplate(b.id, name: "结构")
    let template = try XCTUnwrap(data.templates?.first)
    let root = try data.instantiate(template, name: "新项目")
    XCTAssertEqual(data.children(nil).first?.id, root)
    XCTAssertEqual(data.children(root).map(\.name), ["C"])
    XCTAssertEqual(data.actions.count, 4)
    XCTAssertNil(try data.subset(.project(root)).templates)
    XCTAssertEqual(
      try BackupFormat.decode(Library.self, bytes: BackupFormat.libraryData(data)), data)
    XCTAssertEqual(try data.checkedFiles(), [f])
  }

  func testCopyCutAndCycle() throws {
    let a = Project(name: "A")
    let b = Project(name: "B")
    let t = Action(title: "T", project: a.id)
    let sub = Action(title: "S", project: a.id, parent: t.id)
    let anchor = Action(title: "Dest", project: b.id)
    var data = Library(actions: [t, sub, anchor], projects: [a, b], tags: ["tag"], version: 2)
    let old = data
    XCTAssertTrue(
      data.pasteBranch([t.id], moving: true, project: a.id, after: sub.id, tag: nil).isEmpty)
    XCTAssertEqual(old, data)
    let ids = data.pasteBranch(
      [t.id, sub.id], moving: false, project: b.id, after: anchor.id, tag: "tag")
    XCTAssertEqual(ids.count, 1)
    XCTAssertEqual(data.action(ids.first)?.tags, ["tag"])
    XCTAssertEqual(data.actions.filter { $0.parent == ids.first }.count, 1)
    XCTAssertEqual(
      data.pasteBranch([t.id], moving: true, project: b.id, after: nil, tag: nil), [t.id])
    XCTAssertEqual(data.action(sub.id)?.project, b.id)
    XCTAssertNoThrow(try data.checkedFiles())
  }

  func testPinAndArchive() {
    let a = Project(name: "A", archived: true)
    let b = Project(name: "B")
    let c = Project(name: "C", pinned: true)
    var lib = Library(projects: [a, b, c])
    let active = LibraryIndex(lib)
    XCTAssertEqual(active.groups[nil]?.map(\.id), [c.id, b.id])
    lib.customize(b.id) { $0.name = "renamed" }
    XCTAssertEqual(lib.project(a.id)?.name, "A")
    XCTAssertEqual(lib.project(b.id)?.name, "renamed")
  }

  func testRenameAndAudit() throws {
    let store = Store(url: url)
    let p = Project(name: "A")
    store.data.projects = [p]
    let input = home.appending(path: "alpha.txt")
    try Data("abc".utf8).write(to: input)
    let old = try store.importFile(input)
    let new = try store.renamedFile(old, name: "beta.txt")
    XCTAssertNotEqual(new.id, old.id)
    XCTAssertThrowsError(try store.renamedFile(old, name: "../x"))
    XCTAssertEqual(try Data(contentsOf: store.file(old)), try Data(contentsOf: store.file(new)))
    store.data.actions = [Action(title: "T", project: p.id, attachments: [new])]
    let report = try StorageReport.inspect(store.data, home: home)
    XCTAssertEqual(report.bytes, 6)
    XCTAssertEqual(report.issues.count, 1)
  }

  func testRemoveAttachmentIsScopedAndUndoable() throws {
    let store = Store(url: url)
    let p = Project(name: "A")
    store.data.projects = [p]
    let input = home.appending(path: "shared.txt")
    try Data("shared".utf8).write(to: input)
    let shared = try store.importFile(input)
    let other = try store.importFile(input)
    let a = Action(title: "A", project: p.id, attachments: [shared, other])
    let b = Action(title: "B", project: p.id, attachments: [shared])
    store.data.actions = [a, b]
    store.removeAttachments([shared.id], from: a.id)
    XCTAssertEqual(store.data.action(a.id)?.attachments, [other])
    XCTAssertEqual(store.data.action(b.id), b)
    store.replay(redo: false)
    XCTAssertEqual(store.data.action(a.id), a)
    store.removeAttachments([shared.id, other.id], from: a.id)
    store.finishSession()
    XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(shared).path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(other).path))
  }

  func testRetryWrite() throws {
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    let store = Store(url: url, background: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    store.data.projects = [Project(name: "saved")]
    store.flush()
    XCTAssertTrue(store.saveFailed)
    try FileManager.default.removeItem(at: url)
    store.retrySave()
    XCTAssertFalse(store.saveFailed)
    XCTAssertEqual(Store(url: url).data, store.data)
  }
}
