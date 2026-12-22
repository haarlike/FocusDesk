import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct TaskNumber: View {
  let value: Int
  var body: some View {
    Text("\(value).").monospacedDigit().foregroundStyle(.secondary).fixedSize().frame(
      minWidth: 30, alignment: .trailing)
  }
}

extension ColorScheme {
  fileprivate var flaggedTitle: Color {
    self == .dark ? .orange : Color(red: 0.73, green: 0.30, blue: 0.01)
  }
}

struct TaskRow: View {
  @Environment(\.colorScheme) private var scheme
  @AppStorage("showProgress") private var showProgress = true
  @AppStorage("strikeFinished") private var strikeFinished = true
  @State private var expanded = false
  let task: Action
  let number: Int?
  let store: Store
  @Binding var hoveredTask: UUID?
  let showProject: Bool
  let selected: Bool
  let primary: Bool
  @Environment(\.denseRows) private var dense
  let expandable: Bool
  let folded: Bool
  let toggleFold: () -> Void
  let select: () -> Void
  let edit: () -> Void
  @AppStorage("taskFont") private var fontSize = 15
  @AppStorage("dimFinished") private var dim = 1.0
  let versions: () -> Void
  let follow: (UUID) -> Void
  let update: (Action) -> Void
  let delete: () -> Void
  let sibling: () -> Void
  let child: () -> Void
  let duplicate: () -> Void
  let canIndent: () -> Bool
  let indent: (Bool) -> Void
  let searchMove: () -> Void
  let moveToProject: (UUID) -> Void
  let drag: (CGPoint, Bool) -> Void
  private var hover: Bool { hoveredTask == task.id }

  private var moveGesture: some Gesture {
    DragGesture(minimumDistance: 3, coordinateSpace: .named("taskOutline"))
      .onChanged { drag($0.location, false) }
      .onEnded { drag($0.location, true) }
  }

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      if expandable {
        FoldButton(folded: folded, action: toggleFold).padding(.top, dense ? 6 : 11)
      } else {
        Image(systemName: "line.3.horizontal").font(.caption)
          .foregroundStyle(.secondary).opacity(hover || selected ? 0.8 : 0)
          .frame(width: 22, height: dense ? 36 : 46).contentShape(Rectangle()).highPriorityGesture(
            moveGesture
          )
          .accessibilityHidden(true)
      }
      Button {
        var a = task
        a.finished = task.finished == nil ? Date() : nil
        update(a)
      } label: {
        Image(systemName: task.finished == nil ? "circle" : "checkmark.circle.fill")
          .font(.system(size: 19)).foregroundStyle(
            task.finished == nil ? Color.secondary : Color.accentColor)
      }.padding(.top, dense ? 8 : 13).help(task.finished == nil ? tr("完成 ⌘↩") : tr("重新打开 ⌘↩"))
        .accessibilityLabel(task.finished == nil ? tr("完成任务") : tr("重新打开"))
        .accessibilityValue(task.title)
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          if let number { TaskNumber(value: number) }
          Text(task.title).fixedSize(horizontal: false, vertical: true).opacity(
            task.finished == nil ? 1 : dim
          )
          .strikethrough(strikeFinished && task.finished != nil).foregroundStyle(
            task.flag ? scheme.flaggedTitle : (task.finished == nil ? .primary : .secondary)
          )
        }.font(.system(size: CGFloat(fontSize), weight: selected ? .medium : .regular))
          .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
          .padding(.vertical, dense ? 8 : 13)
          .contentShape(Rectangle())
          .highPriorityGesture(moveGesture)
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
          .accessibilityValue(task.finished == nil ? tr("未完成") : tr("已完成"))
          .accessibilityAction { select() }
          .accessibilityAction(named: Text(tr("编辑任务"))) { edit() }
        if primary && !task.note.isEmpty {
          let long =
            task.note.prefix(301).count > 300 || task.note.filter({ $0 == "\n" }).count >= 6
          MarkdownPreview(
            source: long && !expanded
              ? String(
                task.note.prefix(300).split(separator: "\n", omittingEmptySubsequences: false)
                  .prefix(6).joined(
                    separator: "\n"
                  ).prefix(300)) + "…" : task.note, follow: follow
          ).padding(.leading, 9).overlay(
            alignment: .leading
          ) { Capsule().fill(.tint.opacity(0.4)).frame(width: 2) }.foregroundStyle(.secondary)
            .frame(
              maxWidth: .infinity, alignment: .leading)
          if long {
            Button(expanded ? tr("收起备注") : tr("展开全文")) {
              withAnimation(.easeOut(duration: 0.14)) { expanded.toggle() }
            }.buttonStyle(.link)
          }
        }
        if showProject || (primary && !task.tags.isEmpty) {
          Flow(spacing: 6) {
            if showProject {
              let path = store.index.location(task)
              Label(path, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                .foregroundStyle(.secondary).help(path)
            }
            if primary {
              ForEach(task.tags.sorted(), id: \.self) { tag in
                let color = TagPalette.color(tag, store.data)
                Text(tag).lineLimit(1).padding(.horizontal, 7).padding(.vertical, 3)
                  .foregroundStyle(color).background(color.opacity(0.12), in: Capsule())
              }
            }
          }.font(.caption)
        }
        if primary && task.attachments?.isEmpty == false {
          Attachments(files: task.attachments ?? [], store: store, taskID: task.id)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
        .padding(
          .bottom,
          primary
            && (!task.note.isEmpty || task.attachments?.isEmpty == false || !task.tags.isEmpty)
            || showProject ? 10 : 0)
      if let files = task.attachments, !files.isEmpty {
        MissingWarning(
          urls: files.map(store.file), generation: store.attachmentScan, selected: primary
        )
        .padding(.top, dense ? 10 : 15)
      }
      if showProgress, let progress = store.index.progress[task.id] {
        Text("\(progress.done)/\(progress.total)").monospacedDigit().font(.caption).foregroundStyle(
          .secondary
        )
        .padding(.top, dense ? 10 : 15).help(tr("直属子任务完成数"))
      }
      if !primary {
        HStack(spacing: 6) {
          if !task.note.isEmpty {
            Image(systemName: "text.alignleft").accessibilityLabel(tr("含描述")).help(tr("含描述"))
          }
          if let n = task.attachments?.count, n > 0 {
            Image(systemName: "paperclip").accessibilityHidden(true)
            Text("\(n)").accessibilityLabel(tr("附件")).accessibilityValue(String(n))
          }
        }.font(.caption).foregroundStyle(Color.secondary.opacity(0.88)).padding(
          .top, dense ? 11 : 16)
      }
      Button {
        var a = task
        a.flag.toggle()
        update(a)
      } label: {
        Image(systemName: task.flag ? "flag.fill" : "flag").foregroundStyle(
          task.flag ? scheme.flaggedTitle : .secondary)
      }.padding(.top, dense ? 9 : 14).opacity(task.flag || hover || selected ? 1 : 0).help(
        task.flag ? tr("取消标记    ⇧⌘L") : tr("标记 ⇧⌘L")
      )
      .accessibilityLabel(task.flag ? tr("取消标记") : tr("标记任务"))
      .accessibilityValue(task.title)
    }.buttonStyle(.plain).padding(.leading, 4).padding(.trailing, 13)
      .contentShape(Rectangle())
      .onTapGesture {
        if NSApp.currentEvent?.clickCount == 2 { edit() } else { select() }
      }
      .background(
        selected ? Color.accentColor.opacity(0.095) : Color.primary.opacity(hover ? 0.04 : 0),
        in: RoundedRectangle(cornerRadius: 9)
      )
      .overlay(alignment: .leading) {
        if selected {
          Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, 6).allowsHitTesting(
            false)
        }
      }
      .onHover { inside in
        if inside { hoveredTask = task.id } else if hover { hoveredTask = nil }
      }
      .onDisappear { if hover { hoveredTask = nil } }
      .contextMenu {
        Button(tr("编辑    ↩"), action: edit)
        Button(tr("新建同级任务    ⇧↩"), action: sibling)
        Button(tr("新建子任务    ⇧⌘↩"), action: child)
        Divider()
        Button(task.finished == nil ? tr("设为已完成    ⌘↩") : tr("重新打开    ⌘↩")) {
          var a = task
          a.finished = a.finished == nil ? Date() : nil
          update(a)
        }
        Button(task.flag ? tr("取消标记    ⇧⌘L") : tr("标记    ⇧⌘L")) {
          var a = task
          a.flag.toggle()
          update(a)
        }
        Menu(tr("标签")) {
          if store.data.tags.isEmpty { Text(tr("请先在侧栏新建标签")) }
          ForEach(store.data.tags, id: \.self) { tag in
            Button {
              var a = task
              if !a.tags.insert(tag).inserted { a.tags.remove(tag) }
              update(a)
            } label: {
              if task.tags.contains(tag) { Label(tag, systemImage: "checkmark") } else { Text(tag) }
            }
          }
        }
        Divider()
        Button(tr("增加缩进    ⇥")) { indent(false) }.disabled(!canIndent())
        Button(tr("减少缩进    ⇧⇥")) { indent(true) }.disabled(task.parent == nil)
        Menu(tr("移动到")) {
          Button(tr("搜索目录…"), action: searchMove)
          Divider()
          ForEach(store.index.active.projects) { project in
            Button(store.data.path(project.id)) {
              moveToProject(project.id)
            }.disabled(task.project == project.id)
          }
        }
        Divider()
        Button(tr("复制任务    ⌘D"), action: duplicate)
        Button(tr("任务历史…"), action: versions)
        Button(tr("复制任务链接")) {
          let title = task.title.components(separatedBy: .newlines).joined(separator: " ")
            .replacingOccurrences(of: "[", with: "［").replacingOccurrences(of: "]", with: "］")
          copyText(tr("[关联任务 · ") + title + "](focusdesk://task/" + task.id.uuidString + ")")
        }
        Button(tr("复制任务内容")) {
          copyText([task.title, task.note].filter { !$0.isEmpty }.joined(separator: "\n"))
        }
        Button(tr("复制为 Markdown")) { copyText(store.index.active.taskMarkdown([task.id])) }
        Button(tr("移入回收站    ⌘⌫"), role: .destructive, action: delete)
      }
  }
}

struct InlineEditor: View {
  @Environment(\.colorScheme) private var scheme
  @AppStorage("taskFont") private var fontSize = 15
  @Binding var task: Action
  let number: Int?
  let store: Store
  let creating: Bool
  let changeProject: ((UUID) -> Void)?
  let save: () -> Void
  let submit: () -> Void
  let cancel: () -> Void
  let attach: (IncomingAttachment) -> Void
  @State private var picking = false

  @FocusState private var titleFocus: Bool
  @FocusState private var noteFocus: Bool
  @State private var newlineMonitor: Any?

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if creating {
        let path = store.index.location(task)
        if let changeProject {
          Menu {
            ForEach(store.index.active.projects) { project in
              Button {
                changeProject(project.id)
              } label: {
                Label(
                  store.index.active.path(project.id),
                  systemImage: project.id == task.project ? "checkmark" : "folder")
              }
            }
          } label: {
            Label(path, systemImage: "folder").lineLimit(1).truncationMode(.middle)
          }.menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true).help(path)
        } else {
          Label(path, systemImage: "folder").lineLimit(1).truncationMode(.middle).font(.caption)
            .foregroundStyle(.secondary).help(path)
        }
      }
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        if let number { TaskNumber(value: number) }
        TextField(tr("任务内容"), text: $task.title, axis: .vertical)
          .font(.system(size: CGFloat(fontSize), weight: .medium)).foregroundStyle(
            task.flag ? scheme.flaggedTitle : .primary
          ).focused($titleFocus)
          .onSubmit(submit)
      }
      TextField(tr("描述"), text: $task.note, axis: .vertical).lineLimit(2...).focused($noteFocus)
        .onSubmit(submit)
      if noteFocus {
        Text(tr("Enter 保存 · Shift+Enter 换行")).font(.caption).foregroundStyle(.secondary)
      }
      Attachments(files: task.attachments ?? [], store: store) { file in
        task.attachments?.removeAll { $0.id == file.id }
      }
      HStack(spacing: 14) {
        Button {
          picking = true
        } label: {
          Label(tr("图片或文件"), systemImage: "paperclip")
        }
        Menu {
          if store.data.tags.isEmpty { Text(tr("请先在侧栏新建标签")) }
          ForEach(store.data.tags, id: \.self) { t in
            Toggle(
              t,
              isOn: Binding(
                get: { task.tags.contains(t) },
                set: { on in
                  if on { task.tags.insert(t) } else { task.tags.remove(t) }
                }))
          }
        } label: {
          Label(
            task.tags.isEmpty
              ? tr("标签") : task.tags.sorted().joined(separator: Localization.listSeparator),
            systemImage: "tag"
          ).lineLimit(1)
        }.menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true).frame(
          maxWidth: 180, alignment: .leading)
        Spacer()
        Button(tr("取消"), action: cancel).keyboardShortcut(.cancelAction)
        Button(tr("完成"), action: save).buttonStyle(.borderedProminent)
          .disabled(task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.controlSize(.small)
    }.textFieldStyle(.plain).padding(15)
      .background(.background, in: RoundedRectangle(cornerRadius: 10))
      .overlay {
        RoundedRectangle(cornerRadius: 10).stroke(
          Color.accentColor.opacity(0.5), lineWidth: 1)
      }
      .padding(.vertical, 5)
      .onAppear {
        titleFocus = true
        newlineMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
          guard !store.savingAttachment, titleFocus || noteFocus, event.belongsToWorkspace,
            event.keyCode == 36 || event.keyCode == 76,
            event.modifierFlags.intersection([.command, .control, .option, .shift]) == .shift,
            let editor = event.window?.firstResponder as? NSTextInputClient,
            !editor.hasMarkedText()
          else { return event }
          editor.insertText("\n", replacementRange: editor.selectedRange())
          return nil
        }
      }
      .onDisappear {
        if let newlineMonitor { NSEvent.removeMonitor(newlineMonitor) }
      }
      .modifier(AttachmentDrop(receive: attach, failed: { store.error = $0 }))
      .fileImporter(
        isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true
      ) { result in
        do { for url in try result.get() { attach(.file(url)) } } catch {
          store.error = error.localizedDescription
        }
      }
  }
}

private struct MissingWarning: View {
  let urls: [URL]
  let generation: Int
  let selected: Bool
  @Environment(\.scenePhase) private var phase
  @State private var missing = [String]()
  private struct Check: Equatable {
    let urls: [URL]
    let generation: Int
    let selected: Bool
    let phase: ScenePhase
  }
  var body: some View {
    ZStack {
      if !missing.isEmpty {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
          .accessibilityLabel(tr("文件缺失"))
          .help(tr("文件缺失") + " · " + missing.joined(separator: ", "))
      }
    }.task(id: Check(urls: urls, generation: generation, selected: selected, phase: phase)) {
      guard phase != .background else { return }
      let paths = urls
      let names = await Task.detached(priority: .utility) {
        paths.filter { !FileManager.default.isReadableFile(atPath: $0.path) }.map(
          \.lastPathComponent)
      }.value
      if !Task.isCancelled { missing = names }
    }
  }
}

struct Attachments: View {
  @State private var allFiles = false
  @Environment(\.attachmentDrag) private var drag
  @State private var preview: Attachment?
  let files: [Attachment]
  let store: Store
  var taskID: UUID? = nil
  private struct ManagementRequest: Identifiable {
    let id = UUID()
    let fileID: UUID?
  }
  @State private var managing: ManagementRequest?
  @AppStorage("thumbnail") private var thumb = 120
  var remove: ((Attachment) -> Void)? = nil
  var body: some View {
    Flow(spacing: 8) {
      if files.count > 4 && taskID != nil {
        Button(allFiles ? tr("收起附件") : tr("全部 {0} 个附件", "\(files.count)")) {
          withAnimation { allFiles.toggle() }
        }
        .buttonStyle(.link)
      }
      ForEach(Array(files.prefix(allFiles || taskID == nil ? files.count : 4))) { file in
        let url = store.file(file)
        HStack {
          let image = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
          VStack(alignment: .leading, spacing: 4) {
            if image {
              Preview(url: url).frame(width: CGFloat(thumb), height: CGFloat(thumb) * 0.7)
                .contentShape(Rectangle())
                .onDrag { fileProvider(url) }
            }
            HStack(spacing: 5) {
              if !image { Preview(url: url).allowsHitTesting(false) }
              VStack(alignment: .leading, spacing: 2) {
                Text(file.name).lineLimit(1).truncationMode(.middle)
                FileSize(url: url).id(store.attachmentScan)
              }
            }
          }.frame(maxWidth: image ? CGFloat(thumb) : 196).padding(6).background(
            .quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7)
          ).contentShape(Rectangle())
            .onTapGesture { preview = file }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { preview = file }
            .help(tr("预览附件"))
            .simultaneousGesture(
              DragGesture(minimumDistance: 5, coordinateSpace: .named("taskOutline"))
                .onChanged { drag(url, $0.location, false) }
                .onEnded { drag(url, $0.location, true) }
            )
            .contextMenu {
              if taskID != nil {
                Button(tr("管理附件…")) { managing = ManagementRequest(fileID: file.id) }
              }
              Button(tr("复制文件")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([url as NSURL])
              }
              Divider()
              Button(tr("移除"), role: .destructive) {
                if let remove {
                  remove(file)
                } else if let taskID {
                  store.removeAttachments([file.id], from: taskID)
                }
              }
            }
          if let remove {
            Button {
              remove(file)
            } label: {
              Image(systemName: "xmark.circle")
            }.buttonStyle(.plain)
              .accessibilityLabel(tr("移除")).accessibilityValue(file.name)
              .help(tr("移除"))
          }
        }
      }
      if taskID != nil {
        Button {
          managing = ManagementRequest(fileID: nil)
        } label: {
          Text(tr("管理附件…")).padding(.horizontal, 6).frame(minHeight: 28).contentShape(Rectangle())
        }.buttonStyle(.borderless).foregroundStyle(.tint)
      }
    }
    .sheet(item: $managing) { request in
      if let taskID { AttachmentManager(store: store, taskID: taskID, initial: request.fileID) }
    }
    .sheet(item: $preview) { file in
      AttachmentViewer(file: file, store: store, files: files)
    }
  }
}

struct Preview: View {
  private static let cache: NSCache<NSURL, NSImage> = {
    let c = NSCache<NSURL, NSImage>()
    c.countLimit = 128
    return c
  }()
  let url: URL
  @State private var image: NSImage?
  var body: some View {
    Group {
      if let image {
        Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 120, maxHeight: 85)
      } else {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(
          width: 20, height: 20)
      }
    }.task(id: url) {
      guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true else {
        return
      }
      image = Self.cache.object(forKey: url as NSURL)
      if image != nil { return }
      let request = QLThumbnailGenerator.Request(
        fileAt: url, size: CGSize(width: 120, height: 85), scale: 2, representationTypes: .thumbnail
      )
      let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        .nsImage
      if !Task.isCancelled, let result {
        image = result
        Self.cache.setObject(result, forKey: url as NSURL)
      }
    }
  }
}

struct Flow: Layout {
  let spacing: CGFloat
  private func layout(_ width: CGFloat, views: Subviews, origin: CGPoint?) -> CGSize {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var height: CGFloat = 0
    var used: CGFloat = 0
    for view in views {
      let size = view.sizeThatFits(
        ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
      if x > 0 && x + size.width > width {
        x = 0
        y += height + spacing
        height = 0
      }
      if let origin {
        view.place(
          at: CGPoint(x: origin.x + x, y: origin.y + y), anchor: .topLeading,
          proposal: ProposedViewSize(size))
      }
      used = max(used, x + size.width)
      x += size.width + spacing
      height = max(height, size.height)
    }
    return CGSize(width: width.isFinite ? width : used, height: y + height)
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    layout(proposal.width ?? .infinity, views: subviews, origin: nil)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    _ = layout(bounds.width, views: subviews, origin: bounds.origin)
  }
}
