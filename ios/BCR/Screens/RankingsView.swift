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
    /// Discipline de la cote d'une liste ; nil pour le Général BCR (moyenne des disciplines).
    var pool: RatingPool? {
        switch self {
        case .ms, .ws: .singles
        case .md, .wd: .doubles
        case .xd: .mixed
        case .om, .ow: nil
        }
    }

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
        case "OM": AppLanguage.string("discipline.om")
        case "OW": AppLanguage.string("discipline.ow")
        case "MS": AppLanguage.string("discipline.ms")
        case "WS": AppLanguage.string("discipline.ws")
        case "MD": AppLanguage.string("discipline.md")
        case "WD": AppLanguage.string("discipline.wd")
        case "XD": AppLanguage.string("discipline.xd")
        default: code
        }
    }
}


/// Classements : choix de la source, de la liste, puis de la province (et de la catégorie d'âge
/// pour la cote BCR).
struct RankingsView: View {
    @StateObject private var store = RankingsStore()
    @ObservedObject private var mine = MyRatingStore.shared
    @StateObject private var national = NationalRankingsStore()
    @State private var source: RankingSource
    @State private var board: RankingBoard
    @State private var province: String?
    @State private var age: String?
    /// Explication de la source sélectionnée.
    @State private var showNote = false

    init(selectedBoard: RankingBoard? = nil) {
        var initial = RankingSource.bcr
        var initialBoard: RankingBoard?
        #if DEBUG
        // Captures de contrôle : `-BCRRankingSource canada` ouvre le classement de Badminton Canada,
        // `-BCRRankingBoard MD` une liste précise.
        if UserDefaults.standard.string(forKey: "BCRRankingSource") == "canada" { initial = .canada }
        initialBoard = UserDefaults.standard.string(forKey: "BCRRankingBoard").flatMap(RankingBoard.init(rawValue:))
        #endif
        if let selectedBoard { initialBoard = selectedBoard }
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
                    Button { showNote = true } label: {
                        Label(source == .bcr ? "rankings.explain" : "rankings.about",
                              systemImage: source == .bcr ? "chart.line.uptrend.xyaxis" : "info.circle")
                            .font(Brand.TypeStyle.label)
                            .foregroundStyle(Brand.white)
                            .padding(.horizontal, Brand.Space.md)
                            .padding(.vertical, Brand.Space.sm)
                            .background(Brand.raised, in: Capsule())
                            .frame(minHeight: Brand.hitSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, -Brand.Space.sm)
                    filters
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
            // Ligne « Toi » épinglée au-dessus de la barre du bas, pour le titulaire classé ici.
            .safeAreaInset(edge: .bottom, spacing: 0) { meBar }
            .bcrRootScreen()
        }
        .onChange(of: load) { BCRHaptics.selection() }
        .onChange(of: source) { _, newSource in
            // Le Général n'existe que pour la cote BCR ; les filtres changent avec la source.
            if !newSource.boards.contains(board) { board = .ms }
            province = nil
            age = nil
        }
        .onChange(of: board) {
            // Les provinces et catégories de la cote BCR dépendent de la liste choisie.
            if source == .bcr {
                province = nil
                age = nil
            }
        }
        .task(id: load) { await run(load) }
    }

    /// Place du titulaire connecté dans la liste affichée (cote BCR seulement), vers sa fiche.
    @ViewBuilder
    private var meBar: some View {
        if source == .bcr, let id = mine.playerID,
           let spot = mine.position?.position(board: board, province: province, age: age) {
            let rating = board.pool.flatMap { mine.profile?.rating(for: $0) }
            NavigationLink(value: Route.player(id: id)) {
                HStack(spacing: Brand.Space.md) {
                    Text("rankings.me")
                        .font(Brand.TypeStyle.eyebrow)
                        .textCase(.uppercase)
                        .foregroundStyle(Brand.action)
                    Text("rank.ordinal \(spot.rank)")
                        .font(Brand.TypeStyle.rank)
                    if let total = spot.of {
                        Text("rank.of \(total)")
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                    }
                    Spacer(minLength: Brand.Space.sm)
                    if let rating {
                        if let division = rating.division {
                            BCRDivisionMark(tier: division.tier, size: 12)
                        }
                        Text(verbatim: BCRFormat.rating(rating.rating))
                            .font(.headline.monospacedDigit().weight(.heavy))
                    }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Brand.soft)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Brand.white)
                .padding(.horizontal, Brand.Space.lg)
                .padding(.vertical, Brand.Space.sm)
                .background(Brand.chrome, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Brand.hairline))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .padding(.horizontal, Brand.Space.lg)
            .padding(.bottom, Brand.Space.sm)
        }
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

    /// Une seule rangée de menus : discipline, province, âge (cote BCR seulement).
    private var filters: some View {
        HStack(spacing: Brand.Space.sm) {
            ScrollView(.horizontal) {
                HStack(spacing: Brand.Space.sm) {
                    BCRMenuPill(label: Text(verbatim: RankingBoard.label(board.rawValue))) {
                        Picker(selection: $board) {
                            ForEach(source.boards, id: \.self) { item in
                                Text(verbatim: RankingBoard.label(item.rawValue)).tag(item)
                            }
                        } label: { Text("rankings.board.choose") }
                    }
                    .accessibilityLabel(Text("rankings.board.choose"))
                    switch source {
                    case .bcr:
                        // Seulement les listes non vides (`bcr_ranking_filters_v1`).
                        if let filters = store.filters, !filters.provinces.isEmpty {
                            ProvinceMenu(codes: filters.provinces.map(\.province), province: $province)
                        }
                        if let filters = store.filters, !filters.ages.isEmpty {
                            BCRMenuPill(label: age.map { Text(verbatim: $0) } ?? Text("rankings.age.short"),
                                        active: age != nil) {
                                Picker(selection: $age) {
                                    Text("rankings.age.all").tag(String?.none)
                                    ForEach(filters.ages, id: \.self) { item in
                                        Text(verbatim: item.age).tag(Optional(item.age))
                                    }
                                } label: { Text("rankings.age.choose") }
                            }
                            .accessibilityLabel(Text("rankings.age.choose"))
                        }
                    case .canada:
                        ProvinceMenu(codes: Province.codes, province: $province)
                    }
                }
                .padding(.horizontal, Brand.Space.lg)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, -Brand.Space.lg)
        .alert(Text(source.title), isPresented: $showNote) {
            Button("ok", role: .cancel) {}
        } message: {
            Text(source == .bcr ? LocalizedStringKey("rankings.note.bcr") : LocalizedStringKey("rankings.note.canada"))
        }
    }

    // MARK: Cote BCR

    @ViewBuilder
    private var bcrList: some View {
        switch store.phase {
        case .idle, .loading:
            BCRSkeletonList(rows: 8)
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
                        // Une paire porte un lien par joueur dans la ligne même.
                        if item.isPair {
                            RankingRow(item: item)
                        } else {
                            NavigationLink(value: Route.player(id: item.idBcr)) {
                                RankingRow(item: item)
                            }
                            .buttonStyle(.plain)
                        }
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
            BCRSkeletonList(rows: 8)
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
            BCRAvatar(size: 34, player: player.idBcr)
            VStack(alignment: .leading, spacing: 1) {
                BCRPlayerName(name: player.name, id: player.idBcr)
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
            VStack(alignment: .center, spacing: Brand.Space.xs) {
                HStack(alignment: .center, spacing: Brand.Space.sm) {
                    // Chevron invisible à gauche : le mot reste au centre exact de l'écran.
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.heavy))
                        .hidden()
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
            .frame(maxWidth: .infinity, alignment: .center)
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
        BCRMenuPill(label: current, active: province != nil) {
            Picker(selection: $province) {
                Text("rankings.scope.canada").tag(String?.none)
                ForEach(sortedCodes, id: \.self) { code in
                    Text(verbatim: name(code)).tag(Optional(code))
                }
            } label: {
                Text("rankings.province.choose")
            }
        }
        .accessibilityLabel(Text("rankings.province.choose"))
    }

    private var current: Text {
        province.map { Text(verbatim: name($0)) } ?? Text("rankings.scope.canada")
    }

    private var sortedCodes: [String] { Province.sorted(codes) }

    private func name(_ code: String) -> String { Province.name(code) }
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

    @ViewBuilder
    private func step(_ entry: RankingItem, height: CGFloat) -> some View {
        if entry.isPair {
            // Paire : deux avatars et deux noms de famille, chacun mène à sa fiche.
            stepContent(entry, height: height)
        } else {
            NavigationLink(value: Route.player(id: entry.idBcr)) {
                stepContent(entry, height: height)
            }
            .buttonStyle(.plain)
        }
    }

    private func stepContent(_ entry: RankingItem, height: CGFloat) -> some View {
        VStack(spacing: Brand.Space.sm) {
            if entry.isPair {
                HStack(spacing: -10) {
                    ForEach(entry.members, id: \.idBcr) { member in
                        BCRAvatar(size: entry.rank == 1 ? 48 : 40, player: member.idBcr)
                    }
                }
                VStack(spacing: 1) {
                    ForEach(entry.members, id: \.idBcr) { member in
                        NavigationLink(value: Route.player(id: member.idBcr)) {
                            familyName(member.name, id: member.idBcr)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                BCRAvatar(size: entry.rank == 1 ? 64 : 52, player: entry.idBcr)
                familyName(entry.name, id: entry.idBcr)
            }
            BCRMovement(movement: entry.movement, rank: entry.rank, previous: entry.previousRank)
            VStack(spacing: 2) {
                Text(verbatim: "\(entry.rank)").font(Brand.TypeStyle.rank)
                HStack(spacing: 3) {
                    if let division = entry.division {
                        BCRDivisionMark(tier: division.tier, size: 9)
                    }
                    Text(verbatim: BCRFormat.rating(entry.rating))
                        .font(Brand.TypeStyle.caption.monospacedDigit())
                        .opacity(0.85)
                }
            }
            .frame(maxWidth: .infinity, minHeight: height)
            .background(entry.rank == 1 ? AnyShapeStyle(Brand.heroGradient) : AnyShapeStyle(Brand.pill),
                        in: UnevenTop(radius: 16))
        }
        .foregroundStyle(Brand.white)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: entry.isPair ? .contain : .combine)
    }

    private func familyName(_ name: String, id: String) -> some View {
        Text(verbatim: BCRFormat.nameParts(name).family)
            .font(.footnote.weight(.heavy))
            .textCase(.uppercase)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .bcrPlayerHighlight(id)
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
            if item.isPair {
                // Paire : un nom par joueur, nom de famille en gras pour les deux, chacun mène à sa fiche.
                VStack(alignment: .leading, spacing: Brand.Space.sm) {
                    ForEach(item.members, id: \.idBcr) { member in
                        NavigationLink(value: Route.player(id: member.idBcr)) {
                            HStack(spacing: Brand.Space.sm) {
                                BCRAvatar(size: 34, player: member.idBcr)
                                BCRPlayerName(name: member.name, id: member.idBcr)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    details
                }
            } else {
                BCRAvatar(size: 46, player: item.idBcr)
                VStack(alignment: .leading, spacing: 2) {
                    BCRPlayerName(name: item.name, id: item.idBcr)
                    details
                }
            }
            Spacer(minLength: Brand.Space.sm)
            HStack(spacing: 5) {
                // Écusson de la division (pas sur le Général, qui n'en a pas).
                if let division = item.division {
                    BCRDivisionMark(tier: division.tier, size: 11)
                }
                Text(verbatim: BCRFormat.rating(item.rating))
                    .font(.headline.monospacedDigit().weight(.heavy))
            }
        }
        .foregroundStyle(Brand.white)
        .padding(.vertical, Brand.Space.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: item.isPair ? .contain : .combine)
    }

    /// Province (commune à la paire, sinon absente) et matchs (joués ensemble pour une paire).
    private var details: some View {
        Text(verbatim: [item.province, item.matches.map { AppLanguage.string("rankings.matches \($0)") }]
            .compactMap { $0 }.joined(separator: " · "))
            .font(Brand.TypeStyle.caption)
            .foregroundStyle(Brand.soft)
    }
}

#if DEBUG
// Aperçu Xcode uniquement, avec des noms fictifs clairement identifiés. Jamais affiché dans l'app.
private func example(_ rank: Int, _ name: String, _ rating: Double, _ movement: String) -> RankingItem {
    RankingItem(rank: rank, previousRank: movement == "up" ? rank + 2 : movement == "down" ? rank - 1 : rank,
                movement: movement, idBcr: "BCR-EXEMPLE-\(rank)", name: name, province: "QC",
                rating: rating, uncertainty: 60, matches: 30, lastWeek: nil, division: nil)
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
