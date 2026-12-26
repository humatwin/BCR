import Foundation
import Observation

extension PlayerProfile {
    /// Seule la division actuelle compte, même si une autre discipline est sélectionnée.
    var isElite: Bool { ratings?.contains { $0.division?.tier == 6 } == true }
}

private struct ElitePlayers: Decodable, Sendable {
    let items: [String]
}

/// La recherche, les matchs et le classement général ne portent pas toutes les divisions.
/// Une seule vérification par identifiant visible, partagée par toutes les vues. Les noms qui
/// apparaissent ensemble partent dans un seul appel de 100 fiches au plus (migration 59).
@MainActor
final class EliteDirectory {
    static let shared = EliteDirectory(fetch: elitePlayers)
    static let batchSize = 100

    @Observable
    final class Status {
        fileprivate(set) var isElite = false
        fileprivate var checked: Date?
    }

    private var entries: [String: Status] = [:]
    private var observers: [String: Int] = [:]
    private var pending: [String] = []
    private var loading: Set<String> = []
    private var flush: Task<Void, Never>?
    private let fetch: @MainActor ([String]) async throws -> Set<String>
    private let lifetime: TimeInterval = 300

    /// `fetch` reçoit des identifiants distincts et renvoie ceux qui sont Élite.
    init(fetch: @escaping @MainActor ([String]) async throws -> Set<String>) {
        self.fetch = fetch
    }

    private static func elitePlayers(_ ids: [String]) async throws -> Set<String> {
        let list: ElitePlayers = try await BCRClient.shared.call(
            "bcr_elite_players_v1", ["p_players": .array(ids.map(JSONValue.string))])
        return Set(list.items)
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
        guard flush == nil else { return }
        flush = Task {
            // Court délai : les noms qui apparaissent ensemble sont lus ensemble.
            try? await Task.sleep(for: .milliseconds(60))
            await load()
        }
    }

    /// Un appel à la fois : les noms demandés pendant une lecture forment le lot suivant.
    private func load() async {
        while !pending.isEmpty {
            let batch = Array(pending.prefix(Self.batchSize))
            pending.removeFirst(batch.count)
            loading.formUnion(batch)
            let previous = batch.map { status(for: $0).checked }
            // Sans réponse, chaque nom garde son état ; une prochaine vérification réessaiera.
            if let elite = try? await fetch(batch) {
                for (id, checked) in zip(batch, previous) {
                    let entry = status(for: id)
                    // Une fiche lue entre-temps est plus récente que cette réponse.
                    guard entry.checked == checked else { continue }
                    // Une fiche devenue privée est absente : elle perd sa mise en évidence.
                    entry.isElite = elite.contains(id)
                    entry.checked = Date()
                }
            }
            loading.subtract(batch)
        }
        flush = nil
    }
}
