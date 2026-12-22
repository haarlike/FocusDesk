import AppKit

@MainActor
enum AttachmentSave {
  static func run(_ panel: NSSavePanel) -> URL? {
    // The field editor can live in a remote view. Keep the system Edit action
    // scoped to this modal session, even when the event names the preview window.
    let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard isSelectAll(event), NSApp.modalWindow === panel, NSApp.isActive else { return event }
      if !panel.isKeyWindow { panel.makeKey() }
      guard NSApp.keyWindow === panel,
        NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: panel)
      else { return event }
      return nil
    }
    defer { if let monitor { NSEvent.removeMonitor(monitor) } }
    return panel.runModal() == .OK ? panel.url : nil
  }

  static func isSelectAll(_ event: NSEvent) -> Bool {
    event.modifierFlags.intersection([.command, .control, .shift, .option]) == .command
      && event.charactersIgnoringModifiers?.lowercased() == "a"
  }
}
