import SwiftUI

/// Onglet H2H de la fiche : les adversaires de simple les plus fréquents, avec le bilan du joueur contre
/// chacun, et une recherche par nom pour tous les autres. Toucher un adversaire ouvre le face-à-face.
struct H2HOpponentsList: View {
    @ObservedObject var store: H2HListStore
    @State private var query = ""

    private var searching: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
    }

    var body: some View {
        Group {
            switch store.phase {
            case .idle, .loading:
                BCRSkeletonList(rows: 5)
            case .failed(let message):
                BCRErrorState(message: message) { Task { await store.load() } }
            case .loaded where store.frequent.isEmpty:
                BCREmptyState(icon: "person.2", title: "h2h.empty.title", message: "h2h.empty.message")
            case .loaded:
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    if store.searchable { BCRSearchField(hint: "h2h.search", text: $query) }
                    if searching {
                        searchResults
                    } else {
                        BCRSectionHeader(title: "h2h.frequent")
                        rows(store.frequent)
                        if store.searchable {
                            Text("h2h.total \(store.total)")
                                .font(Brand.TypeStyle.caption)
                                .foregroundStyle(Brand.soft)
                        }
                    }
                }
                .task(id: query) {
                    // Petite pause pour ne pas interroger le serveur à chaque lettre.
                    if searching { try? await Task.sleep(nanoseconds: 300_000_000) }
                    guard !Task.isCancelled else { return }
                    await store.search(query)
                }
            }
        }
        .task { await store.loadIfNeeded() }
    }

    @ViewBuilder
    private var searchResults: some View {
        switch store.searchPhase {
        case .idle, .loading:
            BCRSkeletonList(rows: 3)
        case .failed(let message):
            BCRErrorState(message: message) { Task { await store.search(query) } }
        case .loaded where store.results.isEmpty:
            BCREmptyState(icon: "magnifyingglass", title: "h2h.none.title", message: "h2h.none.message")
        case .loaded:
            rows(store.results)
            if store.nextOffset != nil {
                BCRLoadMore(loading: store.loadingMore) { Task { await store.loadMore() } }
            }
        }
    }

    private func rows(_ opponents: [H2HOpponent]) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(opponents) { opponent in
                NavigationLink(value: Route.headToHead(player: store.playerID, opponent: opponent.idBcr)) {
                    H2HOpponentRow(opponent: opponent)
                }
                .buttonStyle(.plain)
                Divider().overlay(Brand.hairline)
            }
        }
    }
}

/// Un adversaire : avatar, nom, nombre de matchs, puis le bilan « 9 – 4 » (victoires en rouge).
private struct H2HOpponentRow: View {
    let opponent: H2HOpponent

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            BCRAvatar(size: 44, player: opponent.idBcr)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: opponent.name)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .bcrPlayerHighlight(opponent.idBcr)
                (opponent.matches == 1 ? Text("h2h.matches.one") : Text("h2h.matches \(opponent.matches)"))
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
            Spacer(minLength: Brand.Space.sm)
            (Text(verbatim: "\(opponent.wins)")
                .foregroundColor(opponent.wins > opponent.losses ? Brand.action : Brand.white)
                + Text(verbatim: " – ").foregroundColor(Brand.soft)
                + Text(verbatim: "\(opponent.losses)").foregroundColor(Brand.white))
                .font(Brand.TypeStyle.figures)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Brand.Space.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: opponent.name))
        .accessibilityValue(Text("h2h.record.a11y \(opponent.wins) \(opponent.losses)"))
    }
}

/// Face-à-face entre deux joueurs : victoires de chacun, cote BCR de chacun, % de victoires en
/// carrière, puis tous leurs matchs l'un contre l'autre, chiffres des manches gagnées en rouge.
struct HeadToHeadView: View {
    @StateObject private var store: H2HDetailStore
    /// Matchs affichés : dix d'abord, puis dix de plus à chaque « Voir plus ».
    @State private var shown = 10

    init(player: String, opponent: String) {
        _store = StateObject(wrappedValue: H2HDetailStore(playerID: player, opponentID: opponent))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.section) {
                switch store.phase {
                case .idle, .loading:
                    BCRLoading().padding(.top, 60)
                case .failed(let message):
                    BCRErrorState(message: message) { Task { await store.load() } }
                case .loaded:
                    if let detail = store.detail, let player = store.player, let opponent = store.opponent {
                        content(detail: detail, player: player, opponent: opponent)
                    }
                }
            }
            .padding(.horizontal, Brand.Space.lg)
            .padding(.vertical, Brand.Space.lg)
        }
        .scrollIndicators(.hidden)
        // Tâche à part : SwiftUI annule l'actualisation quand le chargement remplace l'écran.
        .refreshable { await Task { await store.load() }.value }
        .bcrPushedScreen("h2h.screen")
        .task { await store.loadIfNeeded() }
    }

    @ViewBuilder
    private func content(detail: H2HDetail, player: PlayerProfile, opponent: PlayerProfile) -> some View {
        H2HPlayersHeader(player: player, opponent: opponent)

        let pool = detail.mainPool
        VStack(spacing: Brand.Space.lg) {
            H2HStatRow(title: Text("h2h.wins"),
                       left: Double(detail.summary.wins), right: Double(detail.summary.losses),
                       leftText: "\(detail.summary.wins)", rightText: "\(detail.summary.losses)")
            // « Points » : la cote BCR (Elo) de chacun en simple (le H2H ne compte que le simple).
            let leftRating = player.rating(for: pool)?.rating
            let rightRating = opponent.rating(for: pool)?.rating
            H2HStatRow(title: Text("h2h.rating \(BCRFormat.pool(pool.rawValue))"),
                       left: leftRating ?? 0, right: rightRating ?? 0,
                       leftText: leftRating.map(BCRFormat.rating) ?? "—",
                       rightText: rightRating.map(BCRFormat.rating) ?? "—")
        }
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

        H2HShareButton(detail: detail, player: player, opponent: opponent)

        VStack(alignment: .leading, spacing: Brand.Space.md) {
            Text("h2h.career")
                .font(Brand.TypeStyle.sectionDisplay)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            // Carrière : seulement le pourcentage de victoires de chacun.
            let leftRate = detail.career?.winRate
            let rightRate = detail.opponentCareer?.winRate
            H2HStatRow(title: Text("h2h.winrate"),
                       left: Double(leftRate ?? 0), right: Double(rightRate ?? 0),
                       leftText: leftRate.map { "\($0) %" } ?? "—",
                       rightText: rightRate.map { "\($0) %" } ?? "—")
                .padding(Brand.Space.lg)
                .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }

        VStack(alignment: .leading, spacing: Brand.Space.md) {
            Text("h2h.results")
                .font(Brand.TypeStyle.sectionDisplay)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            ForEach(detail.matches.prefix(shown)) { match in
                if let event = match.tournament, let page = match.pageID {
                    NavigationLink(value: Route.match(event: event, day: match.day, match: page)) {
                        H2HMatchCard(match: match)
                    }
                    .buttonStyle(.plain)
                } else {
                    H2HMatchCard(match: match)
                }
            }
            if detail.matches.count > shown {
                BCRLoadMore(loading: false) { shown += 10 }
            }
        }
    }
}

/// Les deux joueurs côte à côte, séparés par « VS ». Chaque nom ouvre sa fiche.
private struct H2HPlayersHeader: View {
    let player: PlayerProfile
    let opponent: PlayerProfile

    var body: some View {
        HStack(alignment: .top, spacing: Brand.Space.sm) {
            side(player, tint: Brand.action)
            Text("h2h.vs")
                .font(Brand.TypeStyle.sectionDisplay)
                .foregroundStyle(Brand.soft)
                .padding(.top, 30)
            side(opponent, tint: Brand.white)
        }
        .frame(maxWidth: .infinity)
    }

    private func side(_ profile: PlayerProfile, tint: Color) -> some View {
        NavigationLink(value: Route.player(id: profile.idBcr)) {
            VStack(spacing: Brand.Space.sm) {
                BCRAvatar(size: 72, ring: tint, player: profile.idBcr)
                let parts = BCRFormat.nameParts(profile.name)
                VStack(spacing: 0) {
                    if !parts.given.isEmpty {
                        Text(verbatim: parts.given).font(.subheadline.weight(.light))
                    }
                    Text(verbatim: parts.family).font(.headline.weight(.heavy))
                }
                .textCase(.uppercase)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .bcrPlayerHighlight(profile.idBcr)
            }
            .foregroundStyle(Brand.white)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: profile.name))
    }
}

/// Une ligne de comparaison : valeur du joueur à gauche, libellé au centre, adversaire à droite,
/// puis deux barres proportionnelles (rouge pour le joueur de la fiche, blanche pour l'adversaire).
struct H2HStatRow: View {
    let title: Text
    let left: Double
    let right: Double
    let leftText: String
    let rightText: String

    var body: some View {
        VStack(spacing: Brand.Space.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: leftText)
                    .font(Brand.TypeStyle.bigFigure)
                Spacer(minLength: Brand.Space.sm)
                title
                    .font(Brand.TypeStyle.caption)
                    .textCase(.uppercase)
                    .foregroundStyle(Brand.soft)
                    .multilineTextAlignment(.center)
                Spacer(minLength: Brand.Space.sm)
                Text(verbatim: rightText)
                    .font(Brand.TypeStyle.bigFigure)
            }
            GeometryReader { proxy in
                let total = left + right
                let share = total > 0 ? left / total : 0.5
                let gap: CGFloat = 6
                HStack(spacing: gap) {
                    Capsule().fill(Brand.action)
                        .frame(width: max(0, (proxy.size.width - gap) * share))
                    Capsule().fill(Brand.white.opacity(0.85))
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .foregroundStyle(Brand.white)
        .accessibilityElement(children: .combine)
    }
}

/// Un match entre les deux : tournoi, date et épreuve, puis un côté par ligne. Le nom du côté
/// gagnant est en gras et les points de chaque manche sont en rouge du côté qui l'a gagnée.
private struct H2HMatchCard: View {
    let match: H2HDetail.Match

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if let title = match.title { Text(verbatim: title) } else { Text("timeline.tournament") }
                }
                .font(.subheadline.weight(.bold))
                .textCase(.uppercase)
                .lineLimit(2)
                Text(verbatim: [BCRFormat.discipline(kind: match.kind, gender: match.gender, age: match.age,
                                                     raw: match.discipline),
                                match.round, match.dayText,
                                match.special == true ? AppLanguage.string("history.forfeit") : nil]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
            .padding(Brand.Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.pill)

            row(players: match.sides.a, side: 0)
            Divider().overlay(Brand.hairline).padding(.horizontal, Brand.Space.lg)
            row(players: match.sides.b, side: 1)
        }
        .foregroundStyle(Brand.white)
        .background(Brand.raised)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Le côté gagnant : celui qui a gagné le plus de manches (le serveur dit aussi `won` pour le joueur).
    private var winnerSide: Int? {
        let flags = GameScore.firstWon(match.games ?? []).compactMap { $0 }
        let first = flags.filter { $0 }.count, second = flags.filter { !$0 }.count
        if first != second { return first > second ? 0 : 1 }
        guard let won = match.won, let side = match.side else { return nil }
        return (side == "A") == won ? 0 : 1
    }

    private func row(players: [MatchSheet.Player], side: Int) -> some View {
        HStack(spacing: Brand.Space.md) {
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                ForEach(Array(players.enumerated()), id: \.offset) { _, player in
                    Group {
                        if let name = player.name, player.hidden != true {
                            Text(verbatim: name).bcrPlayerHighlight(player.idBcr)
                        } else {
                            Text("match.hidden").foregroundStyle(Brand.soft)
                        }
                    }
                    .font(.body.weight(winnerSide == side ? .bold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: Brand.Space.sm)
            BCRSideGames(games: match.games ?? [], side: side, font: Brand.TypeStyle.figures, width: 26)
        }
        .padding(.horizontal, Brand.Space.lg)
        .padding(.vertical, Brand.Space.md)
    }
}
