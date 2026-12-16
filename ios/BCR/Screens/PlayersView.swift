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

/// Fiche publique d'un joueur : bandeau rouge, cotes BCR, place au classement, photos,
/// chronologie, puis l'association de la fiche (bientôt, exige un compte).
struct PlayerProfileView: View {
    @StateObject private var store: ProfileStore
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var favorites = FavoritesStore.shared

    init(playerID: String) {
        _store = StateObject(wrappedValue: ProfileStore(playerID: playerID))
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
                    VStack(alignment: .leading, spacing: 0) {
                        ProfileBanner(profile: profile)
                        VStack(alignment: .leading, spacing: Brand.Space.lg) {
                            RatingStrip(profile: profile)
                            if let bio = profile.fields?.bio, !bio.isEmpty {
                                Text(verbatim: bio)
                                    .font(Brand.TypeStyle.body)
                                    .foregroundStyle(Brand.white.opacity(0.85))
                            }
                            BCRSectionHeader(title: "position.title")
                                .padding(.top, Brand.Space.sm)
                            PositionCard(phase: store.positionPhase, position: store.position)
                            BCRSectionHeader(title: "photos.title", badge: "soon")
                                .padding(.top, Brand.Space.sm)
                            PhotosCard(phase: store.photoPhase, count: store.photoCount)
                            BCRSectionHeader(title: "timeline.title")
                                .padding(.top, Brand.Space.sm)
                            timeline
                            // Un joueur connecté sans fiche peut l'associer d'ici.
                            if account.isAthlete, account.ownProfile == nil {
                                NavigationLink(value: Route.claim) { Text("player.claim") }
                                    .buttonStyle(BCRButtonStyle(.secondary))
                                    .padding(.top, Brand.Space.sm)
                            } else if !account.signedIn {
                                // Invité : la connexion passe par l'accueil, en mode Joueur.
                                Button { account.showWelcome() } label: { Text("player.claim") }
                                    .buttonStyle(BCRButtonStyle(.secondary))
                                    .padding(.top, Brand.Space.sm)
                            }
                        }
                        .padding(Brand.Space.lg)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.load() }
        .bcrPushedScreen("player.screen")
        .toolbar {
            // Favoris : réservés aux coachs et aux parents.
            if account.isFollower, let profile = store.profile {
                ToolbarItem(placement: .primaryAction) {
                    let followed = favorites.contains(store.playerID)
                    Button {
                        favorites.toggle(id: store.playerID, name: profile.name)
                    } label: {
                        Image(systemName: followed ? "star.fill" : "star")
                            .foregroundStyle(followed ? Brand.action : Brand.white)
                    }
                    .accessibilityLabel(Text(followed ? LocalizedStringKey("favorites.remove") : LocalizedStringKey("favorites.add")))
                }
            }
        }
        .task {
            await store.loadIfNeeded()
            if store.profile != nil { UsageTracker.shared.track(.profile, player: store.playerID) }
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

private struct ProfileBanner: View {
    let profile: PlayerProfile

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.lg) {
            HStack(alignment: .center, spacing: Brand.Space.lg) {
                BCRAvatar(size: 92, ring: Brand.white)
                VStack(alignment: .leading, spacing: Brand.Space.xs) {
                    BCRPlayerName(name: profile.name, large: true)
                    if let place = place {
                        Text(verbatim: place)
                            .font(Brand.TypeStyle.label)
                            .foregroundStyle(Brand.white.opacity(0.85))
                    }
                }
            }
            if profile.isAmateur {
                Text("player.amateur")
                    .font(Brand.TypeStyle.caption)
                    .textCase(.uppercase)
                    .padding(.horizontal, Brand.Space.sm)
                    .padding(.vertical, Brand.Space.xs)
                    .foregroundStyle(Brand.maple)
                    .background(Brand.white, in: Capsule())
            }
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Brand.heroGradient
                .overlay(alignment: .topTrailing) {
                    BCRCourtMotif(opacity: 0.12, width: 180).offset(x: 70, y: -30)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, Brand.Space.lg)
        .padding(.top, Brand.Space.md)
    }

    /// Club, ville et province déclarés par le titulaire. Aucun lieu deviné.
    private var place: String? {
        let fields = profile.fields
        let parts = [fields?.club, fields?.city, fields?.province].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Trois cotes BCR : simple, double, mixte. Jamais 1500 par défaut.
private struct RatingStrip: View {
    let profile: PlayerProfile

    var body: some View {
        HStack(spacing: Brand.Space.sm) {
            ForEach(RatingPool.allCases, id: \.self) { pool in
                let rating = profile.rating(for: pool)
                VStack(alignment: .leading, spacing: Brand.Space.xs) {
                    Text(verbatim: BCRFormat.pool(pool.rawValue))
                        .font(Brand.TypeStyle.caption)
                        .textCase(.uppercase)
                        .foregroundStyle(Brand.soft)
                    if let rating {
                        Text(verbatim: BCRFormat.rating(rating.rating))
                            .font(Brand.TypeStyle.rank)
                        Text(LocalizedStringKey(rating.isProvisional ? "rating.provisional" : "rating.established"))
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(rating.isProvisional ? Brand.soft : Brand.gain)
                    } else {
                        Text(verbatim: "—").font(Brand.TypeStyle.rank)
                        Text("rating.none")
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Brand.Space.md)
                .background(Brand.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .top) {
                    // Filet rouge : la discipline a une cote établie.
                    if let rating, !rating.isProvisional {
                        Capsule().fill(Brand.action).frame(height: 3).padding(.horizontal, Brand.Space.md)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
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
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Brand.hairline))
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
                HStack(spacing: Brand.Space.sm) {
                    ForEach(main, id: \.self) { item in place(item) }
                }
                if !ages.isEmpty {
                    HStack(spacing: Brand.Space.sm) {
                        ForEach(ages, id: \.self) { item in place(item) }
                    }
                }
            }
        }
        .padding(.vertical, Brand.Space.md)
        .accessibilityElement(children: .combine)
    }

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
                BCRMovement(movement: item.movement, rank: item.rank, previous: item.previousRank)
            }
            if let total = item.of {
                Text("rank.of \(total)")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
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

/// Photos publiées où le joueur est identifié (`bcr_player_media_v1`). On affiche le nombre ;
/// les images attendent le service photo (aucune image inventée).
private struct PhotosCard: View {
    let phase: LoadPhase
    let count: Int?

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.title3)
                .foregroundStyle(Brand.action)
                .frame(width: 44, height: 44)
                .background(Brand.pill, in: Circle())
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
            .font(Brand.TypeStyle.caption)
            .foregroundStyle(Brand.white.opacity(0.85))
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Brand.Space.md)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Brand.hairline))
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
                    Text(verbatim: BCRFormat.mediumDay(match.day))
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
                Spacer(minLength: Brand.Space.sm)
                Text(verbatim: BCRFormat.games(match.ownGames))
                    .font(Brand.TypeStyle.figures)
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
