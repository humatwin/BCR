import UIKit
import XCTest
@testable import BCR

@MainActor
final class ProfileMediaTests: XCTestCase {
    private let wide = CGSize(width: 1000, height: 500)

    func testZoomAndPanUseSameFramingAtAnyResolution() {
        let crop = AvatarCrop().adjusted(wide, zoom: 2, translation: CGSize(width: 0.4, height: -0.2))
        let preview = crop.rect(wide, side: 256)
        let final = crop.rect(wide, side: 512)
        XCTAssertEqual(preview.applying(CGAffineTransform(scaleX: 2, y: 2)), final)
        XCTAssertEqual(final.width, 2048)
        XCTAssertEqual(final.midX, 460.8, accuracy: 0.001)
        XCTAssertEqual(final.midY, 153.6, accuracy: 0.001)
    }

    func testEdgesNeverExposeEmptySpace() {
        let crop = AvatarCrop().adjusted(wide, zoom: 0.5, translation: CGSize(width: 4, height: -6))
        XCTAssertEqual(crop.rect(wide, side: 512), CGRect(x: 0, y: 0, width: 1024, height: 512))
        let shifted = crop.adjusted(wide, zoom: 7, translation: CGSize(width: -30, height: 60))
        XCTAssertEqual(shifted.zoom, 5)
        XCTAssertEqual(shifted.rect(wide, side: 512).maxX, 512)
        XCTAssertEqual(shifted.rect(wide, side: 512).minY, 0)
    }

    func testPhotoIsReencodedAndSelectedCropChangesFile() throws {
        let image = UIGraphicsImageRenderer(size: wide).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(origin: .zero, size: wide))
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 500, height: 500))
        }
        let data = try XCTUnwrap(image.pngData())
        let left = try AvatarUploader.prepare(data, crop: AvatarCrop(offset: CGSize(width: 0.5, height: 0)))
        let right = try AvatarUploader.prepare(data, crop: AvatarCrop(offset: CGSize(width: -0.5, height: 0)))
        XCTAssertNotEqual(left, right)
    }
}
