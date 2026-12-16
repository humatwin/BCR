import SwiftUI

/// Recherche dans le répertoire public des joueurs (fiches de compétition et amateurs),
/// en page poussée depuis un classement vide ou Ma fiche.
struct PlayersView: View {
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                BCRSearchField(hint: "players.search", text: $query)
                    .padding(.top, Brand.Space.md)
                PlayerSearchResults(query: query)
            }
            .padding(.horizontal, Brand.Space.lg)
            .padding(.bottom, Brand.Space.section)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .bcrPushedScreen("players.title")
    }
}

/// Résultats de la recherche de joueurs pour un texte saisi ailleurs. Sans texte, `idle`
/// affiche l'invitation à chercher, sauf si `idleHint` est faux (l'écran montre autre chose).
struct PlayerSearchResults: View {
    let query: String
    var idleHint = true
    @StateObject private var store = PlayersStore()

    var body: some View {
        // Le conteneur existe toujours, même vide : la recherche part bien à chaque saisie.
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity)
            .task(id: query) {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                await store.search(query)
                // Signal « recherche » seulement : jamais les termes saisis.
                if store.phase == .loaded { UsageTracker.shared.track(.search) }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle:
            if idleHint {
                BCREmptyState(icon: "person.2", title: "players.hint.title", message: "players.hint.message")
            }
        case .loading:
            BCRSkeletonList(rows: 6)
        case .failed(let message):
            BCRErrorState(message: message) { Task { await store.search(query) } }
        case .loaded where store.items.isEmpty:
            BCREmptyState(icon: "magnifyingglass", title: "players.none.title", message: "players.none.message")
        case .loaded:
            LazyVStack(spacing: 0) {
                ForEach(store.items) { hit in
                    NavigationLink(value: Route.player(id: hit.idBcr)) {
                        PlayerRow(hit: hit)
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

/// Ligne de joueur : avatar générique, nom sur deux poids, type de fiche.
struct PlayerRow: View {
    let hit: ProfileHit

    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            BCRAvatar(size: 56)
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                BCRPlayerName(name: hit.name)
                if hit.isAmateur {
                    Text("player.amateur")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
            }
            Spacer(minLength: Brand.Space.sm)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Brand.Space.md)
        .contentShape(Rectangle())
    }
}

/// Fiche publique d'un joueur, épurée à la manière d'un profil Instagram : avatar et trois cotes
/// BCR en tête, nom, lieu et bio, un bouton d'action, puis trois onglets à icônes
/// (classement, chronologie, photos) qui n'affichent qu'une section à la fois.
struct PlayerProfileView: View {
    @StateObject private var store: ProfileStore
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var favorites = FavoritesStore.shared
    @State private var tab: ProfileTab = .position

    init(playerID: String) {
        _store = StateObject(wrappedValue: ProfileStore(playerID: playerID))
        #if DEBUG
        // Captures de contrôle : `-BCRProfileTab timeline` ou `photos` ouvre cet onglet.
        if let raw = UserDefaults.standard.string(forKey: "BCRProfileTab"), let initial = ProfileTab(rawValue: raw) {
            _tab = State(initialValue: initial)
        }
        #endif
    }

    var body: some View {
        ScrollView {
            switch store.phase {
            case .idle, .loading:
                BCRLoading().padding(.top, 80)
            case .failed(let message):
                BCRErrorState(message: message) { Task { await store.load() } }
                    .padding(Brand.Space.lg)
            case .loaded:
                if let profile = store.profile {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ProfileHeader(profile: profile, season: store.season)
                            .padding(.horizontal, Brand.Space.lg)
                            .padding(.top, Brand.Space.lg)
                        actions(profile)
                            .padding(.horizontal, Brand.Space.lg)
                            .padding(.top, Brand.Space.lg)
                        Section {
                            tabContent
                                .padding(.horizontal, Brand.Space.lg)
                                .padding(.top, Brand.Space.lg)
                                .padding(.bottom, Brand.Space.section)
                        } header: {
                            ProfileTabBar(selected: $tab)
                                .padding(.top, Brand.Space.lg)
                                .background(Brand.night)
                        }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.load() }
        .bcrPushedScreen("player.screen")
        .task {
            await store.loadIfNeeded()
            if store.profile != nil { UsageTracker.shared.track(.profile, player: store.playerID) }
        }
    }

    /// Un seul bouton gris, comme « Suivre » sur Instagram : suivre (coach ou parent) ou
    /// associer la fiche (joueur connecté sans fiche, ou invité). Rien pour les autres.
    @ViewBuilder
    private func actions(_ profile: PlayerProfile) -> some View {
        if account.isFollower {
            let followed = favorites.contains(store.playerID)
            Button {
                favorites.toggle(id: store.playerID, name: profile.name)
            } label: {
                Text(LocalizedStringKey(followed ? "player.following" : "player.follow"))
            }
            .buttonStyle(ProfileActionStyle(prominent: !followed))
            .accessibilityHint(Text(LocalizedStringKey(followed ? "favorites.remove" : "favorites.add")))
        } else if account.isAthlete, account.ownProfile == nil {
            NavigationLink(value: Route.claim) { Text("player.claim.short") }
                .buttonStyle(ProfileActionStyle(prominent: false))
                .accessibilityHint(Text("player.claim"))
        } else if !account.signedIn {
            // Invité : la connexion passe par l'accueil, en mode Joueur.
            Button { account.showWelcome() } label: { Text("player.claim.short") }
                .buttonStyle(ProfileActionStyle(prominent: false))
                .accessibilityHint(Text("player.claim"))
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .position:
            PositionCard(phase: store.positionPhase, position: store.position)
        case .timeline:
            timeline
        case .photos:
            ProfilePhotos(phase: store.photoPhase, count: store.photoCount)
        }
    }

    @ViewBuilder
    private var timeline: some View {
        if !store.timeline.contains(where: { if case .match = $0 { true } else { false } }) && store.nextOffset == nil {
            BCREmptyState(icon: "clock.arrow.circlepath", title: "timeline.empty.title",
                          message: "timeline.empty.message")
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                // Matchs regroupés par tournoi, du plus récent au plus ancien. Les périodes de cote
                // restent dans l'onglet Classement.
                ForEach(TournamentGroup.make(from: store.timeline), id: \.key) { group in
                    TournamentGroupView(group: group, title: group.id.flatMap { store.eventTitles[$0] })
                }
                if store.nextOffset != nil {
                    BCRLoadMore(loading: store.loadingMore) { Task { await store.loadMore() } }
                }
            }
        }
    }
}

/// Les trois onglets de la fiche.
enum ProfileTab: String, CaseIterable, Hashable {
    case position, timeline, photos

    var icon: String {
        switch self {
        case .position: "chart.bar.fill"
        case .timeline: "clock.arrow.circlepath"
        case .photos: "square.grid.3x3"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .position: "position.title"
        case .timeline: "timeline.title"
        case .photos: "photos.title"
        }
    }
}

/// En-tête : avatar à gauche, trois cotes à droite (chiffre gras, libellé fin), puis nom,
/// type de fiche, lieu et bio, alignés à gauche. Aucun bandeau ni dégradé.
private struct ProfileHeader: View {
    let profile: PlayerProfile
    let season: SeasonRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            HStack(alignment: .center, spacing: Brand.Space.xl) {
                BCRAvatar(size: 84)
                HStack(spacing: 0) {
                    ForEach(RatingPool.allCases, id: \.self) { pool in
                        RatingStat(pool: pool, rating: profile.rating(for: pool))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: profile.name)
                    .font(.headline.weight(.bold))
                    .lineLimit(2)
                if profile.isAmateur {
                    Text("player.amateur")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
                if let place {
                    Text(verbatim: place)
                        .font(.subheadline)
                        .foregroundStyle(Brand.soft)
                }
                if let season, let rate = season.winRate {
                    // Bilan simple de l'année, avec le nombre de matchs (jamais un pourcentage seul).
                    (Text(verbatim: "\(rate) %").fontWeight(.bold).foregroundColor(Brand.white)
                        + Text(verbatim: " ")
                        + Text("season.wins \(String(season.year)) \(season.wins) \(season.matches)"))
                        .font(.subheadline)
                        .foregroundStyle(Brand.soft)
                        .padding(.top, 2)
                } else if let season {
                    Text("season.none \(String(season.year))")
                        .font(.subheadline)
                        .foregroundStyle(Brand.soft)
                        .padding(.top, 2)
                }
                if let bio = profile.fields?.bio, !bio.isEmpty {
                    Text(verbatim: bio)
                        .font(.subheadline)
                        .foregroundStyle(Brand.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Brand.Space.xs)
                }
            }
        }
        .foregroundStyle(Brand.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Club, ville et province déclarés par le titulaire. Aucun lieu deviné.
    private var place: String? {
        let fields = profile.fields
        let parts = [fields?.club, fields?.city, fields?.province].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Une cote BCR façon compteur Instagram. Jamais 1500 par défaut : sans cote, un tiret.
/// Une cote provisoire (moins de 15 matchs) est en gris et dite « Provisoire ».
private struct RatingStat: View {
    let pool: RatingPool
    let rating: PlayerRating?

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: rating.map { BCRFormat.rating($0.rating) } ?? "—")
                .font(.title3.monospacedDigit().weight(.bold))
                .foregroundStyle(rating?.isProvisional == false ? Brand.white : Brand.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(verbatim: BCRFormat.pool(pool.rawValue))
                .font(.footnote)
                .foregroundStyle(Brand.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: BCRFormat.pool(pool.rawValue)))
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: Text {
        guard let rating else { return Text("rating.none") }
        return Text(verbatim: BCRFormat.rating(rating.rating) + ", ")
            + Text(LocalizedStringKey(rating.isProvisional ? "rating.provisional" : "rating.established"))
    }
}

/// Bouton d'action de la fiche : pleine largeur, compact, coins arrondis. Rouge pour « Suivre »,
/// gris sinon.
private struct ProfileActionStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 36)
            .foregroundStyle(Brand.white)
            .background(prominent ? Brand.action : Brand.pill,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Rangée d'onglets à icônes, soulignée sous l'onglet actif. Reste épinglée en haut au défilement.
private struct ProfileTabBar: View {
    @Binding var selected: ProfileTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ProfileTab.allCases, id: \.self) { item in
                let active = item == selected
                Button {
                    if selected != item { BCRHaptics.selection() }
                    selected = item
                } label: {
                    Image(systemName: item.icon)
                        .font(.title3)
                        .foregroundStyle(active ? Brand.white : Brand.soft)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(active ? Brand.white : Color.clear)
                                .frame(height: 1.5)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(item.title))
                .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Brand.hairline).frame(height: 0.5)
        }
    }
}

/// Onglet Photos : le nombre de photos publiées où le joueur est identifié
/// (`bcr_player_media_v1`). Les images attendent le service photo : aucune vignette inventée.
private struct ProfilePhotos: View {
    let phase: LoadPhase
    let count: Int?

    var body: some View {
        VStack(spacing: Brand.Space.md) {
            Image(systemName: "camera")
                .font(.title)
                .frame(width: 72, height: 72)
                .overlay(Circle().strokeBorder(Brand.white, lineWidth: 2))
                .accessibilityHidden(true)
            Group {
                switch (phase, count) {
                case (.loaded, .some(0)):
                    Text("photos.none")
                case (.loaded, .some(let count)):
                    let key: LocalizedStringKey = count >= ProfileStore.photoPageSize
                        ? "photos.many \(count)" : "photos.count \(count)"
                    Text(key)
                case (.failed, _):
                    Text("photos.error")
                default:
                    Text("state.loading")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Brand.soft)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Brand.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Brand.Space.section)
        .accessibilityElement(children: .combine)
    }
}

/// Place du joueur dans les listes de la cote BCR, par discipline (`bcr_ranking_position_v1`).
/// Une discipline sans rang explique pourquoi : provisoire, inactive, sexe à vérifier, etc.
private struct PositionCard: View {
    let phase: LoadPhase
    let position: RankingPosition?
    /// Liste affichée, choisie dans le menu (Général, une discipline ou Badminton Canada).
    @State private var selected: String?

    /// Une entrée du menu : identifiant stable et libellé.
    private struct Option: Hashable {
        let id: String
        let title: String
    }

    private var overall: [RankingPosition.Position] {
        position?.positions.filter { RankingBoard(rawValue: $0.board)?.isOverall == true } ?? []
    }

    private var options: [Option] {
        guard let position else { return [] }
        var list: [Option] = []
        if let first = overall.first { list.append(Option(id: "overall", title: RankingBoard.label(first.board))) }
        for (index, pool) in position.pools.enumerated() {
            list.append(Option(id: "pool-\(index)",
                               title: pool.board.map { RankingBoard.label($0) } ?? BCRFormat.pool(pool.pool)))
        }
        if !position.national.isEmpty {
            list.append(Option(id: "national", title: String(localized: "rankings.source.canada")))
        }
        return list
    }

    var body: some View {
        switch phase {
        case .idle, .loading:
            ProgressView().tint(Brand.white).frame(maxWidth: .infinity, minHeight: 64)
        case .failed:
            note("position.error")
        case .loaded:
            let options = options
            if let position, let current = options.first(where: { $0.id == selected }) ?? options.first {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    if options.count > 1 {
                        BCRMenuPill(label: Text(verbatim: current.title)) {
                            Picker(selection: Binding(get: { current.id }, set: { selected = $0 })) {
                                ForEach(options, id: \.id) { option in
                                    Text(verbatim: option.title).tag(option.id)
                                }
                            } label: { Text("rankings.board.choose") }
                        }
                        .accessibilityLabel(Text("rankings.board.choose"))
                    }
                    line(for: current.id, in: position)
                        .padding(.horizontal, Brand.Space.md)
                        .padding(.vertical, Brand.Space.xs)
                        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            } else {
                note("position.none")
            }
        }
    }

    @ViewBuilder
    private func line(for id: String, in position: RankingPosition) -> some View {
        if id == "overall", let first = overall.first {
            PoolLine(title: RankingBoard.label(first.board), state: "ranked", matches: nil, positions: overall,
                     showTitle: false)
        } else if id == "national" {
            NationalLine(entries: position.national)
        } else if id.hasPrefix("pool-"), let index = Int(id.dropFirst(5)), position.pools.indices.contains(index) {
            let pool = position.pools[index]
            PoolLine(title: pool.board.map { RankingBoard.label($0) } ?? BCRFormat.pool(pool.pool),
                     state: pool.state, matches: pool.matches,
                     positions: position.positions.filter { $0.board == pool.board }, showTitle: false)
        }
    }

    private func note(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(Brand.TypeStyle.caption)
            .foregroundStyle(Brand.soft)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Brand.Space.md)
    }
}

/// Une liste de la cote BCR : rangs au Canada, en province et par âge, ou raison de l'absence.
private struct PoolLine: View {
    let title: String
    /// ranked, provisional, inactive, gender_unknown, no_rating ou pending_refresh.
    let state: String
    let matches: Int?
    let positions: [RankingPosition.Position]
    /// Faux quand le menu au-dessus nomme déjà la liste.
    var showTitle = true

    /// Rang général (Canada ou province), puis catégories d'âge.
    private var main: [RankingPosition.Position] { positions.filter { $0.age == nil } }
    private var ages: [RankingPosition.Position] { positions.filter { $0.age != nil } }
    /// Portées des rangs par âge, dans l'ordre reçu (Canada d'abord).
    private var ageScopes: [String] {
        var seen: [String] = []
        for item in ages where !seen.contains(item.scope) { seen.append(item.scope) }
        return seen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            if showTitle {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: title)
                        .font(.headline)
                    Spacer(minLength: Brand.Space.sm)
                    if state != "ranked" {
                        Text(reason)
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                            .multilineTextAlignment(.trailing)
                    }
                }
            } else if state != "ranked" {
                Text(reason)
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
            if state == "ranked" {
                // Grille de trois colonnes au plus : six catégories d'âge passent sur deux rangées.
                LazyVGrid(columns: Self.grid, alignment: .leading, spacing: Brand.Space.sm) {
                    ForEach(main, id: \.self) { item in place(item) }
                }
                // Une rangée par portée (Canada, puis province), quatre cartes au plus par rangée.
                ForEach(ageScopes, id: \.self) { scope in
                    let row = ages.filter { $0.scope == scope }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Brand.Space.sm, alignment: .top),
                                             count: min(max(row.count, 3), 4)),
                              alignment: .leading, spacing: Brand.Space.sm) {
                        ForEach(row, id: \.self) { item in place(item) }
                    }
                }
            }
        }
        .padding(.vertical, Brand.Space.md)
        .accessibilityElement(children: .combine)
    }

    private static let grid = [GridItem(.adaptive(minimum: 96), spacing: Brand.Space.sm, alignment: .top)]

    private var reason: LocalizedStringKey {
        switch state {
        case "provisional":
            max(1, 15 - (matches ?? 0)) == 1 ? "position.provisional.one" : "position.provisional \(max(1, 15 - (matches ?? 0)))"
        case "inactive": "position.inactive"
        case "gender_unknown": "position.gender_unknown"
        case "pending_refresh": "position.pending"
        default: "position.no_rating"
        }
    }

    private func label(_ item: RankingPosition.Position) -> String {
        let scope = item.scope == "province" ? (item.area ?? "") : String(localized: "rankings.scope.canada")
        guard let age = item.age else { return scope }
        let short = item.scope == "province" ? (item.area ?? "") : String(localized: "rankings.scope.canada.short")
        return "\(age) · \(short)"
    }

    private func place(_ item: RankingPosition.Position) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            // Une catégorie d'âge dit aussi sa portée (« U15 · QC », « U15 · CAN »).
            Text(verbatim: label(item))
                .font(Brand.TypeStyle.caption)
                .textCase(.uppercase)
                .foregroundStyle(Brand.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: Brand.Space.xs) {
                Text("rank.ordinal \(item.rank)").font(Brand.TypeStyle.rank)
                    .lineLimit(1)
                    .fixedSize()
                BCRMovement(movement: item.movement, rank: item.rank, previous: item.previousRank)
            }
            if let total = item.of {
                Text("rank.of \(total)")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .lineLimit(1)
            }
        }
        .padding(Brand.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.pill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Rangs du joueur dans l'édition publiée du classement national de Badminton Canada.
private struct NationalLine: View {
    let entries: [RankingPosition.National]

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            if let week = entries.first?.week {
                Text("rankings.national.week \(week)")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Brand.Space.sm, alignment: .top)],
                      alignment: .leading, spacing: Brand.Space.sm) {
                ForEach(entries, id: \.self) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(RankingBoard(rawValue: entry.board)?.short ?? LocalizedStringKey(entry.board))
                            .font(Brand.TypeStyle.caption)
                            .textCase(.uppercase)
                            .foregroundStyle(Brand.soft)
                        HStack(alignment: .firstTextBaseline, spacing: Brand.Space.xs) {
                            Text("rank.ordinal \(entry.rank)").font(Brand.TypeStyle.rank)
                            BCRMovement(movement: entry.movement, rank: entry.rank, previous: entry.previousRank)
                        }
                        if let points = entry.points {
                            Text("rankings.points \(points.formatted(.number.precision(.fractionLength(0))))")
                                .font(Brand.TypeStyle.caption)
                                .foregroundStyle(Brand.soft)
                        }
                    }
                    .padding(Brand.Space.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Brand.pill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .padding(.vertical, Brand.Space.md)
        .accessibilityElement(children: .combine)
    }
}

/// Ligne de chronologie : un match validé ou une période de cote.
private struct TimelineRow: View {
    let entry: TimelineEntry

    var body: some View {
        switch entry {
        case .match(let match):
            HStack(spacing: Brand.Space.md) {
                Text(LocalizedStringKey(match.won == true ? "timeline.win" : "timeline.loss"))
                    .font(.headline.weight(.heavy))
                    .frame(width: 36, height: 36)
                    .foregroundStyle(Brand.white)
                    .background(match.won == true ? Brand.action : Brand.pill, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    // L'âge passe sur la ligne de la date : l'épreuve tient sur une ligne.
                    Text(verbatim: BCRFormat.discipline(kind: match.kind, gender: match.gender,
                                                        age: nil, raw: match.discipline))
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(verbatim: [match.age, BCRFormat.mediumDay(match.day)]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
                Spacer(minLength: Brand.Space.sm)
                // Trois manches : chiffres plus petits pour garder l'épreuve sur une ligne.
                Text(verbatim: BCRFormat.games(match.ownGames))
                    .font(match.ownGames.count > 2 ? .footnote.monospacedDigit().weight(.semibold) : Brand.TypeStyle.figures)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
            .padding(.vertical, Brand.Space.md)
            .accessibilityElement(children: .combine)
        case .rating(let rating):
            HStack(spacing: Brand.Space.md) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .frame(width: 36, height: 36)
                    .foregroundStyle(Brand.action)
                    .background(Brand.pill, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: BCRFormat.pool(rating.pool)).font(.headline)
                    Text(verbatim: BCRFormat.mediumDay(rating.week))
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
                Spacer(minLength: Brand.Space.sm)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: BCRFormat.rating(rating.rating))
                        .font(Brand.TypeStyle.figures)
                    if rating.provisional == true {
                        Text("rating.provisional")
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                    }
                }
            }
            .padding(.vertical, Brand.Space.md)
            .accessibilityElement(children: .combine)
        case .other:
            EmptyView()
        }
    }
}

/// Matchs consécutifs d'un même tournoi dans la chronologie.
struct TournamentGroup {
    /// UUID du tournoi (nil si la source ne le donne pas) et position du premier match.
    let id: String?
    let index: Int
    let matches: [TimelineMatch]

    var key: String { "\(index)-\(id ?? "")" }
    var wins: Int { matches.filter { $0.won == true }.count }
    var losses: Int { matches.filter { $0.won == false }.count }
    var firstDay: String? { matches.map(\.day).min() }
    var lastDay: String? { matches.map(\.day).max() }

    /// Regroupe les matchs qui se suivent avec le même tournoi ; les périodes de cote sont ignorées.
    static func make(from timeline: [TimelineEntry]) -> [TournamentGroup] {
        var groups: [TournamentGroup] = []
        var current: [TimelineMatch] = []
        var currentID: String?
        func close() {
            if !current.isEmpty { groups.append(TournamentGroup(id: currentID, index: groups.count, matches: current)) }
            current = []
        }
        for entry in timeline {
            guard case .match(let match) = entry else { continue }
            if !current.isEmpty && match.tournament != currentID { close() }
            currentID = match.tournament
            current.append(match)
        }
        close()
        return groups
    }
}

/// Un tournoi de la chronologie : nom, dates et bilan, puis ses matchs.
private struct TournamentGroupView: View {
    let group: TournamentGroup
    let title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        if let title { Text(verbatim: title) } else { Text("timeline.tournament") }
                    }
                    .font(.subheadline.weight(.bold))
                    .lineLimit(2)
                    if let first = group.firstDay, let last = group.lastDay {
                        Text(verbatim: BCRFormat.range(first, last))
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                    }
                }
                Spacer(minLength: Brand.Space.sm)
                Text("timeline.record \(group.wins) \(group.losses)")
                    .font(Brand.TypeStyle.caption.monospacedDigit())
                    .foregroundStyle(Brand.soft)
            }
            .padding(.top, Brand.Space.lg)
            .padding(.bottom, Brand.Space.xs)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(group.matches.enumerated()), id: \.offset) { _, match in
                TimelineRow(entry: .match(match))
                Divider().overlay(Brand.hairline)
            }
        }
    }
}
