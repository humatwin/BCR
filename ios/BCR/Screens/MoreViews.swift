import SwiftUI
import UIKit

/// Bouton central « Ma fiche ». Son contenu dépend du mode choisi à l'accueil : invité,
/// joueur (sa fiche), coach ou parent (ses favoris), photographe (son espace).
struct MyProfileView: View {
    @ObservedObject private var account = AccountStore.shared
    @Binding var path: [Route]

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let id = MyRatingStore.profileID(own: account.ownProfile) {
                    PlayerProfileView(playerID: id, personal: true)
                        .id(id)
                } else {
                    AccountMenuView(landing: true)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: account.isAthlete ? Route.accountMenu : Route.settings) {
                        Label("me.menu", systemImage: "line.3.horizontal")
                    }
                    .foregroundStyle(Brand.white)
                }
            }
            .bcrDestinations()
        }
        .task { await account.refreshMe() }
    }
}

/// Sans fiche associée, conserver l'action principale du mode et les favoris.
struct AccountMenuView: View {
    var landing = false
    @ObservedObject private var account = AccountStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.xl) {
                if landing {
                    hero
                    content
                } else {
                    NavigationLink(value: Route.settings) {
                        Label("more.settings", systemImage: "gearshape")
                            .frame(maxWidth: .infinity, minHeight: Brand.hitSize, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    if account.isAthlete { upcoming }
                }
            }
            .padding(Brand.Space.lg)
            .padding(.bottom, Brand.Space.section)
        }
        .refreshable { await account.refreshMe() }
        .bcrPushedScreen(landing ? "tab.me" : "me.menu")
    }

    @ViewBuilder
    private var content: some View {
        switch account.signedIn ? account.mode : nil {
        case .athlete?:
            if let id = account.ownProfile {
                primaryLink("me.open", value: .player(id: id))
            } else {
                primaryLink("me.claim", value: .claim)
            }
        case .follower?:
            primaryLink("me.find.player", value: .players)
            FavoritesSection()
        case .photographer?:
            primaryLink("me.photographer", value: .photographer)
        case nil:
            primaryLink("me.find.player", value: .players)
        }
    }

    private var upcoming: some View {
        BCRSoonFold(count: 7) {
            BCRSoonRow(icon: "square.and.pencil", title: "me.edit", detail: "me.edit.detail")
            BCRSoonRow(icon: "doc.text.magnifyingglass", title: "me.review", detail: "me.review.detail")
            BCRSoonRow(icon: "figure.badminton", title: "me.amateur", detail: "me.amateur.detail")
            BCRSoonRow(icon: "chart.bar.xaxis", title: "me.stats", detail: "me.stats.detail")
            BCRSoonRow(icon: "chart.line.uptrend.xyaxis", title: "me.history", detail: "me.history.detail")
            BCRSoonRow(icon: "exclamationmark.bubble", title: "me.reports", detail: "me.reports.detail")
            BCRSoonRow(icon: "tag.slash", title: "me.untag", detail: "me.untag.detail")
        }
    }

    /// Libellé du mode : « Joueur », « Parent », « Coach », « Photographe » ou « Invité ».
    private var modeLabel: Text {
        guard account.signedIn, let mode = account.mode else { return Text("me.state.guest") }
        switch mode {
        case .athlete: return Text("mode.athlete")
        case .follower: return Text(account.follower == .coach ? LocalizedStringKey("mode.coach") : LocalizedStringKey("mode.parent"))
        case .photographer: return Text("mode.photographer")
        }
    }

    private func primaryLink(_ title: LocalizedStringKey, value: Route) -> some View {
        NavigationLink(value: value) { Text(title) }
            .buttonStyle(BCRButtonStyle(.important))
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Brand.Space.lg) {
            HStack(alignment: .top) {
                BCRAvatar(size: 84, ring: Brand.white, player: account.ownProfile)
                Spacer()
                Label { modeLabel } icon: { Image(systemName: account.signedIn ? (account.mode?.icon ?? "person") : "person.crop.circle.badge.questionmark") }
                    .font(Brand.TypeStyle.caption)
                    .padding(.horizontal, Brand.Space.sm)
                    .padding(.vertical, Brand.Space.xs)
                    .background(Brand.white.opacity(0.16), in: Capsule())
            }
            Text(heroTitle)
                .font(Brand.TypeStyle.screenDisplay)
                .textCase(.uppercase)
                .fixedSize(horizontal: false, vertical: true)
            Text(heroBody)
                .font(.callout)
                .foregroundStyle(Brand.white.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Brand.heroGradient
                .overlay(alignment: .topTrailing) {
                    BCRCourtMotif(opacity: 0.12, width: 190).offset(x: 70, y: -30)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var heroTitle: LocalizedStringKey {
        switch account.signedIn ? account.mode : nil {
        case .follower?: "me.follower.title"
        case .photographer?: "me.photographer.title"
        default: "me.title"
        }
    }

    private var heroBody: LocalizedStringKey {
        switch account.signedIn ? account.mode : nil {
        case .athlete?: account.ownProfile == nil ? LocalizedStringKey("me.body") : LocalizedStringKey("me.athlete.body")
        case .follower?: "me.follower.body"
        case .photographer?: "me.photographer.body"
        case nil: "me.guest.body"
        }
    }
}

/// Association de la fiche depuis Ma fiche : le questionnaire « À propos » suit l'association,
/// puis l'écran revient en arrière.
struct ClaimRouteView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var claimedPlayer: String?

    var body: some View {
        Group {
            if let claimedPlayer {
                AboutMeView(playerID: claimedPlayer) { dismiss() }
            } else {
                ClaimProfileView(done: { dismiss() }, claimed: {
                    if let player = AccountStore.shared.ownProfile { claimedPlayer = player } else { dismiss() }
                })
            }
        }
        // Poussée depuis un onglet à barre masquée : flèche de retour visible.
        .toolbar(.visible, for: .navigationBar)
        .bcrTabBarSpace()
    }
}

/// Questionnaire « À propos » ouvert depuis sa fiche : revient en arrière une fois enregistré.
struct AboutMeRouteView: View {
    let playerID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AboutMeView(playerID: playerID) { dismiss() }
            .toolbar(.visible, for: .navigationBar)
            .bcrTabBarSpace()
    }
}

/// Recherche, outils complémentaires et joueurs de ton niveau.
struct MoreView: View {
    @State private var query = ""
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var mine = MyRatingStore.shared

    private let columns = [GridItem(.flexible(), spacing: Brand.Space.md),
                           GridItem(.flexible(), spacing: Brand.Space.md)]

    private var searching: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.lg) {
                    BCRScreenHeader(title: "tab.more")
                    VStack(alignment: .leading, spacing: Brand.Space.sm) {
                        Text("more.explore")
                            .font(Brand.TypeStyle.section)
                            .accessibilityAddTraits(.isHeader)
                        BCRSearchField(hint: "players.search", text: $query)
                    }
                    // Toujours présent, même vide : la recherche part bien à chaque saisie.
                    PlayerSearchResults(query: query, idleHint: false)
                    if !searching {
                        tiles
                        if !mine.nearby.isEmpty { nearby }
                    }
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await account.refreshMe() }
            .bcrRootScreen()
        }
    }

    private var tiles: some View {
        LazyVGrid(columns: columns, spacing: Brand.Space.md) {
            NavigationLink { AnalystView() } label: {
                tile("analyst.title", icon: "figure.badminton")
            }
            .buttonStyle(.plain)
            linkTile("more.players", icon: "person.2.fill", route: .players)
            // Seul un photographe peut déposer des photos : l'espace n'apparaît que pour lui.
            if account.isPhotographer {
                linkTile("more.photographer", icon: "camera.fill", route: .photographer)
            }
            linkTile("more.settings", icon: "gearshape.fill", route: .settings)
        }
    }

    private func linkTile(_ title: LocalizedStringKey, icon: String, route: Route) -> some View {
        NavigationLink(value: route) { tile(title, icon: icon) }
            .buttonStyle(.plain)
    }

    private func tile(_ title: LocalizedStringKey, icon: String) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.lg) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Brand.action)
                .frame(width: 44, height: 44)
                .background(Brand.pill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
                .font(.headline.weight(.heavy))
                .textCase(.uppercase)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(Brand.white)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.hairline))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// Joueurs classés juste au-dessus et au-dessous du titulaire, dans la liste de sa discipline
    /// principale (sa province, sinon le Canada). Sa propre ligne est surlignée.
    private var nearby: some View {
        VStack(alignment: .leading, spacing: Brand.Space.xs) {
            Text("explore.nearby")
                .font(Brand.TypeStyle.section)
                .accessibilityAddTraits(.isHeader)
            if let board = mine.nearbyBoard {
                Text(verbatim: [RankingBoard.label(board.rawValue),
                                mine.nearbyProvince.map(Province.name) ?? String(localized: "rankings.scope.canada")]
                    .joined(separator: " · "))
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
            LazyVStack(spacing: 0) {
                ForEach(mine.nearby) { item in
                    NavigationLink(value: Route.player(id: item.idBcr)) {
                        // Fond débordant de la ligne : les colonnes restent alignées avec les autres.
                        RankingRow(item: item)
                            .background {
                                if item.idBcr == mine.playerID {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Brand.pill)
                                        .padding(.horizontal, -Brand.Space.sm)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Brand.hairline)
                }
            }
        }
    }
}

/// Espace photographe. Les fonctions existent dans le backend (étapes 3, 6 et 7) mais exigent
/// un compte photographe et le service photo, qui n'est pas encore en ligne.
struct PhotographerView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.xl) {
                HStack(alignment: .top, spacing: Brand.Space.md) {
                    Image(systemName: "camera.aperture")
                        .font(.title2)
                        .foregroundStyle(Brand.action)
                        .accessibilityHidden(true)
                    Text("photographer.intro")
                        .font(Brand.TypeStyle.body)
                        .foregroundStyle(Brand.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                BCRSoonGroup(title: "photographer.group.start") {
                    BCRSoonRow(icon: "signature", title: "photographer.contract", detail: "photographer.contract.detail")
                    BCRSoonRow(icon: "textformat", title: "photographer.credit", detail: "photographer.credit.detail")
                }
                BCRSoonGroup(title: "photographer.group.photos") {
                    BCRSoonRow(icon: "square.and.arrow.up", title: "photographer.upload", detail: "photographer.upload.detail")
                    BCRSoonRow(icon: "person.crop.square.filled.and.at.rectangle", title: "photographer.tag", detail: "photographer.tag.detail")
                    BCRSoonRow(icon: "paperplane", title: "photographer.publish", detail: "photographer.publish.detail")
                    BCRSoonRow(icon: "photo.on.rectangle", title: "photographer.mine", detail: "photographer.mine.detail")
                }
            }
            .padding(Brand.Space.lg)
            .padding(.bottom, Brand.Space.section)
        }
        .scrollIndicators(.hidden)
        .bcrPushedScreen("more.photographer")
    }
}

/// Réglages : compte, langue (réglage iOS de l'app), source des données, version. Les boutons
/// « Statistiques d'utilisation » et « Guide de style » sont retirés (demande du 2026-12-20).
struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var account = AccountStore.shared
    @State private var confirmingErase = false
    @State private var working = false
    @State private var failed = false

    var body: some View {
        List {
            Section {
                if account.signedIn {
                    Button { account.showWelcome() } label: {
                        Label("me.switch", systemImage: "arrow.left.arrow.right")
                    }
                    Button { leave(erase: false) } label: {
                        Label("settings.switchAccount", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } else {
                    Button { account.showWelcome() } label: {
                        Label("me.signin", systemImage: "person.crop.circle")
                    }
                }
                Button(role: .destructive) { confirmingErase = true } label: {
                    Label("settings.erase", systemImage: "trash")
                }
            } header: {
                Text("me.group.account")
            } footer: {
                Text(LocalizedStringKey(account.signedIn ? "settings.erase.account" : "settings.erase.guest"))
            }
            .disabled(working)

            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("settings.language", systemImage: "globe")
                }
            } footer: {
                Text("settings.language.footer")
            }

            Section {
                LabeledContent {
                    Text("settings.source.value")
                } label: {
                    Label("settings.source", systemImage: "server.rack")
                }
                LabeledContent {
                    Text(verbatim: version)
                } label: {
                    Label("settings.version", systemImage: "info.circle")
                }
            } footer: {
                Text("settings.source.footer")
            }
        }
        .scrollContentBackground(.hidden)
        .bcrPushedScreen("more.settings")
        .alert("settings.erase.confirm", isPresented: $confirmingErase) {
            Button("action.cancel", role: .cancel) {}
            Button("settings.erase", role: .destructive) { leave(erase: true) }
        } message: {
            Text(LocalizedStringKey(account.signedIn ? "settings.erase.account" : "settings.erase.guest"))
        }
        .alert("settings.account.error", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func leave(erase: Bool) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { try await account.signOut(eraseLocalData: erase) }
            catch { failed = true }
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "\(short) (\(build))"
    }
}
