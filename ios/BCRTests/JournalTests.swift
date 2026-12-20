import XCTest
@testable import BCR

/// Journal BCR mensuel (migrations 44 et 45) : contrats publics, carte de l'accueil, mentions,
/// badge, « Ton mois en chiffres » et alerte de parution. Fixtures d'après `docs/journal-bcr.md`
/// (dev/backend), avec des noms et identifiants fictifs.
@MainActor
final class JournalTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }

    private let novemberName = #"{"fr":"novembre 2026","en":"November 2026"}"#

    // MARK: Mois

    func testMonthAcceptsOnlyTheFirstDay() {
        XCTAssertEqual(JournalMonth.normalized("2026-11-01"), "2026-11-01")
        XCTAssertNil(JournalMonth.normalized("2026-11-02"))
        XCTAssertNil(JournalMonth.normalized("2026-13-01"))
        XCTAssertNil(JournalMonth.normalized("novembre"))
        XCTAssertNil(JournalMonth.normalized(nil))
    }

    func testAlertItemRoundTrip() {
        let item = JournalMonth.alertItem("2026-11-01")
        XCTAssertEqual(item, "journal:2026-11-01")
        XCTAssertEqual(JournalMonth.fromAlertItem(item), "2026-11-01")
        // Une annonce (UUID) n'ouvre jamais le Journal.
        XCTAssertNil(JournalMonth.fromAlertItem("00000000-0000-4000-8000-000000000001"))
        XCTAssertNil(JournalMonth.fromAlertItem("journal:2026-11-15"))
    }

    // MARK: Accueil

    func testEmptyHomeShowsNothing() throws {
        let home = try decode(JournalHome.self, #"{"ok":true,"next":null,"latest":null}"#)
        XCTAssertEqual(home.card, .none)
        XCTAssertNil(home.monthToOpen(alreadyOpened: nil))
    }

    func testCountdownBeforePublication() throws {
        let home = try decode(JournalHome.self, """
        {"ok":true,"next":{"month":"2026-12-01","month_name":{"fr":"décembre 2026","en":"December 2026"},
          "publish_at":"2027-01-02T00:00:00+00:00","days_left":3,
          "countdown":{"fr":"Le Journal de décembre paraît dans 3 jours","en":"The December Journal comes out in 3 days"}},
         "latest":{"month":"2026-11-01","month_name":\(novemberName),"title":{"fr":"Le Journal BCR · novembre 2026","en":"The BCR Journal · November 2026"},
          "published_at":"2026-12-02T00:00:00+00:00","fresh":false,"cover":null}}
        """)
        guard case .countdown(let next, let latest) = home.card else { return XCTFail("compte à rebours attendu") }
        XCTAssertEqual(next.daysLeft, 3)
        XCTAssertEqual(next.countdown.text(english: false), "Le Journal de décembre paraît dans 3 jours")
        XCTAssertEqual(latest?.month, "2026-11-01")
        XCTAssertNil(home.monthToOpen(alreadyOpened: nil))
    }

    func testFreshEditionOpensOnceOnTheCover() throws {
        let home = try decode(JournalHome.self, """
        {"ok":true,"next":null,"latest":{"month":"2026-11-01","month_name":\(novemberName),
          "title":{"fr":"Le Journal BCR · novembre 2026","en":"The BCR Journal · November 2026"},
          "published_at":"2026-12-02T00:00:00+00:00","fresh":true,
          "cover":{"player":{"id_bcr":"BCR-test-1","name":"Camille Exemple"},"clip":null,
                   "caption":{"fr":"Trois titres en un mois","en":"Three titles in a month"}}}}
        """)
        guard case .fresh(let latest) = home.card else { return XCTFail("édition fraîche attendue") }
        XCTAssertEqual(latest.cover?.player?.name, "Camille Exemple")
        XCTAssertNil(latest.cover?.clip)
        XCTAssertEqual(home.monthToOpen(alreadyOpened: nil), "2026-11-01")
        XCTAssertEqual(home.monthToOpen(alreadyOpened: "2026-10-01"), "2026-11-01")
        XCTAssertNil(home.monthToOpen(alreadyOpened: "2026-11-01"))
    }

    func testOlderEditionIsAQuietRow() throws {
        let home = try decode(JournalHome.self, """
        {"ok":true,"next":null,"latest":{"month":"2026-11-01","month_name":\(novemberName),
          "title":{"fr":"Titre","en":null},"published_at":"2026-12-02T00:00:00+00:00","fresh":false,"cover":null}}
        """)
        guard case .latest(let latest) = home.card else { return XCTFail("ligne attendue") }
        XCTAssertEqual(latest.title.text(english: true), "Titre")
    }

    // MARK: Édition

    private var editionJSON: String {
        """
        {"ok":true,"edition":{"month":"2026-11-01","month_name":\(novemberName),
          "title":{"fr":"Le Journal BCR · novembre 2026","en":"The BCR Journal · November 2026"},
          "intro":null,"publish_at":"2026-12-02T00:00:00+00:00","matches":1903,"cover":null,
          "rankings":{"elite":[{"id":"ranking:canada:-:all:MS","board":"MS","scope":"canada","area":null,"age":null,
              "as_of":"2026-12-20","total":319,"board_name":{"fr":"Simple messieurs","en":"Men's singles"},
              "place":{"fr":"au Canada","en":"in Canada"},
              "items":[{"rank":1,"name":"Alex Exemple","id_bcr":"BCR-test-2","players":[{"id_bcr":"BCR-test-2","name":"Alex Exemple"}],
                        "province":"QC","movement":"same","previous_rank":1}]}],
            "provinces":[{"area":"QC","place":{"fr":"au Québec","en":"in Quebec"},"lists":[]}],
            "ages":[{"age":"U13","lists":[]}]},
          "mentions":[
            {"id":"mention:most_active:1","type":"most_active","title":{"fr":"Joueur le plus actif","en":"Most active player"},
             "rank":1,"players":[{"id_bcr":"BCR-test-3","name":"Sam Exemple"}],"value":39,
             "detail":{"fr":"39 matchs, 30 victoires","en":"39 matches, 30 wins"},
             "caption":{"fr":"Un mois chargé","en":"A busy month"}},
            {"id":"mention:closest_match:1","type":"closest_match","title":{"fr":"Match le plus serré","en":"Closest match"},
             "rank":1,"value":6,"games":[[17,15],[15,17],[18,16]],"winner":"A",
             "match":{"day":"2026-11-22","draw":"GD U17","event":"00000000-0000-4000-8000-0000000000aa","match":"off-ts-test",
                      "event_title":"Tournoi exemple"},
             "detail":{"fr":"17-15, 15-17, 18-16 · GD U17","en":"17-15, 15-17, 18-16 · GD U17"},
             "players":[{"id_bcr":"BCR-a1","name":"A Un"},{"id_bcr":"BCR-a2","name":"A Deux"},
                        {"id_bcr":"BCR-b1","name":"B Un"},{"id_bcr":"BCR-b2","name":"B Deux"}]},
            {"id":"mention:most_active:2","type":"most_active","title":{"fr":"Joueur le plus actif","en":"Most active player"},
             "rank":2,"players":[{"id_bcr":"BCR-test-4","name":"Lou Exemple"},null],"value":31,
             "detail":{"fr":"31 matchs","en":"31 matches"}},
            {"id":"mention:broken","type":"first_win"}],
          "highlights":[{"id":"highlight:00000000-0000-4000-8000-0000000000c1","clip":{"clip_id":"00000000-0000-4000-8000-0000000000c1",
              "kind":{"code":"smash","fr":"Smash","en":"Smash"},"title":{"fr":"Smash · Sam Exemple","en":"Smash · Sam Exemple"},
              "caption":null,"duration_ms":8000,"players":[]},"caption":{"fr":"Le smash du mois"}},
            {"id":"highlight:gone","clip":null}]}}
        """
    }

    func testDecodesThePublishedEdition() throws {
        let edition = try decode(JournalEditionResponse.self, editionJSON).edition
        XCTAssertEqual(edition.month, "2026-11-01")
        XCTAssertEqual(edition.matches, 1903)
        XCTAssertNil(edition.cover)
        XCTAssertNil(edition.intro)
        XCTAssertEqual(edition.rankings.elite.first?.items.first?.idBcr, "BCR-test-2")
        XCTAssertEqual(edition.rankings.elite.first?.boardName.text(english: false), "Simple messieurs")
        XCTAssertEqual(edition.rankings.provinces.first?.key, "QC")
        XCTAssertEqual(edition.rankings.ages.first?.key, "U13")
        // La mention illisible est écartée sans perdre les autres.
        XCTAssertEqual(edition.mentions.map(\.id), ["mention:most_active:1", "mention:closest_match:1", "mention:most_active:2"])
        XCTAssertEqual(edition.mentions[0].caption?.text(english: false), "Un mois chargé")
        // Une entrée nulle dans les joueurs est ignorée.
        XCTAssertEqual(edition.mentions[2].players.map(\.idBcr), ["BCR-test-4"])
        // Un moment fort retiré (clip nul) n'est pas affiché.
        XCTAssertEqual(edition.highlights.map(\.id), ["highlight:00000000-0000-4000-8000-0000000000c1"])
        XCTAssertEqual(edition.highlights.first?.caption?.text(english: true), "Le smash du mois")
    }

    func testMentionsAreGroupedByTypeInServerOrder() throws {
        let edition = try decode(JournalEditionResponse.self, editionJSON).edition
        let groups = edition.mentionGroups
        XCTAssertEqual(groups.map(\.type), ["most_active", "closest_match"])
        XCTAssertEqual(groups[0].mentions.map(\.rank), [1, 2])
    }

    func testClosestMatchSplitsBothSides() throws {
        let edition = try decode(JournalEditionResponse.self, editionJSON).edition
        let match = try XCTUnwrap(edition.mentions.first { $0.type == "closest_match" })
        let sides = try XCTUnwrap(match.sides)
        XCTAssertEqual(sides.a.map(\.idBcr), ["BCR-a1", "BCR-a2"])
        XCTAssertEqual(sides.b.map(\.idBcr), ["BCR-b1", "BCR-b2"])
        XCTAssertEqual(match.winner, "A")
        XCTAssertEqual(BCRFormat.games(match.games ?? []), "17-15 · 15-17 · 18-16")
        XCTAssertEqual(match.match?.event, "00000000-0000-4000-8000-0000000000aa")
        // Une mention d'un joueur n'a pas de côtés.
        XCTAssertNil(edition.mentions[0].sides)
    }

    func testMissingEditionIsAnEmptyStateNotAnError() {
        XCTAssertTrue(JournalAPI.isMissing(.refused(code: "not_found", message: nil)))
        XCTAssertTrue(JournalAPI.isMissing(.refused(code: "player_unavailable", message: nil)))
        XCTAssertFalse(JournalAPI.isMissing(.offline))
        XCTAssertFalse(JournalAPI.isMissing(.refused(code: "rate_limited", message: nil)))
    }

    // MARK: Archive et badge

    func testDecodesArchiveAndBadges() throws {
        let archive = try decode(ItemsResponse<JournalArchiveItem>.self, """
        {"ok":true,"items":[{"month":"2026-11-01","month_name":\(novemberName),
          "title":{"fr":"Le Journal BCR · novembre 2026","en":"The BCR Journal · November 2026"},
          "published_at":"2026-12-02T00:00:00+00:00","cover":null}]}
        """)
        XCTAssertEqual(archive.items.map(\.id), ["2026-11-01"])

        let badges = try decode(ItemsResponse<JournalAppearance>.self, """
        {"ok":true,"items":[{"month":"2026-11-01","month_name":\(novemberName),"cover":false,
          "mentions":[{"fr":"Joueur le plus actif","en":"Most active player"}],"rankings":2,
          "badge":{"fr":"Dans le Journal de novembre 2026","en":"In the November 2026 Journal"}}]}
        """)
        XCTAssertEqual(badges.items.first?.badge.text(english: false), "Dans le Journal de novembre 2026")
        XCTAssertEqual(badges.items.first?.rankings, 2)
    }

    // MARK: Ton mois en chiffres

    func testDecodesPersonalMonth() throws {
        let personal = try decode(JournalPersonal.self, """
        {"ok":true,"month":"2026-11-01","month_name":\(novemberName),
          "player":{"id_bcr":"BCR-test-3","name":"Sam Exemple"},
          "stats":{"matches":12,"wins":9,"losses":3,"tournaments":2,"games_won":19,"games_lost":8},
          "ratings":[{"pool":"singles","rating":1571,"change":42,"provisional":false},
                     {"pool":"doubles","rating":1302.4,"change":null,"provisional":true}],
          "best_highlight":null,
          "headline":{"rank":1,"of":40,"label":{"fr":"#1 au Québec","en":"#1 in Quebec"},
                      "detail":{"fr":"Simple messieurs · Classement BCR","en":"Men's singles · BCR ranking"}},
          "in_journal":true}
        """)
        XCTAssertTrue(personal.inJournal)
        XCTAssertEqual(personal.stats?.matches, 12)
        XCTAssertEqual(personal.stats?.gamesWon, 19)
        XCTAssertEqual(personal.stats?.winRate, 75)
        XCTAssertEqual(personal.ratings.map(\.pool), ["singles", "doubles"])
        XCTAssertNil(personal.ratings[1].change)
        XCTAssertEqual(personal.headline?.label.text(english: false), "#1 au Québec")
        XCTAssertNil(personal.bestHighlight)
    }

    func testPersonalMonthWithoutMatches() throws {
        let personal = try decode(JournalPersonal.self, """
        {"ok":true,"month":"2026-11-01","month_name":\(novemberName),"player":{"id_bcr":"BCR-x","name":"X"},
          "stats":{"matches":0,"wins":0,"losses":0,"tournaments":0,"games_won":0,"games_lost":0},
          "ratings":[],"best_highlight":null,"headline":null,"in_journal":false}
        """)
        XCTAssertEqual(personal.stats?.matches, 0)
        XCTAssertNil(personal.stats?.winRate)
        XCTAssertFalse(personal.inJournal)
    }

    func testRatingChangeIsSignedAndRounded() {
        XCTAssertEqual(JournalPersonal.change(41.6), "+42")
        XCTAssertEqual(JournalPersonal.change(-8.2), "−8")
        XCTAssertEqual(JournalPersonal.change(0.3), "0")
        XCTAssertNil(JournalPersonal.change(nil))
    }

    // MARK: Alerte de parution

    private func latest(_ month: String, fresh: Bool) throws -> JournalHome.Latest {
        try decode(JournalHome.Latest.self, """
        {"month":"\(month)","month_name":\(novemberName),"title":{"fr":"T","en":"T"},"published_at":null,"fresh":\(fresh),"cover":null}
        """)
    }

    func testFirstReadInitialisesWithoutAlerting() throws {
        var history = AlertHistory()
        XCTAssertNil(history.newJournal(try latest("2026-11-01", fresh: true)))
        XCTAssertEqual(history.journal, "2026-11-01")
        // Même édition : rien.
        XCTAssertNil(history.newJournal(try latest("2026-11-01", fresh: true)))
        // Nouvelle édition fraîche : une alerte.
        XCTAssertEqual(history.newJournal(try latest("2026-12-01", fresh: true)), "2026-12-01")
        XCTAssertEqual(history.journal, "2026-12-01")
    }

    func testFirstEverEditionIsAnnounced() throws {
        var history = AlertHistory()
        XCTAssertNil(history.newJournal(nil))
        XCTAssertEqual(history.journal, "")
        XCTAssertEqual(history.newJournal(try latest("2026-11-01", fresh: true)), "2026-11-01")
    }

    func testStaleEditionIsNotAnnounced() throws {
        var history = AlertHistory()
        history.journal = "2026-10-01"
        XCTAssertNil(history.newJournal(try latest("2026-11-01", fresh: false)))
        XCTAssertEqual(history.journal, "2026-11-01")
    }
}
