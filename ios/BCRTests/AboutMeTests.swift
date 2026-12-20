import XCTest
@testable import BCR

/// Questionnaire « À propos » (migration 41) : lecture, âge et changements envoyés au serveur.
@MainActor
final class AboutMeTests: XCTestCase {
    /// 15 juin 2026, midi à Montréal.
    private let june2026 = Date(timeIntervalSince1970: 1_781_539_200)

    private func fields(_ json: String) throws -> ProfileFields {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(ProfileFields.self, from: Data(json.utf8))
    }

    func testDecodesQuestionnaireAndComputesAge() throws {
        let read = try fields(#"{"birth_year":1998,"playing_since":2010,"idol":"Lin Dan","play_style":"Offensif","city":"Sherbrooke"}"#)
        XCTAssertEqual(read.birthYear, 1998)
        XCTAssertEqual(read.playingSince, 2010)
        let about = AboutMe(read, now: june2026)
        XCTAssertEqual(about, AboutMe(age: 28, city: "Sherbrooke", playingSince: 2010, idol: "Lin Dan", playStyle: "Offensif"))
    }

    func testUnexpectedTypesAreIgnored() throws {
        let read = try fields(#"{"birth_year":"1998","idol":12,"bio":"Salut"}"#)
        XCTAssertNil(read.birthYear)
        XCTAssertNil(read.idol)
        XCTAssertEqual(read.bio, "Salut")
        XCTAssertTrue(AboutMe(read).isEmpty)
    }

    func testPatchSendsOnlyChangesAndNullForCleared() {
        let original = AboutMe(age: 28, city: "Sherbrooke", playingSince: 2010, idol: "Lin Dan", playStyle: "")
        var draft = original
        draft.age = 30
        draft.city = "  "
        draft.playStyle = "  Défensif \n au filet "
        let patch = draft.patch(from: original, now: june2026)
        XCTAssertEqual(patch, ["birth_year": .int(1996), "city": .null, "play_style": .string("Défensif au filet")])
        XCTAssertTrue(original.patch(from: original).isEmpty)
    }

    func testValidationMatchesServerLimits() {
        XCTAssertTrue(AboutMe(age: 28, idol: String(repeating: "a", count: 80)).isValid)
        XCTAssertFalse(AboutMe(idol: String(repeating: "a", count: 81)).isValid)
        XCTAssertFalse(AboutMe(playStyle: String(repeating: "a", count: 121)).isValid)
        XCTAssertFalse(AboutMe(city: "<b>").isValid)
        XCTAssertFalse(AboutMe(age: 3).isValid)
        XCTAssertFalse(AboutMe(playingSince: AboutMe.currentYear() + 1).isValid)
        XCTAssertEqual(AboutMe.startYears(june2026).first, 2026)
        XCTAssertEqual(AboutMe.startYears(june2026).last, 1950)
    }

    func testProfileRowsFollowQuestionnaireOrderAndSkipEmpty() throws {
        let read = try fields(#"{"birth_year":1998,"idol":"Lin Dan","play_style":"Offensif"}"#)
        XCTAssertEqual(ProfileAboutSection.rows(read, now: june2026).map(\.id), ["age", "idol", "style"])
        XCTAssertTrue(ProfileAboutSection.rows(nil).isEmpty)
    }
}
