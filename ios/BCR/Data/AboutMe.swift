import Foundation

/// « À propos » d'une fiche, rempli par l'athlète (migration 41) : âge, ville, début au badminton,
/// idole et style de jeu. L'âge est gardé par l'année de naissance (`birth_year`) pour rester
/// juste d'une année à l'autre. Les règles reprennent celles du serveur (`valid_profile_patch`).
struct AboutMe: Equatable, Sendable {
    var age: Int?
    var city = ""
    var playingSince: Int?
    var idol = ""
    var playStyle = ""

    static let ages = 5...100
    static let idolLimit = 80
    static let textLimit = 120

    /// Année civile en cours, heure de Montréal, comme le serveur.
    static func currentYear(_ now: Date = Date()) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        return calendar.component(.year, from: now)
    }

    /// Années proposées pour « Je joue depuis », de la plus récente à 1950.
    static func startYears(_ now: Date = Date()) -> [Int] {
        Array((1950...currentYear(now)).reversed())
    }

    init(age: Int? = nil, city: String = "", playingSince: Int? = nil, idol: String = "", playStyle: String = "") {
        self.age = age
        self.city = city
        self.playingSince = playingSince
        self.idol = idol
        self.playStyle = playStyle
    }

    init(_ fields: ProfileFields?, now: Date = Date()) {
        self.init(age: fields?.birthYear.map { Self.currentYear(now) - $0 },
                  city: fields?.city ?? "", playingSince: fields?.playingSince,
                  idol: fields?.idol ?? "", playStyle: fields?.playStyle ?? "")
    }

    /// Vrai si chaque valeur respecte les limites du serveur.
    var isValid: Bool {
        (age.map { Self.ages.contains($0) } ?? true)
            && (playingSince.map { (1950...Self.currentYear()).contains($0) } ?? true)
            && Self.clean(city).count <= Self.textLimit
            && Self.clean(idol).count <= Self.idolLimit
            && Self.clean(playStyle).count <= Self.textLimit
            && [city, idol, playStyle].allSatisfy { !$0.contains("<") && !$0.contains(">") }
    }

    var isEmpty: Bool { Self(normalizing: self) == AboutMe() }

    /// Changements à envoyer à `bcr_update_profile_v1` : seulement les champs modifiés, `null`
    /// pour un champ vidé. Vide si rien n'a changé.
    func patch(from original: AboutMe, now: Date = Date()) -> [String: JSONValue] {
        let new = Self(normalizing: self), old = Self(normalizing: original)
        var patch: [String: JSONValue] = [:]
        if new.age != old.age {
            patch["birth_year"] = new.age.map { .int(Self.currentYear(now) - $0) } ?? .null
        }
        if new.playingSince != old.playingSince { patch["playing_since"] = new.playingSince.map(JSONValue.int) ?? .null }
        if new.city != old.city { patch["city"] = new.city.isEmpty ? .null : .string(new.city) }
        if new.idol != old.idol { patch["idol"] = new.idol.isEmpty ? .null : .string(new.idol) }
        if new.playStyle != old.playStyle { patch["play_style"] = new.playStyle.isEmpty ? .null : .string(new.playStyle) }
        return patch
    }

    private init(normalizing value: AboutMe) {
        self.init(age: value.age, city: Self.clean(value.city), playingSince: value.playingSince,
                  idol: Self.clean(value.idol), playStyle: Self.clean(value.playStyle))
    }

    /// Espaces de bord retirés, retours à la ligne et espaces répétés ramenés à un seul espace :
    /// le serveur refuse les caractères de contrôle et les espaces de bord.
    static func clean(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }
}

/// Réponse de `bcr_profile_v1` lue pour sa propre fiche : champs et révision.
private struct OwnProfile: Decodable, Sendable {
    let fields: ProfileFields?
    let revision: Int?
}

/// Réponse de `bcr_update_profile_v1`.
private struct ProfileUpdate: Decodable, Sendable {
    let revision: Int?
}

/// Lecture et enregistrement du questionnaire de sa propre fiche.
@MainActor
final class AboutMeStore: ObservableObject {
    /// Publiée après un enregistrement, pour relire la fiche affichée.
    static let saved = Notification.Name("bcr.aboutMe.saved")

    @Published var draft = AboutMe()
    @Published private(set) var phase = LoadPhase.idle
    @Published private(set) var saving = false
    @Published var failure: String?

    let playerID: String
    private var original = AboutMe()
    private var revision = 0

    init(playerID: String, suggestedAge: Int? = nil) {
        self.playerID = playerID
        draft.age = suggestedAge.flatMap { AboutMe.ages.contains($0) ? $0 : nil }
    }

    var hasChanges: Bool { !draft.patch(from: original).isEmpty }

    func loadIfNeeded() async {
        if phase == .idle { await load() }
    }

    func load() async {
        phase = .loading
        do {
            let profile: OwnProfile = try await BCRClient.shared.call("bcr_profile_v1", ["p_player": .string(playerID)])
            revision = profile.revision ?? 0
            let suggested = draft.age
            original = AboutMe(profile.fields)
            draft = original
            // L'âge donné à l'inscription sert de point de départ s'il n'est pas encore rempli.
            if draft.age == nil { draft.age = suggested }
            phase = .loaded
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = .failed(BCRError.from(error).text)
        }
    }

    /// Vrai une fois enregistré (ou s'il n'y avait rien à enregistrer).
    func save() async -> Bool {
        let patch = draft.patch(from: original)
        guard !patch.isEmpty else { return true }
        guard draft.isValid else {
            failure = AppLanguage.string("about.invalid")
            return false
        }
        saving = true
        failure = nil
        defer { saving = false }
        do {
            let result: ProfileUpdate = try await BCRClient.shared.call("bcr_update_profile_v1", [
                "p_player": .string(playerID), "p_patch": .object(patch), "p_revision": .int(revision),
            ])
            revision = result.revision ?? revision + 1
            original = draft
            NotificationCenter.default.post(name: Self.saved, object: playerID)
            return true
        } catch {
            let refusal = BCRError.from(error)
            if refusal.code == "conflict" {
                // Modifiée ailleurs entre-temps : on relit, la saisie en cours est gardée.
                let typed = draft
                await load()
                draft = typed
            }
            failure = refusal.text
            return false
        }
    }
}
