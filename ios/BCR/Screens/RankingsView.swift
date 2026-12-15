import SwiftUI

/// Disciplines des futurs classements BCR.
enum RankingDiscipline: CaseIterable, Hashable {
    case ms, ws, md, wd, xd

    var short: LocalizedStringKey {
        switch self {
        case .ms: "discipline.ms.short"
        case .ws: "discipline.ws.short"
        case .md: "discipline.md.short"
        case .wd: "discipline.wd.short"
        case .xd: "discipline.xd.short"
        }
    }
}

/// Classements : l'écran est prêt, les données arriveront avec l'étape 11 du backend.
/// En attendant, l'état vide renvoie vers la recherche de joueurs.
struct RankingsView: View {
    @State private var discipline = RankingDiscipline.ms

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Brand.Space.lg) {
                    BCRScreenHeader(title: "rankings.title", subtitle: "rankings.subtitle")
                    BCRPillBar(items: RankingDiscipline.allCases, selected: $discipline) { $0.short }
                        .padding(.horizontal, -Brand.Space.lg)
                    HStack {
                        Text("rankings.column.player")
                        Spacer()
                        Text("rankings.column.rating")
                    }
                    .font(Brand.TypeStyle.label)
                    .textCase(.uppercase)
                    .padding(.top, Brand.Space.sm)
                    RankingsEmpty()
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .bcrRootScreen()
        }
    }
}

private struct RankingsEmpty: View {
    var body: some View {
        VStack(spacing: Brand.Space.md) {
            BCREmptyState(icon: "rosette", title: "rankings.empty.title", message: "rankings.empty.message")
            NavigationLink(value: Route.players) {
                Text("rankings.empty.action")
                    .font(Brand.TypeStyle.label)
                    .foregroundStyle(Brand.white)
                    .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
                    .background(Brand.action, in: RoundedRectangle(cornerRadius: Brand.controlRadius))
            }
            .buttonStyle(.plain)
        }
    }
}

/// Ligne de classement, prête pour l'étape 11 : rang, avatar générique, nom, province, cote.
/// Le premier est mis en avant sur une carte rouge.
struct RankingRow: View {
    let rank: Int
    let name: String
    let province: String?
    let rating: Double
    let provisional: Bool

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            Text(verbatim: "\(rank)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(rank == 1 ? Brand.night : Brand.white)
                .frame(width: 40, height: 40)
                .background(rank == 1 ? Brand.white : Brand.pill, in: Circle())
            BCRAvatar(size: rank == 1 ? 64 : 56, ring: rank == 1 ? Brand.white : Brand.hairline)
            VStack(alignment: .leading, spacing: 2) {
                BCRPlayerName(name: name)
                if let province {
                    Text(verbatim: province).font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
                }
            }
            Spacer(minLength: Brand.Space.sm)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: BCRFormat.rating(rating)).font(.headline.monospacedDigit().weight(.heavy))
                if provisional {
                    Text("rating.provisional").font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
                }
            }
        }
        .foregroundStyle(Brand.white)
        .padding(.vertical, Brand.Space.md)
        .padding(.horizontal, rank == 1 ? Brand.Space.md : 0)
        .background {
            if rank == 1 {
                RoundedRectangle(cornerRadius: Brand.radius).fill(Brand.redGradient)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
// Aperçu Xcode uniquement, avec des noms fictifs clairement identifiés. Jamais affiché dans l'app.
#Preview("Lignes de classement (fictif)") {
    VStack(spacing: 0) {
        RankingRow(rank: 1, name: "Exemple Premier", province: "QC", rating: 1874, provisional: false)
        RankingRow(rank: 2, name: "Exemple Deuxième", province: "ON", rating: 1802, provisional: false)
        RankingRow(rank: 3, name: "Exemple Troisième", province: "QC", rating: 1765, provisional: true)
    }
    .padding()
    .background(Brand.night)
    .preferredColorScheme(.dark)
}
#endif
