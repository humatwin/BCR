import XCTest
@testable import BCR

@MainActor
final class AnnouncementPhotoTests: XCTestCase {
    private var downloads: [String] = []

    private var jpeg: Data {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
            .jpegData(withCompressionQuality: 0.8) { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }
    }

    func testCarouselTurnsDownloadAPhotoOnce() async {
        let store = AnnouncementPhotoStore { id in
            self.downloads.append(id)
            return self.jpeg
        }
        XCTAssertNil(store.cached("a"))
        for _ in 0..<4 {
            let image = await store.load("a")
            XCTAssertNotNil(image)
        }
        XCTAssertNotNil(store.cached("a"))
        XCTAssertEqual(downloads, ["a"])
    }

    func testReplacedPhotoIsDownloaded() async {
        let store = AnnouncementPhotoStore { id in
            self.downloads.append(id)
            return self.jpeg
        }
        _ = await store.load("a")
        _ = await store.load("b")
        XCTAssertEqual(downloads, ["a", "b"])
    }

    func testSimultaneousRequestsShareOneDownload() async {
        let store = AnnouncementPhotoStore { id in
            self.downloads.append(id)
            try await Task.sleep(for: .milliseconds(50))
            return self.jpeg
        }
        async let first = store.load("a")
        async let second = store.load("a")
        let (left, right) = await (first, second)
        XCTAssertNotNil(left)
        XCTAssertTrue(left === right)
        XCTAssertEqual(downloads, ["a"])
    }

    func testDownloadFinishesWhenTheCardLeaves() async throws {
        let store = AnnouncementPhotoStore { id in
            self.downloads.append(id)
            try await Task.sleep(for: .milliseconds(50))
            return self.jpeg
        }
        let card = Task { await store.load("a") }
        try await Task.sleep(for: .milliseconds(10))
        card.cancel()
        _ = await card.value
        XCTAssertNotNil(store.cached("a"))
    }

    func testFailureIsRetriedOnNextDisplay() async {
        let store = AnnouncementPhotoStore { id in
            self.downloads.append(id)
            if self.downloads.count == 1 { throw BCRError.offline }
            return self.jpeg
        }
        let failed = await store.load("a")
        XCTAssertNil(failed)
        let retried = await store.load("a")
        XCTAssertNotNil(retried)
        XCTAssertEqual(downloads, ["a", "a"])
    }
}
