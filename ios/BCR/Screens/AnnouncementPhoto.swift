import SwiftUI

/// Photo d'une annonce publiée (`bcr_announcement_photo_v1`), affichée en fond de carte sur
/// l'accueil. Le choix et l'envoi des photos se font sur le site d'administration.
enum AnnouncementPhoto {
    struct Response: Decodable, Sendable { let jpeg: Data }
}

struct AnnouncementBackdrop: View {
    let photoId: String?
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            if let image {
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
            if let photoId {
                let response: AnnouncementPhoto.Response? = try? await BCRClient.shared.call(
                    "bcr_announcement_photo_v1", ["p_photo": .string(photoId)])
                guard !Task.isCancelled, let response else { return }
                image = UIImage(data: response.jpeg)
            }
        }
    }
}
