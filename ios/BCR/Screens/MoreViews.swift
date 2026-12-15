import SwiftUI
import UIKit

/// Bouton central « Ma fiche ». Tant que la connexion n'est pas branchée dans l'app,
/// on explique ce que la fiche apportera et on propose de chercher sa fiche publique.
struct MyProfileView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    BCRScreenHeader(title: "tab.me", subtitle: "me.eyebrow")
                        .padding(.horizontal, Brand.Space.lg)
                    VStack(alignment: .leading, spacing: Brand.Space.lg) {
                        HStack(alignment: .top) {
                            BCRAvatar(size: 84, ring: Brand.white)
                            Spacer()
                            BCRMark(color: Brand.white.opacity(0.9)).frame(width: 40)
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

                    VStack(alignment: .leading, spacing: Brand.Space.lg) {
                        Feature(icon: "list.bullet.rectangle", title: "me.feature.results")
                        Feature(icon: "chart.line.uptrend.xyaxis", title: "me.feature.rating")
                        Feature(icon: "camera", title: "me.feature.photos")

                        NavigationLink(value: Route.players) {
                            Text("me.find")
                                .font(Brand.TypeStyle.label)
                                .foregroundStyle(Brand.white)
                                .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
                                .background(Brand.maple, in: RoundedRectangle(cornerRadius: Brand.controlRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, Brand.Space.sm)

                        Text("me.soon")
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                    }
                    .padding(Brand.Space.xl)
                }
            }
            .scrollIndicators(.hidden)
            .bcrRootScreen()
        }
    }

    private struct Feature: View {
        let icon: String
        let title: LocalizedStringKey

        var body: some View {
            HStack(spacing: Brand.Space.lg) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(Brand.action)
                    .frame(width: 44, height: 44)
                    .background(Brand.pill, in: Circle())
                    .accessibilityHidden(true)
                Text(title).font(.headline)
                Spacer(minLength: 0)
            }
        }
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
                    BCRScreenHeader(title: "tab.more", subtitle: "more.eyebrow")
                    GuestCard()
                    LazyVGrid(columns: columns, spacing: Brand.Space.md) {
                        tabTile("more.home", icon: "house.fill", tab: .home)
                        tabTile("more.rankings", icon: "trophy.fill", tab: .rankings)
                        tabTile("more.me", icon: "person.crop.square.fill", tab: .me)
                        tabTile("more.events", icon: "calendar", tab: .tournaments)
                        linkTile("more.players", icon: "person.2.fill", route: .players)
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

/// Réglages : langue (réglage iOS de l'app), source des données, guide de style, version.
struct SettingsView: View {
    @Environment(\.openURL) private var openURL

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
