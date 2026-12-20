import Foundation

// Mes tournois (groupe B, migration 46, `docs/mes-tournois.md` sur dev/backend). Le joueur appuie
// « J'y participe » sur la fiche d'un tournoi à venir ou en cours ; l'accueil rappelle ces tournois
// jusqu'à leur fin, avec ceux où une fiche du compte joue en ce moment. Sessions seulement : un invité
// ne voit ni le bouton ni la rangée. Les inscriptions officielles ne sont pas collectées.

/// Tournoi rappelé sur l'accueil (`bcr_home_events_v1`).
struct HomeEvent: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let title: String
    let startsOn: String?
    let endsOn: String?
    let city: String?
    /// `plan` (« J'y participe ») ou `playing` (match publié cette semaine).
    let source: String?
    /// « Dans 5 jours », « Demain », « Aujourd'hui », « En cours, jour 2 », rédigé par le serveur.
    let label: LocalizedName?
    let daysUntil: Int?

    var summary: EventSummary {
        EventSummary(id: id, title: title, startsOn: startsOn, endsOn: endsOn)
    }

    var isPlaying: Bool { source == "playing" }
}

struct HomeEvents: Decodable, Sendable {
    let today: String?
    let items: [HomeEvent]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        today = try? container.decode(String.self, forKey: .today)
        items = ((try? container.decode([Lossy<HomeEvent>].self, forKey: .items)) ?? []).compactMap(\.value)
    }

    private enum CodingKeys: String, CodingKey { case today, items }
}

/// État du bouton : `{ok, event, going}`.
struct EventPlanState: Decodable, Sendable, Equatable {
    let event: String?
    let going: Bool
}

enum EventPlanRules {
    /// Le bouton n'a de sens qu'avant la fin du tournoi (le serveur refuse `event_finished`).
    static func canPlan(_ event: EventSummary, today: String = EventTiming.montrealToday()) -> Bool {
        switch EventTiming(start: event.startsOn, end: event.endsOn, today: today) {
        case .upcoming, .ongoing: true
        case .finished, .unknown: false
        }
    }

    /// Le serveur exige un UUID en minuscules.
    static func eventParam(_ id: String) -> String? {
        AnnouncementRules.isEventID(id) ? id.lowercased() : nil
    }
}

enum EventPlanAPI {
    static func state(_ event: String) async throws -> EventPlanState {
        try await BCRClient.shared.call("bcr_event_plan_v1", ["p_event": .string(event)])
    }

    static func set(_ event: String, going: Bool) async throws -> EventPlanState {
        try await BCRClient.shared.call("bcr_event_plan_set_v1", ["p_event": .string(event), "p_going": .bool(going)])
    }
}

/// Rangée « Mes tournois » de l'accueil : relue à l'ouverture de l'accueil, au tirage vers le bas,
/// au retour au premier plan et après un « J'y participe ». Vide pour un invité ou en cas d'échec.
@MainActor
final class HomeEventsStore: ObservableObject {
    static let shared = HomeEventsStore()

    @Published private(set) var items: [HomeEvent] = []
    private var loadedAt: Date?
    private var loadedFor: UUID?
    private var revision = 0

    func refreshIfStale(maxAge: TimeInterval = 300) async {
        let account = AccountStore.shared
        if loadedFor == account.localUserID, let loadedAt, Date().timeIntervalSince(loadedAt) < maxAge { return }
        await refresh()
    }

    func refresh() async {
        let account = AccountStore.shared
        revision += 1
        let current = revision
        guard account.signedIn, let user = account.localUserID else {
            items = []
            loadedAt = nil
            loadedFor = nil
            return
        }
        if loadedFor != user { items = [] }
        do {
            let response: HomeEvents = try await BCRClient.shared.call("bcr_home_events_v1")
            guard current == revision, account.localUserID == user else { return }
            items = response.items
            loadedAt = Date()
            loadedFor = user
        } catch {
            // Compte sans parcours terminé (`onboarding_required`) : aucune rangée ; sans réseau, on garde la liste.
            if current == revision, BCRError.from(error).code != nil { items = [] }
        }
    }
}
