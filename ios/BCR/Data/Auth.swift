import Foundation
import Security

// Connexion par courriel et mot de passe avec Supabase Auth, sur le staging seulement.
// Aucune dépendance : appels REST `/auth/v1/*` avec la clé publiable. La session (jetons)
// est gardée dans le trousseau de l'appareil, jamais dans les réglages ni dans les journaux.

/// Jetons d'une session Supabase.
struct AuthSession: Codable, Sendable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date

    /// Clé du rangement local uniquement. Les droits sont toujours vérifiés par le serveur.
    static func subject(in jwt: String) -> UUID? {
        let fields = jwt.split(separator: ".")
        guard fields.count == 3 else { return nil }
        var encoded = String(fields[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while !encoded.count.isMultiple(of: 4) { encoded.append("=") }
        guard let data = Data(base64Encoded: encoded),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sub = json["sub"] as? String, let id = UUID(uuidString: sub) else { return nil }
        return id
    }
}

/// Refus de Supabase Auth, traduits pour l'écran. Les messages techniques ne s'affichent jamais.
enum AuthFailure: Error, Sendable, Equatable {
    case invalidCredentials
    case emailNotConfirmed
    case weakPassword
    case samePassword
    case invalidCode
    case invalidEmail
    case rateLimited
    case signupClosed
    case sessionEnded
    case offline
    case unavailable

    var text: String {
        switch self {
        case .invalidCredentials: AppLanguage.string("auth.error.credentials")
        case .emailNotConfirmed: AppLanguage.string("auth.error.unconfirmed")
        case .weakPassword: AppLanguage.string("auth.error.weak")
        case .samePassword: AppLanguage.string("error.generic")
        case .invalidCode: AppLanguage.string("auth.error.code")
        case .invalidEmail: AppLanguage.string("auth.error.email")
        case .rateLimited: AppLanguage.string("auth.error.rate")
        case .signupClosed: AppLanguage.string("auth.error.closed")
        case .sessionEnded: AppLanguage.string("auth.error.ended")
        case .offline: AppLanguage.string("error.offline")
        case .unavailable: AppLanguage.string("error.generic")
        }
    }
}

/// Règles du mot de passe : 8 caractères au minimum (choix du propriétaire, 2026-12-16 ; plus
/// court que les 12 de l'adaptateur Node du backend, qui n'est pas utilisé par l'app) et
/// 72 octets au maximum (limite de Supabase Auth).
enum PasswordRule {
    static let minimum = 8
    static let maximumBytes = 72

    static func isValid(_ password: String) -> Bool {
        password.count >= minimum && password.utf8.count <= maximumBytes
    }
}

/// Contrôle léger de l'adresse avant l'envoi. Le serveur décide ensuite.
enum EmailRule {
    static func trimmed(_ email: String) -> String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func isPlausible(_ email: String) -> Bool {
        let value = trimmed(email)
        return value.contains("@") && value.count >= 5
    }

    private static let common = ["gmail.com", "hotmail.com", "hotmail.ca", "hotmail.fr", "outlook.com", "outlook.fr",
                                 "live.ca", "live.com", "icloud.com", "yahoo.com", "yahoo.ca", "yahoo.fr",
                                 "videotron.ca"]
    /// Vrais services à une lettre d'un domaine courant : jamais corrigés.
    private static let genuine = ["mail.com", "ymail.com", "email.com"]

    /// Adresse probable quand le domaine a une seule faute de frappe (« outook.com »). Le courriel de
    /// confirmation partirait sinon vers une boîte qui n'existe pas. C'est une suggestion, jamais un refus.
    static func suggestion(for email: String) -> String? {
        let value = trimmed(email)
        guard let at = value.lastIndex(of: "@") else { return nil }
        let domain = value[value.index(after: at)...].lowercased()
        guard !common.contains(domain), !genuine.contains(domain),
              let match = common.first(where: { isOneTypo(domain, $0) }) else { return nil }
        return String(value[...at]) + match
    }

    /// Une lettre ajoutée, oubliée, remplacée, ou deux lettres voisines inversées.
    private static func isOneTypo(_ typed: String, _ expected: String) -> Bool {
        let a = Array(typed), b = Array(expected)
        guard abs(a.count - b.count) <= 1 else { return false }
        var start = 0
        while start < min(a.count, b.count), a[start] == b[start] { start += 1 }
        var end = 0
        while end < min(a.count, b.count) - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        let left = Array(a[start..<(a.count - end)]), right = Array(b[start..<(b.count - end)])
        if left.count <= 1, right.count <= 1 { return true }
        return left.count == 2 && right.count == 2 && left[0] == right[1] && left[1] == right[0]
    }
}

/// Code reçu par courriel : 6 à 10 chiffres selon le réglage de Supabase Auth.
enum RecoveryCode {
    static func cleaned(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(10))
    }

    static func isComplete(_ code: String) -> Bool { code == cleaned(code) && code.count >= 6 }
}

/// Appels REST à Supabase Auth.
struct AuthAPI: Sendable {
    static let shared = AuthAPI()

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresIn: Double
    }

    private struct ErrorBody: Decodable {
        let errorCode: String?
        let error: String?
        let msg: String?
    }

    /// Crée le compte. Supabase envoie le courriel de confirmation ; aucune session n'est
    /// ouverte avant la confirmation. Une adresse déjà inscrite répond pareil (aucune divulgation).
    func signUp(email: String, password: String) async throws {
        _ = try await send("auth/v1/signup", body: ["email": email, "password": password])
    }

    /// Renvoie le lien de confirmation. Une adresse déjà confirmée ou sans compte répond pareil
    /// (aucune divulgation) et ne reçoit rien. Supabase impose un délai entre deux envois.
    func resendConfirmation(email: String) async throws {
        _ = try await send("auth/v1/resend", body: ["type": "signup", "email": email])
    }

    func signIn(email: String, password: String) async throws -> AuthSession {
        let data = try await send("auth/v1/token", query: "grant_type=password",
                                  body: ["email": email, "password": password])
        return try session(from: data)
    }

    func refresh(_ refreshToken: String) async throws -> AuthSession {
        let data = try await send("auth/v1/token", query: "grant_type=refresh_token",
                                  body: ["refresh_token": refreshToken])
        return try session(from: data)
    }

    /// Mot de passe oublié : Supabase envoie un code à usage unique. Une adresse sans compte
    /// répond pareil (aucune divulgation) : l'écran ne doit jamais affirmer que le compte existe.
    func recover(email: String) async throws {
        _ = try await send("auth/v1/recover", body: ["email": email])
    }

    /// Échange le code reçu par courriel contre une session, qui sert à changer le mot de passe.
    func verifyRecovery(email: String, code: String) async throws -> AuthSession {
        let data = try await send("auth/v1/verify", body: ["type": "recovery", "email": email, "token": code])
        return try session(from: data)
    }

    /// Change le mot de passe du compte de cette session. Reprendre le mot de passe actuel
    /// n'est pas une erreur : la personne l'a simplement retrouvé.
    func changePassword(_ password: String, accessToken: String) async throws {
        do {
            _ = try await send("auth/v1/user", method: "PUT", body: ["password": password], bearer: accessToken)
        } catch AuthFailure.samePassword {}
    }

    /// Ferme la session sur cet appareil. Sans réseau, la session locale est quand même effacée.
    func signOut(_ accessToken: String) async {
        _ = try? await send("auth/v1/logout", query: "scope=local", body: [:], bearer: accessToken)
    }

    private func session(from data: Data) throws -> AuthSession {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let token = try? decoder.decode(TokenResponse.self, from: data) else {
            throw AuthFailure.unavailable
        }
        return AuthSession(accessToken: token.accessToken, refreshToken: token.refreshToken,
                           expiresAt: Date().addingTimeInterval(token.expiresIn))
    }

    private func send(_ path: String, method: String = "POST", query: String? = nil, body: [String: String],
                      bearer: String? = nil) async throws -> Data {
        var components = URLComponents(url: BCRConfig.baseURL.appendingPathComponent(path),
                                       resolvingAgainstBaseURL: false)
        components?.percentEncodedQuery = query
        guard let url = components?.url else { throw AuthFailure.unavailable }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(BCRConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw AuthFailure.offline
        }
        guard let http = response as? HTTPURLResponse else { throw AuthFailure.unavailable }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.failure(status: http.statusCode, data: data)
        }
        return data
    }

    /// Codes de Supabase Auth (`error_code`), avec repli sur l'ancien format `error`.
    private static func failure(status: Int, data: Data) -> AuthFailure {
        if status == 429 { return .rateLimited }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let body = try? decoder.decode(ErrorBody.self, from: data)
        switch body?.errorCode ?? body?.error {
        case "invalid_credentials", "invalid_grant": return .invalidCredentials
        case "email_not_confirmed": return .emailNotConfirmed
        case "weak_password": return .weakPassword
        case "same_password": return .samePassword
        case "otp_expired": return .invalidCode
        case "email_address_invalid", "validation_failed": return .invalidEmail
        case "over_email_send_rate_limit", "over_request_rate_limit": return .rateLimited
        case "signup_disabled", "email_provider_disabled": return .signupClosed
        case "refresh_token_not_found", "refresh_token_already_used", "session_not_found",
             "session_expired", "user_not_found":
            return .sessionEnded
        default: return .unavailable
        }
    }
}

/// Trousseau : une seule entrée, propre à cet appareil, lisible après le premier déverrouillage.
enum SessionKeychain {
    private static let service = "ca.bcrapp.auth"
    private static let account = "session"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read() -> AuthSession? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    static func save(_ session: AuthSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        let update: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    @discardableResult
    static func delete() -> Bool {
        let result = SecItemDelete(query as CFDictionary)
        return result == errSecSuccess || result == errSecItemNotFound
    }
}

/// Gardien de la session : fournit un jeton valide aux appels du backend et le renouvelle
/// une minute avant son expiration. Un seul renouvellement à la fois.
actor AuthVault {
    static let shared = AuthVault()

    private var session: AuthSession? = SessionKeychain.read()
    private var refreshing: Task<AuthSession, Error>?

    var localUserID: UUID? { session.flatMap { AuthSession.subject(in: $0.accessToken) } }

    func store(_ new: AuthSession) {
        session = new
        SessionKeychain.save(new)
    }

    /// Efface la session locale et la ferme côté serveur si possible.
    func clear() throws {
        guard SessionKeychain.delete() else { throw AuthFailure.unavailable }
        let token = session?.accessToken
        session = nil
        refreshing?.cancel()
        refreshing = nil
        if let token { Task { await AuthAPI.shared.signOut(token) } }
    }

    /// Jeton à joindre aux appels. `nil` sans session. Si la session est refusée au
    /// renouvellement, elle est effacée et l'app revient à l'accueil de connexion.
    func accessToken() async throws -> String? {
        guard let current = session else { return nil }
        if current.expiresAt.timeIntervalSinceNow > 60 { return current.accessToken }
        let task = refreshing ?? Task { try await AuthAPI.shared.refresh(current.refreshToken) }
        refreshing = task
        defer { if refreshing == task { refreshing = nil } }
        do {
            let renewed = try await task.value
            // Un renouvellement tardif ne doit pas rouvrir le compte qu'on vient de quitter.
            guard session == current || session == renewed else { throw CancellationError() }
            store(renewed)
            return renewed.accessToken
        } catch AuthFailure.sessionEnded, AuthFailure.invalidCredentials {
            guard session == current else { throw CancellationError() }
            // Session révoquée ou expirée côté serveur : on l'efface, sans réessayer.
            session = nil
            SessionKeychain.delete()
            await MainActor.run { AccountStore.shared.sessionEnded() }
            return nil
        } catch AuthFailure.offline {
            throw BCRError.offline
        } catch {
            // Panne passagère : la session est gardée, l'appel échoue et pourra être réessayé.
            throw BCRError.http(503)
        }
    }
}
