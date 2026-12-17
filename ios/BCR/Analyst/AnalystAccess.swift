import Foundation
import StoreKit

struct AnalystAccess: Codable, Sendable {
    let token: UUID
    var free: Bool
    var credits: Int
    var member: Bool
    var store: Bool
    var unlimited = false
    var available: Bool { unlimited || free || member || credits > 0 }
}

/// La base vérifie la session et le compte à chaque appel. Aucun courriel ni rôle
/// fourni par le client ne donne droit à une exemption.
struct AnalystAllowance: Decodable, Sendable {
    let free: Bool
    let unlimited: Bool
    let allowed: Bool

    func access(for subject: UUID, consuming: Bool) throws -> AnalystAccess {
        if consuming && !allowed { throw AnalystError.exhausted }
        return AnalystAccess(token: subject, free: free, credits: 0, member: false,
                             store: false, unlimited: unlimited)
    }
}

struct AnalystAPI: Sendable {
    let subject: UUID
    let base: URL?

    // Le champ sub sert au rangement local seulement. L'identité est vérifiée par Supabase
    // à chaque appel du service de facturation.
    static func scope(_ jwt: String) throws -> UUID {
        let fields = jwt.split(separator: ".")
        guard fields.count == 3 else { throw AnalystError.account }
        var encoded = String(fields[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while !encoded.count.isMultiple(of: 4) { encoded.append("=") }
        guard let data = Data(base64Encoded: encoded),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sub = json["sub"] as? String, let id = UUID(uuidString: sub) else { throw AnalystError.account }
        return id
    }

    static func current() async throws -> Self {
        guard let jwt = try await AuthVault.shared.accessToken() else { throw AnalystError.account }
        var host = Bundle.main.object(forInfoDictionaryKey: "BCRAnalystURL") as? String
        #if DEBUG
        host = ProcessInfo.processInfo.environment["BCR_ANALYST_URL"] ?? host
        #endif
        if host == nil { return Self(subject: try scope(jwt), base: nil) }
        guard let host, let url = URL(string: host), url.host != nil,
              url.scheme == "https", url.user == nil, url.password == nil else { throw AnalystError.unavailable }
        return Self(subject: try scope(jwt), base: url)
    }

    func post(_ endpoint: String, _ data: [String:String] = [:]) async throws -> AnalystAccess {
        if base == nil {
            guard endpoint == "access" || (endpoint == "consume" && data["report"].flatMap(UUID.init(uuidString:)) != nil)
            else { throw AnalystError.unavailable }
            let result: AnalystAllowance = try await BCRClient.shared.call("bcr_analyst_access_v1", [
                "p_expected_user": .string(subject.uuidString),
                "p_report": .optional(endpoint == "consume" ? data["report"] : nil),
            ])
            return try result.access(for: subject, consuming: endpoint == "consume")
        }
        guard let base, let jwt = try await AuthVault.shared.accessToken(), try Self.scope(jwt) == subject
        else { throw AnalystError.account }
        var request = URLRequest(url: base.appendingPathComponent("v1").appendingPathComponent(endpoint),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(data)
        let (bytes,response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try JSONDecoder().decode(AnalystAccess.self, from: bytes)
        case 409: throw AnalystError.exhausted
        case 401,403: throw AnalystError.account
        default: throw AnalystError.unavailable
        }
    }
}

struct AnalystArchive: Codable {
    var reports: [AnalystReport] = []
    var pending: AnalystReport?

    static func file(_ api: AnalystAPI) throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
        let prefix = api.base == nil ? "staging" : "service"
        return directory.appendingPathComponent("analyst-\(prefix)-\(api.subject).json")
    }

    static func load(_ api: AnalystAPI) throws -> Self {
        let url = try file(api)
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    func save(_ api: AnalystAPI) throws {
        try JSONEncoder().encode(self).write(to: Self.file(api), options: [.atomic, .completeFileProtection])
    }
}

@MainActor
final class AnalystWallet: ObservableObject {
    static let single = "ca.bcrapp.analyst.single"
    static let monthly = "ca.bcrapp.premium.monthly"
    @Published private(set) var access: AnalystAccess?
    @Published private(set) var products: [Product] = []
    @Published private(set) var archive = AnalystArchive()
    @Published var busy = false
    @Published var issue: AnalystError?
    private var api: AnalystAPI?

    func connect() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        issue = nil
        do {
            let client = try await AnalystAPI.current()
            api = client
            archive = try AnalystArchive.load(client)
            access = try await client.post("access")
            guard access?.store == true, access?.unlimited != true else { return }
            try await sync()
            products = try await Product.products(for: [Self.single, Self.monthly]).filter {
                ($0.id == Self.single && $0.type == .consumable) ||
                ($0.id == Self.monthly && $0.type == .autoRenewable &&
                 $0.subscription?.subscriptionPeriod.unit == .month && $0.subscription?.subscriptionPeriod.value == 1)
            }
        } catch { issue = error as? AnalystError ?? .unavailable }
    }

    func unlock(_ report: AnalystReport) async throws {
        guard let api, let active = try await AuthVault.shared.accessToken(),
              try AnalystAPI.scope(active) == api.subject else { throw AnalystError.account }
        var updated = archive
        // Écriture avant débit. Après une coupure, renvoyer exactement le même UUID.
        updated.pending = report
        try updated.save(api)
        archive = updated
        do {
            access = try await api.post("consume", ["report":report.id.uuidString])
        } catch AnalystError.exhausted {
            updated.pending = nil
            try updated.save(api)
            archive = updated
            access = try await api.post("access")
            throw AnalystError.exhausted
        }
        updated.pending = nil
        updated.reports.insert(report,at:0)
        try updated.save(api)
        archive = updated
    }

    func save(_ report: AnalystReport, remove: Bool = false) throws {
        guard let api, let i = archive.reports.firstIndex(where: { $0.id == report.id }) else { return }
        var copy = archive
        if remove { copy.reports.remove(at:i) } else { copy.reports[i] = report }
        try copy.save(api)
        archive = copy
    }

    func buy(_ product: Product?) async {
        guard !busy, let access, access.store, !access.unlimited else { return }
        busy = true
        issue = nil
        defer { busy = false }
        do {
            if let product {
                switch try await product.purchase(options: [.appAccountToken(access.token)]) {
                case .success(let signed): try await deliver(signed)
                case .userCancelled: return
                case .pending: issue = .pending
                @unknown default: issue = .verification
                }
            } else {
                try await AppStore.sync()
                try await sync()
            }
        } catch { issue = error as? AnalystError ?? .verification }
    }

    func listen() async {
        for await signed in StoreKit.Transaction.updates {
            guard !Task.isCancelled else { return }
            do { try await deliver(signed) } catch { issue = .verification }
        }
    }

    private func sync() async throws {
        for await signed in StoreKit.Transaction.unfinished { try await deliver(signed, restoring: true) }
        for await signed in StoreKit.Transaction.currentEntitlements { try await deliver(signed, restoring: true) }
        if let api { access = try await api.post("access") }
    }

    private func deliver(_ signed: VerificationResult<StoreKit.Transaction>, restoring: Bool = false) async throws {
        guard case .verified(let tx) = signed else { throw AnalystError.verification }
        guard [Self.single,Self.monthly].contains(tx.productID) else { return }
        guard let api, let token = access?.token, tx.appAccountToken == token else {
            if restoring { return }
            throw AnalystError.account
        }
        access = try await api.post("transaction", ["transaction":signed.jwsRepresentation])
        await tx.finish()
    }
}
