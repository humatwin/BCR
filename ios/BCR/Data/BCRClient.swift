import Foundation

// Accès aux fonctions du backend BCR (Supabase de préproduction). En invité, aucun jeton.
// Une fois connecté, le jeton de la session (trousseau) accompagne chaque appel : le serveur
// revérifie lui-même le compte et le rôle à chaque fonction.
enum BCRConfig {
    /// Projet de préproduction (staging). Jamais la production depuis l'app.
    static let baseURL = URL(string: "https://tfhofsevbgrdeypryuqk.supabase.co")!
    /// Clé publiable : conçue pour être embarquée dans une app cliente. Les droits sont
    /// contrôlés côté serveur (RLS et privilèges des fonctions). Aucune clé secrète ici.
    static let publishableKey = "sb_publishable_2V083zJ4EuhMT8MbEJpQCg_Sqj5Ap9M"
}

/// Valeur JSON simple pour les paramètres des fonctions.
enum JSONValue: Encodable, Sendable, Equatable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral {
    case string(String)
    case int(Int)
    case bool(Bool)
    case array([JSONValue])
    /// Objet JSON, par exemple `p_fields` des annonces (migration 27).
    case object([String: JSONValue])
    case null

    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .int(value) }

    static func optional(_ value: String?) -> JSONValue { value.map(JSONValue.string) ?? .null }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let values): try container.encode(values)
        case .object(let values): try container.encode(values)
        case .null: try container.encodeNil()
        }
    }
}

/// Message bilingue renvoyé par le backend.
struct LocalizedMessage: Decodable, Sendable, Equatable {
    let fr: String?
    let en: String?

    var text: String? {
        let english = Locale.preferredLanguages.first?.hasPrefix("en") ?? false
        return english ? (en ?? fr) : (fr ?? en)
    }
}

enum BCRError: Error, Sendable, Equatable {
    /// Refus métier du backend (`ok:false`), avec son code, son message FR/EN et, quand un champ
    /// précis est en cause, son nom (`field`).
    case refused(code: String, message: LocalizedMessage?, field: String? = nil)
    /// Pas de réseau ou délai dépassé.
    case offline
    /// Réponse HTTP inattendue.
    case http(Int)
    /// Réponse illisible.
    case format

    var code: String? {
        if case .refused(let code, _, _) = self { return code }
        return nil
    }

    /// Champ refusé par le serveur, s'il le nomme.
    var field: String? {
        if case .refused(_, _, let field) = self { return field }
        return nil
    }

    /// Texte prêt à afficher, dans la langue de l'appareil.
    var text: String {
        switch self {
        case .refused(_, let message, _):
            return message?.text ?? String(localized: "error.generic")
        case .offline:
            return String(localized: "error.offline")
        case .http(409):
            return String(localized: "error.stale")
        case .http, .format:
            return String(localized: "error.generic")
        }
    }

    static func from(_ error: Error) -> BCRError {
        if let error = error as? BCRError { return error }
        if error is URLError { return .offline }
        return .format
    }
}

private struct Envelope: Decodable {
    let ok: Bool?
    let code: String?
    let message: LocalizedMessage?
    let field: String?
}

struct BCRClient: Sendable {
    static let shared = BCRClient()

    /// Appelle `POST /rest/v1/rpc/<fonction>` avec la clé publiable, et le jeton de la session
    /// si l'utilisateur est connecté.
    func call<T: Decodable & Sendable>(_ function: String,
                                       _ params: [String: JSONValue] = [:]) async throws -> T {
        var request = URLRequest(url: BCRConfig.baseURL.appendingPathComponent("rest/v1/rpc/\(function)"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(BCRConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = try await AuthVault.shared.accessToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(params)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw BCRError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw BCRError.format }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        // PostgREST renvoie 409 (PT409) quand l'instantané d'une liste a changé.
        guard (200..<300).contains(http.statusCode) else { throw BCRError.http(http.statusCode) }
        if let envelope = try? decoder.decode(Envelope.self, from: data), envelope.ok == false {
            throw BCRError.refused(code: envelope.code ?? "unknown", message: envelope.message, field: envelope.field)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw BCRError.format
        }
    }
}
