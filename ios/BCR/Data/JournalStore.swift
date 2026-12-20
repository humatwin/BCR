import Foundation

/// Compte à rebours et dernière édition du Journal BCR (`bcr_journal_home_v1`), lus par l'accueil
/// et par les alertes locales. Une seule lecture partagée, relue après cinq minutes et au tirage vers
/// le bas. Sans réponse, l'accueil n'affiche rien du Journal : aucune erreur sur l'accueil.
@MainActor
final class JournalHomeStore: ObservableObject {
    static let shared = JournalHomeStore()

    @Published private(set) var home: JournalHome = .empty
    private(set) var loadedAt: Date?
    private var loading: Task<Void, Never>?

    var hasResponse: Bool { loadedAt != nil }

    func refreshIfStale(maxAge: TimeInterval = 300) async {
        if let loadedAt, Date().timeIntervalSince(loadedAt) < maxAge { return }
        await refresh()
    }

    func refresh() async {
        if let loading { return await loading.value }
        let task = Task { await self.fetch() }
        loading = task
        await task.value
        loading = nil
    }

    private func fetch() async {
        do {
            let response: JournalHome = try await BCRClient.shared.call("bcr_journal_home_v1")
            home = response
            loadedAt = Date()
        } catch {
            // Sans réseau : on garde la dernière réponse connue.
        }
    }

    // MARK: Ouverture sur la couverture

    /// Dernière édition ouverte d'office sur cet appareil : « le soir même, l'app s'ouvre sur la
    /// couverture », une seule fois par édition.
    private static let openedKey = "bcr.journal.opened"

    /// Mois à ouvrir maintenant, et marqué comme ouvert.
    func takeMonthToOpen() -> String? {
        let defaults = UserDefaults.standard
        guard let month = home.monthToOpen(alreadyOpened: defaults.string(forKey: Self.openedKey)) else { return nil }
        defaults.set(month, forKey: Self.openedKey)
        return month
    }

    /// Une édition ouverte autrement (alerte, carte) ne s'ouvre plus d'office.
    func markOpened(_ month: String) {
        if home.latest?.month == month { UserDefaults.standard.set(month, forKey: Self.openedKey) }
    }
}

/// Lectures ponctuelles des écrans du Journal.
enum JournalAPI {
    static func edition(_ month: String) async throws -> JournalEdition {
        let response: JournalEditionResponse = try await BCRClient.shared.call(
            "bcr_journal_edition_v1", ["p_month": .string(month)])
        return response.edition
    }

    static func archive(offset: Int) async throws -> [JournalArchiveItem] {
        let page: ItemsResponse<JournalArchiveItem> = try await BCRClient.shared.call(
            "bcr_journal_archive_v1", ["p_limit": .int(JournalRules.archivePage), "p_offset": .int(offset)])
        return page.items
    }

    static func appearances(_ player: String) async throws -> [JournalAppearance] {
        let page: ItemsResponse<JournalAppearance> = try await BCRClient.shared.call(
            "bcr_journal_player_v1", ["p_player": .string(player)])
        return page.items
    }

    static func personal(_ month: String, player: String) async throws -> JournalPersonal {
        try await BCRClient.shared.call("bcr_journal_personal_v1",
                                        ["p_month": .string(month), "p_player": .string(player)])
    }

    /// Édition absente, pas encore parue, retirée ou fiche masquée : un état vide, pas une erreur.
    static func isMissing(_ error: BCRError) -> Bool {
        ["not_found", "invalid_input", "player_unavailable"].contains(error.code ?? "")
    }
}

/// État de chargement des écrans du Journal.
enum JournalPhase<Value: Equatable>: Equatable {
    case loading
    case loaded(Value)
    case missing
    case failed(String)
}
