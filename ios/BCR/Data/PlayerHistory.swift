import Foundation

/// Un match de l'archive : même forme dans l'historique et dans un face-à-face.
typealias ArchiveMatch = H2HDetail.Match

extension H2HDetail.Match {
    /// Manches du point de vue du joueur : [lui, adversaires].
    var ownGames: [[Int]] {
        (games ?? []).map { $0.count == 2 && side == "B" ? [$0[1], $0[0]] : $0 }
    }

    var opponents: [MatchSheet.Player] { side == "B" ? sides.a : sides.b }

    /// Coéquipier en double, seulement si la fiche du joueur est bien reconnue de son côté.
    func partner(of player: String) -> MatchSheet.Player? {
        let own = side == "B" ? sides.b : sides.a
        let others = own.filter { $0.idBcr != player }
        return own.count == 2 && others.count == 1 ? others[0] : nil
    }

    /// Victoire ou défaite comptée dans un bilan. Nil pour un forfait ou un match sans gagnant.
    var counted: Bool? { special == true ? nil : won }

    /// Tableau précisé par la source quand l'épreuve seule ne suffit pas : « C Flight » pour
    /// « XD - C Flight », « Conso SMB » pour une consolation.
    var drawDetail: String? {
        guard let raw = discipline?.trimmingCharacters(in: .whitespaces) else { return nil }
        if let dash = raw.range(of: " - ") {
            let detail = raw[dash.upperBound...].trimmingCharacters(in: .whitespaces)
            return detail.isEmpty ? nil : detail
        }
        return raw.lowercased().contains("conso") ? raw : nil
    }

    /// Minutes depuis minuit, ou nil si l'heure manque ou n'est pas lisible.
    var minutes: Int? {
        let parts = (hour ?? "").uppercased().split(separator: " ")
        let clock = (parts.first ?? "").split(separator: ":").compactMap { Int($0) }
        guard clock.count == 2, (0..<24).contains(clock[0]), (0..<60).contains(clock[1]) else { return nil }
        switch parts.dropFirst().first {
        case "PM": return (clock[0] % 12 + 12) * 60 + clock[1]
        case "AM": return clock[0] % 12 * 60 + clock[1]
        default: return clock[0] * 60 + clock[1]
        }
    }

    /// Même match dans la forme de la chronologie, pour le bilan d'un tournoi et l'effet sur la cote.
    var timeline: TimelineMatch {
        TimelineMatch(day: day, tournament: tournament, match: match, discipline: discipline, kind: kind,
                      gender: gender, age: age, won: counted, side: side, games: games)
    }

    /// « 12 janv. 2019 », ou « tournoi du 12 janv. 2019 » si le jour du match n'est pas publié.
    @MainActor
    var dayText: String {
        let text = BCRFormat.mediumDay(day)
        return dayExact == false ? AppLanguage.string("history.tournamentDay \(text)") : text
    }
}

/// Une saison d'un joueur (`bcr_history_v1`), nommée par son année de départ.
struct PlayerHistory: Decodable, Sendable, ArchiveReply {
    struct Season: Decodable, Sendable, Hashable, Identifiable {
        let season: Int
        let label: String
        let tournaments: Int?

        var id: Int { season }
    }

    /// Matchs d'un tournoi, avec son nom.
    struct Tournament: Sendable, Identifiable {
        let title: String?
        let matches: [ArchiveMatch]
        let group: TournamentGroup

        var id: String { group.key }
    }

    var recent: Bool? = nil
    let seasons: [Season]
    let season: Int?
    let matches: [ArchiveMatch]

    /// Matchs regroupés par tournoi, dans l'ordre du serveur, même si deux tournois ont eu lieu les mêmes
    /// jours. `query` cherche un adversaire, un partenaire ou un tournoi ; vide, tout est gardé.
    static func tournaments(_ matches: [ArchiveMatch], query: String, player: String) -> [Tournament] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var order: [String] = []
        var byKey: [String: [ArchiveMatch]] = [:]
        for match in matches where query.count < 2 || found(in: match, query: query, player: player) {
            let key = match.tournament ?? match.title ?? match.day
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(match)
        }
        return order.enumerated().map { index, key in
            // Dans un tournoi, du dernier match joué au premier ; sans heure, l'ordre du serveur.
            let list = (byKey[key] ?? []).enumerated().sorted { a, b in
                (a.element.day, a.element.minutes ?? -1, -a.offset) > (b.element.day, b.element.minutes ?? -1, -b.offset)
            }.map(\.element)
            return Tournament(title: list.first?.title, matches: list,
                              group: TournamentGroup(id: list.first?.tournament, index: index,
                                                     matches: list.map(\.timeline)))
        }
    }

    private static func found(in match: ArchiveMatch, query: String, player: String) -> Bool {
        var names = match.opponents.filter { $0.hidden != true }.compactMap(\.name)
        if let partner = match.partner(of: player), partner.hidden != true, let name = partner.name { names.append(name) }
        if let title = match.title { names.append(title) }
        return names.contains { NameSearch.matches($0, query: query) }
    }
}

/// Historique d'un joueur, une saison à la fois. Une saison déjà lue reste en mémoire.
@MainActor
final class PlayerHistoryStore: ObservableObject {
    /// Faux quand le serveur n'a pas l'archive : la fiche garde alors sa chronologie actuelle.
    @Published private(set) var available = true
    @Published private(set) var seasons: [PlayerHistory.Season] = []
    @Published private(set) var season: Int?
    @Published private(set) var matches: [ArchiveMatch] = []
    @Published private(set) var phase = LoadPhase.idle
    /// Tournois qui ont une page dans l'app.
    @Published private(set) var linked: Set<String> = []

    let playerID: String
    private var read: [Int: [ArchiveMatch]] = [:]
    private var generation = 0

    init(playerID: String) { self.playerID = playerID }

    /// La lecture continue si on change d'onglet : la saison est prête au retour.
    func loadIfNeeded() async {
        if phase == .idle, available { await Task { await load(season) }.value }
    }

    /// Fiche tirée pour actualiser : la saison choisie est relue à son prochain affichage.
    func reset() {
        read = [:]
        available = true
        phase = .idle
    }

    /// Sans saison, le serveur rend la plus récente.
    func load(_ wanted: Int?) async {
        generation += 1
        let current = generation
        season = wanted ?? season
        if let wanted, let known = read[wanted] {
            matches = known
            phase = .loaded
            return
        }
        phase = .loading
        do {
            let page: PlayerHistory? = try await Archive.call("bcr_history_v1", [
                "p_player": .string(playerID), "p_season": wanted.map(JSONValue.int) ?? .null,
            ])
            guard current == generation else { return }
            guard let page else {
                // Une saison trop lente se réessaie ; sans aucune saison lue, la chronologie prend la place.
                if seasons.isEmpty { available = false } else { phase = .failed(AppLanguage.string("error.generic")) }
                return
            }
            seasons = page.seasons
            season = page.season
            matches = page.matches
            if let shown = page.season { read[shown] = page.matches }
            phase = .loaded
            await loadLinks(page.matches)
        } catch is CancellationError {
            if current == generation { phase = .idle }
        } catch {
            guard current == generation else { return }
            phase = .failed(BCRError.from(error).text)
        }
    }

    private func loadLinks(_ matches: [ArchiveMatch]) async {
        let ids = EventTitles.unknown(in: matches.map { .match($0.timeline) }, known: [:]).filter { !linked.contains($0) }
        let found = await EventTitles.load(ids) { batch in
            try await BCRClient.shared.call("bcr_event_titles_v1", ["p_events": .array(batch.map(JSONValue.string))])
        }
        linked.formUnion(found.keys)
    }
}
