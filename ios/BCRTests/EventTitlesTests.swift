import XCTest
@testable import BCR

@MainActor
final class EventTitlesTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: Data(json.utf8))
    }

    private func match(_ tournament: String?) throws -> TimelineEntry {
        let id = tournament.map { "\"\($0)\"" } ?? "null"
        return try decode(TimelineEntry.self, #"{"type":"match","day":"2026-12-20","tournament":\#(id)}"#)
    }

    func testEachUnknownTournamentIsAskedOnce() throws {
        let rating = try decode(TimelineEntry.self, #"{"type":"rating","week":"2026-12-14","pool":"singles","rating":1500}"#)
        let timeline = [try match("T-1"), rating, try match("T-2"), try match("T-1"), try match(nil), try match("T-3")]
        XCTAssertEqual(EventTitles.unknown(in: timeline, known: ["T-2": "Connu"]), ["T-1", "T-3"])
    }

    func testAPageOfTournamentsIsOneCall() async throws {
        let page = try decode(EventTitleList.self, #"""
        {"ok":true,"items":[{"id":"T-1","title":"Omnium de Montréal"},{"id":"T-2","title":"ABC 1"}]}
        """#)
        var requests: [[String]] = []
        let titles = await EventTitles.load(["T-1", "T-2", "T-3"]) { ids in
            requests.append(ids)
            return page
        }
        XCTAssertEqual(requests, [["T-1", "T-2", "T-3"]])
        // Un tournoi sans nom reste inconnu.
        XCTAssertEqual(titles, ["T-1": "Omnium de Montréal", "T-2": "ABC 1"])
    }

    func testNothingUnknownMeansNoCall() async {
        var requests = 0
        let titles = await EventTitles.load([]) { _ in
            requests += 1
            return EventTitleList(items: [])
        }
        XCTAssertEqual(requests, 0)
        XCTAssertTrue(titles.isEmpty)
    }

    func testAFailedBatchDoesNotLoseTheOthers() async {
        let ids = (0..<150).map { "T-\($0)" }
        var sizes: [Int] = []
        let titles = await EventTitles.load(ids) { batch in
            sizes.append(batch.count)
            if sizes.count == 1 { throw BCRError.offline }
            return EventTitleList(items: batch.map { EventTitle(id: $0, title: "Nom \($0)") })
        }
        XCTAssertEqual(sizes, [100, 50])
        XCTAssertEqual(titles.count, 50)
        XCTAssertEqual(titles["T-149"], "Nom T-149")
    }
}
