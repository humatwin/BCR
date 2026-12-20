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

extension AnalystAllowanceTests {
    func testWebSubscriptionDoesNotOfferAnotherPurchase() throws {
        let payload = #"{"token":"02B6C201-8F11-4450-99CC-F6AAF16C9226","unlimited":false,"store":true,"credits":0,"member":true,"free":false,"appleMember":false,"webMember":true,"plan":"coach","expires":1800000000000,"ending":true}"#
        let state = try JSONDecoder().decode(AnalystAccess.self, from: Data(payload.utf8))
        XCTAssertTrue(state.available)
        XCTAssertFalse(state.canPurchase)
        XCTAssertFalse(state.managedByApple)
        XCTAssertEqual(state.expiration, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(state.ending, true)
    }

    func testPendingOrDelinquentBillingBlocksNewPurchaseWithoutGrantingAccess() {
        var state = AnalystAccess(token: UUID(), free: false, credits: 0, member: false, store: true)
        XCTAssertTrue(state.canPurchase)
        state.webPending = true
        XCTAssertFalse(state.canPurchase)
        XCTAssertFalse(state.available)
        state.webPending = false
        state.webBlocked = true
        XCTAssertFalse(state.canPurchase)
        XCTAssertFalse(state.available)
        state.webBlocked = false
        state.member = true
        XCTAssertTrue(state.managedByApple)
        XCTAssertFalse(state.canPurchase)
        state.member = false
        state.unlimited = true
        XCTAssertFalse(state.canPurchase)
    }
}

extension AnalystAllowanceTests {
    func testFiveReportsThenAnExtraUnitOrTrial() {
        var state = AnalystAccess(token: UUID(), free: false, credits: 0, member: true, store: true)
        state.plan = "monthly"
        state.remaining = 1
        XCTAssertTrue(state.available)
        XCTAssertEqual(state.source, "included")
        state.remaining = 0
        XCTAssertFalse(state.available)
        XCTAssertTrue(state.canBuySingle)
        XCTAssertFalse(state.canPurchase)
        state.free = true
        XCTAssertEqual(state.source, "trial")
        state.free = false
        state.credits = 1
        XCTAssertEqual(state.source, "credit")
        state.plan = "coach"
        XCTAssertTrue(state.hasUnlimitedAccess)
        XCTAssertFalse(state.canBuySingle)
    }
}
