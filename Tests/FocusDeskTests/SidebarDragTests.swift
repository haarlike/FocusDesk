import XCTest

@testable import FocusDesk

final class SidebarDragTests: XCTestCase {
  let a = Project(name: "A")
  let b = Project(name: "B")
  let c = Project(name: "C")

  func frames(_ order: [Selection]) -> [Selection: CGRect] {
    Dictionary(
      uniqueKeysWithValues: order.enumerated().map {
        ($1, CGRect(x: 10, y: 80 + $0 * 37, width: 240, height: 35))
      })
  }

  func testReorderAndIndent() throws {
    var data = Library(projects: [a, b, c])
    let source = Selection.project(c.id)
    let rows = frames(data.projects.map { .project($0.id) })
    func resolve(_ y: CGFloat, dx: CGFloat = 0) -> SidebarLanding? {
      SidebarLanding.resolve(source, at: CGPoint(x: 110, y: y), dx: dx, frames: rows, data: data)
    }
    XCTAssertNil(resolve(0))
    XCTAssertNil(resolve(170, dx: 7))
    XCTAssertEqual(resolve(116)?.destination, .project(parent: nil, before: b.id))
    XCTAssertEqual(resolve(98)?.destination, .project(parent: a.id, before: nil))
    let indent = try XCTUnwrap(resolve(170, dx: 20))
    XCTAssertTrue(indent.apply(source, to: &data))
    XCTAssertEqual(data.project(c.id)?.parent, b.id)
    XCTAssertNil(
      SidebarLanding.resolve(
        .project(b.id), at: CGPoint(x: 100, y: 170), dx: 0, frames: rows, data: data))
    let outdent = try XCTUnwrap(resolve(170, dx: -20))
    XCTAssertTrue(outdent.apply(source, to: &data))
    XCTAssertEqual(data.children(nil), [a, b, c])
    let first = try XCTUnwrap(resolve(81))
    XCTAssertTrue(first.apply(source, to: &data))
    XCTAssertEqual(data.children(nil), [c, a, b])
  }

  func testBranchAndFoldedParent() throws {
    var child = b
    child.parent = a.id
    let data = Library(projects: [a, child, c])
    let rows = frames(data.projects.map { .project($0.id) })
    var collapsed = rows
    collapsed[.project(child.id)] = nil
    let source = Selection.project(c.id)
    let drop = try XCTUnwrap(
      SidebarLanding.resolve(
        source, at: CGPoint(x: 110, y: 98), dx: 0, frames: collapsed, data: data))
    XCTAssertEqual(drop.destination, .project(parent: a.id, before: child.id))
    var copy = data
    XCTAssertTrue(drop.apply(source, to: &copy))
    XCTAssertEqual(copy.children(a.id).map(\.id), [c.id, b.id])
    XCTAssertNil(
      SidebarLanding.resolve(
        .project(a.id), at: CGPoint(x: 110, y: 134), dx: 0, frames: rows, data: data))
  }

  func testFlatTagsAndPersistence() throws {
    var data = Library(
      actions: [Action(title: "T", tags: ["Blue"])], tags: ["Red", "Green", "Blue"],
      tagColors: ["Blue": 3])
    let rows = frames([.project(a.id)] + data.tags.map(Selection.tag))
    XCTAssertNil(
      SidebarLanding.resolve(
        .tag("Blue"), at: CGPoint(x: 90, y: 98), dx: 0, frames: rows, data: data))
    let first = try XCTUnwrap(
      SidebarLanding.resolve(
        .tag("Blue"), at: CGPoint(x: 210, y: 120), dx: 120, frames: rows, data: data))
    XCTAssertTrue(first.apply(.tag("Blue"), to: &data))
    XCTAssertEqual(data.tags, ["Blue", "Red", "Green"])
    data.changeTag("Blue", to: "Sky")
    let saved = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(data))
    XCTAssertEqual(saved.tags, ["Sky", "Red", "Green"])
    XCTAssertEqual(saved.actions.first?.tags, ["Sky"])
    XCTAssertEqual(saved.tagColors?["Sky"], 3)
  }

  func testGapUnderExpandedParentHasOneDestination() throws {
    var child = b
    child.parent = a.id
    let data = Library(projects: [a, child, c])
    let rows = frames(data.projects.map { .project($0.id) })
    for y in 111...121 {
      let landing = try XCTUnwrap(
        SidebarLanding.resolve(
          .project(c.id), at: CGPoint(x: 90, y: y), dx: 0, frames: rows, data: data))
      XCTAssertEqual(landing.line, CGPoint(x: 35, y: 116))
      XCTAssertEqual(landing.destination, .project(parent: a.id, before: b.id))
      var result = data
      XCTAssertTrue(landing.apply(.project(c.id), to: &result))
      XCTAssertEqual(result.children(a.id).map(\.id), [c.id, b.id])
    }
  }

  func testLeftDragAtBranchEndChoosesParentLevel() {
    var child = b
    child.parent = a.id
    let last = Project(name: "D")
    let data = Library(projects: [a, child, c, last])
    let rows = frames(data.projects.map { .project($0.id) })
    func land(_ dx: CGFloat) -> SidebarLanding.Destination? {
      SidebarLanding.resolve(
        .project(last.id), at: CGPoint(x: 92, y: 149), dx: dx, frames: rows, data: data)?
        .destination
    }
    XCTAssertEqual(land(0), .project(parent: a.id, before: nil))
    XCTAssertEqual(land(-22), .project(parent: nil, before: c.id))
  }

  func testTagJitterAndCancel() {
    let data = Library(tags: ["a", "b", "c"])
    let rows = frames(data.tags.map(Selection.tag))
    let drag = SidebarDrag()
    drag.bounds = CGRect(x: 0, y: 0, width: 260, height: 300)
    drag.source = .tag("c")
    for y in [90, 98, 97, 99] {
      drag.point = CGPoint(x: 80, y: y)
      drag.update(rows, data)
      XCTAssertEqual(drag.landing?.destination, .tag(before: "a"))
    }
    drag.point = CGPoint(x: 80, y: 104)
    drag.update(rows, data)
    XCTAssertEqual(drag.landing?.destination, .tag(before: "b"))
    drag.point = CGPoint(x: 310, y: 104)
    drag.update(rows, data)
    XCTAssertNil(drag.landing)
    drag.reset()
    XCTAssertNil(drag.source)
    XCTAssertEqual(data.tags, ["a", "b", "c"])
  }

  func testEdgeSpeed() {
    func step(_ y: CGFloat) -> CGFloat {
      SidebarDrag.step(at: CGPoint(x: 30, y: y), in: CGRect(x: 0, y: 0, width: 195, height: 500))
    }
    XCTAssertEqual(step(-1), 0)
    XCTAssertEqual(step(200), 0)
    XCTAssertLessThan(step(2), step(25))
    XCTAssertGreaterThan(step(498), step(474))
    XCTAssertEqual(step(499), -step(1))
  }

  func testScrollingEdgeNeverNestsInPassingRow() {
    let data = Library(projects: [a, b, c])
    let rows = frames(data.projects.map { .project($0.id) })
    let drag = SidebarDrag()
    drag.source = .project(a.id)
    drag.bounds = CGRect(x: 0, y: 0, width: 260, height: 176)
    drag.point = CGPoint(x: 110, y: 171)
    drag.update(rows, data)
    XCTAssertEqual(drag.landing?.destination, .project(parent: nil, before: c.id))
    XCTAssertNil(drag.hoverFolder)
    drag.bounds.size.height = 280
    drag.update(rows, data)
    XCTAssertEqual(drag.hoverFolder, c.id)
  }
}
