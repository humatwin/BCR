import XCTest
@testable import BCR

/// Mise en forme des cotes et des dates civiles du backend.
@MainActor
final class FormatTests: XCTestCase {
    func testRatingIsRoundedWithoutDecimals() {
        let shown = BCRFormat.rating(1782.6).filter(\.isNumber)
        XCTAssertEqual(shown, "1783")
    }

    func testCivilDayIsReadWithoutTimeZoneShift() throws {
        let date = try XCTUnwrap(BCRFormat.date("2026-12-13"))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(utc.component(.day, from: date), 13)
        XCTAssertEqual(utc.component(.month, from: date), 12)
    }

    func testUnreadableDayGivesNil() {
        XCTAssertNil(BCRFormat.date("pas une date"))
        XCTAssertNil(BCRFormat.date(nil))
    }

    func testSingleDayRangeShowsOneDate() {
        XCTAssertEqual(BCRFormat.range("2026-12-13", "2026-12-13"), BCRFormat.shortDay("2026-12-13"))
    }
}
