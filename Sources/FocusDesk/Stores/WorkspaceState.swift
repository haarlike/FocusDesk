import SwiftUI

struct WorkspaceState: Codable, Equatable {
  var selection: Selection?
  var selected: UUID?
  var filter = Filter.all
  var foldedTasks = Set<UUID>()
  var foldedFolders = Set<UUID>()
  var sidebar = Set<UUID>()
  var positions: [Selection: UUID] = [:]
  var compact = false
}

final class WorkspaceCache {
  let url: URL
  private var pending: DispatchWorkItem?
  init(home: URL) { url = home.appending(path: "workspace.json") }
  func load() -> WorkspaceState {
    (try? JSONDecoder().decode(WorkspaceState.self, from: Data(contentsOf: url)))
      ?? WorkspaceState()
  }
  func save(_ value: WorkspaceState, immediately: Bool = false) {
    pending?.cancel()
    let job = DispatchWorkItem { [url] in
      try? JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
    if immediately {
      job.perform()
    } else {
      pending = job
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: job)
    }
  }
}

struct SplitAutosave: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    DispatchQueue.main.async {
      var parent = view.superview
      while let node = parent {
        if let split = node as? NSSplitView {
          split.autosaveName = "FocusDesk.Sidebar"
          break
        }
        parent = node.superview
      }
    }
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {}
}
