import SafariServices
import SwiftUI

// Annonces « à la une » : navigateur intégré et tournoi ouverts depuis une annonce, puis
// l'administration (liste, formulaire, publier, archiver), visible seulement pour un compte
// administrateur. Contrat : `docs/annonces-accueil.md` sur dev/backend (migration 27).

// MARK: Liens des annonces

/// Page web à ouvrir dans le navigateur intégré.
struct WebPage: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Navigateur intégré (Safari dans l'app) : l'utilisateur reste dans BCR et voit l'adresse.
struct BCRWebView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = UIColor(Brand.action)
        controller.dismissButtonStyle = .close
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

/// Fiche d'un tournoi connu par son seul identifiant : son nom et ses journées sont relus
/// (`bcr_event_status_v1`), puis la fiche habituelle s'affiche.
struct EventLinkView: View {
    let eventID: String
    @State private var event: EventSummary?
    @State private var failure: String?

    var body: some View {
        Group {
            if let event {
                TournamentDetailView(event: event)
            } else {
                ScrollView {
                    Group {
                        if let failure {
                            BCRErrorState(message: failure) { Task { await load() } }
                        } else {
                            BCRLoading()
                        }
                    }
                    .padding(Brand.Space.lg)
                }
                .bcrPushedScreen("event.screen")
            }
        }
        .task { if event == nil { await load() } }
    }

    private func load() async {
        failure = nil
        do {
            let status: EventStatus = try await BCRClient.shared.call("bcr_event_status_v1", ["p_event": .string(eventID)])
            event = EventSummary(id: status.event.id, title: status.event.title,
                                 startsOn: status.days.first?.day, endsOn: status.days.last?.day)
        } catch is CancellationError {
            return
        } catch {
            failure = BCRError.from(error).text
        }
    }
}

// MARK: Administration : liste

/// Annonces de l'accueil, pour l'administrateur : filtre par état, liste paginée, création.
struct AdminAnnouncementsView: View {
    @StateObject private var store = AdminAnnouncementsStore()
    @State private var editing: EditorTarget?

    /// Annonce ouverte dans le formulaire : nouvelle ou existante.
    enum EditorTarget: Identifiable {
        case new
        case existing(AdminAnnouncement)

        var id: String {
            switch self {
            case .new: return "new"
            case .existing(let announcement): return announcement.id
            }
        }

        var announcement: AdminAnnouncement? {
            if case .existing(let announcement) = self { return announcement }
            return nil
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                BCRPillBar(items: AnnouncementFilter.allCases, selected: $store.filter) { $0.titleKey }
                    .padding(.horizontal, -Brand.Space.lg)
                Text("announcements.rule \(AnnouncementRules.homeLimit)")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
                content
            }
            .padding(.horizontal, Brand.Space.lg)
            .padding(.top, Brand.Space.md)
            .padding(.bottom, Brand.Space.section)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.load() }
        .bcrPushedScreen("announcements.screen")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { editing = .new } label: { Image(systemName: "plus") }
                    .accessibilityLabel(Text("announcements.new"))
            }
        }
        .task { await store.loadIfNeeded() }
        .onChange(of: store.filter) { Task { await store.load() } }
        .sheet(item: $editing) { target in
            AnnouncementEditorView(store: store, original: target.announcement)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle, .loading:
            BCRLoading()
        case .failed(let message):
            BCRErrorState(message: message) { Task { await store.load() } }
        case .loaded:
            if store.items.isEmpty {
                BCREmptyState(icon: "megaphone", title: "announcements.empty.title",
                              message: "announcements.empty.message",
                              actionTitle: "announcements.new", action: { editing = .new })
            } else {
                LazyVStack(alignment: .leading, spacing: Brand.Space.md) {
                    ForEach(store.items) { item in
                        Button { editing = .existing(item) } label: { AnnouncementRow(item: item) }
                            .buttonStyle(.plain)
                    }
                    if store.canLoadMore {
                        BCRLoadMore(loading: store.loadingMore) { Task { await store.loadMore() } }
                    }
                }
            }
        }
    }
}

extension AnnouncementFilter {
    var titleKey: LocalizedStringKey {
        switch self {
        case .live: "announcements.filter.live"
        case .draft: "announcements.filter.draft"
        case .published: "announcements.filter.published"
        case .archived: "announcements.filter.archived"
        case .all: "announcements.filter.all"
        }
    }
}

extension AnnouncementStatus {
    var titleKey: LocalizedStringKey {
        switch self {
        case .draft: "announcement.status.draft"
        case .live: "announcement.status.live"
        case .scheduled: "announcement.status.scheduled"
        case .expired: "announcement.status.expired"
        case .archived: "announcement.status.archived"
        }
    }

    var color: Color {
        switch self {
        case .live: Brand.gain
        case .scheduled: Brand.white
        case .draft, .expired, .archived: Brand.soft
        }
    }

    var icon: String {
        switch self {
        case .live: "dot.radiowaves.left.and.right"
        case .scheduled: "clock"
        case .draft: "pencil"
        case .expired: "hourglass.bottomhalf.filled"
        case .archived: "archivebox"
        }
    }
}

/// Date et heure locales d'un horodatage du serveur : « 17 déc. 2026, 14 h 00 ».
private func announcementMoment(_ text: String?) -> String? {
    guard let date = AnnouncementTime.parse(text) else { return nil }
    return date.formatted(date: .abbreviated, time: .shortened)
}

/// Ligne de la liste : état (icône et mot, jamais la couleur seule), épingle, titre, période.
private struct AnnouncementRow: View {
    let item: AdminAnnouncement

    var body: some View {
        let status = item.status()
        VStack(alignment: .leading, spacing: Brand.Space.xs) {
            HStack(spacing: Brand.Space.sm) {
                Label(status.titleKey, systemImage: status.icon)
                    .font(Brand.TypeStyle.eyebrow)
                    .textCase(.uppercase)
                    .foregroundStyle(status.color)
                if let pin = item.pin {
                    Label("announcement.pinned \(pin)", systemImage: "pin.fill")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                }
                if item.titleEn != nil {
                    Text(verbatim: "FR · EN").font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.soft)
                    .accessibilityHidden(true)
            }
            Text(verbatim: item.titleFr)
                .font(.headline)
                .foregroundStyle(Brand.white)
                .fixedSize(horizontal: false, vertical: true)
            if let body = item.bodyFr {
                Text(verbatim: body)
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .lineLimit(2)
            }
            period
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
        }
        .padding(Brand.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Brand.hairline))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var period: some View {
        let start = announcementMoment(item.startsAt) ?? ""
        if let end = announcementMoment(item.endsAt) {
            Text("announcement.period \(start) \(end)")
        } else {
            Text("announcement.since \(start)")
        }
    }
}

// MARK: Administration : formulaire

/// Créer ou modifier une annonce, puis la publier, la remettre en brouillon, l'archiver ou la
/// supprimer. Les contrôles reprennent ceux du serveur ; un refus du serveur nomme le champ.
struct AnnouncementEditorView: View {
    @ObservedObject var store: AdminAnnouncementsStore
    @State private var original: AdminAnnouncement?
    @State private var draft: AnnouncementDraft
    @State private var failure: AnnouncementFailure?
    @State private var busy = false
    @State private var confirming: AnnouncementAction?
    @State private var loadingPhoto = false
    @Environment(\.dismiss) private var dismiss

    init(store: AdminAnnouncementsStore, original: AdminAnnouncement?) {
        self.store = store
        _original = State(initialValue: original)
        _draft = State(initialValue: original.map(AnnouncementDraft.init) ?? AnnouncementDraft())
    }

    private var dirty: Bool {
        guard let original else { return true }
        return !draft.fields(comparedTo: AnnouncementDraft(original)).isEmpty
    }

    private var actions: [AnnouncementAction] {
        original?.actions ?? [.publish]
    }

    var body: some View {
        NavigationStack {
            Form {
                if let original {
                    Section {
                        Label(original.status().titleKey, systemImage: original.status().icon)
                            .foregroundStyle(original.status().color)
                    } footer: {
                        Text("announcement.revision \(original.revision)")
                    }
                }

                Section {
                    AnnouncementPreview(draft: draft)
                        .listRowInsets(EdgeInsets())
                } header: {
                    Text("announcement.preview")
                }

                Section {
                    AnnouncementPhotoPicker(draft: $draft, loading: $loadingPhoto)
                    problem(for: .photo)
                }
                Section {
                    field(.titleFr, "announcement.field.title", text: $draft.titleFr)
                    field(.bodyFr, "announcement.field.body", text: $draft.bodyFr, multiline: true)
                    field(.labelFr, "announcement.field.label", text: $draft.labelFr)
                } header: {
                    Text("announcement.section.fr")
                } footer: {
                    Text("announcement.label.hint")
                }

                Section {
                    Toggle("announcement.english", isOn: $draft.english)
                    if draft.english {
                        field(.titleEn, "announcement.field.title", text: $draft.titleEn)
                        field(.bodyEn, "announcement.field.body", text: $draft.bodyEn, multiline: true)
                        field(.labelEn, "announcement.field.label", text: $draft.labelEn)
                    }
                } header: {
                    Text("announcement.section.en")
                } footer: {
                    Text("announcement.english.hint")
                }

                Section {
                    Picker("announcement.link", selection: Binding(get: { draft.linkKind }, set: {
                        if draft.linkKind != $0 { draft.linkTarget = "" }
                        draft.linkKind = $0
                    })) {
                        Text("announcement.link.none").tag(AnnouncementLinkKind?.none)
                        Text("announcement.link.url").tag(AnnouncementLinkKind?.some(.url))
                        Text("announcement.link.player").tag(AnnouncementLinkKind?.some(.player))
                        Text("announcement.link.event").tag(AnnouncementLinkKind?.some(.event))
                    }
                    if let kind = draft.linkKind {
                        if kind == .url {
                            TextField("announcement.link.url.prompt", text: $draft.linkTarget)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            AnnouncementTarget(kind: kind, target: $draft.linkTarget)
                                .id(kind)
                        }
                        problem(for: .linkTarget)
                    }
                } header: {
                    Text("announcement.section.link")
                } footer: {
                    Text("announcement.link.hint")
                }

                Section {
                    Toggle("announcement.pin", isOn: $draft.pinned)
                    if draft.pinned {
                        Stepper(value: $draft.pin, in: 1...99) {
                            Text("announcement.pin.rank \(draft.pin)")
                        }
                    }
                    Toggle("announcement.schedule", isOn: $draft.scheduled)
                    if draft.scheduled {
                        DatePicker("announcement.starts", selection: $draft.startsAt)
                    }
                    Toggle("announcement.ends", isOn: $draft.ends)
                    if draft.ends {
                        DatePicker("announcement.ends.at", selection: $draft.endsAt,
                                   in: (draft.scheduled ? draft.startsAt : Date())...)
                    }
                    problem(for: .endsAt)
                    problem(for: .startsAt)
                    problem(for: .pin)
                } header: {
                    Text("announcement.section.timing")
                } footer: {
                    Text("announcement.timing.hint \(AnnouncementRules.homeLimit)")
                }

                if let failure {
                    Section {
                        Label {
                            Text(verbatim: failure.message)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .foregroundStyle(Brand.action)
                        if failure.conflict, original != nil {
                            Button("announcement.reload") { Task { await reload() } }
                        }
                    }
                }

                Section {
                    ForEach(actions, id: \.self) { action in
                        Button(role: action.isDestructive ? .destructive : nil) {
                            if action == .publish { Task { await run(.publish) } } else { confirming = action }
                        } label: {
                            Label(action.titleKey(dirty: dirty), systemImage: action.icon)
                        }
                    }
                } footer: {
                    if original?.publishedAt != nil, original?.knownState == .draft {
                        Text("announcement.delete.denied")
                    }
                }
                .disabled(busy || loadingPhoto)
            }
            .disabled(busy)
            .scrollContentBackground(.hidden)
            .background(Brand.night.ignoresSafeArea())
            .navigationTitle(Text(original == nil ? LocalizedStringKey("announcements.new") : LocalizedStringKey("announcement.edit")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("announcement.close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("announcement.save", systemImage: "checkmark") { Task { await save() } }
                            .labelStyle(.iconOnly)
                            .disabled(!dirty || loadingPhoto)
                    }
                }
            }
            .confirmationDialog(confirmTitle, isPresented: confirmingShown, titleVisibility: .visible) {
                if let action = confirming {
                    Button(role: action.isDestructive ? .destructive : nil) {
                        Task { await run(action) }
                    } label: {
                        Text(action.titleKey(dirty: false))
                    }
                }
            } message: {
                if let action = confirming { Text(action.confirmKey) }
            }
            .interactiveDismissDisabled(busy || (dirty && original != nil))
        }
        .preferredColorScheme(.dark)
        .tint(Brand.action)
    }

    private var confirmingShown: Binding<Bool> {
        Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } })
    }

    private var confirmTitle: Text {
        Text(confirming?.titleKey(dirty: false) ?? "announcement.save")
    }

    // MARK: Champs

    @ViewBuilder
    private func field(_ field: AnnouncementField, _ title: LocalizedStringKey, text: Binding<String>,
                       multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft)
                Spacer()
                if let remaining = draft.remaining(field), let limit = field.limit {
                    Text(verbatim: "\(limit - remaining)/\(limit)")
                        .font(Brand.TypeStyle.caption.monospacedDigit())
                        .foregroundStyle(remaining < 0 ? Brand.action : Brand.soft)
                        .accessibilityLabel(Text("announcement.remaining \(remaining)"))
                }
            }
            if multiline {
                TextField(title, text: text, axis: .vertical)
                    .lineLimit(3...8)
            } else {
                TextField(title, text: text)
            }
            problem(for: field)
        }
    }

    /// Champ à corriger, désigné par le serveur ou par le contrôle local.
    @ViewBuilder
    private func problem(for field: AnnouncementField) -> some View {
        if failure?.field == field {
            Text("announcement.check")
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.action)
        }
    }

    // MARK: Envoi

    /// Contrôle local avant l'envoi ; `false` si un champ doit être corrigé.
    private func check() -> Bool {
        if let field = draft.invalidField() {
            failure = AnnouncementFailure(message: AppLanguage.string("announcement.invalid"), field: field)
            return false
        }
        return true
    }

    private func save() async {
        guard check() else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await store.save(draft, original: original)
            await HomeAnnouncementsStore.shared.refresh()
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            failure = AnnouncementFailure(error)
        }
    }

    /// Publier enregistre d'abord les changements en cours ; les autres actions portent sur
    /// l'annonce telle qu'elle est enregistrée.
    private func run(_ action: AnnouncementAction) async {
        confirming = nil
        if action == .publish, dirty, !check() { return }
        busy = true
        defer { busy = false }
        do {
            var current = original
            if action == .publish, dirty {
                current = try await store.save(draft, original: original)
                if let saved = current {
                    original = saved
                    draft = AnnouncementDraft(saved)
                }
            }
            guard let current else { return }
            _ = try await store.perform(action, on: current)
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            failure = AnnouncementFailure(error)
        }
    }

    /// Après un conflit : relit l'annonce et reprend le formulaire sur sa version actuelle.
    private func reload() async {
        guard let id = original?.id else { return }
        busy = true
        defer { busy = false }
        do {
            if let fresh = try await store.reload(id) {
                original = fresh
                draft = AnnouncementDraft(fresh)
                failure = nil
            } else {
                dismiss()
            }
        } catch {
            failure = AnnouncementFailure(error)
        }
    }
}

extension AnnouncementAction {
    var isDestructive: Bool { self == .delete || self == .archive }

    var icon: String {
        switch self {
        case .publish: "paperplane.fill"
        case .unpublish: "arrow.uturn.backward"
        case .archive: "archivebox"
        case .delete: "trash"
        }
    }

    func titleKey(dirty: Bool) -> LocalizedStringKey {
        switch self {
        case .publish: dirty ? "announcement.action.save.publish" : "announcement.action.publish"
        case .unpublish: "announcement.action.unpublish"
        case .archive: "announcement.action.archive"
        case .delete: "announcement.action.delete"
        }
    }

    var confirmKey: LocalizedStringKey {
        switch self {
        case .publish: "announcement.confirm.publish"
        case .unpublish: "announcement.confirm.unpublish"
        case .archive: "announcement.confirm.archive"
        case .delete: "announcement.confirm.delete"
        }
    }
}

/// L'identifiant est toujours choisi explicitement, y compris pour les homonymes.
private struct AnnouncementTarget: View {
    let kind: AnnouncementLinkKind
    @Binding var target: String
    @State private var name: String?

    var body: some View {
        NavigationLink {
            TargetSearch(kind: kind) { id, title in
                target = id
                name = title
            }
        } label: {
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                Label(kind == .player ? "announcement.link.player.prompt" : "announcement.link.event.prompt",
                      systemImage: "magnifyingglass")
                if !target.isEmpty {
                    Text(verbatim: name ?? target)
                        .font(.subheadline)
                        .bcrPlayerHighlight(kind == .player && name != nil ? target : nil)
                        .foregroundStyle(Brand.soft)
                }
            }
        }
        .task(id: target) {
            guard !target.isEmpty else { name = nil; return }
            let id = target
            let resolved: String?
            if kind == .player {
                let player: PlayerProfile? = try? await BCRClient.shared.call("bcr_profile_v1", ["p_player": .string(id)])
                if let player { EliteDirectory.shared.record(player) }
                resolved = player?.name
            } else {
                let event: EventStatus? = try? await BCRClient.shared.call("bcr_event_status_v1", ["p_event": .string(id)])
                resolved = event?.event.title
            }
            if target == id { name = resolved }
        }
    }
}

struct TargetSearch: View {
    let kind: AnnouncementLinkKind
    let choose: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var scope = EventScope.main
    @StateObject private var events = EventsStore()

    var body: some View {
        ScrollView {
            LazyVStack(spacing: Brand.Space.md) {
                if kind == .player {
                    PlayerSearchResults(query: query, select: { hit in
                        choose(hit.idBcr, hit.name)
                        dismiss()
                    })
                } else {
                    BCRSegmented(items: EventScope.allCases, selected: $scope) { $0.title }
                    switch events.phase {
                    case .idle, .loading: BCRLoading()
                    case .failed(let message):
                        BCRErrorState(message: message) { Task { await events.load(query: query, scope: scope) } }
                    case .loaded where events.items.isEmpty:
                        BCREmptyState(icon: "magnifyingglass", title: "events.none.title", message: "events.none.message")
                    case .loaded:
                        ForEach(events.items) { event in
                            Button {
                                choose(event.id, event.title)
                                dismiss()
                            } label: { TournamentCard(event: event) }
                            .buttonStyle(.plain)
                        }
                        if events.canLoadMore {
                            BCRLoadMore(loading: events.loadingMore) { Task { await events.loadMore() } }
                        }
                    }
                }
            }.padding(Brand.Space.lg)
        }
        .navigationTitle(Text(kind == .player ? "players.title" : "events.title"))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(kind == .player ? "players.search" : "events.search"))
        .task(id: scope.rawValue + query) {
            guard kind == .event else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await events.load(query: query, scope: scope) }
        }
    }
}

/// Aperçu de la carte de l'accueil, en français, tel que le formulaire le décrit.
private struct AnnouncementPreview: View {
    let draft: AnnouncementDraft

    var body: some View {
        let title = draft.titleFr.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = draft.bodyFr.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = draft.labelFr.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            HStack {
                if !label.isEmpty {
                    Text(verbatim: label)
                        .font(Brand.TypeStyle.eyebrow)
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .padding(.horizontal, Brand.Space.md)
                        .padding(.vertical, 6)
                        .overlay(Capsule().strokeBorder(Brand.white.opacity(0.6)))
                }
                Spacer()
                BCRMark(color: Brand.white.opacity(0.9)).frame(width: 30)
            }
            Spacer(minLength: 0)
            Group {
                if title.isEmpty { Text("announcement.preview.title") } else { Text(verbatim: title) }
            }
            .font(Brand.TypeStyle.sectionDisplay)
            .textCase(.uppercase)
            .lineLimit(3)
            .minimumScaleFactor(0.8)
            if !body.isEmpty {
                Text(verbatim: body)
                    .font(.callout)
                    .foregroundStyle(Brand.white.opacity(0.85))
                    .lineLimit(draft.linkKind == nil ? 5 : 4)
            }
            if draft.linkKind != nil {
                HStack(spacing: 4) {
                    Text("announcement.more")
                    Image(systemName: "chevron.right")
                }
                .font(Brand.TypeStyle.label)
            }
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.xl)
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .leading)
        .background { AnnouncementBackdrop(photoId: draft.photoId, jpeg: draft.photoJPEG) }
        .clipped()
        .accessibilityElement(children: .combine)
    }
}
