import Foundation

/// Réponse d'une fonction qui lit l'archive de toutes les saisons. `recent` est vrai quand elle contient
/// aussi les matchs des derniers jours, que l'archive ne lit qu'environ une semaine plus tard.
protocol ArchiveReply {
    var recent: Bool? { get }
}

/// Fonctions d'historique complet, installées sur le serveur après la sortie de l'app. Tant qu'une
/// fonction manque ou reste incomplète, l'app garde la fonction actuelle, sans rien afficher.
@MainActor
enum Archive {
    /// Fonctions déjà trouvées absentes : on ne les redemande pas avant la prochaine ouverture de l'app.
    private static var missing: Set<String> = []

    /// Nil si le serveur n'a pas encore cette fonction ou n'a pas pu répondre à temps. Les autres erreurs remontent normalement.
    static func call<T: Decodable & Sendable & ArchiveReply>(_ function: String,
                                                             _ params: [String: JSONValue]) async throws -> T? {
        guard !missing.contains(function) else { return nil }
        var retried = false
        while true {
            do {
                let reply: T = try await BCRClient.shared.call(function, params)
                if reply.recent == true { return reply }
                break
            } catch BCRError.http(404) {
                // PostgREST répond 404 pour une fonction absente ou sans ces paramètres.
                break
            } catch BCRError.http(let status) where status >= 500 {
                // Délai du serveur dépassé (3 s), surtout pendant le recalcul des statistiques : un seul
                // nouvel essai, puis la fonction actuelle répond cette fois.
                if retried { return nil }
                retried = true
                try await Task.sleep(for: .milliseconds(500))
            }
        }
        missing.insert(function)
        return nil
    }
}

/// Recherche dans une liste déjà lue : sans accents ni majuscules, mots dans n'importe quel ordre.
enum NameSearch {
    static func matches(_ name: String, query: String) -> Bool {
        let words = fold(query).split(whereSeparator: \.isWhitespace)
        let name = fold(name)
        return !words.isEmpty && words.allSatisfy { name.contains($0) }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_CA"))
            .replacingOccurrences(of: "-", with: " ")
    }
}
