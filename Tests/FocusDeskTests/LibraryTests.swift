import AppKit
import XCTest

@testable import FocusDesk

final class LibraryTests: XCTestCase {
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  var url: URL { root.appending(path: "library.json") }
  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: root.path) {
      try FileManager.default.removeItem(at: root)
    }
  }

  func testMigration() throws {
    let p = Project(name: "项目", folder: "工作")
    let t = Action(
      title: "旧任务", project: p.id, tags: ["标签"], flag: true, note: "描述", finished: Date())
    let d = Library(actions: [t, Action(title: "未归类")], projects: [p], tags: ["标签"])
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let bytes = try JSONEncoder().encode(d)
    try bytes.write(to: url)
    let migrated = Store(url: url).data
    XCTAssertEqual(migrated.path(p.id), "工作 / 项目")
    XCTAssertEqual(migrated.tasks(.project(p.id), .done), [t])
    XCTAssertEqual(migrated.project(migrated.actions.last?.project)?.name, tr("未归类"))
    XCTAssertEqual(migrated.actions.last?.title, "未归类")
    XCTAssertEqual(Store(url: url).data, migrated)
    let files = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil)
    let backup = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("library-v1-") })
    XCTAssertEqual(try Data(contentsOf: backup), bytes)
  }

  func testMoveTree() {
    let a = Project(name: "A")
    let b = Project(name: "B")
    let c = Project(name: "C")
    var d = Library(projects: [a, b, c])
    XCTAssertEqual(d.previous(b.id), a.id)
    XCTAssertTrue(d.move(b.id, into: a.id))
    XCTAssertTrue(d.move(c.id, into: b.id))
    XCTAssertFalse(d.move(a.id, into: c.id))
    XCTAssertFalse(d.move(a.id, into: a.id))
    d.outdent(b.id)
    XCTAssertEqual(d.path(c.id), "B / C")
    XCTAssertTrue(d.move(b.id, into: nil, before: a.id))
    XCTAssertEqual(d.children(nil).map(\.id), [b.id, a.id])
  }

  func testDirectTasksAndFilters() {
    let a = Project(name: "A")
    let b = Project(name: "B", parent: a.id)
    let x = Action(title: "X", project: a.id, tags: ["T"])
    let y = Action(title: "Y", project: a.id, flag: true, finished: Date())
    let z = Action(title: "Z", project: b.id, tags: ["T"])
    var d = Library(actions: [x, y, z], projects: [a, b], tags: ["T"])
    XCTAssertEqual(d.tasks(.project(a.id), .all), [x, y])
    XCTAssertEqual(d.tasks(.project(a.id), .remaining), [x])
    XCTAssertEqual(d.tasks(.project(a.id), .done), [y])
    XCTAssertEqual(d.tasks(.project(a.id), .flagged), [y])
    XCTAssertEqual(d.tasks(.tag("T"), .all), [x, z])
    d.changeTag("T", to: "Q")
    XCTAssertEqual(d.tasks(.tag("Q"), .all).count, 2)
  }

  func testLocalAttachments() throws {
    let store = Store(url: url)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let source = root.appending(path: "资料.txt")
    try Data("hello".utf8).write(to: source)
    let file = try store.importFile(source)
    let second = try store.importFile(source)
    try FileManager.default.removeItem(at: source)
    store.data.actions = [Action(title: "1\n2", note: "a\nb", attachments: [file])]
    store.discard([file, second])
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(second).path))
    XCTAssertEqual(try Data(contentsOf: store.file(file)), Data("hello".utf8))
    XCTAssertEqual(Store(url: url).data, store.data)
    store.data.actions = []
    store.discard([file])
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(file).path))
  }

  func testBadData() throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let bytes = Data("bad".utf8)
    try bytes.write(to: url)
    let store = Store(url: url)
    XCTAssertTrue(store.locked)
    store.data = Library()
    XCTAssertEqual(try Data(contentsOf: url), bytes)
  }
}

extension LibraryTests {
  func testNestedOutline() {
    let a = Project(name: "Root")
    let other = Project(name: "Other")
    let b = Project(name: "Folder", parent: a.id)
    let c = Project(name: "Child", parent: b.id)
    let x = Action(title: "x", project: b.id)
    let y = Action(title: "y", project: c.id, flag: true)
    let d = Library(
      actions: [x, y, Action(title: "unrelated", project: other.id)], projects: [a, other, b, c])
    let sections = d.outline(.project(a.id), .all)
    XCTAssertEqual(sections.map(\.depth), [0, 1, 2])
    XCTAssertEqual(sections.map(\.tasks), [[], [x], [y]])
    XCTAssertEqual(d.outline(.project(b.id), .flagged).flatMap(\.tasks), [y])
  }

  func testPasteboard() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("文字", forType: .string)
    XCTAssertTrue(IncomingAttachment.read(board).isEmpty)
    board.clearContents()
    let file = URL(fileURLWithPath: #filePath)
    board.writeObjects([file as NSURL])
    guard case .file(let copied) = IncomingAttachment.read(board).first else {
      return XCTFail("Missing file")
    }
    XCTAssertEqual(file.path, copied.path)
    board.clearContents()
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    board.setData(bitmap.tiffRepresentation, forType: .tiff)
    let store = Store(url: url)
    let attachment = try store.importAttachment(XCTUnwrap(IncomingAttachment.read(board).first))
    XCTAssertNotNil(NSImage(contentsOf: store.file(attachment)))
  }
}

extension LibraryTests {
  func testTaskHierarchyAndOrder() throws {
    let p = Project(name: "P")
    let a = Action(title: "a", project: p.id)
    let b = Action(title: "b", project: p.id)
    let c = Action(title: "c", project: p.id)
    let d = Action(title: "d", project: p.id)
    var data = Library(actions: [a, b, c, d], projects: [p], version: 2)
    XCTAssertEqual(data.previousTask(c, visible: [a.id, c.id]), a.id)
    XCTAssertTrue(data.moveTask(b.id, relativeTo: a.id, position: .inside))
    XCTAssertTrue(data.moveTask(c.id, relativeTo: b.id, position: .inside))
    XCTAssertFalse(data.moveTask(a.id, relativeTo: c.id, position: .inside))
    XCTAssertFalse(data.moveTask(b.id, relativeTo: b.id, position: .before))
    XCTAssertTrue(data.moveTask(d.id, relativeTo: a.id, position: .before))
    let store = Store(url: url)
    store.data = data
    let saved = Store(url: url).data
    let section = try XCTUnwrap(saved.outline(.project(p.id), .all).first)
    XCTAssertEqual(section.tasks.map(\.title), ["d", "a", "b", "c"])
    XCTAssertEqual(section.levels[c.id], 2)
    data.moveTask(b.id, relativeTo: a.id, position: .after)
    XCTAssertNil(data.action(b.id)?.parent)
    XCTAssertEqual(data.action(c.id)?.parent, b.id)
    XCTAssertEqual(data.outline(.project(p.id), .all).first?.levels[c.id], 1)
  }

  func testMovingSubtreeAndDeletingParent() {
    let p = Project(name: "P")
    let q = Project(name: "Q")
    let a = Action(title: "a", project: p.id)
    let b = Action(title: "b", project: p.id, parent: a.id, flag: true, note: "保留")
    let c = Action(title: "c", project: q.id)
    var data = Library(actions: [a, b, c], projects: [p, q])
    data.moveTask(a.id, relativeTo: c.id, position: .inside)
    XCTAssertEqual(data.action(b.id)?.project, q.id)
    XCTAssertTrue(data.outline(.project(p.id), .all)[0].tasks.isEmpty)
    let filtered = data.outline(.project(q.id), .flagged)[0]
    XCTAssertEqual(filtered.tasks.map(\.id), [b.id])
    XCTAssertEqual(filtered.levels[b.id], 0)
    data.removeTask(a.id)
    XCTAssertEqual(data.action(b.id)?.parent, c.id)
    XCTAssertEqual(data.action(b.id)?.note, "保留")
    data.moveTask(c.id, toProject: p.id)
    XCTAssertEqual(data.action(b.id)?.project, p.id)
    XCTAssertEqual(data.outline(.project(p.id), .all)[0].tasks.map(\.title), ["c", "b"])
  }
}

extension LibraryTests {
  func testIndependentFoldingAndFilters() throws {
    let root = Project(name: "Root")
    let folder = Project(name: "Folder", parent: root.id)
    let child = Project(name: "Child", parent: folder.id)
    let a = Action(title: "a", project: root.id)
    let b = Action(title: "b", project: root.id, parent: a.id)
    let c = Action(title: "c", project: root.id, parent: b.id, flag: true)
    let f = Action(title: "folder task", project: folder.id)
    let d = Library(actions: [a, b, c, f], projects: [root, folder, child])
    let collapsed = d.outline(
      .project(root.id), .all, foldedTasks: [a.id, b.id], foldedFolders: [folder.id])
    XCTAssertEqual(collapsed.map(\.tasks), [[a], []])
    XCTAssertEqual(collapsed[0].expandable, [a.id])
    XCTAssertTrue(collapsed[1].hasContents)
    let partial = d.outline(.project(root.id), .all, foldedTasks: [b.id])
    XCTAssertEqual(partial.map(\.tasks), [[a, b], [f], []])
    XCTAssertEqual(partial[0].expandable, [a.id, b.id])
    let filtered = d.outline(.project(root.id), .flagged, foldedTasks: [a.id, b.id])
    XCTAssertEqual(filtered[0].tasks, [c])
    XCTAssertTrue(filtered[0].expandable.isEmpty)
    XCTAssertEqual(
      d.outline(.project(folder.id), .all, foldedFolders: [folder.id]).map(\.tasks), [[f], []])
  }

  func testTaskLandingAndDragReset() {
    let a = Action(title: "parent")
    let b = Action(title: "child", parent: a.id)
    let c = Action(title: "target")
    let d = Library(actions: [a, b, c])
    let drag = TaskDrag()
    drag.bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    let frames = [
      a.id: CGRect(x: 20, y: 0, width: 350, height: 46),
      b.id: CGRect(x: 45, y: 47, width: 325, height: 46),
      c.id: CGRect(x: 45, y: 94, width: 325, height: 46),
    ]
    func at(_ x: CGFloat, _ y: CGFloat) -> TaskPosition? {
      drag.track(a, location: CGPoint(x: x, y: y), library: d, frames: frames)
      return drag.landing?.position
    }
    XCTAssertNil(at(150, 25))
    XCTAssertNil(at(150, 60))
    XCTAssertNil(at(-5, 120))
    XCTAssertEqual(at(25, 93.6), .before)
    XCTAssertEqual(at(25, 117), .inside)
    XCTAssertEqual(drag.point, CGPoint(x: 25, y: 117))
    XCTAssertEqual(at(200, 139), .after)
    XCTAssertEqual(drag.landing?.id, c.id)
    drag.reset()
    XCTAssertNil(drag.landing)
    XCTAssertNil(drag.source)
  }
}

extension LibraryTests {
  func testPreviewMatchesCommittedTreeOrder() throws {
    let p = Project(name: "项目")
    let a = Action(title: "父任务", project: p.id)
    let b = Action(title: "原子任务", project: p.id, parent: a.id)
    let c = Action(title: "同级任务", project: p.id)
    let item = Action(title: "拖动项", project: p.id)
    let original = Library(actions: [a, b, c, item], projects: [p])
    let drag = TaskDrag()
    drag.bounds = CGRect(x: 0, y: 0, width: 500, height: 400)
    let frames = [
      a.id: CGRect(x: 10, y: 0, width: 480, height: 46),
      b.id: CGRect(x: 34, y: 47, width: 456, height: 46),
      c.id: CGRect(x: 10, y: 94, width: 480, height: 46),
      item.id: CGRect(x: 10, y: 141, width: 480, height: 46),
    ]
    for (y, x, slotY, order) in [
      (2, 10, 0, [item.id, a.id, b.id, c.id]), (23, 34, 46, [a.id, item.id, b.id, c.id]),
      (45, 10, 93, [a.id, b.id, item.id, c.id]),
    ] {
      var d = original
      drag.track(item, location: CGPoint(x: 90, y: y), library: d, frames: frames)
      let landing = try XCTUnwrap(drag.landing)
      XCTAssertEqual(landing.slot.minX, CGFloat(x))
      XCTAssertEqual(landing.slot.minY, CGFloat(slotY))
      XCTAssertTrue(landing.apply(item.id, to: &d))
      XCTAssertEqual(d.outline(.project(p.id), .all)[0].tasks.map(\.id), order)
      XCTAssertEqual(d.action(item.id)?.parent, y == 23 ? a.id : nil)
    }
  }

  func testOnlyImmediateParentGuideIsShown() {
    XCTAssertNil(OutlineIndent.guideX(0))
    XCTAssertEqual(OutlineIndent.guideX(1), 15)
    XCTAssertEqual(OutlineIndent.guideX(2), 39)
    XCTAssertEqual(OutlineIndent.guideX(3), 63)
  }

  func testFolderAndRootDrop() throws {
    let p = Project(name: "P")
    let q = Project(name: "Q", parent: p.id)
    let a = Action(title: "A", project: p.id)
    let b = Action(title: "B", project: p.id, parent: a.id)
    var data = Library(actions: [a, b], projects: [p, q])
    let drag = TaskDrag()
    drag.bounds = CGRect(x: 0, y: 0, width: 500, height: 400)
    drag.track(
      a, location: CGPoint(x: 100, y: 165), library: data, frames: [:],
      folders: [q.id: CGRect(x: 10, y: 145, width: 480, height: 42)])
    let landing = try XCTUnwrap(drag.landing)
    XCTAssertEqual(landing.slot.minX, 34)
    XCTAssertEqual(landing.slot.minY, 187)
    XCTAssertTrue(landing.apply(a.id, to: &data))
    XCTAssertEqual(data.action(b.id)?.project, q.id)
    drag.reset()
    drag.track(
      a, location: CGPoint(x: 180, y: 50), library: data, frames: [:], root: p.id,
      addFrame: CGRect(x: 10, y: 30, width: 90, height: 42))
    let root = try XCTUnwrap(drag.landing)
    XCTAssertEqual(root.slot.minY, 30)
    XCTAssertTrue(root.apply(a.id, to: &data))
    XCTAssertEqual(data.action(b.id)?.project, p.id)
    XCTAssertEqual(data.action(b.id)?.parent, a.id)
  }
}

extension LibraryTests {
  func testDividerPromotesExpandedCompletedChild() throws {
    let p = Project(name: "项目")
    let a = Action(title: "test", project: p.id)
    let b = Action(title: "test2", project: p.id, flag: true)
    let c = Action(
      title: "测试3", project: p.id, parent: b.id, note: "说明",
      finished: Date(), attachments: [Attachment(name: "example.txt")])
    let drag = TaskDrag()
    drag.bounds = CGRect(x: 0, y: 0, width: 600, height: 400)
    let frames = [
      a.id: CGRect(x: 14, y: 6, width: 572, height: 46),
      b.id: CGRect(x: 14, y: 52.5, width: 572, height: 46),
      c.id: CGRect(x: 38, y: 99, width: 548, height: 105),
    ]
    for y in [49, 52, 52.25, 52.5, 56] {
      var d = Library(actions: [a, b, c], projects: [p])
      drag.track(c, location: CGPoint(x: 55, y: y), library: d, frames: frames)
      let preview = try XCTUnwrap(drag.landing)
      XCTAssertEqual(preview.slot.origin, frames[b.id]?.origin)
      XCTAssertTrue(preview.apply(c.id, to: &d))
      var promoted = c
      promoted.parent = nil
      XCTAssertEqual(d.outline(.project(p.id), .all)[0].tasks, [a, promoted, b])
    }
  }

  func testRightPaneDirectoryMoves() throws {
    let root = Project(name: "Root")
    let a = Project(name: "Alpha", parent: root.id)
    let b = Project(name: "Beta", parent: root.id)
    let c = Project(name: "Gamma", parent: a.id)
    let item = Action(title: "Task", project: c.id)
    let drag = TaskDrag()
    drag.bounds = CGRect(x: 0, y: 0, width: 600, height: 500)
    let original = Library(actions: [item], projects: [root, a, b, c])
    func preview(_ source: Project, _ y: CGFloat) -> TaskLanding? {
      drag.trackDirectory(
        source, location: CGPoint(x: 60, y: y), library: original,
        frames: [item.id: CGRect(x: 50, y: 142, width: 536, height: 46)],
        folders: [
          root.id: CGRect(x: 14, y: 0, width: 100, height: 42),
          a.id: CGRect(x: 14, y: 50, width: 572, height: 42),
          c.id: CGRect(x: 32, y: 100, width: 554, height: 42),
          b.id: CGRect(x: 14, y: 196, width: 572, height: 42),
        ], root: root.id)
      return drag.landing
    }
    XCTAssertNil(preview(a, 121))
    XCTAssertNil(preview(a, 71))
    XCTAssertNil(preview(b, 165))
    XCTAssertEqual(preview(b, 90)?.slot.minY, 188)
    XCTAssertEqual(preview(b, 121)?.slot.minY, 188)
    for (source, y, parent, order) in [
      (a, 235, root, [b, a, c]), (b, 52, root, [b, a, c]), (a, 215, b, [b, a, c]),
      (c, 20, root, [c, a, b]),
    ] {
      var d = original
      let slot = try XCTUnwrap(preview(source, CGFloat(y)))
      XCTAssertTrue(slot.apply(source.id, to: &d))
      XCTAssertEqual(d.project(source.id)?.parent, parent.id)
      XCTAssertEqual(
        d.outline(.project(root.id), .all).compactMap { $0.id.project }, [root.id] + order.map(\.id)
      )
      XCTAssertEqual(d.action(item.id), item)
    }
  }
}

extension LibraryTests {
  func testInsertAfterSelectionOrAppend() {
    let root = Project(name: "Root")
    let folder = Project(name: "Folder", parent: root.id)
    let parent = Action(title: "Parent", project: folder.id)
    let a = Action(title: "A", project: folder.id, parent: parent.id)
    let b = Action(title: "B", project: folder.id, parent: parent.id)
    let next = Action(title: "Next", project: folder.id)
    var d = Library(actions: [parent, next, a, b], projects: [root, folder])
    let child = Action(title: "New", project: root.id)
    let sibling = Action(title: "Sibling", project: root.id)
    d.insertTask(child, after: a.id)
    d.insertTask(sibling, after: parent.id)
    XCTAssertEqual(d.action(child.id)?.parent, parent.id)
    XCTAssertEqual(d.action(child.id)?.project, folder.id)
    XCTAssertEqual(
      d.outline(.project(folder.id), .all)[0].tasks.map(\.id),
      [parent.id, a.id, child.id, b.id, sibling.id, next.id])
    let end = Action(title: "Last", project: folder.id)
    d.insertTask(end, after: nil)
    XCTAssertEqual(d.outline(.project(folder.id), .all)[0].tasks.last, end)
  }

  func testVisibleNumbersByBranchAndFolder() {
    let p = Project(name: "Root")
    let q = Project(name: "Folder", parent: p.id)
    let a = Action(title: "A", project: p.id, flag: true)
    let b = Action(title: "B", project: p.id)
    let c = Action(title: "C", project: p.id, parent: a.id)
    let d = Action(title: "D", project: p.id, parent: a.id, flag: true)
    let e = Action(title: "E", project: p.id, parent: b.id, flag: true)
    let f = Action(title: "F", project: q.id)
    let data = Library(actions: [a, b, c, d, e, f], projects: [p, q])
    let all = data.outline(.project(p.id), .all)
    XCTAssertEqual(all[0].numbers, [a.id: 1, c.id: 1, d.id: 2, b.id: 2, e.id: 1])
    XCTAssertEqual(all[1].numbers, [f.id: 1])
    XCTAssertEqual(data.outline(.project(p.id), .flagged)[0].numbers, [a.id: 1, d.id: 1, e.id: 2])
    XCTAssertEqual(
      data.outline(.project(p.id), .all, foldedTasks: [a.id])[0].numbers,
      [a.id: 1, b.id: 2, e.id: 1])
  }
}
