import Foundation
import Observation

extension PlayerProfile {
    /// Seule la division actuelle compte, même si une autre discipline est sélectionnée.
    var isElite: Bool { ratings?.contains { $0.division?.tier == 6 } == true }
}

/// La recherche, les matchs et le classement général ne portent pas toutes les divisions.
/// Une seule vérification par identifiant visible, partagée par toutes les vues.
@MainActor
final class EliteDirectory {
    static let shared = EliteDirectory()

    @Observable
    final class Status {
        fileprivate(set) var isElite = false
        fileprivate var checked: Date?
    }

    private var entries: [String: Status] = [:]
    private var observers: [String: Int] = [:]
    private var pending: [String] = []
    private var loading: Set<String> = []
    private let fetch: @MainActor (String) async throws -> PlayerProfile
    private let lifetime: TimeInterval = 300

    init(fetch: @escaping @MainActor (String) async throws -> PlayerProfile = { id in
        try await BCRClient.shared.call("bcr_profile_v1", ["p_player": .string(id)])
    }) {
        self.fetch = fetch
    }

    func status(for id: String) -> Status {
        if let entry = entries[id] { return entry }
        let entry = Status()
        entries[id] = entry
        return entry
    }

    func record(_ profile: PlayerProfile) {
        let entry = status(for: profile.idBcr)
        pending.removeAll { $0 == profile.idBcr }
        entry.isElite = profile.isElite
        entry.checked = Date()
    }

    /// Un palier 6 suffit à confirmer le statut. Une division inférieure dans une liste
    /// ne dit rien des autres disciplines. Revérifier alors la fiche avant tout retrait.
    func record(rankings: [RankingItem]) {
        for item in rankings {
            if item.division?.tier == 6 {
                let entry = status(for: item.idBcr)
                entry.isElite = true
                entry.checked = Date()
            } else if item.division != nil, let entry = entries[item.idBcr], entry.isElite {
                entry.checked = nil
                if observers[item.idBcr] != nil { request(item.idBcr) }
            }
        }
    }

    /// Dès que la dernière vue disparaît, retirer ses lectures encore en attente.
    func watch(_ id: String) async {
        observers[id, default: 0] += 1
        defer {
            observers[id, default: 1] -= 1
            if observers[id] == 0 {
                observers[id] = nil
                pending.removeAll { $0 == id }
            }
        }
        try? await Task.sleep(for: .milliseconds(180))
        while !Task.isCancelled {
            request(id)
            let age = entries[id]?.checked.map { Date().timeIntervalSince($0) } ?? lifetime
            let delay = age < lifetime ? lifetime - age : lifetime
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    private func request(_ id: String) {
        guard !id.isEmpty, !loading.contains(id), !pending.contains(id) else { return }
        if let date = entries[id]?.checked, Date().timeIntervalSince(date) < lifetime { return }
        pending.append(id)
        startNext()
    }

    private func startNext() {
        guard loading.count < 3, !pending.isEmpty else { return }
        let id = pending.removeFirst()
        loading.insert(id)
        let entry = status(for: id)
        let previous = entry.checked
        Task {
            defer {
                loading.remove(id)
                startNext()
            }
            do {
                let profile = try await fetch(id)
                guard entry.checked == previous, profile.idBcr == id else { return }
                record(profile)
            } catch {
                // Une fiche devenue privée ne garde pas sa mise en évidence.
                if entry.checked == previous, BCRError.from(error).code == "unavailable" {
                    entry.isElite = false
                    entry.checked = Date()
                }
            }
        }
    }
}
