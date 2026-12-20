import XCTest
import SwiftUI
@testable import BCR

@MainActor
final class CrystalTests: XCTestCase {
    func testCrystalOnlyFillsLetters() throws {
        func render(_ elite: Bool) throws -> UIImage {
            let name = Text(verbatim: "Élodie Normandin")
                .font(.headline.bold())
                .bcrElite(elite)
                .foregroundStyle(.white)
                .padding(8)
            let renderer = ImageRenderer(content: name)
            renderer.scale = 3
            return try XCTUnwrap(renderer.uiImage)
        }
        let plain = try render(false)
        let crystal = try render(true)
        XCTAssertEqual(plain.size, crystal.size)
        XCTAssertNotEqual(plain.pngData(), crystal.pngData())
        func mask(_ image: UIImage) throws -> [UInt8] {
            let source = try XCTUnwrap(image.cgImage)
            let context = try XCTUnwrap(CGContext(data: nil, width: source.width, height: source.height,
                bitsPerComponent: 8, bytesPerRow: source.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
            let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            return Array(UnsafeBufferPointer(start: data, count: source.width * source.height))
        }
        let original = try mask(plain)
        let tinted = try mask(crystal)
        XCTAssertFalse(zip(original, tinted).contains { $0 == 0 && $1 > 1 })
    }
}
