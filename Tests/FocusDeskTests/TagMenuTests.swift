import SwiftUI
import XCTest

@testable import FocusDesk

final class TagMenuTests: XCTestCase {
  @MainActor func testNativePaletteAndActions() async throws {
    _ = NSApplication.shared
    var selected = 6
    var renamed = false
    var removed = false
    let anchor = OutlineContextMenu.Anchor()
    let menu = anchor.tagMenu(
      selected: selected, choose: { selected = $0 }, rename: { renamed = true },
      remove: { removed = true })
    let palette = try XCTUnwrap(menu.items.first?.submenu)
    XCTAssertEqual(palette.items.map(\.title), TagPalette.labels)
    XCTAssertEqual(palette.items.filter { $0.state == .on }.map(\.tag), [selected])
    var inks = Set<NSColor>()
    for item in palette.items {
      XCTAssertEqual(item.image?.isTemplate, false)
      let title = try XCTUnwrap(item.attributedTitle)
      XCTAssertEqual(title.string, item.title)
      let ink = try XCTUnwrap(
        title.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
      inks.insert(ink)
      anchor.menu(palette, willHighlight: item)
      XCTAssertNotEqual(item.attributedTitle, title)
      anchor.menu(palette, willHighlight: nil)
      XCTAssertEqual(item.attributedTitle, title)
    }
    XCTAssertEqual(inks.count, TagPalette.colors.count)
    palette.performActionForItem(at: 2)
    XCTAssertEqual(selected, 2)
    menu.performActionForItem(at: 1)
    XCTAssertTrue(renamed)
    XCTAssertFalse(removed)
    menu.performActionForItem(at: 2)
    XCTAssertTrue(removed)
  }

  @MainActor func testFolderColorsInheritAndReset() async throws {
    _ = NSApplication.shared
    let home = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let store = Store(url: home.appending(path: "library.json"))
    let root = Project(name: "Root", color: 6)
    let child = Project(name: "Child", parent: root.id)
    store.data.projects = [root, child]
    let anchor = OutlineContextMenu.Anchor()
    func palette(_ id: UUID) throws -> NSMenu {
      let menu = NSMenu()
      let project = try XCTUnwrap(store.data.project(id))
      anchor.addProjectTools(to: menu, store: store, project: project) { _ in
        XCTFail("Unexpected panel")
      }
      return try XCTUnwrap(menu.items.first { $0.title == tr("文件夹颜色") }?.submenu)
    }
    let colors = try palette(child.id)
    XCTAssertEqual(colors.items.first?.state, .on)
    XCTAssertEqual(colors.items.dropFirst(2).map(\.title), TagPalette.labels)
    XCTAssertTrue(
      colors.items.dropFirst(2).allSatisfy {
        $0.image?.isTemplate == false && $0.attributedTitle != nil
      })
    XCTAssertEqual(store.data.styled(child).color, 6)
    colors.performActionForItem(at: 3)
    XCTAssertEqual(store.data.project(child.id)?.color, 1)
    XCTAssertEqual(try palette(child.id).items[3].state, .on)
    try palette(child.id).performActionForItem(at: 0)
    XCTAssertNil(store.data.project(child.id)?.color)
    try palette(root.id).performActionForItem(at: 4)
    XCTAssertEqual(store.data.styled(child).color, 2)
    store.replay(redo: false)
    XCTAssertEqual(store.data.styled(child).color, 6)
  }

  @MainActor func testSidebarNamingAndDeletion() async {
    let root = Project(name: "Root")
    let child = Project(name: "Child", parent: root.id)
    var data = Library(projects: [root, child])
    XCTAssertEqual(Sidebar.NameEdit().prompt(in: data), tr("添加项目"))
    XCTAssertEqual(Sidebar.NameEdit(parent: root.id).prompt(in: data), tr("添加子目录"))
    XCTAssertEqual(Sidebar.NameEdit(tag: true).prompt(in: data), tr("添加标签"))
    XCTAssertEqual(Sidebar.NameEdit(original: .project(root.id)).prompt(in: data), tr("项目名称"))
    XCTAssertEqual(Sidebar.NameEdit(original: .project(child.id)).prompt(in: data), tr("目录名称"))
    XCTAssertFalse(data.isEmptyProject(root.id))
    XCTAssertTrue(data.isEmptyProject(child.id))
    data.actions.append(Action(title: "Done", project: child.id, finished: Date()))
    XCTAssertFalse(data.isEmptyProject(child.id))
  }
}
