import StoreKit
import UIKit

/// Demande de note de l'App Store, seulement après un moment heureux : un partage terminé ou une
/// cote qui vient de monter. Apple décide ensuite d'afficher ou non la fenêtre (trois fois par an
/// au plus). On ne demande jamais d'abord si la personne aime l'app : Apple l'interdit.
@MainActor
final class ReviewPrompt {
    static let shared = ReviewPrompt()

    private enum Key {
        static let days = "reviewOpenDays"
        static let lastDay = "reviewLastOpenDay"
        static let version = "reviewLastVersion"
        static let asked = "reviewLastAsk"
        static let player = "reviewRatingPlayer"
        static let ratings = "reviewRatings"
        static let rose = "reviewRatingRose"
    }

    nonisolated static let minimumDays = 3
    nonisolated static let minimumGap: TimeInterval = 120 * 24 * 3600

    private let defaults: UserDefaults
    private let version: String

    init(defaults: UserDefaults = .standard,
         version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") {
        self.defaults = defaults
        self.version = version
    }

    /// Trois jours d'utilisation, une demande par version et quatre mois entre deux demandes.
    nonisolated static func allowed(days: Int, version: String, lastVersion: String?, lastAsk: Date?, now: Date) -> Bool {
        guard days >= minimumDays, version != lastVersion else { return false }
        guard let lastAsk else { return true }
        return now.timeIntervalSince(lastAsk) >= minimumGap
    }

    func isAllowed(now: Date = Date()) -> Bool {
        Self.allowed(days: defaults.integer(forKey: Key.days), version: version,
                     lastVersion: defaults.string(forKey: Key.version),
                     lastAsk: defaults.object(forKey: Key.asked) as? Date, now: now)
    }

    /// Compte les jours distincts où l'app est ouverte.
    func recordOpening(now: Date = Date()) {
        let day = Calendar.current.startOfDay(for: now)
        guard defaults.object(forKey: Key.lastDay) as? Date != day else { return }
        defaults.set(day, forKey: Key.lastDay)
        defaults.set(defaults.integer(forKey: Key.days) + 1, forKey: Key.days)
    }

    /// Compare les cotes établies du titulaire à celles de la dernière lecture. Une hausse reste en
    /// attente jusqu'à l'ouverture de sa fiche ; un changement sans hausse l'annule.
    func recordRatings(_ ratings: [PlayerRating], player: String) {
        let current = Dictionary(ratings.filter { !$0.isProvisional }.map { ($0.pool, $0.rating.rounded()) },
                                 uniquingKeysWith: { first, _ in first })
        let previous = defaults.string(forKey: Key.player) == player
            ? defaults.dictionary(forKey: Key.ratings) as? [String: Double] ?? [:] : [:]
        if defaults.string(forKey: Key.player) != player { defaults.set(false, forKey: Key.rose) }
        let changes = current.compactMap { pool, value in previous[pool].map { value - $0 } }.filter { $0 != 0 }
        if !changes.isEmpty { defaults.set(changes.contains { $0 > 0 }, forKey: Key.rose) }
        defaults.set(player, forKey: Key.player)
        defaults.set(current, forKey: Key.ratings)
    }

    var ratingRose: Bool { defaults.bool(forKey: Key.rose) }

    /// Le titulaire regarde sa fiche après une hausse.
    func askAfterRise() {
        guard ratingRose else { return }
        ask()
    }

    /// Demande la note si c'est permis. Rien par-dessus une autre feuille : l'occasion reste ouverte.
    func ask(now: Date = Date()) {
        guard isAllowed(now: now),
              let scene = UIApplication.shared.connectedScenes
                  .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              scene.keyWindow?.rootViewController?.presentedViewController == nil else { return }
        recordAsk(now: now)
        AppStore.requestReview(in: scene)
    }

    func recordAsk(now: Date = Date()) {
        defaults.set(version, forKey: Key.version)
        defaults.set(now, forKey: Key.asked)
        defaults.set(false, forKey: Key.rose)
    }
}
