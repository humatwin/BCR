import Foundation

// Annonces « à la une » de l'accueil (migration 27, `docs/annonces-accueil.md` sur dev/backend).
// L'accueil lit `bcr_home_announcements_v1` (invités et sessions). L'administrateur les gère avec
// `bcr_admin_announcement*_v1` ; le serveur revérifie le rôle à chaque appel. Ce fichier ne dépend
// que de Foundation et du client : modèles, contrôles du formulaire et champs envoyés, testés à part.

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

// MARK: Administration

enum AnnouncementState: String, CaseIterable, Sendable {
    case draft, published, archived
}

/// Ce que l'administrateur voit d'une annonce dans sa liste.
enum AnnouncementStatus: Equatable, Sendable {
    case draft, live, scheduled, expired, archived
}

/// Actions de `bcr_admin_announcement_state_v1`.
enum AnnouncementAction: String, CaseIterable, Sendable {
    case publish, unpublish, archive, delete
}

/// Filtres de la liste d'administration (`p_state`). `all` n'envoie pas de filtre.
enum AnnouncementFilter: String, CaseIterable, Sendable {
    case live, draft, published, archived, all

    var parameter: String? { self == .all ? nil : rawValue }
}

/// Annonce complète, telle que l'administration la lit et l'écrit.
struct AdminAnnouncement: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let state: String
    let titleFr: String
    let titleEn: String?
    let bodyFr: String?
    let bodyEn: String?
    let labelFr: String?
    let labelEn: String?
    let linkKind: String?
    let linkTarget: String?
    let pin: Int?
    let startsAt: String
    let endsAt: String?
    let revision: Int
    let createdAt: String?
    let updatedAt: String?
    var photoId: String? = nil
    let publishedAt: String?
    /// En ligne maintenant, d'après l'heure du serveur.
    let live: Bool?

    var knownState: AnnouncementState? { AnnouncementState(rawValue: state) }

    func status(now: Date = Date()) -> AnnouncementStatus {
        switch knownState {
        case .archived: return .archived
        case .draft, nil: return .draft
        case .published:
            // `live` vient de l'horloge du serveur ; les dates départagent programmée et expirée.
            if live == true { return .live }
            if let start = AnnouncementTime.parse(startsAt), start > now { return .scheduled }
            if let end = AnnouncementTime.parse(endsAt), end <= now { return .expired }
            return live == false ? .expired : .live
        }
    }

    /// Actions proposées, dans l'ordre d'affichage. Seul un brouillon jamais publié se supprime ;
    /// sinon on archive (règle du serveur, `delete_denied`).
    var actions: [AnnouncementAction] {
        switch knownState {
        case .draft, nil:
            return publishedAt == nil ? [.publish, .delete] : [.publish, .archive]
        case .published:
            return [.unpublish, .archive]
        case .archived:
            return [.publish, .unpublish]
        }
    }
}

/// Réponse de `bcr_admin_announcements_v1`.
struct AdminAnnouncementPage: Decodable, Sendable {
    let total: Int
    let items: [AdminAnnouncement]
    let homeLimit: Int?
}

/// Réponse de `bcr_admin_announcement_save_v1` et `bcr_admin_announcement_state_v1` (`deleted`
/// après une suppression).
struct AdminAnnouncementResult: Decodable, Sendable {
    let announcement: AdminAnnouncement?
    let deleted: String?
}

/// Réponse de `bcr_admin_announcement_log_v1` : les 50 dernières actions, la plus récente d'abord,
/// chacune avec une copie de l'annonce.
struct AnnouncementLog: Decodable, Sendable {
    static let deleted = "delete"

    struct Entry: Decodable, Sendable {
        let action: String
        let revision: Int?
        let at: String?
        let snapshot: AdminAnnouncement?
    }

    let items: [Entry]
}

// MARK: Règles

/// Champs du formulaire, nommés comme le serveur les nomme dans `field`.
enum AnnouncementField: String, CaseIterable, Sendable {
    case titleFr = "title_fr", bodyFr = "body_fr", labelFr = "label_fr"
    case titleEn = "title_en", bodyEn = "body_en", labelEn = "label_en"
    case linkKind = "link_kind", linkTarget = "link_target"
    case pin
    case photo = "photo_jpeg"
    case startsAt = "starts_at", endsAt = "ends_at"

    /// Longueur maximale, en caractères comptés comme Postgres (points de code).
    var limit: Int? {
        switch self {
        case .titleFr, .titleEn: return 80
        case .bodyFr, .bodyEn: return 280
        case .labelFr, .labelEn: return 20
        case .linkTarget: return 500
        default: return nil
        }
    }
}

enum AnnouncementRules {
    static let homeLimit = 10

    /// Longueur au sens de Postgres `length()` : points de code Unicode.
    static func length(_ text: String) -> Int { text.unicodeScalars.count }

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

    /// Caractère de contrôle interdit (le saut de ligne est permis dans les textes longs).
    static func hasControl(_ text: String, multiline: Bool) -> Bool {
        text.unicodeScalars.contains { scalar in
            if multiline, scalar == "\n" { return false }
            return CharacterSet.controlCharacters.contains(scalar)
        }
    }
}

// MARK: Formulaire

/// Erreur affichée dans le formulaire : message du serveur et champ à corriger s'il le nomme.
struct AnnouncementFailure: Equatable, Sendable {
    let message: String
    let field: AnnouncementField?
    /// Révision périmée : l'annonce doit être rechargée avant toute nouvelle modification.
    let conflict: Bool

    init(_ error: Error) {
        let error = BCRError.from(error)
        field = error.field.flatMap(AnnouncementField.init(rawValue:))
        message = field == .photo ? AppLanguage.string("announcement.photo.refused") : error.text
        conflict = error.code == "conflict"
    }

    init(message: String, field: AnnouncementField?) {
        self.message = message
        self.field = field
        conflict = false
    }
}


/// Contenu du formulaire d'administration. Les textes sont gardés tels que saisis ; `values()`
/// les nettoie (espaces de bord retirés, vide → absent) comme le serveur.
struct AnnouncementDraft: Equatable, Sendable {
    var photoId: String?
    var photoJPEG: Data?
    var titleFr = ""
    var bodyFr = ""
    var labelFr = ""
    /// Version anglaise facultative. Sans titre anglais, l'annonce s'affiche en français pour tous.
    var english = false
    var titleEn = ""
    var bodyEn = ""
    var labelEn = ""
    var linkKind: AnnouncementLinkKind?
    var linkTarget = ""
    var pinned = false
    var pin = 1
    /// Début programmé ; sinon, la diffusion commence maintenant.
    var scheduled = false
    var startsAt = Date()
    var ends = false
    var endsAt = Date().addingTimeInterval(7 * 24 * 3600)

    init() {}

    init(_ announcement: AdminAnnouncement) {
        photoId = announcement.photoId
        titleFr = announcement.titleFr
        bodyFr = announcement.bodyFr ?? ""
        labelFr = announcement.labelFr ?? ""
        english = announcement.titleEn != nil
        titleEn = announcement.titleEn ?? ""
        bodyEn = announcement.bodyEn ?? ""
        labelEn = announcement.labelEn ?? ""
        linkKind = announcement.linkKind.flatMap(AnnouncementLinkKind.init(rawValue:))
        linkTarget = linkKind == nil ? "" : (announcement.linkTarget ?? "")
        pinned = announcement.pin != nil
        pin = announcement.pin ?? 1
        // Une annonce existante garde sa date de début telle quelle.
        scheduled = true
        startsAt = AnnouncementTime.parse(announcement.startsAt) ?? Date()
        if let end = AnnouncementTime.parse(announcement.endsAt) {
            ends = true
            endsAt = end
        }
    }

    private static func clean(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var cleanTarget: String? {
        guard linkKind != nil, let target = Self.clean(linkTarget) else { return nil }
        return linkKind == .event ? target.lowercased() : target
    }

    /// Les onze champs du serveur ; `.null` pour une valeur facultative absente.
    func values() -> [String: JSONValue] {
        let english = self.english && Self.clean(titleEn) != nil
        return [
            AnnouncementField.titleFr.rawValue: .optional(Self.clean(titleFr)),
            AnnouncementField.bodyFr.rawValue: .optional(Self.clean(bodyFr)),
            AnnouncementField.labelFr.rawValue: .optional(Self.clean(labelFr)),
            AnnouncementField.titleEn.rawValue: .optional(english ? Self.clean(titleEn) : nil),
            AnnouncementField.bodyEn.rawValue: .optional(english ? Self.clean(bodyEn) : nil),
            AnnouncementField.labelEn.rawValue: .optional(english ? Self.clean(labelEn) : nil),
            AnnouncementField.linkKind.rawValue: .optional(cleanTarget == nil ? nil : linkKind?.rawValue),
            AnnouncementField.linkTarget.rawValue: .optional(cleanTarget),
            AnnouncementField.pin.rawValue: pinned ? .int(pin) : .null,
            AnnouncementField.startsAt.rawValue: .optional(scheduled ? AnnouncementTime.string(startsAt) : nil),
            AnnouncementField.endsAt.rawValue: .optional(ends ? AnnouncementTime.string(endsAt) : nil),
        ]
    }

    /// `p_fields` à envoyer : à la création, les valeurs présentes seulement (le début vaut
    /// « maintenant » sans date) ; à la modification, les seules clés changées, `null` pour effacer.
    func fields(comparedTo original: AnnouncementDraft?) -> [String: JSONValue] {
        let before = original?.values() ?? [:]
        var changed = values().filter { (before[$0.key] ?? .null) != $0.value }
        if let photoJPEG {
            changed[AnnouncementField.photo.rawValue] = .string(photoJPEG.base64EncodedString())
        } else if original?.photoId != nil && photoId == nil {
            changed[AnnouncementField.photo.rawValue] = .null
        }
        return changed
    }

    /// Premier champ à corriger avant l'envoi, avec les mêmes règles que le serveur.
    func invalidField(now: Date = Date()) -> AnnouncementField? {
        let texts: [(AnnouncementField, String, Bool)] = [
            (.titleFr, titleFr, false), (.bodyFr, bodyFr, true), (.labelFr, labelFr, false),
            (.titleEn, english ? titleEn : "", false), (.bodyEn, english ? bodyEn : "", true),
            (.labelEn, english ? labelEn : "", false),
        ]
        if Self.clean(titleFr) == nil { return .titleFr }
        for (field, raw, multiline) in texts {
            guard let text = Self.clean(raw) else { continue }
            if let limit = field.limit, AnnouncementRules.length(text) > limit { return field }
            if AnnouncementRules.hasControl(text, multiline: multiline) { return field }
        }
        if english, Self.clean(titleEn) == nil, Self.clean(bodyEn) != nil || Self.clean(labelEn) != nil {
            return .titleEn
        }
        if let kind = linkKind {
            guard let target = cleanTarget, AnnouncementRules.length(target) <= 500 else { return .linkTarget }
            switch kind {
            case .url: if !AnnouncementRules.isWebLink(target) { return .linkTarget }
            case .event: if !AnnouncementRules.isEventID(target) { return .linkTarget }
            case .player: break
            }
        }
        if pinned, !(1...99).contains(pin) { return .pin }
        if ends, endsAt <= (scheduled ? startsAt : now) { return .endsAt }
        return nil
    }

    /// Nombre de caractères restants d'un champ limité (négatif s'il dépasse).
    func remaining(_ field: AnnouncementField) -> Int? {
        guard let limit = field.limit else { return nil }
        let text: String
        switch field {
        case .titleFr: text = titleFr
        case .bodyFr: text = bodyFr
        case .labelFr: text = labelFr
        case .titleEn: text = titleEn
        case .bodyEn: text = bodyEn
        case .labelEn: text = labelEn
        case .linkTarget: text = linkTarget
        default: return nil
        }
        return limit - AnnouncementRules.length(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
