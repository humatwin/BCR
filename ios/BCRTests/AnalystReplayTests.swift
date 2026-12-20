import XCTest
@testable import BCR

final class AnalystReplayTests: XCTestCase {
    func testSeekingAndLongMatches() {
        XCTAssertEqual(AnalystTimeline.bounded(-5, duration: 14.2), 0)
        XCTAssertEqual(AnalystTimeline.bounded(18, duration: 14.2), 14.2)
        XCTAssertEqual(AnalystTimeline.bounded(.nan, duration: 90), 0)
        XCTAssertEqual(AnalystTimeline.time(8.8, duration: 14.2), "00:08")
        XCTAssertEqual(AnalystTimeline.time(3612, duration: 5400), "1:00:12")
        XCTAssertEqual(AnalystTimeline.time(70, duration: 5400), "0:01:10")
    }

    func testReattachingAnEditedClipWithDifferentDurationIsRefused() {
        XCTAssertTrue(AnalystTimeline.matches(14.1999, duration: 14.2))
        XCTAssertFalse(AnalystTimeline.matches(14.5, duration: 14.2))
        XCTAssertFalse(AnalystTimeline.matches(.nan, duration: 14.2))
    }

    func testDoublesUsesTeamDistanceAndIndividualSpeed() {
        var movement = Movement()
        movement.distance = 36
        movement.seconds = 6
        movement.peak = 4
        let team = AnalystHighlights(stats: movement, doubles: true, duration: 8)
        XCTAssertEqual(team.mean, 3)
        XCTAssertEqual(team.peak, 4)
        XCTAssertEqual(team.distance, 36)
        XCTAssertEqual(team.coverage, 0.75)
        movement.peak = 0
        let single = AnalystHighlights(stats: movement, doubles: false, duration: 5.999)
        XCTAssertEqual(single.coverage, 1)
        XCTAssertEqual(single.mean, 6)
        XCTAssertNil(single.peak)
    }

    func testSideAndUnresolvedRallies() {
        let a = AutoStroke(time: 1, mine: true, shot: .smash)
        let b = AutoStroke(time: 2, mine: false, shot: .net)
        let result = ShuttleReview(sampled: 200, visible: 180, sequences: [
            AutoRally(strokes: [a, b], end: 3, finish: .net),
            AutoRally(strokes: [a], end: 5, finish: .winner),
            AutoRally(strokes: [b], end: 8, finish: .unknown),
            AutoRally(strokes: [a], end: 10, finish: .out)
        ])
        let mine = AnalystRallyHighlights(result, opponent: false)
        let theirs = AnalystRallyHighlights(result, opponent: true)
        XCTAssertEqual(mine.rallies, 4)
        XCTAssertEqual(mine.shots, 3)
        XCTAssertEqual(theirs.shots, 2)
        XCTAssertEqual(mine.decided, 3)
        XCTAssertEqual(mine.won, 2)
        XCTAssertEqual(theirs.won, 1)
        XCTAssertEqual(mine.winners, 1)
        XCTAssertEqual(theirs.winners, 0)
        XCTAssertEqual(mine.faults, 1)
        XCTAssertEqual(theirs.faults, 1)
    }
}
