import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers

struct AttachmentViewer: View {
  @AppStorage("quickLook") private var quick = false
  @State var file: Attachment
  let store: Store
  let files: [Attachment]
  var url: URL { store.file(file) }
  var position: Int { files.firstIndex(of: file) ?? 0 }
  @State private var problem: String?
  @Environment(\.dismiss) private var dismiss
  @State private var text: String?
  @State private var richText: NSAttributedString?
  @State private var image: NSImage?
  @State private var loading = true

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        if files.count > 1 {
          Button {
            file = files[position - 1]
          } label: {
            Image(systemName: "chevron.left")
          }.keyboardShortcut(.leftArrow, modifiers: []).disabled(position == 0)
          Text("\(position+1) / \(files.count)").font(.caption.monospacedDigit())
          Button {
            file = files[position + 1]
          } label: {
            Image(systemName: "chevron.right")
          }.keyboardShortcut(.rightArrow, modifiers: []).disabled(position + 1 >= files.count)
        }
        Text(file.name).font(.headline).lineLimit(1).truncationMode(.middle)
        Spacer()
        if let image {
          Button(tr("复制图片")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
          }
        }
        Button(tr("另存为…")) {
          let panel = NSSavePanel()
          panel.nameFieldStringValue = file.name
          let source = url
          store.savingAttachment = true
          defer { store.savingAttachment = false }
          if let target = AttachmentSave.run(panel), target != source {
            Task {
              do {
                try await Task.detached {
                  try Data(contentsOf: source, options: .mappedIfSafe).write(
                    to: target, options: .atomic)
                }.value
              } catch { problem = error.localizedDescription }
            }
          }
        }
        Button(tr("在访达中显示")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Button(tr("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding()
      Divider()
      Group {
        if quick {
          QuickPreview(url: url).id(file.id)
        } else if loading {
          ProgressView()
        } else if let image {
          ZoomImage(image: image).id(file.id).padding()
        } else if let richText {
          RichPreview(content: richText).id(file.id)
        } else if let text {
          ScrollView {
            Group {
              if ["md", "markdown"].contains(url.pathExtension.lowercased()) {
                MarkdownPreview(source: text)
              } else {
                Text(verbatim: text).font(.system(.body, design: .monospaced))
              }
            }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(20)
          }
        } else {
          QuickPreview(url: url).id(file.id)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }.frame(width: 680, height: 500)
      .alert(tr("保存失败"), isPresented: Binding(get: { problem != nil }, set: { _ in problem = nil }))
    {
      Button(tr("好")) {}
    } message: {
      Text(problem ?? "")
    }
      .task(id: file.id) {
        if quick { return }
        loading = true
        image = nil
        text = nil
        richText = nil
        let url = self.url
        let ext = url.pathExtension.lowercased()
        let type = UTType(filenameExtension: ext)
        if type?.conforms(to: .rtf) == true || ext == "rtf" {
          let bytes = await Task.detached { () -> Data? in
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size < 5_000_000
            else { return nil }
            return try? Data(contentsOf: url)
          }.value
          guard !Task.isCancelled else { return }
          richText = bytes.flatMap(RichPreview.decode)
        } else if type?.conforms(to: .image) == true {
          let source = url
          let loaded = await Task.detached(priority: .userInitiated) { NSImage(contentsOf: source) }
            .value
          guard !Task.isCancelled else { return }
          image = loaded
        } else if type?.conforms(to: .text) == true
          || ["md", "markdown", "txt", "text", "log", "json", "csv"].contains(ext)
        {
          let loaded = await Task.detached {
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size < 5_000_000
            else { return nil as String? }
            var encoding = String.Encoding.utf8
            return try? String(contentsOf: url, usedEncoding: &encoding)
          }.value
          guard !Task.isCancelled else { return }
          text = loaded
        }
        loading = false
      }
  }
}

struct RichPreview: NSViewRepresentable {
  let content: NSAttributedString
  static func decode(_ data: Data) -> NSAttributedString? {
    NSAttributedString(rtf: data, documentAttributes: nil)
  }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSTextView.scrollableTextView()
    if let view = scroll.documentView as? NSTextView {
      view.usesAdaptiveColorMappingForDarkAppearance = true
      view.isEditable = false
      view.isSelectable = true
      view.textContainerInset = NSSize(width: 18, height: 16)
      view.textStorage?.setAttributedString(content)
    }
    return scroll
  }
  func updateNSView(_ view: NSScrollView, context: Context) {}
}

private struct QuickPreview: NSViewRepresentable {
  let url: URL
  func makeNSView(context: Context) -> QLPreviewView {
    let view = QLPreviewView(frame: .zero, style: .normal)!
    view.previewItem = url as NSURL
    return view
  }
  func updateNSView(_ view: QLPreviewView, context: Context) {}
}

struct MarkdownPreview: View {
  struct Line {
    let content: String
    let code: Bool
    let heading: Int

    init(_ source: String, code: Bool) {
      self.code = code
      let hashes = source.prefix(while: { $0 == "#" }).count
      let level =
        !code && (1...6).contains(hashes) && source.dropFirst(hashes).first == " " ? hashes : 0
      heading = level
      if level > 0 {
        content = String(source.dropFirst(level + 1))
      } else if !code && source.hasPrefix("> ") {
        content = "▎ " + source.dropFirst(2)
      } else if !code && (source.hasPrefix("- ") || source.hasPrefix("* ")) {
        content = "•  " + source.dropFirst(2)
      } else {
        content = source
      }
    }
  }

  let lines: [Line]
  let follow: ((UUID) -> Void)?
  init(source: String, follow: ((UUID) -> Void)? = nil) {
    self.follow = follow
    var code = false
    lines = source.components(separatedBy: "\n").compactMap { line in
      if line.hasPrefix("```") {
        code.toggle()
        return nil
      }
      return Line(line, code: code)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      ForEach(lines.indices, id: \.self) { i in
        let line = lines[i]
        if line.code {
          Text(verbatim: line.content).font(.system(.body, design: .monospaced))
            .padding(5).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary)
        } else {
          let content = try? AttributedString(
            markdown: line.content,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
          Text(content ?? AttributedString(line.content))
            .font(line.heading == 0 ? .body : line.heading == 1 ? .title.bold() : .title3.bold())
        }
      }
    }.environment(
      \.openURL,
      OpenURLAction { url in
        if let follow, url.scheme == "focusdesk", url.host == "task",
          let id = UUID(uuidString: url.lastPathComponent)
        {
          follow(id)
          return .handled
        }
        return ["https", "http"].contains(url.scheme?.lowercased() ?? "")
          ? .systemAction : .discarded
      })
  }
}

private final class CenteringClip: NSClipView {
  override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
    var rect = super.constrainBoundsRect(proposedBounds)
    guard let documentView else { return rect }
    let frame = documentView.frame
    if frame.width < rect.width { rect.origin.x = (frame.width - rect.width) / 2 }
    if frame.height < rect.height { rect.origin.y = (frame.height - rect.height) / 2 }
    return rect
  }
}

private final class PictureView: NSImageView {
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      enclosingScrollView?.magnification = 1
    } else {
      super.mouseDown(with: event)
    }
  }
}

private final class ZoomScroll: NSScrollView {
  override func scrollWheel(with event: NSEvent) {
    let step = event.hasPreciseScrollingDeltas ? 0.008 : 0.12
    setMagnification(
      min(
        maxMagnification, max(minMagnification, magnification * exp(event.scrollingDeltaY * step))),
      centeredAt: contentView.convert(event.locationInWindow, from: nil))
  }
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 { magnification = 1 } else { super.mouseDown(with: event) }
  }
}
private struct ZoomImage: NSViewRepresentable {
  let image: NSImage
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = ZoomScroll()
    scroll.contentView = CenteringClip()
    scroll.drawsBackground = false
    scroll.allowsMagnification = true
    scroll.minMagnification = 0.05
    scroll.maxMagnification = 10
    scroll.hasHorizontalScroller = true
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    let view = PictureView(frame: CGRect(origin: .zero, size: image.size))
    view.image = image
    scroll.documentView = view
    DispatchQueue.main.async {
      scroll.magnification = min(
        1, scroll.bounds.width / max(1, image.size.width),
        scroll.bounds.height / max(1, image.size.height))
      scroll.contentView.scroll(
        to: scroll.contentView.constrainBoundsRect(scroll.contentView.bounds).origin)
    }
    return scroll
  }
  func updateNSView(_ view: NSScrollView, context: Context) {}
}
