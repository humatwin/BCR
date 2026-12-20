import Foundation

// Divisions et jalons de la cote BCR (backend, migration 22, « divisions-v1 »).
// Les seuils et les noms viennent du serveur : l'app ne garde que le palier (`tier`, 1 à 6)
// pour la couleur et la marque. Rien n'est calculé ici qui ne soit déjà dans les réponses.

/// Nom donné par le serveur en français et en anglais, affiché dans la langue de l'app.
struct LocalizedName: Decodable, Sendable, Hashable {
    let fr: String?
    let en: String?

    /// Langue de l'interface (celle de l'app, pas forcément celle de l'appareil).
    static var prefersEnglish: Bool { AppLanguage.current.serverCode == "en" }

    func text() -> String {
        let language = AppLanguage.current
        if language == .mandarin {
            switch en ?? fr {
            case "Bronze": return "青铜"
            case "Silver", "Argent": return "白银"
            case "Gold", "Or": return "黄金"
            case "Platinum", "Platine": return "铂金"
            case "Diamond", "Diamant": return "钻石"
            case "Elite", "Élite": return "精英"
            default: break
            }
        }
        return text(english: language.serverCode == "en")
    }

    func text(english: Bool) -> String {
        (english ? en ?? fr : fr ?? en) ?? ""
    }
}

/// Division d'une cote établie, présente dans la fiche, les classements et « Ma position ».
/// `nil` sans division : moins de 15 matchs dans la discipline, ou Général BCR.
struct Division: Decodable, Sendable, Hashable {
    struct Next: Decodable, Sendable, Hashable {
        let tier: Int
        let name: LocalizedName
        let minRating: Int
        let pointsToGo: Int
    }

    let version: String?
    let tier: Int
    let name: LocalizedName
    /// Seuil d'entrée du palier, `nil` en Bronze.
    let minRating: Int?
    /// Cote entière comparée aux seuils (la cote affichée, arrondie).
    let rating: Int?
    /// On descend si la cote passe sous cette valeur (tampon de 25 points), `nil` en Bronze.
    let demotionBelow: Int?
    /// Lundi de la première semaine de la série actuelle dans ce palier.
    let since: String?
    /// Palier suivant, `nil` en Élite.
    let next: Next?

    /// Avancement de 0 à 1 entre le seuil du palier et celui du suivant. Bronze part de 1 250
    /// pour l'affichage seulement (pas de seuil bas côté serveur). Élite : 1.
    var progress: Double {
        guard let next else { return 1 }
        let current = Double(rating ?? next.minRating - next.pointsToGo)
        let floor = Double(minRating ?? 1250)
        let span = Double(next.minRating) - floor
        guard span > 0 else { return 0 }
        return min(max((current - floor) / span, 0), 1)
    }
}

/// Un palier réduit, dans un jalon de division.
struct DivisionTier: Decodable, Sendable, Hashable {
    let tier: Int
    let name: LocalizedName
}

/// Jalon sportif réel, calculé par le serveur une seule fois (`bcr_player_milestones_v1`).
struct Milestone: Decodable, Sendable, Hashable {
    /// division_first, division_up, personal_best, top_100, top_50, top_10 ou number_1.
    let pool: String
    let kind: String
    let version: String?
    let week: String
    let title: LocalizedName
    let division: DivisionTier?
    let rating: Double?
    let rank: Int?
    let board: String?

    var id: String { "\(pool)-\(kind)-\(version ?? "")-\(week)" }

    var isRank: Bool { ["number_1", "top_10", "top_50", "top_100"].contains(kind) }

    /// Une même semaine peut faire entrer d'un coup dans le top 100 et le top 50 (même rang) :
    /// on ne garde que le meilleur seuil par discipline, liste et semaine. Le serveur range déjà
    /// les jalons d'une semaine du N° 1 au top 100 ; l'ordre est conservé.
    static func collapsingRanks(_ items: [Milestone]) -> [Milestone] {
        let order = ["number_1", "top_10", "top_50", "top_100"]
        var best: [String: Milestone] = [:]
        for item in items where item.isRank {
            let key = "\(item.pool)-\(item.board ?? "")-\(item.week)"
            if let kept = best[key],
               (order.firstIndex(of: kept.kind) ?? 9) <= (order.firstIndex(of: item.kind) ?? 9) { continue }
            best[key] = item
        }
        return items.filter { item in
            guard item.isRank else { return true }
            return best["\(item.pool)-\(item.board ?? "")-\(item.week)"]?.id == item.id
        }
    }

    /// Symbole discret par type de jalon : pas de badge ni d'illustration.
    var symbol: String {
        switch kind {
        case "division_first", "division_up": "shield.fill"
        case "personal_best": "arrow.up.right"
        case "number_1": "1.circle.fill"
        default: "list.number"
        }
    }
}

struct MilestonesPage: Decodable, Sendable {
    let total: Int?
    let nextOffset: Int?
    let items: [Milestone]
}

/// Une valeur hebdomadaire de la cote d'une discipline, tirée de la chronologie publique.
struct RatingPoint: Sendable, Hashable, Identifiable {
    let week: String
    let date: Date
    let rating: Double
    let provisional: Bool

    var id: String { week }
}

/// Historique de la cote par discipline et effet d'une semaine de tournoi. La cote Glicko-2 se
/// calcule par semaine : il n'existe pas de gain par match, seulement l'avant et l'après d'une semaine.
enum RatingHistory {
    /// Points d'une discipline, du plus ancien au plus récent, un par semaine.
    static func points(_ entries: [TimelineEntry], pool: String) -> [RatingPoint] {
        var byWeek: [String: RatingPoint] = [:]
        for entry in entries {
            guard case .rating(let row) = entry, row.pool == pool else { continue }
            let week = String(row.week.prefix(10))
            guard let date = civil(week) else { continue }
            byWeek[week] = RatingPoint(week: week, date: date, rating: row.rating, provisional: row.provisional == true)
        }
        return byWeek.values.sorted { $0.week < $1.week }
    }

    /// Cote avant et après la ou les semaines d'un tournoi, pour une discipline.
    /// `nil` s'il manque l'une des deux valeurs : jamais d'écart deviné.
    static func effect(points: [RatingPoint], firstDay: String, lastDay: String) -> (before: Double, after: Double)? {
        guard let firstWeek = monday(of: firstDay), let lastWeek = monday(of: lastDay),
              let after = points.last(where: { $0.week >= firstWeek && $0.week <= lastWeek }),
              let before = points.last(where: { $0.week < firstWeek }) else { return nil }
        return (before.rating, after.rating)
    }

    /// Lundi (AAAA-MM-JJ) de la semaine d'un jour civil, comme les périodes Glicko-2 (lundi au dimanche).
    static func monday(of day: String) -> String? {
        guard let date = civil(day) else { return nil }
        let calendar = utcCalendar
        let weekday = calendar.component(.weekday, from: date) // 1 = dimanche
        let back = (weekday + 5) % 7
        guard let start = calendar.date(byAdding: .day, value: -back, to: date) else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: start)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func civil(_ day: String) -> Date? {
        let parts = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return utcCalendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }
}
