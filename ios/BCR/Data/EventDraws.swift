import Foundation

/// Liste publique de la journée. Le libellé brut distingue notamment SMA, SMB et leurs groupes.
extension EventDay {
    static func fetch(event: String, day: String, snapshot: String?) async throws -> EventDay {
        var all: [Item] = []
        var offset = 0
        while true {
            try Task.checkCancellation()
            let page: EventDay = try await BCRClient.shared.call("bcr_event_day_v1", [
                "p_event": .string(event), "p_day": .string(day),
                "p_status": .null, "p_limit": 100, "p_offset": .int(offset),
            ])
            guard page.day == day, page.snapshot == snapshot else { throw BCRError.http(409) }
            all += page.items
            guard let next = page.nextOffset else {
                return EventDay(snapshot: snapshot, day: day, collection: page.collection,
                                items: all, nextOffset: nil)
            }
            guard next > offset, next <= 10_000 else { throw BCRError.format }
            offset = next
        }
    }
}

/// Uniquement les places visibles de la rencontre, fournies par bcr_event_matches_v1.
struct EventRoster: Decodable, Sendable {
    struct Player: Decodable, Sendable, Identifiable {
        let idBcr: String
        let name: String
        let side: String
        let won: Bool
        var id: String { idBcr }
    }
    let day: String
    let match: String
    let discipline: String?
    let players: [Player]
}

struct DrawWinner: Identifiable, Sendable {
    let category: String
    let players: [EventRoster.Player]
    var id: String { category }

    /// Ne jamais déduire le titre d'un score, d'une dernière ronde ou d'un classement de poule.
    static func isFinal(_ item: EventDay.Item) -> Bool {
        let round = item.round?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return round == "final" || round == "finale"
    }

    init?(day: String, item: EventDay.Item, roster: EventRoster) {
        guard Self.isFinal(item), item.status == "validated",
              day == roster.day, item.match == roster.match, item.discipline == roster.discipline,
              let category = item.discipline?.trimmingCharacters(in: .whitespacesAndNewlines),
              !category.isEmpty else { return nil }
        let won = roster.players.filter(\.won)
        guard let first = won.first, ["A", "B"].contains(first.side),
              won.allSatisfy({ $0.side == first.side }),
              Set(won.map(\.idBcr)).count == won.count else { return nil }
        // Une fiche masquée est absente de la liste. Ne pas présenter une demi-paire comme gagnante.
        switch item.kind {
        case "singles": guard won.count == 1 else { return nil }
        case "mixed", "doubles": guard won.count == 2 else { return nil }
        default: guard won.count == 2 else { return nil }
        }
        self.category = category
        players = won
    }

    /// Lecture par lots des seules journées avec finale. On ne conserve que les gagnants.
    static func fetch(event: String, status: EventStatus) async throws -> [DrawWinner] {
        var results: [DrawWinner] = []
        var finalCounts: [String: Int] = [:]
        for day in status.days where day.counts?.total != 0 {
            let page = try await EventDay.fetch(event: event, day: day.day, snapshot: status.snapshot)
            let finals = page.items.filter(isFinal)
            var pending: [String: EventDay.Item] = [:]
            for item in finals {
                guard let key = item.discipline?.trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
                finalCounts[key, default: 0] += 1
                if item.status == "validated" { pending[item.match] = item }
            }
            var offset = 0
            while !pending.isEmpty {
                try Task.checkCancellation()
                let rosters: ItemsResponse<EventRoster> = try await BCRClient.shared.call("bcr_event_matches_v1", [
                    "p_event": .string(event), "p_day": .string(day.day), "p_limit": 50, "p_offset": .int(offset),
                ])
                for roster in rosters.items where roster.day == day.day {
                    if let item = pending.removeValue(forKey: roster.match),
                       let result = DrawWinner(day: day.day, item: item, roster: roster) {
                        results.append(result)
                    }
                }
                if rosters.items.count < 50 { break }
                offset += rosters.items.count
            }
        }
        return results.filter { finalCounts[$0.category] == 1 }
            .sorted { $0.category.localizedStandardCompare($1.category) == .orderedAscending }
    }
}
