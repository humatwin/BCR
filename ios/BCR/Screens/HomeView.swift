import SwiftUI

/// Accueil : bandeau rouge « à la une » en carrousel, derniers tournois, accès aux joueurs.
/// Aucune actualité inventée : les bandeaux présentent BCR, les listes viennent du backend.
struct HomeView: View {
    let openTab: (AppTab) -> Void
    @StateObject private var events = EventsStore(pageSize: 5)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    HeroCarousel()
                    VStack(alignment: .leading, spacing: Brand.Space.lg) {
                        BCRSectionHeader(title: "home.events", actionTitle: "list.all") {
                            openTab(.tournaments)
                        }
                        eventsSection

                        BCRSectionHeader(title: "home.players")
                            .padding(.top, Brand.Space.sm)
                        NavigationLink(value: Route.players) {
                            PlayersTeaser()
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, Brand.Space.lg)
                    .padding(.top, Brand.Space.xl)
                    .padding(.bottom, Brand.Space.section)
                }
            }
            .scrollIndicators(.hidden)
            .refreshable { await events.load(query: nil) }
            .bcrRootScreen()
        }
        .task { await events.loadIfNeeded() }
    }

    @ViewBuilder
    private var eventsSection: some View {
        switch events.phase {
        case .idle, .loading:
            BCRLoading()
        case .failed(let message):
            BCRErrorState(message: message) { Task { await events.load(query: nil) } }
        case .loaded where events.items.isEmpty:
            BCREmptyState(icon: "calendar", title: "events.empty.title", message: "events.empty.message")
        case .loaded:
            VStack(spacing: Brand.Space.md) {
                ForEach(events.items) { event in
                    NavigationLink(value: Route.event(event)) {
                        TournamentCard(event: event, compact: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Carrousel plein largeur sur fond rouge, indicateurs en tirets.
private struct HeroCarousel: View {
    private struct Slide: Identifiable {
        let id: Int
        let tag: LocalizedStringKey
        let title: LocalizedStringKey
        let body: LocalizedStringKey
    }

    private let slides = [
        Slide(id: 0, tag: "hero.1.tag", title: "hero.1.title", body: "hero.1.body"),
        Slide(id: 1, tag: "hero.2.tag", title: "hero.2.title", body: "hero.2.body"),
        Slide(id: 2, tag: "hero.3.tag", title: "hero.3.title", body: "hero.3.body"),
    ]

    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Brand.Space.sm) {
                if let logo = BrandAssets.logo {
                    Image(uiImage: logo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)
                }
                Text("brand")
                    .font(Brand.TypeStyle.wordmark)
                    .foregroundStyle(Brand.white)
                Spacer()
            }
            .padding(.horizontal, Brand.Space.xl)
            .padding(.top, Brand.Space.sm)

            TabView(selection: $index) {
                ForEach(slides) { slide in
                    VStack(alignment: .leading, spacing: Brand.Space.md) {
                        Spacer(minLength: 0)
                        Text(slide.tag)
                            .font(Brand.TypeStyle.label)
                            .textCase(.uppercase)
                            .padding(.horizontal, Brand.Space.md)
                            .padding(.vertical, Brand.Space.sm)
                            .foregroundStyle(Brand.maple)
                            .background(Brand.white, in: RoundedRectangle(cornerRadius: 10))
                        Text(slide.title)
                            .font(Brand.TypeStyle.hero)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(slide.body)
                            .font(.title3)
                            .foregroundStyle(Brand.white.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Brand.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Brand.Space.xl)
                    .padding(.bottom, Brand.Space.md)
                    .tag(slide.id)
                    .accessibilityElement(children: .combine)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 330)

            HStack(spacing: Brand.Space.sm) {
                ForEach(slides) { slide in
                    Capsule()
                        .fill(slide.id == index ? Brand.white : Brand.white.opacity(0.35))
                        .frame(width: slide.id == index ? 120 : 34, height: 5)
                }
            }
            .animation(.easeOut(duration: 0.25), value: index)
            .padding(.horizontal, Brand.Space.xl)
            .padding(.bottom, Brand.Space.section)
            .accessibilityHidden(true)
        }
        .background {
            ZStack(alignment: .trailing) {
                Brand.redGradient
                BCRWatermark(opacity: 0.1, size: 420).offset(x: 150, y: 40)
            }
            .ignoresSafeArea(edges: .top)
        }
        .clipped()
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
}

/// Carte d'accès à la recherche de joueurs.
private struct PlayersTeaser: View {
    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            BCRAvatar(size: 56)
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                Text("home.players.title").font(.headline)
                Text("home.players.body")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .foregroundStyle(Brand.action)
                .accessibilityHidden(true)
        }
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
        .overlay(RoundedRectangle(cornerRadius: Brand.radius).strokeBorder(Brand.hairline))
    }
}
