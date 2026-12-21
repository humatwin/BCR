import Foundation

/// Extrait vidéo de l'exemple, réservé aux versions de test lancées depuis Xcode.
/// Les fichiers restent sur le Mac du développeur (dossier `Analyst/Demo`, ignoré par git)
/// et sont exclus de la configuration Release : l'App Store ne contient aucune image de match.
enum AnalystDemo {
    /// Début de l'extrait dans le match exemple, en secondes.
    static let offset = 240.0

    struct Clip {
        let url: URL
        let dots: [ShuttleDot]
    }

    static func load(bundle: Bundle = .main) -> Clip? {
        #if DEBUG
        guard let url = bundle.url(forResource: "AnalystDemo", withExtension: "mp4") else { return nil }
        let dots = bundle.url(forResource: "AnalystDemo", withExtension: "track")
            .flatMap { try? Data(contentsOf: $0) }
            .map(AnalystTrack.decode) ?? []
        return Clip(url: url, dots: dots)
        #else
        return nil
        #endif
    }
}
