import XCTest
@testable import BCR

@MainActor
final class AppLanguageTests: XCTestCase {
    func testAppLanguageChangesStringsDatesAndDivisionsWithoutRelaunch() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: AppLanguage.key)
        defer { defaults.set(previous, forKey: AppLanguage.key) }

        let gold = LocalizedName(fr: "Or", en: "Gold")
        let diamond = LocalizedName(fr: "Diamant", en: "Diamond")
        var dates = Set<String>()
        for (language, pool, rank, next, server) in [
            (AppLanguage.french, "Simple", "Or", "Diamant", "fr"),
            (.english, "Singles", "Gold", "Diamond", "en"),
            (.mandarin, "单打", "黄金", "钻石", "en")
        ] {
            defaults.set(language.rawValue, forKey: AppLanguage.key)
            XCTAssertEqual(AppLanguage.current, language)
            XCTAssertEqual(BCRFormat.pool("singles"), pool)
            XCTAssertEqual(gold.text(), rank)
            XCTAssertEqual(diamond.text(), next)
            XCTAssertEqual(HomeAnnouncementsStore.locale, server)
            XCTAssertEqual(BCRFormat.dayLabel("2026-12-22", "2026-12-24"), "22–24")
            dates.insert(BCRFormat.longDay("2026-12-19"))
        }
        XCTAssertEqual(dates.count, 3)
    }

    func testAllLanguagesHaveMatchingStringKeys() throws {
        var reference: Set<String>?
        for language in AppLanguage.allCases {
            let bundle = language.bundle
            XCTAssertEqual(bundle.bundleURL.lastPathComponent, language.rawValue + ".lproj")
            let url = try XCTUnwrap(bundle.url(forResource: "Localizable", withExtension: "strings"))
            let data = try Data(contentsOf: url)
            let table = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
            XCTAssertFalse(table.values.contains(where: \.isEmpty))
            let keys = Set(table.keys)
            if let reference { XCTAssertEqual(keys.symmetricDifference(reference), []) }
            reference = keys
        }
    }
}
