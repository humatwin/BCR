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
