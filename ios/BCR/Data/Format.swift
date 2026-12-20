import Foundation
import SwiftUI

// Mise en forme des dates, noms, disciplines et cotes pour l'affichage.
@MainActor
enum BCRFormat {
    private static let civil: DateFormatter = {
        // Les jours du backend sont des dates civiles de Montréal (AAAA-MM-JJ), sans heure.
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static var formats: [AppLanguage: [String: DateFormatter]] = [:]

    private static func display(_ template: String) -> DateFormatter {
        let language = AppLanguage.current
        if let cached = formats[language]?[template] { return cached }
        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate(template)
        formats[language, default: [:]][template] = formatter
        return formatter
    }

    private static var dayMonth: DateFormatter { display("dMMM") }
    private static var dayOnly: DateFormatter { display("d") }
    private static var full: DateFormatter { display("EEEdMMMMyyyy") }
    private static var medium: DateFormatter { display("dMMMyyyy") }

    private static let stamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let stampPlain = ISO8601DateFormatter()

    private static var momentFormatter: DateFormatter {
        let language = AppLanguage.current
        if let cached = formats[language]?["timestamp"] { return cached }
        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formats[language, default: [:]]["timestamp"] = formatter
        return formatter
    }

    static func date(_ day: String?) -> Date? {
        guard let day else { return nil }
        return civil.date(from: String(day.prefix(10)))
    }

    /// « 13 déc. »
    static func shortDay(_ day: String?) -> String {
        guard let date = date(day) else { return day ?? "" }
        return dayMonth.string(from: date)
    }

    /// « 13 déc. 2026 »
    static func mediumDay(_ day: String?) -> String {
        guard let date = date(day) else { return day ?? "" }
        return medium.string(from: date)
    }

    /// « dim. 13 décembre 2026 »
    static func longDay(_ day: String?) -> String {
        guard let date = date(day) else { return day ?? "" }
        return full.string(from: date)
    }

    /// Période d'un tournoi : « 7–13 déc. » ou « 30 nov. – 2 déc. ».
    static func range(_ start: String?, _ end: String?) -> String {
        guard let first = date(start) else { return shortDay(end) }
        guard let last = date(end), last != first else { return dayMonth.string(from: first) }
        let calendar = Calendar(identifier: .gregorian)
        var utc = calendar
        utc.timeZone = TimeZone(identifier: "UTC")!
        if utc.component(.month, from: first) == utc.component(.month, from: last) {
            if AppLanguage.current != .french {
                return "\(dayMonth.string(from: first))–\(dayOnly.string(from: last))"
            }
            return "\(dayOnly.string(from: first))–\(dayMonth.string(from: last))"
        }
        return "\(dayMonth.string(from: first)) – \(dayMonth.string(from: last))"
    }

    private static var monthOnly: DateFormatter { display("MMM") }

    /// Mois du bloc calendrier : « DÉC. » ou « NOV.–DÉC. ».
    static func monthLabel(_ start: String?, _ end: String?) -> String {
        guard let first = date(start) else { return "" }
        let firstMonth = monthOnly.string(from: first)
        guard let last = date(end) else { return firstMonth }
        let lastMonth = monthOnly.string(from: last)
        return lastMonth == firstMonth ? firstMonth : "\(firstMonth)–\(lastMonth)"
    }

    /// Jours du bloc calendrier : « 13 » ou « 7–13 ».
    static func dayLabel(_ start: String?, _ end: String?) -> String {
        guard let first = date(start) else { return "—" }
        // Le bloc montre déjà le mois. Garder les chiffres seuls pour que « 22–24 » tienne
        // aussi en chinois, où le format de jour isolé ajoute normalement le suffixe 日.
        func digits(_ date: Date) -> String {
            dayOnly.string(from: date).filter(\.isNumber)
        }
        let firstDay = digits(first)
        guard let last = date(end), last != first else { return firstDay }
        return "\(firstDay)–\(digits(last))"
    }

    /// Horodatage serveur (UTC) en heure locale de l'appareil.
    static func moment(_ value: String?) -> String? {
        guard let value else { return nil }
        guard let date = stamp.date(from: value) ?? stampPlain.date(from: value) else { return nil }
        return momentFormatter.string(from: date)
    }

    /// Prénom et nom de famille. « Nom, Prénom » est aussi reconnu.
    static func nameParts(_ name: String) -> (given: String, family: String) {
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let comma = clean.firstIndex(of: ",") {
            let family = clean[..<comma].trimmingCharacters(in: .whitespaces)
            let given = clean[clean.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            return (given, family)
        }
        guard let space = clean.lastIndex(of: " ") else { return ("", clean) }
        return (String(clean[..<space]), String(clean[clean.index(after: space)...]))
    }

    /// Cote arrondie à l'unité, avec séparateur de milliers local.
    static func rating(_ value: Double) -> String {
        value.rounded().formatted(.number.locale(AppLanguage.current.locale).precision(.fractionLength(0)))
    }

    /// Libellé lisible d'une discipline, d'après le classement du backend.
    static func discipline(kind: String?, gender: String?, age: String?, raw: String?) -> String {
        var label: String
        switch (kind, gender) {
        case ("singles", "men"): label = AppLanguage.string("discipline.ms")
        case ("singles", "women"): label = AppLanguage.string("discipline.ws")
        case ("singles", _): label = AppLanguage.string("discipline.singles")
        case ("doubles", "men"): label = AppLanguage.string("discipline.md")
        case ("doubles", "women"): label = AppLanguage.string("discipline.wd")
        case ("doubles", _): label = AppLanguage.string("discipline.doubles")
        case ("mixed", _): label = AppLanguage.string("discipline.xd")
        default: label = raw ?? AppLanguage.string("discipline.unknown")
        }
        if let age, !age.isEmpty { label += " · \(age)" }
        return label
    }

    static func pool(_ pool: String) -> String {
        switch pool {
        case "singles": return AppLanguage.string("pool.singles")
        case "doubles": return AppLanguage.string("pool.doubles")
        case "mixed": return AppLanguage.string("pool.mixed")
        default: return pool
        }
    }

    /// Manches au format « 21-18 · 19-21 · 21-15 ».
    static func games(_ games: [[Int]]) -> String {
        games.filter { $0.count == 2 }.map { "\($0[0])-\($0[1])" }.joined(separator: " · ")
    }
}
