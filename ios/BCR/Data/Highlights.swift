import Foundation

/// Extraits du service vidéo BCR (étape 12). Les fichiers privés ne sont jamais ouverts par URL publique.
struct HighlightClip: Decodable, Identifiable, Sendable {
    let clipId: String
    let recordingId: String
    let state: String
    let startMs: Int
    let endMs: Int
    let processingFailed: Bool?
    var id: String { clipId }
    var available: Bool { state == "ready" || (state == "queued" && processingFailed != true) }
}

struct HighlightRecording: Decodable, Identifiable, Sendable {
    let recordingId: String
    let event: EventTitle
    let court: String?
    let day: String?
    var id: String { recordingId }
}

enum HighlightKind: String, CaseIterable, Sendable {
    case winner, rally, smash, save, matchPoint = "match_point", other
}

struct HighlightDraft: Sendable {
    var clip = ""
    var kind = HighlightKind.other
    var caption = ""

    var validCaption: Bool {
        AnnouncementRules.length(caption) <= 280 &&
            !caption.contains(where: { $0 == "<" || $0 == ">" || $0.isNewline }) &&
            !AnnouncementRules.hasControl(caption, multiline: false)
    }

    var parameters: [String: JSONValue]? {
        guard !clip.isEmpty, validCaption else { return nil }
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["p_clip": .string(clip), "p_kind": .string(kind.rawValue),
                "p_caption": .optional(text.isEmpty ? nil : text)]
    }
}

struct AdminHighlight: Decodable, Identifiable, Sendable {
    let clipId: String
    let title: LocalizedMessage
    let caption: String?
    let state: String
    let suspended: Bool
    let visible: Bool
    let waiting: String?
    var id: String { clipId }

    enum Status: String {
        case visible, consent, clip, suspended, candidate, discarded, hidden
    }

    var status: Status {
        if suspended { return .suspended }
        if state == "discarded" { return .discarded }
        if state == "candidate" { return .candidate }
        guard state == "approved" else { return .hidden }
        if waiting == "consent" { return .consent }
        if waiting == "clip" { return .clip }
        return visible ? .visible : .hidden
    }

    enum Review: String { case approve, discard, suspend, restore }

    var actions: [Review] {
        if state == "candidate" { return [.approve, .discard] }
        if state == "discarded" { return [.approve] }
        guard state == "approved" else { return [] }
        return suspended ? [.restore, .discard] : [.suspend, .discard]
    }
}

enum HighlightService {
    struct Submission: Decodable, Sendable { let duplicate: Bool }
    struct Decision: Decodable, Sendable { let state: String }

    /// La préproduction limite le total à 40 extraits. Lire aussi les pages suivantes si le plafond augmente.
    static func list<T: Decodable & Sendable & Identifiable>(_ function: String,
        params: [String: JSONValue] = [:]) async throws -> [T] {
        var items: [T] = []
        var ids = Set<T.ID>()
        var fields = params
        fields["p_limit"] = 50
        for offset in stride(from: 0, through: 10_000, by: 50) {
            try Task.checkCancellation()
            fields["p_offset"] = .int(offset)
            let page: ItemsResponse<T> = try await BCRClient.shared.call(function, fields)
            items += page.items.filter { ids.insert($0.id).inserted }
            if page.items.count < 50 { break }
        }
        return items
    }

    static func submit(_ draft: HighlightDraft) async throws -> Bool {
        guard let fields = draft.parameters else { throw BCRError.format }
        let result: Submission = try await BCRClient.shared.call("bcr_highlight_submit_v1", fields)
        return result.duplicate
    }

    static func review(_ item: AdminHighlight, action: AdminHighlight.Review) async throws {
        let _: Decision = try await BCRClient.shared.call("bcr_admin_highlight_review_v1", [
            "p_clip": .string(item.id), "p_action": .string(action.rawValue)
        ])
    }
}

struct PublishedHighlight: Decodable, Sendable, Identifiable, Hashable {
    let clipId: String
    let title: Title
    let caption: String?
    var id: String { clipId }

    struct Title: Decodable, Hashable, Sendable {
        let fr: String
        let en: String
        var text: String { Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true ? en : fr }
    }
}

enum HighlightMedia {
    static let maxBytes = 150 * 1024 * 1024

    static var base: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "BCRMediaURL") as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    private struct Response: Decodable {
        let ok: Bool
        let clip_id: String?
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

    static func upload(_ file: URL, event: String) async throws -> String {
        guard let base, UUID(uuidString: event) != nil else { throw BCRError.format }
        guard let token = try await AuthVault.shared.accessToken() else { throw BCRError.http(401) }
        var request = URLRequest(url: base.appendingPathComponent("bcr_admin_video_import_v1"))
        request.httpMethod = "POST"
        request.timeoutInterval = 210
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(event, forHTTPHeaderField: "X-BCR-Event")
        request.setValue(file.pathExtension.lowercased() == "mov" ? "video/quicktime" : "video/mp4",
                         forHTTPHeaderField: "Content-Type")
        let (data, _) = try await URLSession.shared.upload(for: request, fromFile: file)
        guard let id = try decode(data).clip_id, UUID(uuidString: id) != nil else { throw BCRError.format }
        return id
    }

    /// Les liens durent 60 secondes. Les demander seulement à l'ouverture de l'aperçu ou de la vidéo.
    static func signedURL(_ clip: String, poster: Bool = false, admin: Bool = false) async throws -> URL {
        guard let base else { throw BCRError.format }
        let route = admin ? "bcr_video_url_v1" : "bcr_highlight_url_v1"
        var request = URLRequest(url: base.appendingPathComponent(route))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if admin {
            guard let token = try await AuthVault.shared.accessToken() else { throw BCRError.http(401) }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(["p_clip": clip, "p_part": poster ? "poster" : "clip"])
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let url = try decode(data).url, url.scheme == "https", url.host == BCRConfig.baseURL.host else {
            throw BCRError.format
        }
        return url
    }
}
