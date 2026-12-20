import Foundation

// Le Journal BCR mensuel (migrations 44 et 45, `docs/journal-bcr.md` sur dev/backend).
// L'app ne fait que lire les éditions parues : la génération, la relecture et la programmation se font
// sur le site d'administration. Tout ce qui est affiché vient du serveur, déjà filtré (fiches publiques,
// moments forts publiés, éléments masqués retirés). Ce fichier ne dépend que de Foundation, testé à part.

// MARK: Mois

/// Mois d'une édition, toujours le premier jour au format `2026-11-01` (date de Montréal côté serveur).
enum JournalMonth {
    /// Garde seulement un premier du mois valide : c'est la seule forme que le serveur accepte.
    static func normalized(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespaces) else { return nil }
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2] == "01",
              let year = Int(parts[0]), let month = Int(parts[1]), (2025...2100).contains(year), (1...12).contains(month)
        else { return nil }
        return text
    }

    /// Clé d'une alerte locale qui ouvre une édition : `journal:2026-11-01`.
    static let alertPrefix = "journal:"

    static func alertItem(_ month: String) -> String { alertPrefix + month }

    static func fromAlertItem(_ item: String?) -> String? {
        guard let item, item.hasPrefix(alertPrefix) else { return nil }
        return normalized(String(item.dropFirst(alertPrefix.count)))
    }
}

// MARK: Éléments communs

/// Fiche publique citée par le Journal (répertoire public, jamais de numéro de membre).
struct JournalPerson: Decodable, Sendable, Hashable {
    let idBcr: String
    let name: String
}

/// Couverture : joueur et/ou moment fort, avec une légende facultative.
struct JournalCover: Decodable, Sendable, Hashable {
    let player: JournalPerson?
    /// `null` quand le moment fort n'est plus publié : la couverture garde le joueur.
    let clip: PublishedHighlight?
    let caption: LocalizedName?

    var isEmpty: Bool { player == nil && clip == nil }
}

// MARK: Accueil (`bcr_journal_home_v1`)

struct JournalHome: Decodable, Sendable, Equatable {
    /// Prochaine édition programmée : compte à rebours rédigé par le serveur.
    struct Next: Decodable, Sendable, Equatable {
        let month: String
        let monthName: LocalizedName
        let publishAt: String?
        let daysLeft: Int?
        let countdown: LocalizedName
    }

    /// Dernière édition parue. `fresh` pendant 48 h : l'accueil l'ouvre alors une fois sur la couverture.
    struct Latest: Decodable, Sendable, Equatable {
        let month: String
        let monthName: LocalizedName
        let title: LocalizedName
        let publishedAt: String?
        let fresh: Bool?
        let cover: JournalCover?
    }

    let next: Next?
    let latest: Latest?

    static let empty = JournalHome(next: nil, latest: nil)

    /// Ce que montre la carte de l'accueil.
    enum Card: Equatable {
        /// Édition parue depuis moins de 48 h : grande carte « Nouveau ».
        case fresh(Latest)
        /// Prochaine édition programmée, avec la dernière parue pour l'archive.
        case countdown(Next, latest: Latest?)
        /// Seulement une édition plus ancienne.
        case latest(Latest)
        case none
    }

    var card: Card {
        if let latest, latest.fresh == true, JournalMonth.normalized(latest.month) != nil { return .fresh(latest) }
        if let next { return .countdown(next, latest: latest) }
        if let latest, JournalMonth.normalized(latest.month) != nil { return .latest(latest) }
        return .none
    }

    /// Mois à ouvrir d'office à l'arrivée sur l'accueil (une seule fois par édition et par appareil).
    func monthToOpen(alreadyOpened: String?) -> String? {
        guard case .fresh(let latest) = card, latest.month != alreadyOpened else { return nil }
        return latest.month
    }
}

// MARK: Édition (`bcr_journal_edition_v1`)

struct JournalRankItem: Decodable, Sendable, Hashable {
    let rank: Int
    let name: String
    let idBcr: String?
    let players: [JournalPerson]?
    let province: String?
    let movement: String?
    let previousRank: Int?
}

/// Une liste de classement figée à la génération (10 premiers pour l'élite, 3 sinon).
struct JournalRankingList: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let board: String
    let scope: String?
    let area: String?
    let age: String?
    let total: Int?
    let boardName: LocalizedName
    let place: LocalizedName?
    let items: [JournalRankItem]
}

struct JournalRankingGroup: Decodable, Sendable, Hashable {
    /// Province (`QC`) pour les meneurs provinciaux.
    let area: String?
    /// Catégorie d'âge (`U15`) pour les meneurs par âge.
    let age: String?
    let place: LocalizedName?
    let lists: [JournalRankingList]

    var key: String { area ?? age ?? "" }
}

struct JournalRankings: Decodable, Sendable, Hashable {
    let elite: [JournalRankingList]
    let provinces: [JournalRankingGroup]
    let ages: [JournalRankingGroup]

    static let empty = JournalRankings(elite: [], provinces: [], ages: [])

    var isEmpty: Bool { elite.isEmpty && provinces.isEmpty && ages.isEmpty }

    init(elite: [JournalRankingList], provinces: [JournalRankingGroup], ages: [JournalRankingGroup]) {
        self.elite = elite
        self.provinces = provinces
        self.ages = ages
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        elite = (try? container.decode([JournalRankingList].self, forKey: .elite)) ?? []
        provinces = (try? container.decode([JournalRankingGroup].self, forKey: .provinces)) ?? []
        ages = (try? container.decode([JournalRankingGroup].self, forKey: .ages)) ?? []
    }

    private enum CodingKeys: String, CodingKey { case elite, provinces, ages }
}

/// Match cité par une mention (le plus serré du mois), ouvrable par ses identifiants.
struct JournalMatchRef: Decodable, Sendable, Hashable {
    let event: String
    let day: String
    let match: String
    let draw: String?
    let eventTitle: String?
}

/// Mention du mois : type, rang dans le type, joueurs, détail rédigé par le serveur, légende facultative.
struct JournalMention: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let type: String
    let title: LocalizedName
    let rank: Int?
    let players: [JournalPerson]
    let detail: LocalizedName?
    let caption: LocalizedName?
    let games: [[Int]]?
    /// Côté gagnant (`A` ou `B`) du match le plus serré ; les deux premiers joueurs forment le côté A.
    let winner: String?
    let match: JournalMatchRef?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        type = try container.decode(String.self, forKey: .type)
        title = try container.decode(LocalizedName.self, forKey: .title)
        rank = try? container.decode(Int.self, forKey: .rank)
        // Une fiche devenue privée disparaît côté serveur ; on ignore aussi toute entrée nulle.
        players = ((try? container.decode([JournalPerson?].self, forKey: .players)) ?? []).compactMap { $0 }
        detail = try? container.decode(LocalizedName.self, forKey: .detail)
        caption = try? container.decode(LocalizedName.self, forKey: .caption)
        games = try? container.decode([[Int]].self, forKey: .games)
        winner = try? container.decode(String.self, forKey: .winner)
        match = try? container.decode(JournalMatchRef.self, forKey: .match)
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, title, rank, players, detail, caption, games, winner, match
    }

    /// Les deux côtés d'un match (A puis B) : moitié des joueurs chacun.
    var sides: (a: [JournalPerson], b: [JournalPerson])? {
        guard games != nil, players.count >= 2, players.count.isMultiple(of: 2) else { return nil }
        let half = players.count / 2
        return (Array(players[..<half]), Array(players[half...]))
    }
}

/// Mentions d'un même type, dans l'ordre du serveur.
struct JournalMentionGroup: Hashable, Identifiable {
    let type: String
    let title: LocalizedName
    let mentions: [JournalMention]
    var id: String { type }

    /// Regroupe en gardant l'ordre de première apparition de chaque type.
    static func make(_ mentions: [JournalMention]) -> [JournalMentionGroup] {
        var order: [String] = []
        var byType: [String: [JournalMention]] = [:]
        for mention in mentions {
            if byType[mention.type] == nil { order.append(mention.type) }
            byType[mention.type, default: []].append(mention)
        }
        return order.compactMap { type in
            guard let items = byType[type], let first = items.first else { return nil }
            return JournalMentionGroup(type: type, title: first.title, mentions: items)
        }
    }
}

struct JournalHighlight: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let clip: PublishedHighlight?
    let caption: LocalizedName?
}

struct JournalEdition: Decodable, Sendable, Hashable {
    let month: String
    let monthName: LocalizedName
    let title: LocalizedName
    let intro: LocalizedName?
    let publishAt: String?
    let matches: Int?
    let cover: JournalCover?
    let rankings: JournalRankings
    let mentions: [JournalMention]
    let highlights: [JournalHighlight]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        month = try container.decode(String.self, forKey: .month)
        monthName = try container.decode(LocalizedName.self, forKey: .monthName)
        title = try container.decode(LocalizedName.self, forKey: .title)
        intro = try? container.decode(LocalizedName.self, forKey: .intro)
        publishAt = try? container.decode(String.self, forKey: .publishAt)
        matches = try? container.decode(Int.self, forKey: .matches)
        cover = try? container.decode(JournalCover.self, forKey: .cover)
        rankings = (try? container.decode(JournalRankings.self, forKey: .rankings)) ?? .empty
        // Une mention illisible n'empêche pas d'afficher les autres.
        mentions = ((try? container.decode([Lossy<JournalMention>].self, forKey: .mentions)) ?? []).compactMap(\.value)
        highlights = ((try? container.decode([Lossy<JournalHighlight>].self, forKey: .highlights)) ?? [])
            .compactMap(\.value).filter { $0.clip != nil }
    }

    private enum CodingKeys: String, CodingKey {
        case month, monthName, title, intro, publishAt, matches, cover, rankings, mentions, highlights
    }

    var mentionGroups: [JournalMentionGroup] { JournalMentionGroup.make(mentions) }
}

struct JournalEditionResponse: Decodable, Sendable {
    let edition: JournalEdition
}

/// Élément lu sans faire échouer la liste entière.
struct Lossy<Value: Decodable & Sendable>: Decodable, Sendable {
    let value: Value?
    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

// MARK: Archive (`bcr_journal_archive_v1`)

struct JournalArchiveItem: Decodable, Sendable, Hashable, Identifiable {
    let month: String
    let monthName: LocalizedName
    let title: LocalizedName
    let publishedAt: String?
    let cover: JournalCover?
    var id: String { month }
}

enum JournalRules {
    /// Taille d'une page de l'archive (le serveur accepte 1 à 60).
    static let archivePage = 24
}

// MARK: Badge du profil (`bcr_journal_player_v1`)

struct JournalAppearance: Decodable, Sendable, Hashable, Identifiable {
    let month: String
    let monthName: LocalizedName
    let cover: Bool?
    let mentions: [LocalizedName]?
    let rankings: Int?
    /// « Dans le Journal de novembre 2026 », rédigé par le serveur.
    let badge: LocalizedName
    var id: String { month }
}

// MARK: Ton mois en chiffres (`bcr_journal_personal_v1`)

struct JournalPersonal: Decodable, Sendable, Hashable {
    struct Stats: Decodable, Sendable, Hashable {
        let matches: Int
        let wins: Int
        let losses: Int
        let tournaments: Int
        let gamesWon: Int
        let gamesLost: Int

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            func int(_ key: CodingKeys) -> Int { (try? container.decode(Int.self, forKey: key)) ?? 0 }
            matches = int(.matches)
            wins = int(.wins)
            losses = int(.losses)
            tournaments = int(.tournaments)
            gamesWon = int(.gamesWon)
            gamesLost = int(.gamesLost)
        }

        private enum CodingKeys: String, CodingKey { case matches, wins, losses, tournaments, gamesWon, gamesLost }

        /// Pourcentage de victoires arrondi, `nil` sans match.
        var winRate: Int? {
            guard matches > 0 else { return nil }
            return Int((Double(wins) * 100 / Double(matches)).rounded())
        }
    }

    struct Rating: Decodable, Sendable, Hashable {
        let pool: String
        let rating: Double
        /// Variation sur le mois ; `nil` sans cote le mois précédent.
        let change: Double?
        let provisional: Bool?
    }

    struct Headline: Decodable, Sendable, Hashable {
        let label: LocalizedName
        let detail: LocalizedName?
    }

    let month: String
    let monthName: LocalizedName
    let player: JournalPerson?
    let stats: Stats?
    let ratings: [Rating]
    let bestHighlight: PublishedHighlight?
    let headline: Headline?
    let inJournal: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        month = try container.decode(String.self, forKey: .month)
        monthName = try container.decode(LocalizedName.self, forKey: .monthName)
        player = try? container.decode(JournalPerson.self, forKey: .player)
        stats = try? container.decode(Stats.self, forKey: .stats)
        ratings = ((try? container.decode([Lossy<Rating>].self, forKey: .ratings)) ?? []).compactMap(\.value)
        bestHighlight = try? container.decode(PublishedHighlight.self, forKey: .bestHighlight)
        headline = try? container.decode(Headline.self, forKey: .headline)
        inJournal = (try? container.decode(Bool.self, forKey: .inJournal)) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case month, monthName, player, stats, ratings, bestHighlight, headline, inJournal
    }

    /// Variation signée, arrondie : « +42 », « −8 », « 0 » ; `nil` sans comparaison possible.
    static func change(_ value: Double?) -> String? {
        guard let value else { return nil }
        let rounded = Int(value.rounded())
        if rounded > 0 { return "+\(rounded)" }
        if rounded < 0 { return "−\(-rounded)" }
        return "0"
    }
}
