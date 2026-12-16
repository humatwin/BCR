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
    }

    struct Rank: Decodable, Sendable, Hashable {
        let board: String?
        let scope: String?
        let rank: Int?
        let of: Int?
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

    /// Lieu sur une ligne : club, puis ville et province.
    var place: String? {
        let town = [city, province].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
        let parts = [club, town].compactMap { $0?.isEmpty == false ? $0 : nil }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
    }

    @MainActor
    private func prepare() async {
        preparing = true
        defer { preparing = false }
        do {
            let card: ProfileCard = try await BCRClient.shared.call("bcr_profile_card_v1", ["p_player": .string(playerID)])
            let renderer = ImageRenderer(content: ProfileStoryCard(card: card))
            renderer.scale = 1
            guard let image = renderer.uiImage else { failed = true; return }
            BCRHaptics.selection()
            shared = SharedImage(image: image, title: card.name)
        } catch {
            failed = true
        }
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

/// Image partagée, au format story 9:16 (1080 × 1920 points rendus à l'échelle 1).
/// Logo BCR, nom, lieu, les trois cotes (mention « provisoire » sous 15 matchs), meilleur rang
/// au Canada et bilan des 365 derniers jours.
struct ProfileStoryCard: View {
    let card: ProfileCard

    var body: some View {
        let parts = BCRFormat.nameParts(card.name)
        VStack(alignment: .leading, spacing: 48) {
            HStack(spacing: 24) {
                BCRMiniLogo(size: 96)
                Text(verbatim: "BCR")
                    .font(.system(size: 72, weight: .black).italic())
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 8) {
                if !parts.given.isEmpty {
                    Text(verbatim: parts.given.uppercased())
                        .font(.system(size: 80, weight: .light))
                }
                Text(verbatim: parts.family.uppercased())
                    .font(.system(size: 112, weight: .black))
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                if let place = card.place {
                    Text(verbatim: place)
                        .font(.system(size: 40, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .padding(.top, 12)
                }
            }
            ratings
            HStack(spacing: 32) {
                if let rank = card.bestRank, let value = rank.rank {
                    StoryStat(value: "#\(value)", label: String(localized: "share.rank.canada"))
                }
                if let season = card.season, let matches = season.matches, matches > 0 {
                    StoryStat(value: "\(season.wins ?? 0)-\(season.losses ?? 0)",
                              label: String(localized: "share.season"))
                }
            }
            Spacer(minLength: 0)
            Text("share.footer")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.7))
        }
        .foregroundStyle(Color.white)
        .padding(96)
        .frame(width: 1080, height: 1920, alignment: .leading)
        .background(Brand.heroGradient)
        .environment(\.colorScheme, .dark)
    }

    private var ratings: some View {
        HStack(spacing: 24) {
            ForEach(RatingPool.allCases, id: \.self) { pool in
                let rating = card.ratings?.first { $0.pool == pool.rawValue }
                VStack(alignment: .leading, spacing: 8) {
                    // Une seule ligne : « 2 072 » tient dans la case, quitte à réduire la taille.
                    Text(verbatim: rating.map { BCRFormat.rating($0.rating) } ?? "—")
                        .font(.system(size: 76, weight: .heavy).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(verbatim: BCRFormat.pool(pool.rawValue).uppercased())
                        .font(.system(size: 32, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let rating, rating.provisional ?? ((rating.matches ?? 0) < 15) {
                        Text("share.provisional")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 36, style: .continuous))
            }
        }
    }
}

private struct StoryStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: value).font(.system(size: 72, weight: .heavy).monospacedDigit())
            Text(verbatim: label.uppercased()).font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.75))
        }
    }
}
