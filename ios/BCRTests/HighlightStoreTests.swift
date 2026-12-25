import XCTest
@testable import BCR

final class HighlightStoreTests: XCTestCase {
    private var directory: URL!
    private let clip = "0a341806-b0fe-4c76-821b-6872a3fde959"
    private let other = "1b341806-b0fe-4c76-821b-6872a3fde959"

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private actor Counter {
        private(set) var value = 0
        func add() { value += 1 }
    }

    private func store(_ counter: Counter, bytes: Int = 10, limit: Int = 1_000, maxAge: TimeInterval = 86_400) -> HighlightStore {
        HighlightStore(directory: directory, limit: limit, maxAge: maxAge) { _, _, _ in
            await counter.add()
            try await Task.sleep(for: .milliseconds(50))
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data(count: bytes).write(to: file)
            return file
        }
    }

    func testVideoSurvivesRestartWithoutNewDownload() async throws {
        let counter = Counter()
        let first = try await store(counter).load(clip, .clip)
        // Une nouvelle instance correspond à un redémarrage de l'app.
        let restarted = store(counter)
        XCTAssertEqual(restarted.cached(clip, .clip), first)
        let again = try await restarted.load(clip, .clip)
        XCTAssertEqual(again, first)
        let downloads = await counter.value
        XCTAssertEqual(downloads, 1)
    }

    func testSimultaneousRequestsShareOneDownload() async throws {
        let counter = Counter()
        let store = store(counter)
        let clip = clip
        async let a = store.load(clip, .clip)
        async let b = store.load(clip, .clip)
        let (left, right) = try await (a, b)
        XCTAssertEqual(left, right)
        let downloads = await counter.value
        XCTAssertEqual(downloads, 1)
    }

    func testPrefetchKeepsEveryVideoAndSkipsThoseAlreadyThere() async throws {
        let counter = Counter()
        let store = store(counter)
        _ = try await store.load(clip, .clip)
        await store.prefetch([clip, other], network: .wifi)
        await store.prefetch([clip, other], network: .wifi)
        XCTAssertNotNil(store.cached(clip, .clip))
        XCTAssertNotNil(store.cached(other, .clip))
        let downloads = await counter.value
        XCTAssertEqual(downloads, 2)
    }

    func testPrefetchStaysOnWiFiAndContinuesAfterAFailure() async {
        let directory = directory!
        let failing = clip
        let store = HighlightStore(directory: directory) { clip, _, network in
            guard network == .wifi, clip != failing else { throw URLError(.notConnectedToInternet) }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data(count: 10).write(to: file)
            return file
        }
        await store.prefetch([clip, other], network: .wifi)
        XCTAssertNil(store.cached(clip, .clip))
        XCTAssertNotNil(store.cached(other, .clip))
    }

    func testVideoOnScreenRetriesWhenWiFiOnlyRequestFails() async throws {
        let store = HighlightStore(directory: directory) { _, _, network in
            try await Task.sleep(for: .milliseconds(100))
            guard network == .any else { throw URLError(.notConnectedToInternet) }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data(count: 10).write(to: file)
            return file
        }
        let clip = clip
        async let prefetch: Void = store.prefetch([clip], network: .wifi)
        try await Task.sleep(for: .milliseconds(20))
        _ = try await store.load(clip, .clip)
        await prefetch
        XCTAssertNotNil(store.local(clip, .clip))
    }

    func testFailureIsNotKept() async {
        let store = HighlightStore(directory: directory) { _, _, _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await store.load(clip, .clip)
            XCTFail("Un échec réseau doit remonter")
        } catch {}
        XCTAssertNil(store.cached(clip, .clip))
    }

    func testOnlyUUIDBecomesAFileName() async {
        let counter = Counter()
        let store = store(counter)
        XCTAssertNil(store.cached("../secret", .clip))
        do {
            _ = try await store.load("../secret", .clip)
            XCTFail("Identifiant invalide accepté")
        } catch {}
        let downloads = await counter.value
        XCTAssertEqual(downloads, 0)
    }

    func testOldestFileLeavesWhenLimitIsReached() async throws {
        let counter = Counter()
        let store = store(counter, bytes: 600)
        let old = try await store.load(clip, .clip)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: old.path)
        _ = try await store.load(other, .clip)
        XCTAssertNil(store.cached(clip, .clip))
        XCTAssertNotNil(store.cached(other, .clip))
    }

    func testUnusedFileLeavesAfterMaxAge() async throws {
        let counter = Counter()
        let store = store(counter)
        let old = try await store.load(clip, .clip)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-90_000)], ofItemAtPath: old.path)
        _ = try await store.load(other, .poster)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
    }
}
