import Foundation
import WidgetKit

extension PlayerSnapshot {
    /// Même discipline prioritaire que sur l’accueil. Ne jamais mélanger points nationaux et cote BCR.
    @MainActor static func make(profile: PlayerProfile, position: RankingPosition, updated: Date) -> Self {
        let primary = PlayerProfileView.defaultPool(profile)
        let pools = [primary] + RatingPool.allCases.filter { $0 != primary }
        let local = pools.compactMap { pool -> Row? in
            guard let rating = profile.rating(for: pool) else { return nil }
            let list = MyRatingStore.nearbyList(position, pool: pool)
            let scope = list.map { $0.province ?? AppLanguage.string("rankings.scope.canada") }
            return Row(discipline: BCRFormat.pool(pool.rawValue),
                       area: scope ?? (rating.isProvisional ? AppLanguage.string("rating.provisional") : ""),
                       rank: list?.spot.rank, previous: list?.spot.previousRank,
                       value: BCRFormat.rating(rating.rating), edition: position.asOf.map { BCRFormat.mediumDay($0) })
        }
        let national = position.national.sorted { $0.rank < $1.rank }.map { entry in
            Row(discipline: RankingBoard.label(entry.board), area: "", rank: entry.rank,
                previous: entry.previousRank,
                value: entry.points?.formatted(.number.locale(AppLanguage.current.locale)),
                edition: entry.week)
        }
        return Self(language: AppLanguage.current.rawValue, updated: updated, bcr: local, national: national)
    }
}

@MainActor
enum PlayerWidgets {
    static func publish(_ snapshot: PlayerSnapshot?) {
        guard snapshot != PlayerSnapshot.read() else { return }
        do {
            try PlayerSnapshot.save(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            // L’extension n’est pas disponible sur une installation sans groupe partagé.
            #if DEBUG
            print("BCR : impossible d’écrire le classement partagé.")
            #endif
        }
    }
}

enum AlertTopic: String, CaseIterable, Codable, Sendable {
    case progress, leader, video, news, trial
    var identifier: String { "bcr.alert." + rawValue }
}

/// Point de comparaison enregistré après une lecture réussie uniquement.
struct AlertHistory: Codable {
    var profile: String?
    var leader: String?
    var ranks: [String: Int] = [:]
    var news: [String]?
    /// Dernière édition du Journal BCR vue par les alertes (`2026-11-01`).
    var journal: String?
    var videos: [String]?
    var trialDate: Date?
    var trialLanguage: String?

    mutating func changedLeader(_ id: String) -> Bool {
        defer { leader = id }
        return leader != nil && leader != id
    }

    mutating func improvement(_ lists: [NearbyList]) -> NearbyList? {
        var current = [String: Int]()
        var promoted: NearbyList?
        for list in lists {
            let key = list.board.rawValue + "." + (list.province ?? "CA")
            current[key] = list.spot.rank
            if let old = ranks[key], list.spot.rank < old, promoted == nil { promoted = list }
        }
        ranks = current
        return promoted
    }

    /// Journal BCR : une alerte par nouvelle édition encore fraîche (48 h). Le premier relevé
    /// initialise sans annoncer, comme les autres thèmes.
    mutating func newJournal(_ latest: JournalHome.Latest?) -> String? {
        // Aucune édition encore : relevé initialisé, la toute première parution sera annoncée.
        guard let latest, let month = JournalMonth.normalized(latest.month) else {
            if journal == nil { journal = "" }
            return nil
        }
        defer { journal = month }
        guard let previous = journal, previous != month, latest.fresh == true else { return nil }
        return month
    }

    /// Les annonces épinglées peuvent changer d’ordre ou disparaître puis revenir.
    static func firstNew(_ ids: [String], seen: inout [String]?) -> String? {
        let previous = seen ?? []
        let new = ids.filter { !previous.contains($0) }
        let result = seen == nil ? nil : new.first
        seen = Array((new + previous).prefix(100))
        return result
    }

    private static var montreal: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }

    static func nextDelivery(at now: Date) -> Date? {
        let calendar = montreal
        guard !(8..<22).contains(calendar.component(.hour, from: now)) else { return nil }
        return calendar.nextDate(after: now, matching: DateComponents(hour: 8), matchingPolicy: .nextTime)
    }

    static func trialTime(after now: Date) -> Date? {
        let calendar = montreal
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
        return calendar.date(bySettingHour: 18, minute: 30, second: 0, of: tomorrow)
    }

    static func eligible(_ access: AnalystAccess) -> Bool {
        access.free && !access.member && !access.hasUnlimitedAccess
    }
}
