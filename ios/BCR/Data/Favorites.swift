import Foundation

/// Favoris de cet appareil. Un même compte retrouve sa liste dans tous ses modes.
@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    enum Owner: Equatable {
        case guest
        case account(UUID)

        var eventsKey: String { key + ".events" }

        var key: String {
            switch self {
            case .guest: "bcr.favorites.guest"
            case .account(let id): "bcr.favorites.\(id.uuidString)"
            }
        }
    }

    struct Player: Codable, Hashable, Identifiable, Sendable {
        let id: String
        let name: String
    }

    @Published private(set) var players: [Player] = []
    @Published private(set) var events: [EventSummary] = []
    private let defaults: UserDefaults
    private var owner: Owner?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func activate(_ owner: Owner, restoreLegacy: Bool = false) {
        self.owner = owner
        // L'ancienne liste appartenait à la session encore ouverte au lancement.
        let legacy = "bcr.favorites"
        if restoreLegacy, case .account = owner, let data = defaults.data(forKey: legacy),
           defaults.data(forKey: owner.key) == nil {
            defaults.set(data, forKey: owner.key)
            defaults.removeObject(forKey: legacy)
        }
        events = defaults.data(forKey: owner.eventsKey)
            .flatMap { try? JSONDecoder().decode([EventSummary].self, from: $0) } ?? []
        players = defaults.data(forKey: owner.key)
            .flatMap { try? JSONDecoder().decode([Player].self, from: $0) } ?? []
    }

    func contains(_ id: String) -> Bool { players.contains { $0.id == id } }

    func toggle(id: String, name: String) {
        guard let owner else { return }
        if contains(id) {
            players.removeAll { $0.id == id }
        } else {
            players.append(Player(id: id, name: name))
        }
        defaults.set(try? JSONEncoder().encode(players), forKey: owner.key)
    }

    func contains(event: EventSummary) -> Bool {
        events.contains { $0.id == event.id }
    }

    func toggle(event: EventSummary) {
        guard let owner else { return }
        if contains(event: event) {
            events.removeAll { $0.id == event.id }
        } else {
            events.insert(event, at: 0)
        }
        defaults.set(try? JSONEncoder().encode(events), forKey: owner.eventsKey)
    }

    func events(matching query: String) -> [EventSummary] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? events : events.filter { $0.title.localizedStandardContains(term) }
    }

    func deactivate() {
        owner = nil
        players = []
        events = []
    }

    func erase() {
        if let owner {
            defaults.removeObject(forKey: owner.key)
            defaults.removeObject(forKey: owner.eventsKey)
        }
        deactivate()
    }
}
