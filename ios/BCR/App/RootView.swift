import SwiftUI
import UIKit

/// Les cinq entrées de la barre du bas. « Ma fiche » est le bouton central mis en avant.
enum AppTab: Hashable, CaseIterable {
    case home, rankings, me, tournaments, more
}

/// Racine de l'app : l'accueil de connexion tant qu'aucun mode n'est choisi, puis une pile de
/// navigation par onglet, conservée quand on change d'onglet.
struct RootView: View {
    @AppStorage(AppLanguage.key) private var language = AppLanguage.current
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var alerts = PlayerAlerts.shared
    @State private var homeTarget: AlertDestination?
    @State private var rankingTarget: AlertDestination?
    @State private var tab: AppTab
    @State private var profilePath: [Route] = []
    /// Hauteur mesurée de la barre du bas (hors zone de l'indicateur d'accueil).
    @State private var barHeight: CGFloat = 90
    /// Clavier ouvert : la barre du bas se retire, comme dans les recherches d'iOS, au lieu de
    /// remonter au-dessus du clavier et de cacher le contenu.
    @State private var keyboardShown = false

    init() {
        var initial = AppTab.home
        #if DEBUG
        // Captures de contrôle : `-BCRTab rankings` au lancement ouvre directement un onglet.
        switch UserDefaults.standard.string(forKey: "BCRTab") {
        case "rankings": initial = .rankings
        case "me": initial = .me
        case "alerts":
            initial = .me
            _profilePath = State(initialValue: [.settings, .alerts])
        case "tournaments": initial = .tournaments
        case "more", "explore": initial = .more
        default: break
        }
        if LiveDirectory.demoMode == "detail" { initial = .tournaments }
        #endif
        _tab = State(initialValue: initial)
    }

    var body: some View {
        Group {
            if account.entry == nil {
                WelcomeView()
            } else {
                tabs
            }
        }
        .bcrPadColumn()
        .environment(\.locale, language.locale)
        .onChange(of: language) {
            if account.entry != nil { Task { await HomeAnnouncementsStore.shared.refreshIfStale() } }
        }
        .animation(.easeInOut(duration: 0.25), value: account.entry)
        .task(id: RefreshKey(entry: account.entry, profile: account.ownProfile, language: language)) {
            ReviewPrompt.shared.recordOpening()
            await account.start()
            guard !Task.isCancelled else { return }
            openAlert()
            // Connexion, changement de compte ou déconnexion : la rangée « Mes tournois » suit le compte.
            Task { await HomeEventsStore.shared.refresh() }
            await alerts.refresh(force: true)
        }
        .onChange(of: phase) { _, new in
            if new == .background { alerts.schedule() }
            if new == .active {
                ReviewPrompt.shared.recordOpening()
                Task {
                    await account.start()
                    if account.entry == .account { await account.refreshMe() }
                    await HomeEventsStore.shared.refreshIfStale(maxAge: 60)
                    await alerts.refresh()
                }
            }
        }
        .onChange(of: alerts.destination) { openAlert() }
        .onOpenURL { url in
            guard url.scheme == "bcr-player", url.host == "profile" else { return }
            profilePath = []
            tab = .me
        }
        .onChange(of: account.entry) { _, entry in
            if entry == nil {
                profilePath.removeAll()
                homeTarget = nil
                rankingTarget = nil
                tab = .home
            }
        }
    }

    private struct RefreshKey: Equatable {
        let entry: AccountStore.Entry?
        let profile: String?
        let language: AppLanguage
    }

    private func openAlert() {
        guard let target = alerts.destination, account.entry != nil else { return }
        alerts.destination = nil
        switch target.topic {
        case .progress, .trial:
            profilePath = target.topic == .trial ? [.analyst] : []
            tab = .me
        case .leader:
            rankingTarget = target
            tab = .rankings
        case .news, .video:
            homeTarget = target
            tab = .home
        }
    }

    private var tabs: some View {
        // TabView système à barre masquée : chaque onglet garde sa pile, et seul l'onglet visible
        // reçoit les touches. (Une pile d'onglets superposés en opacité 0 laissait passer les
        // touches de « Plus » vers l'accueil caché dessous.)
        // Le TabView ne transmet pas un safeAreaInset posé autour de lui : la hauteur mesurée de la
        // barre descend par l'environnement, et chaque écran (racine ou poussé) la réserve sur son
        // propre défilement (`bcrTabBarSpace`), pour que rien ne passe dessous.
        TabView(selection: $tab) {
            ForEach(AppTab.allCases, id: \.self) { item in
                screen(item)
                    .environment(\.bcrTabBarHeight, keyboardShown ? 0 : barHeight)
                    .tag(item)
                    .toolbar(.hidden, for: .tabBar)
            }
        }
        .background(Brand.night.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if !keyboardShown {
                BCRTabBar(selected: $tab) { profilePath.removeAll() }
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: TabBarHeightKey.self, value: proxy.size.height)
                        }
                    }
            }
        }
        .onPreferenceChange(TabBarHeightKey.self) { if !keyboardShown { barHeight = $0 } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
        }
        .preferredColorScheme(.dark)
        .tint(Brand.action)
        // Mesure d'usage : seulement si l'utilisateur l'a activée dans les réglages.
        .task {
            UsageTracker.shared.track(.open)
            await LiveDirectory.shared.refresh()
        }
        .onChange(of: tab) { _, newTab in
            switch newTab {
            case .rankings: UsageTracker.shared.track(.rankings)
            case .tournaments: UsageTracker.shared.track(.tournaments)
            default: break
            }
        }
    }

    @ViewBuilder
    private func screen(_ item: AppTab) -> some View {
        #if DEBUG
        // Captures de contrôle : `-BCRPlayer <id_bcr>` ouvre cette fiche joueur à la place de l'accueil.
        if item == .home, let player = UserDefaults.standard.string(forKey: "BCRPlayer"), !player.isEmpty {
            DebugPushedPlayer(playerID: player)
        } else {
            release(item)
        }
        #else
        release(item)
        #endif
    }

    @ViewBuilder
    private func release(_ item: AppTab) -> some View {
        switch item {
        case .home: HomeView(openTab: { tab = $0 }, target: homeTarget).id(homeTarget?.id)
        case .rankings:
            RankingsView(selectedBoard: rankingTarget?.item.flatMap(RankingBoard.init(rawValue:)))
                .id(rankingTarget?.id)
        case .me: MyProfileView(path: $profilePath)
        case .tournaments: TournamentsView()
        case .more: MoreView()
        }
    }
}

/// Barre du bas flottante en verre dépoli. Bouton central carré arrondi blanc, avec la feuille
/// BCR en rouge. Entrée active : icône pleine rouge et point sous le libellé.
struct BCRTabBar: View {
    @Binding var selected: AppTab
    let returnToProfile: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            item(.home, title: "tab.home", icon: "house", activeIcon: "house.fill")
            item(.rankings, title: "tab.rankings", icon: "trophy", activeIcon: "trophy.fill")
            center
            item(.tournaments, title: "tab.tournaments", icon: "calendar", activeIcon: "calendar")
            item(.more, title: "tab.more", icon: "square.grid.2x2", activeIcon: "square.grid.2x2.fill")
        }
        .padding(.horizontal, Brand.Space.xs)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Brand.hairline))
        .shadow(color: .black.opacity(0.55), radius: 18, y: 8)
        .padding(.horizontal, Brand.Space.md)
        .padding(.top, Brand.Space.lg)
        .padding(.bottom, Brand.Space.xs)
        .background {
            LinearGradient(stops: [
                .init(color: Brand.night.opacity(0), location: 0),
                .init(color: Brand.night.opacity(0.92), location: 0.45),
                .init(color: Brand.night, location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }

    private func item(_ tab: AppTab, title: LocalizedStringKey, icon: String, activeIcon: String) -> some View {
        let active = selected == tab
        return Button {
            if selected != tab { BCRHaptics.selection() }
            selected = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: active ? activeIcon : icon)
                    .font(.system(size: 19, weight: active ? .semibold : .regular))
                    .frame(height: 24)
                Text(title)
                    .font(Brand.TypeStyle.tab)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Circle()
                    .fill(active ? Brand.action : Color.clear)
                    .frame(width: 4, height: 4)
            }
            .foregroundStyle(active ? Brand.action : Brand.white.opacity(0.8))
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var center: some View {
        let active = selected == .me
        return Button {
            if selected != .me { BCRHaptics.selection() }
            returnToProfile()
            selected = .me
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Brand.white)
                    .shadow(color: .black.opacity(0.45), radius: active ? 12 : 8, y: 4)
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Brand.action, lineWidth: active ? 2.5 : 0)
                BCRMark(color: Brand.action).padding(13)
            }
            .frame(width: 58, height: 58)
            .offset(y: -12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("tab.me"))
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

extension View {
    /// Enregistre les écrans communs (joueurs, fiche, tournoi, match, réglages) sur une pile.
    func bcrDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .players: PlayersView()
            case .player(let id): PlayerProfileView(playerID: id)
            case .headToHead(let player, let opponent): HeadToHeadView(player: player, opponent: opponent)
            case .event(let event): TournamentDetailView(event: event)
            case .eventLink(let id): EventLinkView(eventID: id)
            case .match(let event, let day, let match): MatchView(event: event, day: day, match: match)
            case .photographer: PhotographerView()
            case .claim: ClaimRouteView()
            case .accountMenu: AccountMenuView()
            case .settings: SettingsView()
            case .analyst: AnalystView()
            case .alerts: AlertSettingsView()
            case .journal(let month): JournalEditionView(month: month)
            case .journalArchive: JournalArchiveView()
            case .journalPersonal(let month, let player): JournalPersonalView(month: month, player: player)
            case .aboutMe(let player): AboutMeRouteView(playerID: player)
            }
        }
    }

    /// Barre de navigation sombre des écrans poussés.
    func bcrPushedScreen(_ title: LocalizedStringKey) -> some View {
        self
            .background(Brand.night.ignoresSafeArea())
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            // La racine d'un onglet masque sa barre : on la réaffiche ici pour garder la flèche
            // de retour en haut à gauche (et le glissement depuis le bord).
            .toolbar(.visible, for: .navigationBar)
            .bcrTabBarSpace()
            .toolbarBackground(Brand.night, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }

    /// Écran racine d'un onglet : en-tête maison, sans barre de navigation. Un fond noir couvre
    /// la barre d'état, pour que le contenu défilé ne se mêle pas à l'heure et à la batterie.
    func bcrRootScreen() -> some View {
        self
            .background(Brand.night.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: 0)
                    .background(Brand.night.ignoresSafeArea(edges: .top))
            }
            .toolbar(.hidden, for: .navigationBar)
            .bcrTabBarSpace()
            .bcrDestinations()
    }
}

#if DEBUG
/// Captures de contrôle : la fiche est poussée sur la pile de l'accueil, comme après un toucher,
/// pour vérifier la flèche de retour.
private struct DebugPushedPlayer: View {
    let playerID: String
    @State private var path: [Route]

    init(playerID: String) {
        self.playerID = playerID
        // `-BCROpponent <id_bcr>` ouvre le face-à-face, `-BCREvent <id>` la page d'un tournoi.
        let defaults = UserDefaults.standard
        if let opponent = defaults.string(forKey: "BCROpponent"), !opponent.isEmpty {
            _path = State(initialValue: [.headToHead(player: playerID, opponent: opponent)])
        } else if let event = defaults.string(forKey: "BCREvent"), !event.isEmpty {
            _path = State(initialValue: [.eventLink(id: event)])
        } else {
            _path = State(initialValue: [.player(id: playerID)])
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Text("brand")
                .font(Brand.TypeStyle.screenDisplay)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .bcrRootScreen()
        }
    }
}
#endif

/// iPad : la mise en page de l'iPhone, dans une colonne centrée sur le fond noir. La classe compacte
/// garde la barre du bas de BCR, sans la barre d'onglets du haut propre à iPadOS.
private struct PadColumn: ViewModifier {
    static let maxWidth: CGFloat = 720

    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            content
                .environment(\.horizontalSizeClass, .compact)
                .frame(maxWidth: Self.maxWidth)
                .frame(maxWidth: .infinity)
                .background(Brand.night.ignoresSafeArea())
        } else {
            content
        }
    }
}

private extension View {
    func bcrPadColumn() -> some View { modifier(PadColumn()) }
}

/// Hauteur de la barre du bas, remontée à la racine pour réserver la place dans chaque onglet.
private struct TabBarHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 90
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct TabBarHeightEnvironment: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Hauteur de la barre du bas flottante ; 0 hors des onglets (accueil de connexion, plein écran).
    var bcrTabBarHeight: CGFloat {
        get { self[TabBarHeightEnvironment.self] }
        set { self[TabBarHeightEnvironment.self] = newValue }
    }
}

/// Réserve en bas de l'écran la hauteur de la barre d'onglets.
private struct TabBarSpace: ViewModifier {
    @Environment(\.bcrTabBarHeight) private var height

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: height).allowsHitTesting(false)
        }
    }
}

extension View {
    /// À poser sur le défilement d'un écran affiché sous la barre d'onglets.
    func bcrTabBarSpace() -> some View { modifier(TabBarSpace()) }
}
