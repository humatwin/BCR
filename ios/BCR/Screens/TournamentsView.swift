import SwiftUI

/// Calendrier collecté : recherche et cartes de tournois génériques, sans image.
struct TournamentsView: View {
    @StateObject private var store = EventsStore()
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.lg) {
                    BCRScreenHeader(title: "events.title", subtitle: "events.subtitle")
                    BCRSearchField(hint: "events.search", text: $query)
                    content
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await store.load(query: query) }
            .bcrRootScreen()
        }
        .task(id: query) {
            // Petite pause pour ne pas interroger le serveur à chaque lettre.
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 350_000_000) }
            guard !Task.isCancelled else { return }
            await store.load(query: query)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle, .loading:
            BCRLoading()
        case .failed(let message):
            BCRErrorState(message: message) { Task { await store.load(query: query) } }
        case .loaded where store.items.isEmpty:
            if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                BCREmptyState(icon: "magnifyingglass", title: "events.none.title", message: "events.none.message")
            } else {
                BCREmptyState(icon: "calendar", title: "events.empty.title", message: "events.empty.message")
            }
        case .loaded:
            LazyVStack(spacing: Brand.Space.lg) {
                ForEach(store.items) { event in
                    NavigationLink(value: Route.event(event)) {
                        TournamentCard(event: event)
                    }
                    .buttonStyle(.plain)
                }
                if store.canLoadMore {
                    BCRLoadMore(loading: store.loadingMore) { Task { await store.loadMore() } }
                }
            }
        }
    }
}

/// Carte de tournoi : fond graphique BCR, pastille de dates, disque à la feuille, titre.
struct TournamentCard: View {
    let event: EventSummary
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? Brand.Space.md : Brand.Space.section) {
            BCRChip(text: Text(verbatim: BCRFormat.range(event.startsOn, event.endsOn)))
            HStack(alignment: .center, spacing: Brand.Space.lg) {
                BCREventDisc(size: compact ? 48 : 64)
                VStack(alignment: .leading, spacing: Brand.Space.xs) {
                    Text(verbatim: event.title)
                        .font(compact ? .headline : .title3.weight(.bold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let start = event.startsOn {
                        Text(verbatim: BCRFormat.mediumDay(start))
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .topTrailing) {
                Brand.cardGradient
                CourtPattern()
                    .stroke(Brand.white.opacity(0.06), lineWidth: 1.2)
                    .rotationEffect(.degrees(-24))
                    .scaleEffect(1.4)
                    .offset(x: 60, y: -10)
            }
            .clipShape(RoundedRectangle(cornerRadius: Brand.radius))
        }
        .overlay(RoundedRectangle(cornerRadius: Brand.radius).strokeBorder(Brand.hairline))
        .accessibilityElement(children: .combine)
    }
}

/// Lignes de terrain décoratives pour les cartes sans image.
struct CourtPattern: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = rect.width * 0.5
        let height = rect.height * 1.6
        let box = CGRect(x: rect.maxX - width, y: rect.minY - height * 0.2, width: width, height: height)
        path.addRect(box)
        for fraction in [0.075, 0.925] {
            path.move(to: CGPoint(x: box.minX + box.width * fraction, y: box.minY))
            path.addLine(to: CGPoint(x: box.minX + box.width * fraction, y: box.maxY))
        }
        for fraction in [0.057, 0.352, 0.5, 0.648, 0.943] {
            path.move(to: CGPoint(x: box.minX, y: box.minY + box.height * fraction))
            path.addLine(to: CGPoint(x: box.maxX, y: box.minY + box.height * fraction))
        }
        path.move(to: CGPoint(x: box.midX, y: box.minY))
        path.addLine(to: CGPoint(x: box.midX, y: box.minY + box.height * 0.352))
        path.move(to: CGPoint(x: box.midX, y: box.minY + box.height * 0.648))
        path.addLine(to: CGPoint(x: box.midX, y: box.maxY))
        return path
    }
}

/// Un tournoi : journées, état de la collecte et rencontres de la journée choisie.
struct TournamentDetailView: View {
    @StateObject private var store: EventStore

    init(event: EventSummary) {
        _store = StateObject(wrappedValue: EventStore(event: event))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                header
                switch store.phase {
                case .idle, .loading:
                    BCRLoading()
                case .failed(let message):
                    BCRErrorState(message: message) { Task { await store.load() } }
                case .loaded:
                    if let status = store.status, !status.days.isEmpty {
                        dayPicker(status.days)
                        dayContent
                    } else {
                        BCREmptyState(icon: "calendar.badge.clock", title: "event.nodays.title",
                                      message: "event.nodays.message")
                    }
                }
            }
            .padding(.horizontal, Brand.Space.lg)
            .padding(.bottom, Brand.Space.section)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.load(); await store.loadDay() }
        .bcrPushedScreen("event.screen")
        .task { await store.loadIfNeeded() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            HStack(spacing: Brand.Space.lg) {
                BCREventDisc(size: 56)
                VStack(alignment: .leading, spacing: Brand.Space.xs) {
                    Text(verbatim: store.event.title)
                        .font(.title3.weight(.heavy))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: BCRFormat.range(store.event.startsOn, store.event.endsOn))
                        .font(Brand.TypeStyle.label)
                        .foregroundStyle(Brand.soft)
                }
            }
        }
        .padding(.top, Brand.Space.lg)
    }

    private func dayPicker(_ days: [EventStatus.Day]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Brand.Space.sm) {
                ForEach(days, id: \.day) { day in
                    Button {
                        Task { await store.select(day.day) }
                    } label: {
                        VStack(spacing: 2) {
                            Text(verbatim: BCRFormat.shortDay(day.day)).font(Brand.TypeStyle.label)
                            Text(verbatim: "\(day.counts?.total ?? 0)")
                                .font(Brand.TypeStyle.caption)
                                .opacity(0.75)
                        }
                        .padding(.horizontal, Brand.Space.lg)
                        .frame(minHeight: 52)
                        .foregroundStyle(Brand.white)
                        .background(store.selectedDay == day.day ? Brand.action : Brand.pill,
                                    in: RoundedRectangle(cornerRadius: Brand.controlRadius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(store.selectedDay == day.day ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var dayContent: some View {
        switch store.dayPhase {
        case .idle, .loading:
            BCRLoading()
        case .failed(let message):
            BCRErrorState(message: message) { Task { await store.loadDay() } }
        case .loaded:
            if let day = store.day {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    CollectionLine(collection: day.collection)
                    if day.items.isEmpty {
                        BCREmptyState(icon: "sportscourt", title: "event.nomatches.title",
                                      message: "event.nomatches.message")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(day.items, id: \.match) { item in
                                if item.hasSheet {
                                    NavigationLink(value: Route.match(event: store.event.id, day: day.day, match: item.match)) {
                                        DayMatchRow(item: item, linked: true)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    DayMatchRow(item: item, linked: false)
                                }
                                Divider().overlay(Brand.hairline)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Dernière lecture de la source. Jamais présentée comme du direct.
private struct CollectionLine: View {
    let collection: CollectionState?

    var body: some View {
        if let collection {
            HStack(spacing: Brand.Space.sm) {
                Image(systemName: collection.state == "ok" ? "checkmark.circle" : "exclamationmark.circle")
                    .foregroundStyle(collection.state == "ok" ? Brand.gain : Brand.action)
                    .accessibilityHidden(true)
                Group {
                    switch collection.state {
                    case "ok": Text("collection.ok")
                    case "error": Text("collection.error")
                    case "stopped": Text("collection.stopped")
                    default: Text("collection.notread")
                    }
                }
                if let moment = BCRFormat.moment(collection.checkedAt) {
                    Text(verbatim: "· \(moment)")
                }
            }
            .font(Brand.TypeStyle.caption)
            .foregroundStyle(Brand.soft)
        }
    }
}

/// Ligne d'une rencontre de la journée avec son état.
private struct DayMatchRow: View {
    let item: EventDay.Item
    let linked: Bool

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                Text(verbatim: BCRFormat.discipline(kind: item.kind, gender: item.gender, age: item.age, raw: item.discipline))
                    .font(.headline)
                let details = [item.round, item.slot].compactMap { $0 }.filter { !$0.isEmpty }
                if !details.isEmpty {
                    Text(verbatim: details.joined(separator: " · "))
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
            }
            Spacer(minLength: Brand.Space.sm)
            MatchStatusLabel(status: item.status)
            if linked {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.soft)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Brand.Space.md)
        .contentShape(Rectangle())
    }
}

/// État d'un match tel que publié par le backend (étape 9).
struct MatchStatusLabel: View {
    let status: String

    var body: some View {
        Group {
            switch status {
            case "validated": Text("status.validated")
            case "correction_pending": Text("status.correction")
            case "pending": Text("status.pending")
            case "no_result": Text("status.noresult")
            case "special": Text("status.special")
            default: Text(verbatim: status)
            }
        }
        .font(Brand.TypeStyle.caption)
        .padding(.horizontal, Brand.Space.sm)
        .padding(.vertical, Brand.Space.xs)
        .foregroundStyle(status == "validated" ? Brand.white : Brand.soft)
        .background(status == "validated" ? Brand.maple : Brand.pill, in: Capsule())
    }
}

/// Fiche d'un match validé : deux côtés, manches, vainqueur.
struct MatchView: View {
    @StateObject private var store: MatchStore

    init(event: String, day: String, match: String) {
        _store = StateObject(wrappedValue: MatchStore(event: event, day: day, match: match))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                switch store.phase {
                case .idle, .loading:
                    BCRLoading()
                case .failed(let message):
                    BCRErrorState(message: message) { Task { await store.load() } }
                case .loaded:
                    if let sheet = store.sheet { content(sheet) }
                }
            }
            .padding(.horizontal, Brand.Space.lg)
            .padding(.vertical, Brand.Space.lg)
        }
        .bcrPushedScreen("match.screen")
        .task { await store.loadIfNeeded() }
    }

    @ViewBuilder
    private func content(_ sheet: MatchSheet) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.xs) {
            Text(verbatim: BCRFormat.discipline(kind: sheet.kind, gender: sheet.gender, age: sheet.age, raw: sheet.discipline))
                .font(.title2.weight(.heavy))
            Text(verbatim: [sheet.event.title, BCRFormat.longDay(sheet.day), sheet.round]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
        }
        if sheet.sourceStatus == "correction_pending" {
            Label("status.correction.long", systemImage: "exclamationmark.circle")
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
        }
        SideCard(players: sheet.sides.a, games: (sheet.games ?? []).map { $0.first ?? 0 },
                 won: sheet.winner == "A")
        SideCard(players: sheet.sides.b, games: (sheet.games ?? []).map { $0.count > 1 ? $0[1] : 0 },
                 won: sheet.winner == "B")
    }
}

/// Un côté du match : joueurs (liens vers leur fiche) et points par manche.
private struct SideCard: View {
    let players: [MatchSheet.Player]
    let games: [Int]
    let won: Bool

    var body: some View {
        HStack(alignment: .center, spacing: Brand.Space.md) {
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                ForEach(Array(players.enumerated()), id: \.offset) { _, player in
                    if let id = player.idBcr, let name = player.name, player.hidden != true {
                        NavigationLink(value: Route.player(id: id)) {
                            HStack(spacing: Brand.Space.md) {
                                BCRAvatar(size: 40)
                                BCRPlayerName(name: name)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        HStack(spacing: Brand.Space.md) {
                            BCRAvatar(size: 40)
                            Text("match.hidden").foregroundStyle(Brand.soft)
                        }
                    }
                }
            }
            Spacer(minLength: Brand.Space.sm)
            HStack(spacing: Brand.Space.md) {
                ForEach(Array(games.enumerated()), id: \.offset) { _, points in
                    Text(verbatim: "\(points)")
                        .font(Brand.TypeStyle.bigFigure)
                        .frame(minWidth: 32)
                }
            }
        }
        .padding(Brand.Space.lg)
        .foregroundStyle(Brand.white)
        .background(won ? AnyShapeStyle(Brand.redGradient) : AnyShapeStyle(Brand.raised),
                    in: RoundedRectangle(cornerRadius: Brand.radius))
        .overlay(alignment: .topTrailing) {
            if won {
                Text("match.winner")
                    .font(Brand.TypeStyle.caption)
                    .textCase(.uppercase)
                    .padding(.horizontal, Brand.Space.sm)
                    .padding(.vertical, 2)
                    .background(Brand.white.opacity(0.2), in: Capsule())
                    .padding(Brand.Space.sm)
            }
        }
    }
}
