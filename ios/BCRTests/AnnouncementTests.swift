import XCTest
@testable import BCR

/// Annonces « à la une » (migration 27) : lecture de l'accueil, liens, état et actions vus par
/// l'administrateur, contrôles du formulaire et champs envoyés. Fixtures tirées du contrat
/// `docs/annonces-accueil.md` (dev/backend).
final class AnnouncementTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }

    private func admin(state: String = "published", live: Bool? = true, startsAt: String = "2026-12-17T03:00:00.123456+00:00",
                       endsAt: String? = nil, publishedAt: String? = "2026-12-17T03:00:00+00:00") throws -> AdminAnnouncement {
        let ends = endsAt.map { "\"\($0)\"" } ?? "null"
        let published = publishedAt.map { "\"\($0)\"" } ?? "null"
        let liveText = live.map { $0 ? "true" : "false" } ?? "null"
        return try decode(AdminAnnouncement.self, """
        {"id":"00000000-0000-4000-8000-000000000001","state":"\(state)","title_fr":"Inscriptions ouvertes",
         "title_en":"Registration open","body_fr":"Le circuit d'hiver commence le 10 janvier.","body_en":null,
         "label_fr":"NOUVEAU","label_en":null,"link_kind":"event","link_target":"00000000-0000-4000-8000-0000000000aa",
         "pin":1,"starts_at":"\(startsAt)","ends_at":\(ends),"revision":3,
         "created_at":"2026-12-17T02:59:00.5+00:00","updated_at":"2026-12-17T03:00:00+00:00",
         "published_at":\(published),"live":\(liveText)}
        """)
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

    // MARK: Administration

    func testStatusSeenByTheAdmin() throws {
        let now = AnnouncementTime.parse("2026-12-20T00:00:00Z")!
        XCTAssertEqual(try admin(live: true).status(now: now), .live)
        XCTAssertEqual(try admin(live: false, startsAt: "2026-12-24T00:00:00Z").status(now: now), .scheduled)
        XCTAssertEqual(try admin(live: false, endsAt: "2026-12-18T00:00:00Z").status(now: now), .expired)
        XCTAssertEqual(try admin(state: "draft", live: false).status(now: now), .draft)
        XCTAssertEqual(try admin(state: "archived", live: false).status(now: now), .archived)
    }

    func testActionsFollowTheServerRules() throws {
        XCTAssertEqual(try admin(state: "draft", live: false, publishedAt: nil).actions, [.publish, .delete])
        // Un brouillon déjà publié une fois ne se supprime pas (`delete_denied`) : on l'archive.
        XCTAssertEqual(try admin(state: "draft", live: false).actions, [.publish, .archive])
        XCTAssertEqual(try admin().actions, [.unpublish, .archive])
        XCTAssertEqual(try admin(state: "archived", live: false).actions, [.publish, .unpublish])
    }

    func testDecodesTheAdminListAndTheLog() throws {
        let page = try decode(AdminAnnouncementPage.self, """
        {"ok":true,"total":1,"home_limit":10,"items":[{"id":"a","state":"draft","title_fr":"T","title_en":null,
         "body_fr":null,"body_en":null,"label_fr":null,"label_en":null,"link_kind":null,"link_target":null,"pin":null,
         "starts_at":"2026-12-17T03:00:00.000001+00:00","ends_at":null,"revision":1,"created_at":null,"updated_at":null,
         "published_at":null,"live":false}]}
        """)
        XCTAssertEqual(page.total, 1)
        XCTAssertEqual(page.homeLimit, 10)
        XCTAssertEqual(page.items.first?.revision, 1)

        let log = try decode(AnnouncementLog.self, """
        {"ok":true,"items":[{"action":"publish","revision":2,"actor":null,"at":"2026-12-17T03:00:00+00:00",
          "snapshot":{"id":"a","state":"published","title_fr":"T","starts_at":"2026-12-17T03:00:00+00:00","revision":2,"live":true}}]}
        """)
        XCTAssertEqual(log.items.first?.snapshot?.revision, 2)
        XCTAssertEqual(log.items.first?.snapshot?.state, "published")
    }

    func testFailureNamesTheFieldFromTheServer() {
        let refused = BCRError.refused(code: "link_unavailable",
                                       message: LocalizedMessage(fr: "Lien introuvable.", en: "Unknown link."),
                                       field: "link_target")
        let failure = AnnouncementFailure(refused)
        XCTAssertEqual(failure.field, .linkTarget)
        XCTAssertFalse(failure.conflict)
        XCTAssertTrue(AnnouncementFailure(BCRError.refused(code: "conflict", message: nil)).conflict)
        XCTAssertNil(AnnouncementFailure(BCRError.refused(code: "invalid_field", message: nil, field: "inconnu")).field)
    }

    // MARK: Formulaire

    func testCreationSendsOnlyTheFilledFields() {
        var draft = AnnouncementDraft()
        draft.titleFr = "  Inscriptions ouvertes "
        draft.bodyFr = "Le circuit d'hiver\ncommence le 10 janvier."
        draft.labelFr = "NOUVEAU"
        draft.titleEn = "Ignored while English is off"
        draft.linkKind = .event
        draft.linkTarget = "00000000-0000-4000-8000-0000000000AA"
        draft.pinned = true
        draft.pin = 2
        let fields = draft.fields(comparedTo: nil)
        XCTAssertEqual(fields, [
            "title_fr": .string("Inscriptions ouvertes"),
            "body_fr": .string("Le circuit d'hiver\ncommence le 10 janvier."),
            "label_fr": .string("NOUVEAU"),
            "link_kind": .string("event"),
            "link_target": .string("00000000-0000-4000-8000-0000000000aa"),
            "pin": .int(2),
        ])
    }

    func testScheduledCreationSendsItsDates() {
        var draft = AnnouncementDraft()
        draft.titleFr = "Programmée"
        draft.scheduled = true
        draft.startsAt = AnnouncementTime.parse("2027-01-01T05:00:00Z")!
        draft.ends = true
        draft.endsAt = AnnouncementTime.parse("2027-01-10T05:00:00Z")!
        let fields = draft.fields(comparedTo: nil)
        XCTAssertEqual(fields["starts_at"], .string("2027-01-01T05:00:00Z"))
        XCTAssertEqual(fields["ends_at"], .string("2027-01-10T05:00:00Z"))
    }

    func testEditingSendsOnlyTheChanges() throws {
        let original = AnnouncementDraft(try admin())
        XCTAssertTrue(original.english)
        XCTAssertTrue(original.scheduled)
        XCTAssertEqual(original.fields(comparedTo: original), [:])

        var edited = original
        edited.bodyFr = "   "
        edited.labelFr = "MAJ"
        XCTAssertEqual(edited.fields(comparedTo: original), ["body_fr": .null, "label_fr": .string("MAJ")])

        var monolingual = original
        monolingual.english = false
        XCTAssertEqual(monolingual.fields(comparedTo: original), ["title_en": .null])

        var unlinked = original
        unlinked.linkKind = nil
        unlinked.pinned = false
        unlinked.ends = true
        unlinked.endsAt = AnnouncementTime.parse("2027-01-10T05:00:00Z")!
        XCTAssertEqual(unlinked.fields(comparedTo: original), [
            "link_kind": .null, "link_target": .null, "pin": .null, "ends_at": .string("2027-01-10T05:00:00Z"),
        ])
    }

    func testLocalChecksMatchTheServer() {
        let now = AnnouncementTime.parse("2026-12-20T00:00:00Z")!
        var draft = AnnouncementDraft()
        XCTAssertEqual(draft.invalidField(now: now), .titleFr)
        draft.titleFr = String(repeating: "é", count: 80)
        XCTAssertNil(draft.invalidField(now: now))
        // Postgres compte les points de code : un « é » décomposé en vaut deux.
        draft.titleFr = String(repeating: "e\u{301}", count: 41)
        XCTAssertEqual(draft.invalidField(now: now), .titleFr)
        draft.titleFr = "Titre"

        draft.bodyFr = "Ligne 1\nLigne 2"
        XCTAssertNil(draft.invalidField(now: now))
        draft.labelFr = "A\tB"
        XCTAssertEqual(draft.invalidField(now: now), .labelFr)
        draft.labelFr = String(repeating: "x", count: 21)
        XCTAssertEqual(draft.invalidField(now: now), .labelFr)
        XCTAssertEqual(draft.remaining(.labelFr), -1)
        draft.labelFr = "NOUVEAU"

        draft.english = true
        draft.bodyEn = "Body without title"
        XCTAssertEqual(draft.invalidField(now: now), .titleEn)
        draft.english = false
        XCTAssertNil(draft.invalidField(now: now))

        draft.linkKind = .url
        draft.linkTarget = "http://example.org"
        XCTAssertEqual(draft.invalidField(now: now), .linkTarget)
        draft.linkTarget = "https://example.org"
        XCTAssertNil(draft.invalidField(now: now))
        draft.linkKind = .event
        draft.linkTarget = "123"
        XCTAssertEqual(draft.invalidField(now: now), .linkTarget)
        draft.linkTarget = ""
        XCTAssertEqual(draft.invalidField(now: now), .linkTarget)
        draft.linkKind = nil

        draft.ends = true
        draft.endsAt = AnnouncementTime.parse("2026-12-19T00:00:00Z")!
        XCTAssertEqual(draft.invalidField(now: now), .endsAt)
        draft.scheduled = true
        draft.startsAt = AnnouncementTime.parse("2026-12-01T00:00:00Z")!
        XCTAssertNil(draft.invalidField(now: now))
    }

    func testFieldsAreSentAsAJSONObject() throws {
        let params: [String: JSONValue] = ["p_fields": .object(["title_fr": "Titre", "ends_at": .null, "pin": 3])]
        let data = try JSONEncoder().encode(params)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]
        XCTAssertEqual(object?["p_fields"]?["title_fr"] as? String, "Titre")
        XCTAssertEqual(object?["p_fields"]?["pin"] as? Int, 3)
        XCTAssertTrue(object?["p_fields"]?["ends_at"] is NSNull)
    }
}
