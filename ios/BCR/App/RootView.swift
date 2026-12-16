import SwiftUI

/// Les cinq entrées de la barre du bas. « Ma fiche » est le bouton central mis en avant.
/// « Explorer » remplace « Plus » : la recherche, sans doublon des autres onglets.
enum AppTab: Hashable, CaseIterable {
    case home, rankings, me, tournaments, explore
}

/// Racine de l'app : l'accueil de connexion tant qu'aucun mode n'est choisi, puis une pile de
/// navigation par onglet, conservée quand on change d'onglet.
struct RootView: View {
    @ObservedObject private var account = AccountStore.shared
    @State private var tab: AppTab
    /// Hauteur mesurée de la barre du bas : chaque onglet garde cette marge en bas pour que la
    /// fin d'une liste ou d'une fiche ne reste jamais cachée dessous.
    @State private var barHeight: CGFloat = 88

    init() {
        var initial = AppTab.home
        #if DEBUG
        // Captures de contrôle : `-BCRTab rankings` au lancement ouvre directement un onglet.
        switch UserDefaults.standard.string(forKey: "BCRTab") {
        case "rankings": initial = .rankings
        case "me": initial = .me
        case "tournaments": initial = .tournaments
        case "explore", "more": initial = .explore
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
        .animation(.easeInOut(duration: 0.25), value: account.entry)
        .task { await account.start() }
    }

    private var tabs: some View {
        // TabView système à barre masquée : chaque onglet garde sa pile, et seul l'onglet visible
        // reçoit les touches. (Une pile d'onglets superposés en opacité 0 laissait passer les
        // touches de « Plus » vers l'accueil caché dessous.)
        TabView(selection: $tab) {
            ForEach(AppTab.allCases, id: \.self) { item in
                screen(item)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        Color.clear.frame(height: barHeight).allowsHitTesting(false)
                    }
                    .tag(item)
                    .toolbar(.hidden, for: .tabBar)
            }
        }
        .background(Brand.night.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BCRTabBar(selected: $tab)
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { barHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { barHeight = $0 }
                    }
                }
        }
        .preferredColorScheme(.dark)
        .tint(Brand.action)
        // Mesure d'usage : seulement si l'utilisateur l'a activée dans les réglages.
        .task {
            UsageTracker.shared.track(.open)
            await LiveDirectory.shared.refresh()
        }
        .onChange(of: tab) { newTab in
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
        case .home: HomeView(openTab: { tab = $0 })
        case .rankings: RankingsView()
        case .me: MyProfileView()
        case .tournaments: TournamentsView()
        case .explore: ExploreView()
        }
    }
}

/// Barre du bas flottante en verre dépoli. Bouton central carré arrondi blanc, avec la feuille
/// BCR en rouge. Entrée active : icône pleine rouge et point sous le libellé.
struct BCRTabBar: View {
    @Binding var selected: AppTab

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            item(.home, title: "tab.home", icon: "house", activeIcon: "house.fill")
            item(.rankings, title: "tab.rankings", icon: "trophy", activeIcon: "trophy.fill")
            center
            item(.tournaments, title: "tab.tournaments", icon: "calendar", activeIcon: "calendar")
            item(.explore, title: "tab.explore", icon: "magnifyingglass", activeIcon: "magnifyingglass")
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
            case .event(let event): TournamentDetailView(event: event)
            case .match(let event, let day, let match): MatchView(event: event, day: day, match: match)
            case .photographer: PhotographerView()
            case .claim: ClaimRouteView()
            case .settings: SettingsView()
            case .styleGuide: StyleGuide().navigationTitle(Text("guide"))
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
            .toolbarBackground(Brand.night, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }

    /// Écran racine d'un onglet : en-tête maison, sans barre de navigation.
    func bcrRootScreen() -> some View {
        self
            .background(Brand.night.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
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
        _path = State(initialValue: [.player(id: playerID)])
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
