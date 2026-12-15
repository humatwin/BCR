import Foundation

// États de chargement des écrans. Chaque magasin lit une seule famille de fonctions publiques
// et ignore les réponses d'une recherche remplacée entre-temps.

enum LoadPhase: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

/// Tournois du calendrier collecté, avec recherche et pagination.
@MainActor
final class EventsStore: ObservableObject {
    @Published private(set) var items: [EventSummary] = []
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var canLoadMore = false
    @Published private(set) var loadingMore = false

    private let pageSize: Int
    private var query: String?
    private var generation = 0

    init(pageSize: Int = 20) { self.pageSize = pageSize }

    func loadIfNeeded() async {
        if phase == .idle { await load(query: nil) }
    }

    func load(query raw: String?) async {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let query = trimmed.count >= 2 ? trimmed : nil
        self.query = query
        generation += 1
        let current = generation
        phase = .loading
        do {
            let page = try await fetch(offset: 0)
            guard current == generation else { return }
            items = page
            canLoadMore = page.count == pageSize
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            phase = .failed(BCRError.from(error).text)
        }
    }

    func loadMore() async {
        guard canLoadMore, !loadingMore else { return }
        let current = generation
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await fetch(offset: items.count)
            guard current == generation else { return }
            items += page
            canLoadMore = page.count == pageSize
        } catch {
            canLoadMore = false
        }
    }

    private func fetch(offset: Int) async throws -> [EventSummary] {
        let response: ItemsResponse<EventSummary> = try await BCRClient.shared.call("bcr_find_events_v1", [
            "p_query": .optional(query), "p_limit": .int(pageSize), "p_offset": .int(offset),
        ])
        return response.items
    }
}

/// Recherche dans le répertoire public des joueurs (deux caractères minimum).
@MainActor
final class PlayersStore: ObservableObject {
    @Published private(set) var items: [ProfileHit] = []
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var canLoadMore = false
    @Published private(set) var loadingMore = false

    private let pageSize = 30
    private var query = ""
    private var generation = 0

    func search(_ raw: String) async {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self.query = query
        generation += 1
        let current = generation
        guard query.count >= 2 else {
            items = []
            canLoadMore = false
            phase = .idle
            return
        }
        phase = .loading
        do {
            let page = try await fetch(offset: 0)
            guard current == generation else { return }
            items = page
            canLoadMore = page.count == pageSize
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            phase = .failed(BCRError.from(error).text)
        }
    }

    func loadMore() async {
        guard canLoadMore, !loadingMore else { return }
        let current = generation
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await fetch(offset: items.count)
            guard current == generation else { return }
            items += page
            canLoadMore = page.count == pageSize
        } catch {
            canLoadMore = false
        }
    }

    private func fetch(offset: Int) async throws -> [ProfileHit] {
        let response: ItemsResponse<ProfileHit> = try await BCRClient.shared.call("bcr_find_profiles_v1", [
            "p_query": .string(query), "p_limit": .int(pageSize), "p_offset": .int(offset),
        ])
        return response.items
    }
}

/// Fiche publique d'un joueur, sa chronologie paginée par instantané, sa place dans les
/// classements BCR et le nombre de photos publiées où il est identifié.
@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profile: PlayerProfile?
    @Published private(set) var timeline: [TimelineEntry] = []
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var nextOffset: Int?
    @Published private(set) var loadingMore = false
    /// Lectures secondaires : un échec n'empêche pas d'afficher la fiche.
    @Published private(set) var position: RankingPosition?
    @Published private(set) var positionPhase = LoadPhase.idle
    @Published private(set) var photoCount: Int?
    @Published private(set) var photoPhase = LoadPhase.idle

    let playerID: String
    private var snapshot: String?
    private let pageSize = 20

    init(playerID: String) { self.playerID = playerID }

    func loadIfNeeded() async {
        if phase == .idle { await load() }
    }

    func load() async {
        phase = .loading
        do {
            let player = playerID
            async let profile: PlayerProfile = BCRClient.shared.call("bcr_profile_v1", ["p_player": .string(player)])
            async let page = fetchTimeline(offset: 0, snapshot: nil)
            let (loadedProfile, firstPage) = try await (profile, page)
            self.profile = loadedProfile
            timeline = firstPage.items
            snapshot = firstPage.snapshot
            nextOffset = firstPage.nextOffset
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            let failure = BCRError.from(error)
            // Une fiche inconnue ou suspendue répond « unavailable » : message propre à l'app.
            phase = .failed(failure.code == "unavailable" ? String(localized: "player.unavailable") : failure.text)
            return
        }
        async let rankingRead: Void = loadPosition()
        async let photoRead: Void = loadPhotos()
        _ = await (rankingRead, photoRead)
    }

    /// Place dans les cinq listes de la cote BCR (`bcr_ranking_position_v1`).
    func loadPosition() async {
        positionPhase = .loading
        do {
            let loaded: RankingPosition = try await BCRClient.shared.call("bcr_ranking_position_v1", [
                "p_player": .string(playerID),
            ])
            position = loaded
            positionPhase = .loaded
        } catch is CancellationError {
            return
        } catch {
            positionPhase = .failed(BCRError.from(error).text)
        }
    }

    /// Photos publiées où le joueur est identifié (`bcr_player_media_v1`). On compte seulement :
    /// l'affichage des images attend le service photo.
    func loadPhotos() async {
        photoPhase = .loading
        do {
            let page: PlayerMediaPage = try await BCRClient.shared.call("bcr_player_media_v1", [
                "p_player": .string(playerID), "p_limit": .int(Self.photoPageSize), "p_offset": 0,
            ])
            photoCount = page.items.count
            photoPhase = .loaded
        } catch is CancellationError {
            return
        } catch {
            photoPhase = .failed(BCRError.from(error).text)
        }
    }

    /// Au-delà, l'app affiche « 50+ ».
    static let photoPageSize = 50

    func loadMore() async {
        guard let offset = nextOffset, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await fetchTimeline(offset: offset, snapshot: snapshot)
            timeline += page.items
            nextOffset = page.nextOffset
        } catch BCRError.http(409) {
            // L'instantané a changé : on repart de la première page.
            await load()
        } catch {
            nextOffset = nil
        }
    }

    private func fetchTimeline(offset: Int, snapshot: String?) async throws -> TimelinePage {
        try await BCRClient.shared.call("bcr_profile_timeline_v1", [
            "p_player": .string(playerID), "p_limit": .int(pageSize),
            "p_offset": .int(offset), "p_snapshot": .optional(snapshot),
        ])
    }
}

/// Journées d'un tournoi et rencontres de la journée choisie, avec leur état.
@MainActor
final class EventStore: ObservableObject {
    @Published private(set) var status: EventStatus?
    @Published private(set) var phase = LoadPhase.idle
    @Published var selectedDay: String?
    @Published private(set) var day: EventDay?
    @Published private(set) var dayPhase = LoadPhase.idle

    let event: EventSummary

    init(event: EventSummary) { self.event = event }

    func loadIfNeeded() async {
        if phase == .idle { await load() }
    }

    func load() async {
        #if DEBUG
        // Le tournoi du direct de démonstration n'existe pas dans le backend.
        if event.id.hasPrefix("demo-") {
            phase = .loaded
            return
        }
        #endif
        phase = .loading
        do {
            let loaded: EventStatus = try await BCRClient.shared.call("bcr_event_status_v1", ["p_event": .string(event.id)])
            status = loaded
            phase = .loaded
            // Par défaut, la dernière journée ayant des rencontres, sinon la première.
            let preferred = loaded.days.last { ($0.counts?.total ?? 0) > 0 } ?? loaded.days.first
            if selectedDay == nil, let preferred {
                selectedDay = preferred.day
                await loadDay()
            }
        } catch is CancellationError {
            return
        } catch {
            phase = .failed(BCRError.from(error).text)
        }
    }

    func select(_ day: String) async {
        guard day != selectedDay else { return }
        selectedDay = day
        await loadDay()
    }

    func loadDay() async {
        guard let selected = selectedDay else { return }
        dayPhase = .loading
        do {
            let loaded: EventDay = try await BCRClient.shared.call("bcr_event_day_v1", [
                "p_event": .string(event.id), "p_day": .string(selected),
                "p_status": .null, "p_limit": 100, "p_offset": 0,
            ])
            guard selected == selectedDay else { return }
            day = loaded
            dayPhase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard selected == selectedDay else { return }
            dayPhase = .failed(BCRError.from(error).text)
        }
    }
}

/// Fiche d'un match validé.
@MainActor
final class MatchStore: ObservableObject {
    @Published private(set) var sheet: MatchSheet?
    @Published private(set) var phase = LoadPhase.idle

    let event: String
    let day: String
    let match: String

    init(event: String, day: String, match: String) {
        self.event = event
        self.day = day
        self.match = match
    }

    func loadIfNeeded() async {
        if phase == .idle { await load() }
    }

    func load() async {
        phase = .loading
        do {
            let loaded: MatchSheet = try await BCRClient.shared.call("bcr_match_v1", [
                "p_event": .string(event), "p_day": .string(day), "p_match": .string(match),
            ])
            sheet = loaded
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            phase = .failed(BCRError.from(error).text)
        }
    }
}

/// Classement de la cote BCR : une liste (discipline), une portée (Canada ou province) et une
/// catégorie d'âge facultative. Pagination par instantané ; un instantané périmé repart de la page 1.
@MainActor
final class RankingsStore: ObservableObject {
    struct Query: Hashable, Sendable {
        var board: RankingBoard
        var province: String?
        var age: String?
    }

    @Published private(set) var items: [RankingItem] = []
    @Published private(set) var header: RankingsPage?
    @Published private(set) var filters: RankingFilters?
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var loadingMore = false

    private var query: Query?
    private var snapshot: String?
    private var nextOffset: Int?
    private var generation = 0
    private let pageSize = 50

    var canLoadMore: Bool { nextOffset != nil }

    func load(_ query: Query) async {
        self.query = query
        generation += 1
        let current = generation
        phase = .loading
        do {
            // Les filtres dépendent seulement de la liste : relus quand elle change.
            if filters?.board != query.board.rawValue {
                let loaded: RankingFilters = try await BCRClient.shared.call("bcr_ranking_filters_v1", [
                    "p_board": .string(query.board.rawValue),
                ])
                guard current == generation else { return }
                filters = loaded
            }
            let page = try await fetch(query, offset: 0, snapshot: nil)
            guard current == generation else { return }
            header = page
            items = page.items
            snapshot = page.snapshot
            nextOffset = page.nextOffset
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            phase = .failed(BCRError.from(error).text)
        }
    }

    func loadMore() async {
        guard let query, let offset = nextOffset, !loadingMore else { return }
        let current = generation
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await fetch(query, offset: offset, snapshot: snapshot)
            guard current == generation else { return }
            items += page.items
            nextOffset = page.nextOffset
        } catch BCRError.refused(code: "conflict", _) {
            // Le classement a été actualisé entre deux pages : on recharge depuis le début.
            await load(query)
        } catch {
            nextOffset = nil
        }
    }

    private func fetch(_ query: Query, offset: Int, snapshot: String?) async throws -> RankingsPage {
        try await BCRClient.shared.call("bcr_rankings_v1", [
            "p_board": .string(query.board.rawValue),
            "p_scope": .string(query.province == nil ? "canada" : "province"),
            "p_area": .optional(query.province),
            "p_age": .optional(query.age),
            "p_limit": .int(pageSize),
            "p_offset": .int(offset),
            "p_snapshot": .optional(snapshot),
        ])
    }
}

/// État de la session (`bcr_me_v1`). Sans connexion dans l'app, la réponse est « guest ».
@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var state: SessionState?

    func loadIfNeeded() async {
        guard state == nil else { return }
        do {
            let loaded: SessionState = try await BCRClient.shared.call("bcr_me_v1")
            state = loaded
        } catch {
            // Sans réponse, l'écran reste en mode invité par défaut.
        }
    }
}

/// Classement officiel de Badminton Canada (`bcr_national_rankings_v1`) : une liste et une
/// province facultative. Pagination par édition ; une nouvelle édition repart de la page 1.
@MainActor
final class NationalRankingsStore: ObservableObject {
    struct Query: Hashable, Sendable {
        var board: RankingBoard
        var province: String?
    }

    @Published private(set) var items: [NationalRankingsPage.Item] = []
    @Published private(set) var header: NationalRankingsPage?
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var loadingMore = false

    private var query: Query?
    private var edition: Int?
    private var nextOffset: Int?
    private var generation = 0
    private let pageSize = 50

    var canLoadMore: Bool { nextOffset != nil }

    func load(_ query: Query) async {
        self.query = query
        generation += 1
        let current = generation
        phase = .loading
        do {
            let page = try await fetch(query, offset: 0, edition: nil)
            guard current == generation else { return }
            header = page
            items = page.items
            edition = page.edition
            nextOffset = page.nextOffset
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            phase = .failed(BCRError.from(error).text)
        }
    }

    func loadMore() async {
        guard let query, let offset = nextOffset, !loadingMore else { return }
        let current = generation
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await fetch(query, offset: offset, edition: edition)
            guard current == generation else { return }
            items += page.items
            nextOffset = page.nextOffset
        } catch BCRError.refused(code: "conflict", _) {
            // Une nouvelle édition a été publiée entre deux pages : on recharge depuis le début.
            await load(query)
        } catch {
            nextOffset = nil
        }
    }

    private func fetch(_ query: Query, offset: Int, edition: Int?) async throws -> NationalRankingsPage {
        try await BCRClient.shared.call("bcr_national_rankings_v1", [
            "p_board": .string(query.board.rawValue),
            "p_province": .optional(query.province),
            "p_limit": .int(pageSize),
            "p_offset": .int(offset),
            "p_edition": edition.map(JSONValue.int) ?? .null,
        ])
    }
}
