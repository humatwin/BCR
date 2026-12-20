import SwiftUI

enum PhotoSite {
    static func origin(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else { return nil }
        return url
    }

    static let base = origin(Bundle.main.object(forInfoDictionaryKey: "BCRPhotoURL") as? String ?? "")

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
    // Le navigateur échange le code éphémère. Le jeton BCR reste hors du lien.
    static func studio(_ base: URL) async throws -> URL {
        guard let token = try await AuthVault.shared.accessToken() else { throw BCRError.http(401) }
        var request = URLRequest(url: base.appendingPathComponent("ticket"))
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        struct Ticket: Decodable { let ticket: String }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let code = try? JSONDecoder().decode(Ticket.self, from: data).ticket,
              code.count == 64, code.allSatisfy({ $0.isHexDigit }),
              let link = URL(string: "/?studio#ticket=" + code, relativeTo: base) else { throw BCRError.format }
        return link.absoluteURL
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

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: cropped ? .fill : .fit)
            case .failure:
                if cropped { Image(systemName: "photo.badge.exclamationmark") }
                else { Button("retry") { retry += 1 } }
            default: ProgressView()
            }
        }
        .id(retry)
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
                    Link(destination: base.appending(queryItems: [.init(name: "photo", value: id.uuidString.lowercased())])) {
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
                struct Offer: Decodable { let id: UUID; let price: Int }
                var request = URLRequest(url: base.appendingPathComponent("photo"))
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue(base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), forHTTPHeaderField: "Origin")
                request.httpBody = try? JSONEncoder().encode(["id": id.uuidString.lowercased()])
                if let (data, _) = try? await URLSession.shared.data(for: request),
                   let offer = try? JSONDecoder().decode(Offer.self, from: data), offer.id == id, offer.price >= 50 {
                    cents = offer.price
                }
            }
            #endif
        }
    }
}

struct PhotographerView: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var account = AccountStore.shared
    @State private var loading = false
    @State private var failed = false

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
                        Button("photo.studio") {
                            Task {
                                loading = true
                                failed = false
                                defer { loading = false }
                                do { openURL(try await PhotoSite.studio(base)) } catch { failed = true }
                            }
                        }.buttonStyle(BCRButtonStyle(.important)).disabled(loading)
                        if loading { ProgressView() }
                        if failed { Text("error.generic") }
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
