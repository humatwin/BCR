import Foundation

// Contrats de lecture publics du backend (dev/backend, étapes 5, 8, 9 et 10).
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

    private enum Keys: String, CodingKey { case bio, city, province, club, hand, disciplines }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        bio = try? container.decodeIfPresent(String.self, forKey: .bio)
        city = try? container.decodeIfPresent(String.self, forKey: .city)
        province = try? container.decodeIfPresent(String.self, forKey: .province)
        club = try? container.decodeIfPresent(String.self, forKey: .club)
        hand = try? container.decodeIfPresent(String.self, forKey: .hand)
        disciplines = try? container.decodeIfPresent([String].self, forKey: .disciplines)
    }
}

enum RatingPool: String, CaseIterable, Sendable {
    case singles, doubles, mixed
}

/// Cote BCR Glicko-2 v2 d'une discipline. Provisoire sous 15 matchs.
struct PlayerRating: Decodable, Sendable, Hashable {
    let pool: String
    let rating: Double
    let uncertainty: Double?
    let matches: Int?

    var isProvisional: Bool { (matches ?? 0) < 15 }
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

struct TimelineRating: Decodable, Sendable {
    let week: String
    let pool: String
    let rating: Double
    let uncertainty: Double?
    let played: Int?
    let provisional: Bool?
}

// MARK: Tournois

/// Tournoi du calendrier collecté, `bcr_find_events_v1`.
struct EventSummary: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let title: String
    let startsOn: String?
    let endsOn: String?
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

// MARK: Navigation

/// Destinations communes aux piles de navigation.
enum Route: Hashable {
    case players
    case player(id: String)
    case event(EventSummary)
    case match(event: String, day: String, match: String)
    case settings
    case styleGuide
}
