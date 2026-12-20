import SwiftUI
import XCTest
@testable import BCR

/// Fiche (photos d'abord), recherche mise en avant et tournois par circuit (migration 25).
@MainActor
final class SearchCircuitTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    func testPhotosTabComesFirst() {
        XCTAssertEqual(ProfileTab.allCases.first, .photos)
    }

    func testProfileHitReadsProminenceFields() throws {
        let json = #"{"items":[{"id_bcr":"BCR-1","name":"Victor Ma","kind":"competition","best_rating":2071.9,"best_pool":"singles","tournaments":17}]}"#
        let hit = try XCTUnwrap(decoder().decode(ItemsResponse<ProfileHit>.self, from: Data(json.utf8)).items.first)
        XCTAssertEqual(hit.bestRating, 2071.9)
        XCTAssertEqual(hit.bestPool, "singles")
        XCTAssertEqual(hit.tournaments, 17)
        let detail = try XCTUnwrap(PlayerRow.detail(hit))
        XCTAssertTrue(detail.filter(\.isNumber).hasPrefix("2072"))
        XCTAssertTrue(detail.contains("17"))
    }

    func testProfileHitWithoutNewFieldsStillDecodes() throws {
        let json = #"{"items":[{"id_bcr":"BCR-2","name":"Amélie Zyxwvq","kind":"amateur","best_rating":null,"tournaments":0}]}"#
        let hit = try XCTUnwrap(decoder().decode(ItemsResponse<ProfileHit>.self, from: Data(json.utf8)).items.first)
        XCTAssertNil(hit.bestRating)
        XCTAssertNil(PlayerRow.detail(hit))
        let old = #"{"items":[{"id_bcr":"BCR-3","name":"Ancien Format"}]}"#
        XCTAssertNoThrow(try decoder().decode(ItemsResponse<ProfileHit>.self, from: Data(old.utf8)))
    }

    func testEventSummaryReadsCircuit() throws {
        let json = #"{"items":[{"id":"t1","title":"ABC 3 - Sainte-Thérèse 2026 - Yonex","starts_on":"2026-10-31","ends_on":"2026-11-01","circuit":"abc","relation":null,"favorites":[],"favorites_count":0},{"id":"t2","title":"Tournoi de club","starts_on":null,"ends_on":null,"circuit":null}]}"#
        let items = try decoder().decode(ItemsResponse<EventSummary>.self, from: Data(json.utf8)).items
        XCTAssertEqual(items.map(\.circuit), ["abc", nil])
    }

    func testScopesMatchServerValues() {
        XCTAssertEqual(EventScope.allCases.map(\.rawValue), ["all", "main", "other"])
    }

    func testStoryCardRendersAtStorySize() throws {
        let json = #"{"ok":true,"id_bcr":"BCR-1","name":"Éloïse Jean-Pierre","club":"Club de Sherbrooke","city":"Sherbrooke","province":"QC","ratings":[{"pool":"doubles","rating":1712.4,"matches":48,"provisional":false}],"rankings":[{"board":"WD","scope":"canada","rank":12,"of":340}],"season":{"matches":24,"wins":17,"losses":7}}"#
        let card = try decoder().decode(ProfileCard.self, from: Data(json.utf8))
        XCTAssertEqual(card.place, "Club de Sherbrooke · Sherbrooke, QC")
        XCTAssertEqual(card.bestRank?.rank, 12)
        let renderer = ImageRenderer(content: ProfileStoryCard(card: card))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertEqual(image.size.width, 1080)
        XCTAssertEqual(image.size.height, 1920)
        // Contrôle visuel : copie de l'image dans /tmp du Mac (simulateur seulement, sans échec si refusé).
        try? image.pngData()?.write(to: URL(fileURLWithPath: "/tmp/bcr-story-test.png"))
    }
}
