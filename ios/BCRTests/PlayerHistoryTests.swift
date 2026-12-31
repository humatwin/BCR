import XCTest
@testable import BCR

/// Historique complet et face-à-face sur toutes les saisons (noms fictifs).
final class PlayerHistoryTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: Data(json.utf8))
    }

    private func match(_ id: String, event: String, title: String, side: String = "A", won: String = "true",
                       special: Bool = false, exact: Bool = true, page: Bool = false,
                       hour: String = "null", draw: String = "SD A",
                       a: [String] = ["Moi"], b: [String]) -> String {
        func players(_ names: [String]) -> String {
            names.map { #"{"id_bcr":"\#($0)","name":"\#($0)"}"# }.joined(separator: ",")
        }
        return """
        {"tournament":"\(event)","title":"\(title)","city":"Regina","day":"2019-01-12","day_exact":\(exact),"hour":\(hour),
         "match":"\(id)","discipline":"\(draw)","round":"Final","place":null,"side":"\(side)","won":\(won),"special":\(special),
         "games":[[21,15],[18,21],[21,19]],"together":false,"page":\(page),"kind":"singles","gender":"women","age":null,
         "sides":{"A":[\(players(a))],"B":[\(players(b))]}}
        """
    }

    func testSearchIgnoresAccentsCaseAndOrder() {
        XCTAssertTrue(NameSearch.matches("Éloïse Côté-Roy", query: "roy eloise"))
        XCTAssertTrue(NameSearch.matches("Éloïse Côté-Roy", query: "COTE-ROY"))
        XCTAssertFalse(NameSearch.matches("Éloïse Côté-Roy", query: "eloise tremblay"))
        XCTAssertFalse(NameSearch.matches("Éloïse Côté-Roy", query: "  "))
    }

    func testArchiveHeadToHeadKeepsSinglesOnly() throws {
        let reply = try decode(H2HArchiveDetail.self, """
        {"ok":true,"recent":true,"career":{"matches":40,"wins":30},"opponent_career":{"matches":10,"wins":5},
         "summary":{"singles":{"matches":1,"wins":1,"losses":0},"doubles":{"matches":1,"wins":0,"losses":1},
                    "together":{"matches":0,"wins":0,"losses":0}},
         "matches":[\(match("1", event: "E1", title: "Open", b: ["Rival"])),
                    \(match("2", event: "E1", title: "Open", a: ["Moi", "Ami"], b: ["Rival", "Autre"]))]}
        """)
        XCTAssertEqual(reply.recent, true)
        XCTAssertEqual(reply.singles.matches.map(\.match), ["1"])
        XCTAssertEqual(reply.singles.summary.wins, 1)
        XCTAssertEqual(reply.singles.career?.winRate, 75)
        XCTAssertNil(reply.singles.matches.first?.pageID)
        let opened = try decode(ArchiveMatch.self, match("ts-1", event: "E1", title: "Open", page: true, b: ["Rival"]))
        XCTAssertEqual(opened.pageID, "off-ts-1")
    }

    @MainActor
    func testHistoryGroupsByTournamentAndSearches() throws {
        let history = try decode(PlayerHistory.self, """
        {"ok":true,"recent":true,"id_bcr":"Moi","season":2018,
         "seasons":[{"season":2025,"label":"2025-2026","tournaments":4},{"season":2018,"label":"2018-2019","tournaments":2}],
         "matches":[\(match("1", event: "E1", title: "Open de Régina", b: ["Zoé Roy"])),
                    \(match("2", event: "E2", title: "Classique", side: "B", a: ["Lia Wu", "Ana Sol"], b: ["Moi", "Éva Côté"])),
                    \(match("3", event: "E1", title: "Open de Régina", won: "false", b: ["Lia Wu"])),
                    \(match("4", event: "E1", title: "Open de Régina", special: true, exact: false, b: ["Ana Sol"]))]}
        """)
        XCTAssertEqual(history.seasons.map(\.label), ["2025-2026", "2018-2019"])

        let all = PlayerHistory.tournaments(history.matches, query: "", player: "Moi")
        XCTAssertEqual(all.map(\.title), ["Open de Régina", "Classique"])
        XCTAssertEqual(all[0].matches.map(\.match), ["1", "3", "4"])
        // Le forfait est montré, jamais compté.
        XCTAssertEqual(all[0].group.wins, 1)
        XCTAssertEqual(all[0].group.losses, 1)

        func found(_ query: String) -> [String] {
            PlayerHistory.tournaments(history.matches, query: query, player: "Moi").flatMap { $0.matches.map(\.match) }
        }
        XCTAssertEqual(found("wu"), ["2", "3"])
        XCTAssertEqual(found("eva cote"), ["2"])
        XCTAssertEqual(found("regina"), ["1", "3", "4"])
        XCTAssertEqual(found("moi"), [])

        let doubles = all[1].matches[0]
        XCTAssertEqual(doubles.partner(of: "Moi")?.name, "Éva Côté")
        XCTAssertNil(doubles.partner(of: "Inconnu"))
        XCTAssertEqual(doubles.opponents.compactMap(\.name), ["Lia Wu", "Ana Sol"])
        XCTAssertEqual(doubles.ownGames.first, [15, 21])
        XCTAssertNotEqual(all[0].matches[2].dayText, all[0].matches[0].dayText)
    }

    func testSameDayMatchesFollowTheClock() throws {
        let json = [("demie", #""11:55 AM""#), ("midi", #""12:10 PM""#), ("finale", #""7:00 PM""#), ("sans", "null"), ("16e", #""9:25 AM""#)]
            .map { match($0.0, event: "E1", title: "Open", hour: $0.1, b: ["Rival"]) }.joined(separator: ",")
        let matches = try decode([ArchiveMatch].self, "[\(json)]")
        let shown = PlayerHistory.tournaments(matches, query: "", player: "Moi")
        XCTAssertEqual(shown.first?.matches.map(\.match), ["finale", "midi", "demie", "16e", "sans"])
    }

    func testDrawDetailNamesFlightsAndConsolations() throws {
        func detail(_ draw: String) throws -> String? {
            try decode(ArchiveMatch.self, match("1", event: "E1", title: "Open", draw: draw, b: ["Rival"])).drawDetail
        }
        XCTAssertEqual(try detail("XD - C Flight"), "C Flight")
        XCTAssertEqual(try detail("Conso SMB"), "Conso SMB")
        XCTAssertNil(try detail("XD"))
    }

    /// Les réponses des fonctions actuelles n'ont pas `recent` : elles ne passent jamais pour l'archive.
    func testCurrentListHasNoRecentFlag() throws {
        let list = try decode(H2HList.self, #"{"ok":true,"total":0,"opponents":[],"next_offset":null}"#)
        XCTAssertNil(list.recent)
    }
}
