import SwiftUI
import UIKit

/// Bouton central « Ma fiche ». Tant que la connexion n'est pas branchée dans l'app, l'écran
/// montre l'état de session (`bcr_me_v1`, invité) et une entrée « Bientôt » pour chaque fonction
/// du compte qui existe déjà dans le backend.
struct MyProfileView: View {
    @StateObject private var session = SessionStore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    BCRScreenHeader(title: "tab.me")
                        .padding(.horizontal, Brand.Space.lg)
                    hero
                    VStack(alignment: .leading, spacing: Brand.Space.xl) {
                        NavigationLink(value: Route.players) {
                            Text("me.find")
                                .font(Brand.TypeStyle.label)
                                .foregroundStyle(Brand.white)
                                .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
                                .background(Brand.maple, in: RoundedRectangle(cornerRadius: Brand.controlRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        BCRSoonGroup(title: "me.group.account") {
                            BCRSoonRow(icon: "person.crop.circle.badge.plus", title: "me.signin", detail: "me.signin.detail")
                            BCRSoonRow(icon: "person.2.fill", title: "me.roles", detail: "me.roles.detail")
                        }
                        BCRSoonGroup(title: "me.group.profile") {
                            BCRSoonRow(icon: "link", title: "me.claim", detail: "me.claim.detail")
                            BCRSoonRow(icon: "doc.text.magnifyingglass", title: "me.review", detail: "me.review.detail")
                            BCRSoonRow(icon: "figure.badminton", title: "me.amateur", detail: "me.amateur.detail")
                            BCRSoonRow(icon: "square.and.pencil", title: "me.edit", detail: "me.edit.detail")
                            BCRSoonRow(icon: "person.crop.square", title: "me.avatar", detail: "me.avatar.detail")
                        }
                        BCRSoonGroup(title: "me.group.data") {
                            BCRSoonRow(icon: "chart.bar.xaxis", title: "me.stats", detail: "me.stats.detail")
                            BCRSoonRow(icon: "chart.line.uptrend.xyaxis", title: "me.history", detail: "me.history.detail")
                            BCRSoonRow(icon: "exclamationmark.bubble", title: "me.reports", detail: "me.reports.detail")
                            BCRSoonRow(icon: "tag.slash", title: "me.untag", detail: "me.untag.detail")
                        }
                    }
                    .padding(Brand.Space.lg)
                    .padding(.bottom, Brand.Space.section)
                }
            }
            .scrollIndicators(.hidden)
            .bcrRootScreen()
        }
        .task { await session.loadIfNeeded() }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Brand.Space.lg) {
            HStack(alignment: .top) {
                BCRAvatar(size: 84, ring: Brand.white)
                Spacer()
                // État lu dans le backend : « invité » tant que la connexion n'est pas branchée.
                Label("me.state.guest", systemImage: "person.crop.circle.badge.questionmark")
                    .font(Brand.TypeStyle.caption)
                    .padding(.horizontal, Brand.Space.sm)
                    .padding(.vertical, Brand.Space.xs)
                    .background(Brand.white.opacity(0.16), in: Capsule())
                    .opacity(session.state?.state == "guest" ? 1 : 0)
            }
            Text("me.title")
                .font(Brand.TypeStyle.screenDisplay)
                .textCase(.uppercase)
                .fixedSize(horizontal: false, vertical: true)
            Text("me.body")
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
        .padding(.horizontal, Brand.Space.lg)
    }
}

/// Menu « Plus » : carte du compte, puis grille de tuiles vers chaque partie de l'app.
struct MoreView: View {
    let openTab: (AppTab) -> Void

    private let columns = [GridItem(.flexible(), spacing: Brand.Space.md),
                           GridItem(.flexible(), spacing: Brand.Space.md)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.lg) {
                    BCRScreenHeader(title: "tab.more")
                    GuestCard()
                    LazyVGrid(columns: columns, spacing: Brand.Space.md) {
                        tabTile("more.rankings", icon: "trophy.fill", tab: .rankings)
                        tabTile("more.events", icon: "calendar", tab: .tournaments)
                        linkTile("more.players", icon: "person.2.fill", route: .players)
                        tabTile("more.me", icon: "person.crop.square.fill", tab: .me)
                        linkTile("more.photographer", icon: "camera.fill", route: .photographer)
                        linkTile("more.settings", icon: "gearshape.fill", route: .settings)
                    }
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .bcrRootScreen()
        }
    }

    private func tabTile(_ title: LocalizedStringKey, icon: String, tab: AppTab) -> some View {
        Button { openTab(tab) } label: { tile(title, icon: icon) }
            .buttonStyle(.plain)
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
}

/// Carte du compte. Mode invité tant que la connexion n'est pas branchée.
private struct GuestCard: View {
    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            BCRAvatar(size: 56)
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                Text("more.guest").font(.headline)
                Text("more.guest.body")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Brand.Space.lg)
        .background {
            Brand.cardGradient
                .overlay(alignment: .trailing) {
                    BCRCourtMotif(opacity: 0.06, width: 120).offset(x: 50)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.hairline))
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

/// Réglages : langue (réglage iOS de l'app), mesure d'usage, source des données, guide, version.
struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var usage = UsageTracker.shared

    var body: some View {
        List {
            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("settings.language", systemImage: "globe")
                }
            } footer: {
                Text("settings.language.footer")
            }

            // Accord explicite exigé par le backend avant toute mesure (`bcr_track_event_v1`).
            Section {
                Toggle(isOn: $usage.consent) {
                    Label("settings.usage", systemImage: "chart.bar")
                }
                .tint(Brand.action)
            } footer: {
                Text("settings.usage.footer")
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

            Section {
                NavigationLink(value: Route.styleGuide) {
                    Label("guide", systemImage: "paintpalette")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .bcrPushedScreen("more.settings")
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "\(short) (\(build))"
    }
}
