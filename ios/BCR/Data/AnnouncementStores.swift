import Foundation

/// Annonces « à la une » de l'accueil (`bcr_home_announcements_v1`). Une seule lecture partagée :
/// relue à l'ouverture de l'accueil après cinq minutes et au tirage vers le bas. Sans annonce, ou sans réponse, l'accueil garde ses cartes
/// BCR par défaut : aucune erreur n'est affichée sur l'accueil.
@MainActor
final class HomeAnnouncementsStore: ObservableObject {
    static let shared = HomeAnnouncementsStore()

    @Published private(set) var items: [HomeAnnouncement] = []
    private var loadedAt: Date?
    private var loading = false

    /// Langue de l'app (celle des textes affichés), envoyée pour ne pas dépendre du compte.
    static var locale: String {
        (Bundle.main.preferredLocalizations.first ?? "fr").hasPrefix("en") ? "en" : "fr"
    }

    func refreshIfStale(maxAge: TimeInterval = 300) async {
        if let loadedAt, Date().timeIntervalSince(loadedAt) < maxAge { return }
        await refresh()
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let response: HomeAnnouncements = try await BCRClient.shared.call(
                "bcr_home_announcements_v1", ["p_locale": .string(Self.locale)])
            // Le serveur en sert 10 au plus ; la limite est gardée ici aussi.
            items = Array(response.items.prefix(AnnouncementRules.homeLimit))
            loadedAt = Date()
        } catch {
            // Sans réseau : on garde les dernières annonces connues (ou les cartes par défaut).
        }
    }
}
