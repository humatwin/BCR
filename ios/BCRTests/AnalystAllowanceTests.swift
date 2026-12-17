import XCTest
@testable import BCR

final class AnalystAllowanceTests: XCTestCase {
    func testExemptionWorksWithoutSubscriptionOrTrial() throws {
        let id = UUID()
        let input = Data(#"{"ok":true,"allowed":true,"free":false,"unlimited":true}"#.utf8)
        let access = try JSONDecoder().decode(AnalystAllowance.self, from: input)
        let result = try access.access(for: id, consuming: true)
        XCTAssertTrue(result.available)
        XCTAssertTrue(result.unlimited)
        XCTAssertFalse(result.store)
        XCTAssertFalse(result.member)
        XCTAssertFalse(result.free)
        XCTAssertEqual(result.credits, 0)
    }

    func testOnlyAnAcceptedReportCanBeOpenedAfterDebit() throws {
        let id = UUID()
        let denied = AnalystAllowance(free: false, unlimited: false, allowed: false)
        XCTAssertThrowsError(try denied.access(for: id, consuming: true))
        XCTAssertFalse(try denied.access(for: id, consuming: false).available)
        let replay = AnalystAllowance(free: false, unlimited: false, allowed: true)
        XCTAssertFalse(try replay.access(for: id, consuming: true).available)
        let first = AnalystAllowance(free: true, unlimited: false, allowed: true)
        XCTAssertTrue(try first.access(for: id, consuming: false).available)
    }

    func testStoreAndAccountAreSeparate() throws {
        let payload = #"{"token":"02B6C201-8F11-4450-99CC-F6AAF16C9226","unlimited":true,"store":false,"credits":1,"member":false,"free":true}"#
        let access = try JSONDecoder().decode(AnalystAccess.self,from:Data(payload.utf8))
        XCTAssertTrue(access.unlimited)
        XCTAssertTrue(access.available)
        XCTAssertFalse(access.store)
        XCTAssertEqual(access.credits,1)
    }
}
