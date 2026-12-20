import XCTest
@testable import BCR

/// Mes tournois (migration 46) : rangée de l'accueil, état du bouton et règles d'affichage. Fixtures
/// d'après `docs/mes-tournois.md` (dev/backend), avec des tournois fictifs.
@MainActor
final class EventPlanTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }

    func testDecodesHomeEvents() throws {
        let home = try decode(HomeEvents.self, """
        {"ok":true,"today":"2026-12-20","items":[
          {"id":"00000000-0000-4000-8000-0000000000aa","title":"Tournoi exemple","starts_on":"2026-12-25","ends_on":"2026-12-27",
           "organizer":"Club","city":"Laval","state":"upcoming","links":{},"source":"plan",
           "label":{"fr":"Dans 5 jours","en":"In 5 days"},"days_until":5},
          {"id":"00000000-0000-4000-8000-0000000000bb","title":"Circuit en cours","starts_on":"2026-12-19","ends_on":"2026-12-21",
           "city":null,"state":"ongoing","source":"playing","label":{"fr":"En cours, jour 2","en":"Ongoing, day 2"},"days_until":0},
          {"title":"Sans identifiant"}]}
        """)
        XCTAssertEqual(home.today, "2026-12-20")
        // L'élément illisible est écarté sans perdre les autres.
        XCTAssertEqual(home.items.map(\.title), ["Tournoi exemple", "Circuit en cours"])
        XCTAssertEqual(home.items[0].label?.text(english: false), "Dans 5 jours")
        XCTAssertEqual(home.items[0].daysUntil, 5)
        XCTAssertFalse(home.items[0].isPlaying)
        XCTAssertTrue(home.items[1].isPlaying)
        let summary = home.items[0].summary
        XCTAssertEqual(summary.id, "00000000-0000-4000-8000-0000000000aa")
        XCTAssertEqual(summary.startsOn, "2026-12-25")
    }

    func testDecodesPlanState() throws {
        let state = try decode(EventPlanState.self, #"{"ok":true,"event":"00000000-0000-4000-8000-0000000000aa","going":true}"#)
        XCTAssertTrue(state.going)
    }

    func testButtonOnlyBeforeTheEnd() {
        let today = "2026-12-20"
        XCTAssertTrue(EventPlanRules.canPlan(EventSummary(id: "x", title: "À venir", startsOn: "2026-12-25", endsOn: "2026-12-27"), today: today))
        XCTAssertTrue(EventPlanRules.canPlan(EventSummary(id: "x", title: "En cours", startsOn: "2026-12-19", endsOn: "2026-12-21"), today: today))
        XCTAssertFalse(EventPlanRules.canPlan(EventSummary(id: "x", title: "Terminé", startsOn: "2026-12-10", endsOn: "2026-12-12"), today: today))
        XCTAssertFalse(EventPlanRules.canPlan(EventSummary(id: "x", title: "Sans date", startsOn: nil, endsOn: nil), today: today))
    }

    func testEventParameterIsALowercaseUUID() {
        XCTAssertEqual(EventPlanRules.eventParam("00000000-0000-4000-8000-0000000000AA"), "00000000-0000-4000-8000-0000000000aa")
        XCTAssertNil(EventPlanRules.eventParam("abc"))
    }
}
