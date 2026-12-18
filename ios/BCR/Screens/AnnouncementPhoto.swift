import PhotosUI
import SwiftUI

enum AnnouncementPhoto {
    struct Response: Decodable, Sendable { let jpeg: Data }

    /// Rééchantillonnage orienté, puis nouveau JPEG sans les métadonnées de la photothèque.
    static func prepare(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            throw AvatarUploadError.unreadable
        }
        for side in [1440, 1024, 720] {
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                           kCGImageSourceCreateThumbnailWithTransform: true,
                           kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw AvatarUploadError.unreadable }
            let image = UIImage(cgImage: cg)
            for quality in [0.86, 0.7, 0.55] {
                if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= 300_000 { return jpeg }
            }
        }
        throw AvatarUploadError.tooLarge
    }
}

struct AnnouncementPhotoPicker: View {
    @Binding var draft: AnnouncementDraft
    @Binding var loading: Bool
    @State private var item: PhotosPickerItem?
    @State private var failed = false

    var body: some View {
        let hasPhoto = draft.photoJPEG != nil || draft.photoId != nil
        PhotosPicker(selection: $item, matching: .images) {
            Label(hasPhoto ? "announcement.photo.change" : "announcement.photo.add", systemImage: "photo")
        }
        .disabled(loading)
        .onChange(of: item) { _, selected in
            guard let selected else { return }
            loading = true
            failed = false
            Task {
                defer { loading = false; item = nil }
                do {
                    guard let input = try await selected.loadTransferable(type: Data.self) else {
                        throw AvatarUploadError.unreadable
                    }
                    draft.photoJPEG = try await Task.detached { try AnnouncementPhoto.prepare(input) }.value
                } catch { failed = true }
            }
        }
        if loading { ProgressView() }
        if failed { Text("avatar.unreadable").foregroundStyle(Brand.action) }
        if hasPhoto && !loading {
            Button("avatar.remove", role: .destructive) {
                draft.photoJPEG = nil
                draft.photoId = nil
                failed = false
            }
        }
    }
}

struct AnnouncementBackdrop: View {
    let photoId: String?
    var jpeg: Data?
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
        .task(id: Source(id: photoId, jpeg: jpeg)) {
            image = nil
            if let jpeg {
                image = UIImage(data: jpeg)
            } else if let photoId {
                let response: AnnouncementPhoto.Response? = try? await BCRClient.shared.call(
                    "bcr_announcement_photo_v1", ["p_photo": .string(photoId)])
                guard !Task.isCancelled, let response else { return }
                image = UIImage(data: response.jpeg)
            }
        }
    }

    private struct Source: Equatable {
        let id: String?
        let jpeg: Data?
    }
}
