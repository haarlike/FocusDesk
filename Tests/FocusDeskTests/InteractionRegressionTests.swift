import SwiftUI
import XCTest

@testable import FocusDesk

extension ProjectSheet: DynamicProperty {}

private struct TemplateHarness: View {
  var sheet: ProjectSheet
  let ready: (ProjectSheet) -> Void
  var body: some View { sheet.body.onAppear { ready(sheet) } }
}

final class InteractionRegressionTests: XCTestCase {
  @MainActor func testSavePanelOnlyHandlesSelectAll() async throws {
    func matches(_ key: String, _ flags: NSEvent.ModifierFlags) throws -> Bool {
      let event = try XCTUnwrap(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
          windowNumber: 0, context: nil, characters: key, charactersIgnoringModifiers: key,
          isARepeat: false, keyCode: 0))
      return AttachmentSave.isSelectAll(event)
    }
    XCTAssertTrue(try matches("a", .command))
    XCTAssertTrue(try matches("A", [.capsLock, .command]))
    XCTAssertFalse(try matches("a", []))
    XCTAssertFalse(try matches("a", .control))
    XCTAssertFalse(try matches("a", [.command, .shift]))
    XCTAssertFalse(try matches("a", [.command, .option]))
    XCTAssertFalse(try matches("a", [.command, .control]))
    XCTAssertFalse(try matches("v", .command))
  }

  @MainActor func testTemplateDefaultActionReadsLatestNameOnce() async throws {
    _ = NSApplication.shared
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(url: dir.appending(path: "library.json"))
    let project = Project(name: "Original")
    store.data = Library(projects: [project], version: 2)
    var mounted: ProjectSheet?
    let view = TemplateHarness(
      sheet: ProjectSheet(store: store, mode: .templates(project), created: { _ in XCTFail() })
    ) { mounted = $0 }
    let host = NSHostingView(rootView: view)
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
      window.contentView = nil
      window.close()
    }
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(100))
    let sheet = try XCTUnwrap(mounted)
    let submit = sheet.commit
    sheet.name = "  "
    submit()
    XCTAssertTrue(store.data.templates?.isEmpty ?? true)
    sheet.name = "  Custom name  "
    submit()
    submit()
    XCTAssertEqual(store.data.templates?.map(\.name), ["Custom name"])
    store.flush()
  }

  func testFilteredLocationIncludesHiddenParents() {
    let top = Project(name: "A")
    let sub = Project(name: "B", parent: top.id)
    let root = Action(title: "parent", project: sub.id)
    let child = Action(title: "child", project: sub.id, parent: root.id, tags: ["only"])
    let data = Library(actions: [root, child], projects: [top, sub], tags: ["only"])
    XCTAssertEqual(data.outline(.tag("only"), .all).flatMap(\.tasks), [child])
    XCTAssertEqual(LibraryIndex(data).location(child), "A / B › parent")
    XCTAssertEqual(data.location(child), LibraryIndex(data).location(child))
  }

  func testRestoreSelectionRebuildsTreeAndLeavesUnselectedInTrash() {
    let p = Project(name: "A")
    let a = Action(title: "A", project: p.id)
    let b = Action(title: "B", project: p.id, parent: a.id)
    let c = Action(title: "C", project: p.id, parent: b.id)
    let d = Action(title: "D", project: p.id)
    let e = Action(title: "E", project: p.id)
    var data = Library(actions: [a, b, c, d, e], projects: [p])
    data.recycle([a.id, b.id, d.id, e.id])
    XCTAssertNil(data.action(c.id)?.parent)
    data.recoverSelection([a.id, b.id, d.id])
    XCTAssertEqual(data.outline(.project(p.id), .all).flatMap(\.tasks), [a, b, c, d])
    XCTAssertEqual(data.trash?.map(\.id), [e.id])
  }

  func testSearchShowsDistantHitAndPreservesGraphemes() {
    let text = String(repeating: "👩🏽‍💻", count: 200) + "Needle" + String(repeating: "尾", count: 200)
    let result = LibraryPanel.snippet(text, phrase: "needle")
    XCTAssertTrue(result.hasPrefix("…👩🏽‍💻"))
    XCTAssertTrue(result.hasSuffix("…"))
    XCTAssertTrue(result.contains("Needle"))
    XCTAssertLessThan(result.count, 80)
  }

  func testCurrentAndBackupRemainDistinct() throws {
    let item = Action(title: "Today", note: "Live")
    var saved = item
    saved.note = "Yesterday"
    let row = try XCTUnwrap(
      TaskDifference.compare(Library(actions: [item]), Library(actions: [saved])).first)
    XCTAssertEqual(row.change, "修改")
    XCTAssertEqual(row.current, item)
    XCTAssertEqual(row.saved, saved)
  }

  func testZipErrorNamesMissingEntry() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let archive = dir.appending(path: "broken.zip")
    try Data("broken".utf8).write(to: archive)
    XCTAssertThrowsError(
      try BackupArchive.read("library.json", from: archive, to: dir.appending(path: "out"))
    ) {
      XCTAssertTrue($0.localizedDescription.contains("library.json"))
    }
  }

  @MainActor func testRTFHasRichFormatting() async throws {
    let data = Data(#"{\rtf1\ansi Hello \b World\b0}"#.utf8)
    let text = try XCTUnwrap(RichPreview.decode(data))
    XCTAssertEqual(text.string, "Hello World")
    let font = try XCTUnwrap(text.attribute(.font, at: 7, effectiveRange: nil) as? NSFont)
    XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))
  }
}
