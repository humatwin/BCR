import Foundation

// Accès aux fonctions du backend BCR. En invité, aucun jeton.
// Une fois connecté, le jeton de la session (trousseau) accompagne chaque appel : le serveur
// revérifie lui-même le compte et le rôle à chaque fonction.
//
// L'adresse et la clé viennent des réglages de build, recopiés dans Info.plist :
// `BCR-Staging.xcconfig` (schéma BCR-Staging et Debug du projet BCR) pointe vers la préproduction,
// `BCR-Production.xcconfig` (Release du projet BCR, archive App Store) vers la production.
// Rien n'est écrit en dur ici : une compilation ne peut pas mélanger les deux environnements.
enum BCRConfig {
    enum Environment: String, Sendable {
        case staging
        case production
    }

    struct Values: Sendable, Equatable {
        let environment: Environment
        let baseURL: URL
        /// Clé publiable : conçue pour être embarquée dans une app cliente. Les droits sont
        /// contrôlés côté serveur (RLS et privilèges des fonctions). Jamais de clé secrète.
        let publishableKey: String
    }

    static let current: Values = {
        guard let values = resolve(Bundle.main.infoDictionary ?? [:]) else {
            // La phase « Vérifier les réglages BCR » bloque déjà la compilation dans ce cas.
            fatalError("Réglages BCR absents ou invalides : voir ios/README.md, « Environnements ».")
        }
        return values
    }()

    static var environment: Environment { current.environment }
    static var baseURL: URL { current.baseURL }
    static var publishableKey: String { current.publishableKey }
    static var isStaging: Bool { current.environment == .staging }

    /// Lit les clés `BCREnvironment`, `BCRSupabaseURL` et `BCRSupabaseKey`. Refuse une adresse
    /// autre que `https://<projet>.supabase.co`, une clé secrète ou un emplacement non rempli.
    static func resolve(_ info: [String: Any]) -> Values? {
        guard let environment = (info["BCREnvironment"] as? String).flatMap(Environment.init(rawValue:)),
              let raw = info["BCRSupabaseURL"] as? String,
              let url = URL(string: raw), url.scheme == "https",
              let host = url.host, host.hasSuffix(".supabase.co"),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/",
              let key = info["BCRSupabaseKey"] as? String, key.hasPrefix("sb_publishable_"), key.count > 20
        else { return nil }
        return Values(environment: environment, baseURL: URL(string: "https://" + host)!, publishableKey: key)
    }

    /// Réglage facultatif d'Info.plist : adresse `https` sans identifiants, sinon nil.
    static func httpsURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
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
        let english = AppLanguage.current.serverCode == "en"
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
            return message?.text ?? AppLanguage.string("error.generic")
        case .offline:
            return AppLanguage.string("error.offline")
        case .http(409):
            return AppLanguage.string("error.stale")
        case .http, .format:
            return AppLanguage.string("error.generic")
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

        var data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw BCRError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw BCRError.format }
        #if DEBUG
        data = CaptureNames.rewrite(data, function: function)
        #endif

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

#if DEBUG
/// Captures App Store (règle Apple 2.3.9) : `-BCRCapture YES` remplace chaque nom de joueur par un
/// nom fictif et retire les photos. Les rangs, cotes et résultats restent ceux du serveur.
enum CaptureNames {
    static let isOn = UserDefaults.standard.bool(forKey: "BCRCapture")
    private static let fixed = [
        "BCR-8249f3d0-ab9e-49aa-810b-cda140e8f4db": "Alex Tremblay",
        "BCR-be74e2e4-fe5f-45f9-9d76-d2e2eef4ad84": "Sam Nguyen",
    ]
    private static let given = ["Maxime", "Dominique", "Morgan", "Jordan", "Taylor", "Robin", "Casey", "Sacha",
                                "Andrea", "Jamie", "Riley", "Avery", "Quinn", "Eden", "Jules", "Noah", "Claude"]
    private static let family = ["Chen", "Singh", "Martin", "Roy", "Patel", "Lavoie", "Campbell", "Kim", "Leblanc",
                                 "Gagnon", "MacDonald", "Khan", "Bergeron", "Lee", "Moreau", "Wilson", "Fortin",
                                 "Lam", "Reid", "Dubois", "Ouellet", "Fraser", "Pham", "Gill", "Caron", "Stewart", "Wu",
                                 "Desjardins", "Murray", "Tran", "Poirier", "Sharma", "Bell", "Hébert", "Wong"]

    static func name(for id: String) -> String {
        if let name = fixed[id] { return name }
        let hash = id.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        let slot = Int(hash % UInt64(given.count * family.count))
        return given[slot % given.count] + " " + family[slot / given.count]
    }

    static func rewrite(_ data: Data, function: String) -> Data {
        guard isOn else { return data }
        if function == "bcr_avatars_v1" { return Data(#"{"ok":true,"items":[]}"#.utf8) }
        guard let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed),
              let changed = try? JSONSerialization.data(withJSONObject: walk(json), options: .fragmentsAllowed)
        else { return data }
        return changed
    }

    private static func walk(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(walk) }
        guard var object = value as? [String: Any] else { return value }
        for (key, item) in object { object[key] = walk(item) }
        // Liste nationale : un joueur sans fiche sûre n'a pas d'identifiant, son vrai nom sert de clé.
        if let real = object["name"] as? String, object.keys.contains("id_bcr") || object.keys.contains("province") {
            object["name"] = name(for: object["id_bcr"] as? String ?? real)
        }
        if object["clubs"] != nil { object["clubs"] = NSNull() }
        for key in ["avatar", "cover", "club", "city", "instagram"] where object["id_bcr"] != nil && object[key] != nil {
            object[key] = NSNull()
        }
        return object
    }
}
#endif
