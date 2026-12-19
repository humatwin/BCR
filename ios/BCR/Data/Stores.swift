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
    /// Circuits principaux (ABC, RSEQ universitaire, canadiens) ou autres tournois.
    private var scope = EventScope.main
    private var generation = 0

    init(pageSize: Int = 20) { self.pageSize = pageSize }

    func loadIfNeeded() async {
        if phase == .idle { await load(query: nil) }
    }

    func load(query raw: String?, scope: EventScope? = nil) async {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let query = trimmed.count >= 2 ? trimmed : nil
        self.query = query
        if let scope { self.scope = scope }
        generation += 1
        let current = generation
        phase = .loading
        do {
            var page = try await fetch(offset: 0)
            guard current == generation else { return }
            var loaded = page
            let today = EventTiming.montrealToday()
            // v3 place les favoris avant le calendrier décroissant. Atteindre la première date
            // non prioritaire déjà commencée pour inclure même les fins de semaine très chargées.
            while page.count == pageSize, loaded.count <= 10_000,
                  EventCalendar.needsNextPage(page, today: today) {
                try Task.checkCancellation()
                page = try await fetch(offset: loaded.count)
                guard current == generation else { return }
                loaded += page
            }
            items = loaded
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
        // v3 (migration 25) : même ordre que v2 de l'étape 15 (mes tournois, ceux de mes favoris, puis
        // par date), filtré par circuit.
        let response: ItemsResponse<EventSummary> = try await BCRClient.shared.call("bcr_find_events_v3", [
            "p_query": .optional(query), "p_scope": .string(scope.rawValue),
            "p_limit": .int(pageSize), "p_offset": .int(offset),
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
    /// Bilan de l'année en cours, calculé sur la chronologie publique (`bcr_player_stats_v1`
    /// exige une session : les invités n'y ont pas accès).
    @Published private(set) var season: SeasonRecord?
    /// Nom des tournois de la chronologie, par UUID (`bcr_event_status_v1`).
    @Published private(set) var eventTitles: [String: String] = [:]
    /// Chronologie lue par lots de 50 pour le bilan de l'année et la courbe de la cote.
    @Published private(set) var history: [TimelineEntry] = []
    @Published private(set) var historyPhase = LoadPhase.idle
    /// Vrai quand toute la chronologie a été lue (20 lots de 50 au plus).
    @Published private(set) var historyComplete = false
    /// Jalons sportifs (`bcr_player_milestones_v1`), du plus récent au plus ancien.
    @Published private(set) var milestones: [Milestone] = []
    @Published private(set) var milestonesPhase = LoadPhase.idle
    private var historyOffset: Int? = 0
    private var historySnapshot: String?
    /// Les lectures de l'historique passent l'une après l'autre, jamais en parallèle.
    private var historyChain: Task<Void, Never>?

    let playerID: String
    private var snapshot: String?
    private let pageSize = 20

    init(playerID: String) { self.playerID = playerID }

    func loadIfNeeded() async {
        if phase == .idle { await load() }
    }

    func load() async {
        phase = .loading
        history = []
        historyOffset = 0
        historySnapshot = nil
        historyComplete = false
        historyPhase = .idle
        milestones = []
        milestonesPhase = .idle
        do {
            let player = playerID
            async let profile: PlayerProfile = BCRClient.shared.call("bcr_profile_v1", ["p_player": .string(player)])
            async let page = fetchTimeline(offset: 0, snapshot: nil)
            let (loadedProfile, firstPage) = try await (profile, page)
            EliteDirectory.shared.record(loadedProfile)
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
        async let seasonRead: Void = loadSeason()
        async let titlesRead: Void = loadEventTitles()
        _ = await (rankingRead, photoRead, seasonRead, titlesRead)
    }

    /// Victoires et matchs de l'année civile en cours (heure de Montréal). On lit la chronologie
    /// par lots de 50, du plus récent au plus ancien, jusqu'à passer le 1er janvier.
    func loadSeason() async {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        let year = calendar.component(.year, from: Date())
        do {
            try await readHistory(until: "\(year)-01-01")
            season = SeasonRecord.make(from: history, year: year)
        } catch {
            // Bilan facultatif : en cas d'échec, la fiche s'affiche sans lui.
            season = nil
        }
    }

    /// Toute la chronologie, pour la courbe de la cote (onglet Progression).
    func loadFullHistory() async {
        guard !historyComplete, historyPhase != .loading else { return }
        historyPhase = .loading
        do {
            try await readHistory(until: nil)
            historyPhase = .loaded
        } catch is CancellationError {
            historyPhase = .idle
        } catch {
            historyPhase = .failed(BCRError.from(error).text)
        }
    }

    /// Jalons de toutes les disciplines, 50 au plus (`bcr_player_milestones_v1`).
    func loadMilestones() async {
        guard milestonesPhase != .loading, milestonesPhase != .loaded else { return }
        milestonesPhase = .loading
        do {
            let page: MilestonesPage = try await BCRClient.shared.call("bcr_player_milestones_v1", [
                "p_player": .string(playerID), "p_limit": .int(50), "p_offset": .int(0),
            ])
            milestones = page.items
            milestonesPhase = .loaded
        } catch is CancellationError {
            milestonesPhase = .idle
        } catch {
            milestonesPhase = .failed(BCRError.from(error).text)
        }
    }

    /// Cote hebdomadaire d'une discipline, d'après tout ce qui a été lu de la chronologie.
    func ratingPoints(pool: String) -> [RatingPoint] {
        RatingHistory.points(timeline + history, pool: pool)
    }

    /// Lit la suite de la chronologie, à la file derrière une lecture déjà en cours.
    private func readHistory(until day: String?) async throws {
        let previous = historyChain
        let read = Task { @MainActor in
            _ = await previous?.value
            try await self.scanHistory(until: day)
        }
        historyChain = Task { _ = try? await read.value }
        try await read.value
    }

    /// Lots de 50 (maximum du contrat), 20 lots au plus, à partir de là où la lecture précédente
    /// s'est arrêtée. `until` : on s'arrête après le lot qui passe ce jour ; nil, jusqu'au bout.
    /// Si l'instantané change, on repart de zéro, comme le demande le contrat.
    private func scanHistory(until day: String?) async throws {
        if let day, history.contains(where: { ($0.day ?? "9999") < day }) { return }
        for _ in 0..<20 {
            guard let offset = historyOffset else { break }
            let page = try await fetchTimeline(offset: offset, snapshot: historySnapshot, limit: 50)
            if let known = historySnapshot, let fresh = page.snapshot, known != fresh {
                history = []
                historySnapshot = nil
                historyOffset = 0
                continue
            }
            historySnapshot = page.snapshot
            history.append(contentsOf: page.items)
            historyOffset = page.nextOffset
            if let day, page.items.contains(where: { ($0.day ?? "9999") < day }) { break }
        }
        historyComplete = historyOffset == nil
    }

    /// Lit le nom des tournois encore inconnus de la chronologie chargée, en parallèle.
    func loadEventTitles() async {
        var ids: [String] = []
        for entry in timeline {
            if case .match(let match) = entry, let id = match.tournament,
               eventTitles[id] == nil, !ids.contains(id) { ids.append(id) }
        }
        guard !ids.isEmpty else { return }
        let found = await withTaskGroup(of: (String, String?).self) { group in
            for id in ids {
                group.addTask {
                    let status: EventTitleOnly? = try? await BCRClient.shared.call(
                        "bcr_event_status_v1", ["p_event": .string(id)])
                    return (id, status?.event.title)
                }
            }
            var result: [String: String] = [:]
            for await (id, title) in group { if let title { result[id] = title } }
            return result
        }
        eventTitles.merge(found) { current, _ in current }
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
            await loadEventTitles()
        } catch BCRError.http(409) {
            // L'instantané a changé : on repart de la première page.
            await load()
        } catch {
            nextOffset = nil
        }
    }

    private func fetchTimeline(offset: Int, snapshot: String?, limit: Int? = nil) async throws -> TimelinePage {
        try await BCRClient.shared.call("bcr_profile_timeline_v1", [
            "p_player": .string(playerID), "p_limit": .int(limit ?? pageSize),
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

    @Published private(set) var winners: [DrawWinner] = []
    @Published private(set) var winnersOnly: Bool
    private var generation = 0
    let event: EventSummary

    init(event: EventSummary) {
        self.event = event
        winnersOnly = event.winnersOnly(today: EventTiming.montrealToday())
    }

    func loadIfNeeded() async {
        if phase == .idle || winnersOnly != event.winnersOnly(today: EventTiming.montrealToday()) {
            await load()
        } else if phase == .loaded, dayPhase == .idle {
            await loadDay()
        }
    }

    func load() async {
        #if DEBUG
        if event.id.hasPrefix("demo-") {
            phase = .loaded
            return
        }
        #endif
        generation += 1
        let current = generation
        winnersOnly = event.winnersOnly(today: EventTiming.montrealToday())
        phase = .loading
        day = nil
        do {
            let loaded: EventStatus = try await BCRClient.shared.call("bcr_event_status_v1", ["p_event": .string(event.id)])
            guard current == generation else { return }
            if winnersOnly {
                let results = try await DrawWinner.fetch(event: event.id, status: loaded)
                guard current == generation else { return }
                winners = results
                status = nil
                phase = .loaded
                return
            }
            status = loaded
            phase = .loaded
            let preferred = loaded.days.last { ($0.counts?.total ?? 0) > 0 } ?? loaded.days.first
            if !loaded.days.contains(where: { $0.day == selectedDay }) { selectedDay = preferred?.day }
            await loadDay()
        } catch {
            guard current == generation else { return }
            phase = error is CancellationError ? .idle : .failed(BCRError.from(error).text)
        }
    }

    func select(_ day: String) async {
        guard day != selectedDay else { return }
        selectedDay = day
        await loadDay()
    }

    func loadDay() async {
        guard !winnersOnly, let selected = selectedDay else { return }
        let current = generation
        dayPhase = .loading
        do {
            let loaded = try await EventDay.fetch(event: event.id, day: selected, snapshot: status?.snapshot)
            guard current == generation, selected == selectedDay else { return }
            day = loaded
            dayPhase = .loaded
        } catch {
            guard current == generation, selected == selectedDay else { return }
            dayPhase = error is CancellationError ? .idle : .failed(BCRError.from(error).text)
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
            EliteDirectory.shared.record(rankings: page.items)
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
            EliteDirectory.shared.record(rankings: page.items)
            items += page.items
            nextOffset = page.nextOffset
        } catch BCRError.refused(code: "conflict", _, _) {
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
        } catch BCRError.refused(code: "conflict", _, _) {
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
