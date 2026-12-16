import XCTest
@testable import BCR

/// Variation de rang : jamais de « ▲ 0 » ni de tiret, la flèche et le nombre suffisent.
final class RankMoveTests: XCTestCase {
    func testUpAndDownGiveTheNumberOfPlaces() {
        XCTAssertEqual(RankMove(movement: "up", rank: 4, previous: 9), .up(5))
        XCTAssertEqual(RankMove(movement: "down", rank: 12, previous: 7), .down(5))
    }

    func testSamePlaceShowsNothing() {
        XCTAssertEqual(RankMove(movement: "same", rank: 3, previous: 3), RankMove.none)
        XCTAssertEqual(RankMove(movement: nil, rank: 3, previous: nil), RankMove.none)
    }

    func testZeroOrMissingPreviousRankShowsNothing() {
        XCTAssertEqual(RankMove(movement: "up", rank: 6, previous: 6), RankMove.none)
        XCTAssertEqual(RankMove(movement: "down", rank: 6, previous: nil), RankMove.none)
    }

    func testNewEntry() {
        XCTAssertEqual(RankMove(movement: "new", rank: 40, previous: nil), .new)
    }

    func testUnknownValueShowsNothing() {
        XCTAssertEqual(RankMove(movement: "sideways", rank: 1, previous: 2), RankMove.none)
    }

    func testIsUp() {
        XCTAssertTrue(RankMove.up(1).isUp)
        XCTAssertFalse(RankMove.down(1).isUp)
        XCTAssertFalse(RankMove.new.isUp)
    }
}
