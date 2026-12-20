import XCTest
@testable import BCR

/// Annonces « à la une » (migration 27) : lecture de l'accueil, liens et dates. Fixtures tirées
/// du contrat `docs/annonces-accueil.md` (dev/backend).
final class AnnouncementTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }

    // MARK: Accueil

    func testDecodesTheHomeContract() throws {
        let home = try decode(HomeAnnouncements.self, """
        {"ok":true,"locale":"fr","as_of":"2026-12-17T03:00:00Z","items":[
          {"id":"00000000-0000-4000-8000-000000000001","title":"Inscriptions ouvertes","body":"Le circuit d'hiver commence le 10 janvier.",
           "label":"NOUVEAU","locale":"fr","link":{"kind":"event","target":"00000000-0000-4000-8000-0000000000aa"},
           "pinned":true,"starts_at":"2026-12-17T03:00:00Z","ends_at":null},
          {"id":"00000000-0000-4000-8000-000000000002","title":"Sans lien","body":null,"label":null,"locale":"fr",
           "link":null,"pinned":false,"starts_at":"2026-12-16T03:00:00Z","ends_at":"2027-01-10T05:00:00Z"}]}
        """)
        XCTAssertEqual(home.items.count, 2)
        XCTAssertEqual(home.items[0].label, "NOUVEAU")
        XCTAssertEqual(home.items[0].pinned, true)
        XCTAssertEqual(home.items[0].destination, .event("00000000-0000-4000-8000-0000000000aa"))
        XCTAssertNil(home.items[1].destination)
        XCTAssertNil(home.items[1].body)
    }

    func testEmptyHomeKeepsTheDefaultCards() throws {
        let home = try decode(HomeAnnouncements.self, #"{"ok":true,"locale":"en","as_of":"2026-12-17T03:00:00Z","items":[]}"#)
        XCTAssertTrue(home.items.isEmpty)
    }

    func testLinksOpenOnlySafeDestinations() {
        XCTAssertEqual(AnnouncementDestination(kind: "url", target: "https://example.org/inscription"),
                       .web(URL(string: "https://example.org/inscription")!))
        XCTAssertNil(AnnouncementDestination(kind: "url", target: "http://example.org"))
        XCTAssertNil(AnnouncementDestination(kind: "url", target: "javascript:alert(1)"))
        XCTAssertNil(AnnouncementDestination(kind: "url", target: "https://exa mple.org"))
        XCTAssertEqual(AnnouncementDestination(kind: "player", target: " BCR-0001 "), .player("BCR-0001"))
        XCTAssertEqual(AnnouncementDestination(kind: "event", target: "00000000-0000-4000-8000-0000000000AA"),
                       .event("00000000-0000-4000-8000-0000000000aa"))
        XCTAssertNil(AnnouncementDestination(kind: "event", target: "pas-un-uuid"))
        XCTAssertNil(AnnouncementDestination(kind: "video", target: "x"))
        XCTAssertNil(AnnouncementDestination(kind: nil, target: nil))
    }

    // MARK: Dates

    func testReadsPostgresTimestamps() {
        let reference = Date(timeIntervalSince1970: 1_797_476_400) // 2026-12-17T03:00:00Z
        XCTAssertEqual(AnnouncementTime.parse("2026-12-17T03:00:00Z"), reference)
        XCTAssertEqual(AnnouncementTime.parse("2026-12-17T03:00:00+00:00"), reference)
        XCTAssertEqual(AnnouncementTime.parse("2026-12-16T22:00:00-05:00"), reference)
        XCTAssertEqual(AnnouncementTime.parse("2026-12-17T03:00:00.123456+00:00")!.timeIntervalSince(reference), 0.123, accuracy: 0.001)
        XCTAssertEqual(AnnouncementTime.parse("2026-12-17T03:00:00.5+00:00")!.timeIntervalSince(reference), 0.5, accuracy: 0.001)
        XCTAssertNil(AnnouncementTime.parse(nil))
        XCTAssertNil(AnnouncementTime.parse("hier"))
        XCTAssertEqual(AnnouncementTime.string(reference), "2026-12-17T03:00:00Z")
    }
}
