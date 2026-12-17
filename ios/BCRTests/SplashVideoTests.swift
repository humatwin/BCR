import AVFoundation
import XCTest
@testable import BCR

/// Vidéo d'ouverture : fichier embarqué et lisible, et cas où elle ne doit pas passer.
@MainActor
final class SplashVideoTests: XCTestCase {
    func testVideoIsBundledAndPlayable() async throws {
        let url = try XCTUnwrap(SplashVideo.url, "BCRSplash.mp4 doit être dans l'app")
        let asset = AVURLAsset(url: url)
        let playable = try await asset.load(.isPlayable)
        XCTAssertTrue(playable)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertLessThan(seconds, SplashVideo.timeout, "le filet de sécurité doit dépasser la vidéo")
        let bytes = try XCTUnwrap(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        XCTAssertLessThan(bytes, 2_000_000, "la vidéo d'ouverture doit rester légère")
    }

    func testPlaysOnANormalLaunch() {
        XCTAssertTrue(SplashVideo.shouldPlay(arguments: [], environment: [:], reduceMotion: false, hasVideo: true))
    }

    func testSkippedWithReduceMotion() {
        XCTAssertFalse(SplashVideo.shouldPlay(arguments: [], environment: [:], reduceMotion: true, hasVideo: true))
    }

    func testSkippedWhenTheFileIsMissing() {
        XCTAssertFalse(SplashVideo.shouldPlay(arguments: [], environment: [:], reduceMotion: false, hasVideo: false))
    }

    func testSkippedDuringUnitTests() {
        XCTAssertFalse(SplashVideo.shouldPlay(
            arguments: [], environment: ["XCTestConfigurationFilePath": "/tmp/x"], reduceMotion: false, hasVideo: true))
        XCTAssertFalse(SplashVideo.shouldPlay(), "le lancement réel des tests ne doit pas montrer la vidéo")
    }

    func testDebugArgumentSkipsIt() {
        #if DEBUG
        XCTAssertFalse(SplashVideo.shouldPlay(
            arguments: ["BCR", "-BCRNoSplash"], environment: [:], reduceMotion: false, hasVideo: true))
        #endif
    }
}
