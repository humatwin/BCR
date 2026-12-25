import XCTest
@testable import BCR

/// Inscription interrompue : adresse mal tapée, ou app fermée avant la confirmation du courriel.
@MainActor
final class SignUpTests: XCTestCase {
    func testOneTypoInACommonDomainIsQuestioned() {
        for (typed, expected) in [
            ("joueur@outook.com", "joueur@outlook.com"),
            (" Joueur@gmial.com ", "Joueur@gmail.com"),
            ("joueur@gmail.con", "joueur@gmail.com"),
            ("joueur@gmail.co", "joueur@gmail.com"),
            ("joueur@iclould.com", "joueur@icloud.com")
        ] {
            XCTAssertEqual(EmailRule.suggestion(for: typed), expected, typed)
        }
    }

    func testRealDomainsAreNeverQuestioned() {
        for email in ["a@gmail.com", "a@GMAIL.com", "a@hotmail.ca", "a@hotmail.fr", "a@live.ca", "a@yahoo.fr", "a@mail.com",
                      "a@ymail.com", "a@umontreal.ca", "a@videotron.ca", "a@me.com", "a@privaterelay.appleid.com",
                      "a@", "a", ""] {
            XCTAssertNil(EmailRule.suggestion(for: email), email)
        }
    }

    func testReopeningTheAppReturnsToTheConfirmationStep() {
        let pending = PendingSignUp(email: "joueur@exemple.ca", mode: .follower, follower: .coach,
                                    eligibility: Eligibility(age: 30, province: "QC", understood: true))
        let flow = WelcomeFlow()
        flow.resume(pending)
        XCTAssertEqual(flow.path, [.mode(.follower), .eligibility(afterSignIn: false), .credentials(signUp: true), .checkEmail])
        XCTAssertEqual(flow.email, "joueur@exemple.ca")
        XCTAssertEqual(flow.follower, .coach)
        XCTAssertTrue(flow.eligibility.isValid)
        XCTAssertNil(flow.signUpPassword)
    }

    func testResumeNeverInterruptsSomeoneAlreadyInTheFlow() {
        let flow = WelcomeFlow()
        flow.resume(nil)
        XCTAssertTrue(flow.path.isEmpty)
        flow.path = [.mode(.athlete)]
        flow.resume(PendingSignUp(email: "joueur@exemple.ca", mode: .follower, follower: .coach, eligibility: Eligibility()))
        XCTAssertEqual(flow.path, [.mode(.athlete)])
    }
}
