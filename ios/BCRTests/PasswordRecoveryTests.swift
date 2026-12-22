import XCTest
@testable import BCR

/// Mot de passe oublié : appel `/auth/v1/recover`, sans réseau (réponses simulées).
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

    func testRecoverSendsTheAddressAndTheReturnPage() async throws {
        RecoverStub.answer(200, "{}")
        try await AuthAPI.shared.recover(email: "joueur@exemple.ca")

        let sent = try XCTUnwrap(RecoverStub.sent)
        let url = try XCTUnwrap(sent.request.url)
        XCTAssertEqual(sent.request.httpMethod, "POST")
        XCTAssertEqual(url.host, BCRConfig.baseURL.host)
        XCTAssertEqual(url.path, "/auth/v1/recover")
        XCTAssertEqual(url.query(percentEncoded: true), "redirect_to=https%3A%2F%2Fbcrapp.ca%2Frecuperation")
        XCTAssertEqual(sent.request.value(forHTTPHeaderField: "apikey"), BCRConfig.publishableKey)
        XCTAssertNil(sent.request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: sent.body), ["email": "joueur@exemple.ca"])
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

/// Intercepte seulement `/auth/v1/recover` : aucun courriel ne part pendant les tests.
private final class RecoverStub: URLProtocol, @unchecked Sendable {
    struct Sent { let request: URLRequest; let body: Data }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var response = (status: 200, body: "{}")
    nonisolated(unsafe) private static var last: Sent?

    static var sent: Sent? { lock.withLock { last } }
    static func reset() { lock.withLock { last = nil; response = (200, "{}") } }
    static func answer(_ status: Int, _ body: String) { lock.withLock { response = (status, body) } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.path == "/auth/v1/recover" }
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
