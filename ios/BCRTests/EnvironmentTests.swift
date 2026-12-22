import XCTest
@testable import BCR

/// Réglages de build staging / production (BCR-Staging.xcconfig, BCR-Production.xcconfig).
final class EnvironmentTests: XCTestCase {
    private func info(_ environment: String = "production",
                      url: String = "https://lzqcugneykyvfzttbjdm.supabase.co",
                      key: String = "sb_publishable_5Em7s8uYnPwd5actc9zeOw_UTreCChA") -> [String: Any] {
        ["BCREnvironment": environment, "BCRSupabaseURL": url, "BCRSupabaseKey": key]
    }

    func testProductionAndStagingAreReadFromInfoPlist() throws {
        let production = try XCTUnwrap(BCRConfig.resolve(info()))
        XCTAssertEqual(production.environment, .production)
        XCTAssertEqual(production.baseURL.absoluteString, "https://lzqcugneykyvfzttbjdm.supabase.co")
        XCTAssertEqual(production.publishableKey, "sb_publishable_5Em7s8uYnPwd5actc9zeOw_UTreCChA")

        let staging = try XCTUnwrap(BCRConfig.resolve(info("staging", url: "https://tfhofsevbgrdeypryuqk.supabase.co/",
                                                            key: "sb_publishable_2V083zJ4EuhMT8MbEJpQCg_Sqj5Ap9M")))
        XCTAssertEqual(staging.environment, .staging)
        XCTAssertEqual(staging.baseURL.absoluteString, "https://tfhofsevbgrdeypryuqk.supabase.co")
    }

    func testMissingOrUnsafeSettingsAreRefused() {
        XCTAssertNil(BCRConfig.resolve([:]))
        XCTAssertNil(BCRConfig.resolve(info("prod")))
        XCTAssertNil(BCRConfig.resolve(info("")))
        // Variable non remplacée, emplacement vide, adresse non Supabase ou non chiffrée.
        XCTAssertNil(BCRConfig.resolve(info(url: "$(BCR_SUPABASE_URL)")))
        XCTAssertNil(BCRConfig.resolve(info(url: "")))
        XCTAssertNil(BCRConfig.resolve(info(url: "http://lzqcugneykyvfzttbjdm.supabase.co")))
        XCTAssertNil(BCRConfig.resolve(info(url: "https://example.org")))
        XCTAssertNil(BCRConfig.resolve(info(url: "https://user@lzqcugneykyvfzttbjdm.supabase.co")))
        XCTAssertNil(BCRConfig.resolve(info(url: "https://lzqcugneykyvfzttbjdm.supabase.co/rest/v1")))
        // Jamais de clé secrète ni de clé vide.
        XCTAssertNil(BCRConfig.resolve(info(key: "")))
        XCTAssertNil(BCRConfig.resolve(info(key: "sb_secret_abcdefghijklmnopqrstuvwxyz")))
        XCTAssertNil(BCRConfig.resolve(info(key: "sb_publishable_")))
    }

    /// Les tests tournent dans l'app Debug : elle doit lire la préproduction.
    func testDebugBuildUsesStaging() {
        XCTAssertEqual(BCRConfig.environment, .staging)
        XCTAssertEqual(BCRConfig.baseURL.host, "tfhofsevbgrdeypryuqk.supabase.co")
        XCTAssertTrue(BCRConfig.publishableKey.hasPrefix("sb_publishable_"))
    }

    func testHighlightMediaFallsBackToEdgeFunctionOnStagingOnly() throws {
        let staging = try XCTUnwrap(BCRConfig.resolve(info("staging", url: "https://tfhofsevbgrdeypryuqk.supabase.co")))
        let production = try XCTUnwrap(BCRConfig.resolve(info()))
        XCTAssertEqual(HighlightMedia.resolveBase(configured: "", config: staging)?.absoluteString,
                       "https://tfhofsevbgrdeypryuqk.supabase.co/functions/v1/bcr-media")
        XCTAssertNil(HighlightMedia.resolveBase(configured: "", config: production))
        XCTAssertNil(HighlightMedia.resolveBase(configured: nil, config: production))
        XCTAssertNil(HighlightMedia.resolveBase(configured: "http://media.example.org", config: production))
        XCTAssertEqual(HighlightMedia.resolveBase(configured: "https://media.example.org", config: production)?.absoluteString,
                       "https://media.example.org")
    }

    /// L'extrait vidéo de l'exemple Analyste n'existe que dans les compilations Debug.
    func testAnalystDemoClipIsNeverInTheMainBundleOutsideDebug() {
        #if !DEBUG
        XCTAssertNil(AnalystDemo.load())
        XCTAssertNil(Bundle.main.url(forResource: "AnalystDemo", withExtension: "mp4"))
        #endif
    }

    /// En production, aucun tarif sans service de facturation ni page de confidentialité (règle Apple 2.1).
    func testAnalystOffersNeedBillingAndPrivacyInProduction() {
        let url = "https://example.org"
        XCTAssertTrue(AnalystAPI.offersVisible(billing: "", privacy: "", environment: .staging))
        XCTAssertFalse(AnalystAPI.offersVisible(billing: "", privacy: url, environment: .production))
        XCTAssertFalse(AnalystAPI.offersVisible(billing: url, privacy: nil, environment: .production))
        XCTAssertTrue(AnalystAPI.offersVisible(billing: url, privacy: url, environment: .production))
    }

    /// La version 1.0 en ligne marche sur iPad : Apple refuse une mise à jour qui le retire (QA1623).
    func testAppKeepsSupportingPhoneAndPad() {
        let families = Bundle.main.object(forInfoDictionaryKey: "UIDeviceFamily") as? [Int]
        XCTAssertEqual(Set(families ?? []), [1, 2])
    }

    /// Signalement (règle Apple 1.2) : le courriel part à BCR avec la référence de l'élément.
    func testReportMailKeepsTheReference() throws {
        let url = try XCTUnwrap(BCRReport.mail(subject: "Signaler une fiche", reference: "BCR: 42"))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "mailto")
        XCTAssertEqual(parts.path, BCRReport.email)
        XCTAssertEqual(parts.queryItems?.first?.value, "Signaler une fiche")
        XCTAssertEqual(parts.queryItems?.last?.value, "\n\nBCR: 42")
        XCTAssertFalse(url.absoluteString.contains("+"))
    }

    /// Suppression du compte : `session_required` ne vaut confirmation qu'après une réponse perdue.
    @MainActor
    func testLostDeletionReplyIsConfirmedByMissingSession() {
        let gone = BCRError.refused(code: "session_required", message: nil)
        XCTAssertTrue(AccountStore.wasDeleted(gone, afterLostReply: true))
        XCTAssertFalse(AccountStore.wasDeleted(gone, afterLostReply: false))
        XCTAssertFalse(AccountStore.wasDeleted(BCRError.refused(code: "last_admin", message: nil), afterLostReply: true))
        XCTAssertFalse(AccountStore.wasDeleted(BCRError.offline, afterLostReply: true))
        XCTAssertFalse(AccountStore.wasDeleted(BCRError.http(503), afterLostReply: true))
    }
}
