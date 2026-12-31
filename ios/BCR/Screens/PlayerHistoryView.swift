import SwiftUI

/// Onglet Matchs de la fiche : une saison à la fois, choisie dans un menu, avec une recherche par
/// adversaire, partenaire ou tournoi. Sans archive sur le serveur, `fallback` (la chronologie) s'affiche.
struct PlayerHistoryView<Fallback: View>: View {
    @ObservedObject private var store: PlayerHistoryStore
    @State private var query = ""
    private let points: [String: [RatingPoint]]
    private let fallback: Fallback

    init(store: PlayerHistoryStore, points: [String: [RatingPoint]], @ViewBuilder fallback: () -> Fallback) {
        _store = ObservedObject(wrappedValue: store)
        self.points = points
        self.fallback = fallback()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            if store.available {
                if !store.seasons.isEmpty {
                    BCRSearchField(hint: "history.search", text: $query)
                    seasonMenu
                }
                content
            } else {
                fallback
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await store.loadIfNeeded() }
    }

    private var seasonMenu: some View {
        BCRMenuPill(label: Text("history.season \(label(store.season))")) {
            ForEach(store.seasons) { item in
                Button {
                    BCRHaptics.selection()
                    Task { await store.load(item.season) }
                } label: {
                    if item.season == store.season {
                        Label(item.label, systemImage: "checkmark")
                    } else {
                        Text(verbatim: item.label)
                    }
                }
            }
        }
    }

    private func label(_ season: Int?) -> String {
        store.seasons.first { $0.season == season }?.label ?? ""
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle, .loading:
            BCRSkeletonList(rows: 5)
        case .failed(let message):
            BCRErrorState(message: message) { Task { await store.load(store.season) } }
        case .loaded where store.matches.isEmpty:
            BCREmptyState(icon: "clock.arrow.circlepath", title: "timeline.empty.title", message: "timeline.empty.message")
        case .loaded:
            let tournaments = PlayerHistory.tournaments(store.matches, query: query, player: store.playerID)
            if tournaments.isEmpty {
                BCREmptyState(icon: "magnifyingglass", title: "history.none.title", message: "history.none.message")
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(tournaments) { item in
                        TournamentGroupView(group: item.group, title: item.title, effects: item.group.effects(points: points),
                                            linked: item.group.id.map(store.linked.contains) ?? false) {
                            ForEach(Array(item.matches.enumerated()), id: \.offset) { _, match in
                                HistoryRow(match: match, player: store.playerID)
                                Divider().overlay(Brand.hairline)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Un match : résultat, adversaires, coéquipier, épreuve et tour, date, puis le score.
private struct HistoryRow: View {
    let match: ArchiveMatch
    let player: String

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            badge
                .font(.headline.weight(.heavy))
                .frame(width: 36, height: 36)
                .foregroundStyle(Brand.white)
                .background(match.counted == true ? Brand.action : Brand.pill, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: match.opponents.map(name).joined(separator: " / "))
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                if let partner = match.partner(of: player) {
                    Text("history.partner \(name(partner))").captionLine()
                }
                Text(verbatim: line(BCRFormat.discipline(kind: match.kind, gender: match.gender, age: match.age,
                                                         raw: match.discipline), match.drawDetail, match.round))
                    .captionLine()
                Text(verbatim: match.dayText).captionLine()
            }
            Spacer(minLength: Brand.Space.sm)
            VStack(alignment: .trailing, spacing: 2) {
                BCRScoreLine(games: match.ownGames,
                             font: match.ownGames.count > 2 ? .footnote.monospacedDigit().weight(.semibold) : Brand.TypeStyle.figures)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if match.special == true { Text("history.forfeit").captionLine() }
            }
            .layoutPriority(1)
        }
        .padding(.vertical, Brand.Space.md)
        .accessibilityElement(children: .combine)
    }

    private var badge: Text {
        guard let won = match.counted else { return Text(verbatim: "–") }
        return Text(LocalizedStringKey(won ? "timeline.win" : "timeline.loss"))
    }

    private func name(_ player: MatchSheet.Player) -> String {
        player.hidden == true ? AppLanguage.string("match.hidden") : player.name ?? AppLanguage.string("match.hidden")
    }

    private func line(_ parts: String?...) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private extension Text {
    func captionLine() -> some View {
        font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
    }
}
