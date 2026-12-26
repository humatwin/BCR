import CoreImage
import SwiftUI
import XCTest
@testable import BCR

/// Partage avec lien et code QR, défi du face-à-face et demande de note.
@MainActor
final class GrowthTests: XCTestCase {
    private func render(_ view: some View, to file: String) throws -> UIImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertEqual(image.size, CGSize(width: 1080, height: 1920))
        try? image.pngData()?.write(to: URL(fileURLWithPath: "/tmp/\(file).png"))
        return image
    }

    private func codes(in image: UIImage) throws -> [String] {
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let features = detector?.features(in: CIImage(cgImage: try XCTUnwrap(image.cgImage))) ?? []
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    private func side(_ id: String, _ name: String, wins: Int, rating: Double?) -> H2HStory.Side {
        .init(id: id, name: name, wins: wins, rating: rating)
    }

    private func ratings(_ value: Double, matches: Int = 40) throws -> [PlayerRating] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([PlayerRating].self,
                                  from: Data(#"[{"pool":"singles","rating":\#(value),"matches":\#(matches)}]"#.utf8))
    }

    private func prompt(version: String = "2.1") throws -> ReviewPrompt {
        let name = "GrowthTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return ReviewPrompt(defaults: defaults, version: version)
    }

    // MARK: Lien et code QR

    func testProfileStoryCarriesTheStoreCode() throws {
        let json = ##"{"id_bcr":"BCR-1","name":"Camille Exemple","club":"Club fictif","city":"Montréal","province":"QC","ratings":[{"pool":"singles","rating":1803,"matches":35},{"pool":"doubles","rating":1650,"matches":9,"provisional":true}],"rankings":[],"season":{"matches":40,"wins":26,"losses":14},"headline":{"rank":1,"label":{"fr":"#1 U15 en Ontario","en":"#1 U15 in Ontario"},"detail":{"fr":"Simple messieurs · Classement BCR","en":"Men's singles · BCR ranking"}}}"##
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let card = try decoder.decode(ProfileCard.self, from: Data(json.utf8))
        let image = try render(ProfileStoryCard(card: card), to: "bcr-growth-fiche")
        XCTAssertEqual(try codes(in: image), [AppLink.store.absoluteString])
    }

    func testChallengeStoryCarriesTheStoreCode() throws {
        let story = H2HStory(player: side("A", "Camille Exemple", wins: 5, rating: 1803),
                             opponent: side("B", "Alexandre Bergeron-Desrochers", wins: 12, rating: 1855), own: "A")
        let image = try render(H2HStoryCard(story: story), to: "bcr-growth-defi")
        XCTAssertEqual(try codes(in: image), [AppLink.store.absoluteString])
        let neutral = H2HStory(player: story.left, opponent: side("B", "Li Wu", wins: 0, rating: nil), own: nil)
        XCTAssertEqual(try codes(in: render(H2HStoryCard(story: neutral), to: "bcr-growth-neutre")), [AppLink.store.absoluteString])
    }

    func testCatalogueLinkReachesThePhotos() throws {
        let base = try XCTUnwrap(PhotoSite.origin("https://bcrapp.ca"))
        XCTAssertEqual(PhotoSite.catalogue(base).absoluteString, "https://bcrapp.ca/?photos")
    }

    // MARK: Défi

    func testOwnerIsAlwaysOnTheLeft() {
        let rival = side("B", "Alex Rival", wins: 7, rating: nil), me = side("A", "Camille Exemple", wins: 3, rating: nil)
        let story = H2HStory(player: rival, opponent: me, own: "A")
        XCTAssertTrue(story.challenge)
        XCTAssertEqual(story.score, "Camille Exemple 3 – 7 Alex Rival")
        XCTAssertTrue(story.message.contains(story.score))
        XCTAssertTrue(story.message.hasSuffix(AppLink.store.absoluteString))
    }

    func testOthersGiveANeutralCard() {
        let a = side("A", "Camille Exemple", wins: 3, rating: nil), b = side("B", "Alex Rival", wins: 7, rating: nil)
        for own in [nil, "C"] as [String?] {
            let story = H2HStory(player: a, opponent: b, own: own)
            XCTAssertFalse(story.challenge)
            XCTAssertEqual(story.left.id, "A")
        }
    }

    // MARK: Demande de note

    func testReviewNeedsThreeDistinctDays() throws {
        let prompt = try prompt(), start = Date(timeIntervalSince1970: 1_790_000_000)
        prompt.recordOpening(now: start)
        prompt.recordOpening(now: start)
        XCTAssertFalse(prompt.isAllowed(now: start))
        prompt.recordOpening(now: start.addingTimeInterval(86_400))
        prompt.recordOpening(now: start.addingTimeInterval(2 * 86_400))
        XCTAssertTrue(prompt.isAllowed(now: start))
        prompt.recordAsk(now: start)
        XCTAssertFalse(prompt.isAllowed(now: start.addingTimeInterval(400 * 86_400)), "même version")
    }

    func testReviewWaitsFourMonthsBetweenVersions() {
        let asked = Date(timeIntervalSince1970: 1_790_000_000)
        func allowed(after days: Double) -> Bool {
            ReviewPrompt.allowed(days: 9, version: "2.2", lastVersion: "2.1", lastAsk: asked,
                                 now: asked.addingTimeInterval(days * 86_400))
        }
        XCTAssertFalse(allowed(after: 119))
        XCTAssertTrue(allowed(after: 120))
    }

    func testOnlyARiseOfAnEstablishedRatingCounts() throws {
        let prompt = try prompt()
        prompt.recordRatings(try ratings(1800), player: "A")
        XCTAssertFalse(prompt.ratingRose, "première lecture")
        prompt.recordRatings(try ratings(1812), player: "A")
        XCTAssertTrue(prompt.ratingRose)
        prompt.recordRatings(try ratings(1812), player: "A")
        XCTAssertTrue(prompt.ratingRose, "la hausse attend l'ouverture de la fiche")
        prompt.recordRatings(try ratings(1790), player: "A")
        XCTAssertFalse(prompt.ratingRose)
        prompt.recordRatings(try ratings(1900), player: "B")
        XCTAssertFalse(prompt.ratingRose, "autre fiche")
        prompt.recordRatings(try ratings(1950, matches: 6), player: "B")
        XCTAssertFalse(prompt.ratingRose, "cote provisoire")
    }
}
