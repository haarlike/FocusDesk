import XCTest

@testable import FocusDesk

final class LocalizationTests: XCTestCase {
  func testFirstLaunchAndSavedLanguages() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertEqual(Localization.preferredLanguage(in: defaults), .system)
    XCTAssertNil(defaults.string(forKey: "interfaceLanguage"))
    for language in AppLanguage.allCases {
      defaults.set(language.rawValue, forKey: "interfaceLanguage")
      XCTAssertEqual(Localization.preferredLanguage(in: defaults), language)
    }
  }

  func testLanguageMatching() {
    XCTAssertEqual(AppLanguage.match(["zh-TW"]), .traditional)
    XCTAssertEqual(AppLanguage.match(["zh-HK"]), .traditional)
    XCTAssertEqual(AppLanguage.match(["zh-CN"]), .simplified)
    XCTAssertEqual(AppLanguage.match(["pt-BR", "es-MX"]), .spanish)
    XCTAssertEqual(AppLanguage.match(["ja-JP"]), .japanese)
    XCTAssertEqual(AppLanguage.match(["it-IT"]), .english)
  }
  func testCatalogsAndPlaceholders() throws {
    let base = try XCTUnwrap(Localization.tables["en"])
    XCTAssertGreaterThan(base.count, 470)
    func variables(_ text: String) -> [String] {
      text.matches(of: try! Regex(#"\{[0-9]+\}"#)).map { String(text[$0.range]) }.sorted()
    }
    for language in AppLanguage.allCases where language != .system && language != .simplified {
      let table = try XCTUnwrap(Localization.tables[language.rawValue])
      XCTAssertEqual(Set(table.keys), Set(base.keys))
      for (key, translation) in table {
        XCTAssertFalse(translation.isEmpty, key)
        XCTAssertEqual(variables(key), variables(translation), key)
        XCTAssertEqual(key.contains("|"), translation.contains("|"), key)
      }
    }
  }
  func testValuesRemainLiteral() {
    let text = "测试 {1} %@ 100%"
    XCTAssertEqual(
      Localization.render("复制「{0}」", language: .english, values: [text]), "Copy “" + text + "”")
    XCTAssertEqual(Localization.render("未知 {0}", language: .french, values: [text]), "未知 " + text)
    XCTAssertEqual(
      Localization.render("已完成 {0} / {1} · {2}%", language: .english, values: ["2", "3", "67"]),
      "Done 2 / 3 · 67%")
  }
  func testStorageValuesAreIndependentOfLanguage() throws {
    XCTAssertEqual(try JSONDecoder().decode(Filter.self, from: Data("\"已标记\"".utf8)), .flagged)
    XCTAssertEqual(BackupKind.automatic.rawValue, "自动")
    for language in AppLanguage.allCases where language != .system {
      let labels = Filter.allCases.map {
        Localization.render($0.rawValue, language: language, values: [])
      }
      XCTAssertEqual(Set(labels).count, 4)
    }
  }
}
