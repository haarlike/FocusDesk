import XCTest

@testable import FocusDesk

final class WorkflowTests: XCTestCase {
  let home = FileManager.default.temporaryDirectory.appending(path: "FocusDesk-workflows-\(UUID())")
  var database: URL { home.appending(path: "library.json") }
  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: home.path) {
      try FileManager.default.removeItem(at: home)
    }
  }

  func testDividersAroundVisibleTasks() {
    let a = Action(title: "A")
    let b = Action(title: "B", parent: a.id)
    let c = Action(title: "C")
    let d = Action(title: "D")
    func section(_ depth: Int, _ tasks: [Action]) -> TaskSection {
      TaskSection(id: .project(UUID()), depth: depth, tasks: tasks, filter: .all, foldedTasks: [])
    }
    let tree = [section(1, [a, b, c]), section(1, [d])]
    XCTAssertEqual(
      ContentView.hiddenDividers(in: tree, chosen: [], hoveredTask: b.id), [a.id, b.id])
    XCTAssertEqual(
      ContentView.hiddenDividers(in: tree, chosen: [b.id, d.id], hoveredTask: nil),
      [a.id, b.id, d.id])
    XCTAssertEqual(ContentView.hiddenDividers(in: tree, chosen: [], hoveredTask: nil), [])
    let adjacent = [section(1, [a]), section(0, [d])]
    XCTAssertEqual(
      ContentView.hiddenDividers(in: adjacent, chosen: [d.id], hoveredTask: nil), [a.id, d.id])
  }

  func testSearchCountsGroupingAndArchive() throws {
    let p = Project(name: "主项目")
    let q = Project(name: "子目录", parent: p.id)
    let first = Action(title: "Alpha", project: p.id, tags: ["需求"], note: "登录流程")
    let b = Action(
      title: "Beta", project: q.id, tags: ["需求"], attachments: [Attachment(name: "界面.png")])
    let c = Action(title: "Gamma", project: q.id, parent: b.id, finished: Date())
    var d = Library(actions: [first, b, c], projects: [p, q], tags: ["需求"], version: 2)
    let x = LibraryIndex(d)
    XCTAssertEqual(x.total[p.id], 3)
    XCTAssertEqual(x.remaining[p.id], 2)
    XCTAssertEqual(x.tags["需求"], 2)
    XCTAssertEqual(d.matching("登录", selection: nil), [first])
    XCTAssertEqual(d.matching("需求", selection: .project(q.id)), [b])
    XCTAssertEqual(d.matching(".PNG", selection: .project(p.id)), [b])
    XCTAssertEqual(d.matching("gamma", selection: nil), [c])
    d.archive(q.id, true)
    XCTAssertEqual(LibraryIndex(d).active.actions, [first])
    XCTAssertEqual(LibraryIndex(d).archived.map(\.id), [q.id])
    d.archive(q.id, false)
    XCTAssertEqual(LibraryIndex(d).active.actions, [first, b, c])
  }

  func testMultiDragAndCopy() {
    let p = Project(name: "项目")
    let items = ["A", "B", "C", "D"].map { Action(title: $0, project: p.id) }
    let child = Action(title: "A1", project: p.id, parent: items[0].id)
    var d = Library(actions: items + [child], projects: [p], version: 2)
    let after = TaskLanding(id: items[3].id, position: .after, folder: false, slot: .zero, hint: "")
    let chosen = [items[0].id, child.id, items[2].id]
    XCTAssertEqual(d.moveTogether(chosen, to: after, copying: false), [items[0].id, items[2].id])
    XCTAssertEqual(
      d.outline(.project(p.id), .all)[0].tasks.map(\.title), ["B", "D", "A", "A1", "C"])
    let inside = TaskLanding(
      id: items[1].id, position: .inside, folder: false, slot: .zero, hint: "")
    let copied = d.moveTogether(chosen, to: inside, copying: true)
    XCTAssertEqual(copied.count, 2)
    XCTAssertEqual(
      d.outline(.project(p.id), .all)[0].tasks.map(\.title),
      ["B", "A", "A1", "C", "D", "A", "A1", "C"])
    XCTAssertEqual(d.action(child.id)?.parent, items[0].id)
    XCTAssertNoThrow(try d.checkedFiles())
  }

  func testPasteAndUndoRedo() {
    let p = Project(name: "P")
    let template = Action(title: "", project: p.id)
    let store = Store(url: database)
    store.data.projects.append(p)
    let input = "- [ ] first\n  - [x] done\n  - child\n    - sub\n2. second"
    let ids = store.data.pasteTasks(input, template: template, after: nil, split: true)
    XCTAssertEqual(ids.count, 5)
    XCTAssertEqual(store.data.actions.map(\.parent), [nil, ids[0], ids[0], ids[2], nil])
    XCTAssertNotNil(store.data.actions[1].finished)
    XCTAssertTrue(store.data.taskMarkdown(ids).contains("    - [ ] sub"))
    store.replay(redo: false)
    XCTAssertTrue(store.data.actions.isEmpty)
    store.replay(redo: true)
    XCTAssertEqual(store.data.actions.count, 5)
    store.replay(redo: false)
    _ = store.data.pasteTasks(input, template: template, after: nil, split: false)
    XCTAssertFalse(store.canRedo)
    XCTAssertEqual(store.data.actions[0].title, input)
    XCTAssertEqual(Store(url: database).data, store.data)
  }

  func testTrashBackupExpiryAndSharedAttachment() throws {
    let store = Store(url: database)
    let p = Project(name: "项目")
    store.data.projects.append(p)
    let source = home.appending(path: "abc.txt")
    try Data("保留".utf8).write(to: source)
    let file = try store.importFile(source)
    let a = Action(title: "A", project: p.id, attachments: [file])
    let child = Action(title: "B", project: p.id, parent: a.id)
    store.data.actions = [a, child]
    store.data.recycle([a.id])
    XCTAssertNil(store.data.action(child.id)?.parent)
    let worker = store.backups.engine
    let item = try XCTUnwrap(worker.snapshot(store.data, kind: .manual))
    XCTAssertEqual(item.files.count, 1)
    XCTAssertEqual(try worker.inspect(.history(item)).library, store.data)
    store.data.recover(a.id)
    XCTAssertEqual(store.data.action(child.id)?.parent, a.id)
    let copy = try XCTUnwrap(store.data.duplicate(a.id))
    store.data.recycle([a.id], at: Date().addingTimeInterval(-32 * 86400))
    store.expireTrash()
    XCTAssertTrue(store.data.trash?.isEmpty == true)
    XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(file).path))
    store.data.recycle([copy])
    store.purge([copy])
    XCTAssertFalse(store.canUndo)
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(file).path))
    let restored = try worker.inspect(.history(item), install: true).library
    XCTAssertEqual(restored.trash?.first?.task, a)
    XCTAssertEqual(try Data(contentsOf: store.file(file)), Data("保留".utf8))
  }

  func testWorkspaceRoundTrip() throws {
    let store = Store(url: database)
    let p = Project(name: "A")
    store.data.projects.append(p)
    let id = UUID()
    let value = WorkspaceState(
      selection: .project(p.id), selected: id, filter: .flagged, foldedTasks: [id],
      foldedFolders: [p.id], sidebar: [p.id], positions: [.project(p.id): id], compact: true)
    store.workspace.save(value, immediately: true)
    XCTAssertEqual(Store(url: database).workspace.load(), value)
  }

  func testLargeLibrary() throws {
    for count in [1000, 5000, 10000] {
      let p = Project(name: "Perf")
      let tasks = (0..<count).map { Action(title: "Item \($0)", project: p.id, flag: $0 % 7 == 0) }
      let library = Library(actions: tasks, projects: [p], version: 2)
      let start = Date()
      let index = LibraryIndex(library)
      let tree = index.active.outline(.project(p.id), .all)
      XCTAssertEqual(tree.first?.tasks.count, count)
      XCTAssertEqual(index.active.matching("Item 999", selection: nil).first?.title, "Item 999")
      let end = Date()
      let bytes = try JSONEncoder().encode(library)
      print(
        "Bench \(count) index + outline + search \(Int(end.timeIntervalSince(start)*1000))ms encode \(Int(Date().timeIntervalSince(end)*1000))ms"
      )
      XCTAssertEqual(try JSONDecoder().decode(Library.self, from: bytes), library)
    }
  }
}

extension WorkflowTests {
  func testCoalescedWritesAndRestoreBarrier() throws {
    let store = Store(url: database, background: true)
    let p = Project(name: "项目")
    store.data.projects.append(p)
    for i in 1...150 { store.data.actions.append(Action(title: "任务 \(i)", project: p.id)) }
    store.flush()
    XCTAssertEqual(Store(url: database).data, store.data)
    store.data.actions[0].title = "修改"
    let replacement = Library(projects: [p], version: 2)
    try store.install(replacement, expectedRevision: store.revision)
    store.flush()
    XCTAssertEqual(Store(url: database).data, replacement)
    XCTAssertFalse(store.canUndo)
  }

  func testBatchDeletionAndRestoration() {
    let p = Project(name: "A")
    let a = Action(title: "A", project: p.id)
    let b = Action(title: "B", project: p.id, parent: a.id)
    let c = Action(title: "C", project: p.id, parent: b.id)
    let d = Action(title: "D", project: p.id)
    var data = Library(actions: [a, d, c, b], projects: [p], version: 2)
    data.recycle([a.id, b.id])
    XCTAssertEqual(data.actions.map(\.title), ["C", "D"])
    XCTAssertNil(data.action(c.id)?.parent)
    data.recover(b.id)
    data.recover(a.id)
    XCTAssertEqual(data.outline(.project(p.id), .all)[0].tasks, [a, b, c, d])
  }
}
