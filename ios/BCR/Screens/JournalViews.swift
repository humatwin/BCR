import SwiftUI

// Écrans du Journal BCR mensuel : carte de l'accueil (compte à rebours ou nouvelle édition), édition
// complète, archive, badge du profil et « Ton mois en chiffres ». Les textes rédigés par le serveur
// (titres, comptes à rebours, détails des mentions, badges) sont affichés tels quels, en français ou
// en anglais ; le mandarin reçoit l'anglais, comme les annonces.

// MARK: Accueil

/// Carte du Journal sous le carrousel. Rien tant qu'aucune édition n'est programmée ni parue.
struct JournalHomeCard: View {
    let home: JournalHome

    var body: some View {
        switch home.card {
        case .fresh(let latest):
            NavigationLink(value: Route.journal(month: latest.month)) {
                JournalFreshCard(latest: latest)
            }
            .buttonStyle(.plain)
        case .countdown(let next, let latest):
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                JournalCountdownCard(next: next)
                if latest != nil {
                    NavigationLink(value: Route.journalArchive) {
                        HStack(spacing: 4) {
                            Text("journal.archive")
                            Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                        }
                        .font(Brand.TypeStyle.label)
                        .foregroundStyle(Brand.white.opacity(0.8))
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
        case .latest(let latest):
            NavigationLink(value: Route.journal(month: latest.month)) {
                JournalLatestRow(latest: latest)
            }
            .buttonStyle(.plain)
        case .none:
            EmptyView()
        }
    }
}

/// Édition parue depuis moins de 48 h : grande carte rouge « Nouveau ».
private struct JournalFreshCard: View {
    let latest: JournalHome.Latest

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            HStack {
                Text("journal.new")
                    .font(Brand.TypeStyle.eyebrow)
                    .textCase(.uppercase)
                    .padding(.horizontal, Brand.Space.md)
                    .padding(.vertical, 6)
                    .background(Brand.white.opacity(0.18), in: Capsule())
                Spacer()
                Image(systemName: "newspaper.fill").font(.title2).accessibilityHidden(true)
            }
            Spacer(minLength: Brand.Space.sm)
            Text(verbatim: latest.title.text())
                .font(Brand.TypeStyle.sectionDisplay)
                .textCase(.uppercase)
                .fixedSize(horizontal: false, vertical: true)
            if let player = latest.cover?.player {
                Text("journal.cover.player \(player.name)")
                    .font(.callout)
                    .foregroundStyle(Brand.white.opacity(0.85))
            }
            HStack(spacing: 4) {
                Text("journal.read")
                Image(systemName: "chevron.right").accessibilityHidden(true)
            }
            .font(Brand.TypeStyle.label)
            .padding(.top, 2)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.xl)
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .leading)
        .background(Brand.heroGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Brand.white.opacity(0.12)))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
    }
}

/// « Le Journal de novembre paraît dans 3 jours », rédigé par le serveur.
private struct JournalCountdownCard: View {
    let next: JournalHome.Next

    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            ZStack {
                Circle().fill(Brand.maple)
                if let days = next.daysLeft, days > 0 {
                    Text(verbatim: "\(days)")
                        .font(.title2.monospacedDigit().weight(.black))
                } else {
                    Image(systemName: "newspaper.fill").font(.title3)
                }
            }
            .frame(width: 54, height: 54)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                Text("journal.name")
                    .font(Brand.TypeStyle.eyebrow)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Brand.soft)
                Text(verbatim: next.countdown.text())
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.hairline))
        .accessibilityElement(children: .combine)
    }
}

/// Dernière édition parue, plus ancienne que 48 h : une ligne sobre.
private struct JournalLatestRow: View {
    let latest: JournalHome.Latest

    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            Image(systemName: "newspaper")
                .font(.title3)
                .frame(width: 44, height: 44)
                .background(Brand.pill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("journal.name")
                    .font(Brand.TypeStyle.eyebrow)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Brand.soft)
                Text(verbatim: latest.title.text())
                    .font(.headline)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
    }
}

// MARK: Édition

/// Une édition parue : couverture, « Ton mois en chiffres », mentions, moments forts, classements.
struct JournalEditionView: View {
    let month: String
    @State private var phase: JournalPhase<JournalEdition> = .loading
    @ObservedObject private var mine = MyRatingStore.shared
    @State private var reels: [Reel] = []
    @State private var openedReel: Reel?

    var body: some View {
        ScrollView {
            switch phase {
            case .loading:
                BCRLoading().padding(.top, 80)
            case .missing:
                BCREmptyState(icon: "newspaper", title: "journal.missing.title", message: "journal.missing.message")
                    .padding(Brand.Space.lg)
            case .failed(let message):
                BCRErrorState(message: message) { Task { await load() } }
                    .padding(Brand.Space.lg)
            case .loaded(let edition):
                content(edition)
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
        .task {
            if case .loading = phase { await load() }
            JournalHomeStore.shared.markOpened(month)
        }
        .bcrPushedScreen("journal.screen")
        .fullScreenCover(item: $openedReel) { reel in
            ReelsViewer(reels: reels, start: reel.id)
        }
    }

    private func load() async {
        do {
            let edition = try await JournalAPI.edition(month)
            phase = .loaded(edition)
        } catch is CancellationError {
            return
        } catch {
            let failure = BCRError.from(error)
            if JournalAPI.isMissing(failure) { phase = .missing }
            else if case .loaded = phase { return }
            else { phase = .failed(failure.text) }
        }
    }

    /// Ouvre le lecteur plein écran sur les moments forts de l'édition, en commençant par `clip`.
    private func play(_ clip: PublishedHighlight, in edition: JournalEdition) {
        var clips = edition.highlights.compactMap(\.clip)
        if !clips.contains(clip) { clips.insert(clip, at: 0) }
        reels = clips.enumerated().map { Reel(id: $0.offset, highlight: $0.element) }
        openedReel = reels.first { $0.highlight == clip }
    }

    @ViewBuilder
    private func content(_ edition: JournalEdition) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.section) {
            JournalMasthead(edition: edition)
            if let cover = edition.cover, !cover.isEmpty {
                JournalCoverCard(cover: cover, play: { play($0, in: edition) })
            }
            if let player = mine.playerID {
                NavigationLink(value: Route.journalPersonal(month: edition.month, player: player)) {
                    JournalPersonalTeaser()
                }
                .buttonStyle(.plain)
            }
            if !edition.mentions.isEmpty {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    BCRSectionHeader(title: "journal.mentions")
                    ForEach(edition.mentionGroups) { group in
                        JournalMentionCard(group: group)
                    }
                }
            }
            if !edition.highlights.isEmpty {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    BCRSectionHeader(title: "journal.highlights")
                    ScrollView(.horizontal) {
                        HStack(spacing: Brand.Space.md) {
                            ForEach(edition.highlights) { item in
                                if let clip = item.clip {
                                    Button { play(clip, in: edition) } label: { HighlightPoster(item: clip) }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(Text(verbatim: item.caption?.text() ?? clip.title.text))
                                }
                            }
                        }
                        .padding(.horizontal, Brand.Space.lg)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -Brand.Space.lg)
                }
            }
            if !edition.rankings.isEmpty {
                JournalRankingsSection(rankings: edition.rankings)
            }
            NavigationLink(value: Route.journalArchive) {
                HStack(spacing: 4) {
                    Text("journal.archive")
                    Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                }
                .font(Brand.TypeStyle.label)
                .foregroundStyle(Brand.white.opacity(0.8))
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Brand.white)
        .padding(.horizontal, Brand.Space.lg)
        .padding(.top, Brand.Space.lg)
        .padding(.bottom, Brand.Space.section)
    }
}

/// En-tête de l'édition : nom du journal et mois, titre, introduction, nombre de matchs validés.
private struct JournalMasthead: View {
    let edition: JournalEdition

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            Text(verbatim: AppLanguage.string("journal.name") + " · " + edition.monthName.text())
                .font(Brand.TypeStyle.eyebrow)
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Brand.soft)
            Text(verbatim: edition.title.text())
                .font(Brand.TypeStyle.screenDisplay)
                .textCase(.uppercase)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let intro = edition.intro?.text(), !intro.isEmpty {
                Text(verbatim: intro)
                    .font(.body)
                    .foregroundStyle(Brand.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let matches = edition.matches, matches > 0 {
                Text("journal.matches \(matches)")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
        }
    }
}

/// Couverture : joueur (vers sa fiche), moment fort (lecteur plein écran), légende.
private struct JournalCoverCard: View {
    let cover: JournalCover
    let play: (PublishedHighlight) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            Text("journal.cover")
                .font(Brand.TypeStyle.eyebrow)
                .tracking(1.2)
                .textCase(.uppercase)
            HStack(alignment: .bottom, spacing: Brand.Space.lg) {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    if let player = cover.player {
                        NavigationLink(value: Route.player(id: player.idBcr)) {
                            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                                BCRAvatar(size: 72, ring: Brand.white.opacity(0.6), player: player.idBcr)
                                Text(verbatim: player.name)
                                    .font(Brand.TypeStyle.sectionDisplay)
                                    .textCase(.uppercase)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .bcrPlayerHighlight(player.idBcr)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if let caption = cover.caption?.text(), !caption.isEmpty {
                        Text(verbatim: caption)
                            .font(.callout)
                            .foregroundStyle(Brand.white.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if let clip = cover.clip {
                    Button { play(clip) } label: { HighlightPoster(item: clip) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: clip.title.text))
                }
            }
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.heroGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Brand.white.opacity(0.12)))
    }
}

/// Accès à « Ton mois en chiffres » pour le titulaire d'une fiche associée.
private struct JournalPersonalTeaser: View {
    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            Image(systemName: "chart.bar.doc.horizontal")
                .font(.title3)
                .frame(width: 44, height: 44)
                .background(Brand.maple, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("journal.mine").font(.headline)
                Text("journal.mine.body")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
    }
}

/// Mentions d'un même type (« Joueur le plus actif » 1 à 3, « Premières victoires »…).
private struct JournalMentionCard: View {
    let group: JournalMentionGroup

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            Label {
                Text(verbatim: group.title.text())
            } icon: {
                Image(systemName: Self.icon(group.type))
            }
            .font(Brand.TypeStyle.section)
            .accessibilityAddTraits(.isHeader)
            ForEach(group.mentions) { mention in
                if mention.sides != nil {
                    JournalMatchMention(mention: mention)
                } else {
                    JournalPlayerMention(mention: mention, ranked: group.mentions.count > 1)
                }
                if mention.id != group.mentions.last?.id { Divider().overlay(Brand.hairline) }
            }
        }
        .padding(Brand.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
    }

    static func icon(_ type: String) -> String {
        switch type {
        case "most_active": "figure.badminton"
        case "win_streak": "flame.fill"
        case "closest_match": "scalemass.fill"
        case "rating_gain": "chart.line.uptrend.xyaxis"
        case "comeback": "arrow.uturn.backward.circle.fill"
        case "first_win": "star.fill"
        case "first_title", "most_titles": "trophy.fill"
        default: "rosette"
        }
    }
}

/// Mention d'un joueur : rang, nom vers sa fiche, détail du serveur et légende de l'administrateur.
private struct JournalPlayerMention: View {
    let mention: JournalMention
    let ranked: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Brand.Space.md) {
            if ranked, let rank = mention.rank {
                Text(verbatim: "\(rank)")
                    .font(Brand.TypeStyle.rank)
                    .frame(minWidth: 28, alignment: .leading)
                    .accessibilityLabel(Text("journal.rank \(rank)"))
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(mention.players, id: \.idBcr) { player in
                    NavigationLink(value: Route.player(id: player.idBcr)) {
                        Text(verbatim: player.name)
                            .font(.headline)
                            .bcrPlayerHighlight(player.idBcr)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                }
                if let detail = mention.detail?.text(), !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.subheadline)
                        .foregroundStyle(Brand.soft)
                }
                if let caption = mention.caption?.text(), !caption.isEmpty {
                    Text(verbatim: caption)
                        .font(.callout)
                        .foregroundStyle(Brand.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Match le plus serré : les deux côtés, les manches (chiffres du gagnant en rouge) et le tournoi.
private struct JournalMatchMention: View {
    let mention: JournalMention

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            if let sides = mention.sides {
                side(sides.a, won: mention.winner == "A")
                side(sides.b, won: mention.winner == "B")
            }
            if let games = mention.games {
                Text(verbatim: BCRFormat.games(games))
                    .font(.title3.monospacedDigit().weight(.heavy))
            }
            if let match = mention.match {
                NavigationLink(value: Route.match(event: match.event, day: match.day, match: match.match)) {
                    HStack(spacing: 4) {
                        Text(verbatim: [match.eventTitle, match.draw].compactMap { $0 }.joined(separator: " · "))
                            .lineLimit(2)
                        Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                    }
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                }
                .buttonStyle(.plain)
            }
            if let caption = mention.caption?.text(), !caption.isEmpty {
                Text(verbatim: caption)
                    .font(.callout)
                    .foregroundStyle(Brand.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func side(_ players: [JournalPerson], won: Bool) -> some View {
        HStack(spacing: Brand.Space.xs) {
            ForEach(Array(players.enumerated()), id: \.element.idBcr) { index, player in
                if index > 0 { Text(verbatim: "/").foregroundStyle(Brand.soft) }
                NavigationLink(value: Route.player(id: player.idBcr)) {
                    Text(verbatim: player.name)
                        .font(won ? .headline : .body)
                        .bcrPlayerHighlight(player.idBcr)
                }
                .buttonStyle(.plain)
            }
            if won {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Brand.action)
                    .accessibilityLabel(Text("journal.winner"))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// Classements figés à la génération : élite canadienne, puis meneurs par province et par âge (repliés).
private struct JournalRankingsSection: View {
    let rankings: JournalRankings

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            BCRSectionHeader(title: "journal.rankings")
            if !rankings.elite.isEmpty {
                Text("journal.rankings.elite")
                    .font(Brand.TypeStyle.section)
                ForEach(rankings.elite) { list in
                    JournalRankingCard(list: list)
                }
            }
            if !rankings.provinces.isEmpty {
                fold("journal.rankings.provinces", groups: rankings.provinces) { group in
                    group.area.map(Province.name) ?? group.place?.text() ?? ""
                }
            }
            if !rankings.ages.isEmpty {
                fold("journal.rankings.ages", groups: rankings.ages) { $0.age ?? "" }
            }
        }
    }

    private func fold(_ title: LocalizedStringKey, groups: [JournalRankingGroup],
                      name: @escaping (JournalRankingGroup) -> String) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            Text(title).font(Brand.TypeStyle.section).padding(.top, Brand.Space.sm)
            ForEach(groups, id: \.key) { group in
                DisclosureGroup {
                    VStack(spacing: Brand.Space.md) {
                        ForEach(group.lists) { JournalRankingCard(list: $0) }
                    }
                    .padding(.top, Brand.Space.sm)
                } label: {
                    Text(verbatim: name(group)).font(.headline)
                }
                .tint(Brand.white)
                .padding(Brand.Space.md)
                .background(Brand.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: Brand.controlRadius))
            }
        }
    }
}

/// Une liste : discipline et portée, puis les rangs avec leur mouvement et le nom vers la fiche.
private struct JournalRankingCard: View {
    let list: JournalRankingList

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: [list.boardName.text(), list.place?.text()].compactMap { $0 }.filter { !$0.isEmpty }
                    .joined(separator: " "))
                    .font(.headline)
                Spacer(minLength: Brand.Space.sm)
                if let total = list.total {
                    Text("journal.ranked \(total)")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
            }
            ForEach(list.items, id: \.rank) { item in
                row(item)
            }
        }
        .padding(Brand.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
    }

    @ViewBuilder
    private func row(_ item: JournalRankItem) -> some View {
        let label = HStack(spacing: Brand.Space.md) {
            Text(verbatim: "\(item.rank)")
                .font(.body.monospacedDigit().weight(.heavy))
                .frame(minWidth: 26, alignment: .leading)
            Text(verbatim: item.name)
                .lineLimit(2)
                .bcrPlayerHighlight(item.players?.count == 1 ? item.idBcr : nil)
            Spacer(minLength: Brand.Space.sm)
            if let province = item.province {
                Text(verbatim: province).font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
            }
            BCRMovement(movement: item.movement, rank: item.rank, previous: item.previousRank)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        // Une paire n'a pas de fiche commune : la ligne ouvre la fiche seulement pour un joueur seul.
        if let id = item.idBcr, (item.players?.count ?? 1) == 1 {
            NavigationLink(value: Route.player(id: id)) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }
}

// MARK: Archive

/// Toutes les éditions parues, de la plus récente à la plus ancienne.
struct JournalArchiveView: View {
    @State private var phase: JournalPhase<[JournalArchiveItem]> = .loading
    @State private var complete = false
    @State private var loadingMore = false

    var body: some View {
        ScrollView {
            switch phase {
            case .loading:
                BCRLoading().padding(.top, 80)
            case .missing:
                empty
            case .failed(let message):
                BCRErrorState(message: message) { Task { await load() } }
                    .padding(Brand.Space.lg)
            case .loaded(let items):
                if items.isEmpty {
                    empty
                } else {
                    LazyVStack(spacing: Brand.Space.md) {
                        ForEach(items) { item in
                            NavigationLink(value: Route.journal(month: item.month)) {
                                JournalArchiveRow(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                        if !complete {
                            BCRLoadMore(loading: loadingMore) { Task { await loadMore(after: items) } }
                        }
                    }
                    .padding(Brand.Space.lg)
                }
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
        .task { if case .loading = phase { await load() } }
        .bcrPushedScreen("journal.archive.screen")
    }

    private var empty: some View {
        BCREmptyState(icon: "newspaper", title: "journal.empty.title", message: "journal.empty.message")
            .padding(Brand.Space.lg)
    }

    private func load() async {
        do {
            let items = try await JournalAPI.archive(offset: 0)
            complete = items.count < JournalRules.archivePage
            phase = .loaded(items)
        } catch is CancellationError {
            return
        } catch {
            if case .loaded = phase { return }
            phase = .failed(BCRError.from(error).text)
        }
    }

    private func loadMore(after items: [JournalArchiveItem]) async {
        guard !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        guard let more = try? await JournalAPI.archive(offset: items.count) else { return }
        complete = more.count < JournalRules.archivePage
        let known = Set(items.map(\.id))
        phase = .loaded(items + more.filter { !known.contains($0.id) })
    }
}

private struct JournalArchiveRow: View {
    let item: JournalArchiveItem

    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            BCRAvatar(size: 52, player: item.cover?.player?.idBcr)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.monthName.text())
                    .font(Brand.TypeStyle.eyebrow)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Brand.soft)
                Text(verbatim: item.title.text())
                    .font(.headline)
                    .lineLimit(2)
                if let player = item.cover?.player {
                    Text("journal.cover.player \(player.name)")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.lg)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
    }
}

// MARK: Badge du profil

/// « Dans le Journal de novembre 2026 » : un badge permanent par édition où la fiche paraît. Rien
/// sans édition, sans réseau ou pour une fiche masquée.
struct JournalBadges: View {
    let playerID: String
    @State private var items: [JournalAppearance] = []

    var body: some View {
        Group {
            if items.isEmpty {
                // Vue vide mais présente, pour que la lecture parte.
                Color.clear.frame(height: 0)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: Brand.Space.sm) {
                        ForEach(items) { item in
                            NavigationLink(value: Route.journal(month: item.month)) {
                                Label {
                                    Text(verbatim: item.badge.text())
                                } icon: {
                                    Image(systemName: item.cover == true ? "star.circle.fill" : "newspaper.fill")
                                }
                                .font(Brand.TypeStyle.caption.weight(.bold))
                                .foregroundStyle(Brand.white)
                                .padding(.horizontal, Brand.Space.md)
                                .padding(.vertical, Brand.Space.sm)
                                .background(Brand.heroGradient, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(.isLink)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .padding(.top, Brand.Space.md)
            }
        }
        .task(id: playerID) {
            items = (try? await JournalAPI.appearances(playerID)) ?? []
        }
    }
}

// MARK: Ton mois en chiffres

/// Page personnelle d'un mois : matchs, victoires, tournois, manches, cotes et variation, meilleur
/// moment fort, meilleur classement. Ouverte depuis l'édition par le titulaire d'une fiche associée.
struct JournalPersonalView: View {
    let month: String
    let player: String
    @State private var phase: JournalPhase<JournalPersonal> = .loading
    @State private var openedReel: Reel?

    var body: some View {
        ScrollView {
            switch phase {
            case .loading:
                BCRLoading().padding(.top, 80)
            case .missing:
                BCREmptyState(icon: "chart.bar.doc.horizontal", title: "journal.missing.title",
                              message: "journal.missing.message")
                    .padding(Brand.Space.lg)
            case .failed(let message):
                BCRErrorState(message: message) { Task { await load() } }
                    .padding(Brand.Space.lg)
            case .loaded(let personal):
                content(personal)
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
        .task { if case .loading = phase { await load() } }
        .bcrPushedScreen("journal.mine")
        .fullScreenCover(item: $openedReel) { reel in
            if let clip = reel.highlight { ReelsViewer(reels: [Reel(id: 0, highlight: clip)], start: 0) }
        }
    }

    private func load() async {
        do {
            phase = .loaded(try await JournalAPI.personal(month, player: player))
        } catch is CancellationError {
            return
        } catch {
            let failure = BCRError.from(error)
            if JournalAPI.isMissing(failure) { phase = .missing }
            else if case .loaded = phase { return }
            else { phase = .failed(failure.text) }
        }
    }

    @ViewBuilder
    private func content(_ personal: JournalPersonal) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.section) {
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                Text(verbatim: personal.monthName.text())
                    .font(Brand.TypeStyle.eyebrow)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Brand.soft)
                if let name = personal.player?.name {
                    Text(verbatim: name)
                        .font(Brand.TypeStyle.screenDisplay)
                        .textCase(.uppercase)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                Label {
                    Text(personal.inJournal ? "journal.personal.in" : "journal.personal.out")
                } icon: {
                    Image(systemName: personal.inJournal ? "newspaper.fill" : "person.fill")
                }
                .font(.subheadline)
                .foregroundStyle(personal.inJournal ? Brand.white : Brand.soft)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let headline = personal.headline, !headline.label.text().isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: headline.label.text())
                        .font(Brand.TypeStyle.screenDisplay)
                    if let detail = headline.detail?.text(), !detail.isEmpty {
                        Text(verbatim: detail).font(.subheadline).foregroundStyle(Brand.white.opacity(0.85))
                    }
                }
                .foregroundStyle(Brand.white)
                .padding(Brand.Space.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.heroGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .accessibilityElement(children: .combine)
            }

            if let stats = personal.stats, stats.matches > 0 {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Brand.Space.md),
                                    GridItem(.flexible(), spacing: Brand.Space.md)], spacing: Brand.Space.md) {
                    figure("journal.personal.matches", "\(stats.matches)")
                    figure("journal.personal.record", "\(stats.wins)-\(stats.losses)",
                           note: stats.winRate.map { "\($0) %" })
                    figure("journal.personal.tournaments", "\(stats.tournaments)")
                    figure("journal.personal.games", "\(stats.gamesWon)-\(stats.gamesLost)")
                }
            } else {
                BCREmptyState(icon: "calendar", title: "journal.personal.none.title",
                              message: "journal.personal.none.message")
            }

            if !personal.ratings.isEmpty {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    BCRSectionHeader(title: "journal.personal.ratings")
                    ForEach(personal.ratings, id: \.pool) { rating in
                        HStack(alignment: .firstTextBaseline, spacing: Brand.Space.md) {
                            Text(verbatim: BCRFormat.pool(rating.pool)).font(.headline)
                            if rating.provisional == true {
                                Text("rating.provisional").font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
                            }
                            Spacer(minLength: Brand.Space.sm)
                            Text(verbatim: BCRFormat.rating(rating.rating))
                                .font(Brand.TypeStyle.bigFigure)
                            if let change = JournalPersonal.change(rating.change) {
                                Text(verbatim: change)
                                    .font(.subheadline.monospacedDigit().weight(.bold))
                                    .foregroundStyle((rating.change ?? 0) > 0.5 ? Brand.gain
                                                     : (rating.change ?? 0) < -0.5 ? Brand.action : Brand.soft)
                            }
                        }
                        .padding(Brand.Space.lg)
                        .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            if let clip = personal.bestHighlight {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    BCRSectionHeader(title: "journal.personal.best")
                    Button { openedReel = Reel(id: 0, highlight: clip) } label: { HighlightPoster(item: clip) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: clip.title.text))
                }
            }
        }
        .foregroundStyle(Brand.white)
        .padding(.horizontal, Brand.Space.lg)
        .padding(.top, Brand.Space.lg)
        .padding(.bottom, Brand.Space.section)
    }

    private func figure(_ title: LocalizedStringKey, _ value: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.xs) {
            Text(title)
                .font(Brand.TypeStyle.eyebrow)
                .tracking(1.0)
                .textCase(.uppercase)
                .foregroundStyle(Brand.soft)
            HStack(alignment: .firstTextBaseline, spacing: Brand.Space.sm) {
                Text(verbatim: value).font(Brand.TypeStyle.bigFigure)
                if let note { Text(verbatim: note).font(.subheadline).foregroundStyle(Brand.soft) }
            }
        }
        .padding(Brand.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
        .accessibilityElement(children: .combine)
    }
}
