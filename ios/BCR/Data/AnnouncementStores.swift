import Foundation

/// Annonces « à la une » de l'accueil (`bcr_home_announcements_v1`). Une seule lecture partagée :
/// relue à l'ouverture de l'accueil après cinq minutes et au tirage vers le bas. Sans annonce, ou sans réponse, l'accueil garde ses cartes
/// BCR par défaut : aucune erreur n'est affichée sur l'accueil.
@MainActor
final class HomeAnnouncementsStore: ObservableObject {
    static let shared = HomeAnnouncementsStore()

    @Published private(set) var items: [HomeAnnouncement] = []
    private var loadedAt: Date?
    private var loading: (locale: String, task: Task<Void, Never>)?
    private var loadedLocale: String?
    var hasCurrentResponse: Bool { loadedAt != nil && loadedLocale == Self.locale }

    /// Langue de l'app (celle des textes affichés), envoyée pour ne pas dépendre du compte.
    static var locale: String {
        AppLanguage.current.serverCode
    }

    func refreshIfStale(maxAge: TimeInterval = 300) async {
        if loadedLocale == Self.locale, let loadedAt, Date().timeIntervalSince(loadedAt) < maxAge { return }
        await refresh()
    }

    func refresh() async {
        let locale = Self.locale
        if let loading, loading.locale == locale { return await loading.task.value }
        loading?.task.cancel()
        if loadedLocale != locale { items = [] }
        let task = Task { await self.fetch(locale) }
        loading = (locale, task)
        await task.value
    }

    private func fetch(_ locale: String) async {
        defer { if !Task.isCancelled { loading = nil } }
        do {
            let response: HomeAnnouncements = try await BCRClient.shared.call(
                "bcr_home_announcements_v1", ["p_locale": .string(locale)])
            guard !Task.isCancelled, Self.locale == locale else { return }
            loadedLocale = locale
            // Le serveur en sert 10 au plus ; la limite est gardée ici aussi.
            items = Array(response.items.prefix(AnnouncementRules.homeLimit))
            loadedAt = Date()
        } catch {
            // Sans réseau : on garde les dernières annonces connues (ou les cartes par défaut).
        }
    }
}
