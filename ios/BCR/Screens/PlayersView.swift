import Charts
import PhotosUI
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
                if query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                    FavoritesSection()
                } else {
                    PlayerSearchResults(query: query, idleHint: false)
                }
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
    var select: ((ProfileHit) -> Void)?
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
                    if let select {
                        Button { select(hit) } label: {
                            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                                PlayerRow(hit: hit)
                                Text(verbatim: hit.idBcr).font(.caption).foregroundStyle(Brand.soft)
                            }.padding(.bottom, Brand.Space.sm)
                        }
                        .buttonStyle(.plain)
                    } else {
                        PlayerLinkRow(hit: hit)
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

/// Ligne de joueur : avatar générique, nom sur deux poids, type de fiche, puis meilleure cote et
/// tournois de l'année. Le serveur classe déjà les mieux cotés et les plus actifs en premier.
struct PlayerRow: View {
    let hit: ProfileHit

    /// « Simple 1 820 · 3 tournois en 12 mois », ou nil sans cote ni tournoi.
    static func detail(_ hit: ProfileHit) -> String? {
        var parts: [String] = []
        if let rating = hit.bestRating {
            let pool = hit.bestPool.map { BCRFormat.pool($0) + " " } ?? ""
            parts.append(pool + BCRFormat.rating(rating))
        }
        if let count = hit.tournaments, count > 0 {
            parts.append(count == 1 ? String(localized: "players.tournaments.one")
                                    : String(localized: "players.tournaments \(count)"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            BCRAvatar(size: 56, player: hit.idBcr)
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                BCRPlayerName(name: hit.name, id: hit.idBcr)
                if hit.isAmateur {
                    Text("player.amateur")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
                if let detail = Self.detail(hit) {
                    Text(verbatim: detail)
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
            }
            Spacer(minLength: Brand.Space.sm)
        }
        .padding(.vertical, Brand.Space.md)
        .contentShape(Rectangle())
    }
}

/// Fiche publique d'un joueur, centrée sur la cote BCR : avatar et trois cotes en tête (une par
/// discipline, avec sa division), nom, lieu et bilan de l'année, puis la division de la discipline
/// choisie et son prochain palier, un bouton d'action, et cinq onglets (photos, progression, matchs,
/// H2H, classement) qui n'affichent qu'une section à la fois. Les photos sont à gauche et ouvertes
/// par défaut. Le bouton de partage est en haut à droite, sur la ligne de la flèche de retour.
struct PlayerProfileView: View {
    @StateObject private var store: ProfileStore
    @ObservedObject private var account = AccountStore.shared
    /// Les photos s'ouvrent d'abord : c'est ce qu'on regarde en premier sur une fiche.
    @State private var tab: ProfileTab = .photos
    /// Discipline choisie en touchant une cote ; par défaut, celle qui a le plus de matchs.
    @State private var chosenPool: RatingPool?

    private let personal: Bool

    init(playerID: String, personal: Bool = false) {
        self.personal = personal
        _store = StateObject(wrappedValue: ProfileStore(playerID: playerID))
        #if DEBUG
        // Captures de contrôle : `-BCRProfileTab timeline`, `h2h`, `position` ou `photos` ouvre cet onglet.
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
                        ProfileHeader(profile: profile, season: store.season,
                                      pool: pool(profile), choose: choose,
                                      editable: account.ownProfile == store.playerID)
                            .padding(.horizontal, Brand.Space.lg)
                            .padding(.top, Brand.Space.lg)
                        DivisionSummary(pool: pool(profile), rating: profile.rating(for: pool(profile)))
                            .padding(.horizontal, Brand.Space.lg)
                            .padding(.top, Brand.Space.lg)
                        claimAction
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
                        // « À propos » en bas de la fiche, visible par tous en faisant défiler.
                        ProfileAboutSection(fields: profile.fields,
                                            editablePlayer: account.ownProfile == store.playerID ? store.playerID : nil)
                            .padding(.horizontal, Brand.Space.lg)
                            .padding(.bottom, Brand.Space.section)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .refreshable {
            if personal { await account.refreshMe() }
            await store.load()
        }
        .bcrPushedScreen(personal ? "tab.me" : "player.screen")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let profile = store.profile, store.phase == .loaded {
                    FavoriteButton(id: profile.idBcr, name: profile.name)
                }
                ProfileShareButton(playerID: store.playerID)
            }
        }
        .task {
            await store.loadIfNeeded()
            if store.profile != nil { UsageTracker.shared.track(.profile, player: store.playerID) }
        }
        .onReceive(NotificationCenter.default.publisher(for: AboutMeStore.saved)) { note in
            // Questionnaire enregistré : la fiche relit ses champs.
            guard note.object as? String == store.playerID else { return }
            Task { await store.load() }
        }
    }

    private func pool(_ profile: PlayerProfile) -> RatingPool {
        chosenPool ?? Self.defaultPool(profile)
    }

    private func choose(_ pool: RatingPool) {
        guard pool != chosenPool else { return }
        BCRHaptics.selection()
        withAnimation(.easeInOut(duration: 0.25)) { chosenPool = pool }
    }

    /// Discipline montrée d'abord : celle qui a le plus de matchs (une division d'abord), simple sinon.
    static func defaultPool(_ profile: PlayerProfile) -> RatingPool {
        let rated = RatingPool.allCases.compactMap { pool in profile.rating(for: pool).map { (pool, $0) } }
        let best = rated.max { left, right in
            let l = (left.1.division != nil ? 1 : 0, left.1.matches ?? 0)
            let r = (right.1.division != nil ? 1 : 0, right.1.matches ?? 0)
            return l < r
        }
        return best?.0 ?? .singles
    }

    @ViewBuilder
    private var claimAction: some View {
        if account.isAthlete, account.ownProfile == nil {
            NavigationLink(value: Route.claim) { Text("player.claim.short") }
                .buttonStyle(ProfileActionStyle())
                .accessibilityHint(Text("player.claim"))
        } else if !account.signedIn {
            // Invité : la connexion passe par l'accueil, en mode Joueur.
            Button { account.showWelcome() } label: { Text("player.claim.short") }
                .buttonStyle(ProfileActionStyle())
                .accessibilityHint(Text("player.claim"))
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .progress:
            if let profile = store.profile {
                let pool = pool(profile)
                ProgressionSection(pool: pool,
                                   rating: profile.rating(for: pool),
                                   points: store.ratingPoints(pool: pool.rawValue),
                                   historyPhase: store.historyPhase,
                                   historyComplete: store.historyComplete,
                                   milestones: Milestone.collapsingRanks(store.milestones.filter { $0.pool == pool.rawValue }),
                                   milestonesPhase: store.milestonesPhase)
                    .task {
                        async let history: Void = store.loadFullHistory()
                        async let milestones: Void = store.loadMilestones()
                        _ = await (history, milestones)
                    }
            }
        case .position:
            PositionCard(phase: store.positionPhase, position: store.position)
        case .timeline:
            timeline
        case .h2h:
            H2HOpponentsList(playerID: store.playerID)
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
                let points = Dictionary(uniqueKeysWithValues: RatingPool.allCases.map {
                    ($0.rawValue, store.ratingPoints(pool: $0.rawValue))
                })
                ForEach(TournamentGroup.make(from: store.timeline), id: \.key) { group in
                    TournamentGroupView(group: group, title: group.id.flatMap { store.eventTitles[$0] },
                                        effects: group.effects(points: points))
                }
                if store.nextOffset != nil {
                    BCRLoadMore(loading: store.loadingMore) { Task { await store.loadMore() } }
                }
            }
        }
    }
}

/// Les cinq onglets de la fiche, chacun avec une icône et un libellé court. L'ordre des cas est
/// celui de la barre : les photos tout à gauche.
enum ProfileTab: String, CaseIterable, Hashable {
    case photos, progress, timeline, h2h, position

    var icon: String {
        switch self {
        case .progress: "chart.line.uptrend.xyaxis"
        case .timeline: "clock.arrow.circlepath"
        case .h2h: "person.2.fill"
        case .position: "chart.bar.fill"
        case .photos: "square.grid.3x3"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .progress: "progress.tab"
        case .timeline: "timeline.tab"
        case .h2h: "h2h.tab"
        case .position: "position.title"
        case .photos: "photos.title"
        }
    }
}

/// En-tête : avatar à gauche, trois cotes à droite (chiffre gras, libellé fin), puis nom,
/// type de fiche, lieu et bio, alignés à gauche. Aucun bandeau ni dégradé.
private struct ProfileHeader: View {
    let profile: PlayerProfile
    let season: SeasonRecord?
    let pool: RatingPool
    let choose: (RatingPool) -> Void
    /// Vrai sur la fiche du compte athlète connecté : toucher l'avatar change la photo de profil.
    var editable = false

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            HStack(alignment: .center, spacing: Brand.Space.xl) {
                if editable {
                    AvatarEditor(player: profile.idBcr)
                } else {
                    BCRAvatar(size: 84, player: profile.idBcr)
                }
                HStack(spacing: 0) {
                    ForEach(RatingPool.allCases, id: \.self) { item in
                        Button { choose(item) } label: {
                            RatingStat(pool: item, rating: profile.rating(for: item), selected: item == pool)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: profile.name)
                    .font(.headline.weight(.bold))
                    .lineLimit(2)
                    .bcrPlayerHighlight(profile.idBcr)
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
                    Text("player.winrate \(rate)")
                        .font(.subheadline.bold())
                        .foregroundStyle(Brand.white)
                        .padding(.top, 2)
                        .accessibilityLabel(Text("season.rate \(rate) \(String(season.year))"))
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

/// Avatar modifiable de sa propre fiche : la photothèque s'ouvre, la photo est recadrée en carré,
/// déposée puis visible par tous. Un menu propose aussi de la retirer.
private struct AvatarEditor: View {
    let player: String
    @ObservedObject private var avatars = AvatarCache.shared
    @State private var item: PhotosPickerItem?
    @State private var picking = false
    @State private var photo: AvatarPhoto?
    @State private var busy = false
    @State private var failure: String?

    var body: some View {
        Menu {
            Button { picking = true } label: { Label("avatar.choose", systemImage: "photo") }
            if avatars.url(for: player) != nil {
                Button(role: .destructive) { Task { await remove() } } label: {
                    Label("avatar.remove", systemImage: "trash")
                }
            }
        } label: {
            BCRAvatar(size: 84, player: player)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: busy ? "hourglass" : "camera.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.white)
                        .frame(width: 26, height: 26)
                        .background(Brand.action, in: Circle())
                        .overlay(Circle().strokeBorder(Brand.night, lineWidth: 2))
                }
                .overlay {
                    if busy { ProgressView().tint(Brand.white) }
                }
        }
        .disabled(busy)
        .accessibilityLabel(Text("avatar.edit"))
        .photosPicker(isPresented: $picking, selection: $item, matching: .images)
        .onChange(of: item) { _, selected in
            guard let selected else { return }
            Task { await loadPhoto(selected) }
        }
        .sheet(item: $photo) { selected in
            AvatarCropView(image: selected.image) { crop in
                photo = nil
                Task { await upload(selected.data, crop: crop) }
            }
        }
        .alert(Text("avatar.error"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("ok", role: .cancel) { failure = nil }
        } message: {
            Text(verbatim: failure ?? "")
        }
    }

    private func loadPhoto(_ selected: PhotosPickerItem) async {
        busy = true
        defer { busy = false; item = nil }
        do {
            guard let data = try await selected.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                throw AvatarUploadError.unreadable
            }
            photo = AvatarPhoto(image: image, data: data)
        } catch {
            failure = String(localized: "avatar.unreadable")
        }
    }

    private func upload(_ data: Data, crop: AvatarCrop) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await AvatarUploader.upload(data, crop: crop, player: player)
            BCRHaptics.selection()
        } catch AvatarUploadError.unreadable {
            failure = String(localized: "avatar.unreadable")
        } catch AvatarUploadError.tooLarge {
            failure = String(localized: "avatar.toolarge")
        } catch {
            failure = BCRError.from(error).text
        }
    }

    private func remove() async {
        busy = true
        defer { busy = false }
        do {
            try await AvatarUploader.remove(player: player)
        } catch {
            failure = BCRError.from(error).text
        }
    }
}

/// Une cote BCR façon compteur Instagram, qu'un toucher choisit. Jamais 1500 par défaut : sans
/// cote, un tiret. Une cote provisoire (moins de 15 matchs) est en gris, sans division ; une cote
/// établie porte l'écusson de sa division devant la discipline. Trait blanc sous la cote choisie.
private struct RatingStat: View {
    let pool: RatingPool
    let rating: PlayerRating?
    let selected: Bool

    var body: some View {
        VStack(spacing: 3) {
            Text(verbatim: rating.map { BCRFormat.rating($0.rating) } ?? "—")
                .font(.title3.monospacedDigit().weight(.bold))
                .foregroundStyle(rating?.isProvisional == false ? Brand.white : Brand.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 3) {
                if let division = rating?.division {
                    BCRDivisionMark(tier: division.tier, size: 9)
                }
                Text(verbatim: BCRFormat.pool(pool.rawValue))
                    .font(.footnote)
                    .foregroundStyle(Brand.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Capsule()
                .fill(selected ? Brand.white : Color.clear)
                .frame(width: 18, height: 2)
        }
        .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: BCRFormat.pool(pool.rawValue)))
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityValue: Text {
        guard let rating else { return Text("rating.none") }
        var value = Text(verbatim: BCRFormat.rating(rating.rating) + ", ")
        if let division = rating.division {
            value = value + Text("division.a11y \(division.name.text())")
        } else {
            value = value + Text(LocalizedStringKey(rating.isProvisional ? "rating.provisional" : "rating.established"))
        }
        return value
    }
}

/// Division de la discipline choisie et prochain palier, sous le nom. Une cote provisoire montre
/// les matchs qui manquent avant la première division. Chiffres du serveur, rien de deviné.
private struct DivisionSummary: View {
    let pool: RatingPool
    let rating: PlayerRating?

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            if let rating, let division = rating.division {
                HStack(alignment: .firstTextBaseline, spacing: Brand.Space.sm) {
                    BCRDivisionLabel(tier: division.tier, name: division.name,
                                     font: .subheadline.weight(.bold))
                    Text(verbatim: BCRFormat.pool(pool.rawValue))
                        .font(.subheadline)
                        .foregroundStyle(Brand.soft)
                    Spacer(minLength: Brand.Space.sm)
                    if let uncertainty = rating.uncertainty {
                        Text(verbatim: "± \(Int(uncertainty.rounded()))")
                            .font(Brand.TypeStyle.caption.monospacedDigit())
                            .foregroundStyle(Brand.soft)
                            .accessibilityLabel(Text("rating.uncertainty \(Int(uncertainty.rounded()))"))
                    }
                }
                BCRProgressBar(value: division.progress, tint: Brand.division(division.next?.tier ?? division.tier))
                Group {
                    if let next = division.next {
                        Text("division.next \(next.name.text()) \(next.pointsToGo)")
                    } else {
                        Text("division.top")
                    }
                }
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
            } else if let rating {
                let missing = max(rating.matchesToDivision ?? (15 - (rating.matches ?? 0)), 0)
                let played = rating.matches ?? 0
                HStack(alignment: .firstTextBaseline, spacing: Brand.Space.sm) {
                    Text("rating.provisional")
                        .font(.subheadline.weight(.bold))
                    Text(verbatim: BCRFormat.pool(pool.rawValue))
                        .font(.subheadline)
                        .foregroundStyle(Brand.soft)
                    Spacer(minLength: 0)
                }
                BCRProgressBar(value: Double(played) / Double(max(played + missing, 1)), tint: Brand.soft)
                Group {
                    if missing == 1 {
                        Text("division.first.one")
                    } else {
                        Text("division.first \(missing)")
                    }
                }
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
            } else {
                Text("division.none \(BCRFormat.pool(pool.rawValue))")
                    .font(.subheadline)
                    .foregroundStyle(Brand.soft)
            }
        }
        .foregroundStyle(Brand.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Onglet Progression : une seule courbe, la cote de la discipline choisie semaine par semaine, avec
/// le seuil du palier actuel et celui du suivant ; puis les jalons de cette discipline.
private struct ProgressionSection: View {
    let pool: RatingPool
    let rating: PlayerRating?
    let points: [RatingPoint]
    let historyPhase: LoadPhase
    let historyComplete: Bool
    let milestones: [Milestone]
    let milestonesPhase: LoadPhase

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.section) {
            curve
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                Text("milestones.title")
                    .font(Brand.TypeStyle.section)
                    .accessibilityAddTraits(.isHeader)
                milestoneList
            }
        }
        .foregroundStyle(Brand.white)
    }

    @ViewBuilder
    private var curve: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            Text("progress.curve \(BCRFormat.pool(pool.rawValue))")
                .font(Brand.TypeStyle.section)
                .accessibilityAddTraits(.isHeader)
            if points.count >= 2 {
                RatingChart(points: points, division: rating?.division)
                let established = points.filter { !$0.provisional }.count >= 2
                Group {
                    switch (historyComplete || historyPhase != .loaded, established) {
                    case (true, true): Text("progress.weekly.established")
                    case (true, false): Text("progress.weekly")
                    case (false, true): Text("progress.partial.established")
                    case (false, false): Text("progress.partial")
                    }
                }
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
            } else if historyPhase == .loading || historyPhase == .idle {
                BCRSkeletonList(rows: 1, style: .card)
            } else if case .failed(let message) = historyPhase {
                Text(verbatim: message)
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            } else {
                Text("progress.empty")
                    .font(.subheadline)
                    .foregroundStyle(Brand.soft)
            }
        }
    }

    @ViewBuilder
    private var milestoneList: some View {
        switch milestonesPhase {
        case .idle, .loading:
            BCRSkeletonList(rows: 2)
        case .failed:
            Text("milestones.error")
                .font(.subheadline)
                .foregroundStyle(Brand.soft)
        case .loaded where milestones.isEmpty:
            Text("milestones.empty")
                .font(.subheadline)
                .foregroundStyle(Brand.soft)
        case .loaded:
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(milestones, id: \.id) { milestone in
                    MilestoneRow(milestone: milestone)
                    Divider().overlay(Brand.hairline)
                }
            }
        }
    }
}

/// Courbe de la cote : ligne blanche à partir de la cote établie, seuil du palier actuel en trait
/// plein discret, seuil du suivant en pointillé de sa couleur, record marqué d'un point. Les
/// libellés sont dans une légende sous la courbe, jamais posés dessus. Pas de dégradé ni d'animation.
private struct RatingChart: View {
    let points: [RatingPoint]
    let division: Division?

    /// Les semaines provisoires partent de 1 500 avec une grande incertitude : on les écarte dès
    /// que deux semaines établies existent, pour ne pas montrer une montée trompeuse.
    private var shown: [RatingPoint] {
        let established = points.filter { !$0.provisional }
        return established.count >= 2 ? established : points
    }

    private var best: RatingPoint? { shown.max { $0.rating < $1.rating } }

    private var domain: ClosedRange<Double> {
        var values = shown.map(\.rating)
        if let floor = division?.minRating { values.append(Double(floor)) }
        if let next = division?.next { values.append(Double(next.minRating)) }
        let low = (values.min() ?? 1400) - 25
        let high = (values.max() ?? 1600) + 25
        return low...high
    }

    /// Trois repères de mois à l'intérieur de la période, loin des bords pour ne jamais être coupés.
    private var ticks: [Date] {
        guard let first = shown.first?.date, let last = shown.last?.date, last > first else { return [] }
        let span = last.timeIntervalSince(first)
        return [0.15, 0.5, 0.85].map { first.addingTimeInterval(span * $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            Chart {
                if let division, let floor = division.minRating {
                    RuleMark(y: .value("threshold", floor))
                        .foregroundStyle(Brand.division(division.tier).opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
                if let next = division?.next {
                    RuleMark(y: .value("threshold", next.minRating))
                        .foregroundStyle(Brand.division(next.tier).opacity(0.8))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                ForEach(shown) { point in
                    LineMark(x: .value("week", point.date), y: .value("rating", point.rating))
                        .foregroundStyle(Brand.white)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.monotone)
                }
                if let best {
                    PointMark(x: .value("week", best.date), y: .value("rating", best.rating))
                        .foregroundStyle(Brand.white)
                        .symbolSize(36)
                }
            }
            .chartYScale(domain: domain)
            // Marge à droite : le dernier point (souvent le record) ne touche pas l'axe des cotes.
            .chartXScale(range: .plotDimension(startPadding: 4, endPadding: 12))
            .chartXAxis {
                AxisMarks(values: ticks) { _ in
                    AxisGridLine().foregroundStyle(Brand.hairline)
                    AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits))
                        .foregroundStyle(Brand.soft)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Brand.hairline)
                    AxisValueLabel().foregroundStyle(Brand.soft)
                }
            }
            .frame(height: 190)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("progress.a11y \(BCRFormat.rating(shown.first?.rating ?? 0)) \(BCRFormat.rating(shown.last?.rating ?? 0))"))

            legend
        }
    }

    /// Légende : seuils et record, chacun avec son trait, son nom et sa valeur.
    private var legend: some View {
        HStack(spacing: Brand.Space.md) {
            if let division, let floor = division.minRating {
                LegendItem(color: Brand.division(division.tier), dashed: false,
                           text: "\(division.name.text()) \(BCRFormat.rating(Double(floor)))")
            }
            if let next = division?.next {
                LegendItem(color: Brand.division(next.tier), dashed: true,
                           text: "\(next.name.text()) \(BCRFormat.rating(Double(next.minRating)))")
            }
            if let best {
                HStack(spacing: 4) {
                    Circle().fill(Brand.white).frame(width: 6, height: 6).accessibilityHidden(true)
                    Text("progress.best \(BCRFormat.rating(best.rating))")
                }
            }
            Spacer(minLength: 0)
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(Brand.soft)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// Élément de légende : un court trait (plein ou pointillé) de la couleur du palier, puis le texte.
private struct LegendItem: View {
    let color: Color
    let dashed: Bool
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1))
                path.addLine(to: CGPoint(x: 14, y: 1))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: dashed ? [3, 2] : []))
            .frame(width: 14, height: 2)
            .accessibilityHidden(true)
            Text(verbatim: text)
        }
    }
}

/// Un jalon : symbole discret, titre du serveur, semaine et valeur.
private struct MilestoneRow: View {
    let milestone: Milestone

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            Image(systemName: milestone.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(milestone.division.map { Brand.division($0.tier) } ?? Brand.white)
                .frame(width: 36, height: 36)
                .background(Brand.pill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: milestone.title.text())
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if let board = milestone.board {
                        // Jalon de rang : la liste visée (Simple messieurs…), pour ne pas le confondre
                        // avec le Général affiché par défaut dans l'onglet Classement.
                        Text(verbatim: RankingBoard.label(board) + " · ")
                            + Text("milestones.week \(BCRFormat.mediumDay(milestone.week))")
                    } else {
                        Text("milestones.week \(BCRFormat.mediumDay(milestone.week))")
                    }
                }
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
            }
            Spacer(minLength: Brand.Space.sm)
            if let rating = milestone.rating {
                Text(verbatim: BCRFormat.rating(rating))
                    .font(Brand.TypeStyle.figures)
            } else if let rank = milestone.rank {
                Text(verbatim: "\(rank)")
                    .font(Brand.TypeStyle.figures)
                    .accessibilityLabel(Text("milestones.rank \(rank)"))
            }
        }
        .padding(.vertical, Brand.Space.md)
        .accessibilityElement(children: .combine)
    }
}

/// Bouton d'association de la fiche.
private struct ProfileActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 36)
            .foregroundStyle(Brand.white)
            .background(Brand.pill,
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
                    // Icône familière et libellé court : aucune icône seule à deviner.
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.body)
                        Text(item.title)
                            .font(.caption2.weight(active ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(active ? Brand.white : Brand.soft)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(active ? Brand.white : Color.clear)
                            .frame(height: 1.5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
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
                // Points du joueur en rouge dans les manches qu'il a gagnées.
                BCRScoreLine(games: match.ownGames,
                             font: match.ownGames.count > 2 ? .footnote.monospacedDigit().weight(.semibold) : Brand.TypeStyle.figures)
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

    /// Disciplines jouées dans ce tournoi, dans l'ordre simple, double, mixte.
    var pools: [RatingPool] {
        let kinds = Set(matches.compactMap(\.kind))
        return RatingPool.allCases.filter { kinds.contains($0.rawValue) }
    }

    /// Cote avant et après la semaine du tournoi, par discipline, quand les deux sont connues.
    func effects(points: [String: [RatingPoint]]) -> [WeekEffect] {
        guard let first = firstDay, let last = lastDay else { return [] }
        return pools.compactMap { pool in
            guard let effect = RatingHistory.effect(points: points[pool.rawValue] ?? [], firstDay: first, lastDay: last)
            else { return nil }
            return WeekEffect(pool: pool, before: effect.before, after: effect.after)
        }
    }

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

/// Effet d'une semaine de tournoi sur la cote d'une discipline.
struct WeekEffect: Hashable {
    let pool: RatingPool
    let before: Double
    let after: Double

    /// Écart en points entiers, comme les cotes affichées.
    var delta: Int { Int(after.rounded()) - Int(before.rounded()) }
}

/// Un tournoi de la chronologie : nom, dates et bilan, l'effet de sa semaine sur la cote, puis ses matchs.
private struct TournamentGroupView: View {
    let group: TournamentGroup
    let title: String?
    var effects: [WeekEffect] = []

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
            ForEach(effects, id: \.self) { effect in
                WeekEffectLine(effect: effect)
            }
            ForEach(Array(group.matches.enumerated()), id: \.offset) { _, match in
                TimelineRow(entry: .match(match))
                Divider().overlay(Brand.hairline)
            }
        }
    }
}

/// « Simple · 1 742 → 1 768 ▲ 26 » : la cote avant et après la semaine. Glicko-2 calcule par
/// semaine, donc l'écart couvre toute la semaine, jamais un match seul.
private struct WeekEffectLine: View {
    let effect: WeekEffect

    var body: some View {
        HStack(spacing: Brand.Space.xs) {
            Text(verbatim: "\(BCRFormat.pool(effect.pool.rawValue)) · \(BCRFormat.rating(effect.before)) → \(BCRFormat.rating(effect.after))")
                .font(Brand.TypeStyle.caption.monospacedDigit())
                .foregroundStyle(Brand.soft)
            if effect.delta != 0 {
                let up = effect.delta > 0
                HStack(spacing: 2) {
                    Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                        .imageScale(.small)
                    Text(verbatim: "\(abs(effect.delta))")
                }
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(up ? Brand.gain : Brand.action)
            }
        }
        .padding(.bottom, Brand.Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("week.effect.a11y \(BCRFormat.pool(effect.pool.rawValue)) \(BCRFormat.rating(effect.before)) \(BCRFormat.rating(effect.after))"))
    }
}

/// « À propos » d'une fiche (migration 41) : âge, ville, début au badminton, idole et style de jeu,
/// déclarés par le titulaire. Sans réponse, rien n'est montré aux autres ; le titulaire voit une
/// invitation à se présenter.
struct ProfileAboutSection: View {
    let fields: ProfileFields?
    /// Identifiant de la fiche si c'est la sienne : bouton « Modifier ».
    let editablePlayer: String?

    struct Row: Identifiable, Equatable {
        let id: String
        let icon: String
        let title: LocalizedStringKey
        let value: String
        static func == (l: Row, r: Row) -> Bool { l.id == r.id && l.value == r.value }
    }

    /// Lignes remplies, dans l'ordre du questionnaire.
    static func rows(_ fields: ProfileFields?, now: Date = Date()) -> [Row] {
        let about = AboutMe(fields, now: now)
        var rows: [Row] = []
        if let age = about.age, age > 0 {
            rows.append(Row(id: "age", icon: "birthday.cake", title: "about.age",
                            value: String(localized: "about.age.value \(age)")))
        }
        let city = AboutMe.clean(about.city)
        if !city.isEmpty { rows.append(Row(id: "city", icon: "mappin.and.ellipse", title: "about.city", value: city)) }
        if let since = about.playingSince {
            rows.append(Row(id: "since", icon: "calendar", title: "about.since", value: String(since)))
        }
        let idol = AboutMe.clean(about.idol)
        if !idol.isEmpty { rows.append(Row(id: "idol", icon: "star", title: "about.idol", value: idol)) }
        let style = AboutMe.clean(about.playStyle)
        if !style.isEmpty { rows.append(Row(id: "style", icon: "figure.badminton", title: "about.style", value: style)) }
        return rows
    }

    var body: some View {
        let rows = Self.rows(fields)
        if !rows.isEmpty || editablePlayer != nil {
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                HStack {
                    Text("about.section")
                        .font(Brand.TypeStyle.sectionDisplay)
                        .textCase(.uppercase)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let editablePlayer, !rows.isEmpty {
                        NavigationLink(value: Route.aboutMe(player: editablePlayer)) {
                            Text("about.edit").font(.subheadline.weight(.semibold))
                        }
                        .tint(Brand.action)
                    }
                }
                if rows.isEmpty, let editablePlayer {
                    VStack(alignment: .leading, spacing: Brand.Space.md) {
                        Text("about.empty.own")
                            .font(.subheadline)
                            .foregroundStyle(Brand.soft)
                            .fixedSize(horizontal: false, vertical: true)
                        NavigationLink(value: Route.aboutMe(player: editablePlayer)) { Text("about.fill") }
                            .buttonStyle(ProfileActionStyle())
                    }
                    .padding(Brand.Space.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                } else {
                    VStack(spacing: 0) {
                        ForEach(rows) { row in
                            HStack(alignment: .firstTextBaseline, spacing: Brand.Space.md) {
                                Image(systemName: row.icon)
                                    .foregroundStyle(Brand.action)
                                    .frame(width: 22)
                                    .accessibilityHidden(true)
                                Text(row.title)
                                    .font(.subheadline)
                                    .foregroundStyle(Brand.soft)
                                Spacer(minLength: Brand.Space.md)
                                Text(verbatim: row.value)
                                    .font(.subheadline.weight(.semibold))
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, Brand.Space.md)
                            .accessibilityElement(children: .combine)
                            if row != rows.last { Divider().overlay(Brand.hairline) }
                        }
                    }
                    .padding(.horizontal, Brand.Space.lg)
                    .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
            .foregroundStyle(Brand.white)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
