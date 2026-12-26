import SwiftUI

enum PhotoSite {
    static func origin(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else { return nil }
        return url
    }

    /// Site BCR Photos (`BCR_PHOTO_URL`), pour le lien neutre de la fiche et le studio
    /// du photographe (toutes versions) et, en Debug seulement, les liens d'achat.
    static let base: URL? = origin(Bundle.main.object(forInfoDictionaryKey: "BCRPhotoURL") as? String ?? "")

    /// Accueil de BCR Photos. `?photos` mène à la boutique, que le site l'ait à `/` ou à `/photos`.
    static func catalogue(_ base: URL) -> URL {
        base.appending(path: "/").appending(queryItems: [URLQueryItem(name: "photos", value: nil)])
    }

    static func append(_ page: PlayerMediaPage, to previous: [UUID]) -> [UUID] {
        var seen = Set(previous)
        return previous + page.items.compactMap { item in
            guard let raw = item.mediaId, let id = UUID(uuidString: raw), seen.insert(id).inserted else { return nil }
            return id
        }
    }

    /// Adresse qui signe un aperçu (`bcr_media_url_v1`, 60 secondes) : le service média
    /// (`BCR_MEDIA_URL`) s'il est réglé, sinon la fonction Edge `bcr-web` du projet configuré
    /// (déployée sur BCR-staging et en production). Une adresse de service non chiffrée : nil.
    static func previewEndpoint(media: String?, config: BCRConfig.Values) -> URL? {
        if let url = BCRConfig.httpsURL(media) { return url.appendingPathComponent("bcr_media_url_v1") }
        guard (media ?? "").isEmpty else { return nil }
        return config.baseURL.appendingPathComponent("functions/v1/bcr-web/bcr_media_url_v1")
    }

    static var previewsAvailable: Bool {
        previewEndpoint(media: Bundle.main.object(forInfoDictionaryKey: "BCRMediaURL") as? String, config: BCRConfig.current) != nil
    }

    /// Seul un lien signé du stockage `bcr-previews` du projet configuré est affiché.
    static func acceptsSigned(_ url: URL, id: UUID, large: Bool, config: BCRConfig.Values) -> Bool {
        url.scheme == "https" && url.host == config.baseURL.host && url.user == nil && url.password == nil
            && url.path == "/storage/v1/object/sign/bcr-previews/" + id.uuidString.lowercased()
            + (large ? "/watermarked" : "/thumb")
    }

    /// Demande un lien d'aperçu signé, sans session (route invité du service : jamais de téléchargement).
    static func signedPreview(id: UUID, large: Bool) async throws -> URL {
        let config = BCRConfig.current
        guard let endpoint = previewEndpoint(media: Bundle.main.object(forInfoDictionaryKey: "BCRMediaURL") as? String,
                                             config: config) else { throw BCRError.format }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        if endpoint.host == config.baseURL.host {
            request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["p_media": id.uuidString.lowercased(), "p_size": large ? "large" : "thumb"])
        let (data, response) = try await URLSession.shared.data(for: request)
        struct Signed: Decodable { let url: URL }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let signed = try? JSONDecoder().decode(Signed.self, from: data).url,
              acceptsSigned(signed, id: id, large: large, config: config)
        else { throw BCRError.format }
        return signed
    }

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

    #if DEBUG
    static func sale(_ base: URL, id: UUID) -> URL {
        base.appendingPathComponent("photos").appendingPathComponent(id.uuidString.lowercased())
    }
    #endif
}

struct ProfilePhotos: View {
    @ObservedObject var store: ProfileStore
    @State private var selected: Selection?
    private struct Selection: Identifiable { let id: UUID }

    var body: some View {
        VStack(spacing: Brand.Space.md) {
            if PhotoSite.previewsAvailable, !store.photos.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 4)], spacing: 4) {
                    ForEach(store.photos, id: \.self) { id in
                        Button { selected = Selection(id: id) } label: {
                            Color.clear.aspectRatio(1, contentMode: .fit)
                                .overlay { PhotoImage(id: id, large: false, cropped: true) }
                                .clipped().contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("photo.open")
                    }
                }
                .sheet(item: $selected) { item in
                    PhotoDetail(id: item.id)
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
                } else if !PhotoSite.previewsAvailable {
                    let key: LocalizedStringKey = store.morePhotos
                        ? "photos.many \(store.photos.count)" : "photos.count \(store.photos.count)"
                    Text(key)
                } else if store.morePhotos {
                    Button("photo.more") { Task { await store.loadPhotos(more: true) } }
                }
            }
            if let base = PhotoSite.base {
                // Présent aussi dans la version App Store : le libellé ne parle ni d'achat ni de prix (règle Apple 3.1.1).
                Link(destination: PhotoSite.catalogue(base)) { Label("photo.all", systemImage: "photo.on.rectangle") }
                    .buttonStyle(BCRButtonStyle(.secondary))
            }
        }
        .foregroundStyle(Brand.soft)
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.vertical, Brand.Space.md)
    }
}

private struct PhotoImage: View {
    let id: UUID
    let large: Bool
    var cropped = false
    @State private var retry = 0
    @State private var signed: URL?
    @State private var unavailable = false

    var body: some View {
        AsyncImage(url: signed) { phase in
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
        .task(id: id.uuidString + (large ? "L" : "S") + String(retry)) {
            unavailable = false
            signed = nil
            do {
                let newURL = try await PhotoSite.signedPreview(id: id, large: large)
                if !Task.isCancelled { signed = newURL }
            } catch {
                if !Task.isCancelled { unavailable = true }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.raised)
    }
}

private struct PhotoDetail: View {
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var cents: Int?

    var body: some View {
        NavigationStack {
            VStack(spacing: Brand.Space.lg) {
                PhotoImage(id: id, large: true)
                #if DEBUG
                if let cents, let base = PhotoSite.base {
                    Link(destination: PhotoSite.sale(base, id: id)) {
                        HStack {
                            Text("photo.buy")
                            Text(Decimal(cents) / 100, format: .currency(code: "CAD"))
                        }
                    }.buttonStyle(BCRButtonStyle(.important))
                }
                #endif
                BCRReportButton(subject: .photo(id))
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .frame(minHeight: Brand.hitSize)
            }
            .padding(Brand.Space.lg)
            .navigationTitle("photos.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("dismiss") { dismiss() } }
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

/// Espace photographe. Le dépôt, les prix et la vente se font sur bcrapp.ca (choix de JN du
/// 2026-12-22) : le photographe n'achète rien dans l'app.
struct PhotographerView: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var account = AccountStore.shared
    @State private var opening = false
    @State private var signing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                Label("photographer.group.photos", systemImage: "camera.aperture")
                    .font(Brand.TypeStyle.sectionDisplay)
                Text("photo.web").font(.headline)
                Text("photo.flow").foregroundStyle(Brand.soft)
                if account.me?.contractAccepted == true {
                    Label("photo.signed", systemImage: "checkmark.circle.fill").foregroundStyle(Brand.gain)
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
                    }
                } else {
                    Text("photographer.contract.detail")
                    Button("contract.sign") { signing = true }
                        .buttonStyle(BCRButtonStyle(.important))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Brand.Space.lg)
        }
        .bcrPushedScreen("more.photographer")
        .fullScreenCover(isPresented: $signing) { ContractView { signing = false } }
    }
}
