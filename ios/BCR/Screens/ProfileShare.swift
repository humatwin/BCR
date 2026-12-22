import LinkPresentation
import SwiftUI
import UIKit

// Partage d'une fiche joueur : le bouton en haut à droite de la fiche (sur la ligne de la flèche de
// retour) lit `bcr_profile_card_v1`, dessine une image au format story (1080 × 1920) et ouvre la
// feuille de partage d'iOS, où l'on choisit Instagram, Messages, Enregistrer l'image, etc.
// Aucun identifiant d'app Facebook n'est nécessaire : l'envoi direct vers Instagram Stories
// (`instagram-stories://share`) pourra s'ajouter plus tard.

/// Carte publique d'une fiche, `bcr_profile_card_v1` (migration 23, étape 15). Lecture tolérante.
struct ProfileCard: Decodable, Sendable {
    struct Rating: Decodable, Sendable, Hashable {
        let pool: String
        let rating: Double
        let matches: Int?
        let provisional: Bool?
        let division: Division?
    }

    struct Rank: Decodable, Sendable, Hashable {
        let board: String?
        let scope: String?
        let rank: Int?
        let of: Int?
    }

    /// Meilleur classement de la fiche, avec sa vraie portée (migration 29) : `label` à mettre en
    /// très gros (« #1 au Québec », « #3 U15 en Ontario »), `detail` dessous (« Simple messieurs ·
    /// Classement BCR »). Choisi et rédigé par le serveur ; `nil` sans aucun rang.
    struct Headline: Decodable, Sendable, Hashable {
        let rank: Int?
        let of: Int?
        let board: String?
        let scope: String?
        let area: String?
        let age: String?
        /// `bcr` ou `badminton_canada`.
        let source: String?
        let label: LocalizedName
        let detail: LocalizedName?
    }

    struct Season: Decodable, Sendable, Hashable {
        let matches: Int?
        let wins: Int?
        let losses: Int?
    }

    let idBcr: String
    let name: String
    let club: String?
    let city: String?
    let province: String?
    let ratings: [Rating]?
    let rankings: [Rank]?
    let season: Season?
    let headline: Headline?

    /// Lieu sur une ligne : club, puis ville et province.
    var place: String? {
        let town = [city, province].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
        let parts = [club, town].compactMap { $0?.isEmpty == false ? $0 : nil }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Texte du classement à afficher : `label` et `detail` dans la langue de l'app, ou `nil` (la
    /// story montre alors la meilleure cote). Un libellé vide compte comme absent.
    func headlineText(english: Bool = LocalizedName.prefersEnglish) -> (label: String, detail: String?)? {
        guard let headline else { return nil }
        let label = headline.label.text(english: english).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return nil }
        let detail = headline.detail?.text(english: english).trimmingCharacters(in: .whitespacesAndNewlines)
        return (label, detail?.isEmpty == false ? detail : nil)
    }

    /// Meilleur rang au Canada, toutes catégories d'âge.
    var bestRank: Rank? {
        rankings?.filter { $0.rank != nil }.min { ($0.rank ?? .max) < ($1.rank ?? .max) }
    }
}

/// Bouton de partage de la barre du haut. Il charge la carte au toucher seulement.
struct ProfileShareButton: View {
    let playerID: String
    @State private var preparing = false
    @State private var shared: SharedImage?
    @State private var failed = false

    var body: some View {
        Button {
            Task { await prepare() }
        } label: {
            if preparing {
                ProgressView().tint(Brand.white)
            } else {
                Image(systemName: "square.and.arrow.up")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Brand.white)
            }
        }
        .disabled(preparing)
        .accessibilityLabel(Text("share.profile"))
        .sheet(item: $shared) { item in
            ActivitySheet(items: [StoryImageSource(image: item.image, title: item.title)])
                .presentationDetents([.medium, .large])
        }
        .alert(Text("share.failed"), isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
        #if DEBUG
        // Captures App Store : `-BCRShare YES` prépare l'image dès l'ouverture de la fiche.
        .task { if UserDefaults.standard.bool(forKey: "BCRShare"), shared == nil { await prepare() } }
        #endif
    }

    @MainActor
    private func prepare() async {
        preparing = true
        defer { preparing = false }
        do {
            let card: ProfileCard = try await BCRClient.shared.call("bcr_profile_card_v1", ["p_player": .string(playerID)])
            let photo = await Self.photo(for: playerID)
            let renderer = ImageRenderer(content: ProfileStoryCard(card: card, photo: photo))
            renderer.scale = 1
            guard let image = renderer.uiImage else { failed = true; return }
            #if DEBUG
            if CaptureNames.isOn {
                try? image.pngData()?.write(to: URL.documentsDirectory.appending(path: "story.png"))
            }
            #endif
            BCRHaptics.selection()
            shared = SharedImage(image: image, title: card.name)
        } catch {
            failed = true
        }
    }
}

extension ProfileShareButton {
    private struct AvatarLink: Decodable, Sendable {
        struct Item: Decodable, Sendable { let avatarUrl: String }
        let items: [Item]
    }

    /// Photo de profil publiée (`bcr_avatars_v1`, migration 24), ou nil : l'image garde alors la
    /// silhouette. Une erreur ici n'empêche jamais le partage.
    static func photo(for player: String) async -> UIImage? {
        guard let list: AvatarLink = try? await BCRClient.shared.call("bcr_avatars_v1", ["p_players": .array([.string(player)])]),
              let path = list.items.first?.avatarUrl, let url = AvatarCache.absolute(path),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }
}

private struct SharedImage: Identifiable {
    let id = UUID()
    let image: UIImage
    let title: String
}

/// Image à partager, avec son aperçu (vignette et nom) en tête de la feuille de partage.
private final class StoryImageSource: NSObject, UIActivityItemSource {
    let image: UIImage
    let title: String

    init(image: UIImage, title: String) {
        self.image = image
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { image }

    func activityViewController(_ controller: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { image }

    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        let provider = NSItemProvider(object: image)
        metadata.imageProvider = provider
        metadata.iconProvider = provider
        return metadata
    }
}

/// Feuille de partage d'iOS.
private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Image partagée, au format story 9:16 (1080 × 1920 points rendus à l'échelle 1). Le meilleur
/// classement avec sa portée (`headline`) en très gros au centre (à défaut, la meilleure cote), la photo et le nom au-dessus,
/// les trois cotes et le bilan sur 12 mois en dessous, puis l'appel « Rejoins BCR sur l'App Store ».
struct ProfileStoryCard: View {
    let card: ProfileCard
    var photo: UIImage? = nil

    var body: some View {
        let parts = BCRFormat.nameParts(card.name)
        let elite = card.ratings?.contains { $0.division?.tier == 6 } == true
        VStack(spacing: 0) {
            HStack(spacing: 20) {
                BCRMiniLogo(size: 76)
                Text(verbatim: "BCR").font(.system(size: 60, weight: .black).italic())
                Spacer(minLength: 0)
                Text("share.tagline")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.75))
            }
            .padding(.bottom, 56)

            HStack(spacing: 36) {
                avatar
                VStack(alignment: .leading, spacing: 4) {
                    if !parts.given.isEmpty {
                        Text(verbatim: parts.given.uppercased())
                            .font(.system(size: 54, weight: .light))
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .bcrElite(elite)
                    }
                    Text(verbatim: parts.family.uppercased())
                        .font(.system(size: 80, weight: .black))
                        .lineLimit(2).minimumScaleFactor(0.5)
                        .bcrElite(elite)
                    if let place = card.place {
                        Text(verbatim: place)
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .lineLimit(2).minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 24)
            headline
            Spacer(minLength: 24)

            ratings
            if let season = card.season, let matches = season.matches, let wins = season.wins,
               let rate = GameScore.winRate(wins: wins, matches: matches) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(verbatim: "\(rate) %")
                        .font(.system(size: 52, weight: .heavy).monospacedDigit())
                    // « win rate » juste après le pourcentage (demande du 2026-12-20).
                    Text("share.winrate")
                        .font(.system(size: 40, weight: .heavy))
                        .textCase(.uppercase)
                    Text("share.season")
                        .font(.system(size: 30, weight: .semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.white.opacity(0.75))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                }
                .padding(.top, 32)
            }

            Spacer(minLength: 40)
            callToAction
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 84)
        .padding(.vertical, 110)
        .frame(width: 1080, height: 1920)
        .background(Brand.heroGradient)
        .environment(\.colorScheme, .dark)
        .environment(\.locale, AppLanguage.current.locale)
    }

    private var avatar: some View {
        Group {
            if let photo {
                Image(uiImage: photo).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.black.opacity(0.3)
                    Image(systemName: "person.fill").resizable().aspectRatio(contentMode: .fit)
                        .padding(48).foregroundStyle(Color.white.opacity(0.85))
                }
            }
        }
        .frame(width: 220, height: 220)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white, lineWidth: 8))
    }

    /// Le meilleur classement tel que le serveur le rédige (« #1 au Québec ») en très gros, sa
    /// discipline et sa source dessous ; sans rang, la meilleure cote. Jamais un « #1 » sans portée.
    @ViewBuilder
    private var headline: some View {
        if let text = card.headlineText() {
            VStack(spacing: 12) {
                Text(verbatim: text.label)
                    .font(.system(size: 190, weight: .black).italic().monospacedDigit())
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.35)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                if let detail = text.detail {
                    Text(verbatim: detail.uppercased())
                        .font(.system(size: 44, weight: .heavy))
                        .multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.6)
                }
                // Le nombre de joueurs classés n'est plus affiché (demande du 2026-12-20).
            }
            .frame(maxWidth: .infinity)
        } else if let best = card.ratings?.max(by: { $0.rating < $1.rating }) {
            VStack(spacing: 0) {
                Text("share.rating.best")
                    .font(.system(size: 40, weight: .heavy)).textCase(.uppercase).tracking(4)
                Text(verbatim: BCRFormat.rating(best.rating))
                    .font(.system(size: 300, weight: .black).italic().monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.4)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                Text(verbatim: BCRFormat.pool(best.pool).uppercased())
                    .font(.system(size: 48, weight: .heavy))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var ratings: some View {
        HStack(spacing: 20) {
            ForEach(RatingPool.allCases, id: \.self) { pool in
                let rating = card.ratings?.first { $0.pool == pool.rawValue }
                VStack(alignment: .leading, spacing: 6) {
                    // Une seule ligne : « 2 072 » tient dans la case, quitte à réduire la taille.
                    Text(verbatim: rating.map { BCRFormat.rating($0.rating) } ?? "—")
                        .font(.system(size: 64, weight: .heavy).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(verbatim: BCRFormat.pool(pool.rawValue).uppercased())
                        .font(.system(size: 28, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let rating, rating.provisional ?? ((rating.matches ?? 0) < 15) {
                        Text("share.provisional")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            }
        }
    }

    /// Appel à rejoindre BCR. Aucun badge officiel d'Apple : un texte et le symbole système suffisent
    /// tant que l'app n'est pas publiée.
    private var callToAction: some View {
        HStack(spacing: 28) {
            Image(systemName: "apple.logo")
                .font(.system(size: 64, weight: .semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text("share.cta.title")
                    .font(.system(size: 44, weight: .black))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("share.cta.message")
                    .font(.system(size: 32, weight: .medium))
                    .lineLimit(2).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.black)
        .padding(.horizontal, 44)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
    }
}
