import SwiftUI

/// AppKit preserves colored titles and swatches when SwiftUI would template a menu label.
/// Build only on secondary click so ordinary rows never construct the move destinations.
struct OutlineContextMenu: NSViewRepresentable {
  let build: (Anchor) -> NSMenu
  func makeNSView(context: Context) -> Anchor { Anchor() }
  func updateNSView(_ view: Anchor, context: Context) { view.build = build }

  final class Anchor: NSView, NSMenuDelegate {
    var build: ((Anchor) -> NSMenu)?
    // Leave primary clicks, scrolling and drag gestures to the SwiftUI row.
    override func hitTest(_ point: NSPoint) -> NSView? {
      guard let event = NSApp.currentEvent,
        event.type == .rightMouseDown
          || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
      else { return nil }
      return super.hitTest(point)
    }

    override func rightMouseDown(with event: NSEvent) { show(event) }
    override func mouseDown(with event: NSEvent) { show(event) }

    private func show(_ event: NSEvent) {
      guard let build else { return }
      NSMenu.popUpContextMenu(build(self), with: event, for: self)
    }

    func tagMenu(
      selected: Int, choose: @escaping (Int) -> Void, rename: @escaping () -> Void,
      remove: @escaping () -> Void
    ) -> NSMenu {
      let menu = NSMenu()
      addPalette(to: menu, title: tr("标签颜色"), selected: selected) {
        if let index = $0 { choose(index) }
      }
      menu.command(tr("重命名"), rename)
      menu.command(tr("删除标签"), remove)
      return menu
    }

    func addPalette(
      to menu: NSMenu, title: String, selected: Int?, allowDefault: Bool = false,
      choose: @escaping (Int?) -> Void
    ) {
      let palette = menu.branch(title)
      palette.delegate = self
      if allowDefault {
        let item = palette.command(tr("默认")) { choose(nil) }
        item.tag = -1
        item.state = selected == nil ? .on : .off
        palette.addItem(.separator())
      }
      for (index, name) in TagPalette.labels.enumerated() {
        let item = palette.command(name) { choose(index) }
        item.tag = index
        item.state = index == selected ? .on : .off
        style(item, highlighted: false)
      }
    }

    private weak var highlightedItem: NSMenuItem?

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
      guard highlightedItem !== item else { return }
      let old = highlightedItem
      highlightedItem = item
      if let old { style(old, highlighted: false) }
      if let item { style(item, highlighted: true) }
    }

    private func style(_ item: NSMenuItem, highlighted: Bool) {
      guard !item.isSeparatorItem, TagPalette.colors.indices.contains(item.tag) else { return }
      let ink = NSColor(TagPalette.colors[item.tag])
      let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      // Keep the original swatch. Tint the lettering for contrast on light and selected rows.
      let amount: CGFloat = highlighted ? 0.77 : dark ? 0.1 : 0.26
      let text = ink.blended(withFraction: amount, of: highlighted || dark ? .white : .black) ?? ink
      item.attributedTitle = NSAttributedString(
        string: item.title,
        attributes: [
          .foregroundColor: text, .font: NSFont.menuFont(ofSize: 0),
        ])
      item.image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
        let dot = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
        ink.setFill()
        dot.fill()
        if highlighted {
          NSColor.white.withAlphaComponent(0.85).setStroke()
          dot.stroke()
        }
        return true
      }
    }

  }
}

private final class MenuAction: NSObject {
  let body: () -> Void
  init(_ body: @escaping () -> Void) { self.body = body }
  @objc func performAction(_ sender: NSMenuItem) { body() }
}

extension NSMenu {
  @discardableResult
  func command(_ title: String, _ body: @escaping () -> Void) -> NSMenuItem {
    autoenablesItems = false
    let action = MenuAction(body)
    let item = addItem(
      withTitle: title, action: #selector(MenuAction.performAction(_:)), keyEquivalent: "")
    item.target = action
    item.representedObject = action  // NSMenuItem.target is weak.
    return item
  }

  func branch(_ title: String) -> NSMenu {
    let child = NSMenu(title: title)
    addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = child
    return child
  }
}

extension OutlineContextMenu.Anchor {
  func addProjectTools(
    to menu: NSMenu, store: Store, project: Project, show: @escaping (DeskDialog) -> Void
  ) {
    menu.addItem(.separator())
    if project.parent == nil {
      menu.command(project.pinned == true ? tr("取消置顶") : tr("置顶")) {
        store.data.customize(project.id) { $0.pinned = project.pinned == true ? nil : true }
      }
      let icons = menu.branch(tr("项目图标"))
      for symbol in [
        "folder", "briefcase", "book", "star", "house", "hammer", "pencil", "tray", "lightbulb",
        "terminal",
      ] {
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let item = icons.command("") {
          store.data.customize(project.id) { $0.symbol = symbol == "folder" ? nil : symbol }
        }
        item.image = icon
        item.state = (project.symbol ?? "folder") == symbol ? .on : .off
      }
    }
    addPalette(to: menu, title: tr("文件夹颜色"), selected: project.color, allowDefault: true) { color in
      store.data.customize(project.id) { $0.color = color }
    }
    menu.command(tr("创建副本…")) { show(.copy(project)) }
    menu.command(tr("保存为项目模板…")) { show(.templates(project)) }
    menu.addItem(.separator())
  }
}
