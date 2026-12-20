import Foundation

/// Mesure d'usage pseudonyme (`bcr_track_event_v1`), désactivée par défaut.
///
/// Règles du backend (étape 4) : rien n'est envoyé sans accord explicite ; après accord, un
/// identifiant aléatoire local (UUID v4) est gardé au plus 90 jours et effacé au retrait.
/// Jamais de termes de recherche, de texte libre, de position ni d'identifiant de compte.
@MainActor
final class UsageTracker: ObservableObject {
    static let shared = UsageTracker()

    enum Event: String {
        case open, rankings, profile, tournaments, search, matches
    }

    @Published var consent: Bool {
        didSet { if consent != oldValue { consentChanged() } }
    }

    private let defaults: UserDefaults
    /// Un même signal n'est envoyé qu'une fois par lancement.
    private var sent: Set<String> = []
    private static let lifetime: TimeInterval = 90 * 24 * 3600

    private enum Key {
        static let consent = "bcr.usage.consent"
        static let guest = "bcr.usage.guest"
        static let since = "bcr.usage.since"
    }

    /// Faux tant que l'interrupteur des Réglages est retiré (demande du 2026-12-20) : sans lui,
    /// un accord ne pourrait plus être retiré, donc aucun n'est gardé.
    static let switchAvailable = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        consent = defaults.bool(forKey: Key.consent)
        if !Self.switchAvailable && consent { erase() }
    }

    func track(_ event: Event, player: String? = nil) {
        guard consent, let guest = guestID() else { return }
        guard sent.insert(event.rawValue + (player ?? "")).inserted else { return }
        var params: [String: JSONValue] = [
            "p_event": .string(event.rawValue), "p_consent": .bool(true), "p_guest": .string(guest),
        ]
        if let player { params["p_player"] = .string(player) }
        Task {
            // Envoi hors du chemin d'affichage ; un échec est sans effet pour l'utilisateur.
            _ = try? await BCRClient.shared.call("bcr_track_event_v1", params) as TrackResult
        }
    }

    func erase() {
        consent = false
        sent.removeAll()
        for key in [Key.consent, Key.guest, Key.since] { defaults.removeObject(forKey: key) }
    }

    private func consentChanged() {
        defaults.set(consent, forKey: Key.consent)
        sent = []
        if consent {
            track(.open)
        } else {
            // Retrait : l'identifiant local est effacé.
            defaults.removeObject(forKey: Key.guest)
            defaults.removeObject(forKey: Key.since)
        }
    }

    /// Identifiant pseudonyme de l'installation, renouvelé après 90 jours.
    private func guestID() -> String? {
        if let stored = defaults.string(forKey: Key.guest),
           let since = defaults.object(forKey: Key.since) as? Date,
           Date().timeIntervalSince(since) < Self.lifetime {
            return stored
        }
        let fresh = UUID().uuidString.lowercased()
        defaults.set(fresh, forKey: Key.guest)
        defaults.set(Date(), forKey: Key.since)
        return fresh
    }
}
