import SwiftUI
import XCTest

@testable import FocusDesk

// Mount the same DynamicProperty fields as the production view in a test-only host.
// This exposes the live SwiftUI state for assertions without adding test hooks to the app.
extension ContentView: DynamicProperty {}

private struct WorkspaceHarness: View {
  var desk: ContentView
  let ready: (ContentView) -> Void
  var body: some View {
    desk.body.onAppear { ready(desk) }
  }
}

final class WorkspaceRenderingTests: XCTestCase {
  func testExamplePreservesTagsAndCanUndoInOneStep() throws {
    let home = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let store = Store(url: home.appending(path: "library.json"))
    store.data.tags = ["Keep", tr("待确认")]
    let initial = store.data
    let id = try XCTUnwrap(store.data.addExample())
    let example = store.data
    XCTAssertEqual(example.tags, initial.tags)
    XCTAssertEqual(example.outline(.project(id), .all).flatMap(\.tasks).count, 7)
    XCTAssertEqual(example.actions.filter { $0.parent != nil }.count, 2)
    XCTAssertNil(store.data.addExample())
    XCTAssertEqual(store.data, example)
    store.replay(redo: false)
    XCTAssertEqual(store.data, initial)
    store.replay(redo: true)
    XCTAssertEqual(store.data, example)
  }

  func testLocalizedExampleAndControls() throws {
    let english = try XCTUnwrap(Localization.tables["en"])
    for key in ["添加示例项目", "已完成任务删除线", "任务", "工具", "切换侧栏", "完成任务", "编辑任务"] {
      XCTAssertNotNil(english[key], key)
    }
  }

  // Render the real workspace in a private host. No screen recording or user library.
  @MainActor func testWorkspaceRendering() async throws {
    _ = NSApplication.shared
    let destination = ProcessInfo.processInfo.environment["FOCUSDESK_RENDER"]
    let original = Localization.shared.language
    defer { Localization.shared.language = original }
    Localization.shared.language = .english
    var example = Library(version: 2)
    let root = try XCTUnwrap(example.addExample())
    let task = example.actions[1]
    let home = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    func render(
      _ name: String, library: Library, state: WorkspaceState, dark: Bool = false,
      width: CGFloat = 1000
    ) async throws {
      let store = Store(url: home.appending(path: name + "/library.json"))
      store.data = library
      store.workspace.save(state, immediately: true)
      var mounted: ContentView?
      let view = WorkspaceHarness(desk: ContentView(store: store)) { mounted = $0 }
        .environment(\.locale, Localization.locale)
        .environment(\.colorScheme, dark ? .dark : .light)
        .accentColor(.purple).tint(.purple)
        .frame(width: width, height: 670)
        .background(Color(nsColor: .windowBackgroundColor))
      let host = NSHostingView(rootView: view)
      let rect = CGRect(x: 0, y: 0, width: width, height: 670)
      let window = NSWindow(
        contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.contentView = host
      window.isReleasedWhenClosed = false
      defer {
        window.contentView = nil
        window.close()
      }
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(300))
      host.layoutSubtreeIfNeeded()
      let pixels = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: pixels)
      XCTAssertEqual(host.bounds.width, width, accuracy: 1)
      XCTAssertGreaterThan(pixels.pixelsHigh, 450)
      XCTAssertEqual(store.data, library)
      func frame(_ label: String) async throws {
        try await Task.sleep(for: .milliseconds(250))
        host.layoutSubtreeIfNeeded()
        guard let destination else { return }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: destination).appending(path: label + ".png"))
      }
      if name == "welcome" {
        let desk = try XCTUnwrap(mounted)
        desk.addSampleProject()
        try await frame("sample")
        let focus = try XCTUnwrap(store.data.action(desk.selectedTask))
        XCTAssertTrue(focus.flag)
        XCTAssertTrue(focus.note.contains("⌘A"))
        XCTAssertEqual(desk.selection, .project(try XCTUnwrap(store.data.projects.first?.id)))
        XCTAssertEqual(desk.orderedIDs.count, 7)
        desk.addSampleProject()
        XCTAssertEqual(store.data.actions.count, 7)
      }
      if name == "large" {
        let desk = try XCTUnwrap(mounted)
        XCTAssertEqual(desk.orderedIDs.count, 10007)
        desk.filter = .flagged
        XCTAssertEqual(desk.orderedIDs.count, 2)
        desk.filter = .all
        desk.reveal = library.actions.last?.id
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNotNil(desk.taskFrames[library.actions.last!.id])
      }
      if name == "list" {
        let desk = try XCTUnwrap(mounted)
        XCTAssertEqual(desk.selection, .project(root))
        XCTAssertEqual(desk.orderedIDs.count, 7)
        desk.toggleFold(task.id, folder: false)
        XCTAssertEqual(desk.orderedIDs.count, 5)
        desk.toggleFold(task.id, folder: false)
        desk.selectedTask = task.id
        desk.toggle(desk.chosen, flag: false)
        XCTAssertNotNil(store.data.action(task.id)?.finished)
        store.replay(redo: false)
        XCTAssertEqual(store.data, library)
        desk.create(forceSibling: true)
        XCTAssertFalse(desk.commandsAvailable)
        XCTAssertEqual(desk.insertAfter, task.id)
        desk.draft?.title = "Add a keyboard regression test"
        try await frame("editor")
        XCTAssertTrue(desk.finish())
        XCTAssertTrue(desk.commandsAvailable)
        XCTAssertEqual(store.data.actions.count, 8)
        XCTAssertEqual(
          desk.orderedIDs[4],
          store.data.actions.first { $0.title == "Add a keyboard regression test" }?.id)
        store.replay(redo: false)
        desk.selectedTask = nil
        try await frame("reset")
        let source = library.actions[5]
        let target = library.actions[4]
        let rect = try XCTUnwrap(desk.taskFrames[target.id])
        let point = CGPoint(x: rect.midX, y: rect.midY)
        desk.dragItem(.task(source), to: point, ended: false)
        XCTAssertEqual(desk.move.landing?.id, target.id)
        try await frame("drag")
        desk.dragItem(.task(source), to: point, ended: true)
        XCTAssertEqual(store.data.action(source.id)?.parent, target.id)
        try await frame("dropped")
        desk.adjustIndent(true)
        XCTAssertNil(store.data.action(source.id)?.parent)
        try await frame("notes")
        let file = home.appending(path: "Release notes.md")
        try Data(
          "# Preview fix\n\nSave As now keeps keyboard focus in the filename field.\n\n## Regression checks\n\n- Select only the filename with ⌘A.\n- Check PNG and RTF attachments.\n- Close the preview and select tasks again."
            .utf8
        ).write(to: file)
        let imported = try await store.prepare(.file(file))
        desk.receive(imported, to: source.id)
        XCTAssertEqual(store.data.action(source.id)?.attachments, [imported])
        desk.selectedTask = source.id
        try await frame("attached")
        if let destination {
          let screenshot = URL(filePath: destination).appending(path: "main-light.png")
          let image = try await store.prepare(.file(screenshot))
          desk.receive(image, to: source.id)
          try await frame("files")
          store.replay(redo: false)
          let preview = NSHostingView(
            rootView:
              AttachmentViewer(file: imported, store: store, files: [imported])
              .environment(\.locale, Localization.locale)
              .background(Color(nsColor: .windowBackgroundColor)))
          preview.frame = CGRect(x: 160, y: 85, width: 680, height: 500)
          window.contentView = preview
          try await Task.sleep(for: .milliseconds(600))
          let bitmap = try XCTUnwrap(preview.bitmapImageRepForCachingDisplay(in: preview.bounds))
          preview.cacheDisplay(in: preview.bounds, to: bitmap)
          let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
          try png.write(to: URL(filePath: destination).appending(path: "markdown.png"))
          window.contentView = host
        }
        store.replay(redo: false)
        XCTAssertTrue(store.data.action(source.id)?.attachments?.isEmpty ?? true)
        let tagged = library.actions[2]
        desk.select(.tag(try XCTUnwrap(tagged.tags.first)))
        desk.selectedTask = tagged.id
        store.savingAttachment = true
        let selectAll = try XCTUnwrap(
          NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        XCTAssertNotNil(desk.handleKey(selectAll))
        XCTAssertEqual(desk.chosen, [tagged.id])
        store.savingAttachment = false
        desk.create(forceSibling: true)
        XCTAssertEqual(desk.draft?.parent, tagged.parent)
        desk.draft?.title = "Switch destination"
        desk.changeDestination(root)
        XCTAssertNil(desk.insertAfter)
        XCTAssertNil(desk.draft?.parent)
        XCTAssertEqual(desk.draft?.tags, tagged.tags)
        try await frame("tag-destination")
        let newID = try XCTUnwrap(desk.draft?.id)
        XCTAssertTrue(desk.finish())
        XCTAssertEqual(store.data.action(newID)?.project, root)
      }
      if let destination {
        let png = try XCTUnwrap(pixels.representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: destination).appending(path: name + ".png"))
      }
    }
    try await render("welcome", library: Library(version: 2), state: WorkspaceState())
    let normal = WorkspaceState(selection: .project(root))
    let detail = WorkspaceState(selection: .project(root), selected: task.id)
    try await render("main-light", library: example, state: detail)
    try await render("main-dark", library: example, state: detail, dark: true)
    try await render("list", library: example, state: normal)
    try await render(
      "fold", library: example,
      state: WorkspaceState(selection: .project(root), foldedTasks: [task.id]))
    try await render(
      "flags", library: example, state: WorkspaceState(selection: .project(root), filter: .flagged))
    var done = example
    done.actions[3].finished = Date()
    try await render("complete", library: done, state: normal)
    for language in AppLanguage.allCases where language != .system {
      Localization.shared.language = language
      var localized = Library(version: 2)
      let project = try XCTUnwrap(localized.addExample())
      let focus = try XCTUnwrap(localized.actions.first(where: { $0.flag }))
      XCTAssertTrue(focus.note.contains("⌘A"))
      let state = WorkspaceState(selection: .project(project), selected: focus.id)
      try await render(language.rawValue, library: localized, state: state, width: 760)
      try await render(
        language.rawValue + "-dark", library: localized, state: state, dark: true, width: 760)
    }
    if destination != nil {
      Localization.shared.language = .simplified
      var chinese = Library(version: 2)
      let id = try XCTUnwrap(chinese.addExample())
      let state = WorkspaceState(selection: .project(id), selected: chinese.actions[1].id)
      try await render("cn", library: chinese, state: state)
      try await render("cn-dark", library: chinese, state: state, dark: true)
      Localization.shared.language = .english
      var multi = example
      let other = Project(name: "Studio website", symbol: "globe")
      multi.projects.append(other)
      multi.actions.append(
        Action(
          title: "Review homepage on mobile", project: other.id, flag: true,
          note: "Check the download link on a narrow screen."))
      multi.actions.append(Action(title: "Publish the new portfolio", project: other.id))
      try await render(
        "studio", library: multi,
        state: WorkspaceState(selection: .project(other.id), selected: multi.actions.last?.id))
      try await render(
        "patch", library: multi,
        state: WorkspaceState(selection: .project(root), foldedFolders: [multi.projects[1].id]))
      try await render("expanded", library: multi, state: normal)
      try await render("resumed", library: multi, state: detail)
      try await render(
        "folder", library: multi,
        state: WorkspaceState(selection: .project(multi.projects[1].id), selected: task.id))
    }
    var large = example
    large.actions += (0..<10000).map { Action(title: "Item \($0)", project: root) }
    let start = Date()
    try await render("large", library: large, state: normal)
    print(
      "10k workspace including fixture write and layout settle:", Date().timeIntervalSince(start))
  }
}
