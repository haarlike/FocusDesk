import AppKit
import SwiftUI

final class DeskDelegate: NSObject, NSApplicationDelegate {
  weak var store: Store?
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let store else { return .terminateNow }
    store.flush()
    if store.saveFailed { store.retrySave() }
    guard store.saveFailed || store.draftFailure != nil else { return .terminateNow }
    let alert = NSAlert()
    alert.messageText = tr("仍有修改未能保存")
    alert.informativeText = store.draftFailure ?? store.error ?? tr("请检查磁盘空间与写入权限。")
    alert.addButton(withTitle: tr("返回应用"))
    alert.addButton(withTitle: tr("放弃未保存修改并退出"))
    return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
  }
  func applicationWillTerminate(_ notification: Notification) {
    store?.finishSession()
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    UserDefaults.standard.bool(forKey: "quitOnClose")
  }
}
@main struct FocusDeskApp: App {
  @NSApplicationDelegateAdaptor(DeskDelegate.self) var delegate
  @AppStorage("appearance") var appearance = 0
  @AppStorage("theme") var theme = 0
  @State private var store = Store.live()
  private var accent: Color {
    if theme == 9 { return Color(nsColor: .controlAccentColor) }
    return TagPalette.colors.indices.contains(theme) ? TagPalette.colors[theme] : .purple
  }
  var body: some Scene {
    Window("FocusDesk", id: "main") {
      ContentView(store: store)
        .environment(\.locale, Localization.locale)
        .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
        .accentColor(accent)
        .tint(accent)
        .onAppear {
          delegate.store = store
          if let url = Bundle.main.url(forResource: "FocusDesk", withExtension: "icns"),
            let icon = NSImage(contentsOf: url)
          {
            NSApp.applicationIconImage = icon
          }
        }
    }
    .commands { DeskCommands() }
    .defaultSize(width: 1020, height: 680)
  }
}
