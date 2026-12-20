import Foundation

/// État d'un tournoi d'après ses dates civiles et le jour de Montréal : à venir, en cours ou
/// terminé. Ce sont des dates, pas un direct : « en cours » ne veut jamais dire « en direct ».
enum EventTiming: Equatable, Sendable {
    case upcoming
    case ongoing
    case finished
    case unknown

    /// `today` et les dates sont au format AAAA-MM-JJ. Une fin inconnue (absente ou
    /// 9999-01-01, convention du backend) vaut le premier jour.
    init(start: String?, end: String?, today: String) {
        guard let first = start.map({ String($0.prefix(10)) }), first.count == 10 else {
            self = .unknown
            return
        }
        var last = end.map { String($0.prefix(10)) } ?? first
        if last.count != 10 || last.hasPrefix("9999") || last < first { last = first }
        if today < first {
            self = .upcoming
        } else if today <= last {
            self = .ongoing
        } else {
            self = .finished
        }
    }

    /// Le jour civil de Montréal, au format AAAA-MM-JJ.
    static func montrealToday(_ now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension EventTiming {
    /// Décalage en jours civils, y compris lors des changements d'heure.
    static func offset(_ days: Int, from today: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        let parts = today.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let result = calendar.date(byAdding: .day, value: days, to: start) else { return today }
        return montrealToday(result)
    }
}

extension EventSummary {
    /// Le tableau reste disponible jusqu'au 14e jour inclus après la fin du tournoi.
    func winnersOnly(today: String) -> Bool {
        EventTiming(start: startsOn, end: endsOn, today: EventTiming.offset(-14, from: today)) == .finished
    }

    /// Identifiant du calendrier Tournament Software. Aucun rapprochement par titre.
    func sourceURL(winners: Bool) -> URL? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        let page = winners ? "winners" : "draws"
        return URL(string: "https://badmintoncanada.tournamentsoftware.com/sport/\(page).aspx?id=\(uuid.uuidString.lowercased())")
    }
}

/// Les dates à venir sont servies par ordre décroissant. Présenter d'abord le prochain départ.
struct EventCalendar {
    let upcoming: [EventSummary]
    let remaining: [EventSummary]

    static func needsNextPage(_ page: [EventSummary], today: String) -> Bool {
        guard let last = page.last else { return false }
        return last.relation != nil || (last.startsOn.map { String($0.prefix(10)) > today } ?? false)
    }

    init(_ items: [EventSummary], today: String) {
        let horizon = EventTiming.offset(14, from: today)
        var upcoming: [EventSummary] = []
        var remaining: [EventSummary] = []
        for item in items {
            if let day = item.startsOn.map({ String($0.prefix(10)) }), day.count == 10, day > today {
                if day <= horizon { upcoming.append(item) }
            } else {
                remaining.append(item)
            }
        }
        self.upcoming = upcoming.sorted { ($0.startsOn ?? "") < ($1.startsOn ?? "") }
        self.remaining = remaining
    }
}
