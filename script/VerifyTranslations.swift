import Foundation

// SwiftPM can produce either a flat bundle or one with Contents/Resources.
let path = CommandLine.arguments[1]
guard let bundle = Bundle(path: path) else {
  fatalError("Cannot open translation bundle at \(path)")
}
for source in CommandLine.arguments.dropFirst(2) {
  let file = URL(fileURLWithPath: source)
  let name = file.deletingPathExtension().lastPathComponent
  guard
    let packaged = bundle.url(
      forResource: name, withExtension: "json", subdirectory: "Translations")
  else {
    fatalError("Missing translation in packaged app: \(file.lastPathComponent)")
  }
  guard FileManager.default.contentsEqual(atPath: file.path, andPath: packaged.path) else {
    fatalError("Translation mismatch: \(file.lastPathComponent)")
  }
}
