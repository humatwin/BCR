import SwiftUI

/// Circuits principaux (à gauche, ouverts par défaut) ou tous les tournois, selon `p_scope` de `bcr_find_events_v3`.
/// L'onglet « Autres » a été retiré à la demande du propriétaire (2026-12-20).
enum EventScope: String, CaseIterable, Hashable, Sendable {
    case main, all

    var title: LocalizedStringKey {
        switch self {
        case .all: "events.scope.all"
        case .main: "events.scope.main"
        }
    }
}

/// Calendrier collecté : recherche et cartes de tournois génériques, sans image.
struct TournamentsView: View {
    @StateObject private var store = EventsStore(pageSize: 50)
    @ObservedObject private var lives = LiveDirectory.shared
    @ObservedObject private var favorites = FavoritesStore.shared
    @State private var favoritesOnly = false
    @State private var query = ""
    @State private var scope = EventScope.main
    @State private var path = NavigationPath()
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = EventTiming.montrealToday()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Space.lg) {
                    BCRScreenHeader(title: "events.title")
                    HStack(spacing: Brand.Space.sm) {
                        BCRSearchField(hint: "events.search", text: $query)
                        Button {
                            BCRHaptics.selection()
                            favoritesOnly.toggle()
                        } label: {
                            Image(systemName: favoritesOnly ? "star.fill" : "star")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(favoritesOnly ? Brand.action : Brand.white)
                                .frame(width: Brand.hitSize, height: Brand.hitSize)
                                .background(Brand.pill, in: Circle())
                        }
                        .accessibilityLabel(Text("events.favorites"))
                        .accessibilityAddTraits(favoritesOnly ? .isSelected : [])
                    }
                    if favoritesOnly {
                        savedEvents
                    } else {
                        BCRSegmented(items: EventScope.allCases, selected: $scope) { $0.title }
                        if !lives.liveEvents.isEmpty { liveSection }
                        content
                    }
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.section)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                // Tâche à part : SwiftUI annule l'actualisation quand le chargement remplace la liste.
                await Task {
                    await lives.refresh()
                    if !favoritesOnly { await store.load(query: query, scope: scope) }
                }.value
            }
            .bcrRootScreen()
        }
        #if DEBUG
        .task {
            // `-BCRLiveDemo detail` ouvre la fiche du tournoi de démonstration.
            guard LiveDirectory.demoMode == "detail" else { return }
            await lives.refresh()
            if path.isEmpty, let event = lives.liveEvents.first { path.append(Route.event(event)) }
        }
        #endif
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = EventTiming.montrealToday() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            today = EventTiming.montrealToday()
        }
        .task(id: Reload(query: query, scope: scope, today: today, favoritesOnly: favoritesOnly)) {
            guard !favoritesOnly else { return }
            // Petite pause pour ne pas interroger le serveur à chaque lettre.
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 350_000_000) }
            guard !Task.isCancelled else { return }
            await store.load(query: query, scope: scope)
        }
    }

    /// Recherche et liste choisie : un changement de l'un ou l'autre recharge le calendrier.
    private struct Reload: Hashable {
        let query: String
        let scope: EventScope
        let today: String
        let favoritesOnly: Bool
    }

    private var savedEvents: some View {
        let matches = favorites.events(matching: query)
        return LazyVStack(alignment: .leading, spacing: Brand.Space.sm) {
            BCRSectionHeader(title: "events.favorites")
            if favorites.events.isEmpty {
                BCREmptyState(icon: "star", title: "events.favorites.empty", message: "events.favorites.hint")
            } else if matches.isEmpty {
                BCREmptyState(icon: "magnifyingglass", title: "events.none.title", message: "events.none.message")
            } else {
                cards(matches)
            }
        }
    }

    /// Tournois qui ont un direct en cours, au-dessus du calendrier.
    private var liveSection: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            BCRSectionHeader(title: "live.section")
            cards(lives.liveEvents)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle, .loading:
            BCRSkeletonList(rows: 6, style: .card)
        case .failed(let message):
            BCRErrorState(message: message) { Task { await store.load(query: query, scope: scope) } }
        case .loaded where store.items.isEmpty:
            if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                BCREmptyState(icon: "magnifyingglass", title: "events.none.title", message: "events.none.message")
            } else {
                BCREmptyState(icon: "calendar", title: "events.empty.title", message: "events.empty.message")
            }
        case .loaded:
            let calendar = EventCalendar(store.items, today: today)
            LazyVStack(spacing: Brand.Space.sm) {
                if !calendar.upcoming.isEmpty {
                    BCRSectionHeader(title: "events.next14")
                    cards(calendar.upcoming)
                    if !calendar.remaining.isEmpty {
                        BCRSectionHeader(title: "events.remaining").padding(.top, Brand.Space.md)
                    }
                }
                cards(calendar.remaining)
                if store.canLoadMore {
                    BCRLoadMore(loading: store.loadingMore) { Task { await store.loadMore() } }
                }
            }
        }
    }

    private func cards(_ events: [EventSummary]) -> some View {
        ForEach(events) { event in
            // L'étoile de favori est seulement dans la page du tournoi (demande du 2026-12-21).
            NavigationLink(value: Route.event(event)) {
                TournamentCard(event: event, live: lives.isLive(event.id))
            }
            .buttonStyle(.plain)
        }
    }
}

/// Carte de tournoi : bloc calendrier, titre, état (à venir, en cours, terminé), étiquette
/// « En direct » s'il y a une diffusion. Les dates sont dans le bloc : pas de répétition.
struct TournamentCard: View {
    let event: EventSummary
    var live = false

    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            BCRDateBlock(start: event.startsOn, end: event.endsOn)
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                if live { LiveBadge(compact: true) }
                if let circuit = event.circuit { CircuitLabel(circuit: circuit) }
                Text(verbatim: event.title)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                timingLabel
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(live ? Brand.action.opacity(0.7) : Brand.hairline))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var timingLabel: some View {
        switch EventTiming(start: event.startsOn, end: event.endsOn, today: EventTiming.montrealToday()) {
        case .ongoing:
            HStack(spacing: 6) {
                Circle().fill(Brand.action).frame(width: 6, height: 6).accessibilityHidden(true)
                Text("event.timing.ongoing")
            }
            .font(Brand.TypeStyle.caption.weight(.semibold))
            .foregroundStyle(Brand.white)
        case .upcoming:
            Text("event.timing.upcoming")
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
        case .finished:
            Text("event.timing.finished")
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
        case .unknown:
            Text(verbatim: BCRFormat.range(event.startsOn, event.endsOn))
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
        }
    }
}

/// Étiquette du circuit principal d'un tournoi (ABC, RSEQ universitaire, Canada).
struct CircuitLabel: View {
    let circuit: String

    var body: some View {
        Text(title)
            .font(.caption2.weight(.heavy))
            .textCase(.uppercase)
            .foregroundStyle(Brand.action)
    }

    private var title: LocalizedStringKey {
        switch circuit {
        case "abc": "circuit.abc"
        case "rseq_university": "circuit.rseq_university"
        case "canada": "circuit.canada"
        default: LocalizedStringKey(circuit)
        }
    }
}

/// Le direct éventuel précède le tableau du tournoi ou le palmarès des éditions passées.
struct TournamentDetailView: View {
    @StateObject private var store: EventStore
    @ObservedObject private var lives = LiveDirectory.shared
    @State private var watching: LiveBroadcast?
    @State private var source: WebPage?
    @State private var draw: String?
    @Environment(\.scenePhase) private var scenePhase

    init(event: EventSummary) {
        _store = StateObject(wrappedValue: EventStore(event: event))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                let broadcasts = lives.broadcasts(for: store.event.id)
                if !broadcasts.isEmpty {
                    LiveStage(broadcasts: broadcasts, visible: watching == nil) { watching = $0 }
                        .padding(.top, Brand.Space.md)
                }
                header
                EventPlanButton(event: store.event)
                if let url = store.event.sourceURL(winners: store.winnersOnly) {
                    sourceButton(url)
                }
                switch store.phase {
                case .idle, .loading:
                    BCRLoading()
                case .failed(let message):
                    BCRErrorState(message: message) { Task { await store.load() } }
                case .loaded:
                    if store.winnersOnly {
                        winnerList
                    } else if let status = store.status, !status.days.isEmpty {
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
        .refreshable {
            // Tâche à part : SwiftUI annule l'actualisation quand le chargement remplace la fiche.
            await Task {
                await lives.refresh()
                await store.load()
            }.value
        }
        .bcrPushedScreen("event.screen")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { FavoriteButton(event: store.event) }
        }
        .task { await store.loadIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.loadIfNeeded() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Task { await store.loadIfNeeded() }
        }
        .sheet(item: $source) { BCRWebView(url: $0.url).ignoresSafeArea() }
        .fullScreenCover(item: $watching) { broadcast in
            LiveSpectatorView(broadcasts: lives.broadcasts(for: store.event.id), start: broadcast)
        }
    }

    private func sourceButton(_ url: URL) -> some View {
        Button {
            source = WebPage(url: url)
        } label: {
            HStack(spacing: Brand.Space.md) {
                Image(systemName: store.winnersOnly ? "trophy.fill" : "list.bullet.indent")
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Brand.Space.xs) {
                    Text(store.winnersOnly ? LocalizedStringKey("event.source.winners") : "event.source.draws")
                        .font(.headline)
                    Text(verbatim: "Badminton Canada · Tournament Software")
                        .font(Brand.TypeStyle.caption)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Brand.white)
            .padding(Brand.Space.md)
            .background(Brand.maple, in: RoundedRectangle(cornerRadius: Brand.controlRadius))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var winnerList: some View {
        if store.winners.isEmpty {
            BCREmptyState(icon: "trophy", title: "event.winners.empty", message: "event.winners.hint")
        } else {
            BCRSectionHeader(title: "event.winners")
            LazyVStack(spacing: Brand.Space.sm) {
                ForEach(store.winners) { winner in
                    VStack(alignment: .leading, spacing: Brand.Space.sm) {
                        Label(winner.category, systemImage: "trophy.fill")
                            .font(.headline)
                            .foregroundStyle(Brand.action)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(winner.players) { player in
                            NavigationLink(value: Route.player(id: player.idBcr)) {
                                HStack {
                                    Text(verbatim: player.name).font(Brand.TypeStyle.label)
                                        .bcrPlayerHighlight(player.idBcr)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.footnote).foregroundStyle(Brand.soft).accessibilityHidden(true)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(Brand.Space.md)
                    .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.controlRadius))
                }
            }
            Text("event.winners.hint").font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            HStack(spacing: Brand.Space.lg) {
                BCRDateBlock(start: store.event.startsOn, end: store.event.endsOn)
                VStack(alignment: .leading, spacing: Brand.Space.xs) {
                    Text(verbatim: store.event.title)
                        .font(Brand.TypeStyle.sectionDisplay)
                        .textCase(.uppercase)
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
                        if store.selectedDay != day.day { draw = nil }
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
            BCRErrorState(message: message) { Task { await store.load() } }
        case .loaded:
            if let day = store.day {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    CollectionLine(collection: day.collection)
                    if day.items.isEmpty {
                        BCREmptyState(icon: "sportscourt", title: "event.nomatches.title",
                                      message: "event.nomatches.message")
                    } else {
                        let categories = Set(day.items.compactMap(\.discipline)).filter { !$0.isEmpty }
                            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                        let selected = draw.flatMap { categories.contains($0) ? $0 : nil }
                        if !categories.isEmpty {
                            Picker("event.draw", selection: $draw) {
                                Text("event.draw.all").tag(String?.none)
                                ForEach(categories, id: \.self) { Text(verbatim: $0).tag(Optional($0)) }
                            }
                            .pickerStyle(.menu)
                            .tint(Brand.white)
                            .background(Brand.pill, in: Capsule())
                        }
                        LazyVStack(spacing: 0) {
                            ForEach(day.items.filter { selected == nil || $0.discipline == selected }, id: \.match) { item in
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

/// Seules les lectures incomplètes demandent une explication.
private struct CollectionLine: View {
    let collection: CollectionState?

    var body: some View {
        if let collection, collection.state != "ok" {
            HStack(spacing: Brand.Space.sm) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(Brand.action)
                    .accessibilityHidden(true)
                Group {
                    switch collection.state {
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
                let details = [item.discipline, item.round, item.slot].compactMap { $0 }.filter { !$0.isEmpty }
                if !details.isEmpty {
                    Text(verbatim: details.joined(separator: " · "))
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
            }
            Spacer(minLength: Brand.Space.sm)
            if item.status != "pending" { MatchStatusLabel(status: item.status) }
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
        .task {
            await store.loadIfNeeded()
            if store.sheet != nil { UsageTracker.shared.track(.matches) }
        }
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
        SideCard(players: sheet.sides.a, games: sheet.games ?? [], side: 0, won: sheet.winner == "A")
        SideCard(players: sheet.sides.b, games: sheet.games ?? [], side: 1, won: sheet.winner == "B")
        // Signalement d'erreur par le titulaire d'une fiche (`bcr_match_report_v1`) : exige un compte.
        // Pas encore branché : annoncé en préproduction seulement (règle Apple 2.1).
        if BCRConfig.isStaging {
            BCRSoonGroup(title: "match.mistake") {
                BCRSoonRow(icon: "exclamationmark.bubble", title: "match.report", detail: "match.report.detail")
            }
            .padding(.top, Brand.Space.sm)
        }
    }
}

/// Un côté du match : joueurs (liens vers leur fiche) et points par manche, en rouge dans les
/// manches que ce côté a gagnées. Le gagnant garde le fond sombre (le rouge resterait illisible
/// sur le dégradé) avec un liseré rouge et l'étiquette « Gagnant ».
private struct SideCard: View {
    let players: [MatchSheet.Player]
    /// Manches complètes `[A, B]` ; `side` dit lequel des deux chiffres est à ce côté.
    let games: [[Int]]
    let side: Int
    let won: Bool

    var body: some View {
        HStack(alignment: .center, spacing: Brand.Space.md) {
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                ForEach(Array(players.enumerated()), id: \.offset) { _, player in
                    if let id = player.idBcr, let name = player.name, player.hidden != true {
                        NavigationLink(value: Route.player(id: id)) {
                            HStack(spacing: Brand.Space.md) {
                                BCRAvatar(size: 40, player: id)
                                BCRPlayerName(name: name, id: id)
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
            BCRSideGames(games: games, side: side)
        }
        .padding(Brand.Space.lg)
        .foregroundStyle(Brand.white)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            if won {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Brand.action.opacity(0.8), lineWidth: 1.5)
            }
        }
        .overlay(alignment: .topTrailing) {
            if won {
                Text("match.winner")
                    .font(Brand.TypeStyle.caption)
                    .textCase(.uppercase)
                    .padding(.horizontal, Brand.Space.sm)
                    .padding(.vertical, 2)
                    .background(Brand.action, in: Capsule())
                    .padding(Brand.Space.sm)
            }
        }
    }
}
