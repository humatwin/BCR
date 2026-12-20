import Foundation

// Annonces « à la une » de l'accueil (migration 27, `docs/annonces-accueil.md` sur dev/backend).
// L'app ne fait que lire `bcr_home_announcements_v1` (invités et sessions) : la publication se fait
// sur le site d'administration, hors de l'app. Ce fichier ne dépend que de Foundation, testé à part.

// MARK: Dates du backend

/// Horodatages Postgres (`2026-12-17T03:00:00.123456+00:00`) lus et écrits en ISO 8601.
enum AnnouncementTime {
    private static func formatter(fractional: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return formatter
    }

    /// Lecture tolérante : avec ou sans fraction de seconde (les microsecondes de Postgres sont
    /// ramenées aux millisecondes, que tous les lecteurs ISO 8601 acceptent).
    static func parse(_ text: String?) -> Date? {
        guard var text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if let dot = text.firstIndex(of: "."), let zone = text[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let digits = text[text.index(after: dot)..<zone]
            let millis = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
            text = String(text[..<dot]) + "." + millis + String(text[zone...])
            return formatter(fractional: true).date(from: text)
        }
        return formatter(fractional: false).date(from: text)
    }

    /// Écriture en UTC, à la seconde : `2026-12-17T03:00:00Z`.
    static func string(_ date: Date) -> String {
        formatter(fractional: false).string(from: date)
    }
}

// MARK: Lien

/// Où mène une annonce : page web (navigateur intégré), fiche joueur ou fiche du tournoi.
enum AnnouncementDestination: Hashable, Sendable {
    case web(URL)
    case player(String)
    case event(String)

    /// `nil` pour un type inconnu ou une cible inutilisable : l'annonce s'affiche alors sans lien.
    init?(kind: String?, target: String?) {
        guard let kind, let target = target?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty
        else { return nil }
        switch kind {
        case AnnouncementLinkKind.url.rawValue:
            guard AnnouncementRules.isWebLink(target), let url = URL(string: target) else { return nil }
            self = .web(url)
        case AnnouncementLinkKind.player.rawValue:
            self = .player(target)
        case AnnouncementLinkKind.event.rawValue:
            guard AnnouncementRules.isEventID(target) else { return nil }
            self = .event(target.lowercased())
        default:
            return nil
        }
    }
}

enum AnnouncementLinkKind: String, CaseIterable, Sendable {
    case url, player, event
}

// MARK: Accueil

/// Annonce de l'accueil, dans la langue servie (repli sur le français côté serveur).
struct HomeAnnouncement: Decodable, Sendable, Hashable, Identifiable {
    struct Link: Decodable, Sendable, Hashable {
        let kind: String
        let target: String
    }

    let id: String
    let title: String
    let body: String?
    let label: String?
    let locale: String?
    /// `null` quand la fiche est devenue privée ou que le tournoi a disparu : l'annonce reste.
    let link: Link?
    /// Photo de fond choisie sur le site d'administration, lue par `bcr_announcement_photo_v1`.
    var photoId: String? = nil
    let pinned: Bool?
    let startsAt: String?
    let endsAt: String?

    var destination: AnnouncementDestination? {
        AnnouncementDestination(kind: link?.kind, target: link?.target)
    }
}

/// Réponse de `bcr_home_announcements_v1`.
struct HomeAnnouncements: Decodable, Sendable {
    let locale: String?
    let asOf: String?
    let items: [HomeAnnouncement]
}

// MARK: Règles

enum AnnouncementRules {
    static let homeLimit = 10

    /// Adresse `https://` sans espace (pas de `http:` ni `javascript:`), comme le serveur.
    static func isWebLink(_ text: String) -> Bool {
        guard text.hasPrefix("https://"), text.count > "https://".count else { return false }
        return !text.unicodeScalars.contains { CharacterSet.whitespacesAndNewlines.contains($0) }
    }

    /// UUID d'un tournoi collecté. Le serveur exige des minuscules : l'app les met elle-même.
    static func isEventID(_ text: String) -> Bool {
        let parts = text.lowercased().split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [8, 4, 4, 4, 12] else { return false }
        return parts.allSatisfy { $0.allSatisfy { $0.isHexDigit && $0.isASCII } }
    }
}
