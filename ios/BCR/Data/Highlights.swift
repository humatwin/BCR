import Foundation

/// Moments forts publiés, lus par l'accueil et le lecteur (étape 12). La gestion des extraits
/// (import, revue, publication, retrait) se fait sur le site d'administration, hors de l'app.
struct PublishedHighlight: Decodable, Sendable, Identifiable, Hashable {
    let clipId: String
    let title: Title
    let caption: String?
    var id: String { clipId }

    struct Title: Decodable, Hashable, Sendable {
        let fr: String
        let en: String
        var text: String { AppLanguage.current.serverCode == "en" ? en : fr }
    }
}

enum HighlightMedia {
    /// Service média : `BCR_MEDIA_URL` s'il est réglé, sinon la fonction Edge `bcr-media`, en
    /// préproduction seulement. En production sans adresse, les moments forts restent masqués.
    static var base: URL? {
        resolveBase(configured: Bundle.main.object(forInfoDictionaryKey: "BCRMediaURL") as? String, config: BCRConfig.current)
    }

    static func resolveBase(configured: String?, config: BCRConfig.Values) -> URL? {
        if let url = BCRConfig.httpsURL(configured) { return url }
        guard (configured ?? "").isEmpty, config.environment == .staging else { return nil }
        return config.baseURL.appendingPathComponent("functions/v1/bcr-media")
    }

    private struct Response: Decodable {
        let ok: Bool
        let clip_id: String?
        let state: String?
        let url: URL?
        let code: String?
        let message: LocalizedMessage?
    }

    private static func decode(_ data: Data) throws -> Response {
        let result = try JSONDecoder().decode(Response.self, from: data)
        guard result.ok else {
            throw BCRError.refused(code: result.code ?? "unknown", message: result.message)
        }
        return result
    }

    /// Les liens durent 60 secondes. Les demander seulement au moment de lire ou de garder
    /// le fichier (`HighlightStore`).
    static func signedURL(_ clip: String, poster: Bool = false) async throws -> URL {
        guard let base else { throw BCRError.format }
        var request = URLRequest(url: base.appendingPathComponent("bcr_highlight_url_v1"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if base.host == BCRConfig.baseURL.host {
            request.setValue(BCRConfig.publishableKey, forHTTPHeaderField: "apikey")
        }
        request.httpBody = try JSONEncoder().encode(["p_clip": clip, "p_part": poster ? "poster" : "clip"])
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let url = try decode(data).url, url.scheme == "https", url.host == BCRConfig.baseURL.host else {
            throw BCRError.format
        }
        return url
    }
}
