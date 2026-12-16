import XCTest
@testable import BCR

/// État d'un tournoi d'après ses dates : à venir, en cours ou terminé, jamais « en direct ».
final class EventTimingTests: XCTestCase {
    func testOneDayEvent() {
        XCTAssertEqual(EventTiming(start: "2026-12-13", end: "2026-12-13", today: "2026-12-12"), .upcoming)
        XCTAssertEqual(EventTiming(start: "2026-12-13", end: "2026-12-13", today: "2026-12-13"), .ongoing)
        XCTAssertEqual(EventTiming(start: "2026-12-13", end: "2026-12-13", today: "2026-12-14"), .finished)
    }

    func testWeekendEventIsOngoingOnEveryDay() {
        XCTAssertEqual(EventTiming(start: "2026-12-12", end: "2026-12-13", today: "2026-12-12"), .ongoing)
        XCTAssertEqual(EventTiming(start: "2026-12-12", end: "2026-12-13", today: "2026-12-13"), .ongoing)
    }

    func testUnknownEndCountsAsTheFirstDay() {
        XCTAssertEqual(EventTiming(start: "2026-12-12", end: "9999-01-01", today: "2026-12-20"), .finished)
        XCTAssertEqual(EventTiming(start: "2026-12-12", end: nil, today: "2026-12-12"), .ongoing)
    }

    func testEndBeforeStartIsIgnored() {
        XCTAssertEqual(EventTiming(start: "2026-12-12", end: "2026-12-01", today: "2026-12-13"), .finished)
    }

    func testTimestampsAreCutToTheDay() {
        XCTAssertEqual(EventTiming(start: "2026-12-12T09:00:00Z", end: "2026-12-13T18:00:00Z", today: "2026-12-13"), .ongoing)
    }

    func testMissingStartIsUnknown() {
        XCTAssertEqual(EventTiming(start: nil, end: "2026-12-13", today: "2026-12-13"), .unknown)
        XCTAssertEqual(EventTiming(start: "déc.", end: nil, today: "2026-12-13"), .unknown)
    }

    func testMontrealDayAroundMidnightUTC() throws {
        // 16 décembre 2026 à 3 h UTC = 15 décembre à 22 h à Montréal.
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-16T03:00:00Z"))
        XCTAssertEqual(EventTiming.montrealToday(instant), "2026-12-15")
    }
}
