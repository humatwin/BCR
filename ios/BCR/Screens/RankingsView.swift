import SwiftUI

/// Deux familles de classements : la cote BCR (Glicko-2 propre à BCR, étape 11 du backend) et le
/// classement officiel de Badminton Canada, que le backend ne sert pas encore.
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

    /// Liste correspondante du backend. Le général n'en a pas encore.
    var board: RankingBoard? {
        switch self {
        case .overall: nil
        case .ms: .ms
        case .ws: .ws
        case .md: .md
        case .wd: .wd
        case .xd: .xd
        }
    }
}

/// Classements : choix de la source, de la discipline, puis de la province et de la catégorie
/// d'âge. La cote BCR lit `bcr_rankings_v1` et `bcr_ranking_filters_v1`.
struct RankingsView: View {
    @StateObject private var store = RankingsStore()
    @State private var source = RankingSource.bcr
    @State private var discipline = RankingDiscipline.ms
    @State private var province: String?
    @State private var age: String?

    /// Liste à charger, ou nil quand l'écran montre un état « Bientôt ».
    private var query: RankingsStore.Query? {
        guard source == .bcr, let board = discipline.board else { return nil }
        return .init(board: board, province: province, age: age)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.lg) {
                    BCRScreenHeader(title: "rankings.title")
                    BCRSegmented(items: RankingSource.allCases, selected: $source) { $0.title }
                    BCRPillBar(items: source.disciplines, selected: $discipline) { $0.short }
                        .padding(.horizontal, -Brand.Space.lg)
                    if query != nil { filters }
                    SourceNote(source: source)
                    content
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .refreshable { if let query { await store.load(query) } }
            .bcrRootScreen()
        }
        .onChange(of: source) { newSource in
            // Le classement général n'existe que pour la cote BCR.
            if !newSource.disciplines.contains(discipline) { discipline = .ms }
        }
        .onChange(of: discipline) { _ in
            // Les provinces et catégories dépendent de la liste choisie.
            province = nil
            age = nil
        }
        .task(id: query) {
            guard let query else { return }
            await store.load(query)
        }
    }

    /// Pastilles Canada / provinces et catégories d'âge. N'apparaissent que si la liste en a.
    @ViewBuilder
    private var filters: some View {
        if let filters = store.filters, !filters.provinces.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: Brand.Space.sm) {
                    BCRPill(title: "rankings.scope.canada", active: province == nil) { province = nil }
                    ForEach(filters.provinces, id: \.self) { item in
                        BCRPill(label: Text(verbatim: item.province), active: province == item.province) {
                            province = item.province
                        }
                    }
                }
                .padding(.horizontal, Brand.Space.lg)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Brand.Space.lg)
        }
        if let filters = store.filters, !filters.ages.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: Brand.Space.sm) {
                    BCRPill(title: "rankings.age.all", active: age == nil) { age = nil }
                    ForEach(filters.ages, id: \.self) { item in
                        BCRPill(label: Text(verbatim: item.age), active: age == item.age) { age = item.age }
                    }
                }
                .padding(.horizontal, Brand.Space.lg)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Brand.Space.lg)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch (source, query) {
        case (.canada, _):
            soon(icon: "flag", message: "rankings.empty.canada")
        case (.bcr, .none):
            soon(icon: "trophy", message: "rankings.empty.overall")
        case (.bcr, .some(let query)):
            list(query)
        }
    }

    @ViewBuilder
    private func list(_ query: RankingsStore.Query) -> some View {
        switch store.phase {
        case .idle, .loading:
            BCRLoading()
        case .failed(let message):
            BCRErrorState(message: message) { Task { await store.load(query) } }
        case .loaded where store.items.isEmpty:
            let rules = store.header?.rules
            VStack(spacing: Brand.Space.md) {
                BCREmptyState(icon: "trophy", title: "rankings.none.title",
                              message: "rankings.none.message \(rules?.minMatches ?? 15) \(rules?.inactiveAfterMonths ?? 12)")
                findPlayer
            }
        case .loaded:
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                if let asOf = store.header?.asOf {
                    Text("rankings.asof \(BCRFormat.mediumDay(asOf))")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
                let podium = store.items.prefix(3)
                if podium.count == 3, podium.map(\.rank) == [1, 2, 3] {
                    RankingPodium(entries: Array(podium))
                }
                LazyVStack(spacing: 0) {
                    ForEach(podium.count == 3 && podium.map(\.rank) == [1, 2, 3]
                            ? Array(store.items.dropFirst(3)) : store.items) { item in
                        NavigationLink(value: Route.player(id: item.idBcr)) {
                            RankingRow(item: item)
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(Brand.hairline)
                    }
                    if store.canLoadMore {
                        BCRLoadMore(loading: store.loadingMore) { Task { await store.loadMore() } }
                    }
                }
            }
        }
    }

    private func soon(icon: String, message: LocalizedStringKey) -> some View {
        VStack(spacing: Brand.Space.md) {
            BCREmptyState(icon: icon, title: "rankings.empty.title", message: message)
            findPlayer
        }
    }

    private var findPlayer: some View {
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

/// Podium des trois premiers. Avatars génériques, chaque marche mène à la fiche.
struct RankingPodium: View {
    let entries: [RankingItem]

    var body: some View {
        HStack(alignment: .bottom, spacing: Brand.Space.sm) {
            if entries.count > 1 { step(entries[1], height: 92) }
            if let first = entries.first { step(first, height: 124) }
            if entries.count > 2 { step(entries[2], height: 72) }
        }
    }

    private func step(_ entry: RankingItem, height: CGFloat) -> some View {
        NavigationLink(value: Route.player(id: entry.idBcr)) {
            VStack(spacing: Brand.Space.sm) {
                BCRAvatar(size: entry.rank == 1 ? 64 : 52)
                Text(verbatim: BCRFormat.nameParts(entry.name).family)
                    .font(.footnote.weight(.heavy))
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                BCRMovement(movement: entry.movement, rank: entry.rank, previous: entry.previousRank)
                VStack(spacing: 2) {
                    Text(verbatim: "\(entry.rank)").font(Brand.TypeStyle.rank)
                    Text(verbatim: BCRFormat.rating(entry.rating))
                        .font(Brand.TypeStyle.caption.monospacedDigit())
                        .opacity(0.85)
                }
                .frame(maxWidth: .infinity, minHeight: height)
                .background(entry.rank == 1 ? AnyShapeStyle(Brand.heroGradient) : AnyShapeStyle(Brand.pill),
                            in: UnevenTop(radius: 16))
            }
            .foregroundStyle(Brand.white)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

/// Ligne de classement : rang condensé, variation, avatar générique, nom, province et cote.
struct RankingRow: View {
    let item: RankingItem

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            VStack(spacing: 2) {
                Text(verbatim: "\(item.rank)")
                    .font(Brand.TypeStyle.rank)
                    .foregroundStyle(item.rank <= 3 ? Brand.action : Brand.white)
                BCRMovement(movement: item.movement, rank: item.rank, previous: item.previousRank)
            }
            .frame(width: 44)
            BCRAvatar(size: 46)
            VStack(alignment: .leading, spacing: 2) {
                BCRPlayerName(name: item.name)
                Text(verbatim: [item.province, item.matches.map { String(localized: "rankings.matches \($0)") }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
            Spacer(minLength: Brand.Space.sm)
            Text(verbatim: BCRFormat.rating(item.rating))
                .font(.headline.monospacedDigit().weight(.heavy))
        }
        .foregroundStyle(Brand.white)
        .padding(.vertical, Brand.Space.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
// Aperçu Xcode uniquement, avec des noms fictifs clairement identifiés. Jamais affiché dans l'app.
private func example(_ rank: Int, _ name: String, _ rating: Double, _ movement: String) -> RankingItem {
    RankingItem(rank: rank, previousRank: movement == "up" ? rank + 2 : movement == "down" ? rank - 1 : rank,
                movement: movement, idBcr: "BCR-EXEMPLE-\(rank)", name: name, province: "QC",
                rating: rating, uncertainty: 60, matches: 30, lastWeek: nil)
}

#Preview("Classement (fictif)") {
    NavigationStack {
        VStack(spacing: 0) {
            RankingPodium(entries: [
                example(1, "Exemple Premier", 1874, "same"),
                example(2, "Exemple Deuxième", 1802, "up"),
                example(3, "Exemple Troisième", 1765, "new"),
            ])
            RankingRow(item: example(4, "Exemple Quatrième", 1712, "down"))
            RankingRow(item: example(5, "Exemple Cinquième", 1698, "up"))
        }
        .padding()
        .background(Brand.night)
    }
    .preferredColorScheme(.dark)
}
#endif
