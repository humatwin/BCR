import SwiftUI
import UIKit

/// Bouton central « Ma fiche ». Tant que la connexion n'est pas branchée dans l'app,
/// on explique ce que la fiche apportera et on propose de chercher sa fiche publique.
struct MyProfileView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: Brand.Space.lg) {
                        BCRAvatar(size: 96, ring: Brand.white)
                        Text("me.title")
                            .font(Brand.TypeStyle.hero)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("me.body")
                            .font(.title3)
                            .foregroundStyle(Brand.white.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Brand.white)
                    .padding(Brand.Space.xl)
                    .padding(.top, Brand.Space.section)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        ZStack(alignment: .trailing) {
                            Brand.redGradient
                            BCRWatermark(opacity: 0.1, size: 380).offset(x: 140, y: 30)
                        }
                        .ignoresSafeArea(edges: .top)
                    }
                    .clipped()

                    VStack(alignment: .leading, spacing: Brand.Space.lg) {
                        Feature(icon: "list.bullet.rectangle", title: "me.feature.results")
                        Feature(icon: "chart.line.uptrend.xyaxis", title: "me.feature.rating")
                        Feature(icon: "camera", title: "me.feature.photos")

                        NavigationLink(value: Route.players) {
                            Text("me.find")
                                .font(Brand.TypeStyle.label)
                                .foregroundStyle(Brand.white)
                                .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
                                .background(Brand.action, in: RoundedRectangle(cornerRadius: Brand.controlRadius))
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

/// Menu « Plus » plein écran, en majuscules, grande feuille BCR en arrière-plan.
struct MoreView: View {
    let openTab: (AppTab) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    tabEntry("more.home", icon: "house", tab: .home)
                    tabEntry("more.rankings", icon: "rosette", tab: .rankings)
                    tabEntry("more.me", icon: "person.crop.circle", tab: .me)
                    tabEntry("more.events", icon: "calendar", tab: .tournaments)
                    linkEntry("more.players", icon: "person", route: .players)
                    linkEntry("more.settings", icon: "gearshape", route: .settings)
                }
                .padding(.horizontal, Brand.Space.section)
                .padding(.top, 48)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .background(alignment: .trailing) {
                BCRWatermark(opacity: 0.08, size: 520)
                    .offset(x: 230, y: 60)
                    .ignoresSafeArea()
            }
            .clipped()
            .bcrRootScreen()
        }
    }

    private func tabEntry(_ title: LocalizedStringKey, icon: String, tab: AppTab) -> some View {
        Button { openTab(tab) } label: { row(title, icon: icon) }
            .buttonStyle(.plain)
    }

    private func linkEntry(_ title: LocalizedStringKey, icon: String, route: Route) -> some View {
        NavigationLink(value: route) { row(title, icon: icon) }
            .buttonStyle(.plain)
    }

    private func row(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: Brand.Space.xl) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .frame(width: 32)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.weight(.regular))
                .textCase(.uppercase)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Brand.white)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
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
