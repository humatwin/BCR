import SwiftUI

/// Photo d'une annonce publiée (`bcr_announcement_photo_v1`), affichée en fond de carte sur
/// l'accueil. Le choix et l'envoi des photos se font sur le site d'administration.
enum AnnouncementPhoto {
    struct Response: Decodable, Sendable { let jpeg: Data }
}

/// Photos d'annonces gardées en mémoire : le carrousel recrée ses cartes à chaque tour et ne doit
/// pas les retélécharger. Une photo remplacée reçoit un nouvel identifiant : rien à invalider.
@MainActor
final class AnnouncementPhotoStore {
    typealias Fetch = @MainActor (_ photoId: String) async throws -> Data

    static let shared = AnnouncementPhotoStore(fetch: download)

    private let memory = NSCache<NSString, UIImage>()
    private var running: [String: Task<UIImage?, Never>] = [:]
    private let fetch: Fetch

    init(fetch: @escaping Fetch) {
        self.fetch = fetch
        memory.countLimit = AnnouncementRules.homeLimit
    }

    func cached(_ photoId: String) -> UIImage? { memory.object(forKey: photoId as NSString) }

    /// Les demandes simultanées partagent un téléchargement, qui se termine même si la carte défile.
    /// Un échec n'est pas gardé : le prochain affichage réessaie.
    func load(_ photoId: String) async -> UIImage? {
        if let image = cached(photoId) { return image }
        if let task = running[photoId] { return await task.value }
        let task = Task { () -> UIImage? in
            defer { running[photoId] = nil }
            guard let data = try? await fetch(photoId), let image = UIImage(data: data) else { return nil }
            memory.setObject(image, forKey: photoId as NSString)
            return image
        }
        running[photoId] = task
        return await task.value
    }

    private static func download(_ photoId: String) async throws -> Data {
        let response: AnnouncementPhoto.Response = try await BCRClient.shared.call(
            "bcr_announcement_photo_v1", ["p_photo": .string(photoId)])
        return response.jpeg
    }
}

struct AnnouncementBackdrop: View {
    let photoId: String?
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            if let image = image ?? photoId.flatMap(AnnouncementPhotoStore.shared.cached) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .overlay(LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.85)],
                                            startPoint: .top, endPoint: .bottom))
            } else {
                Brand.heroGradient
                    .overlay(alignment: .topTrailing) {
                        BCRCourtMotif(opacity: 0.12, width: 190).offset(x: 60, y: -40)
                    }
            }
        }
        .accessibilityHidden(true)
        .task(id: photoId) {
            image = nil
            guard let photoId else { return }
            let loaded = await AnnouncementPhotoStore.shared.load(photoId)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
