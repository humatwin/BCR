import SwiftUI

/// Deux classements : la cote BCR (Glicko-2 propre à BCR, `bcr_rankings_v1`) et le classement
/// officiel de Badminton Canada, repris tel quel (`bcr_national_rankings_v1`).
enum RankingSource: CaseIterable, Hashable {
    case bcr, canada

    var title: LocalizedStringKey {
        switch self {
        case .bcr: "rankings.source.bcr"
        case .canada: "rankings.source.canada"
        }
    }

    /// Icône du menu : le mini logo BCR, ou les colonnes pour l'organisme national.
    @MainActor var menuIcon: Image {
        switch self {
        case .bcr: BrandAssets.miniLogo.map { Image(uiImage: $0).renderingMode(.original) } ?? Image(systemName: "leaf.fill")
        case .canada: Image(systemName: "building.columns")
        }
    }

    /// La cote BCR a un Général messieurs et dames en plus des disciplines.
    var boards: [RankingBoard] {
        switch self {
        case .bcr: [.om, .ow, .ms, .ws, .md, .wd, .xd]
        case .canada: [.ms, .ws, .md, .wd, .xd]
        }
    }
}

extension RankingBoard {
    var short: LocalizedStringKey {
        switch self {
        case .om: "discipline.om.short"
        case .ow: "discipline.ow.short"
        case .ms: "discipline.ms.short"
        case .ws: "discipline.ws.short"
        case .md: "discipline.md.short"
        case .wd: "discipline.wd.short"
        case .xd: "discipline.xd.short"
        }
    }

    /// Libellé complet d'une liste reçue du backend (« MS », « OM »…).
    static func label(_ code: String) -> String {
        switch code {
        case "OM": String(localized: "discipline.om")
        case "OW": String(localized: "discipline.ow")
        case "MS": String(localized: "discipline.ms")
        case "WS": String(localized: "discipline.ws")
        case "MD": String(localized: "discipline.md")
        case "WD": String(localized: "discipline.wd")
        case "XD": String(localized: "discipline.xd")
        default: code
        }
    }
}

/// Provinces et territoires proposés pour filtrer le classement national (le rang reste national).
private let nationalProvinces = ["QC", "ON", "BC", "AB", "MB", "SK", "NS", "NB", "NL", "PE", "YT", "NT", "NU"]

/// Classements : choix de la source, de la liste, puis de la province (et de la catégorie d'âge
/// pour la cote BCR).
struct RankingsView: View {
    @StateObject private var store = RankingsStore()
    @StateObject private var national = NationalRankingsStore()
    @State private var source: RankingSource
    @State private var board: RankingBoard
    @State private var province: String?
    @State private var age: String?

    init() {
        var initial = RankingSource.bcr
        var initialBoard: RankingBoard?
        #if DEBUG
        // Captures de contrôle : `-BCRRankingSource canada` ouvre le classement de Badminton Canada,
        // `-BCRRankingBoard MD` une liste précise.
        if UserDefaults.standard.string(forKey: "BCRRankingSource") == "canada" { initial = .canada }
        initialBoard = UserDefaults.standard.string(forKey: "BCRRankingBoard").flatMap(RankingBoard.init(rawValue:))
        #endif
        _source = State(initialValue: initial)
        let fallback: RankingBoard = initial == .bcr ? .om : .ms
        _board = State(initialValue: initialBoard.flatMap { initial.boards.contains($0) ? $0 : nil } ?? fallback)
    }

    private enum Load: Hashable {
        case bcr(RankingsStore.Query)
        case canada(NationalRankingsStore.Query)
    }

    private var load: Load {
        switch source {
        case .bcr: .bcr(.init(board: board, province: province, age: age))
        case .canada: .canada(.init(board: board, province: province))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.lg) {
                    RankingsTitleMenu(source: $source, detail: detail)
                    BCRPillBar(items: source.boards, selected: $board) { $0.short }
                        .padding(.horizontal, -Brand.Space.lg)
                    filters
                    SourceNote(source: source)
                    switch source {
                    case .bcr: bcrList
                    case .canada: nationalList
                    }
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .refreshable { await run(load) }
            .bcrRootScreen()
        }
        .onChange(of: source) { newSource in
            // Le Général n'existe que pour la cote BCR ; les filtres changent avec la source.
            if !newSource.boards.contains(board) { board = .ms }
            province = nil
            age = nil
        }
        .onChange(of: board) { _ in
            // Les provinces et catégories de la cote BCR dépendent de la liste choisie.
            if source == .bcr {
                province = nil
                age = nil
            }
        }
        .task(id: load) { await run(load) }
    }

    /// Date de la liste affichée, sous le titre : actualisation de la cote ou semaine publiée.
    private var detail: Text? {
        switch source {
        case .bcr: store.header?.asOf.map { Text("rankings.updated \(BCRFormat.mediumDay($0))") }
        case .canada: national.header?.week.map { Text("rankings.national.week \($0)") }
        }
    }

    private func run(_ load: Load) async {
        switch load {
        case .bcr(let query): await store.load(query)
        case .canada(let query): await national.load(query)
        }
    }

    // MARK: Filtres

    @ViewBuilder
    private var filters: some View {
        switch source {
        case .bcr:
            // Seulement les listes non vides (`bcr_ranking_filters_v1`).
            if let filters = store.filters, !filters.provinces.isEmpty {
                ProvinceMenu(codes: filters.provinces.map(\.province), province: $province)
            }
            if let filters = store.filters, !filters.ages.isEmpty {
                pillRow {
                    BCRPill(title: "rankings.age.all", active: age == nil) { age = nil }
                    ForEach(filters.ages, id: \.self) { item in
                        BCRPill(label: Text(verbatim: item.age), active: age == item.age) { age = item.age }
                    }
                }
            }
        case .canada:
            ProvinceMenu(codes: nationalProvinces, province: $province)
        }
    }

    private func pillRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Brand.Space.sm) { content() }
                .padding(.horizontal, Brand.Space.lg)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Brand.Space.lg)
    }

    // MARK: Cote BCR

    @ViewBuilder
    private var bcrList: some View {
        switch store.phase {
        case .idle, .loading:
            BCRLoading()
        case .failed(let message):
            BCRErrorState(message: message) { Task { await run(load) } }
        case .loaded where store.items.isEmpty:
            let rules = store.header?.rules
            VStack(spacing: Brand.Space.md) {
                BCREmptyState(icon: "trophy", title: "rankings.none.title",
                              message: "rankings.none.message \(rules?.minMatches ?? 15) \(rules?.inactiveAfterMonths ?? 12)")
                findPlayer
            }
        case .loaded:
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                let podium = store.items.prefix(3)
                let showPodium = podium.count == 3 && podium.map(\.rank) == [1, 2, 3]
                if showPodium {
                    RankingPodium(entries: Array(podium))
                }
                LazyVStack(spacing: 0) {
                    ForEach(showPodium ? Array(store.items.dropFirst(3)) : store.items) { item in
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

    // MARK: Badminton Canada

    @ViewBuilder
    private var nationalList: some View {
        switch national.phase {
        case .idle, .loading:
            BCRLoading()
        case .failed(let message):
            BCRErrorState(message: message) { Task { await run(load) } }
        case .loaded where national.header?.edition == nil:
            // Aucune édition publiée : la première collecte n'a pas encore eu lieu.
            VStack(spacing: Brand.Space.md) {
                BCREmptyState(icon: "flag", title: "rankings.national.empty.title",
                              message: "rankings.national.empty.message")
                findPlayer
            }
        case .loaded where national.items.isEmpty:
            VStack(spacing: Brand.Space.md) {
                BCREmptyState(icon: "flag", title: "rankings.national.none.title",
                              message: "rankings.national.none.message")
                findPlayer
            }
        case .loaded:
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(national.items.enumerated()), id: \.offset) { _, item in
                        NationalRow(item: item)
                        Divider().overlay(Brand.hairline)
                    }
                    if national.canLoadMore {
                        BCRLoadMore(loading: national.loadingMore) { Task { await national.loadMore() } }
                    }
                }
            }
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

/// Ligne du classement national : rang publié, variation, joueur ou paire (reliés à leur fiche
/// BCR quand le lien est sûr), province, points et nombre de tournois.
struct NationalRow: View {
    let item: NationalRankingsPage.Item

    var body: some View {
        HStack(alignment: .center, spacing: Brand.Space.md) {
            VStack(spacing: 2) {
                Text(verbatim: "\(item.rank)")
                    .font(Brand.TypeStyle.rank)
                    .foregroundStyle(item.rank <= 3 ? Brand.action : Brand.white)
                BCRMovement(movement: item.movement, rank: item.rank, previous: item.previousRank)
            }
            .frame(width: 44)
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                ForEach(Array(item.players.enumerated()), id: \.offset) { _, player in
                    if let id = player.idBcr {
                        NavigationLink(value: Route.player(id: id)) { name(player, linked: true) }
                            .buttonStyle(.plain)
                    } else {
                        name(player, linked: false)
                    }
                }
            }
            Spacer(minLength: Brand.Space.sm)
            VStack(alignment: .trailing, spacing: 2) {
                if let points = item.points {
                    Text("rankings.points \(points.formatted(.number.precision(.fractionLength(0))))")
                        .font(.headline.monospacedDigit().weight(.heavy))
                }
                if let tournaments = item.tournaments {
                    Text("rankings.tournaments \(tournaments)")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
            }
        }
        .foregroundStyle(Brand.white)
        .padding(.vertical, Brand.Space.md)
    }

    private func name(_ player: NationalRankingsPage.Player, linked: Bool) -> some View {
        HStack(spacing: Brand.Space.sm) {
            BCRAvatar(size: 34)
            VStack(alignment: .leading, spacing: 1) {
                BCRPlayerName(name: player.name)
                if let province = player.province {
                    Text(verbatim: province).font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
                }
            }
            if linked {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Brand.soft)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Titre de l'écran avec une flèche : un toucher ouvre le choix du classement (Cote BCR ou
/// Badminton Canada). Sous le titre, la source choisie et sa date.
private struct RankingsTitleMenu: View {
    @Binding var source: RankingSource
    let detail: Text?

    var body: some View {
        Menu {
            Picker(selection: $source) {
                ForEach(RankingSource.allCases, id: \.self) { item in
                    Label { Text(item.title) } icon: { item.menuIcon }.tag(item)
                }
            } label: {
                Text("rankings.choose")
            }
        } label: {
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                HStack(alignment: .center, spacing: Brand.Space.sm) {
                    Text("rankings.title")
                        .font(Brand.TypeStyle.screenDisplay)
                        .textCase(.uppercase)
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.heavy))
                }
                .foregroundStyle(Brand.white)
                HStack(spacing: Brand.Space.xs) {
                    Text(source.title)
                    if let detail {
                        Text(verbatim: "·")
                        detail
                    }
                }
                .font(Brand.TypeStyle.label)
                .foregroundStyle(Brand.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .padding(.top, Brand.Space.xl)
        .padding(.bottom, Brand.Space.xs)
        .accessibilityLabel(Text("rankings.title"))
        .accessibilityValue(Text(source.title))
        .accessibilityHint(Text("rankings.choose"))
    }
}

/// Une seule pastille de portée : « Canada ⌄ » ouvre la liste des provinces (demande du
/// propriétaire, plutôt qu'une rangée de toutes les provinces). Rouge quand une province est choisie.
private struct ProvinceMenu: View {
    let codes: [String]
    @Binding var province: String?

    var body: some View {
        Menu {
            Picker(selection: $province) {
                Text("rankings.scope.canada").tag(String?.none)
                ForEach(sortedCodes, id: \.self) { code in
                    Text(verbatim: name(code)).tag(Optional(code))
                }
            } label: {
                Text("rankings.province.choose")
            }
        } label: {
            HStack(spacing: Brand.Space.sm) {
                current
                Image(systemName: "chevron.down").font(.caption.weight(.heavy))
            }
            .font(Brand.TypeStyle.label)
            .textCase(.uppercase)
            .lineLimit(1)
            .padding(.horizontal, Brand.Space.lg)
            .frame(minHeight: 40)
            .foregroundStyle(Brand.white)
            .background(province == nil ? Color.clear : Brand.action, in: Capsule())
            .overlay(Capsule().strokeBorder(province == nil ? Brand.hairline : Color.clear, lineWidth: 1))
            .contentShape(Capsule())
        }
        .accessibilityLabel(Text("rankings.province.choose"))
        .accessibilityValue(current)
    }

    private var current: Text {
        province.map { Text(verbatim: name($0)) } ?? Text("rankings.scope.canada")
    }

    /// Ordre alphabétique des noms dans la langue de l'app.
    private var sortedCodes: [String] {
        codes.sorted {
            name($0).localizedStandardCompare(name($1)) == .orderedAscending
        }
    }

    /// Nom complet traduit. La clé est construite en `String` : une interpolation dans un
    /// `LocalizedStringKey` chercherait la clé de format « province.%@ », qui n'existe pas.
    private func name(_ code: String) -> String {
        Bundle.main.localizedString(forKey: "province.\(code)", value: code, table: nil)
    }
}

/// Explique d'où vient le classement choisi. La cote BCR n'est pas un classement officiel.
private struct SourceNote: View {
    let source: RankingSource

    var body: some View {
        HStack(alignment: .top, spacing: Brand.Space.md) {
            Group {
                if source == .bcr {
                    BCRMiniLogo(size: 28)
                } else {
                    Image(systemName: "building.columns")
                        .font(.headline)
                        .foregroundStyle(Brand.action)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 32)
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
