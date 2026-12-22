import Foundation
import UniformTypeIdentifiers

struct MarkdownExport {
  let library: Library
  let folder: URL
  let shared: Bool
  let hashes: [String: String]

  func write() throws {
    let projects = folder.appending(path: "Projects")
    try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
    let tree = Dictionary(grouping: library.projects, by: \.parent)
    let tasks = Dictionary(grouping: library.actions, by: \.project)
    let formatter = ISO8601DateFormatter()
    func line(_ value: String) -> String {
      value.components(separatedBy: .newlines).joined(separator: " ")
        .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
    }
    func link(_ value: String) -> String {
      value.addingPercentEncoding(
        withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) ?? ""
    }
    func visit(_ parent: UUID?, at directory: URL, depth: Int) throws {
      var content = "# " + line(library.project(parent)?.name ?? tr("我的项目")) + "\n\n"
      var names: Set<String> = ["readme.md"]
      var children: [(Project, URL)] = []
      for child in tree[parent] ?? [] {
        var base = child.name.components(
          separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters)
        ).joined(separator: "-")
          .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        while base.utf8.count > 140 { base.removeLast() }
        if base.isEmpty { base = tr("未命名") }
        var name = base
        var n = 1
        while !names.insert(name.lowercased()).inserted {
          n += 1
          name = "\(base) (\(n))"
        }
        content += "- [\(line(child.name))](\(link(name))/README.md)\n"
        children.append((child, directory.appending(path: name)))
      }
      let items = tasks[parent] ?? []
      if !items.isEmpty {
        let done = items.filter { $0.finished != nil }.count
        content += tr(
          "\n共 {0} 条任务 · 已完成 {1} · 未完成 {2}\n\n", "\(items.count)", "\(done)",
          "\(items.count - done)")
        let groups = Dictionary(grouping: items, by: \.parent)
        func append(_ id: UUID?, _ indent: String) {
          for task in groups[id] ?? [] {
            let mark = task.finished == nil ? "[ ]" : "[x]"
            let title = task.title.replacingOccurrences(of: "\n", with: "  \n" + indent + "  ")
            content += "\(indent)- \(mark) \(task.flag ? "🚩 " : "")\(title)\n"
            let pad = indent + "  "
            if !task.tags.isEmpty {
              content +=
                pad + tr("- 标签：") + task.tags.sorted().joined(separator: Localization.listSeparator)
                + "\n"
            }
            if let date = task.finished {
              content += pad + tr("- 完成时间：") + formatter.string(from: date) + "\n"
            }
            if !task.note.isEmpty {
              content +=
                pad + tr("- 描述：")
                + task.note.replacingOccurrences(of: "\n", with: "  \n" + pad + "  ")
                + "\n"
            }
            for file in task.attachments ?? [] {
              let prefix = String(repeating: "../", count: depth + (shared ? 2 : 1))
              let key = file.id.uuidString
              let version = shared ? (hashes[key] ?? "") + "/" : ""
              let image =
                UTType(filenameExtension: (file.name as NSString).pathExtension)?.conforms(
                  to: .image) == true
              content +=
                pad
                + "- \(image ? "!" : "")[\(line(file.name))](\(prefix)Attachments/\(key)/\(version)\(link(file.name)))\n"
            }
            append(task.id, pad)
          }
        }
        append(nil, "")
      }
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try Data(content.utf8).write(
        to: directory.appending(path: "README.md"), options: .withoutOverwriting)
      for (child, url) in children { try visit(child.id, at: url, depth: depth + 1) }
    }
    try visit(nil, at: projects, depth: 0)
  }
}
