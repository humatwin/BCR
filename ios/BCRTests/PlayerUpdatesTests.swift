import XCTest
@testable import BCR

final class PlayerUpdatesTests: XCTestCase {
    private func fixture() throws -> (PlayerProfile, RankingPosition) {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let profile = try decoder.decode(PlayerProfile.self, from: Data(#"""
        {"id_bcr":"fixture","name":"Test","ratings":[
          {"pool":"singles","rating":1532.4,"matches":22},
          {"pool":"mixed","rating":1290,"matches":4}]}
        """#.utf8))
        let position = try decoder.decode(RankingPosition.self, from: Data(#"""
        {"province":"QC","as_of":"2026-12-18",
         "pools":[{"pool":"singles","board":"WS","state":"ranked"}],
         "positions":[
          {"board":"WS","scope":"canada","rank":29},
          {"board":"WS","scope":"province","area":"QC","rank":7,"previous_rank":10},
          {"board":"WS","scope":"province","area":"QC","age":"U19","rank":1}],
         "national":[{"board":"WS","rank":33,"points":2700.5,"week":"50-2026"}]}
        """#.utf8))
        return (profile, position)
    }

    @MainActor func testSnapshotUsesSeparateSourcesAndDoesNotInventRanks() throws {
        let (profile, position) = try fixture()
        let date = Date()
        let data = PlayerSnapshot.make(profile: profile, position: position, updated: date)
        XCTAssertEqual(data.updated, date)
        XCTAssertEqual(data.bcr.first?.area, "QC")
        XCTAssertEqual(data.bcr.first?.rank, 7)
        XCTAssertEqual(data.bcr.first?.previous, 10)
        XCTAssertEqual(data.bcr.first?.value, BCRFormat.rating(1532.4))
        XCTAssertNil(data.bcr.last?.rank)
        XCTAssertEqual(data.national.first?.rank, 33)
        XCTAssertEqual(data.national.first?.value, 2700.5.formatted(.number.locale(AppLanguage.current.locale)))
        XCTAssertEqual(data.national.first?.edition, "50-2026")
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(data), as: UTF8.self).contains("fixture"))
    }

    func testLeaderboardOnlyAlertsWhenIdentityChanges() {
        var history = AlertHistory()
        XCTAssertFalse(history.changedLeader("a"))
        XCTAssertFalse(history.changedLeader("a"))
        XCTAssertTrue(history.changedLeader("b"))
        XCTAssertFalse(history.changedLeader("b"))
    }

    func testProgressRequiresImprovementWithinSameScope() throws {
        let position = try fixture().1
        let local = try XCTUnwrap(MyRatingStore.nearbyList(position, pool: .singles))
        var history = AlertHistory()
        history.ranks = ["WS.CA": 29]
        XCTAssertNil(history.improvement([local]))
        history.ranks = ["WS.QC": 9]
        XCTAssertEqual(history.improvement([local]), local)
        XCTAssertNil(history.improvement([local]))
        history.ranks = ["WS.QC": 5]
        XCTAssertNil(history.improvement([local]))
    }

    func testNoOldOrDuplicatePublicationOnFirstReadReorderOrReturn() {
        var seen: [String]?
        XCTAssertNil(AlertHistory.firstNew(["a", "b"], seen: &seen))
        XCTAssertNil(AlertHistory.firstNew(["b", "a"], seen: &seen))
        XCTAssertNil(AlertHistory.firstNew([], seen: &seen))
        XCTAssertEqual(AlertHistory.firstNew(["a", "c", "b"], seen: &seen), "c")
        XCTAssertNil(AlertHistory.firstNew(["c", "b"], seen: &seen))
        var empty: [String]?
        XCTAssertNil(AlertHistory.firstNew([], seen: &empty))
        XCTAssertEqual(AlertHistory.firstNew(["first"], seen: &empty), "first")
    }

    func testNoReminderAfterConsumptionOrForMembers() {
        var access = AnalystAccess(token: UUID(), free: true, credits: 0, member: false, store: false)
        XCTAssertTrue(AlertHistory.eligible(access))
        access.free = false
        XCTAssertFalse(AlertHistory.eligible(access))
        access.free = true
        access.member = true
        XCTAssertFalse(AlertHistory.eligible(access))
        access.member = false
        access.unlimited = true
        XCTAssertFalse(AlertHistory.eligible(access))
    }

    func testNightAlertsWaitForMontrealMorning() throws {
        let formatter = ISO8601DateFormatter()
        let night = try XCTUnwrap(formatter.date(from: "2026-03-08T03:00:00Z"))
        let morning = try XCTUnwrap(formatter.date(from: "2026-03-08T12:00:00Z"))
        XCTAssertEqual(AlertHistory.nextDelivery(at: night), morning)
        XCTAssertNil(AlertHistory.nextDelivery(at: morning))
        XCTAssertNil(AlertHistory.nextDelivery(at: night.addingTimeInterval(-1)))
    }

    func testReminderUsesNextLocalEveningAcrossClockChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 22)))
        let next = try XCTUnwrap(AlertHistory.trialTime(after: now))
        XCTAssertEqual(calendar.component(.day, from: next), 8)
        XCTAssertEqual(calendar.component(.hour, from: next), 18)
        XCTAssertEqual(calendar.component(.minute, from: next), 30)
    }
}
