import SwiftUI

/// Les cinq entrées de la barre du bas. « Ma fiche » est le bouton central mis en avant.
enum AppTab: Hashable, CaseIterable {
    case home, rankings, me, tournaments, more
}

/// Racine de l'app : une pile de navigation par onglet, conservée quand on change d'onglet.
struct RootView: View {
    @State private var tab = AppTab.home

    var body: some View {
        ZStack {
            Brand.night.ignoresSafeArea()
            ForEach(AppTab.allCases, id: \.self) { item in
                screen(item)
                    .opacity(tab == item ? 1 : 0)
                    .allowsHitTesting(tab == item)
                    .accessibilityHidden(tab != item)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BCRTabBar(selected: $tab)
        }
        .preferredColorScheme(.dark)
        .tint(Brand.action)
    }

    @ViewBuilder
    private func screen(_ item: AppTab) -> some View {
        switch item {
        case .home: HomeView(openTab: { tab = $0 })
        case .rankings: RankingsView()
        case .me: MyProfileView()
        case .tournaments: TournamentsView()
        case .more: MoreView(openTab: { tab = $0 })
        }
    }
}

/// Barre du bas sombre, entrée active en rouge, bouton central rouge qui déborde.
struct BCRTabBar: View {
    @Binding var selected: AppTab

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            item(.home, title: "tab.home", icon: "house", activeIcon: "house.fill")
            item(.rankings, title: "tab.rankings", icon: "rosette", activeIcon: "rosette")
            center
            item(.tournaments, title: "tab.tournaments", icon: "calendar", activeIcon: "calendar")
            item(.more, title: "tab.more", icon: "ellipsis", activeIcon: "ellipsis", rotated: true)
        }
        .padding(.top, Brand.Space.sm)
        .padding(.bottom, Brand.Space.xs)
        .frame(maxWidth: .infinity)
        .background(Brand.chrome.ignoresSafeArea(edges: .bottom))
    }

    private func item(_ tab: AppTab, title: LocalizedStringKey, icon: String,
                      activeIcon: String, rotated: Bool = false) -> some View {
        let active = selected == tab
        return Button { selected = tab } label: {
            VStack(spacing: Brand.Space.xs) {
                Image(systemName: active ? activeIcon : icon)
                    .font(.system(size: 21, weight: .regular))
                    .rotationEffect(.degrees(rotated ? 90 : 0))
                    .frame(height: 26)
                Text(title)
                    .font(Brand.TypeStyle.tab)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(active ? Brand.action : Brand.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var center: some View {
        let active = selected == .me
        return Button { selected = .me } label: {
            VStack(spacing: Brand.Space.xs) {
                Color.clear
                    .frame(height: 26)
                    .overlay(alignment: .bottom) {
                        ZStack {
                            Circle()
                                .fill(Brand.action)
                                .shadow(color: Brand.action.opacity(0.6), radius: 14)
                            BCRMark().padding(15)
                        }
                        .frame(width: 64, height: 64)
                        .offset(y: 4)
                    }
                Text("tab.me")
                    .font(Brand.TypeStyle.tab)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(active ? Brand.action : Brand.white)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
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
