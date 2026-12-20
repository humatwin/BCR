import Foundation

/// Annonces « à la une » de l'accueil (`bcr_home_announcements_v1`). Une seule lecture partagée :
/// relue à l'ouverture de l'accueil après cinq minutes, au tirage vers le bas et après chaque
/// changement fait dans l'administration. Sans annonce, ou sans réponse, l'accueil garde ses cartes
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

/// Liste d'administration des annonces (`bcr_admin_announcements_v1`), filtrée et paginée, et les
/// écritures (`…_save_v1`, `…_state_v1`). Le rôle administrateur est revérifié par le serveur.
@MainActor
final class AdminAnnouncementsStore: ObservableObject {
    @Published private(set) var items: [AdminAnnouncement] = []
    @Published private(set) var total = 0
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var loadingMore = false
    @Published var filter = AnnouncementFilter.all

    private let pageSize = 30
    private var generation = 0

    var canLoadMore: Bool { items.count < total }

    func loadIfNeeded() async {
        if phase == .idle { await load() }
    }

    func load() async {
        generation += 1
        let current = generation
        phase = .loading
        do {
            let page = try await fetch(offset: 0)
            guard current == generation else { return }
            items = page.items
            total = page.total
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
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            total = page.total
        } catch {
            total = items.count
        }
    }

    private func fetch(offset: Int) async throws -> AdminAnnouncementPage {
        try await BCRClient.shared.call("bcr_admin_announcements_v1", [
            "p_state": .optional(filter.parameter), "p_limit": .int(pageSize), "p_offset": .int(offset),
        ])
    }

    /// Crée (`original` nul) ou modifie une annonce. Rien n'est envoyé si rien n'a changé.
    func save(_ draft: AnnouncementDraft, original: AdminAnnouncement?) async throws -> AdminAnnouncement? {
        let fields = draft.fields(comparedTo: original.map(AnnouncementDraft.init))
        if let original, fields.isEmpty { return original }
        var params: [String: JSONValue] = ["p_fields": .object(fields)]
        if let original {
            params["p_id"] = .string(original.id)
            params["p_revision"] = .int(original.revision)
        }
        let result: AdminAnnouncementResult = try await BCRClient.shared.call("bcr_admin_announcement_save_v1", params)
        if let saved = result.announcement { didChange(saved) }
        return result.announcement
    }

    /// Publier, remettre en brouillon, archiver ou supprimer. Renvoie l'annonce à jour, `nil` après
    /// une suppression.
    func perform(_ action: AnnouncementAction, on announcement: AdminAnnouncement) async throws -> AdminAnnouncement? {
        let result: AdminAnnouncementResult = try await BCRClient.shared.call("bcr_admin_announcement_state_v1", [
            "p_id": .string(announcement.id), "p_revision": .int(announcement.revision),
            "p_action": .string(action.rawValue),
        ])
        if let updated = result.announcement {
            didChange(updated)
        } else {
            items.removeAll { $0.id == announcement.id }
            total = max(0, total - 1)
        }
        await HomeAnnouncementsStore.shared.refresh()
        return result.announcement
    }

    /// Relit une annonce après un conflit de révision. La dernière ligne de son historique
    /// (`bcr_admin_announcement_log_v1`) porte une copie de son état actuel ; `nil` si elle a été
    /// supprimée entre-temps.
    func reload(_ id: String) async throws -> AdminAnnouncement? {
        let log: AnnouncementLog = try await BCRClient.shared.call("bcr_admin_announcement_log_v1", ["p_id": .string(id)])
        guard let latest = log.items.first, latest.action != AnnouncementLog.deleted else {
            items.removeAll { $0.id == id }
            return nil
        }
        if let snapshot = latest.snapshot { didChange(snapshot) }
        return latest.snapshot
    }

    private func didChange(_ announcement: AdminAnnouncement) {
        if let index = items.firstIndex(where: { $0.id == announcement.id }) {
            items[index] = announcement
        } else {
            items.insert(announcement, at: 0)
            total += 1
        }
    }
}
