import SwiftUI

/// Accueil : notification d'un direct en cours (seulement s'il existe), carte « à la une » en
/// carrousel, moments forts des lives (lecteur plein écran façon Reels), joueurs. Pas de tournois récents :
/// ils sont dans l'onglet Tournois (demande du propriétaire, 2026-12-16).
/// Aucune actualité ni vidéo inventée : les annonces viennent de l'administrateur BCR (migration 27),
/// sinon les cartes présentent BCR ; les listes viennent du backend.
struct HomeView: View {
    let openTab: (AppTab) -> Void
    var target: AlertDestination?
    @State private var openedTarget = false
    /// Moment fort ouvert en plein écran.
    @State private var openedReel: Reel?
    @State private var reels = Reel.placeholders
    @State private var viewerReels = Reel.placeholders
    private var hasReels: Bool { reels.first?.highlight != nil }
    @ObservedObject private var lives = LiveDirectory.shared
    /// Cote du titulaire connecté, en une ligne sous le carrousel.
    @ObservedObject private var mine = MyRatingStore.shared
    /// Direct ouvert en spectateur, et directs dont la notification a été masquée.
    @State private var watching: LiveBroadcast?
    @State private var hiddenLives: Set<String> = []
    /// Live YouTube de BCR : ouvert en plein écran, et identifiant du live dont la notification est masquée.
    @State private var watchingYouTube: YouTubeLive?
    @State private var hiddenYouTube: String?
    /// Annonces « à la une » ; une page web s'ouvre dans le navigateur intégré.
    @ObservedObject private var announcements = HomeAnnouncementsStore.shared
    /// Journal BCR : compte à rebours avant la parution, puis la nouvelle édition.
    @ObservedObject private var journal = JournalHomeStore.shared
    /// Mes tournois : « J'y participe » et tournois où une fiche du compte joue (comptes connectés).
    @ObservedObject private var myEvents = HomeEventsStore.shared
    @State private var path = NavigationPath()
    @State private var webPage: WebPage?

    private var bannerLives: [LiveBroadcast] {
        lives.broadcasts.filter { !hiddenLives.contains($0.id) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.section) {
                    TopBar()
                    MyEventsRow(items: myEvents.items)
                    HeroCarousel(announcements: announcements.items, open: openAnnouncement,
                                 preferred: target?.topic == .news ? target?.item : nil)

                    JournalHomeCard(home: journal.home)

                    if let id = mine.playerID, let pool = mine.pool, let rating = mine.rating {
                        NavigationLink(value: Route.player(id: id)) {
                            MyRatingCard(pool: pool, rating: rating)
                        }
                        .buttonStyle(.plain)
                    }

                    // Sans vidéo publiée, aucune carte vide en production (règle Apple 2.1).
                    if hasReels || BCRConfig.isStaging {
                        VStack(alignment: .leading, spacing: Brand.Space.md) {
                            BCRSectionHeader(title: "home.reels", badge: hasReels ? nil : "soon")
                            Text(hasReels ? "reels.next" : "home.reels.body")
                                .font(Brand.TypeStyle.caption)
                                .foregroundStyle(Brand.soft)
                                .fixedSize(horizontal: false, vertical: true)
                            ScrollView(.horizontal) {
                                HStack(spacing: Brand.Space.md) {
                                    ForEach(reels, id: \.self) { reel in
                                        Button {
                                            viewerReels = reels
                                            openedReel = reel
                                        } label: {
                                            if let item = reel.highlight { HighlightPoster(item: item) }
                                            else { BCRReelPlaceholder(width: 132) }
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(reel.highlight.map { Text(verbatim: $0.title.text) } ?? Text("reels.open \(reel.id + 1)"))
                                    }
                                }
                                .padding(.horizontal, Brand.Space.lg)
                            }
                            .scrollIndicators(.hidden)
                            .padding(.horizontal, -Brand.Space.lg)
                        }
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
            .task {
                await loadReels()
                if !openedTarget, target?.topic == .video, let clip = target?.item,
                   let selected = reels.first(where: { $0.highlight?.id == clip }) {
                    openedTarget = true
                    viewerReels = reels
                    openedReel = selected
                }
            }
            .refreshable {
                await loadReels()
                await lives.refresh()
                await announcements.refresh()
                await journal.refresh()
                await myEvents.refresh()
                await PlayerAlerts.shared.refresh(force: true)
            }
            .task { await announcements.refreshIfStale() }
            .task { await openJournal() }
            .task { await myEvents.refreshIfStale(maxAge: 60) }
            // Le live YouTube de BCR peut commencer ou finir pendant que l'accueil est ouvert.
            .task {
                while !Task.isCancelled {
                    await lives.refreshYouTube()
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                }
            }
            // Notification d'un direct en cours, seulement s'il y en a un.
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if let youtube = lives.youtube, youtube.id != hiddenYouTube {
                        YouTubeLiveBanner(live: youtube,
                                          open: { watchingYouTube = youtube },
                                          dismiss: { hiddenYouTube = youtube.id })
                    }
                    LiveBanner(broadcasts: bannerLives,
                               open: { watching = $0 },
                               dismiss: { hiddenLives.formUnion(lives.broadcasts.map(\.id)) })
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: bannerLives.map(\.id))
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: lives.youtube)
            .fullScreenCover(item: $watchingYouTube) { live in
                YouTubeLiveView(initial: live)
            }
            .fullScreenCover(item: $watching) { broadcast in
                LiveSpectatorView(broadcasts: lives.broadcasts(for: broadcast.event.id), start: broadcast)
            }
            .bcrRootScreen()
        }
        .sheet(item: $webPage) { page in
            BCRWebView(url: page.url).ignoresSafeArea()
        }
        .fullScreenCover(item: $openedReel, onDismiss: {
            if let first = reels.first?.highlight?.id { ReelPlayers.shared.prepare(first) }
        }) { reel in
            ReelsViewer(reels: viewerReels, start: reel.id)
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
}

extension HomeView {
    fileprivate func loadReels() async {
        guard HighlightMedia.base != nil else { return }
        let page: ItemsResponse<PublishedHighlight>? = try? await BCRClient.shared.call(
            "bcr_highlights_v1", ["p_limit": 4])
        guard !Task.isCancelled else { return }
        let visible = (page?.items ?? []).enumerated().map { Reel(id: $0.offset, highlight: $0.element) }
        reels = visible.isEmpty ? Reel.placeholders : visible
        // Continue même si la personne change d'onglet.
        let clips = visible.compactMap(\.highlight?.id)
        Task(priority: .utility) {
            // La première est la plus souvent touchée : prête même hors Wi-Fi, lecteur compris.
            await HighlightStore.shared.prefetch(Array(clips.prefix(1)), network: .saver)
            if let first = clips.first { ReelPlayers.shared.prepare(first) }
            await HighlightStore.shared.prefetch(Array(clips.dropFirst()), network: .wifi)
        }
    }


    /// Ouvre l'édition demandée par une alerte locale ; sinon, le soir de la parution, l'édition
    /// toute fraîche s'ouvre une seule fois sur la couverture.
    fileprivate func openJournal() async {
        if let month = JournalMonth.fromAlertItem(target?.topic == .news ? target?.item : nil) {
            guard !openedTarget else { return }
            openedTarget = true
            path.append(Route.journal(month: month))
            return
        }
        await journal.refreshIfStale()
        guard !Task.isCancelled, path.isEmpty, let month = journal.takeMonthToOpen() else { return }
        path.append(Route.journal(month: month))
    }

    /// Ouvre le lien d'une annonce : page web dans le navigateur intégré, fiche joueur ou tournoi
    /// poussés sur la pile de l'accueil.
    fileprivate func openAnnouncement(_ destination: AnnouncementDestination) {
        switch destination {
        case .web(let url): webPage = WebPage(url: url)
        case .player(let id): path.append(Route.player(id: id))
        case .event(let id): path.append(Route.eventLink(id: id))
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

/// Carrousel « à la une » : les annonces BCR publiées par l'administrateur
/// (`bcr_home_announcements_v1`, 10 au plus, épinglées d'abord), sinon les trois cartes de
/// présentation de BCR. Dégradé érable, terrain en filigrane, indicateur en points.
private struct HeroCarousel: View {
    /// Annonces en ligne ; vide : cartes de présentation.
    let announcements: [HomeAnnouncement]
    /// Toucher une annonce qui a un lien.
    let open: (AnnouncementDestination) -> Void
    let preferred: String?

    private struct BrandSlide: Identifiable {
        let id: Int
        let icon: String
        let tag: LocalizedStringKey
        let title: LocalizedStringKey
        let body: LocalizedStringKey
    }

    private static let brandSlides = [
        BrandSlide(id: 0, icon: "person.crop.square", tag: "hero.1.tag", title: "hero.1.title", body: "hero.1.body"),
        BrandSlide(id: 1, icon: "chart.line.uptrend.xyaxis", tag: "hero.2.tag", title: "hero.2.title", body: "hero.2.body"),
        BrandSlide(id: 2, icon: "checkmark.seal", tag: "hero.3.tag", title: "hero.3.title", body: "hero.3.body"),
    ]

    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var count: Int { announcements.isEmpty ? Self.brandSlides.count : announcements.count }

    var body: some View {
        VStack(spacing: Brand.Space.md) {
            TabView(selection: $index) {
                if announcements.isEmpty {
                    ForEach(Self.brandSlides) { slide in
                        brandCard(slide).tag(slide.id)
                    }
                } else {
                    ForEach(Array(announcements.enumerated()), id: \.element.id) { position, item in
                        announcementCard(item).tag(position)
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 250)

            if count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<count, id: \.self) { position in
                        Capsule()
                            .fill(position == index ? Brand.action : Brand.white.opacity(0.25))
                            .frame(width: position == index ? 22 : 7, height: 7)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: index)
                .accessibilityHidden(true)
            }
        }
        // Les annonces arrivent après les cartes par défaut, ou changent : on revient à la première.
        .onChange(of: announcements.map(\.id), initial: true) {
            index = announcements.firstIndex { $0.id == preferred } ?? 0
        }
        .task(id: TimerKey(reduceMotion: reduceMotion, count: count)) {
            // Défilement automatique toutes les sept secondes, coupé si l'animation est réduite.
            guard !reduceMotion, count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation { index = (index + 1) % count }
            }
        }
    }

    private struct TimerKey: Equatable {
        let reduceMotion: Bool
        let count: Int
    }

    private func brandCard(_ slide: BrandSlide) -> some View {
        cardFrame(tag: Label(slide.tag, systemImage: slide.icon)) {
            Text(slide.title)
                .font(Brand.TypeStyle.screenDisplay)
                .textCase(.uppercase)
                .fixedSize(horizontal: false, vertical: true)
            Text(slide.body)
                .font(.callout)
                .foregroundStyle(Brand.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func announcementCard(_ item: HomeAnnouncement) -> some View {
        let destination = item.destination
        let card = cardFrame(tag: item.label.map { Text(verbatim: $0) }, photoId: item.photoId) {
            Text(verbatim: item.title)
                .font(Brand.TypeStyle.sectionDisplay)
                .textCase(.uppercase)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
            if let body = item.body {
                Text(verbatim: body)
                    .font(.callout)
                    .foregroundStyle(Brand.white.opacity(0.85))
                    .lineLimit(destination == nil ? 5 : 4)
            }
            if destination != nil {
                HStack(spacing: 4) {
                    Text("announcement.more")
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .font(Brand.TypeStyle.label)
                .padding(.top, 2)
            }
        }
        if let destination {
            Button { open(destination) } label: { card }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isLink)
        } else {
            card
        }
    }

    /// Cadre commun des cartes : étiquette en capsule et logo en haut, textes en bas.
    private func cardFrame<Tag: View, Content: View>(tag: Tag?, photoId: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            HStack {
                if let tag {
                    tag
                        .font(Brand.TypeStyle.eyebrow)
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .padding(.horizontal, Brand.Space.md)
                        .padding(.vertical, 6)
                        .overlay(Capsule().strokeBorder(Brand.white.opacity(0.6)))
                }
                Spacer()
                BCRMark(color: Brand.white.opacity(0.9)).frame(width: 34)
            }
            Spacer(minLength: 0)
            content()
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            AnnouncementBackdrop(photoId: photoId)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Brand.white.opacity(0.12)))
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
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

/// « Ta cote » : la discipline principale du titulaire, sa division et le prochain palier, en une
/// ligne qui ouvre sa fiche. Rien pour un invité ou un compte sans fiche associée.
private struct MyRatingCard: View {
    let pool: RatingPool
    let rating: PlayerRating

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            VStack(alignment: .leading, spacing: 4) {
                Text("home.myrating")
                    .font(Brand.TypeStyle.eyebrow)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Brand.soft)
                HStack(alignment: .firstTextBaseline, spacing: Brand.Space.sm) {
                    Text(verbatim: BCRFormat.rating(rating.rating))
                        .font(.title2.monospacedDigit().weight(.heavy))
                    if let division = rating.division {
                        BCRDivisionLabel(tier: division.tier, name: division.name,
                                         font: .subheadline.weight(.semibold))
                    } else {
                        Text("rating.provisional")
                            .font(.subheadline)
                            .foregroundStyle(Brand.soft)
                    }
                    Text(verbatim: "· " + BCRFormat.pool(pool.rawValue))
                        .font(.subheadline)
                        .foregroundStyle(Brand.soft)
                }
                Group {
                    if let next = rating.division?.next {
                        Text("division.next \(next.name.text()) \(next.pointsToGo)")
                    } else if rating.division != nil {
                        Text("division.top")
                    } else if let missing = rating.matchesToDivision, missing > 0 {
                        if missing == 1 { Text("division.first.one") } else { Text("division.first \(missing)") }
                    }
                }
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
            }
            Spacer(minLength: Brand.Space.sm)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
