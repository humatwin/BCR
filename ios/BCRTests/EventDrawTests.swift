import XCTest
@testable import BCR

final class EventDrawTests: XCTestCase {
    private let today = "2026-12-18"
    private func event(_ start: String?, end: String? = nil) -> EventSummary {
        EventSummary(id: "51C05B7A-E9C0-4BF3-8CAE-603EAF68474C", title: "Test", startsOn: start, endsOn: end)
    }

    func testWindowIncludesDay14AndPreservesCurrentEvents() {
        let items = [event("2027-01-02"), event("2027-01-01"), event("2026-12-19"), event(today), event(nil)]
        let calendar = EventCalendar(items, today: today)
        XCTAssertEqual(calendar.upcoming, [items[2], items[1]])
        XCTAssertEqual(calendar.remaining, [items[3], items[4]])
    }

    func testCalendarContinuesPastPriorityAndFuturePages() {
        var favorite = event("2026-12-10")
        favorite.relation = "favorite"
        XCTAssertTrue(EventCalendar.needsNextPage([favorite], today: today))
        XCTAssertTrue(EventCalendar.needsNextPage([event("2026-12-19")], today: today))
        XCTAssertFalse(EventCalendar.needsNextPage([event(today)], today: today))
        XCTAssertFalse(EventCalendar.needsNextPage([event(nil)], today: today))
    }

    func testArchiveAfterFourteenFullDaysFromEnd() {
        XCTAssertFalse(event("2026-11-29", end: "2026-12-04").winnersOnly(today: today))
        XCTAssertTrue(event("2026-11-29", end: "2026-12-03").winnersOnly(today: today))
        XCTAssertTrue(event("2026-12-03", end: "9999-01-01").winnersOnly(today: today))
        XCTAssertFalse(event(nil).winnersOnly(today: today))
        XCTAssertEqual(EventTiming.offset(14, from: "2026-10-25"), "2026-11-08")
    }

    func testOfficialLinksOnlyUseTournamentUUID() {
        let base = "https://badmintoncanada.tournamentsoftware.com/sport/"
        let query = ".aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c"
        XCTAssertEqual(event(today).sourceURL(winners: false)?.absoluteString, base + "draws" + query)
        XCTAssertEqual(event(today).sourceURL(winners: true)?.absoluteString, base + "winners" + query)
        let demo = EventSummary(id: "demo-1", title: "Démo", startsOn: nil, endsOn: nil)
        XCTAssertNil(demo.sourceURL(winners: false))
    }

    private func final(_ round: String = "Final", status: String = "validated", kind: String = "mixed") -> EventDay.Item {
        EventDay.Item(match: "m", status: status, discipline: "MXA", round: round, slot: nil,
                      kind: kind, gender: nil, age: nil)
    }

    private func roster(_ ids: [String]) -> EventRoster {
        EventRoster(day: today, match: "m", discipline: "MXA", players:
            ids.map { EventRoster.Player(idBcr: $0, name: "Test", side: "B", won: true) } +
            [EventRoster.Player(idBcr: "3", name: "Test", side: "A", won: false)])
    }

    func testOnlyPublishedWinnersAndBothMembersOfAPair() {
        let pair = roster(["1", "2"])
        XCTAssertEqual(DrawWinner(day: today, item: final(" Finale "), roster: pair)?.players.map(\.id), ["1", "2"])
        XCTAssertEqual(DrawWinner(day: today, item: final(kind: "singles"), roster: roster(["1"]))?.players.count, 1)
        XCTAssertNil(DrawWinner(day: today, item: final(), roster: roster(["1"])))
        XCTAssertNil(DrawWinner(day: today, item: final(), roster: roster(["1", "1"])))
        XCTAssertNil(DrawWinner(day: "2026-12-17", item: final(), roster: pair))
        for round in ["Semi final", "Quarter final", "Round 3", "Demi-finale", ""] {
            XCTAssertNil(DrawWinner(day: today, item: final(round), roster: pair))
        }
        for status in ["pending", "special", "no_result", "correction_pending"] {
            XCTAssertNil(DrawWinner(day: today, item: final(status: status), roster: pair))
        }
    }
}
