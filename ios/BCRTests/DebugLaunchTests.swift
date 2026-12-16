import XCTest
@testable import BCR

/// Réglages de capture Debug : lus seulement dans les arguments du lancement en cours.
final class DebugLaunchTests: XCTestCase {
    func testValueFollowsItsFlag() {
        let args = ["/BCR.app/BCR", "-BCRPlayer", "abc-123", "-BCRTab", "rankings"]
        XCTAssertEqual(DebugLaunch.value("BCRPlayer", in: args), "abc-123")
        XCTAssertEqual(DebugLaunch.value("BCRTab", in: args), "rankings")
    }

    func testMissingEmptyOrFlagValueGivesNil() {
        XCTAssertNil(DebugLaunch.value("BCRPlayer", in: ["/BCR.app/BCR"]))
        XCTAssertNil(DebugLaunch.value("BCRPlayer", in: ["/BCR.app/BCR", "-BCRPlayer"]))
        XCTAssertNil(DebugLaunch.value("BCRPlayer", in: ["/BCR.app/BCR", "-BCRPlayer", "  "]))
        XCTAssertNil(DebugLaunch.value("BCRPlayer", in: ["/BCR.app/BCR", "-BCRPlayer", "-BCRTab", "me"]))
    }

    func testKeyMustMatchExactly() {
        XCTAssertNil(DebugLaunch.value("BCRPlayer", in: ["-BCRPlayerX", "abc"]))
        XCTAssertNil(DebugLaunch.value("BCRPlayer", in: ["BCRPlayer", "abc"]))
    }

    /// Le bug du 2026-12-16 : une valeur enregistrée dans les préférences de l'app (par exemple un
    /// `defaults write` de séance de captures) remplaçait l'accueil. Elle doit être ignorée.
    func testSavedPreferenceIsIgnored() {
        let key = "BCRTestSavedFlag"
        UserDefaults.standard.set("abc-123", forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        XCTAssertNil(DebugLaunch.value(key))
    }

    /// Garde-fou : aucun écran ne lit un réglage de capture `BCR…` dans les préférences
    /// enregistrées. Tout passe par `DebugLaunch`. (Les sources sont lues sur le Mac qui teste.)
    func testNoScreenReadsCaptureFlagsFromSavedPreferences() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("BCR")
        guard let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) else {
            throw XCTSkip("Sources introuvables depuis ce lanceur de tests.")
        }
        let pattern = try NSRegularExpression(pattern: #"UserDefaults\.standard\.\w+\(forKey:\s*"BCR"#)
        var offenders: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            if pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                offenders.append(file.lastPathComponent)
            }
        }
        XCTAssertEqual(offenders, [], "Lire ces réglages avec DebugLaunch.value(_:)")
    }
}
