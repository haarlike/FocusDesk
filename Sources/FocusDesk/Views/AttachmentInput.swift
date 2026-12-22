import SwiftUI
import UniformTypeIdentifiers

enum IncomingAttachment {
  case file(URL)
  case image(Data)

  static func read(_ board: NSPasteboard) -> [Self] {
    if let files = board.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty
    {
      return files.map(Self.file)
    }
    if let bytes = board.data(forType: .png) ?? board.data(forType: .tiff) {
      return [.image(bytes)]
    }
    return []
  }
}

extension Store {
  func prepare(_ input: IncomingAttachment) async throws -> Attachment {
    let candidates = data.allFiles
    return try await Task.detached(priority: .userInitiated) {
      let fresh = try self.importAttachment(input)
      let url = self.file(fresh)
      let matches = candidates.filter { $0.name == fresh.name }
      if !matches.isEmpty, let digest = try? BackupFormat.hash(url),
        let existing = matches.first(where: { (try? BackupFormat.hash(self.file($0))) == digest })
      {
        try? FileManager.default.removeItem(at: url)
        return existing
      }
      return fresh
    }.value
  }
  func importAttachment(_ input: IncomingAttachment) throws -> Attachment {
    switch input {
    case .file(let url): return try importFile(url)
    case .image(let bytes):
      guard let image = NSBitmapImageRep(data: bytes),
        let png = image.representation(using: .png, properties: [:])
      else { throw CocoaError(.fileReadCorruptFile) }
      let attachment = Attachment(name: tr("图片-{0}.png", "\(UUID().uuidString.prefix(6))"))
      let target = file(attachment)
      try FileManager.default.createDirectory(
        at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
      try png.write(to: target, options: .atomic)
      return attachment
    }
  }
}

struct AttachmentDrop: ViewModifier {
  let receive: (IncomingAttachment) -> Void
  let failed: (String) -> Void
  @State private var active = false

  func body(content: Content) -> some View {
    content
      .overlay {
        if active {
          RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor, lineWidth: 2)
            .allowsHitTesting(false)
        }
      }
      .onDrop(of: [UTType.fileURL, .image], isTargeted: $active) { providers in
        for provider in providers {
          let file = provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
          let type =
            file
            ? UTType.fileURL.identifier
            : (provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .image) == true }
              ?? UTType.image.identifier)
          provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
            DispatchQueue.main.async {
              if let data, file, let url = URL(dataRepresentation: data, relativeTo: nil),
                url.isFileURL
              {
                receive(.file(url))
              } else if let data, !file {
                receive(.image(data))
              } else {
                failed(error?.localizedDescription ?? tr("无法读取拖入的附件"))
              }
            }
          }
        }
        return !providers.isEmpty
      }
  }
}

private struct AttachmentDragKey: EnvironmentKey {
  static let defaultValue: (URL, CGPoint, Bool) -> Void = { _, _, _ in }
}

extension EnvironmentValues {
  var attachmentDrag: (URL, CGPoint, Bool) -> Void {
    get { self[AttachmentDragKey.self] }
    set { self[AttachmentDragKey.self] = newValue }
  }
}

struct TaskFrames: PreferenceKey {
  static let defaultValue: [UUID: CGRect] = [:]
  static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}

struct TaskTarget: ViewModifier {
  let id: UUID
  let active: Bool
  func body(content: Content) -> some View {
    content.background {
      GeometryReader { geometry in
        Color.clear.preference(
          key: TaskFrames.self, value: [id: geometry.frame(in: .named("taskOutline"))])
      }
    }.overlay {
      if active {
        RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor, lineWidth: 2).allowsHitTesting(
          false)
      }
    }
  }
}
