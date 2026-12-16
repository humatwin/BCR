import XCTest
@testable import BCR

/// Manches gagnées (chiffres en rouge), taux de victoire et contrat du face-à-face.
@MainActor
final class ScoreTests: XCTestCase {
    func testEachGameKnowsItsWinner() {
        XCTAssertEqual(GameScore.firstWon([[21, 15], [18, 21], [21, 19]]), [true, false, true])
        // Manche illisible ou à égalité : aucun gagnant, rien en rouge.
        XCTAssertEqual(GameScore.firstWon([[21], [15, 15]]), [nil, nil])
    }

    func testSideWonReadsTheRightColumn() {
        XCTAssertTrue(GameScore.sideWon([16, 21], side: 1))
        XCTAssertFalse(GameScore.sideWon([16, 21], side: 0))
        XCTAssertFalse(GameScore.sideWon([15, 15], side: 0))
        XCTAssertFalse(GameScore.sideWon([21], side: 1))
        XCTAssertEqual(GameScore.points([[21, 12], [19, 21]], side: 1), [12, 21])
    }

    func testWinRateIsRoundedAndNilWithoutMatches() {
        XCTAssertEqual(GameScore.winRate(wins: 236, matches: 276), 86)
        XCTAssertEqual(GameScore.winRate(wins: 1, matches: 3), 33)
        XCTAssertNil(GameScore.winRate(wins: 0, matches: 0))
        XCTAssertEqual(CareerRecord(matches: 244, wins: 194).winRate, 80)
    }

    /// Réponse réelle de `bcr_head_to_head_v1` (staging, raccourcie) : décodage et discipline principale.
    func testHeadToHeadDecodesAndPicksMostPlayedPool() throws {
        let json = """
        {"ok":true,"career":{"wins":236,"matches":276},"opponent_career":{"wins":194,"matches":244},
         "summary":{"wins":2,"losses":1,"matches":3,"games_won":5,"games_lost":3,"points_won":100,"points_lost":90},
         "matches":[
          {"day":"2026-11-22","won":true,"kind":"mixed","side":"A","games":[[15,12],[15,6]],"match":"m1",
           "sides":{"A":[{"name":"Casey Lin","id_bcr":"BCR-1"},{"name":"Andy Zeng","id_bcr":"BCR-2"}],
                    "B":[{"name":"Phoebe Chen","id_bcr":"BCR-3"},{"name":"Victor Ma","id_bcr":"BCR-4"}]},
           "title":"Junior 4","gender":"mixed","discipline":"MX U19","age":"U19","tournament":"t1"},
          {"day":"2026-11-22","won":true,"kind":"singles","side":"B","games":[[7,15],[15,13],[4,15]],"match":"m2",
           "sides":{"A":[{"name":"Victor Ma","id_bcr":"BCR-4"}],"B":[{"name":"Andy Zeng","id_bcr":"BCR-2"}]},
           "title":"Junior 4","gender":"men","discipline":"BS U19","age":"U19","tournament":"t1"},
          {"day":"2026-10-04","won":false,"kind":"singles","side":"A","games":[[12,15],[15,12],[12,15]],"match":"m3",
           "sides":{"A":[{"id_bcr":null,"name":null,"hidden":true}],"B":[{"name":"Victor Ma","id_bcr":"BCR-4"}]},
           "title":null,"gender":"men","discipline":"BS U19","age":"U19","tournament":"t2"}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let detail = try decoder.decode(H2HDetail.self, from: Data(json.utf8))
        XCTAssertEqual(detail.summary.wins, 2)
        XCTAssertEqual(detail.opponentCareer?.winRate, 80)
        XCTAssertEqual(detail.matches.count, 3)
        XCTAssertEqual(detail.matches[0].sides.b.last?.name, "Victor Ma")
        XCTAssertEqual(detail.matches[2].sides.a.first?.hidden, true)
        XCTAssertEqual(detail.mainPool, .singles)
    }

    func testOpponentListDecodes() throws {
        let json = """
        {"ok":true,"total":232,"career":{"wins":236,"matches":276},"next_offset":3,
         "opponents":[{"name":"Victor Ma","wins":9,"id_bcr":"BCR-4","losses":4,"matches":13,"last_day":"2026-11-22"}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let list = try decoder.decode(H2HList.self, from: Data(json.utf8))
        XCTAssertEqual(list.total, 232)
        XCTAssertEqual(list.nextOffset, 3)
        XCTAssertEqual(list.opponents.first?.lastDay, "2026-11-22")
        XCTAssertEqual(list.career?.winRate, 86)
    }
}
