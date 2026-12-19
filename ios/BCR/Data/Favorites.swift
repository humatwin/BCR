import Foundation

/// Favoris de cet appareil. Un même compte retrouve sa liste dans tous ses modes.
@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    enum Owner: Equatable {
        case guest
        case account(UUID)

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

    func deactivate() {
        owner = nil
        players = []
    }

    func erase() {
        if let owner { defaults.removeObject(forKey: owner.key) }
        deactivate()
    }
}
