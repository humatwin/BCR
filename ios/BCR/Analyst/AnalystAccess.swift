import Foundation
import StoreKit

struct AnalystAccess: Codable, Sendable {
    let token: UUID
    var free: Bool
    var credits: Int
    var member: Bool
    var store: Bool
    var unlimited = false
    var plan: String?
    var remaining: Int?
    var hasUnlimitedAccess: Bool { unlimited || (member && plan == "coach") }
    var hasAllowance: Bool { member && (plan == "coach" || (plan == "monthly" && (remaining ?? 0) > 0)) }
    var source: String { unlimited || hasAllowance ? "included" : free ? "trial" : "credit" }
    var appleMember: Bool?
    var webMember: Bool?
    var webBlocked: Bool?
    var webPending: Bool?
    var ending: Bool?
    var expires: Int64?
    var expiration: Date? {
        guard member, let expires else { return nil }
        return Date(timeIntervalSince1970: Double(expires) / 1000)
    }
    var managedByApple: Bool { appleMember ?? (member && webMember != true) }
    var canPurchase: Bool {
        store && !unlimited && !member && webBlocked != true && webPending != true
    }
    var canBuySingle: Bool {
        canPurchase || (store && !unlimited && member && plan == "monthly" && !hasAllowance && webPending != true)
    }
    var available: Bool { unlimited || free || hasAllowance || credits > 0 }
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
        guard let id = AuthSession.subject(in: jwt) else { throw AnalystError.account }
        return id
    }

    static var privacy: URL? {
        var value = Bundle.main.object(forInfoDictionaryKey: "BCRPrivacyURL") as? String
        #if DEBUG
        value = ProcessInfo.processInfo.environment["BCR_PRIVACY_URL"] ?? value
        #endif
        guard let value, let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    /// Les tarifs ne s'affichent que si l'achat est possible : service de facturation et page de
    /// confidentialité réglés. Toujours visibles en préproduction, pour les essais.
    static var offersVisible: Bool {
        offersVisible(billing: Bundle.main.object(forInfoDictionaryKey: "BCRAnalystURL") as? String,
                      privacy: Bundle.main.object(forInfoDictionaryKey: "BCRPrivacyURL") as? String,
                      environment: BCRConfig.environment)
    }

    static func offersVisible(billing: String?, privacy: String?, environment: BCRConfig.Environment) -> Bool {
        environment == .staging || (BCRConfig.httpsURL(billing) != nil && BCRConfig.httpsURL(privacy) != nil)
    }

    static func current() async throws -> Self {
        guard let jwt = try await AuthVault.shared.accessToken() else { throw AnalystError.account }
        var host = Bundle.main.object(forInfoDictionaryKey: "BCRAnalystURL") as? String
        #if DEBUG
        host = ProcessInfo.processInfo.environment["BCR_ANALYST_URL"] ?? host
        #endif
        guard let host, !host.isEmpty else { return Self(subject: try scope(jwt), base: nil) }
        guard let url = URL(string: host), url.host != nil,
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
        try file(subject: api.subject, prefix: api.base == nil ? "staging" : "service")
    }

    private static func file(subject: UUID, prefix: String) throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
        return directory.appendingPathComponent("analyst-\(prefix)-\(subject).json")
    }

    /// Efface aussi l'ancienne archive après une transition vers la facturation.
    static func erase(subject: UUID) throws {
        for prefix in ["staging", "service"] {
            let url = try file(subject: subject, prefix: prefix)
            do { try FileManager.default.removeItem(at: url) }
            catch CocoaError.fileNoSuchFile { continue }
        }
    }

    static func load(_ api: AnalystAPI) throws -> Self {
        var url = try file(api)
        // Conserver les rapports produits avant l'activation de la facturation pour ce compte.
        if api.base != nil && !FileManager.default.fileExists(atPath: url.path) {
            url = try file(AnalystAPI(subject: api.subject, base: nil))
        }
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
    static let coach = "ca.bcrapp.coach.monthly"
    static let offers = [monthly, coach, single]
    static let prices = [monthly: 1099, coach: 2999, single: 999]
    /// Le prix affiché et payé est celui d'Apple : la revue peut acheter depuis une autre boutique que le Canada.
    static func matchesCatalog(_ product: Product) -> Bool {
        guard offers.contains(product.id) else { return false }
        if product.id == Self.single { return product.type == .consumable }
        return product.type == .autoRenewable && product.subscription?.subscriptionPeriod.unit == .month &&
               product.subscription?.subscriptionPeriod.value == 1
    }

    // Une suppression demandée dans Réglages doit aussi couvrir un rapport en cours de débit.
    private static var erased: [UUID: UUID] = [:]

    static func eraseReports(subject: UUID) throws {
        try AnalystArchive.erase(subject: subject)
        AnalystTrack.erase(subject: subject)
        erased[subject] = UUID()
    }

    @Published private(set) var access: AnalystAccess? {
        didSet {
            if let api, let access { PlayerAlerts.shared.updateTrial(access, user: api.subject) }
        }
    }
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
            if api?.subject != client.subject {
                access = nil
                archive = AnalystArchive()
            }
            products = []
            api = client
            archive = try AnalystArchive.load(client)
            access = try await client.post("access")
            guard access?.store == true, access?.unlimited != true else { return }
            try await sync()
            guard AnalystAPI.privacy != nil else { return }
            products = try await Product.products(for: Self.offers).filter(Self.matchesCatalog)
        } catch { issue = error as? AnalystError ?? .unavailable }
    }

    func unlock(_ report: AnalystReport) async throws {
        guard let api else { throw AnalystError.account }
        let initial = Self.erased[api.subject]
        guard let active = try await AuthVault.shared.accessToken(),
              try AnalystAPI.scope(active) == api.subject,
              initial == Self.erased[api.subject] else { throw AnalystError.account }
        var updated = archive
        // Écriture avant débit. Après une coupure, renvoyer exactement le même UUID.
        updated.pending = report
        try updated.save(api)
        archive = updated
        do {
            access = try await api.post("consume", ["report":report.id.uuidString, "source":access?.source ?? "included"])
        } catch AnalystError.exhausted {
            guard initial == Self.erased[api.subject] else { throw AnalystError.account }
            updated.pending = nil
            try updated.save(api)
            archive = updated
            access = try await api.post("access")
            throw AnalystError.exhausted
        }
        guard initial == Self.erased[api.subject] else { throw AnalystError.account }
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
        if remove { AnalystTrack.remove(report: report.id, subject: api.subject) }
    }

    /// Trajectoire du volant gardée avec le rapport. Un échec d'écriture n'empêche pas la relecture.
    func saveTrack(_ dots: [ShuttleDot], for report: UUID) {
        guard let api else { return }
        try? AnalystTrack.save(dots, report: report, subject: api.subject)
    }

    func track(for report: UUID) -> [ShuttleDot] {
        guard let api else { return [] }
        return AnalystTrack.load(report: report, subject: api.subject)
    }

    func buy(_ product: Product?) async {
        guard !busy, let access, access.store, !access.unlimited else { return }
        busy = true
        issue = nil
        defer { busy = false }
        do {
            if let product {
                guard let api, access.canBuySingle, AnalystAPI.privacy != nil,
                      products.contains(where: { $0.id == product.id }) else { return }
                // Relire les droits après un achat web éventuel sur un autre appareil.
                let fresh = try await api.post("access")
                self.access = fresh
                guard (product.id == Self.single ? fresh.canBuySingle : fresh.canPurchase), fresh.token == access.token else { return }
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
        guard Self.offers.contains(tx.productID) else { return }
        guard let api, let token = access?.token, tx.appAccountToken == token else {
            if restoring { return }
            throw AnalystError.account
        }
        access = try await api.post("transaction", ["transaction":signed.jwsRepresentation])
        await tx.finish()
    }
}
