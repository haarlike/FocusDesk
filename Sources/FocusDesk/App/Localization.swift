import Foundation
import Observation

enum AppLanguage: String, CaseIterable, Identifiable {
  case system
  case simplified = "zh-Hans"
  case traditional = "zh-Hant"
  case english = "en"
  case japanese = "ja"
  case korean = "ko"
  case french = "fr"
  case german = "de"
  case spanish = "es"
  var id: String { rawValue }
  var name: String {
    switch self {
    case .system: tr("跟随系统语言")
    case .simplified: "简体中文"
    case .traditional: "繁體中文"
    case .english: "English"
    case .japanese: "日本語"
    case .korean: "한국어"
    case .french: "Français"
    case .german: "Deutsch"
    case .spanish: "Español"
    }
  }
  static func match(_ preferred: [String]) -> Self {
    for code in preferred {
      let loc = Locale(identifier: code)
      if loc.language.languageCode?.identifier == "zh" {
        return loc.language.script?.identifier == "Hant" ? .traditional : .simplified
      }
      if let choice = Self(rawValue: loc.language.languageCode?.identifier ?? ""), choice != .system
      {
        return choice
      }
    }
    return .english
  }
  var resolved: Self { self == .system ? Self.match(Locale.preferredLanguages) : self }
}

@Observable final class Localization {
  static let shared = Localization()
  private static let preference = "interfaceLanguage"
  static func preferredLanguage(in defaults: UserDefaults) -> AppLanguage {
    AppLanguage(rawValue: defaults.string(forKey: preference) ?? "") ?? .system
  }
  var language = Localization.preferredLanguage(in: .standard) {
    didSet { UserDefaults.standard.set(language.rawValue, forKey: Self.preference) }
  }
  static var current: AppLanguage {
    // Backup workers only access the thread-safe preferences store.
    (Thread.isMainThread ? shared.language : preferredLanguage(in: .standard)).resolved
  }
  static var listSeparator: String {
    [.simplified, .traditional, .japanese].contains(current) ? "、" : ", "
  }
  static var locale: Locale { Locale(identifier: current.rawValue) }
  static func fileSize(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file).locale(locale))
  }
  static let tables: [String: [String: String]] = {
    var result = [String: [String: String]]()
    for language in AppLanguage.allCases where language != .system && language != .simplified {
      let name = language.rawValue
      guard
        let url = Bundle.module.url(
          forResource: name, withExtension: "json", subdirectory: "Translations"),
        let data = try? Data(contentsOf: url),
        let values = try? JSONDecoder().decode([String: String].self, from: data)
      else { continue }
      result[name] = values
    }
    return result
  }()
  static func render(_ key: String, language: AppLanguage, values: [String]) -> String {
    let format = language == .simplified ? key : tables[language.rawValue]?[key] ?? key
    guard !values.isEmpty else { return format }
    // Only parse placeholders in the template, never in user text.
    var text = ""
    var tail = format[...]
    while let start = tail.firstIndex(of: "{"), let end = tail[start...].firstIndex(of: "}"),
      let index = Int(tail[tail.index(after: start)..<end]), values.indices.contains(index)
    {
      text += tail[..<start]
      text += values[index]
      tail = tail[tail.index(after: end)...]
    }
    return text + tail
  }
}

func tr(_ key: String, _ values: String...) -> String {
  Localization.render(key, language: Localization.current, values: values)
}
