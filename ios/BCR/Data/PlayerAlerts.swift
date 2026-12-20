import BackgroundTasks
import SwiftUI
import UserNotifications

struct AlertDestination: Equatable {
    let topic: AlertTopic
    let item: String?
    let id = UUID()
}

/// La réponse peut arriver avant la restauration du compte au lancement.
final class AlertDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let topic = AlertTopic.allCases.first(where: { $0.identifier == response.notification.request.identifier })
        else { return }
        let item = response.notification.request.content.userInfo["item"] as? String
        await MainActor.run { PlayerAlerts.shared.destination = AlertDestination(topic: topic, item: item) }
    }
}

@MainActor
final class PlayerAlerts: ObservableObject {
    static let shared = PlayerAlerts()
    static let refreshID = (Bundle.main.bundleIdentifier ?? "BCR") + ".refresh"

    struct Preferences: Codable {
        var enabled = Set<AlertTopic>()
        var board: String?
        var history = AlertHistory()
    }

    @Published private(set) var preferences = Preferences()
    @Published var destination: AlertDestination?
    @Published private(set) var denied = false
    @Published private(set) var busy = false
    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private var key: String?
    private var revision = 0
    private var lastCheck: Date?
    private var trialRevision = 0

    var board: RankingBoard {
        preferences.board.flatMap(RankingBoard.init(rawValue:)) ?? .om
    }

    func activate(user: UUID?) {
        let next = "bcr.alerts.v1." + (user?.uuidString ?? "guest")
        guard key != next else { return }
        if key != nil { deactivate() }
        key = next
        preferences = defaults.data(forKey: next).flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
        if user == nil { PlayerWidgets.publish(nil) }
    }

    func deactivate(erase: Bool = false) {
        revision += 1
        if let key {
            if erase {
                defaults.removeObject(forKey: key)
            } else {
                // Le rappel sera reprogrammé à la même date en cas de reconnexion avant l’échéance.
                preferences.history.trialLanguage = nil
                save()
            }
        }
        key = nil
        preferences = Preferences()
        lastCheck = nil
        destination = nil
        for topic in AlertTopic.allCases { cancel(topic) }
        PlayerWidgets.publish(nil)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
    }

    private func save() {
        if let key { defaults.set(try? JSONEncoder().encode(preferences), forKey: key) }
    }

    func checkPermission() async {
        denied = await center.notificationSettings().authorizationStatus == .denied
    }

    func toggle(_ topic: AlertTopic, on: Bool) async {
        guard let key, !busy else { return }
        busy = true

        if on {
            let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) == true
            await checkPermission()
            guard key == self.key, allowed else { busy = false; return }
            preferences.enabled.insert(topic)
            if topic == .leader, preferences.board == nil {
                preferences.board = MyRatingStore.shared.nearbyBoard?.rawValue ?? RankingBoard.om.rawValue
            }
        } else {
            preferences.enabled.remove(topic)
            cancel(topic)
        }
        switch topic {
        case .leader: preferences.history.leader = nil
        case .news:
            preferences.history.news = nil
            preferences.history.journal = nil
        case .video: preferences.history.videos = nil
        case .progress: preferences.history.ranks = [:]
        case .trial:
            preferences.history.trialDate = nil
            preferences.history.trialLanguage = nil
        }
        save()
        busy = false
        await refresh(force: true)
    }

    func select(_ board: RankingBoard) async {
        guard board != self.board else { return }
        preferences.board = board.rawValue
        preferences.history.leader = nil
        cancel(.leader)
        save()
        await refresh(force: true)
    }

    private func cancel(_ topic: AlertTopic) {
        if topic == .trial { trialRevision += 1 }
        center.removePendingNotificationRequests(withIdentifiers: [topic.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [topic.identifier])
    }

    func schedule() {
        let scheduler = BGTaskScheduler.shared
        scheduler.cancel(taskRequestWithIdentifier: Self.refreshID)
        guard key != nil, !preferences.enabled.isEmpty || AccountStore.shared.ownProfile != nil else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
        try? scheduler.submit(request)
    }

    /// La tâche de fond est opportuniste. Le retour au premier plan reprend les lectures manquées.
    func refresh(force: Bool = false) async {
        let account = AccountStore.shared
        guard key != nil, account.entry != nil else { return }
        if !force, let lastCheck, Date().timeIntervalSince(lastCheck) < 300 { return }
        revision += 1
        let current = revision
        lastCheck = .now
        let id = account.ownProfile
        if account.entry == .account, account.me == nil { lastCheck = nil; return }
        let mine = MyRatingStore.shared
        await mine.refresh(for: MyRatingStore.profileID(own: id))
        guard revision == current, !Task.isCancelled, id == account.ownProfile else { return }
        if !preferences.enabled.isEmpty { await checkPermission() }
        guard revision == current, !Task.isCancelled, id == account.ownProfile else { return }
        if preferences.history.profile != id {
            cancel(.progress)
            preferences.history.ranks = [:]
            preferences.history.profile = id
            save()
        }
        if let id, mine.playerID == id, let profile = mine.profile, profile.idBcr == id,
           let position = mine.position, let updated = mine.loadedAt {
            PlayerWidgets.publish(.make(profile: profile, position: position, updated: updated))
            if preferences.enabled.contains(.progress) {
                let pools = RatingPool.allCases.compactMap { MyRatingStore.nearbyList(position, pool: $0) }
                if let win = preferences.history.improvement(pools), !denied {
                    let area = win.province.map(Province.name) ?? AppLanguage.string("rankings.scope.canada")
                    let result = "#\(win.spot.rank) · \(RankingBoard.label(win.board.rawValue)) · \(area)"
                    post(.progress, title: personal(AppLanguage.string("alerts.up")), body: result)
                }
                save()
            }
        } else if id == nil, account.me != nil || account.entry == .guest {
            PlayerWidgets.publish(nil)
        }
        guard !preferences.enabled.isEmpty, !denied else { return }
        async let leader: Void = readLeader(current)
        async let videos: Void = readVideos(current)
        async let news: Void = readNews(current)
        async let trial: Void = readTrial(current)
        _ = await (leader, videos, news, trial)
        // Après les annonces : les deux partagent l'identifiant d'alerte « news », le Journal passe en dernier.
        await readJournal(current)
    }

    private func personal(_ text: String) -> String {
        guard let id = AccountStore.shared.ownProfile, let profile = MyRatingStore.shared.profile,
              id == profile.idBcr else { return text }
        let name = BCRFormat.nameParts(profile.name).given
        return name.isEmpty ? text : "\(name) · \(text)"
    }

    private func readLeader(_ current: Int) async {
        guard current == revision, preferences.enabled.contains(.leader) else { return }
        let list = board
        guard let page: RankingsPage = try? await BCRClient.shared.call("bcr_rankings_v1", [
            "p_board": .string(list.rawValue), "p_scope": "canada", "p_area": .null, "p_age": .null,
            "p_limit": 1, "p_offset": 0, "p_snapshot": .null
        ]), current == revision, !Task.isCancelled, let first = page.items.first, first.rank == 1 else { return }
        if preferences.history.changedLeader(first.idBcr) {
            let body = "\(RankingBoard.label(list.rawValue)) · \(BCRFormat.rating(first.rating))"
            post(.leader, title: AppLanguage.string("alerts.newLeader"), body: body, item: list.rawValue)
        }
        save()
    }

    private func readVideos(_ current: Int) async {
        guard current == revision, preferences.enabled.contains(.video), HighlightMedia.base != nil,
              let page: ItemsResponse<PublishedHighlight> = try? await BCRClient.shared.call(
                "bcr_highlights_v1", ["p_limit": 4]), current == revision, !Task.isCancelled else { return }
        if let id = AlertHistory.firstNew(page.items.map(\.id), seen: &preferences.history.videos) {
            post(.video, title: personal(AppLanguage.string("alerts.clip")),
                 body: AppLanguage.string("alerts.clip.body"), item: id)
        }
        save()
    }

    private func readNews(_ current: Int) async {
        guard current == revision, preferences.enabled.contains(.news) else { return }
        let feed = HomeAnnouncementsStore.shared
        await feed.refreshIfStale()
        guard current == revision, !Task.isCancelled, feed.hasCurrentResponse else { return }
        let items = feed.items.sorted { ($0.startsAt ?? "") > ($1.startsAt ?? "") }
        if let id = AlertHistory.firstNew(items.map(\.id), seen: &preferences.history.news) {
            post(.news, title: AppLanguage.string("alerts.headline"),
                 body: AppLanguage.string("alerts.headline.body"), item: id)
        }
        save()
    }

    /// Parution du Journal BCR : « Tu es dans le Journal » pour la fiche associée qui y figure, sinon
    /// l'annonce de parution. Un toucher ouvre l'édition sur l'accueil.
    private func readJournal(_ current: Int) async {
        guard current == revision, preferences.enabled.contains(.news) else { return }
        let journal = JournalHomeStore.shared
        await journal.refreshIfStale()
        guard current == revision, !Task.isCancelled, journal.hasResponse,
              let month = preferences.history.newJournal(journal.home.latest) else { save(); return }
        let name = journal.home.latest?.monthName.text() ?? ""
        var featured = false
        if let id = AccountStore.shared.ownProfile,
           let items = try? await JournalAPI.appearances(id) {
            featured = items.contains { $0.month == month }
        }
        guard current == revision, !Task.isCancelled else { return }
        if featured {
            post(.news, title: personal(AppLanguage.string("alerts.journal.you")),
                 body: AppLanguage.string("alerts.journal.you.body \(name)"), item: JournalMonth.alertItem(month))
        } else {
            post(.news, title: AppLanguage.string("alerts.journal"),
                 body: AppLanguage.string("alerts.journal.body \(name)"), item: JournalMonth.alertItem(month))
        }
        save()
    }

    func updateTrial(_ access: AnalystAccess, user: UUID) {
        guard user == AccountStore.shared.localUserID, !AlertHistory.eligible(access) else { return }
        cancel(.trial)
    }

    private func readTrial(_ current: Int) async {
        if let scheduled = preferences.history.trialDate, scheduled <= Date() { return }
        let version = trialRevision
        guard current == revision, preferences.enabled.contains(.trial), AccountStore.shared.entry == .account,
              let api = try? await AnalystAPI.current(), api.subject == AccountStore.shared.localUserID,
              let access = try? await api.post("access"), current == revision, version == trialRevision,
              !Task.isCancelled else { return }
        guard AlertHistory.eligible(access) else { cancel(.trial); return }
        let history = preferences.history
        let language = AppLanguage.current.rawValue
        guard history.trialLanguage != language || history.trialDate == nil,
              let date = history.trialDate ?? AlertHistory.trialTime(after: .now), date > Date() else { return }
        let body = MyRatingStore.shared.pool == .doubles || MyRatingStore.shared.pool == .mixed
            ? AppLanguage.string("alerts.trial.pair") : AppLanguage.string("alerts.trial.solo")
        post(.trial, title: personal(AppLanguage.string("alerts.free")), body: body, date: date)
        preferences.history.trialDate = date
        preferences.history.trialLanguage = language
        save()
    }

    private func post(_ topic: AlertTopic, title: String, body: String, item: String? = nil, date: Date? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.threadIdentifier = topic.identifier
        if let item { content.userInfo = ["item": item] }
        let now = Date()
        let delivery = date ?? AlertHistory.nextDelivery(at: now)
        let trigger = delivery.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0.timeIntervalSince(now)), repeats: false) }
        let request = UNNotificationRequest(identifier: topic.identifier, content: content, trigger: trigger)
        let scope = key
        center.add(request) { error in
            guard error != nil, topic == .trial else { return }
            Task { @MainActor in
                guard self.key == scope, self.preferences.history.trialDate == date else { return }
                self.preferences.history.trialLanguage = nil
                self.save()
            }
        }
    }
}
