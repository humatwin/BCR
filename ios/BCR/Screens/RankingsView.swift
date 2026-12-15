import SwiftUI

/// Deux familles de classements : la cote BCR (Glicko-2 propre à BCR) et le classement
/// officiel de Badminton Canada. Aucun des deux n'est encore servi par le backend.
enum RankingSource: CaseIterable, Hashable {
    case bcr, canada

    var title: LocalizedStringKey {
        switch self {
        case .bcr: "rankings.source.bcr"
        case .canada: "rankings.source.canada"
        }
    }

    /// La cote BCR a un classement général en plus des disciplines.
    var disciplines: [RankingDiscipline] {
        switch self {
        case .bcr: [.overall, .ms, .ws, .md, .wd, .xd]
        case .canada: [.ms, .ws, .md, .wd, .xd]
        }
    }
}

enum RankingDiscipline: CaseIterable, Hashable {
    case overall, ms, ws, md, wd, xd

    var short: LocalizedStringKey {
        switch self {
        case .overall: "discipline.overall"
        case .ms: "discipline.ms.short"
        case .ws: "discipline.ws.short"
        case .md: "discipline.md.short"
        case .wd: "discipline.wd.short"
        case .xd: "discipline.xd.short"
        }
    }
}

/// Classements : choix de la source, puis de la discipline. L'écran est prêt ; les listes
/// arriveront avec l'étape 11 du backend (cote BCR) et une lecture du classement officiel.
struct RankingsView: View {
    @State private var source = RankingSource.bcr
    @State private var discipline = RankingDiscipline.overall

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.lg) {
                    BCRScreenHeader(title: "rankings.title", subtitle: "rankings.subtitle")
                    BCRSegmented(items: RankingSource.allCases, selected: $source) { $0.title }
                    BCRPillBar(items: source.disciplines, selected: $discipline) { $0.short }
                        .padding(.horizontal, -Brand.Space.lg)
                    SourceNote(source: source)
                    empty
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .bcrRootScreen()
        }
        .onChange(of: source) { newSource in
            // Le classement général n'existe que pour la cote BCR.
            if !newSource.disciplines.contains(discipline) { discipline = newSource.disciplines[0] }
        }
    }

    private var empty: some View {
        VStack(spacing: Brand.Space.md) {
            switch source {
            case .bcr:
                BCREmptyState(icon: "trophy", title: "rankings.empty.title", message: "rankings.empty.bcr")
            case .canada:
                BCREmptyState(icon: "flag", title: "rankings.empty.title", message: "rankings.empty.canada")
            }
            NavigationLink(value: Route.players) {
                Label("rankings.empty.action", systemImage: "magnifyingglass")
                    .font(Brand.TypeStyle.label)
                    .foregroundStyle(Brand.white)
                    .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
                    .background(Brand.maple, in: RoundedRectangle(cornerRadius: Brand.controlRadius, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }
}

/// Explique d'où vient le classement choisi. La cote BCR n'est pas un classement officiel.
private struct SourceNote: View {
    let source: RankingSource

    var body: some View {
        HStack(alignment: .top, spacing: Brand.Space.md) {
            Image(systemName: source == .bcr ? "function" : "building.columns")
                .font(.headline)
                .foregroundStyle(Brand.action)
                .frame(width: 32)
                .accessibilityHidden(true)
            Text(source == .bcr ? LocalizedStringKey("rankings.note.bcr") : LocalizedStringKey("rankings.note.canada"))
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Brand.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Podium des trois premiers, prêt pour l'étape 11. Avatars génériques.
struct RankingPodium: View {
    struct Entry: Hashable {
        let name: String
        let rating: Double
    }

    let entries: [Entry]

    var body: some View {
        HStack(alignment: .bottom, spacing: Brand.Space.sm) {
            if entries.count > 1 { step(entries[1], rank: 2, height: 92) }
            if let first = entries.first { step(first, rank: 1, height: 124) }
            if entries.count > 2 { step(entries[2], rank: 3, height: 72) }
        }
    }

    private func step(_ entry: Entry, rank: Int, height: CGFloat) -> some View {
        VStack(spacing: Brand.Space.sm) {
            BCRAvatar(size: rank == 1 ? 64 : 52)
            Text(verbatim: BCRFormat.nameParts(entry.name).family)
                .font(.footnote.weight(.heavy))
                .textCase(.uppercase)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            VStack(spacing: 2) {
                Text(verbatim: "\(rank)").font(Brand.TypeStyle.rank)
                Text(verbatim: BCRFormat.rating(entry.rating))
                    .font(Brand.TypeStyle.caption.monospacedDigit())
                    .opacity(0.85)
            }
            .frame(maxWidth: .infinity, minHeight: height)
            .background(rank == 1 ? AnyShapeStyle(Brand.heroGradient) : AnyShapeStyle(Brand.pill),
                        in: UnevenTop(radius: 16))
        }
        .foregroundStyle(Brand.white)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Rectangle aux coins supérieurs arrondis (marches du podium). Compatible iOS 16.
private struct UnevenTop: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Ligne de classement, prête pour l'étape 11 : rang condensé, avatar générique, nom, province, cote.
struct RankingRow: View {
    let rank: Int
    let name: String
    let province: String?
    let rating: Double
    let provisional: Bool

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            Text(verbatim: "\(rank)")
                .font(Brand.TypeStyle.rank)
                .foregroundStyle(rank <= 3 ? Brand.action : Brand.white)
                .frame(width: 40, alignment: .leading)
            BCRAvatar(size: 46)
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
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
// Aperçu Xcode uniquement, avec des noms fictifs clairement identifiés. Jamais affiché dans l'app.
#Preview("Classement (fictif)") {
    VStack(spacing: 0) {
        RankingPodium(entries: [
            .init(name: "Exemple Premier", rating: 1874),
            .init(name: "Exemple Deuxième", rating: 1802),
            .init(name: "Exemple Troisième", rating: 1765),
        ])
        RankingRow(rank: 4, name: "Exemple Quatrième", province: "QC", rating: 1712, provisional: false)
        RankingRow(rank: 5, name: "Exemple Cinquième", province: "ON", rating: 1698, provisional: true)
    }
    .padding()
    .background(Brand.night)
    .preferredColorScheme(.dark)
}
#endif
