import Foundation

/// Live YouTube de BCR, piloté depuis le site d'administration (`bcr_live_v1`, migration 40).
///
/// Un seul live à la fois : programmé ou en cours, sinon `null`. La vidéo vient de la chaîne
/// YouTube de BCR ; le tableau de score que l'on voit dans l'image est ajouté par OBS, l'app
/// n'en dessine donc pas un deuxième sur la vidéo. Ce fichier ne dépend que de Foundation.
struct YouTubeLive: Decodable, Sendable, Equatable, Identifiable {
    enum Status: String, Sendable { case scheduled, live, ended }

    let id: String
    let title: String
    let youtubeId: String?
    let status: String
    let playerA: String
    let playerB: String
    let scoreA: Int
    let scoreB: Int
    let gamesA: Int
    let gamesB: Int
    /// `a` ou `b` : joueur au service.
    let server: String?
    /// Vrai quand le tableau de score est affiché à l'antenne.
    let board: Bool
    let revision: Int

    var phase: Status? { Status(rawValue: status) }

    /// Identifiant YouTube sûr : exactement 11 caractères `A-Z a-z 0-9 _ -`, comme le serveur.
    /// Il est inséré dans une page HTML, rien d'autre ne passe.
    var videoID: String? {
        guard let youtubeId, YouTubeEmbed.isValidID(youtubeId) else { return nil }
        return youtubeId
    }

    /// Montré sur l'accueil seulement s'il y a une vidéo à lire et que le live n'est pas fini.
    /// « En direct » ne s'affiche que pour un live que l'administrateur a passé en direct.
    var isWatchable: Bool { videoID != nil && (phase == .live || phase == .scheduled) }
    var isOnAir: Bool { isWatchable && phase == .live }
}

/// Réponse de `bcr_live_v1` : `{ "ok": true, "live": { … } | null }`.
struct YouTubeLiveResponse: Decodable, Sendable {
    let live: YouTubeLive?
}

enum YouTubeEmbed {
    static func isValidID(_ text: String) -> Bool {
        text.unicodeScalars.count == 11 && text.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-")
        }
    }

    /// Adresse du lecteur. Domaine `youtube-nocookie.com` : pas de témoin de suivi avant la lecture.
    /// `origin` identifie l'app : YouTube refuse sinon l'intégration (erreur 153).
    static func playerURL(videoID: String, origin: String) -> URL? {
        guard isValidID(videoID) else { return nil }
        var components = URLComponents(string: "https://www.youtube-nocookie.com/embed/\(videoID)")
        components?.queryItems = [
            URLQueryItem(name: "playsinline", value: "1"),
            URLQueryItem(name: "autoplay", value: "1"),
            URLQueryItem(name: "rel", value: "0"),
            URLQueryItem(name: "origin", value: origin),
        ]
        return components?.url
    }

    /// Hôtes que le lecteur peut ouvrir dans sa propre vue. Tout autre lien part dans Safari.
    static func isPlayerHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return ["youtube-nocookie.com", "youtube.com", "googlevideo.com", "ytimg.com"]
            .contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

#if DEBUG
extension YouTubeLive {
    /// Live fictif du mode démo (`-BCRLiveDemo youtube`), pour vérifier l'écran sans live réel.
    static var demo: YouTubeLive? {
        let json = """
        {"id":"demo-youtube","title":"Démo du live (debug)","youtube_id":"jfKfPfyJRdk","status":"live",
        "player_a":"Joueur A","player_b":"Joueur B","score_a":14,"score_b":6,"games_a":1,"games_b":0,
        "server":"a","board":true,"revision":1}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(YouTubeLive.self, from: Data(json.utf8))
    }
}
#endif
