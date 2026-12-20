import Foundation

/// Seules les lignes affichées sont partagées avec l’extension, sans identifiant de compte ni jeton.
struct PlayerSnapshot: Codable, Equatable, Sendable {
    struct Row: Codable, Equatable, Sendable {
        let discipline: String
        let area: String
        let rank: Int?
        let previous: Int?
        let value: String?
        let edition: String?
    }

    let language: String
    let updated: Date
    let bcr: [Row]
    let national: [Row]

    private static var file: URL? {
        guard var host = Bundle.main.bundleIdentifier else { return nil }
        if host.hasSuffix(".widgets") { host.removeLast(".widgets".count) }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group." + host)?
            .appendingPathComponent("player-v1.json")
    }

    static func read() -> PlayerSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func save(_ snapshot: PlayerSnapshot?) throws {
        guard let file else { throw CocoaError(.fileNoSuchFile) }
        if let snapshot {
            try JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }
}
