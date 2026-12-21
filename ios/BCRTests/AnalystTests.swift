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
    func testProfileOfBundledMatchUsesOnlyRecognisedShots() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource:"AnalystSample",withExtension:"json"))
        let report = try JSONDecoder().decode(AnalystReport.self,from:Data(contentsOf:url))
        let review = try XCTUnwrap(report.shuttle)
        let a = MatchProfile(review,opponent:false,doubles:false,movement:report.mine)
        let b = MatchProfile(review,opponent:true,doubles:false,movement:report.opponent)
        XCTAssertEqual(a.rallies,68)
        XCTAssertEqual(a.average,6.5)
        XCTAssertEqual(a.longest?.strokes.count,22)
        // Services et frappes non reconnues sont exclus de la répartition.
        XCTAssertEqual([a.classified,b.classified],[87,93])
        XCTAssertNil(a.counts[.unknown])
        XCTAssertNil(a.counts[.serve])
        XCTAssertEqual(a.style,.net)
        XCTAssertEqual(b.style,.net)
        XCTAssertEqual(a.share(.net),36.0/87,accuracy:0.0001)
        XCTAssertEqual(a.advice,[.split,.start])
        XCTAssertEqual(b.advice,[.rear,.split,.start])
    }

    func testAdviceFollowsShotMixAndFormation() {
        func rally(_ shots: [RallyTag.Shot], at t: Double) -> AutoRally {
            AutoRally(strokes:shots.enumerated().map { AutoStroke(time:t+Double($0.offset),mine:$0.offset % 2 == 0,shot:$0.element) },
                      end:t+Double(shots.count),finish:.unknown)
        }
        // Mon côté joue les indices pairs : beaucoup de lobs, aucune attaque, peu de filet.
        let defensive = (0..<12).map { rally([.serve,.smash,.lift,.smash,.lift,.drop,.clear,.smash],at:Double($0*20)) }
        let review = ShuttleReview(sampled:100,visible:100,sequences:defensive)
        let mine = MatchProfile(review,opponent:false,doubles:false,movement:nil)
        XCTAssertEqual(mine.style,.defence)
        XCTAssertEqual(mine.advice,[.lowerLifts,.attack,.net])
        let other = MatchProfile(review,opponent:true,doubles:false,movement:nil)
        XCTAssertEqual(other.style,.attack)
        XCTAssertNil(other.counts[.lift])

        // Trop peu de frappes reconnues : aucun style ni conseil tiré de la répartition.
        let short = MatchProfile(ShuttleReview(sampled:10,visible:10,sequences:[rally([.serve,.lift,.lift],at:0)]),
                                 opponent:false,doubles:false,movement:nil)
        XCTAssertNil(short.style)
        XCTAssertEqual(short.advice,[.split,.start])

        var side = Movement()
        side.seconds = 100
        side.parallel = 80
        let doubles = MatchProfile(ShuttleReview(sampled:10,visible:10,sequences:[]),opponent:false,doubles:true,movement:side)
        XCTAssertEqual(doubles.advice.first,.rotation)
        side.parallel = 20
        XCTAssertEqual(MatchProfile(ShuttleReview(sampled:10,visible:10,sequences:[]),opponent:false,doubles:true,movement:side).advice.first,.defence)
    }

    func testShuttleTrackSurvivesSavingAndIsErased() throws {
        let dots = [ShuttleDot(time:0.5,image:FloorPoint(0.25,0.75),confidence:0.9),
                    ShuttleDot(time:1.25,image:FloorPoint(0.5,0.125),confidence:0.6)]
        let decoded = AnalystTrack.decode(AnalystTrack.encode(dots))
        XCTAssertEqual(decoded.map(\.time),[0.5,1.25])
        XCTAssertEqual(decoded.map(\.image.x),[0.25,0.5])
        XCTAssertEqual(decoded.map(\.image.y),[0.75,0.125])
        XCTAssertEqual(AnalystTrack.decode(Data([1,2,3])).count,0)
        let subject = UUID(), report = UUID()
        defer { AnalystTrack.erase(subject:subject) }
        try AnalystTrack.save(dots,report:report,subject:subject)
        XCTAssertEqual(AnalystTrack.load(report:report,subject:subject).count,2)
        XCTAssertTrue(AnalystTrack.load(report:report,subject:UUID()).isEmpty)
        AnalystTrack.remove(report:report,subject:subject)
        XCTAssertTrue(AnalystTrack.load(report:report,subject:subject).isEmpty)
        try AnalystTrack.save(dots,report:report,subject:subject)
        AnalystTrack.erase(subject:subject)
        XCTAssertTrue(AnalystTrack.load(report:report,subject:subject).isEmpty)
    }
}

extension AnalystTests {
    func testDemoClipIsOptionalAndReleaseExcludesIt() throws {
        // Sans fichiers locaux, l'exemple reste sans vidéo ; avec, la trajectoire suit l'extrait.
        if let clip = AnalystDemo.load() {
            XCTAssertTrue(FileManager.default.fileExists(atPath: clip.url.path))
            XCTAssertTrue(clip.dots.allSatisfy { $0.time >= 0 })
        }
        XCTAssertEqual(AnalystDemo.offset, 240)
    }
}
