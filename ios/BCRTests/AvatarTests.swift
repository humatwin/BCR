import UIKit
import XCTest
@testable import BCR

/// Photo de profil : recadrage carré de 512 px en JPEG sous 1 Mo, et lien public complet.
@MainActor
final class AvatarTests: XCTestCase {
    private func image(width: CGFloat, height: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            UIColor.blue.setFill()
            context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        }.pngData()!
    }

    func testLandscapeIsCroppedToA512Square() throws {
        let jpeg = try AvatarUploader.prepare(image(width: 1600, height: 900))
        let result = try XCTUnwrap(UIImage(data: jpeg))
        XCTAssertEqual(result.size.width * result.scale, 512)
        XCTAssertEqual(result.size.height * result.scale, 512)
        XCTAssertLessThanOrEqual(jpeg.count, AvatarUploader.maxBytes)
        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
    }

    func testPortraitIsCroppedToA512Square() throws {
        let jpeg = try AvatarUploader.prepare(image(width: 300, height: 700))
        let result = try XCTUnwrap(UIImage(data: jpeg))
        XCTAssertEqual(result.size.width * result.scale, 512)
        XCTAssertEqual(result.size.height * result.scale, 512)
    }

    func testUnreadableDataIsRefused() {
        XCTAssertThrowsError(try AvatarUploader.prepare(Data("pas une image".utf8)))
    }

    func testRelativePathBecomesAStagingURL() throws {
        let url = try XCTUnwrap(AvatarCache.absolute("storage/v1/object/public/bcr-avatars/BCR-1/avatar.jpg?v=42"))
        XCTAssertEqual(url.host, BCRConfig.baseURL.host)
        XCTAssertEqual(url.path, "/storage/v1/object/public/bcr-avatars/BCR-1/avatar.jpg")
        XCTAssertEqual(url.query, "v=42")
    }
}
