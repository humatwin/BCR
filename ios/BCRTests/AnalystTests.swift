import XCTest
@testable import BCR

final class AnalystTests: XCTestCase {
    func testProjectionAndMirroredEnds() throws {
        let map = try XCTUnwrap(CourtMap(CourtMap.initial))
        let expected = [FloorPoint(0,0),FloorPoint(6.1,0),FloorPoint(6.1,13.4),FloorPoint(0,13.4)]
        for (image, floor) in zip(CourtMap.initial,expected) {
            let point = try XCTUnwrap(map.floor(image))
            XCTAssertEqual(point.x,floor.x,accuracy:0.0001)
            XCTAssertEqual(point.y,floor.y,accuracy:0.0001)
        }
        XCTAssertNil(map.floor(FloorPoint(0,0)))
        XCTAssertNil(CourtMap(Array(repeating:.zero,count:4)))
        XCTAssertNil(CourtMap(CourtMap.initial.reversed()))
        XCTAssertNil(CourtMap.half(FloorPoint(0,2),near:true))
        XCTAssertEqual(CourtMap.half(FloorPoint(6.1,0),near:false),FloorPoint(0,6.7))
        let setup = AnalystSetup(changes:[70,120])
        XCTAssertTrue(setup.isNear(at:0))
        XCTAssertFalse(setup.isNear(at:70))
        XCTAssertTrue(setup.isNear(at:120))
    }

    func testGapsJumpsAndAmbiguousDetectionsAreNotBilledAsMovement() {
        var track = MovementTracker(doubles:false,duration:10)
        let a = FloorPoint(1,2), b = FloorPoint(5,5)
        track.observe([a],at:0)
        track.observe([b],at:0.1)
        track.observe([a,b],at:0.2)
        track.observe([a],at:0.3)
        track.observe([b],at:3)
        track.observe([b],at:3.2)
        let result = track.finish()
        XCTAssertEqual(result.distance,0)
        XCTAssertEqual(result.seconds,0.2,accuracy:0.001)
        XCTAssertFalse(result.reliable(10))
    }

    func testDoublesPartnersCanSwitchDetectionOrderWithoutAddingDistance() {
        var track = MovementTracker(doubles:true,duration:4)
        let a = FloorPoint(1,3), b = FloorPoint(5,3)
        for i in 0...20 { track.observe(i.isMultiple(of:2) ? [a,b] : [b,a],at:Double(i)/5) }
        let stats = track.finish()
        XCTAssertEqual(stats.distance,0)
        XCTAssertEqual(stats.parallel,4)
        XCTAssertEqual(stats.spacing/stats.seconds,4)
        XCTAssertEqual(stats.zones.reduce(0,+),stats.seconds,accuracy:0.0001)
        XCTAssertEqual(stats.zones[3],2,accuracy:0.0001)
        XCTAssertNil(stats.fastShare)
        XCTAssertFalse(stats.reliable(4))
    }

    func testReturnPaceAndZones() {
        var track = MovementTracker(doubles:false,duration:4)
        for i in 0...20 {
            track.observe([FloorPoint(3.05,i < 6 ? 3.35 : (i < 13 ? 1.0 : 3.35))],at:Double(i)/5)
        }
        let stats = track.finish()
        XCTAssertTrue(stats.reliable(4))
        XCTAssertEqual(stats.recoveries.count,1)
        XCTAssertEqual(stats.netVisits,1)
        XCTAssertGreaterThan(stats.peak,1)
        XCTAssertEqual(stats.lateral,0)
        XCTAssertEqual(stats.zones.reduce(0,+),4,accuracy:0.001)
        XCTAssertNil(PaceGroups.threshold(Array(repeating:1.0,count:18)))
        XCTAssertEqual(PaceGroups.threshold([0,0,0,0,4,4,4,4]),2)
    }

    func testRallyIntervalsCannotOverlapOrRunOffVideo() {
        let existing = [RallyTag(start:1,end:3)]
        XCTAssertFalse(RallyTag(start:2,end:4).fits(existing,duration:10))
        XCTAssertFalse(RallyTag(start:4,end:3).fits(existing,duration:10))
        XCTAssertFalse(RallyTag(start:3,end:12).fits(existing,duration:10))
        XCTAssertTrue(RallyTag(start:3,end:10).fits(existing,duration:10))
    }

    func testBundledSampleAndKeys() throws {
        XCTAssertNotNil(Bundle.main.url(forResource:"AnalystPerson",withExtension:"mlmodelc"))
        let url = try XCTUnwrap(Bundle.main.url(forResource:"AnalystSample",withExtension:"json"))
        let sample = try JSONDecoder().decode(AnalystReport.self,from:Data(contentsOf:url))
        XCTAssertEqual(sample.duration, 2290.36, accuracy: 0.01)
        XCTAssertFalse(sample.doubles)
        XCTAssertTrue(sample.mine.reliable(sample.duration))
        XCTAssertTrue(try XCTUnwrap(sample.opponent).reliable(sample.duration))
        XCTAssertTrue(sample.rallies.isEmpty)
        for language in ["fr","en","zh-Hans"] {
            let bundle = try XCTUnwrap(Bundle(path:XCTUnwrap(Bundle.main.path(forResource:language,ofType:"lproj"))))
            for key in ["title","sample","sample.detail","sample.note","tag.end %@","credits %lld","price.month %@","zone %lld %lld %@",
                        "preview.title","preview.found %lld","preview.points %lld %lld","preview.ends %lld %lld",
                        "preview.detail","preview.open","preview.adjust"] +
                RallyTag.Shot.allCases.map({ "shot." + $0.rawValue }) +
                RallyTag.Ending.allCases.map({ "ending." + $0.rawValue }) {
                let id = "analyst." + key
                XCTAssertNotEqual(bundle.localizedString(forKey:id,value:nil,table:nil),id)
            }
        }
    }

    func testPendingReportSurvivesRelaunchWithSameIDAndSeparateAccounts() throws {
        let user = UUID()
        let body = Data("{\"sub\":\"\(user)\"}".utf8).base64EncodedString().replacingOccurrences(of:"=",with:"")
        XCTAssertEqual(try AnalystAPI.scope("a."+body+".c"),user)
        XCTAssertThrowsError(try AnalystAPI.scope("invalid"))
        let api = AnalystAPI(subject:user,base:URL(string:"https://example.test"))
        let file = try AnalystArchive.file(api)
        defer { try? FileManager.default.removeItem(at:file) }
        let report = AnalystReport(id:UUID(),date:Date(),duration:8,doubles:false,mine:Movement(),opponent:nil)
        try AnalystArchive(pending:report).save(api)
        XCTAssertEqual(try AnalystArchive.load(api).pending?.id,report.id)
        XCTAssertNil(try AnalystArchive.load(AnalystAPI(subject:UUID(),base:api.base)).pending)
        XCTAssertNil(try AnalystArchive.load(AnalystAPI(subject:user,base:nil)).pending)
    }
}

extension AnalystTests {
    func testOverviewOfBundledMatch() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource:"AnalystSample",withExtension:"json"))
        let report = try JSONDecoder().decode(AnalystReport.self,from:Data(contentsOf:url))
        let review = try XCTUnwrap(report.shuttle)
        let a = MatchOverview(review,opponent:false), b = MatchOverview(review,opponent:true)
        XCTAssertEqual(a.rallies,68)
        XCTAssertEqual(a.average,6.5)
        XCTAssertEqual(a.longest?.strokes.count,22)
        XCTAssertEqual(a.strength,.long)
        XCTAssertEqual(a.focus,.short)
        XCTAssertEqual(b.focus,.long)
        XCTAssertNil(b.strength)
        XCTAssertEqual([a.earlyServe,a.earlyReceive,b.earlyServe,b.earlyReceive],[8,2,4,7])
        XCTAssertEqual([a.record(.net).won,a.record(.net).decided],[19,26])
        XCTAssertEqual([a.unknown,b.unknown],[96,98])
        XCTAssertEqual([a.rear,a.rushed,b.rear,b.rushed],[26,8,23,5])
        XCTAssertEqual([a.highRear,b.highRear],[2,1])
        XCTAssertEqual(b.best,.short)
        XCTAssertEqual(a.ratio,"—")
        XCTAssertEqual(a.errors.count+b.errors.count,36)
        XCTAssertEqual(a.winners+b.winners,20)
    }

    func testReviewDoesNotInferUnforcedErrors() throws {
        let serve = AutoStroke(time:0,mine:false,shot:.serve)
        let reply = AutoStroke(time:0.7,mine:true,shot:.unknown,rearCourt:true)
        let loss = AutoRally(strokes:[serve,reply],end:1,finish:.net)
        let win = AutoRally(strokes:[serve,reply],end:1,finish:.winner)
        let missing = AutoRally(strokes:[serve,reply],end:1,finish:.unknown)
        var data = ShuttleReview(sampled:20,visible:20,sequences:[loss,loss,win,missing])
        data.sequences[0].unforced = true
        let before = MatchOverview(data,opponent:false)
        XCTAssertEqual(before.ratio,"—")
        XCTAssertEqual(before.earlyReceive,2)
        XCTAssertEqual(before.record(.short).decided,3)
        XCTAssertEqual(before.rushed,4)
        XCTAssertNil(before.focus)
        data.sequences[1].unforced = false
        let copy = try JSONDecoder().decode(ShuttleReview.self,from:JSONEncoder().encode(data))
        let after = MatchOverview(copy,opponent:false)
        XCTAssertEqual(after.direct,1)
        XCTAssertNotEqual(after.ratio,"—")
        XCTAssertEqual(MatchOverview(copy,opponent:true).direct,0)
        data.sequences[0].unforced = false
        XCTAssertEqual(MatchOverview(data,opponent:false).ratio,"—")
    }
}
