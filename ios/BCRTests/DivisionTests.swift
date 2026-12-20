import XCTest
@testable import BCR

/// Contrat de la migration 22 : objet `division`, jalons, et calculs d'affichage qui en découlent.
final class DivisionTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    func testDecodesTheDivisionObjectOfTheContract() throws {
        let json = #"""
        {"version":"divisions-v1","tier":3,"name":{"fr":"Or","en":"Gold"},"min_rating":1550,
         "rating":1612,"demotion_below":1525,"since":"2026-11-02",
         "next":{"tier":4,"name":{"fr":"Platine","en":"Platinum"},"min_rating":1700,"points_to_go":88}}
        """#
        let division = try decoder().decode(Division.self, from: Data(json.utf8))
        XCTAssertEqual(division.tier, 3)
        XCTAssertEqual(division.name.text(english: false), "Or")
        XCTAssertEqual(division.name.text(english: true), "Gold")
        XCTAssertEqual(division.minRating, 1550)
        XCTAssertEqual(division.demotionBelow, 1525)
        XCTAssertEqual(division.next?.pointsToGo, 88)
        XCTAssertEqual(division.next?.name.text(english: false), "Platine")
        // (1612 - 1550) / (1700 - 1550)
        XCTAssertEqual(division.progress, 62.0 / 150.0, accuracy: 0.0001)
    }

    func testTopDivisionIsFullAndBronzeHasNoFloor() throws {
        let elite = #"{"tier":6,"name":{"fr":"Élite","en":"Elite"},"min_rating":2000,"rating":2081,"demotion_below":1975,"next":null}"#
        XCTAssertEqual(try decoder().decode(Division.self, from: Data(elite.utf8)).progress, 1)

        let bronze = #"{"tier":1,"name":{"fr":"Bronze","en":"Bronze"},"min_rating":null,"rating":1325,"demotion_below":null,"next":{"tier":2,"name":{"fr":"Argent","en":"Silver"},"min_rating":1400,"points_to_go":75}}"#
        let division = try decoder().decode(Division.self, from: Data(bronze.utf8))
        XCTAssertNil(division.minRating)
        XCTAssertEqual(division.progress, 0.5, accuracy: 0.0001) // de 1 250 à 1 400
    }

    func testProgressStaysBetweenZeroAndOne() throws {
        let below = #"{"tier":3,"name":{"fr":"Or"},"min_rating":1550,"rating":1530,"next":{"tier":4,"name":{"fr":"Platine"},"min_rating":1700,"points_to_go":170}}"#
        XCTAssertEqual(try decoder().decode(Division.self, from: Data(below.utf8)).progress, 0)
    }

    func testMissingEnglishNameFallsBackToFrench() {
        XCTAssertEqual(LocalizedName(fr: "Or", en: nil).text(english: true), "Or")
    }

    func testProfileRatingWithoutDivisionDecodes() throws {
        let json = #"{"pool":"singles","rating":1482.4,"uncertainty":140,"matches":9,"division":null,"matches_to_division":6}"#
        let rating = try decoder().decode(PlayerRating.self, from: Data(json.utf8))
        XCTAssertNil(rating.division)
        XCTAssertEqual(rating.matchesToDivision, 6)
        XCTAssertEqual(rating.remainingToDivision, 6)
        XCTAssertTrue(rating.isProvisional)
    }

    func testMissingDivisionAfterQualificationDoesNotInventARank() throws {
        let json = #"{"pool":"mixed","rating":1880,"matches":27,"division":null}"#
        let rating = try decoder().decode(PlayerRating.self, from: Data(json.utf8))
        XCTAssertNil(rating.division)
        XCTAssertEqual(rating.remainingToDivision, 0)
    }

    func testDecodesAMilestonePage() throws {
        let json = #"""
        {"ok":true,"total":2,"next_offset":null,"items":[
          {"pool":"singles","kind":"number_1","version":"rankings-v1","week":"2026-12-14",
           "title":{"fr":"N° 1 au Canada","en":"No. 1 in Canada"},"division":null,"rating":null,"rank":1,"board":"MS"},
          {"pool":"singles","kind":"division_up","version":"divisions-v1","week":"2026-11-02",
           "title":{"fr":"Promu en Or","en":"Promoted to Gold"},"division":{"tier":3,"name":{"fr":"Or","en":"Gold"}},
           "rating":1561,"rank":null,"board":null}]}
        """#
        let page = try decoder().decode(MilestonesPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.items.count, 2)
        XCTAssertEqual(page.items[0].symbol, "1.circle.fill")
        XCTAssertEqual(page.items[1].division?.tier, 3)
        XCTAssertNotEqual(page.items[0].id, page.items[1].id)
    }
}

/// Courbe et effet d'une semaine : uniquement des valeurs publiées, jamais d'écart deviné.
final class RatingHistoryTests: XCTestCase {
    private func rating(_ week: String, _ pool: String, _ value: Double) -> TimelineEntry {
        .rating(TimelineRating(week: week, pool: pool, rating: value, uncertainty: nil, played: nil, provisional: false))
    }

    func testPointsAreSortedOldestFirstAndFilteredByPool() {
        let entries = [rating("2026-12-07", "singles", 1700), rating("2026-11-30", "doubles", 1500),
                       rating("2026-11-23", "singles", 1680)]
        XCTAssertEqual(RatingHistory.points(entries, pool: "singles").map(\.week), ["2026-11-23", "2026-12-07"])
    }

    func testOneValuePerWeekEvenWhenPagesOverlap() {
        let entries = [rating("2026-12-07", "singles", 1700), rating("2026-12-07", "singles", 1700)]
        XCTAssertEqual(RatingHistory.points(entries, pool: "singles").count, 1)
    }

    func testMondayOfAWeek() {
        XCTAssertEqual(RatingHistory.monday(of: "2026-12-13"), "2026-12-07") // dimanche
        XCTAssertEqual(RatingHistory.monday(of: "2026-12-07"), "2026-12-07") // lundi
        XCTAssertEqual(RatingHistory.monday(of: "2026-12-12"), "2026-12-07") // samedi
        XCTAssertNil(RatingHistory.monday(of: "déc."))
    }

    func testWeekEffectUsesTheWeekBeforeAndTheTournamentWeek() throws {
        let points = RatingHistory.points([rating("2026-11-23", "singles", 1680),
                                           rating("2026-11-30", "singles", 1742),
                                           rating("2026-12-07", "singles", 1768)], pool: "singles")
        let effect = try XCTUnwrap(RatingHistory.effect(points: points, firstDay: "2026-12-12", lastDay: "2026-12-13"))
        XCTAssertEqual(effect.before, 1742)
        XCTAssertEqual(effect.after, 1768)
    }

    func testNoEffectWithoutAValueOnBothSides() {
        let first = RatingHistory.points([rating("2026-12-07", "singles", 1768)], pool: "singles")
        XCTAssertNil(RatingHistory.effect(points: first, firstDay: "2026-12-12", lastDay: "2026-12-13"))
        let none = RatingHistory.points([rating("2026-11-30", "singles", 1742)], pool: "singles")
        XCTAssertNil(RatingHistory.effect(points: none, firstDay: "2026-12-12", lastDay: "2026-12-13"))
    }

    func testSeasonCountsOnlyTheYearsMatchesWithAResult() {
        func match(_ day: String, _ won: Bool?) -> TimelineEntry {
            .match(TimelineMatch(day: day, tournament: nil, match: nil, discipline: nil, kind: "singles",
                                 gender: nil, age: nil, won: won, side: "A", games: nil))
        }
        let season = SeasonRecord.make(from: [match("2026-12-13", true), match("2026-03-01", false),
                                              match("2026-06-01", nil), match("2025-12-31", true)], year: 2026)
        XCTAssertEqual(season.matches, 2)
        XCTAssertEqual(season.wins, 1)
        XCTAssertEqual(season.winRate, 50)
    }
}

/// Jalons de rang d'une même semaine : un seul, le meilleur seuil.
final class MilestoneCollapseTests: XCTestCase {
    private func milestone(_ kind: String, week: String = "2026-12-14", board: String? = "MS", rank: Int? = 40) -> Milestone {
        Milestone(pool: "singles", kind: kind, version: "rankings-v1", week: week,
                  title: LocalizedName(fr: kind, en: kind), division: nil, rating: nil, rank: rank, board: board)
    }

    func testKeepsTheBestThresholdOfTheWeek() {
        let kept = Milestone.collapsingRanks([milestone("top_50"), milestone("top_100")])
        XCTAssertEqual(kept.map(\.kind), ["top_50"])
    }

    func testKeepsOtherWeeksAndOtherKinds() {
        let items = [milestone("top_50"), milestone("top_100"), milestone("top_100", week: "2026-11-02"),
                     Milestone(pool: "singles", kind: "division_up", version: "divisions-v1", week: "2026-12-14",
                               title: LocalizedName(fr: "Promu", en: nil), division: nil, rating: 1700, rank: nil, board: nil)]
        XCTAssertEqual(Milestone.collapsingRanks(items).map(\.kind), ["top_50", "top_100", "division_up"])
    }
}
