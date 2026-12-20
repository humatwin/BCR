import SwiftUI
import XCTest
@testable import BCR

/// Image de partage : texte du classement rédigé par le serveur (`headline`, migration 29), jamais un
/// « #1 » sans portée ; meilleure cote sans aucun rang. Fixtures tirées de `docs/etape-15-favoris.md`.
@MainActor
final class ShareHeadlineTests: XCTestCase {
    private func card(headline: String) throws -> ProfileCard {
        let json = #"{"ok":true,"id_bcr":"BCR-1","name":"Éloïse Jean-Pierre","club":null,"city":null,"province":"QC","#
            + #""ratings":[{"pool":"singles","rating":1803,"matches":35,"provisional":false}],"#
            + #""rankings":[{"board":"MS","scope":"canada","rank":40,"of":308}],"season":null,"headline":"# + headline + "}"
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(ProfileCard.self, from: Data(json.utf8))
    }

    func testHeadlineIsReadInTheAppLanguage() throws {
        let card = try card(headline: ##"{"rank":1,"of":161,"board":"MS","scope":"province","area":"QC","age":null,"source":"bcr","week":null,"label":{"fr":"#1 au Québec","en":"#1 in Quebec"},"detail":{"fr":"Simple messieurs · Classement BCR","en":"Men's singles · BCR ranking"}}"##)
        XCTAssertEqual(card.headline?.scope, "province")
        XCTAssertEqual(card.headline?.of, 161)
        XCTAssertEqual(card.headlineText(english: false)?.label, "#1 au Québec")
        XCTAssertEqual(card.headlineText(english: false)?.detail, "Simple messieurs · Classement BCR")
        XCTAssertEqual(card.headlineText(english: true)?.label, "#1 in Quebec")
    }

    func testBadmintonCanadaHeadlineHasNoTotal() throws {
        let card = try card(headline: ##"{"rank":3,"of":null,"board":"WD","scope":"canada","area":null,"age":"U15","source":"badminton_canada","week":"2026-12-07","label":{"fr":"#3 U15 au Canada","en":"#3 U15 in Canada"},"detail":null}"##)
        XCTAssertNil(card.headline?.of)
        XCTAssertEqual(card.headlineText(english: false)?.label, "#3 U15 au Canada")
        XCTAssertNil(card.headlineText(english: false)?.detail)
    }

    func testNoHeadlineFallsBackToTheBestRating() throws {
        let card = try card(headline: "null")
        XCTAssertNil(card.headline)
        XCTAssertNil(card.headlineText())
        let empty = try self.card(headline: ##"{"rank":1,"label":{"fr":" ","en":null},"detail":null}"##)
        XCTAssertNil(empty.headlineText(english: false))
    }

    func testStoryWithHeadlineRendersAtStorySize() throws {
        let card = try card(headline: ##"{"rank":1,"of":69,"board":"MS","scope":"province","area":"ON","age":"U15","source":"bcr","label":{"fr":"#1 U15 en Ontario","en":"#1 U15 in Ontario"},"detail":{"fr":"Simple messieurs · Classement BCR","en":"Men's singles · BCR ranking"}}"##)
        let renderer = ImageRenderer(content: ProfileStoryCard(card: card))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertEqual(image.size.width, 1080)
        XCTAssertEqual(image.size.height, 1920)
        try? image.pngData()?.write(to: URL(fileURLWithPath: "/tmp/bcr-story-headline.png"))
    }
}
