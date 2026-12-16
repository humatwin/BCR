import SwiftUI

/// Accueil : notification d'un direct en cours (seulement s'il existe), carte « à la une » en
/// carrousel, moments forts des lives (lecteur plein écran façon Reels), derniers tournois, joueurs.
/// Aucune actualité ni vidéo inventée : les cartes présentent BCR, les listes viennent du backend.
struct HomeView: View {
    let openTab: (AppTab) -> Void
    @StateObject private var events = EventsStore(pageSize: 4)
    /// Moment fort ouvert en plein écran.
    @State private var openedReel: Reel?
    @ObservedObject private var lives = LiveDirectory.shared
    /// Direct ouvert en spectateur, et directs dont la notification a été masquée.
    @State private var watching: LiveBroadcast?
    @State private var hiddenLives: Set<String> = []

    private var bannerLives: [LiveBroadcast] {
        lives.broadcasts.filter { !hiddenLives.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.section) {
                    TopBar()
                    HeroCarousel()

                    VStack(alignment: .leading, spacing: Brand.Space.md) {
                        BCRSectionHeader(title: "home.reels", badge: "soon")
                        Text("home.reels.body")
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                            .fixedSize(horizontal: false, vertical: true)
                        ScrollView(.horizontal) {
                            HStack(spacing: Brand.Space.md) {
                                ForEach(Reel.placeholders) { reel in
                                    Button { openedReel = reel } label: {
                                        BCRReelPlaceholder(width: 132)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(Text("reels.open \(reel.id + 1)"))
                                }
                            }
                            .padding(.horizontal, Brand.Space.lg)
                        }
                        .scrollIndicators(.hidden)
                        .padding(.horizontal, -Brand.Space.lg)
                    }

                    VStack(alignment: .leading, spacing: Brand.Space.md) {
                        BCRSectionHeader(title: "home.events", actionTitle: "list.all") {
                            openTab(.tournaments)
                        }
                        eventsSection
                    }

                    VStack(alignment: .leading, spacing: Brand.Space.md) {
                        BCRSectionHeader(title: "home.players")
                        NavigationLink(value: Route.players) {
                            PlayersTeaser()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .refreshable {
                await lives.refresh()
                await events.load(query: nil)
            }
            // Notification d'un direct en cours, seulement s'il y en a un.
            .safeAreaInset(edge: .top, spacing: 0) {
                LiveBanner(broadcasts: bannerLives,
                           open: { watching = $0 },
                           dismiss: { hiddenLives.formUnion(lives.broadcasts.map(\.id)) })
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: bannerLives.map(\.id))
            .fullScreenCover(item: $watching) { broadcast in
                LiveSpectatorView(broadcasts: lives.broadcasts(for: broadcast.event.id), start: broadcast)
            }
            .bcrRootScreen()
        }
        .task { await events.loadIfNeeded() }
        .fullScreenCover(item: $openedReel) { reel in
            ReelsViewer(reels: Reel.placeholders, start: reel.id)
        }
        #if DEBUG
        .task {
            // Captures de contrôle : `-BCRReels 2` au lancement ouvre le lecteur sur le 2e moment fort.
            let start = UserDefaults.standard.integer(forKey: "BCRReels")
            if start > 0, openedReel == nil { openedReel = Reel.placeholders[min(start, Reel.placeholders.count) - 1] }
            // `-BCRLiveDemo spectator` ouvre directement le direct de démonstration.
            if LiveDirectory.demoMode == "spectator" {
                await lives.refresh()
                if watching == nil { watching = lives.broadcasts.first }
            }
        }
        #endif
    }

    @ViewBuilder
    private var eventsSection: some View {
        switch events.phase {
        case .idle, .loading:
            BCRSkeletonList(rows: 3, style: .card)
        case .failed(let message):
            BCRErrorState(message: message) { Task { await events.load(query: nil) } }
        case .loaded where events.items.isEmpty:
            BCREmptyState(icon: "calendar", title: "events.empty.title", message: "events.empty.message")
        case .loaded:
            VStack(spacing: Brand.Space.sm) {
                ForEach(events.items) { event in
                    NavigationLink(value: Route.event(event)) {
                        TournamentCard(event: event)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Le mot BCR en tête de l'accueil, centré, sans logo.
private struct TopBar: View {
    var body: some View {
        Text("brand")
            .font(Brand.TypeStyle.screenDisplay)
            .foregroundStyle(Brand.white)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, Brand.Space.xl)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Carrousel de cartes arrondies : dégradé érable, terrain en filigrane, indicateur en points.
private struct HeroCarousel: View {
    private struct Slide: Identifiable {
        let id: Int
        let icon: String
        let tag: LocalizedStringKey
        let title: LocalizedStringKey
        let body: LocalizedStringKey
    }

    private let slides = [
        Slide(id: 0, icon: "person.crop.square", tag: "hero.1.tag", title: "hero.1.title", body: "hero.1.body"),
        Slide(id: 1, icon: "chart.line.uptrend.xyaxis", tag: "hero.2.tag", title: "hero.2.title", body: "hero.2.body"),
        Slide(id: 2, icon: "checkmark.seal", tag: "hero.3.tag", title: "hero.3.title", body: "hero.3.body"),
    ]

    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Brand.Space.md) {
            TabView(selection: $index) {
                ForEach(slides) { slide in
                    card(slide).tag(slide.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 290)

            HStack(spacing: 6) {
                ForEach(slides) { slide in
                    Capsule()
                        .fill(slide.id == index ? Brand.action : Brand.white.opacity(0.25))
                        .frame(width: slide.id == index ? 22 : 7, height: 7)
                }
            }
            .animation(.easeOut(duration: 0.25), value: index)
            .accessibilityHidden(true)
        }
        .task(id: reduceMotion) {
            // Défilement automatique toutes les sept secondes, coupé si l'animation est réduite.
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation { index = (index + 1) % slides.count }
            }
        }
    }

    private func card(_ slide: Slide) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            HStack {
                Label(slide.tag, systemImage: slide.icon)
                    .font(Brand.TypeStyle.eyebrow)
                    .textCase(.uppercase)
                    .padding(.horizontal, Brand.Space.md)
                    .padding(.vertical, 6)
                    .overlay(Capsule().strokeBorder(Brand.white.opacity(0.6)))
                Spacer()
                BCRMark(color: Brand.white.opacity(0.9)).frame(width: 34)
            }
            Spacer(minLength: 0)
            Text(slide.title)
                .font(Brand.TypeStyle.screenDisplay)
                .textCase(.uppercase)
                .fixedSize(horizontal: false, vertical: true)
            Text(slide.body)
                .font(.callout)
                .foregroundStyle(Brand.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            Brand.heroGradient
                .overlay(alignment: .topTrailing) {
                    BCRCourtMotif(opacity: 0.12, width: 190).offset(x: 60, y: -40)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Brand.white.opacity(0.12)))
        .accessibilityElement(children: .combine)
    }
}

/// Carte d'accès à la recherche de joueurs.
private struct PlayersTeaser: View {
    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            BCRAvatar(size: 50)
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                Text("home.players.title").font(.headline)
                Text("home.players.body")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "magnifyingglass")
                .font(.headline)
                .foregroundStyle(Brand.white)
                .frame(width: 40, height: 40)
                .background(Brand.maple, in: Circle())
                .accessibilityHidden(true)
        }
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.hairline))
    }
}
