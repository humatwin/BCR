import XCTest
@testable import BCR

/// Live YouTube (migration 40, `bcr_live_v1`) : lecture de la réponse, identifiant sûr, règles
/// d'affichage (jamais « en direct » sans l'accord de l'administrateur) et adresse du lecteur.
final class YouTubeLiveTests: XCTestCase {
    private func live(status: String = "live", youtube: String? = "dQw4w9WgXcQ") throws -> YouTubeLive {
        let id = youtube.map { "\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" } ?? "null"
        let json = """
        {"ok":true,"live":{"id":"7d0c1f4e-0000-4000-8000-000000000001","title":"Finale simple messieurs",
        "youtube_id":\(id),"status":"\(status)","player_a":"Alex Roy","player_b":"Sam Lee",
        "score_a":14,"score_b":6,"games_a":1,"games_b":0,"server":"a","board":true,"revision":3,
        "started_at":"2026-12-20T18:00:00+00:00","ended_at":null,"updated_at":"2026-12-20T18:20:00+00:00"}}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try XCTUnwrap(decoder.decode(YouTubeLiveResponse.self, from: Data(json.utf8)).live)
    }

    func testDecodesTheContract() throws {
        let item = try live()
        XCTAssertEqual(item.title, "Finale simple messieurs")
        XCTAssertEqual(item.videoID, "dQw4w9WgXcQ")
        XCTAssertEqual([item.scoreA, item.scoreB, item.gamesA, item.gamesB], [14, 6, 1, 0])
        XCTAssertEqual(item.server, "a")
        XCTAssertTrue(item.board)
    }

    func testNoLiveIsNull() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(YouTubeLiveResponse.self, from: Data(#"{"ok":true,"live":null}"#.utf8))
        XCTAssertNil(response.live)
    }

    func testOnAirOnlyWhenTheAdminSetsItLive() throws {
        XCTAssertTrue(try live(status: "live").isOnAir)
        let scheduled = try live(status: "scheduled")
        XCTAssertTrue(scheduled.isWatchable)
        XCTAssertFalse(scheduled.isOnAir)
        XCTAssertFalse(try live(status: "ended").isWatchable)
        XCTAssertFalse(try live(status: "inconnu").isWatchable)
    }

    func testNothingToWatchWithoutAVideo() throws {
        let item = try live(youtube: nil)
        XCTAssertNil(item.videoID)
        XCTAssertFalse(item.isWatchable)
        XCTAssertFalse(item.isOnAir)
    }

    func testOnlyElevenSafeCharactersReachThePage() throws {
        XCTAssertTrue(YouTubeEmbed.isValidID("abc_DEF-123"))
        for bad in ["", "short", "abc_DEF-1234", "abc DEF-123", "abc\"onload=x", "<script>aaa", "abc_DEF-12é", "abc_DEF-12/"] {
            XCTAssertFalse(YouTubeEmbed.isValidID(bad), bad)
            XCTAssertNil(YouTubeEmbed.playerURL(videoID: bad, origin: "https://ca.bcrapp.designpreview"), bad)
        }
        XCTAssertNil(try live(youtube: "abc\"onload=x").videoID)
    }

    func testPlayerURLUsesTheNoCookieDomainAndNamesTheApp() throws {
        let url = try XCTUnwrap(YouTubeEmbed.playerURL(videoID: "dQw4w9WgXcQ", origin: "https://ca.bcrapp.designpreview"))
        XCTAssertEqual(url.host, "www.youtube-nocookie.com")
        XCTAssertEqual(url.path, "/embed/dQw4w9WgXcQ")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "origin" }?.value, "https://ca.bcrapp.designpreview")
        XCTAssertEqual(items.first { $0.name == "playsinline" }?.value, "1")
    }

    func testOnlyYouTubeHostsStayInThePlayer() {
        for host in ["www.youtube-nocookie.com", "youtube.com", "www.youtube.com", "r1---sn.googlevideo.com", "i.ytimg.com"] {
            XCTAssertTrue(YouTubeEmbed.isPlayerHost(host), host)
        }
        for host in ["evilyoutube.com", "youtube.com.evil.example", "example.org", ""] {
            XCTAssertFalse(YouTubeEmbed.isPlayerHost(host), host)
        }
        XCTAssertFalse(YouTubeEmbed.isPlayerHost(nil))
    }
}
