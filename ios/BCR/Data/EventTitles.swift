import Foundation

/// Noms des tournois d'une chronologie, lus ensemble (migration 60).
enum EventTitles {
    /// Maximum accepté par `bcr_event_titles_v1`.
    static let batchSize = 100

    /// Tournois des matchs dont le nom n'est pas encore connu, une seule fois chacun, dans l'ordre.
    static func unknown(in timeline: [TimelineEntry], known: [String: String]) -> [String] {
        var seen: Set<String> = []
        return timeline.compactMap { entry in
            guard case .match(let match) = entry, let id = match.tournament,
                  known[id] == nil, seen.insert(id).inserted else { return nil }
            return id
        }
    }

    /// Lecture secondaire : un lot en échec est ignoré, la fiche reste affichée sans ces noms.
    @MainActor
    static func load(_ ids: [String],
                     fetch: @MainActor ([String]) async throws -> EventTitleList) async -> [String: String] {
        var titles: [String: String] = [:]
        for start in stride(from: 0, to: ids.count, by: batchSize) {
            let batch = Array(ids[start..<min(start + batchSize, ids.count)])
            guard let list = try? await fetch(batch) else { continue }
            for event in list.items { titles[event.id] = event.title }
        }
        return titles
    }
}
