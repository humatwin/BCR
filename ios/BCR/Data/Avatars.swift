import Foundation
import UIKit

// Photos de profil des athlètes (migration 24) : compartiment public `bcr-avatars`, une photo par
// fiche à `<id_bcr>/avatar.jpg`. Lecture pour tous avec `bcr_avatars_v1`, dépôt par le titulaire.

private struct AvatarList: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let idBcr: String
        let avatarUrl: String
    }
    let items: [Item]
}

private struct AvatarSet: Decodable, Sendable {
    let avatarUrl: String?
}

/// Cache des liens de photos de profil, partagé par tous les écrans. Les fiches demandées en même
/// temps (une page de classement, par exemple) partent dans un seul appel de 100 fiches au plus.
@MainActor
final class AvatarCache: ObservableObject {
    static let shared = AvatarCache()

    /// Lien connu par fiche ; une fiche lue sans photo est enregistrée à `nil`.
    @Published private(set) var urls: [String: URL?] = [:]
    private var pending: Set<String> = []
    private var flush: Task<Void, Never>?

    func url(for player: String) -> URL? { urls[player] ?? nil }

    /// Demande la photo de ces fiches si elle n'est pas déjà connue.
    func request(_ players: [String]) {
        let missing = players.filter { urls[$0] == nil && !pending.contains($0) }
        guard !missing.isEmpty else { return }
        pending.formUnion(missing)
        guard flush == nil else { return }
        flush = Task { [weak self] in
            // Court délai : les lignes qui apparaissent ensemble sont lues ensemble.
            try? await Task.sleep(nanoseconds: 60_000_000)
            await self?.load()
        }
    }

    private func load() async {
        while !pending.isEmpty {
            let batch = Array(pending.prefix(100))
            pending.subtract(batch)
            do {
                let list: AvatarList = try await BCRClient.shared.call("bcr_avatars_v1", ["p_players": .array(batch.map(JSONValue.string))])
                var found: [String: URL?] = Dictionary(uniqueKeysWithValues: batch.map { ($0, nil) })
                for item in list.items { found[item.idBcr] = Self.absolute(item.avatarUrl) }
                urls.merge(found) { _, new in new }
            } catch {
                // Sans réponse, l'avatar générique reste affiché ; une prochaine demande réessaiera.
            }
        }
        flush = nil
    }

    /// Après un dépôt ou un retrait par le titulaire.
    func set(_ player: String, path: String?) {
        urls[player] = path.flatMap(Self.absolute)
    }

    nonisolated static func absolute(_ path: String) -> URL? {
        URL(string: path, relativeTo: BCRConfig.baseURL)?.absoluteURL
    }
}

enum AvatarUploadError: Error {
    case unreadable
    case tooLarge
}

/// Dépôt de la photo de profil par le titulaire de la fiche.
enum AvatarUploader {
    static let side: CGFloat = 512
    static let maxBytes = 1_000_000

    /// Recadre au centre en carré de 512 px et compresse en JPEG sous 1 Mo.
    static func prepare(_ data: Data) throws -> Data {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else {
            throw AvatarUploadError.unreadable
        }
        let edge = min(image.size.width, image.size.height)
        let scale = side / edge
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2,
                                  width: drawn.width, height: drawn.height))
        }
        for quality in [0.85, 0.75, 0.6, 0.45] {
            if let jpeg = square.jpegData(compressionQuality: quality), jpeg.count <= maxBytes { return jpeg }
        }
        throw AvatarUploadError.tooLarge
    }

    /// Dépose la photo puis la publie sur la fiche. Renvoie le nouveau lien.
    static func upload(_ data: Data, player: String) async throws -> URL? {
        let jpeg = try prepare(data)
        guard let token = try await AuthVault.shared.accessToken() else { throw BCRError.http(401) }
        var request = URLRequest(url: BCRConfig.baseURL
            .appendingPathComponent("storage/v1/object/bcr-avatars/\(player)/avatar.jpg"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue(BCRConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        // Remplace la photo précédente au même chemin.
        request.setValue("true", forHTTPHeaderField: "x-upsert")
        request.setValue("max-age=3600", forHTTPHeaderField: "cache-control")
        let response: URLResponse
        do {
            (_, response) = try await URLSession.shared.upload(for: request, from: jpeg)
        } catch {
            throw BCRError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw BCRError.format }
        guard (200..<300).contains(http.statusCode) else { throw BCRError.http(http.statusCode) }
        let result: AvatarSet = try await BCRClient.shared.call("bcr_set_avatar_v1", ["p_player": .string(player)])
        await MainActor.run { AvatarCache.shared.set(player, path: result.avatarUrl) }
        return result.avatarUrl.flatMap(AvatarCache.absolute)
    }

    /// Retire la photo de la fiche, puis efface le fichier.
    static func remove(player: String) async throws {
        let _: AvatarSet = try await BCRClient.shared.call("bcr_set_avatar_v1", [
            "p_player": .string(player), "p_remove": .bool(true),
        ])
        await MainActor.run { AvatarCache.shared.set(player, path: nil) }
        guard let token = try await AuthVault.shared.accessToken() else { return }
        var request = URLRequest(url: BCRConfig.baseURL
            .appendingPathComponent("storage/v1/object/bcr-avatars/\(player)/avatar.jpg"))
        request.httpMethod = "DELETE"
        request.setValue(BCRConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // Fichier resté en place si l'effacement échoue : il n'est plus affiché nulle part.
        _ = try? await URLSession.shared.data(for: request)
    }
}
