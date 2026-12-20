import XCTest
@testable import BCR

@MainActor
final class PlayerPreferencesTests: XCTestCase {
    private func profile(_ id: String, mixedTier: Int) throws -> PlayerProfile {
        let json = #"""
        {"id_bcr":"\#(id)","name":"Exemple","ratings":[
         {"pool":"singles","rating":1800,"division":{"tier":5,"name":{"fr":"Diamant"}}},
         {"pool":"mixed","rating":1980,"division":{"tier":\#(mixedTier),"name":{"fr":"Exemple"}}}]}
        """#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(PlayerProfile.self, from: Data(json.utf8))
    }

    func testEliteInOnePoolHighlightsOnlyThatIDUntilDemotion() throws {
        let directory = EliteDirectory()
        let first = directory.status(for: "BCR-A")
        directory.record(try profile("BCR-A", mixedTier: 6))
        directory.record(try profile("BCR-B", mixedTier: 5))
        XCTAssertTrue(first.isElite)
        XCTAssertFalse(directory.status(for: "BCR-B").isElite)
        directory.record(try profile("BCR-A", mixedTier: 5))
        XCTAssertFalse(first.isElite)
    }

    func testRankAloneCannotGrantOrRemoveElite() throws {
        let directory = EliteDirectory()
        let profile = try profile("BCR-A", mixedTier: 6)
        let row = RankingItem(rank: 1, previousRank: nil, movement: nil, idBcr: profile.idBcr,
                              name: profile.name, province: nil, rating: 2100, uncertainty: nil,
                              matches: nil, lastWeek: nil, division: nil)
        directory.record(rankings: [row])
        XCTAssertFalse(directory.status(for: row.id).isElite)
        directory.record(profile)
        directory.record(rankings: [row])
        XCTAssertTrue(directory.status(for: row.id).isElite)
        directory.record(PlayerProfile(idBcr: row.id, name: row.name, kind: nil, fields: nil, ratings: nil))
        XCTAssertFalse(directory.status(for: row.id).isElite)
    }

    func testVisibleNamesShareOneRequestAndIgnoreAnOlderResponse() async throws {
        let elite = try profile("BCR-1", mixedTier: 6)
        let demoted = try profile("BCR-1", mixedTier: 5)
        var requests = 0
        var continuation: CheckedContinuation<PlayerProfile, Never>?
        let directory = EliteDirectory { _ in
            requests += 1
            return await withCheckedContinuation { continuation = $0 }
        }
        let first = Task { await directory.watch(elite.idBcr) }
        let second = Task { await directory.watch(elite.idBcr) }
        defer { first.cancel(); second.cancel() }
        for _ in 0..<100 where continuation == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(requests, 1)
        directory.record(demoted)
        continuation?.resume(returning: elite)
        await Task.yield()
        XCTAssertFalse(directory.status(for: elite.idBcr).isElite)
    }

    func testFavoritesSurviveRelaunchAndNeverCrossAccounts() throws {
        let suite = "bcr.tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = FavoritesStore(defaults: defaults)
        let alice = UUID(), bob = UUID()
        original.activate(.guest)
        original.toggle(id: "BCR-1", name: "Exemple")
        original.toggle(id: "BCR-2", name: "Exemple")
        original.toggle(id: "BCR-1", name: "Exemple")
        original.activate(.account(alice))
        XCTAssertTrue(original.players.isEmpty)
        original.toggle(id: "BCR-3", name: "Exemple")
        original.deactivate()
        XCTAssertTrue(original.players.isEmpty)

        let restored = FavoritesStore(defaults: defaults)
        restored.activate(.account(bob))
        XCTAssertTrue(restored.players.isEmpty)
        restored.toggle(id: "BCR-4", name: "Exemple")
        restored.activate(.account(alice))
        XCTAssertEqual(restored.players.map(\.id), ["BCR-3"])
        restored.erase()
        restored.activate(.account(alice))
        XCTAssertTrue(restored.players.isEmpty)
        restored.activate(.account(bob))
        XCTAssertEqual(restored.players.map(\.id), ["BCR-4"])
        restored.activate(.guest)
        XCTAssertEqual(restored.players.map(\.id), ["BCR-2"])
        restored.erase()
        restored.activate(.guest)
        XCTAssertTrue(restored.players.isEmpty)
    }

    func testTournamentFavoritesAreLocalSearchableAndIndependentOfPlayers() throws {
        let suite = "bcr.tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = FavoritesStore.Owner.account(UUID())
        let first = EventSummary(id: UUID().uuidString, title: "Québec", startsOn: "2026-12-19", endsOn: nil)
        let second = EventSummary(id: UUID().uuidString, title: first.title, startsOn: nil, endsOn: nil)
        let original = FavoritesStore(defaults: defaults)
        original.activate(.guest)
        original.toggle(event: first)
        original.toggle(event: second)
        original.toggle(id: first.id, name: "Exemple")
        XCTAssertEqual(original.events(matching: " quebec "), [second, first])
        XCTAssertTrue(original.events(matching: "Montréal").isEmpty)
        original.toggle(event: first)
        XCTAssertTrue(original.contains(first.id))
        original.activate(account)
        XCTAssertTrue(original.events.isEmpty)
        original.toggle(event: first)
        original.deactivate()
        XCTAssertTrue(original.events.isEmpty)

        let restored = FavoritesStore(defaults: defaults)
        restored.activate(account)
        XCTAssertEqual(restored.events, [first])
        restored.erase()
        restored.activate(account)
        XCTAssertTrue(restored.events.isEmpty)
        restored.activate(.guest)
        XCTAssertEqual(restored.events, [second])
        restored.erase()
        restored.activate(.guest)
        XCTAssertTrue(restored.events.isEmpty)
    }

    func testTournamentHeaderLinksOnlyBySourceUUID() {
        let id = UUID().uuidString.lowercased()
        XCTAssertEqual(TournamentGroup(id: id, index: 1, matches: []).destination, .eventLink(id: id))
        XCTAssertNil(TournamentGroup(id: nil, index: 2, matches: []).destination)
        XCTAssertNil(TournamentGroup(id: "Québec", index: 3, matches: []).destination)
    }

    func testLegacyFavoritesOnlyMigrateToRestoredSession() throws {
        let suite = "bcr.tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(#"[{"id":"BCR-1","name":"Exemple"}]"#.utf8), forKey: "bcr.favorites")
        let store = FavoritesStore(defaults: defaults)
        store.activate(.guest)
        XCTAssertTrue(store.players.isEmpty)
        store.activate(.account(UUID()), restoreLegacy: true)
        XCTAssertTrue(store.contains("BCR-1"))
        XCTAssertNil(defaults.data(forKey: "bcr.favorites"))
        store.activate(.account(UUID()), restoreLegacy: true)
        XCTAssertTrue(store.players.isEmpty)
    }

    func testEraseReportsTargetsOnlyRequestedAccountAndBothArchives() throws {
        let user = UUID(), other = UUID()
        defer { try? AnalystArchive.erase(subject: user); try? AnalystArchive.erase(subject: other) }
        let files = try [AnalystAPI(subject: user, base: nil),
                         AnalystAPI(subject: user, base: URL(string: "https://example.test")),
                         AnalystAPI(subject: other, base: nil)].map { api in
            try AnalystArchive().save(api)
            return try AnalystArchive.file(api)
        }
        try AnalystArchive.erase(subject: user)
        try AnalystArchive.erase(subject: user)
        XCTAssertEqual(files.map { FileManager.default.fileExists(atPath: $0.path) }, [false, false, true])
    }

    func testEraseUsageRemovesConsentAndLocalIdentifier() throws {
        let suite = "bcr.tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "bcr.usage.consent")
        defaults.set(UUID().uuidString, forKey: "bcr.usage.guest")
        defaults.set(Date(), forKey: "bcr.usage.since")
        let tracker = UsageTracker(defaults: defaults)
        tracker.erase()
        XCTAssertFalse(tracker.consent)
        XCTAssertTrue(defaults.persistentDomain(forName: suite)?.isEmpty ?? true)
    }
}
