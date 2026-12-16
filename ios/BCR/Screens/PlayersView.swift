import SwiftUI

/// Recherche dans le répertoire public des joueurs (fiches de compétition et amateurs).
struct PlayersView: View {
    @StateObject private var store = PlayersStore()
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                BCRSearchField(hint: "players.search", text: $query)
                    .padding(.top, Brand.Space.md)
                content
            }
            .padding(.horizontal, Brand.Space.lg)
            .padding(.bottom, Brand.Space.section)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .bcrPushedScreen("players.title")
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
            BCREmptyState(icon: "person.2", title: "players.hint.title", message: "players.hint.message")
        case .loading:
            BCRLoading()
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
                        ProfileHeader(profile: profile)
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
        if store.timeline.isEmpty {
            BCREmptyState(icon: "clock.arrow.circlepath", title: "timeline.empty.title",
                          message: "timeline.empty.message")
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(store.timeline.enumerated()), id: \.offset) { _, entry in
                    TimelineRow(entry: entry)
                    Divider().overlay(Brand.hairline)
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

    var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                ProgressView().tint(Brand.white).frame(maxWidth: .infinity, minHeight: 64)
            case .failed:
                Text("position.error")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Brand.Space.md)
            case .loaded:
                if let position, !(position.pools.isEmpty && position.national.isEmpty) {
                    let overall = position.positions.filter { RankingBoard(rawValue: $0.board)?.isOverall == true }
                    VStack(spacing: 0) {
                        if let first = overall.first {
                            PoolLine(title: RankingBoard.label(first.board), state: "ranked", matches: nil,
                                     positions: overall)
                            Divider().overlay(Brand.hairline)
                        }
                        ForEach(Array(position.pools.enumerated()), id: \.offset) { index, pool in
                            if index > 0 { Divider().overlay(Brand.hairline) }
                            PoolLine(title: pool.board.map { RankingBoard.label($0) } ?? BCRFormat.pool(pool.pool),
                                     state: pool.state, matches: pool.matches,
                                     positions: position.positions.filter { $0.board == pool.board })
                        }
                        if !position.national.isEmpty {
                            if !position.pools.isEmpty || !overall.isEmpty { Divider().overlay(Brand.hairline) }
                            NationalLine(entries: position.national)
                        }
                    }
                } else {
                    Text("position.none")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, Brand.Space.md)
                }
            }
        }
        .padding(.horizontal, Brand.Space.md)
        .padding(.vertical, Brand.Space.xs)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Une liste de la cote BCR : rangs au Canada, en province et par âge, ou raison de l'absence.
private struct PoolLine: View {
    let title: String
    /// ranked, provisional, inactive, gender_unknown, no_rating ou pending_refresh.
    let state: String
    let matches: Int?
    let positions: [RankingPosition.Position]

    /// Rang général (Canada ou province), puis catégories d'âge.
    private var main: [RankingPosition.Position] { positions.filter { $0.age == nil } }
    private var ages: [RankingPosition.Position] { positions.filter { $0.age != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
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
            if state == "ranked" {
                // Grille de trois colonnes au plus : six catégories d'âge passent sur deux rangées.
                LazyVGrid(columns: Self.grid, alignment: .leading, spacing: Brand.Space.sm) {
                    ForEach(main, id: \.self) { item in place(item) }
                }
                if !ages.isEmpty {
                    LazyVGrid(columns: Self.grid, alignment: .leading, spacing: Brand.Space.sm) {
                        ForEach(ages, id: \.self) { item in place(item) }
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
        case "provisional": "position.provisional \(max(1, 15 - (matches ?? 0)))"
        case "inactive": "position.inactive"
        case "gender_unknown": "position.gender_unknown"
        case "pending_refresh": "position.pending"
        default: "position.no_rating"
        }
    }

    private func place(_ item: RankingPosition.Position) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: item.age ?? (item.scope == "province" ? (item.area ?? "") : String(localized: "rankings.scope.canada")))
                .font(Brand.TypeStyle.caption)
                .textCase(.uppercase)
                .foregroundStyle(Brand.soft)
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
            HStack(alignment: .firstTextBaseline) {
                Text("rankings.source.canada").font(.headline)
                Spacer(minLength: Brand.Space.sm)
                if let week = entries.first?.week {
                    Text("rankings.national.week \(week)")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
            }
            HStack(spacing: Brand.Space.sm) {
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
                    Text(verbatim: BCRFormat.discipline(kind: match.kind, gender: match.gender,
                                                        age: match.age, raw: match.discipline))
                        .font(.headline)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: BCRFormat.mediumDay(match.day))
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
                Spacer(minLength: Brand.Space.sm)
                Text(verbatim: BCRFormat.games(match.ownGames))
                    .font(Brand.TypeStyle.figures)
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
