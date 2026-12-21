import SwiftUI

enum PhotoSite {
    static func origin(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else { return nil }
        return url
    }

    static let base: URL? = {
        let configured = Bundle.main.object(forInfoDictionaryKey: "BCRPhotoURL") as? String ?? ""
        #if DEBUG
        if BCRConfig.baseURL.host == "tfhofsevbgrdeypryuqk.supabase.co" {
            return origin("https://bcrapp.ca")
        }
        #endif
        return origin(configured)
    }()

    static func append(_ page: PlayerMediaPage, to previous: [UUID]) -> [UUID] {
        var seen = Set(previous)
        return previous + page.items.compactMap { item in
            guard let raw = item.mediaId, let id = UUID(uuidString: raw), seen.insert(id).inserted else { return nil }
            return id
        }
    }

    static func preview(_ base: URL, id: UUID, large: Bool) -> URL {
        var query = [URLQueryItem(name: "id", value: id.uuidString.lowercased())]
        if large { query.append(URLQueryItem(name: "large", value: "1")) }
        return base.appendingPathComponent("preview").appending(queryItems: query)
    }

    #if DEBUG
    // Safari utilise sa propre session. Aucun jeton ni paiement ne transite par le lien.
    static func studio(_ base: URL) -> URL {
        base.appendingPathComponent("photographe")
    }

    /// Lien « Vendre mes photos » déjà connecté : code de 2 minutes à usage unique (migration 50),
    /// placé dans le fragment pour qu'il n'atteigne aucun serveur Web. Le site l'efface aussitôt.
    static func studio(_ base: URL, code: String) -> URL {
        guard code.count == 64, code.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }),
              var parts = URLComponents(url: studio(base), resolvingAgainstBaseURL: false) else { return studio(base) }
        parts.fragment = "connexion=" + code
        return parts.url ?? studio(base)
    }

    /// Demande le code au serveur. En cas d'échec, le site s'ouvre quand même et propose la connexion.
    static func signedStudio(_ base: URL) async -> URL {
        struct Handoff: Decodable, Sendable { let code: String }
        guard let result: Handoff = try? await BCRClient.shared.call("bcr_web_handoff_v1") else { return studio(base) }
        return studio(base, code: result.code)
    }

    static func sale(_ base: URL, id: UUID) -> URL {
        base.appendingPathComponent("photos").appendingPathComponent(id.uuidString.lowercased())
    }

    static func signedPreview(_ url: URL) async throws -> URL {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let raw = components?.queryItems?.first(where: { $0.name == "id" })?.value,
              UUID(uuidString: raw) != nil else { throw BCRError.format }
        let large = components?.queryItems?.contains(where: { $0.name == "large" }) == true
        var request = URLRequest(url: BCRConfig.baseURL.appendingPathComponent("functions/v1/bcr-web/bcr_media_url_v1"))
        request.httpMethod = "POST"
        request.setValue(BCRConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["p_media": raw, "p_size": large ? "large" : "thumb"])
        let (data, response) = try await URLSession.shared.data(for: request)
        struct Signed: Decodable { let url: URL }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let signed = try? JSONDecoder().decode(Signed.self, from: data).url,
              signed.scheme == "https", signed.host == BCRConfig.baseURL.host,
              signed.path == "/storage/v1/object/sign/bcr-previews/" + raw + (large ? "/watermarked" : "/thumb")
        else { throw BCRError.format }
        return signed
    }
    #endif
}

struct ProfilePhotos: View {
    @ObservedObject var store: ProfileStore
    @State private var selected: Selection?
    private struct Selection: Identifiable { let id: UUID }

    var body: some View {
        VStack(spacing: Brand.Space.md) {
            if let base = PhotoSite.base {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 4)], spacing: 4) {
                    ForEach(store.photos, id: \.self) { id in
                        Button { selected = Selection(id: id) } label: {
                            Color.clear.aspectRatio(1, contentMode: .fit)
                                .overlay { PhotoImage(url: PhotoSite.preview(base, id: id, large: false), cropped: true) }
                                .clipped().contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("photo.open")
                    }
                }
                .sheet(item: $selected) { item in
                    PhotoDetail(base: base, id: item.id)
                }
            }
            switch store.photoPhase {
            case .idle, .loading:
                ProgressView("state.loading")
            case .failed:
                Text("photos.error")
                Button("retry") { Task { await store.loadPhotos(more: !store.photos.isEmpty) } }
            case .loaded:
                if store.photos.isEmpty {
                    Image(systemName: "camera").font(.largeTitle).accessibilityHidden(true)
                    Text("photos.none")
                } else if PhotoSite.base == nil {
                    let key: LocalizedStringKey = store.morePhotos
                        ? "photos.many \(store.photos.count)" : "photos.count \(store.photos.count)"
                    Text(key)
                } else if store.morePhotos {
                    Button("photo.more") { Task { await store.loadPhotos(more: true) } }
                }
            }
            #if DEBUG
            if let base = PhotoSite.base {
                // Invitation à parcourir le catalogue complet sur le site.
                Text("photo.all.invite")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Link(destination: base) { Label("photo.all", systemImage: "photo.on.rectangle") }
                    .buttonStyle(BCRButtonStyle(.secondary))
            }
            #endif
        }
        .foregroundStyle(Brand.soft)
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.vertical, Brand.Space.md)
    }
}

private struct PhotoImage: View {
    let url: URL
    var cropped = false
    @State private var retry = 0
    @State private var signed: URL?
    @State private var unavailable = false

    var body: some View {
        #if DEBUG
        let source = signed
        #else
        let source = url
        #endif
        AsyncImage(url: source) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: cropped ? .fill : .fit)
            case .failure:
                if cropped { Image(systemName: "photo.badge.exclamationmark") }
                else { Button("retry") { retry += 1 } }
            default:
                if unavailable { Button("retry") { retry += 1 } }
                else { ProgressView() }
            }
        }
        .id(retry)
        #if DEBUG
        .task(id: url.absoluteString + String(retry)) {
            unavailable = false
            signed = nil
            do {
                let newURL = try await PhotoSite.signedPreview(url)
                if !Task.isCancelled { signed = newURL }
            } catch {
                if !Task.isCancelled { unavailable = true }
            }
        }
        #endif
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.raised)
    }
}

private struct PhotoDetail: View {
    let base: URL
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var cents: Int?

    var body: some View {
        NavigationStack {
            VStack(spacing: Brand.Space.lg) {
                PhotoImage(url: PhotoSite.preview(base, id: id, large: true))
                #if DEBUG
                if let cents {
                    Link(destination: PhotoSite.sale(base, id: id)) {
                        HStack {
                            Text("photo.buy")
                            Text(Decimal(cents) / 100, format: .currency(code: "CAD"))
                        }
                    }.buttonStyle(BCRButtonStyle(.important))
                }
                #endif
            }
            .padding(Brand.Space.lg)
            .navigationTitle("photos.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("announcement.close") { dismiss() } }
            #if DEBUG
            .task {
                struct Offer: Decodable, Sendable {
                    let forSale: Bool
                    let priceCents: Int?
                    let own: Bool?
                    let purchased: Bool
                }
                let offer: Offer? = try? await BCRClient.shared.call(
                    "bcr_photo_offer_v1", ["p_media": .string(id.uuidString.lowercased())]
                )
                if let offer, offer.forSale, !offer.purchased, offer.own != true {
                    cents = offer.priceCents
                }
            }
            #endif
        }
    }
}

struct PhotographerView: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var account = AccountStore.shared
    @State private var opening = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                Label("photographer.group.photos", systemImage: "camera.aperture")
                    .font(Brand.TypeStyle.sectionDisplay)
                Text("photo.flow").foregroundStyle(Brand.soft)
                if account.me?.contractAccepted == true {
                    Label("photo.signed", systemImage: "checkmark.circle.fill").foregroundStyle(Brand.gain)
                    #if DEBUG
                    if let base = PhotoSite.base {
                        // Le site s'ouvre connecté au même compte BCR, sans nouvelle saisie.
                        Button {
                            opening = true
                            Task {
                                openURL(await PhotoSite.signedStudio(base))
                                opening = false
                            }
                        } label: {
                            HStack {
                                Text("photo.studio")
                                if opening { ProgressView() }
                            }
                        }
                        .buttonStyle(BCRButtonStyle(.important))
                        .disabled(opening)
                    } else { Text("photo.offline") }
                    #endif
                } else {
                    Text("photographer.contract.detail")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Brand.Space.lg)
        }
        .bcrPushedScreen("more.photographer")
    }
}
