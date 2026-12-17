import Foundation
import SwiftUI

// Compte et mode d'utilisation. Le mode choisi à l'accueil décide de ce que l'app montre
// (espace photographe, favoris, fiche du joueur). Les droits réels restent vérifiés par le
// serveur à chaque appel : l'app ne déduit jamais un droit du mode affiché.

/// Les trois modes avec compte. L'invité n'a pas de compte.
enum AccountMode: String, CaseIterable, Identifiable, Sendable {
    case athlete, follower, photographer

    var id: String { rawValue }
}

/// Coach et parent sont deux rôles distincts dans le backend, réunis sous une seule carte.
enum FollowerRole: String, CaseIterable, Sendable {
    case parent, coach
}

/// Déclaration demandée avant le courriel (étape 2 du backend) : âge, province et
/// compréhension. Le serveur ne garde que la catégorie de majorité, la langue et l'heure.
struct Eligibility: Codable, Sendable, Equatable {
    static let minimumAge = 14

    var age: Int?
    var province: String?
    var understood = false

    var isOldEnough: Bool { (age ?? 0) >= Self.minimumAge }
    var isValid: Bool {
        guard let age, let province else { return false }
        return (Self.minimumAge...120).contains(age) && Province.codes.contains(province) && understood
    }
}

/// Inscription en attente entre la création du compte et la première connexion (après la
/// confirmation du courriel). Gardée sur l'appareil, effacée dès `bcr_onboard_v1`.
private struct PendingOnboarding: Codable {
    var mode: String
    var follower: String?
    var eligibility: Eligibility
}

/// Étape suivante après une connexion.
enum AccountNextStep: Sendable {
    case eligibility, claim, contract, done
}

/// Réponse de `bcr_claim_profile_v1`.
struct ClaimResult: Decodable, Sendable {
    let idBcr: String?
    let status: String?
}

/// Réponse de `bcr_contract_v1`.
struct ContractText: Decodable, Sendable {
    let version: String
    let body: String?
    let publishedAt: String?
}

@MainActor
final class AccountStore: ObservableObject {
    static let shared = AccountStore()

    enum Entry: String { case guest, account }

    /// `nil` : l'accueil de connexion s'affiche avant l'app.
    @Published private(set) var entry: Entry?
    @Published private(set) var signedIn = false
    @Published private(set) var me: SessionState?
    @Published private(set) var mode: AccountMode?
    @Published private(set) var follower: FollowerRole?

    private let defaults = UserDefaults.standard
    private enum Key {
        static let entry = "bcr.entry"
        static let mode = "bcr.mode"
        static let follower = "bcr.follower"
        static let pending = "bcr.pending"
    }

    private init() {
        entry = defaults.string(forKey: Key.entry).flatMap(Entry.init(rawValue:))
        mode = defaults.string(forKey: Key.mode).flatMap(AccountMode.init(rawValue:))
        follower = defaults.string(forKey: Key.follower).flatMap(FollowerRole.init(rawValue:))
        #if DEBUG
        // Captures de contrôle : `-BCRTab …` ouvre l'app sans passer par l'accueil.
        if entry == nil, defaults.string(forKey: "BCRTab") != nil { entry = .guest }
        if defaults.string(forKey: "BCRWelcome") != nil { entry = nil }
        #endif
    }

    // MARK: Ce que l'app montre

    var isPhotographer: Bool { signedIn && mode == .photographer }
    var isFollower: Bool { signedIn && mode == .follower }
    var isAthlete: Bool { signedIn && mode == .athlete }
    /// Compte administrateur (rôle `admin` donné par le serveur), quel que soit le mode affiché :
    /// ouvre l'administration des annonces. Le serveur revérifie le rôle à chaque appel.
    var isAdmin: Bool { signedIn && (me?.roles ?? []).contains("admin") }

    /// Fiche gérée par le compte (`athlete_id`), si le serveur la donne.
    var ownProfile: String? { isAthlete ? me?.athleteId : nil }

    // MARK: Lancement

    /// Au lancement : session du trousseau, puis état du compte.
    func start() async {
        signedIn = await AuthVault.shared.isSignedIn
        if !signedIn, entry == .account { entry = nil }
        await refreshMe()
    }

    func refreshMe() async {
        do {
            let state: SessionState = try await BCRClient.shared.call("bcr_me_v1")
            me = state
            if signedIn, state.state == "guest" { sessionEnded() }
        } catch let error as BCRError where error.code == "session_required" || error == .http(401) {
            sessionEnded()
        } catch {
            // Sans réponse, l'écran garde le dernier état connu.
        }
    }

    // MARK: Accueil

    func continueAsGuest() {
        setEntry(.guest)
    }

    /// Rouvre l'accueil, par exemple depuis Ma fiche pour un invité.
    func showWelcome() {
        setEntry(nil)
    }

    /// Fin de l'accueil pour un compte.
    func finish() {
        setEntry(.account)
    }

    // MARK: Compte

    func signUp(email: String, password: String, mode: AccountMode, follower: FollowerRole,
                eligibility: Eligibility) async throws {
        try await AuthAPI.shared.signUp(email: email, password: password)
        let pending = PendingOnboarding(mode: mode.rawValue,
                                        follower: mode == .follower ? follower.rawValue : nil,
                                        eligibility: eligibility)
        defaults.set(try? JSONEncoder().encode(pending), forKey: Key.pending)
    }

    /// Connexion, puis inscription BCR si elle manque, puis le rôle du mode choisi.
    func signIn(email: String, password: String, mode: AccountMode,
                follower: FollowerRole) async throws -> AccountNextStep {
        let session = try await AuthAPI.shared.signIn(email: email, password: password)
        await AuthVault.shared.store(session)
        signedIn = true
        setMode(mode, follower: follower)
        let state: SessionState = try await BCRClient.shared.call("bcr_me_v1")
        me = state
        if state.state == "onboarding" {
            guard let pending = pendingOnboarding else { return .eligibility }
            return try await onboard(pending.eligibility)
        }
        return try await applyMode()
    }

    /// Changement de mode d'un compte déjà connecté, depuis l'accueil.
    func switchMode(_ mode: AccountMode, follower: FollowerRole) async throws -> AccountNextStep {
        setMode(mode, follower: follower)
        let state: SessionState = try await BCRClient.shared.call("bcr_me_v1")
        me = state
        if state.state == "onboarding" {
            guard let pending = pendingOnboarding else { return .eligibility }
            return try await onboard(pending.eligibility)
        }
        return try await applyMode()
    }

    /// `bcr_onboard_v1` avec le rôle du mode. Un photographe commence sans rôle : la
    /// signature du contrat l'ajoute.
    func onboard(_ eligibility: Eligibility) async throws -> AccountNextStep {
        let roles: [JSONValue]
        switch mode ?? .athlete {
        case .athlete: roles = ["athlete"]
        case .follower: roles = [.string((follower ?? .parent).rawValue)]
        case .photographer: roles = []
        }
        let locale = (Locale.preferredLanguages.first ?? "fr").hasPrefix("en") ? "en" : "fr"
        let state: SessionState = try await BCRClient.shared.call("bcr_onboard_v1", [
            "p_roles": .array(roles),
            "p_locale": .string(locale),
            "p_age": .int(eligibility.age ?? 0),
            "p_province": .optional(eligibility.province),
            "p_understood": .bool(eligibility.understood),
        ])
        me = state
        defaults.removeObject(forKey: Key.pending)
        return nextStep()
    }

    /// Compte déjà inscrit : ajoute au besoin le rôle du mode choisi et le rend actif.
    private func applyMode() async throws -> AccountNextStep {
        guard let mode, let state = me else { return .done }
        let role: String
        switch mode {
        case .athlete: role = "athlete"
        case .follower: role = (follower ?? .parent).rawValue
        case .photographer:
            guard state.roles?.contains("photographer") == true else { return .contract }
            role = "photographer"
        }
        if state.roles?.contains(role) != true {
            let added: SessionState = try await BCRClient.shared.call("bcr_add_role_v1", ["p_role": .string(role)])
            me = added
        }
        if me?.activeRole != role {
            let switched: SessionState = try await BCRClient.shared.call("bcr_switch_role_v1", ["p_role": .string(role)])
            me = switched
        }
        return nextStep()
    }

    private func nextStep() -> AccountNextStep {
        switch mode {
        case .athlete: me?.athleteId == nil ? .claim : .done
        case .photographer: me?.contractAccepted == true ? .done : .contract
        case .follower, .none: .done
        }
    }

    /// Association de la fiche : nom complet et numéro de membre Badminton Canada.
    func claim(name: String, member: String) async throws {
        let _: ClaimResult = try await BCRClient.shared.call("bcr_claim_profile_v1", [
            "p_name": .string(name), "p_member": .string(member),
        ])
        await refreshMe()
    }

    func contract() async throws -> ContractText {
        try await BCRClient.shared.call("bcr_contract_v1")
    }

    func acceptContract(_ version: String) async throws {
        let state: SessionState = try await BCRClient.shared.call("bcr_accept_contract_v1", [
            "p_version": .string(version), "p_checked": .bool(true),
        ])
        me = state
    }

    func signOut() async {
        await AuthVault.shared.clear()
        resetAccount()
    }

    /// Session refusée ou expirée : retour à l'accueil, sans message technique.
    func sessionEnded() {
        resetAccount()
    }

    // MARK: Privé

    private var pendingOnboarding: PendingOnboarding? {
        defaults.data(forKey: Key.pending).flatMap { try? JSONDecoder().decode(PendingOnboarding.self, from: $0) }
    }

    private func resetAccount() {
        signedIn = false
        me = nil
        setMode(nil, follower: nil)
        FavoritesStore.shared.clear()
        setEntry(nil)
    }

    private func setMode(_ mode: AccountMode?, follower: FollowerRole?) {
        self.mode = mode
        self.follower = mode == .follower ? follower : nil
        defaults.set(mode?.rawValue, forKey: Key.mode)
        defaults.set(self.follower?.rawValue, forKey: Key.follower)
    }

    private func setEntry(_ entry: Entry?) {
        self.entry = entry
        defaults.set(entry?.rawValue, forKey: Key.entry)
    }
}

/// Favoris des coachs et des parents, gardés sur cet appareil. Le backend a la table des
/// favoris mais pas encore de fonction pour les lire ou les écrire depuis l'app.
@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    struct Player: Codable, Hashable, Identifiable, Sendable {
        let id: String
        let name: String
    }

    @Published private(set) var players: [Player] = []
    private let key = "bcr.favorites"

    private init() {
        players = UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode([Player].self, from: $0) } ?? []
    }

    func contains(_ id: String) -> Bool { players.contains { $0.id == id } }

    func toggle(id: String, name: String) {
        if contains(id) {
            players.removeAll { $0.id == id }
        } else {
            players.append(Player(id: id, name: name))
        }
        save()
    }

    func clear() {
        players = []
        UserDefaults.standard.removeObject(forKey: key)
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(players), forKey: key)
    }
}

/// Provinces et territoires (codes du backend) et leurs noms dans la langue de l'app.
enum Province {
    static let codes = ["QC", "ON", "BC", "AB", "MB", "SK", "NS", "NB", "NL", "PE", "YT", "NT", "NU"]

    /// Nom complet traduit. La clé est construite en `String` : une interpolation dans un
    /// `LocalizedStringKey` chercherait la clé de format « province.%@ », qui n'existe pas.
    static func name(_ code: String) -> String {
        Bundle.main.localizedString(forKey: "province.\(code)", value: code, table: nil)
    }

    /// Ordre alphabétique des noms dans la langue de l'app.
    static func sorted(_ codes: [String]) -> [String] {
        codes.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }
}
