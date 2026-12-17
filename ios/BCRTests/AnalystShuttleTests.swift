import XCTest
import simd
@testable import BCR

final class AnalystShuttleTests: XCTestCase {
    private let setup = AnalystSetup()
    private func screen(_ x: Double, _ y: Double) -> FloorPoint {
        let m = CourtMap(setup.corners)!.inverse.inverse
        let h = m * SIMD3(x/6.1,y/13.4,1)
        return FloorPoint(h.x,h.y)/h.z
    }

    private func analysis(doubles: Bool = false, players: [PlayerFrame] = []) throws -> ShuttleAnalysis {
        var config = setup
        config.doubles = doubles
        return ShuttleAnalysis(map:try XCTUnwrap(CourtMap(setup.corners)),setup:config,players:players,
                               classifier:try StrokeClassifier.load())
    }

    private func descent(_ x: Double, _ y: Double) -> [ShuttleDot] {
        let end = screen(x,y)
        return (0...19).map { i in
            let p = end - FloorPoint(0.015,0.022)*Double(max(0,10-i))
            return ShuttleDot(time:Double(i)/30,image:p,confidence:0.8)
        }
    }

    func testLineCallsRequireAMarginAndUseTheCorrectDiscipline() throws {
        let singles = try analysis(), doubles = try analysis(doubles:true)
        let alley = descent(0.23,4)
        XCTAssertEqual(singles.outcome(alley,hit:0,end:10,near:true),.out)
        XCTAssertEqual(doubles.outcome(alley,hit:0,end:10,near:true),.winner)
        XCTAssertEqual(singles.outcome(descent(0.46,4),hit:0,end:10,near:true),.unknown)
        XCTAssertEqual(singles.outcome(descent(3,9),hit:0,end:10,near:false),.winner)
        XCTAssertEqual(singles.outcome(descent(3,9),hit:0,end:10,near:true),.unknown)
        XCTAssertEqual(singles.outcome(descent(3,13.8),hit:0,end:10,near:false),.out)
    }

    func testNoPointFromACutTrackingLossOrUnclearNetLanding() throws {
        let model = try analysis()
        var fall = descent(3,2)
        XCTAssertEqual(model.outcome(Array(fall.prefix(11)),hit:0,end:10,near:true),.unknown)
        fall[9] = ShuttleDot(time:0.30,image:fall[9].image,confidence:0.45)
        XCTAssertEqual(model.outcome(fall,hit:0,end:10,near:true),.unknown)
        XCTAssertEqual(model.outcome(descent(3,6.7),hit:0,end:10,near:true),.unknown)
        XCTAssertFalse(try model.review([],sampled:100).usable)
        XCTAssertFalse(try model.review(fall,sampled:20).usable)
    }

    func testAbruptImpactAndDropAtTheNet() throws {
        let model = try analysis()
        var fall = descent(3,6.7)
        let base = screen(3,6.7)
        for i in 0...10 {
            let t = Double(i)/30
            let p = i == 0 ? base-FloorPoint(0.11,0.15) : base-FloorPoint(0,0.016*Double(10-i))
            fall[i] = ShuttleDot(time:t,image:p,confidence:0.84)
        }
        XCTAssertEqual(model.outcome(fall,hit:0,end:10,near:true),.net)
    }

    func testPointOwnershipAndUnresolvedResults() {
        let stroke = AutoStroke(time:0.3,mine:false,shot:.smash)
        XCTAssertEqual(AutoRally(strokes:[stroke],end:1,finish:.out).won,true)
        XCTAssertEqual(AutoRally(strokes:[stroke],end:1,finish:.net).won,true)
        XCTAssertEqual(AutoRally(strokes:[stroke],end:1,finish:.winner).won,false)
        XCTAssertNil(AutoRally(strokes:[stroke],end:1,finish:.unknown).won)
    }

    func testBundledClassifiersExampleAndTranslations() throws {
        XCTAssertNotNil(Bundle.main.url(forResource:"AnalystTrackNet",withExtension:"mlmodelc"))
        let classifier = try StrokeClassifier.load()
        XCTAssertEqual(classifier.predict(flight:1.7,from:FloorPoint(3,12.8),to:FloorPoint(2,0.5),
                                          incoming:1.5,previous:FloorPoint(4,1)),.clear)
        XCTAssertEqual(classifier.predict(flight:0.05,from:.zero,to:.zero,incoming:nil,previous:nil),.unknown)
        let sample = try XCTUnwrap(Bundle.main.url(forResource:"AnalystSample",withExtension:"json"))
        let report = try JSONDecoder().decode(AnalystReport.self,from:Data(contentsOf:sample))
        let review = try XCTUnwrap(report.shuttle)
        XCTAssertTrue(review.usable)
        XCTAssertLessThanOrEqual(review.visible,review.sampled)
        XCTAssertEqual(review.sequences.first?.finish,.net)
        for locale in ["fr","en"] {
            let path = try XCTUnwrap(Bundle.main.path(forResource:locale,ofType:"lproj"))
            let bundle = try XCTUnwrap(Bundle(path:path))
            for k in ["title","count %lld","unknown","mix","visibility","trail","help","lost",
                      "finish.winner","finish.out","finish.net","finish.unknown"] {
                let key = "analyst.shuttle."+k
                XCTAssertNotEqual(bundle.localizedString(forKey:key,value:nil,table:nil),key)
            }
        }
    }

    func testOldReportsDecodeWithoutNewPredictions() throws {
        let entry = RallyTag(start:0,end:1,served:true,won:false,shot:.drive)
        let report = AnalystReport(id:UUID(),date:Date(),duration:2,doubles:false,mine:Movement(),
                                   opponent:nil,rallies:[entry])
        let archived = try JSONEncoder().encode(report)
        let old = try JSONDecoder().decode(AnalystReport.self,from:archived)
        XCTAssertNil(old.shuttle)
        XCTAssertEqual(old.rallies.first?.shot,.drive)
    }

    func testContactsSlidingLandingAndCutFromTheSameTrajectory() throws {
        let f = (0...9).map { PlayerFrame(time:Double($0)*0.2,feet:[FloorPoint(3.0,3.15),FloorPoint(3.75,9.0)]) }
        let engine = try analysis(players:f)
        let initial = FloorPoint(0.5,0.34)
        let second = FloorPoint(0.56,0.43)
        let last = FloorPoint(0.41,0.455)
        var dots = [ShuttleDot]()
        for i in 0..<65 {
            let q: FloorPoint
            if i < 9 { q = initial }
            else if i < 28 {
                let u = Double(i-9)/19
                q = initial + u*(second-initial) - FloorPoint(0,0.25*u*(1-u))
            } else if i < 52 {
                let u = Double(i-28)/24
                q = second + u*(last-second) - FloorPoint(0,0.32*u*(1-u))
            } else { q = last - FloorPoint(Double(i-52)*0.0019,0) }
            dots.append(ShuttleDot(time:Double(i)/30,image:q,confidence:0.8))
        }
        let full = try engine.review(dots,sampled:dots.count)
        XCTAssertTrue(full.usable)
        XCTAssertEqual(full.sequences.count,1)
        let winner = try XCTUnwrap(full.sequences.first)
        XCTAssertEqual(winner.strokes.map(\.shot),[.serve,.net])
        XCTAssertEqual(winner.strokes.map(\.mine),[false,true])
        XCTAssertEqual(winner.finish,.winner)
        XCTAssertEqual(winner.won,true)
        let cut = try engine.review(Array(dots.prefix(50)),sampled:50)
        XCTAssertEqual(cut.sequences.first?.finish,.unknown)
        XCTAssertNil(cut.sequences.first?.won)
    }
}
