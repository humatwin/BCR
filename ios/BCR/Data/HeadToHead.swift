import Foundation

// Face-à-face (H2H), ouvert aux invités comme les matchs. `bcr_head_to_head_v2` (migration 73) couvre toutes
// les saisons ; tant que le serveur ne l'a pas, `bcr_head_to_head_v1` (migration 23) répond (voir `Archive`).
// Simple seulement (décision du propriétaire) : bilan, carrière et matchs ne comptent que le simple.

/// Bilan de carrière d'un joueur : matchs validés et victoires.
struct CareerRecord: Decodable, Sendable, Hashable {
    let matches: Int
    let wins: Int

    var winRate: Int? { GameScore.winRate(wins: wins, matches: matches) }
}

/// Un adversaire rencontré, avec le bilan du joueur contre lui.
struct H2HOpponent: Decodable, Sendable, Hashable, Identifiable {
    let idBcr: String
    let name: String
    let matches: Int
    let wins: Int
    let losses: Int
    let lastDay: String?

    var id: String { idBcr }
}

/// Liste des adversaires d'un joueur, paginée.
struct H2HList: Decodable, Sendable, ArchiveReply {
    var recent: Bool? = nil
    let career: CareerRecord?
    let opponents: [H2HOpponent]
    let total: Int?
    let nextOffset: Int?
}

/// Deux joueurs face à face : bilan, carrière de chacun et matchs disputés l'un contre l'autre.
struct H2HDetail: Decodable, Sendable {
    struct Summary: Decodable, Sendable {
        let matches: Int
        let wins: Int
        let losses: Int
        let gamesWon: Int?
        let gamesLost: Int?
    }

    struct Match: Decodable, Sendable, Identifiable {
        let tournament: String?
        let title: String?
        let day: String
        let match: String
        let discipline: String?
        let kind: String?
        let gender: String?
        let age: String?
        /// Côté du joueur de la fiche (A ou B).
        let side: String?
        let won: Bool?
        /// Manches dans l'ordre de la source : `[A, B]`.
        let games: [[Int]]?
        let sides: MatchSheet.Sides
        /// Champs de l'archive, absents de `bcr_head_to_head_v1`.
        var round: String? = nil
        /// Heure publiée par la source, par exemple « 7:00 PM ».
        var hour: String? = nil
        /// Forfait ou abandon : montré, jamais compté dans un bilan.
        var special: Bool? = nil
        /// Faux quand la source ne publie que les dates du tournoi.
        var dayExact: Bool? = nil
        /// Faux quand la fiche du match n'existe pas (anciens matchs).
        var page: Bool? = nil

        var id: String { "\(tournament ?? "")-\(day)-\(match)" }

        /// Identifiant attendu par la fiche du match ; nil si elle n'existe pas. L'archive (`page` présent)
        /// donne la référence sans son préfixe « off- », `bcr_head_to_head_v1` l'identifiant complet.
        var pageID: String? {
            guard let page else { return match }
            return page ? MatchStore.officialPrefix + match : nil
        }
    }

    let career: CareerRecord?
    let opponentCareer: CareerRecord?
    let summary: Summary
    let matches: [Match]

    /// Discipline la plus jouée entre les deux : sert à choisir la cote BCR comparée.
    var mainPool: RatingPool {
        let counts = Dictionary(grouping: matches.compactMap(\.kind), by: { $0 }).mapValues(\.count)
        let played = RatingPool.allCases.filter { (counts[$0.rawValue] ?? 0) > 0 }
        // À égalité, l'ordre simple, double, mixte départage.
        return played.max { (counts[$0.rawValue] ?? 0) < (counts[$1.rawValue] ?? 0) } ?? .singles
    }
}

/// Réponse de `bcr_head_to_head_v2` pour deux joueurs. Elle contient aussi les doubles ; on garde le simple.
struct H2HArchiveDetail: Decodable, Sendable, ArchiveReply {
    struct Summary: Decodable, Sendable { let singles: H2HDetail.Summary }

    var recent: Bool? = nil
    let career: CareerRecord?
    let opponentCareer: CareerRecord?
    let summary: Summary
    let matches: [H2HDetail.Match]

    var singles: H2HDetail {
        H2HDetail(career: career, opponentCareer: opponentCareer, summary: summary.singles,
                  matches: matches.filter { $0.sides.a.count == 1 && $0.sides.b.count == 1 })
    }
}

/// Adversaires d'un joueur, pour l'onglet H2H de la fiche : les plus fréquents, puis une recherche
/// par nom pour tous les autres.
@MainActor
final class H2HListStore: ObservableObject {
    /// Adversaires les plus fréquents, dans l'ordre du serveur.
    @Published private(set) var frequent: [H2HOpponent] = []
    @Published private(set) var total = 0
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var results: [H2HOpponent] = []
    @Published private(set) var searchPhase = LoadPhase.idle
    @Published private(set) var nextOffset: Int?
    @Published private(set) var loadingMore = false

    static let frequentCount = 10
    static let pageSize = 30

    let playerID: String
    private var query = ""
    private var generation = 0
    /// Source de la liste affichée : une même liste ne mélange jamais les deux fonctions.
    private var archived = false
    /// Tous les adversaires, lus une seule fois, quand le serveur ne sait pas encore chercher.
    private var everyone: [H2HOpponent]?

    init(playerID: String) { self.playerID = playerID }

    /// La recherche n'apparaît que s'il reste des adversaires hors de la liste.
    var searchable: Bool { total > frequent.count }

    /// La lecture continue si on change d'onglet : la liste est prête au retour.
    func loadIfNeeded() async {
        if phase == .idle { await Task { await load() }.value }
    }

    /// Fiche tirée pour actualiser : la liste est relue à son prochain affichage.
    func reset() { phase = .idle }

    func load() async {
        phase = .loading
        everyone = nil
        do {
            let page: H2HList
            if let archive = try await archivePage(query: nil, limit: Self.frequentCount, offset: 0) {
                archived = true
                page = archive
            } else {
                archived = false
                page = try await currentPage(limit: Self.frequentCount, offset: 0)
            }
            frequent = page.opponents
            total = page.total ?? page.opponents.count
            phase = .loaded
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = .failed(BCRError.from(error).text)
        }
    }

    func search(_ raw: String) async {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self.query = query
        generation += 1
        let current = generation
        results = []
        nextOffset = nil
        guard query.count >= 2 else {
            searchPhase = .idle
            return
        }
        searchPhase = .loading
        do {
            if archived {
                guard let page = try await archivePage(query: query, limit: Self.pageSize, offset: 0) else {
                    throw BCRError.format
                }
                guard current == generation else { return }
                results = page.opponents
                nextOffset = page.nextOffset
            } else {
                let all = try await readEveryone()
                guard current == generation else { return }
                results = all.filter { NameSearch.matches($0.name, query: query) }
            }
            searchPhase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            searchPhase = .failed(BCRError.from(error).text)
        }
    }

    func loadMore() async {
        guard let offset = nextOffset, !loadingMore else { return }
        let current = generation
        loadingMore = true
        defer { loadingMore = false }
        // En cas d'échec, la liste déjà lue reste affichée et « Voir plus » permet de réessayer.
        guard let page = try? await archivePage(query: query, limit: Self.pageSize, offset: offset),
              current == generation else { return }
        let known = Set(results.map(\.id))
        results += page.opponents.filter { !known.contains($0.id) }
        nextOffset = page.nextOffset
    }

    private func readEveryone() async throws -> [H2HOpponent] {
        if let everyone { return everyone }
        var all: [H2HOpponent] = []
        var offset: Int? = 0
        while let start = offset {
            try Task.checkCancellation()
            let page = try await currentPage(limit: 50, offset: start)
            all += page.opponents
            offset = page.nextOffset.flatMap { $0 > start ? $0 : nil }
        }
        everyone = all
        return all
    }

    private func currentPage(limit: Int, offset: Int) async throws -> H2HList {
        try await BCRClient.shared.call("bcr_head_to_head_v1", [
            "p_player": .string(playerID), "p_limit": .int(limit), "p_offset": .int(offset),
        ])
    }

    private func archivePage(query: String?, limit: Int, offset: Int) async throws -> H2HList? {
        try await Archive.call("bcr_head_to_head_v2", [
            "p_player": .string(playerID), "p_kind": .string("singles"), "p_query": .optional(query),
            "p_limit": .int(limit), "p_offset": .int(offset),
        ])
    }
}

/// Un face-à-face : le bilan entre deux joueurs, et leurs fiches pour comparer leurs cotes.
@MainActor
final class H2HDetailStore: ObservableObject {
    @Published private(set) var detail: H2HDetail?
    @Published private(set) var player: PlayerProfile?
    @Published private(set) var opponent: PlayerProfile?
    @Published private(set) var phase = LoadPhase.idle

    let playerID: String
    let opponentID: String

    init(playerID: String, opponentID: String) {
        self.playerID = playerID
        self.opponentID = opponentID
    }

    func loadIfNeeded() async {
        if phase == .idle { await load() }
    }

    func load() async {
        phase = .loading
        do {
            async let detail = Self.fetch(player: playerID, opponent: opponentID)
            async let player: PlayerProfile = BCRClient.shared.call("bcr_profile_v1", ["p_player": .string(playerID)])
            async let opponent: PlayerProfile = BCRClient.shared.call("bcr_profile_v1", ["p_player": .string(opponentID)])
            let (loaded, left, right) = try await (detail, player, opponent)
            EliteDirectory.shared.record(left)
            EliteDirectory.shared.record(right)
            self.detail = loaded
            self.player = left
            self.opponent = right
            phase = .loaded
        } catch is CancellationError {
            phase = .idle
        } catch {
            let failure = BCRError.from(error)
            phase = .failed(failure.code == "unavailable" ? AppLanguage.string("player.unavailable") : failure.text)
        }
    }

    private static func fetch(player: String, opponent: String) async throws -> H2HDetail {
        let archive: H2HArchiveDetail? = try await Archive.call("bcr_head_to_head_v2", [
            "p_player": .string(player), "p_opponent": .string(opponent), "p_kind": .string("singles"),
        ])
        if let archive { return archive.singles }
        return try await BCRClient.shared.call("bcr_head_to_head_v1", [
            "p_player": .string(player), "p_opponent": .string(opponent),
        ])
    }
}
