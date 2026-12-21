import XCTest
@testable import BCR

final class PhotoGalleryTests: XCTestCase {
    func testOriginsAndPreviews() throws {
        for invalid in ["", "http://example.org", "https://example.org/path", "https://user@example.org", "https://example.org?q=x"] {
            XCTAssertNil(PhotoSite.origin(invalid))
        }
        let base = try XCTUnwrap(PhotoSite.origin("https://photos.example.org"))
        let id = UUID()
        XCTAssertEqual(PhotoSite.preview(base, id: id, large: true).absoluteString,
                       "https://photos.example.org/preview?id=" + id.uuidString.lowercased() + "&large=1")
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
