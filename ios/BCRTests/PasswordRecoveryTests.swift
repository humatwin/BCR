import XCTest
@testable import BCR

/// Mot de passe oublié : envoi du code, vérification et nouveau mot de passe, sans réseau
/// (réponses simulées).
final class PasswordRecoveryTests: XCTestCase {
    override func setUp() {
        super.setUp()
        RecoverStub.reset()
        URLProtocol.registerClass(RecoverStub.self)
    }

    override func tearDown() {
        URLProtocol.unregisterClass(RecoverStub.self)
        super.tearDown()
    }

    func testRecoverSendsOnlyTheAddress() async throws {
        try await AuthAPI.shared.recover(email: "joueur@exemple.ca")

        let sent = try XCTUnwrap(RecoverStub.sent)
        XCTAssertEqual(sent.request.httpMethod, "POST")
        XCTAssertEqual(sent.request.url?.host, BCRConfig.baseURL.host)
        XCTAssertEqual(sent.request.url?.path, "/auth/v1/recover")
        XCTAssertEqual(sent.request.value(forHTTPHeaderField: "apikey"), BCRConfig.publishableKey)
        XCTAssertNil(sent.request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(try sent.fields(), ["email": "joueur@exemple.ca"])
    }

    func testConfirmationIsResentToTheAddressOnly() async throws {
        try await AuthAPI.shared.resendConfirmation(email: "joueur@exemple.ca")

        let sent = try XCTUnwrap(RecoverStub.sent)
        XCTAssertEqual(sent.request.httpMethod, "POST")
        XCTAssertEqual(sent.request.url?.path, "/auth/v1/resend")
        XCTAssertNil(sent.request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(try sent.fields(), ["type": "signup", "email": "joueur@exemple.ca"])
    }

    func testResendingTooSoonIsReadable() async {
        RecoverStub.answer(429, #"{"error_code":"over_email_send_rate_limit"}"#)
        do {
            try await AuthAPI.shared.resendConfirmation(email: "joueur@exemple.ca")
            XCTFail("Refus attendu")
        } catch {
            XCTAssertEqual(error as? AuthFailure, .rateLimited)
        }
    }

    func testCodeIsExchangedForASession() async throws {
        RecoverStub.answer(200, #"{"access_token":"jeton","refresh_token":"suite","expires_in":3600}"#)
        let session = try await AuthAPI.shared.verifyRecovery(email: "joueur@exemple.ca", code: "123456")

        XCTAssertEqual(session.accessToken, "jeton")
        let sent = try XCTUnwrap(RecoverStub.sent)
        XCTAssertEqual(sent.request.httpMethod, "POST")
        XCTAssertEqual(sent.request.url?.path, "/auth/v1/verify")
        XCTAssertEqual(try sent.fields(), ["type": "recovery", "email": "joueur@exemple.ca", "token": "123456"])
    }

    func testWrongOrExpiredCodeIsRefused() async {
        RecoverStub.answer(403, #"{"error_code":"otp_expired"}"#)
        do {
            _ = try await AuthAPI.shared.verifyRecovery(email: "joueur@exemple.ca", code: "000000")
            XCTFail("Refus attendu")
        } catch {
            XCTAssertEqual(error as? AuthFailure, .invalidCode)
        }
    }

    func testNewPasswordIsSentWithTheRecoverySession() async throws {
        try await AuthAPI.shared.changePassword("nouveau-secret", accessToken: "jeton")

        let sent = try XCTUnwrap(RecoverStub.sent)
        XCTAssertEqual(sent.request.httpMethod, "PUT")
        XCTAssertEqual(sent.request.url?.path, "/auth/v1/user")
        XCTAssertEqual(sent.request.value(forHTTPHeaderField: "Authorization"), "Bearer jeton")
        XCTAssertEqual(try sent.fields(), ["password": "nouveau-secret"])
    }

    func testKeepingTheSamePasswordIsAcceptedButAWeakOneIsNot() async throws {
        RecoverStub.answer(422, #"{"error_code":"same_password"}"#)
        try await AuthAPI.shared.changePassword("ancien-secret", accessToken: "jeton")

        RecoverStub.answer(422, #"{"error_code":"weak_password"}"#)
        do {
            try await AuthAPI.shared.changePassword("12345678", accessToken: "jeton")
            XCTFail("Refus attendu")
        } catch {
            XCTAssertEqual(error as? AuthFailure, .weakPassword)
        }
    }

    func testCodeKeepsOnlyDigits() {
        XCTAssertEqual(RecoveryCode.cleaned(" 123 456\n"), "123456")
        XCTAssertTrue(RecoveryCode.isComplete("123456"))
        XCTAssertTrue(RecoveryCode.isComplete("12345678"))
        for bad in ["", "12345", "12345a", "12345678901"] { XCTAssertFalse(RecoveryCode.isComplete(bad), bad) }
    }

    func testRefusalsBecomeReadableFailures() async {
        for (status, body, expected) in [
            (429, #"{"error_code":"over_email_send_rate_limit"}"#, AuthFailure.rateLimited),
            (400, #"{"error_code":"email_address_invalid"}"#, .invalidEmail),
            (500, "{}", .unavailable)
        ] {
            RecoverStub.answer(status, body)
            do {
                try await AuthAPI.shared.recover(email: "joueur@exemple.ca")
                XCTFail("Refus \(status) attendu")
            } catch {
                XCTAssertEqual(error as? AuthFailure, expected)
            }
        }
    }

    func testEmailIsCheckedBeforeSending() {
        XCTAssertTrue(EmailRule.isPlausible("  joueur@exemple.ca \n"))
        XCTAssertEqual(EmailRule.trimmed("  joueur@exemple.ca \n"), "joueur@exemple.ca")
        for bad in ["", "   ", "joueur", "a@b"] { XCTAssertFalse(EmailRule.isPlausible(bad), bad) }
    }
}

/// Intercepte seulement les appels de la récupération et du renvoi de confirmation : aucun courriel ne part pendant les tests.
private final class RecoverStub: URLProtocol, @unchecked Sendable {
    struct Sent {
        let request: URLRequest
        let body: Data
        func fields() throws -> [String: String] { try JSONDecoder().decode([String: String].self, from: body) }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var response = (status: 200, body: "{}")
    nonisolated(unsafe) private static var last: Sent?

    static var sent: Sent? { lock.withLock { last } }
    static func reset() { lock.withLock { last = nil; response = (200, "{}") } }
    static func answer(_ status: Int, _ body: String) { lock.withLock { response = (status, body) } }

    override class func canInit(with request: URLRequest) -> Bool {
        ["/auth/v1/recover", "/auth/v1/verify", "/auth/v1/user", "/auth/v1/resend"].contains(request.url?.path ?? "")
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // URLSession remet le corps sous forme de flux.
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                body.append(contentsOf: buffer[..<count])
            }
            stream.close()
        }
        let sent = Sent(request: request, body: body)
        let answer = Self.lock.withLock { Self.last = sent; return Self.response }
        guard let url = request.url,
              let http = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
