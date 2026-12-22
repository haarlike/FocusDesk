import AppKit

// Only ask instances launched from this build directory to quit.
let bundle = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
let instances = NSRunningApplication.runningApplications(withBundleIdentifier: "local.wl.FocusDesk")
  .filter { $0.bundleURL?.standardizedFileURL.path == bundle.path }
for app in instances { app.terminate() }
let deadline = Date().addingTimeInterval(30)
while instances.contains(where: { !$0.isTerminated }) {
  if Date() >= deadline {
    fputs("FocusDesk 仍在运行，已停止替换应用包。请检查保存提示。\n", stderr)
    exit(1)
  }
  RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
