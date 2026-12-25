import Foundation

/// Moments forts gardés sur l'iPhone, pour ne pas les recharger à chaque ouverture ni après un
/// redémarrage de l'app. Un extrait ne change jamais : une nouvelle vidéo reçoit un nouvel identifiant.
/// Seules les vidéos listées par le serveur s'affichent ; un extrait retiré n'est donc plus montré,
/// et son fichier disparaît avec le ménage.
actor HighlightStore {
    enum Part: String, Sendable { case clip = "mp4", poster = "webp" }
    /// Réseau permis. `any` : la personne attend cette vidéo. `saver` : la prochaine probable, jamais en
    /// mode données réduites. `wifi` : préparation d'avance, sans données cellulaires.
    enum Network: Sendable { case any, saver, wifi }
    typealias Fetch = @Sendable (_ clip: String, _ part: Part, _ network: Network) async throws -> URL

    static let shared = HighlightStore(
        directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Highlights", isDirectory: true),
        fetch: HighlightStore.download)

    private let directory: URL
    private let limit: Int
    private let maxAge: TimeInterval
    private let fetch: Fetch
    private var running: [String: Task<URL, Error>] = [:]

    init(directory: URL, limit: Int = 200_000_000, maxAge: TimeInterval = 30 * 86_400, fetch: @escaping Fetch) {
        self.directory = directory
        self.limit = limit
        self.maxAge = maxAge
        self.fetch = fetch
    }

    /// Fichier déjà sur l'iPhone, sans attente. La date de lecture sert au ménage.
    nonisolated func cached(_ clip: String, _ part: Part) -> URL? {
        guard let file = local(clip, part) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        return file
    }

    /// Fichier local, téléchargé au besoin. Deux demandes simultanées partagent un seul téléchargement,
    /// qui continue même si l'écran qui l'a demandé se ferme.
    func load(_ clip: String, _ part: Part, network: Network = .any) async throws -> URL {
        if let file = cached(clip, part) { return file }
        guard let file = file(clip, part) else { throw BCRError.format }
        let key = file.lastPathComponent
        if let task = running[key] {
            if let file = try? await task.value { return file }
            // L'autre demande a pu échouer parce qu'elle se limitait au Wi-Fi : réessayer avec ses propres droits.
            try Task.checkCancellation()
            if let file = cached(clip, part) { return file }
        }
        let task = Task { [directory, fetch] in
            let temporary = try await fetch(clip, part, network)
            let files = FileManager.default
            defer { try? files.removeItem(at: temporary) }
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            if !files.fileExists(atPath: file.path) { try files.moveItem(at: temporary, to: file) }
            return file
        }
        running[key] = task
        defer { if running[key] == task { running[key] = nil } }
        let saved = try await task.value
        clean(keeping: key)
        return saved
    }

    /// Télécharge d'avance, l'une après l'autre. Une vidéo déjà gardée ne coûte aucun appel réseau.
    func prefetch(_ clips: [String], network: Network) async {
        for clip in clips {
            guard !Task.isCancelled else { return }
            _ = try? await load(clip, .clip, network: network)
        }
    }

    /// Fichier déjà sur l'iPhone, sans le compter comme une lecture.
    nonisolated func local(_ clip: String, _ part: Part) -> URL? {
        guard let file = file(clip, part), FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file
    }

    /// L'identifiant vient du serveur : n'accepter qu'un UUID comme nom de fichier.
    nonisolated private func file(_ clip: String, _ part: Part) -> URL? {
        guard let id = UUID(uuidString: clip) else { return nil }
        return directory.appendingPathComponent("\(id.uuidString.lowercased()).\(part.rawValue)")
    }

    /// Retire les fichiers non lus depuis 30 jours, puis les plus anciens au-delà de la limite.
    private func clean(keeping key: String) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)) else { return }
        let known = files.compactMap { url -> (url: URL, date: Date, size: Int)? in
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            return (url, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
        }.sorted { $0.date > $1.date }
        let oldest = Date().addingTimeInterval(-maxAge)
        var total = 0
        for item in known {
            total += item.size
            guard item.url.lastPathComponent != key, total > limit || item.date < oldest else { continue }
            try? FileManager.default.removeItem(at: item.url)
            total -= item.size
        }
    }

    private static let download: Fetch = { clip, part, network in
        let signed = try await HighlightMedia.signedURL(clip, poster: part == .poster)
        var request = URLRequest(url: signed)
        request.allowsConstrainedNetworkAccess = network == .any
        request.allowsExpensiveNetworkAccess = network != .wifi
        let (file, response) = try await URLSession.shared.download(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: file)
            throw BCRError.format
        }
        return file
    }
}
