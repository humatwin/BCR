import Foundation

/// Diffusion vidéo en direct d'un match de tournoi.
///
/// Aucune fonction du backend ne sert encore de direct : le fournisseur vidéo n'est pas choisi
/// (décision du 2026-12-15). L'app n'affiche donc jamais « En direct » en production : une date
/// de tournoi en cours ou un match sans résultat ne prouvent pas qu'une diffusion existe.
struct LiveBroadcast: Identifiable, Hashable, Sendable {
    let id: String
    let event: EventSummary
    /// Terrain filmé, par exemple « Terrain 3 ».
    let court: String?
    let playbackURL: URL
}

/// Directs en cours, lus au lancement et à chaque retour sur l'accueil ou les tournois.
@MainActor
final class LiveDirectory: ObservableObject {
    static let shared = LiveDirectory()

    @Published private(set) var broadcasts: [LiveBroadcast] = []
    /// Live YouTube de BCR (`bcr_live_v1`) : programmé ou en cours, sinon `nil`.
    @Published private(set) var youtube: YouTubeLive?

    /// Relit le live YouTube. Sans réponse, rien n'est affiché : un « en direct » périmé serait
    /// pire qu'une bannière absente.
    func refreshYouTube() async {
        #if DEBUG
        // `-BCRLiveDemo youtube` : live de démonstration, jamais en production.
        if Self.demoMode == "youtube" {
            youtube = YouTubeLive.demo
            return
        }
        #endif
        let response: YouTubeLiveResponse? = try? await BCRClient.shared.call("bcr_live_v1")
        guard !Task.isCancelled else { return }
        youtube = response?.live.flatMap { $0.isWatchable ? $0 : nil }
    }

    func refresh() async {
        await refreshYouTube()
        #if DEBUG
        if let demo = Self.demo {
            broadcasts = demo
            return
        }
        #endif
        // À brancher sur la fonction backend des directs quand elle existera.
        broadcasts = []
    }

    func broadcasts(for eventID: String) -> [LiveBroadcast] {
        broadcasts.filter { $0.event.id == eventID }
    }

    /// Tournois ayant au moins un direct, dans l'ordre des diffusions.
    var liveEvents: [EventSummary] {
        var seen = Set<String>()
        return broadcasts.map(\.event).filter { seen.insert($0.id).inserted }
    }

    func isLive(_ eventID: String) -> Bool {
        broadcasts.contains { $0.event.id == eventID }
    }

    #if DEBUG
    /// Mode démo du développement : `-BCRLiveDemo 1` (bannière), `detail` (fiche du tournoi) ou
    /// `spectator` (plein écran). Flux de test public d'Apple, tournoi marqué « démo ». Jamais en
    /// production.
    nonisolated static var demoMode: String? {
        guard let mode = UserDefaults.standard.string(forKey: "BCRLiveDemo"), !mode.isEmpty else { return nil }
        return mode
    }

    private static var demo: [LiveBroadcast]? {
        guard demoMode != nil,
              let url = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")
        else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let today = formatter.string(from: Date())
        let event = EventSummary(id: "demo-live", title: "Démo du direct (debug)", startsOn: today, endsOn: today)
        return [
            LiveBroadcast(id: "demo-1", event: event, court: "Terrain 1", playbackURL: url),
            LiveBroadcast(id: "demo-2", event: event, court: "Terrain 4", playbackURL: url),
        ]
    }
    #endif
}
