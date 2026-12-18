import AVFoundation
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
        let cover = try AnnouncementPhoto.prepare(data)
        XCTAssertLessThanOrEqual(cover.count, 300000)
        XCTAssertEqual(Array(cover.prefix(3)), [255,216,255])
        let left = try AvatarUploader.prepare(data, crop: AvatarCrop(offset: CGSize(width: 0.5, height: 0)))
        let right = try AvatarUploader.prepare(data, crop: AvatarCrop(offset: CGSize(width: -0.5, height: 0)))
        XCTAssertNotEqual(left, right)
        XCTAssertThrowsError(try AnnouncementPhoto.prepare(Data()))
    }

    func testPhotoAndPlayerLinkAreIndependent() {
        var draft = AnnouncementDraft()
        draft.titleFr = "Test"
        draft.linkKind = .player
        draft.linkTarget = "BCR-001"
        draft.photoJPEG = Data([1,2,3])
        XCTAssertEqual(draft.fields(comparedTo: nil)["photo_jpeg"], .string("AQID"))
        XCTAssertEqual(draft.fields(comparedTo: nil)["link_target"], .string("BCR-001"))
        draft.photoId = "ancienne"
        draft.photoJPEG = nil
        var edit = draft
        edit.bodyFr = "Texte modifié"
        XCTAssertEqual(edit.fields(comparedTo: draft), ["body_fr": "Texte modifié"])
        edit = draft
        edit.photoId = nil
        XCTAssertEqual(edit.fields(comparedTo: draft), ["photo_jpeg": .null])
    }

    func testHighlightSubmission() {
        var draft = HighlightDraft()
        XCTAssertNil(draft.parameters)
        draft.clip = UUID().uuidString
        draft.kind = .matchPoint
        XCTAssertEqual(draft.parameters?["p_kind"], .string("match_point"))
        XCTAssertEqual(draft.parameters?["p_caption"], .null)
        for bad in ["<b>", "a\nb", String(repeating: "A", count: 281)] {
            draft.caption = bad
            XCTAssertNil(draft.parameters)
        }
        draft.caption = "  Finale  "
        XCTAssertEqual(draft.parameters?["p_caption"], .string("Finale"))
    }

    func testApprovalDoesNotImplyPublicVisibility() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let raw = #"{"clip_id":"a","title":{"fr":"Essai"},"state":"approved","visible":false,"suspended":false,"waiting":"consent"}"#
        let clip = try decoder.decode(AdminHighlight.self, from: Data(raw.utf8))
        XCTAssertEqual(clip.status, .consent)
        XCTAssertEqual(clip.actions, [.suspend, .discard])
    }

    func testStagingExportHasJPEGThenPlayableMP4() async throws {
        let url = try XCTUnwrap(SplashVideo.url)
        let source = AVURLAsset(url: url)
        let duration = try await source.load(.duration)
        let tracks = try await source.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let composition = AVMutableComposition()
        let output = try XCTUnwrap(composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        for start in [CMTime.zero, duration] {
            try output.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: track, at: start)
        }
        let prepared = try await HighlightMedia.prepare(composition)
        XCTAssertNotNil(UIImage(data: prepared.body.prefix(prepared.posterBytes)))
        let movie = prepared.body.dropFirst(prepared.posterBytes)
        XCTAssertLessThanOrEqual(movie.count, 32 * 1024 * 1024)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        try movie.write(to: file)
        let seconds = try await AVURLAsset(url: file).load(.duration).seconds
        XCTAssertEqual(seconds, duration.seconds * 2, accuracy: 0.15)
    }
}
