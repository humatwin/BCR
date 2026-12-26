import SwiftUI
import UIKit

/// Un face-à-face prêt à dessiner. Quand le titulaire est l'un des deux, il passe à gauche et
/// l'image devient un défi ; sinon elle reste neutre.
struct H2HStory {
    struct Side {
        let id: String
        let name: String
        let wins: Int
        let rating: Double?
        var photo: UIImage?
    }

    var left: Side
    var right: Side
    let challenge: Bool

    init(player: Side, opponent: Side, own: String?) {
        let swapped = own != nil && opponent.id == own
        left = swapped ? opponent : player
        right = swapped ? player : opponent
        challenge = own != nil && left.id == own
    }

    init(detail: H2HDetail, player: PlayerProfile, opponent: PlayerProfile, own: String?) {
        let pool = detail.mainPool
        self.init(player: Side(id: player.idBcr, name: player.name, wins: detail.summary.wins,
                               rating: player.rating(for: pool)?.rating),
                  opponent: Side(id: opponent.idBcr, name: opponent.name, wins: detail.summary.losses,
                                 rating: opponent.rating(for: pool)?.rating),
                  own: own)
    }

    var score: String { "\(left.name) \(left.wins) – \(right.wins) \(right.name)" }

    var message: String {
        let link = AppLink.store.absoluteString
        return challenge ? AppLanguage.string("h2h.share.challenge \(score) \(link)")
            : AppLanguage.string("h2h.share.neutral \(score) \(link)")
    }
}

/// « Défie ce rival » si le titulaire est l'un des deux joueurs, « Partager ce face-à-face » sinon.
struct H2HShareButton: View {
    let detail: H2HDetail
    let player: PlayerProfile
    let opponent: PlayerProfile
    @ObservedObject private var account = AccountStore.shared
    @State private var preparing = false
    @State private var shared: StoryShare?
    @State private var failed = false

    var body: some View {
        let story = H2HStory(detail: detail, player: player, opponent: opponent,
                             own: MyRatingStore.profileID(own: account.ownProfile))
        Button {
            Task { await prepare(story) }
        } label: {
            if preparing {
                ProgressView().tint(Brand.white)
            } else {
                Label(LocalizedStringKey(story.challenge ? "h2h.challenge" : "h2h.share"), systemImage: "square.and.arrow.up")
            }
        }
        .buttonStyle(BCRButtonStyle(story.challenge ? .important : .secondary))
        .disabled(preparing)
        .storyShareSheet($shared)
        .alert(Text("share.failed"), isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    @MainActor
    private func prepare(_ base: H2HStory) async {
        preparing = true
        defer { preparing = false }
        var story = base
        async let left = ProfileShareButton.photo(for: base.left.id)
        async let right = ProfileShareButton.photo(for: base.right.id)
        (story.left.photo, story.right.photo) = await (left, right)
        let renderer = ImageRenderer(content: H2HStoryCard(story: story))
        renderer.scale = 1
        guard let image = renderer.uiImage else { failed = true; return }
        BCRHaptics.selection()
        shared = StoryShare(image: image, title: story.score, message: story.message)
    }
}

/// Image du face-à-face au format story (1080 × 1920) : les deux joueurs, leurs victoires en
/// simple l'un contre l'autre, leur cote, puis l'invitation à rejoindre BCR.
struct H2HStoryCard: View {
    let story: H2HStory

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 20) {
                BCRMiniLogo(size: 76)
                Text(verbatim: "BCR").font(.system(size: 60, weight: .black).italic())
                Spacer(minLength: 0)
                Text("share.tagline")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.75))
            }

            Spacer(minLength: 24)
            Text(LocalizedStringKey(story.challenge ? "h2h.story.challenge" : "h2h.screen"))
                .font(.system(size: 104, weight: .black).italic())
                .textCase(.uppercase)
                .lineLimit(1).minimumScaleFactor(0.4)
                .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            Spacer(minLength: 24)

            HStack(alignment: .top, spacing: 40) {
                player(story.left)
                player(story.right)
            }

            Spacer(minLength: 24)
            VStack(spacing: 0) {
                // Mêmes colonnes que les joueurs : chaque chiffre tombe sous sa photo.
                HStack(spacing: 40) {
                    wins(story.left).frame(maxWidth: .infinity)
                    wins(story.right).frame(maxWidth: .infinity)
                }
                .overlay {
                    Text(verbatim: "–").font(.system(size: 120, weight: .black))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                Text("h2h.story.wins")
                    .font(.system(size: 40, weight: .heavy))
                    .textCase(.uppercase)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 24)

            HStack(spacing: 20) {
                rating(story.left)
                rating(story.right)
            }
            Spacer(minLength: 40)
            StoryCallToAction(message: "share.cta.rivals")
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 84)
        .padding(.vertical, 110)
        .frame(width: 1080, height: 1920)
        .background(Brand.heroGradient)
        .environment(\.colorScheme, .dark)
        .environment(\.locale, AppLanguage.current.locale)
    }

    private func player(_ side: H2HStory.Side) -> some View {
        let parts = BCRFormat.nameParts(side.name)
        return VStack(spacing: 6) {
            StoryAvatar(photo: side.photo, size: 260)
                .padding(.bottom, 24)
            if !parts.given.isEmpty {
                Text(verbatim: parts.given.uppercased())
                    .font(.system(size: 44, weight: .light))
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            Text(verbatim: parts.family.uppercased())
                .font(.system(size: 60, weight: .black))
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.5)
        }
        // Sans hauteur imposée, la pile réduirait les noms avant les espaces.
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private func wins(_ side: H2HStory.Side) -> some View {
        Text(verbatim: "\(side.wins)")
            .font(.system(size: 240, weight: .black).italic().monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.4)
            .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
    }

    private func rating(_ side: H2HStory.Side) -> some View {
        VStack(spacing: 6) {
            Text(verbatim: side.rating.map(BCRFormat.rating) ?? "—")
                .font(.system(size: 64, weight: .heavy).monospacedDigit())
            Text("h2h.rating \(BCRFormat.pool(RatingPool.singles.rawValue))")
                .font(.system(size: 28, weight: .semibold))
                .textCase(.uppercase)
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}
