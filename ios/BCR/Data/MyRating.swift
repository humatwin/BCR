import Foundation

/// La cote du titulaire connecté, montrée en contexte : « Ta cote » sur l'accueil, la ligne « Toi »
/// épinglée sous les classements, « Joueurs de ton niveau » dans Explorer. Rien sans fiche associée.
@MainActor
final class MyRatingStore: ObservableObject {
    static let shared = MyRatingStore()

    @Published private(set) var playerID: String?
    @Published private(set) var profile: PlayerProfile?
    @Published private(set) var position: RankingPosition?
    /// Joueurs classés juste au-dessus et au-dessous, dans la liste de sa province (du Canada à défaut).
    @Published private(set) var nearby: [RankingItem] = []
    @Published private(set) var nearbyBoard: RankingBoard?
    /// Province de la liste « Joueurs de ton niveau » ; nil pour la liste canadienne.
    @Published private(set) var nearbyProvince: String?

    private(set) var loadedAt: Date?

    /// Fiche à mettre en contexte : celle du compte connecté. En Debug, `-BCRMe <id_bcr>` en simule
    /// une pour les captures de contrôle (données publiques seulement, aucun accès au compte).
    nonisolated static func profileID(own: String?) -> String? {
        #if DEBUG
        if let id = UserDefaults.standard.string(forKey: "BCRMe"), !id.isEmpty { return id }
        #endif
        return own
    }

    func reset() {
        playerID = nil
        profile = nil
        position = nil
        clearNearby()
        loadedAt = nil
    }

    /// Recharge si la fiche associée change, ou après cinq minutes.
    func refresh(for id: String?) async {
        guard let id else { reset(); return }
        if id == playerID, let loadedAt, Date().timeIntervalSince(loadedAt) < 300 { return }
        if playerID != id { reset() }
        playerID = id
        do {
            async let profileRead: PlayerProfile = BCRClient.shared.call("bcr_profile_v1", ["p_player": .string(id)])
            async let positionRead: RankingPosition = BCRClient.shared.call("bcr_ranking_position_v1", ["p_player": .string(id)])
            let (loadedProfile, loadedPosition) = try await (profileRead, positionRead)
            guard playerID == id else { return }
            EliteDirectory.shared.record(loadedProfile)
            profile = loadedProfile
            position = loadedPosition
            ReviewPrompt.shared.recordRatings(loadedProfile.ratings ?? [], player: id)
            loadedAt = Date()
        } catch {
            // Lecture d'agrément : en cas d'échec, les écrans s'affichent sans elle.
            return
        }
        await loadNearby(for: id)
    }

    /// Discipline mise en avant : celle qui a le plus de matchs (une division d'abord).
    var pool: RatingPool? {
        guard let profile, profile.ratings?.isEmpty == false else { return nil }
        return PlayerProfileView.defaultPool(profile)
    }

    var rating: PlayerRating? { pool.flatMap { profile?.rating(for: $0) } }

    /// Nombre de lignes de « Joueurs de ton niveau », le titulaire compris.
    nonisolated static let nearbySpan = 7

    /// Début de la fenêtre (rangs comptés depuis 0) : le titulaire au milieu, trois au-dessus et trois
    /// au-dessous, fenêtre décalée en haut ou en bas de liste pour garder sept lignes.
    nonisolated static func nearbyOffset(rank: Int, of total: Int?, span: Int = nearbySpan) -> Int {
        var offset = max(rank - 1 - span / 2, 0)
        if let total { offset = min(offset, max(total - span, 0)) }
        return offset
    }

    /// Trois joueurs au-dessus et trois au-dessous dans la liste de la discipline principale : celle
    /// de sa province s'il y est classé (même niveau, mêmes tournois), sinon celle du Canada.
    private func loadNearby(for id: String) async {
        guard let pool, let position, let list = Self.nearbyList(position, pool: pool) else {
            clearNearby()
            return
        }
        do {
            let page: RankingsPage = try await BCRClient.shared.call("bcr_rankings_v1", [
                "p_board": .string(list.board.rawValue),
                "p_scope": .string(list.province == nil ? "canada" : "province"),
                "p_area": .optional(list.province), "p_age": .optional(nil),
                "p_limit": .int(Self.nearbySpan),
                "p_offset": .int(Self.nearbyOffset(rank: list.spot.rank, of: list.spot.of)),
                // Obligatoire dès que l'offset dépasse 0 : la page doit venir du même instantané que le rang.
                "p_snapshot": .optional(list.snapshot),
            ])
            guard playerID == id else { return }
            EliteDirectory.shared.record(rankings: page.items)
            nearby = page.items
            nearbyBoard = list.board
            nearbyProvince = list.province
        } catch {
            if playerID == id { clearNearby() }
        }
    }

    private func clearNearby() {
        nearby = []
        nearbyBoard = nil
        nearbyProvince = nil
    }

    /// Liste de « Joueurs de ton niveau » : celle de la discipline dans la province du joueur s'il y
    /// est classé, sinon la canadienne, toutes catégories d'âge. Nil si la discipline n'est pas classée.
    nonisolated static func nearbyList(_ position: RankingPosition, pool: RatingPool) -> NearbyList? {
        guard let code = position.pools.first(where: { $0.pool == pool.rawValue })?.board,
              let board = RankingBoard(rawValue: code) else { return nil }
        if let province = position.province,
           let spot = position.position(board: board, province: province, age: nil) {
            return NearbyList(board: board, province: province, spot: spot, snapshot: position.snapshot)
        }
        guard let spot = position.position(board: board, province: nil, age: nil) else { return nil }
        return NearbyList(board: board, province: nil, spot: spot, snapshot: position.snapshot)
    }
}

/// Liste lue pour « Joueurs de ton niveau » et place du titulaire dans celle-ci.
struct NearbyList: Sendable, Equatable {
    let board: RankingBoard
    let province: String?
    let spot: RankingPosition.Position
    /// Instantané de la position, sans lequel `bcr_rankings_v1` refuse une page décalée.
    let snapshot: String?
}

extension RankingPosition {
    /// Rang dans une liste précise : Canada (province nil) ou une province, toutes catégories
    /// d'âge (age nil) ou une catégorie.
    func position(board: RankingBoard, province: String?, age: String?) -> Position? {
        positions.first { item in
            item.board == board.rawValue
                && item.scope == (province == nil ? "canada" : "province")
                && (province == nil || item.area == province)
                && (item.age ?? "") == (age ?? "")
        }
    }
}
