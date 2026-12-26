import Foundation

// Contrats de lecture publics du backend (dev/backend, étapes 2, 4 à 11).
// Les clés JSON en snake_case sont converties automatiquement (id_bcr → idBcr).
// Les champs facultatifs restent optionnels pour qu'un ajout côté serveur ne casse rien.

struct ItemsResponse<Item: Decodable & Sendable>: Decodable, Sendable {
    let items: [Item]
}

// MARK: Joueurs

/// Résultat de `bcr_find_profiles_v1`.
struct ProfileHit: Decodable, Sendable, Hashable, Identifiable {
    let idBcr: String
    let name: String
    let kind: String?
    /// Meilleure cote BCR et sa discipline (migration 25), `nil` sans cote.
    var bestRating: Double? = nil
    var bestPool: String? = nil
    /// Tournois joués dans les 365 derniers jours (migration 25).
    var tournaments: Int? = nil

    var id: String { idBcr }
    var isAmateur: Bool { kind == "amateur" }
}

/// Fiche publique, `bcr_profile_v1`.
struct PlayerProfile: Decodable, Sendable {
    let idBcr: String
    let name: String
    let kind: String?
    let fields: ProfileFields?
    let ratings: [PlayerRating]?

    var isAmateur: Bool { kind == "amateur" }

    func rating(for pool: RatingPool) -> PlayerRating? {
        ratings?.first { $0.pool == pool.rawValue }
    }
}

/// Personnalisation de la fiche. Lecture tolérante : un champ inattendu est ignoré.
struct ProfileFields: Decodable, Sendable {
    let bio: String?
    let city: String?
    let province: String?
    let club: String?
    let hand: String?
    let disciplines: [String]?
    /// Questionnaire « À propos » (migration 41) : année de naissance, début au badminton,
    /// idole et style de jeu, déclarés par le titulaire.
    let birthYear: Int?
    let playingSince: Int?
    let idol: String?
    let playStyle: String?

    private enum Keys: String, CodingKey {
        case bio, city, province, club, hand, disciplines, birthYear, playingSince, idol, playStyle
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        bio = try? container.decodeIfPresent(String.self, forKey: .bio)
        city = try? container.decodeIfPresent(String.self, forKey: .city)
        province = try? container.decodeIfPresent(String.self, forKey: .province)
        club = try? container.decodeIfPresent(String.self, forKey: .club)
        hand = try? container.decodeIfPresent(String.self, forKey: .hand)
        disciplines = try? container.decodeIfPresent([String].self, forKey: .disciplines)
        birthYear = try? container.decodeIfPresent(Int.self, forKey: .birthYear)
        playingSince = try? container.decodeIfPresent(Int.self, forKey: .playingSince)
        idol = try? container.decodeIfPresent(String.self, forKey: .idol)
        playStyle = try? container.decodeIfPresent(String.self, forKey: .playStyle)
    }
}

enum RatingPool: String, CaseIterable, Sendable {
    case singles, doubles, mixed
}

/// Cote BCR Glicko-2 v2 d'une discipline. Provisoire sous 15 matchs, sans division.
struct PlayerRating: Decodable, Sendable, Hashable {
    let pool: String
    let rating: Double
    let uncertainty: Double?
    let matches: Int?
    /// Division actuelle (migration 22), `nil` sous 15 matchs.
    let division: Division?
    /// Matchs qui manquent avant la première division, 0 si elle est atteinte.
    let matchesToDivision: Int?

    var isProvisional: Bool { (matches ?? 0) < 15 }

    var remainingToDivision: Int {
        guard division == nil else { return 0 }
        return max(matchesToDivision ?? (15 - (matches ?? 0)), 0)
    }
}

/// Page de `bcr_profile_timeline_v1`.
struct TimelinePage: Decodable, Sendable {
    let snapshot: String?
    let items: [TimelineEntry]
    let nextOffset: Int?
}

enum TimelineEntry: Decodable, Sendable {
    case match(TimelineMatch)
    case rating(TimelineRating)
    case other

    private enum Keys: String, CodingKey { case type }

    init(from decoder: Decoder) throws {
        let type = try decoder.container(keyedBy: Keys.self).decode(String.self, forKey: .type)
        switch type {
        case "match": self = .match(try TimelineMatch(from: decoder))
        case "rating": self = .rating(try TimelineRating(from: decoder))
        default: self = .other
        }
    }
}

struct TimelineMatch: Decodable, Sendable {
    let day: String
    let tournament: String?
    let match: String?
    let discipline: String?
    let kind: String?
    let gender: String?
    let age: String?
    let won: Bool?
    let side: String?
    let games: [[Int]]?

    /// Manches du point de vue du joueur : [lui, adversaires].
    var ownGames: [[Int]] {
        (games ?? []).map { game in
            guard game.count == 2 else { return game }
            return side == "B" ? [game[1], game[0]] : game
        }
    }
}

extension TimelineEntry {
    /// Jour du match ou lundi de la période de cote.
    var day: String? {
        switch self {
        case .match(let match): match.day
        case .rating(let rating): rating.week
        case .other: nil
        }
    }
}

/// Bilan de l'année : victoires sur matchs validés avec un résultat.
struct SeasonRecord: Sendable, Hashable {
    let year: Int
    let matches: Int
    let wins: Int

    /// Matchs de l'année civile `year` ayant un résultat, d'après la chronologie lue.
    static func make(from entries: [TimelineEntry], year: Int) -> SeasonRecord {
        let start = "\(year)-01-01", end = "\(year + 1)-01-01"
        var wins = 0, matches = 0
        for entry in entries {
            guard case .match(let match) = entry, match.day >= start, match.day < end,
                  let won = match.won else { continue }
            matches += 1
            if won { wins += 1 }
        }
        return SeasonRecord(year: year, matches: matches, wins: wins)
    }

    /// Pourcentage arrondi, ou nil sans match.
    var winRate: Int? { matches > 0 ? Int((Double(wins) / Double(matches) * 100).rounded()) : nil }
}

/// Noms de plusieurs tournois (`bcr_event_titles_v1`). Un tournoi sans nom n'y figure pas.
struct EventTitleList: Decodable, Sendable {
    let items: [EventTitle]
}

struct TimelineRating: Decodable, Sendable {
    let week: String
    let pool: String
    let rating: Double
    let uncertainty: Double?
    let played: Int?
    let provisional: Bool?
}

// MARK: Tournois

/// Tournoi du calendrier collecté, `bcr_find_events_v3` (lecture tolérante : les champs ajoutés
/// sont facultatifs, le direct et les favoris construisent aussi ce modèle).
struct EventSummary: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let title: String
    let startsOn: String?
    let endsOn: String?
    /// Circuit principal : `abc`, `rseq_university` ou `canada` ; `nil` pour les autres tournois.
    var circuit: String? = nil
    /// Les tournois liés au compte précèdent les dates à venir dans la réponse v3.
    var relation: String? = nil
}


struct EventTitle: Decodable, Sendable, Hashable {
    let id: String
    let title: String
}

struct CollectionState: Decodable, Sendable, Hashable {
    let state: String
    let checkedAt: String?
}

struct DayCounts: Decodable, Sendable, Hashable {
    let validated: Int?
    let correctionPending: Int?
    let pending: Int?
    let noResult: Int?
    let special: Int?

    var total: Int {
        [validated, correctionPending, pending, noResult, special].compactMap { $0 }.reduce(0, +)
    }
}

/// Vue d'ensemble d'un tournoi, `bcr_event_status_v1`.
struct EventStatus: Decodable, Sendable {
    struct Day: Decodable, Sendable, Hashable {
        let day: String
        let collection: CollectionState?
        let counts: DayCounts?
    }

    let snapshot: String?
    let event: EventTitle
    let days: [Day]
}

/// Rencontres d'une journée, `bcr_event_day_v1`.
struct EventDay: Decodable, Sendable {
    struct Item: Decodable, Sendable, Hashable {
        let match: String
        let status: String
        let discipline: String?
        let round: String?
        let slot: String?
        let kind: String?
        let gender: String?
        let age: String?

        /// Seuls les matchs validés ou en correction ont une fiche publique.
        var hasSheet: Bool { status == "validated" || status == "correction_pending" }
    }

    let snapshot: String?
    let day: String
    let collection: CollectionState?
    let items: [Item]
    let nextOffset: Int?
}

/// Fiche d'un match validé, `bcr_match_v1`.
struct MatchSheet: Decodable, Sendable {
    struct Player: Decodable, Sendable, Hashable {
        let idBcr: String?
        let name: String?
        let hidden: Bool?
    }

    struct Sides: Decodable, Sendable {
        let a: [Player]
        let b: [Player]

        private enum Keys: String, CodingKey { case a = "A", b = "B" }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            a = try container.decodeIfPresent([Player].self, forKey: .a) ?? []
            b = try container.decodeIfPresent([Player].self, forKey: .b) ?? []
        }
    }

    let event: EventTitle
    let day: String
    let match: String
    let discipline: String?
    let kind: String?
    let gender: String?
    let age: String?
    let round: String?
    let winner: String?
    let games: [[Int]]?
    let sides: Sides
    let sourceStatus: String?
}

// MARK: Classements (étape 11)

/// Listes de la cote BCR : Général messieurs et dames (moyenne des cotes classées), puis les cinq
/// disciplines. Le double messieurs et le double dames partagent la cote double. Le classement
/// national de Badminton Canada n'a que les cinq disciplines.
enum RankingBoard: String, CaseIterable, Sendable, Hashable {
    case om = "OM", ow = "OW", ms = "MS", ws = "WS", md = "MD", wd = "WD", xd = "XD"

    var isOverall: Bool { self == .om || self == .ow }
}

/// Règles d'entrée dans une liste : cote établie et match récent.
struct RankingRules: Decodable, Sendable, Hashable {
    let minMatches: Int?
    let inactiveAfterMonths: Int?
}

/// Une ligne de `bcr_rankings_v1`. `movement` vaut up, down, same ou new.
struct RankingItem: Decodable, Sendable, Hashable, Identifiable {
    let rank: Int
    let previousRank: Int?
    let movement: String?
    let idBcr: String
    let name: String
    let province: String?
    let rating: Double
    let uncertainty: Double?
    let matches: Int?
    let lastWeek: String?
    /// Division de la cote classée, `nil` pour le Général BCR (OM, OW) et pour une paire.
    let division: Division?
    /// `pair` en double et en mixte (migration 42), `player` sinon. Absent avant la migration 42.
    var kind: String? = nil
    /// Les deux joueurs d'une paire, dans l'ordre alphabétique. `nil` pour un joueur seul.
    var players: [Member]? = nil

    /// Un joueur d'une paire, avec sa propre cote et sa division.
    struct Member: Decodable, Sendable, Hashable {
        let idBcr: String
        let name: String
        let province: String?
        let rating: Double?
        let division: Division?
    }

    /// Un joueur peut figurer dans plusieurs paires : l'identifiant d'une ligne de paire réunit les deux fiches.
    var id: String { isPair ? members.map(\.idBcr).joined(separator: "+") : idBcr }

    var isPair: Bool { (players?.count ?? 0) > 1 }

    /// Joueurs de la ligne : les deux d'une paire, ou le joueur seul.
    var members: [Member] {
        if let players, !players.isEmpty { return players }
        return [Member(idBcr: idBcr, name: name, province: province, rating: rating, division: division)]
    }

    /// La fiche figure-t-elle sur cette ligne, seule ou en paire ?
    func includes(_ player: String?) -> Bool {
        guard let player else { return false }
        return members.contains { $0.idBcr == player }
    }
}

/// Page de `bcr_rankings_v1`, paginée par instantané.
struct RankingsPage: Decodable, Sendable {
    let snapshot: String?
    let asOf: String?
    let comparedTo: String?
    let board: String?
    let scope: String?
    let area: String?
    let age: String?
    let rules: RankingRules?
    let total: Int?
    let nextOffset: Int?
    let items: [RankingItem]
}

/// Pastilles de filtre d'une liste, `bcr_ranking_filters_v1`. Seules les listes non vides y figurent.
struct RankingFilters: Decodable, Sendable {
    struct Province: Decodable, Sendable, Hashable {
        let province: String
        let players: Int?
    }

    struct Age: Decodable, Sendable, Hashable {
        let age: String
        let players: Int?
    }

    let board: String?
    let provinces: [Province]
    let ages: [Age]

    private enum Keys: String, CodingKey { case board, provinces, ages }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        board = try container.decodeIfPresent(String.self, forKey: .board)
        provinces = try container.decodeIfPresent([Province].self, forKey: .provinces) ?? []
        ages = try container.decodeIfPresent([Age].self, forKey: .ages) ?? []
    }
}

/// Place d'un joueur dans chaque liste et raison d'une absence, `bcr_ranking_position_v1`.
struct RankingPosition: Decodable, Sendable {
    struct Position: Decodable, Sendable, Hashable {
        let board: String
        let scope: String
        let area: String?
        let age: String?
        let rank: Int
        let previousRank: Int?
        let movement: String?
        let of: Int?
    }

    /// `state` : ranked, provisional, inactive, gender_unknown, no_rating ou pending_refresh.
    struct Pool: Decodable, Sendable, Hashable {
        let pool: String
        let board: String?
        let state: String
        let matches: Int?
        let lastWeek: String?
        let division: Division?
        let matchesToDivision: Int?
    }

    /// Rang dans l'édition publiée du classement national de Badminton Canada.
    struct National: Decodable, Sendable, Hashable {
        let board: String
        let rank: Int
        let previousRank: Int?
        let movement: String?
        let points: Double?
        let week: String?
    }

    let asOf: String?
    /// Instantané des classements lus : à repasser à `bcr_rankings_v1` pour toute page après la première.
    let snapshot: String?
    let province: String?
    let positions: [Position]
    let pools: [Pool]
    let national: [National]

    private enum Keys: String, CodingKey { case asOf, snapshot, province, positions, pools, national }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        asOf = try container.decodeIfPresent(String.self, forKey: .asOf)
        snapshot = try container.decodeIfPresent(String.self, forKey: .snapshot)
        province = try container.decodeIfPresent(String.self, forKey: .province)
        positions = try container.decodeIfPresent([Position].self, forKey: .positions) ?? []
        pools = try container.decodeIfPresent([Pool].self, forKey: .pools) ?? []
        national = (try? container.decodeIfPresent([National].self, forKey: .national)) ?? []
    }
}

/// Page du classement officiel de Badminton Canada, `bcr_national_rankings_v1`. Rangs, points et
/// tournois sont ceux publiés, sans calcul de BCR. Un joueur n'est relié à sa fiche (`idBcr`) que
/// si son numéro et son nom correspondent.
struct NationalRankingsPage: Decodable, Sendable {
    struct Player: Decodable, Sendable, Hashable {
        let name: String
        let province: String?
        let idBcr: String?
    }

    struct Item: Decodable, Sendable, Hashable {
        let rank: Int
        let previousRank: Int?
        let movement: String?
        let points: Double?
        let tournaments: Int?
        let clubs: [String]?
        let players: [Player]
    }

    let source: String?
    let edition: Int?
    let week: String?
    let collectedAt: String?
    let board: String?
    let province: String?
    let total: Int?
    let nextOffset: Int?
    let items: [Item]
}

// MARK: Photos, compte et mesure d'usage

/// La galerie ne reçoit que les identifiants publics. Les aperçus viennent du service photo.
struct PlayerMediaPage: Decodable, Sendable {
    struct Item: Decodable, Sendable, Hashable {
        let mediaId: String?
        let publishedAt: String?
    }

    let items: [Item]
}

/// État de la session, `bcr_me_v1`. Sans jeton : toujours « guest ».
struct SessionState: Decodable, Sendable, Equatable {
    /// `guest`, `onboarding` (courriel confirmé, inscription BCR à faire) ou `ready`.
    let state: String
    let roles: [String]?
    let activeRole: String?
    /// Fiche de compétition gérée par le compte, et son état (`linked` ou `approved`).
    let athleteId: String?
    let association: String?
    let amateurId: String?
    let contractAccepted: Bool?
}

/// Réponse de `bcr_track_event_v1`.
struct TrackResult: Decodable, Sendable {
    let ok: Bool?
    let tracked: Bool?
}

// MARK: Navigation

/// Destinations communes aux piles de navigation.
enum Route: Hashable {
    case players
    case player(id: String)
    /// Face-à-face entre le joueur d'une fiche et un adversaire.
    case headToHead(player: String, opponent: String)
    case event(EventSummary)
    /// Tournoi connu par son seul identifiant (lien d'une annonce) : nom et dates relus.
    case eventLink(id: String)
    case match(event: String, day: String, match: String)
    case photographer
    case claim
    case accountMenu
    case settings
    case analyst
    case alerts
    /// Édition parue du Journal BCR, par son mois (`2026-11-01`).
    case journal(month: String)
    case journalArchive
    /// « Ton mois en chiffres » d'une fiche pour le mois d'une édition parue.
    case journalPersonal(month: String, player: String)
    /// Questionnaire « À propos » de sa propre fiche.
    case aboutMe(player: String)
}
