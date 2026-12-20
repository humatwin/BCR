import Foundation

// Face-à-face (H2H) : `bcr_head_to_head_v1` (migration 23), ouvert aux invités comme les matchs.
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
struct H2HList: Decodable, Sendable {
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

        var id: String { "\(tournament ?? "")-\(day)-\(match)" }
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

/// Adversaires d'un joueur, pour l'onglet H2H de la fiche.
@MainActor
final class H2HListStore: ObservableObject {
    @Published private(set) var items: [H2HOpponent] = []
    @Published private(set) var total: Int?
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var nextOffset: Int?
    @Published private(set) var loadingMore = false

    let playerID: String
    private let pageSize = 30

    init(playerID: String) { self.playerID = playerID }

    func loadIfNeeded() async {
        if phase == .idle { await load() }
    }

    func load() async {
        phase = .loading
        do {
            let page: H2HList = try await fetch(offset: 0)
            items = page.opponents
            total = page.total
            nextOffset = page.nextOffset
            phase = .loaded
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = .failed(BCRError.from(error).text)
        }
    }

    func loadMore() async {
        guard let offset = nextOffset, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page: H2HList = try await fetch(offset: offset)
            let known = Set(items.map(\.id))
            items += page.opponents.filter { !known.contains($0.id) }
            nextOffset = page.nextOffset
        } catch {
            // La liste déjà lue reste affichée ; « Voir plus » reste disponible pour réessayer.
        }
    }

    private func fetch(offset: Int) async throws -> H2HList {
        try await BCRClient.shared.call("bcr_head_to_head_v1", [
            "p_player": .string(playerID), "p_limit": .int(pageSize), "p_offset": .int(offset),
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
            async let detail: H2HDetail = BCRClient.shared.call("bcr_head_to_head_v1", [
                "p_player": .string(playerID), "p_opponent": .string(opponentID),
            ])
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
}
