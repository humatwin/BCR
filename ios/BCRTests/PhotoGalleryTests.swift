import XCTest
@testable import BCR

final class PhotoGalleryTests: XCTestCase {
    private let staging = BCRConfig.Values(environment: .staging,
                                           baseURL: URL(string: "https://tfhofsevbgrdeypryuqk.supabase.co")!,
                                           publishableKey: "sb_publishable_test_staging_key")
    private let production = BCRConfig.Values(environment: .production,
                                              baseURL: URL(string: "https://lzqcugneykyvfzttbjdm.supabase.co")!,
                                              publishableKey: "sb_publishable_test_production_key")

    func testOrigins() {
        for invalid in ["", "http://example.org", "https://example.org/path", "https://user@example.org", "https://example.org?q=x"] {
            XCTAssertNil(PhotoSite.origin(invalid))
        }
        XCTAssertNotNil(PhotoSite.origin("https://photos.example.org"))
    }

    // Aperçus : jamais de route /preview, toujours bcr_media_url_v1 (service média ou bcr-web).
    func testPreviewsAreSignedByTheMediaServiceOrBcrWeb() {
        XCTAssertEqual(PhotoSite.previewEndpoint(media: "", config: staging)?.absoluteString,
                       "https://tfhofsevbgrdeypryuqk.supabase.co/functions/v1/bcr-web/bcr_media_url_v1")
        XCTAssertEqual(PhotoSite.previewEndpoint(media: nil, config: production)?.absoluteString,
                       "https://lzqcugneykyvfzttbjdm.supabase.co/functions/v1/bcr-web/bcr_media_url_v1")
        XCTAssertEqual(PhotoSite.previewEndpoint(media: "", config: production)?.host, "lzqcugneykyvfzttbjdm.supabase.co")
        XCTAssertEqual(PhotoSite.previewEndpoint(media: "https://media.example.org", config: production)?.absoluteString,
                       "https://media.example.org/bcr_media_url_v1")
        // Adresse de service non chiffrée : refusée, jamais en clair.
        XCTAssertNil(PhotoSite.previewEndpoint(media: "http://media.example.org", config: production))
    }

    func testOnlySignedPreviewsOfTheConfiguredProjectAreShown() throws {
        let id = UUID()
        let raw = id.uuidString.lowercased()
        let thumb = try XCTUnwrap(URL(string: "https://lzqcugneykyvfzttbjdm.supabase.co/storage/v1/object/sign/bcr-previews/\(raw)/thumb?token=t"))
        let large = try XCTUnwrap(URL(string: "https://lzqcugneykyvfzttbjdm.supabase.co/storage/v1/object/sign/bcr-previews/\(raw)/watermarked?token=t"))
        XCTAssertTrue(PhotoSite.acceptsSigned(thumb, id: id, large: false, config: production))
        XCTAssertTrue(PhotoSite.acceptsSigned(large, id: id, large: true, config: production))
        XCTAssertFalse(PhotoSite.acceptsSigned(thumb, id: id, large: true, config: production))
        XCTAssertFalse(PhotoSite.acceptsSigned(thumb, id: id, large: false, config: staging))
        XCTAssertFalse(PhotoSite.acceptsSigned(thumb, id: UUID(), large: false, config: production))
        let original = try XCTUnwrap(URL(string: "https://lzqcugneykyvfzttbjdm.supabase.co/storage/v1/object/sign/bcr-originals/\(raw)/source"))
        XCTAssertFalse(PhotoSite.acceptsSigned(original, id: id, large: true, config: production))
    }

    func testPagesIgnoreDuplicatesAndBadIDs() {
        let first = UUID(), next = UUID()
        let page = PlayerMediaPage(items: [first.uuidString, "?", next.uuidString, next.uuidString.lowercased()]
            .map { .init(mediaId: $0, publishedAt: nil) })
        XCTAssertEqual(PhotoSite.append(page, to: [first]), [first, next])
    }

    func testStudioLinkCarriesOnlyAOneTimeCodeInTheFragment() throws {
        let base = try XCTUnwrap(PhotoSite.origin("https://bcrapp.ca"))
        let code = String(repeating: "0123456789abcdef", count: 4)
        let link = PhotoSite.studio(base, code: code)
        XCTAssertEqual(link.absoluteString, "https://bcrapp.ca/photographe#connexion=" + code)
        XCTAssertNil(link.query)
        // Code inattendu : le site s'ouvre sans code et propose la connexion.
        for bad in ["", "abc", code.uppercased(), String(code.dropLast()) + "&", code + "0", "eyJhbGciOi.jwt.sig"] {
            XCTAssertEqual(PhotoSite.studio(base, code: bad).absoluteString, "https://bcrapp.ca/photographe")
        }
    }
}
