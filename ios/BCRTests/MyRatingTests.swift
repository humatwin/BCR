import XCTest
@testable import BCR

/// Étape 5 : place du titulaire dans une liste précise, discipline d'une liste et fenêtre
/// « Joueurs de ton niveau ». Fixture tirée de `bcr_ranking_position_v1` en préproduction.
final class MyRatingTests: XCTestCase {
    private func position() throws -> RankingPosition {
        let json = #"""
        {"as_of":"2026-12-15","snapshot":"2026-12-16T03:27:39.054158+00:00","province":"QC","national":[],
         "pools":[{"pool":"singles","board":"MS","state":"ranked","matches":35,"last_week":"2026-12-07",
                   "matches_to_division":0,
                   "division":{"version":"divisions-v1","tier":4,"name":{"fr":"Platine","en":"Platinum"},
                               "min_rating":1700,"rating":1803,"demotion_below":1675,"since":"2025-12-29",
                               "next":{"tier":5,"name":{"fr":"Diamant","en":"Diamond"},"min_rating":1850,
                                       "points_to_go":47}}}],
         "positions":[
          {"board":"MS","scope":"canada","area":null,"age":null,"rank":40,"previous_rank":40,"movement":"same","of":308},
          {"board":"MS","scope":"canada","area":null,"age":"U19","rank":23,"previous_rank":23,"movement":"same","of":123},
          {"board":"MS","scope":"province","area":"QC","age":null,"rank":17,"previous_rank":17,"movement":"same","of":161},
          {"board":"MS","scope":"province","area":"QC","age":"U19","rank":9,"previous_rank":9,"movement":"same","of":69},
          {"board":"OM","scope":"canada","area":null,"age":null,"rank":47,"previous_rank":47,"movement":"same","of":373}]}
        """#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(RankingPosition.self, from: Data(json.utf8))
    }

    func testFindsTheRankOfTheListOnScreen() throws {
        let position = try position()
        XCTAssertEqual(position.position(board: .ms, province: nil, age: nil)?.rank, 40)
        XCTAssertEqual(position.position(board: .ms, province: nil, age: nil)?.of, 308)
        XCTAssertEqual(position.position(board: .ms, province: nil, age: "U19")?.rank, 23)
        XCTAssertEqual(position.position(board: .ms, province: "QC", age: nil)?.rank, 17)
        XCTAssertEqual(position.position(board: .ms, province: "QC", age: "U19")?.rank, 9)
        XCTAssertEqual(position.position(board: .om, province: nil, age: nil)?.rank, 47)
    }

    func testNoRowWhenThePlayerIsNotInTheList() throws {
        let position = try position()
        // Autre discipline, autre province, catégorie d'âge absente : pas de ligne « Toi ».
        XCTAssertNil(position.position(board: .xd, province: nil, age: nil))
        XCTAssertNil(position.position(board: .ms, province: "ON", age: nil))
        XCTAssertNil(position.position(board: .ms, province: nil, age: "U17"))
        XCTAssertEqual(position.pools.first?.division?.tier, 4)
    }

    func testEachListMapsToItsRatingPool() {
        XCTAssertEqual(RankingBoard.ms.pool, .singles)
        XCTAssertEqual(RankingBoard.ws.pool, .singles)
        XCTAssertEqual(RankingBoard.md.pool, .doubles)
        XCTAssertEqual(RankingBoard.wd.pool, .doubles)
        XCTAssertEqual(RankingBoard.xd.pool, .mixed)
        // Le Général BCR est une moyenne : ni discipline ni division.
        XCTAssertNil(RankingBoard.om.pool)
        XCTAssertNil(RankingBoard.ow.pool)
    }

    func testNearbyPlayersComeFromTheProvinceList() throws {
        let list = try XCTUnwrap(MyRatingStore.nearbyList(try position(), pool: .singles))
        XCTAssertEqual(list.board, .ms)
        XCTAssertEqual(list.province, "QC")
        XCTAssertEqual(list.spot.rank, 17)
        XCTAssertEqual(list.spot.of, 161)
        // bcr_rankings_v1 refuse une page décalée sans l'instantané (invalid_input) : on repasse celui
        // de la position, pour que les rangs lus soient ceux de la même actualisation.
        XCTAssertEqual(list.snapshot, "2026-12-16T03:27:39.054158+00:00")
        // Discipline sans liste dans la réponse : rien à montrer.
        XCTAssertNil(MyRatingStore.nearbyList(try position(), pool: .mixed))
    }

    func testNearbyPlayersFallBackToCanadaWithoutProvinceRank() throws {
        let json = #"""
        {"province":null,"pools":[{"pool":"singles","board":"MS","state":"ranked"}],
         "positions":[{"board":"MS","scope":"canada","area":null,"age":null,"rank":40,"of":308}]}
        """#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let position = try decoder.decode(RankingPosition.self, from: Data(json.utf8))
        let list = try XCTUnwrap(MyRatingStore.nearbyList(position, pool: .singles))
        XCTAssertNil(list.province)
        XCTAssertEqual(list.spot.rank, 40)
    }

    func testNearbyWindowCentresThePlayerAndStaysFull() {
        // 40ᵉ sur 308 : rangs 37 à 43.
        XCTAssertEqual(MyRatingStore.nearbyOffset(rank: 40, of: 308), 36)
        // En tête de liste : rangs 1 à 7.
        XCTAssertEqual(MyRatingStore.nearbyOffset(rank: 1, of: 308), 0)
        XCTAssertEqual(MyRatingStore.nearbyOffset(rank: 3, of: 308), 0)
        // En bas de liste : rangs 302 à 308, toujours sept lignes.
        XCTAssertEqual(MyRatingStore.nearbyOffset(rank: 308, of: 308), 301)
        // Liste plus courte que la fenêtre, ou total inconnu.
        XCTAssertEqual(MyRatingStore.nearbyOffset(rank: 4, of: 5), 0)
        XCTAssertEqual(MyRatingStore.nearbyOffset(rank: 308, of: nil), 304)
    }
}
