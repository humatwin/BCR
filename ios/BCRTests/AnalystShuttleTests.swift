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
        // Impact plus lent, suivi d'une chute presque verticale au pied du filet.
        fall[0] = ShuttleDot(time:0,image:base-FloorPoint(0.010,0.15),confidence:0.84)
        for i in 2...4 {
            let p = base-FloorPoint(0,0.144-Double(i-1)*0.004)
            fall[i] = ShuttleDot(time:Double(i)/30,image:p,confidence:0.84)
        }
        XCTAssertEqual(model.outcome(fall,hit:0,end:10,near:true),.unknown)
        XCTAssertEqual(model.outcome(fall,hit:0,end:10,near:true,withServe:true),.net)
        XCTAssertEqual(model.outcome(descent(3,6.7),hit:0,end:10,near:true,withServe:true),.unknown)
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
        let rallies = review.sequences
        XCTAssertEqual(rallies.count, 68)
        XCTAssertTrue(rallies.allSatisfy { $0.strokes.first?.shot == .serve })
        XCTAssertEqual(rallies.filter { $0.nextServe != nil }.count, 66)
        for (current, next) in zip(rallies, rallies.dropFirst()) {
            XCTAssertLessThanOrEqual(current.end, next.id)
            if let serve = current.nextServe {
                XCTAssertEqual(serve.time, next.id)
                XCTAssertEqual(serve.mine, next.strokes.first?.mine)
            }
        }
        XCTAssertNil(rallies.last?.nextServe)
        let mine = AnalystRallyHighlights(review, opponent: false)
        let other = AnalystRallyHighlights(review, opponent: true)
        XCTAssertEqual(mine.decided, 67)
        XCTAssertEqual(mine.won, 41)
        XCTAssertEqual(other.won, 26)
        XCTAssertEqual(mine.winners + other.winners + mine.faults + other.faults, 56)
        for locale in ["fr","en","zh-Hans"] {
            let path = try XCTUnwrap(Bundle.main.path(forResource:locale,ofType:"lproj"))
            let bundle = try XCTUnwrap(Bundle(path:path))
            for k in ["title","count %lld","unknown","mix","visibility","trail","help","lost",
                      "finish.winner","finish.out","finish.net","finish.unknown","nextMine","nextOther","replayServe"] {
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

    private func rally(at start: Double = 0, nearServe: Bool = false, landing: FloorPoint? = nil) -> [ShuttleDot] {
        let initial = nearServe ? FloorPoint(0.56,0.47) : FloorPoint(0.5,0.34)
        let second = nearServe ? FloorPoint(0.5,0.34) : FloorPoint(0.56,0.43)
        let last = landing ?? (nearServe ? FloorPoint(0.55,0.65) : FloorPoint(0.41,0.455))
        var dots = [ShuttleDot]()
        for i in 0..<65 {
            let q: FloorPoint
            if i < 9 { q = initial }
            else if i < 28 {
                let u = Double(i-9)/19
                let arc = nearServe ? 0.45 : 0.25
                q = initial + u*(second-initial) - FloorPoint(0,arc*u*(1-u))
            } else if i < 52 {
                let u = Double(i-28)/24
                let arc = nearServe ? 0.56 : 0.32
                q = second + u*(last-second) - FloorPoint(0,arc*u*(1-u))
            } else { q = last - FloorPoint(Double(i-52)*0.0019,0) }
            dots.append(ShuttleDot(time:start+Double(i)/30,image:q,confidence:0.8))
        }
        return dots
    }

    private func match(_ dots: [ShuttleDot], setup: AnalystSetup = AnalystSetup()) throws -> ShuttleReview {
        let players = (0...Int(ceil((dots.last?.time ?? 0)*5))).map {
            PlayerFrame(time:Double($0)*0.2,feet:[FloorPoint(3.0,3.15),FloorPoint(3.75,9.0)])
        }
        let engine = ShuttleAnalysis(map:try XCTUnwrap(CourtMap(setup.corners)),setup:setup,players:players,
                                     classifier:try StrokeClassifier.load())
        return try engine.review(dots,sampled:dots.count)
    }

    func testContactsSlidingLandingAndCutFromTheSameTrajectory() throws {
        let dots = rally()
        let full = try match(dots)
        XCTAssertTrue(full.usable)
        XCTAssertEqual(full.sequences.count,1)
        let winner = try XCTUnwrap(full.sequences.first)
        XCTAssertEqual(winner.strokes.map(\.shot),[.serve,.net])
        XCTAssertEqual(winner.strokes.map(\.mine),[false,true])
        XCTAssertEqual(winner.finish,.winner)
        XCTAssertEqual(winner.won,true)
        let cut = try match(Array(dots.prefix(50)))
        XCTAssertEqual(cut.sequences.first?.finish,.unknown)
        XCTAssertNil(cut.sequences.first?.won)
    }

    func testNextServeDecidesOnlyThePreviousPointWithoutInventingAFault() throws {
        let dots = rally().prefix(50) + rally(at:8,nearServe:true).prefix(50) + rally(at:14).prefix(50)
        let review = try match(Array(dots))
        XCTAssertEqual(review.sequences.map(\.won),[true,false,nil])
        XCTAssertEqual(review.sequences.map(\.finish),[.unknown,.unknown,.unknown])
        let mine = AnalystRallyHighlights(review,opponent:false)
        let other = AnalystRallyHighlights(review,opponent:true)
        XCTAssertEqual(mine.decided,2)
        XCTAssertEqual(mine.won,1)
        XCTAssertEqual(other.won,1)
        XCTAssertEqual(mine.faults + other.faults + mine.winners + other.winners,0)
        let copy = try JSONDecoder().decode(ShuttleReview.self,from:JSONEncoder().encode(review))
        XCTAssertEqual(copy.sequences.map(\.won),review.sequences.map(\.won))
        XCTAssertEqual(copy.sequences.first?.nextServe?.time,copy.sequences.dropFirst().first?.strokes.first?.time)
    }

    func testServeConfirmsOrContradictsTheLanding() throws {
        let agreed = try match(rally() + rally(at:7,nearServe:true))
        XCTAssertEqual(agreed.sequences.first?.nextServe?.mine,true)
        XCTAssertEqual(agreed.sequences.first?.finish,.winner)
        XCTAssertEqual(AnalystRallyHighlights(agreed,opponent:false).winners,1)
        let corrected = try match(rally() + rally(at:7))
        XCTAssertEqual(corrected.sequences.map(\.won),[false,true])
        XCTAssertEqual(corrected.sequences.map(\.finish),[.unknown,.winner])
        let mine = AnalystRallyHighlights(corrected,opponent:false)
        XCTAssertEqual(mine.winners,1)
        XCTAssertEqual(mine.faults,0)
        XCTAssertEqual(mine.won,1)
    }

    func testCloseLinesAndBriefStopsRequireConsistentServiceEvidence() throws {
        let outside = rally(landing:screen(0.32,4))
        let inside = rally(landing:screen(0.60,4))
        let brief = Array(rally().prefix(57))
        for track in [outside,inside,brief] {
            let alone = try XCTUnwrap(match(track).sequences.first)
            XCTAssertEqual(alone.finish,.unknown)
            XCTAssertNil(alone.won)
        }
        XCTAssertEqual(try match(outside + rally(at:8)).sequences.first?.finish,.out)
        XCTAssertEqual(try match(inside + rally(at:8,nearServe:true)).sequences.first?.finish,.winner)
        XCTAssertEqual(try match(brief + rally(at:8,nearServe:true)).sequences.first?.finish,.winner)
        XCTAssertEqual(try match(outside + rally(at:8,nearServe:true)).sequences.first?.finish,.unknown)
        XCTAssertEqual(try match(rally(landing:screen(0.46,4)) + rally(at:8)).sequences.first?.finish,.unknown)
    }

    func testUnreliableServiceLongPauseAndSideChangesBreakTheLink() throws {
        let cut = Array(rally().prefix(50))
        let weak = rally(at:7).map { ShuttleDot(time:$0.time,image:$0.image,confidence:0.41) }
        let fragment = Array(rally(at:4).dropFirst(11))
        for next in [weak,rally(at:45),fragment + rally(at:10)] {
            let first = try XCTUnwrap(match(cut + next).sequences.first)
            XCTAssertNil(first.won)
            XCTAssertNil(first.nextServe)
        }
        var config = setup
        config.changes = [4]
        config.doubles = true
        let teams = try match(cut + rally(at:7) + rally(at:12),setup:config)
        XCTAssertEqual(teams.sequences.map(\.won),[nil,true,false])
        XCTAssertNil(teams.sequences.first?.nextServe)
    }

    func testUntrackedFlightBlocksTheNextServeButStationaryDotsDoNot() throws {
        let cut = Array(rally().prefix(50))
        let next = rally(at:10)
        let flight = (0...15).map {
            ShuttleDot(time:4+Double($0)/30,image:FloorPoint(0.2+Double($0)*0.012,0.3),confidence:0.75)
        }
        let still = flight.map { ShuttleDot(time:$0.time,image:FloorPoint(0.5,0.55),confidence:0.75) }
        let blocked = try match(cut + flight + next)
        XCTAssertEqual(blocked.sequences.map(\.won),[nil,true])
        let linked = try match(cut + still + next)
        XCTAssertEqual(linked.sequences.map(\.won),[false,true])
    }

    private func preparedSingles(starts: [Double], hidden: Bool = false, moving: Bool = true,
                                 approximate: Bool = false) throws -> ShuttleAnalysis {
        let frames = (0...max(180,Int((starts.last ?? 0)*5)+20)).map { i -> PlayerFrame in
            let t = Double(i)/5
            let elapsed = t - (starts.last { $0 <= t } ?? -10)
            let returnTime = moving && (0.65...2.2).contains(elapsed)
            let receiver = FloorPoint(3.85,returnTime ? 8.45 : 9.5)
            let server = FloorPoint(3,moving && (1.15...2.2).contains(elapsed) ? 3.75 : 3.15)
            if approximate { return PlayerFrame(time:t,feet:[receiver],approximate:[server]) }
            return PlayerFrame(time:t,feet:hidden && returnTime ? [receiver] : [receiver,server])
        }
        return try analysis(players:frames)
    }

    func testCameraSectionUsesCourtDepthAndRejectsAffineViews() throws {
        let map = try XCTUnwrap(CourtMap(setup.corners))
        let camera = try XCTUnwrap(CourtCamera(map:map,aspect:16.0/9))
        let foot = screen(2.1,6.7)
        let base = try XCTUnwrap(camera.section(foot,depth:6.7))
        XCTAssertEqual(base.x,2.1,accuracy:0.001)
        XCTAssertEqual(base.height,0,accuracy:0.001)
        let above = try XCTUnwrap(camera.section(foot-FloorPoint(0,0.08),depth:6.7))
        XCTAssertGreaterThan(above.height,0)
        let flat = try XCTUnwrap(CourtMap([FloorPoint(0.2,0.2),FloorPoint(0.8,0.2),
                                           FloorPoint(0.8,0.8),FloorPoint(0.2,0.8)]))
        XCTAssertNil(CourtCamera(map:flat,aspect:1.5))
        XCTAssertNil(CourtCamera(map:map,aspect:.nan))
    }

    func testServicePreferenceFollowsTheServerAcrossEnds() {
        let score = ShuttleAnalysis.servicePreference(near:FloorPoint(2.85,9.2),far:FloorPoint(4,3))
        let mirrored = ShuttleAnalysis.servicePreference(near:FloorPoint(2.1,10.4),far:FloorPoint(3.25,4.2))
        XCTAssertGreaterThan(score,2.5)
        XCTAssertEqual(score,-mirrored,accuracy:0.0001)
    }

    func testLongBreakRequiresRegularServesAndDoesNotScoreTheLastPoint() throws {
        let starts = [3.0,50,62]
        let dots = starts.flatMap { Array(rally(at:$0).dropFirst(9).prefix(41)) }
        let engine = try preparedSingles(starts:starts)
        let results = try engine.review(dots,sampled:dots.count).sequences
        XCTAssertEqual(results.map(\.won),[false,false,nil])
        let two = try preparedSingles(starts:[3,50])
        let clips = try two.review(dots.filter { $0.time < 60 },sampled:dots.count)
        XCTAssertNil(clips.sequences.first?.nextServe)
    }

    func testApproximatePositionsNeverProveAService() throws {
        let starts = [3.0,50,62]
        let dots = starts.flatMap { Array(rally(at:$0).dropFirst(9).prefix(41)) }
        // Un bas de silhouette ne suffit pas à reconnaître un serveur, donc aucun point attribué.
        let engine = try preparedSingles(starts:starts,approximate:true)
        let results = try engine.review(dots,sampled:dots.count).sequences
        XCTAssertTrue(results.allSatisfy { $0.nextServe == nil && $0.won == nil })
    }

    func testRepeatedForegroundPositionsRequireFlightAndDistinguishReceiver() throws {
        let times = (0..<8).map { 4.0 + Double($0)*13 }
        let frames = (0...520).map { i -> PlayerFrame in
            let t = Double(i)/5
            let n = times.lastIndex(where:{ $0 <= t+4 }) ?? 0
            let dt = t-times[n]
            let x = n.isMultiple(of:2) ? 3.1 : 4.2
            let y = (0.6...2.0).contains(dt) ? 8.1 : 9.3
            return PlayerFrame(time:t,feet:[FloorPoint(x,y)])
        }
        let dots = times.enumerated().flatMap { n,t in
            Array(rally(at:t,nearServe:n.isMultiple(of:2)).dropFirst(9).prefix(41))
        }
        let engine = try analysis(players:frames)
        let results = try engine.review(dots,sampled:dots.count).sequences
        XCTAssertEqual(results.count,times.count)
        for (i,result) in results.enumerated() {
            XCTAssertEqual(result.strokes.first?.shot,.serve)
            XCTAssertEqual(result.strokes.first?.mine,i.isMultiple(of:2))
        }
        XCTAssertNil(results.last?.nextServe)
        XCTAssertTrue(results.dropLast().allSatisfy { $0.nextServe?.shot == .serve })
        let still = dots.map { ShuttleDot(time:$0.time,image:FloorPoint(0.5,0.4),confidence:0.9) }
        XCTAssertTrue(try engine.review(still,sampled:dots.count).sequences.isEmpty)
        let doubles = try analysis(doubles:true,players:frames)
        let clips = try doubles.review(dots,sampled:dots.count)
        XCTAssertFalse(clips.sequences.contains { $0.nextServe != nil })
    }

    func testMovingLaunchAfterReadyPositionAndReturnIdentifiesServer() throws {
        // Le volant n'est détecté qu'à partir de la mise en jeu.
        let dots = Array(rally().prefix(50)) + Array(rally(at:7).dropFirst(9))
        let engine = try preparedSingles(starts:[7])
        let results = try engine.review(dots,sampled:dots.count).sequences
        XCTAssertEqual(results.count,2)
        XCTAssertEqual(results.last?.strokes.first?.shot,.serve)
        XCTAssertEqual(results.first?.nextServe?.mine,false)
        XCTAssertEqual(results.first?.won,false)
        XCTAssertEqual(results.first?.finish,.unknown)
        XCTAssertNil(results.last?.nextServe)
    }

    func testRecurringSinglesServesSurviveOcclusionWithoutScoringTheLastPoint() throws {
        let starts = [3.0,12,22]
        let dots = starts.flatMap { Array(rally(at:$0).dropFirst(9).prefix(41)) }
        for hidden in [true,false] {
            let engine = try preparedSingles(starts:starts,hidden:hidden)
            let results = try engine.review(dots,sampled:dots.count).sequences
            XCTAssertEqual(results.count,3)
            XCTAssertEqual(results.map(\.won),[false,false,nil])
            for (result,t) in zip(results,starts) {
                XCTAssertEqual(result.strokes.first?.shot,.serve)
                XCTAssertLessThan(abs(result.id-t-0.3),0.5)
                XCTAssertEqual(result.finish,.unknown)
            }
        }
    }

    func testStanceWithoutAFlightOrReceiverMovementCannotAwardPoints() throws {
        let starts = [3.0,12,22]
        let dots = starts.flatMap { Array(rally(at:$0).dropFirst(9).prefix(41)) }
        let idle = try preparedSingles(starts:starts,moving:false)
        let clips = try idle.review(dots,sampled:dots.count).sequences
        XCTAssertFalse(clips.contains { $0.nextServe != nil || $0.strokes.first?.shot == .serve })
        let players = try preparedSingles(starts:starts)
        let still = dots.map { ShuttleDot(time:$0.time,image:FloorPoint(0.5,0.4),confidence:0.9) }
        XCTAssertTrue(try players.review(still,sampled:still.count).sequences.isEmpty)
    }

    func testUnrecognizedStartBetweenRegularServesBlocksThePoint() throws {
        let starts = [3.0,19,28]
        let all = [3.0,11,19,28]
        let dots = all.flatMap { Array(rally(at:$0).dropFirst(9).prefix(41)) }
        // La reprise au milieu n'a pas de préparation stable.
        let frames = (0...160).map { i -> PlayerFrame in
            let t = Double(i)/5
            let elapsed = t - (starts.last { $0 <= t } ?? -10)
            if (10...13).contains(t) {
                let y = i.isMultiple(of:2) ? 8.5 : 9.5
                return PlayerFrame(time:t,feet:[FloorPoint(3.15,3.15),FloorPoint(3.25,y)])
            }
            let a = FloorPoint(3,(1.15...2.2).contains(elapsed) ? 3.75 : 3.15)
            let b = FloorPoint(3.85,(0.65...2.2).contains(elapsed) ? 8.45 : 9.5)
            return PlayerFrame(time:t,feet:[a,b])
        }
        let results = try analysis(players:frames).review(dots,sampled:dots.count).sequences
        XCTAssertEqual(results.first?.strokes.first?.shot,.serve)
        XCTAssertNil(results.first?.nextServe)
        XCTAssertNil(results.first?.won)
        XCTAssertEqual(results.last?.strokes.first?.shot,.serve)
    }

    func testGapDuringFlightKeepsBothFragmentsAndDoesNotInventAService() throws {
        let before = Array(rally().prefix(47))
        let after = Array(rally(at:2.25).dropFirst(10))
        let results = try match(before + after).sequences
        XCTAssertEqual(results.count,1)
        let joined = try XCTUnwrap(results.first)
        XCTAssertEqual(joined.strokes.filter { $0.shot == .serve }.count,1)
        XCTAssertTrue(joined.strokes.contains { $0.time < 1.5 })
        XCTAssertTrue(joined.strokes.contains { $0.time > 2.9 })
        XCTAssertNil(joined.nextServe)
        var config = setup
        config.changes = [2]
        XCTAssertEqual(try match(before + after,setup:config).sequences.count,2)
    }

    func testFirstImpactPrecedesSlideAcrossSinglesLine() throws {
        let engine = try analysis()
        let ground = screen(0.64,3.8)
        let outside = screen(0.21,3.8)
        let dots = (0...31).map { i -> ShuttleDot in
            let u = Double(min(10,max(0,i-10)))/10
            let fall = FloorPoint(0.009,0.018)*Double(max(0,10-i))
            let point = ground + (outside-ground)*u - fall
            return ShuttleDot(time:Double(i)/30,image:point,confidence:0.9)
        }
        let evidence = try XCTUnwrap(engine.terminalEvidence(dots,end:1))
        XCTAssertLessThan(evidence.time,0.45)
        XCTAssertEqual(evidence.finish(winnerNear:true),.winner)
        XCTAssertEqual(evidence.finish(winnerNear:false),.unknown)
    }

    func testTerminalLineCallRequiresAConsistentWinnerAndMargin() throws {
        let engine = try analysis()
        let out = try XCTUnwrap(engine.terminalEvidence(descent(0.21,3),end:0.6))
        XCTAssertEqual(out.finish(winnerNear:false),.out)
        XCTAssertEqual(out.finish(winnerNear:true),.unknown)
        let line = try XCTUnwrap(engine.terminalEvidence(descent(0.46,3),end:0.6))
        XCTAssertEqual(line.finish(winnerNear:true),.unknown)
        XCTAssertEqual(line.finish(winnerNear:false),.unknown)
        XCTAssertNil(try analysis(doubles:true).terminalEvidence(descent(0.21,3),end:0.6))
    }

    func testNetDropSurvivesOcclusionAndNeedsAnApproach() throws {
        let engine = try analysis()
        let base = screen(2.8,6.7)
        let dots = (0...26).compactMap { i -> ShuttleDot? in
            if (6...9).contains(i) { return nil }
            let p = base - FloorPoint(0.002,0.015)*Double(max(0,12-i))
            return ShuttleDot(time:Double(i)/25,image:p,confidence:0.9)
        }
        let evidence = try XCTUnwrap(engine.terminalEvidence(dots,end:0.6))
        XCTAssertTrue(evidence.settledAtNet)
        XCTAssertEqual(evidence.finish(winnerNear:true),.net)
        XCTAssertNil(engine.terminalEvidence(Array(dots.suffix(12)),end:0.6))
    }

    func testCutOrLowConfidenceCannotSupplyAnImpact() throws {
        let engine = try analysis()
        let dots = descent(3,10)
        XCTAssertNil(engine.terminalEvidence(Array(dots.prefix(11)),end:0.4))
        let weak = dots.map { ShuttleDot(time:$0.time,image:$0.image,confidence:0.41) }
        XCTAssertNil(engine.terminalEvidence(weak,end:0.6))
        XCTAssertNil(engine.terminalEvidence(dots,end:12))
    }

    func testFinishStatsUseVerifiedPointWhenLastReturnIsHidden() {
        let serve = AutoStroke(time:10,mine:true,shot:.serve)
        let mine = AutoStroke(time:3,mine:true,shot:.drop)
        let other = AutoStroke(time:4,mine:false,shot:.net)
        let fault = AutoRally(strokes:[mine],end:4,finish:.net,nextServe:serve)
        let winner = AutoRally(strokes:[other],end:5,finish:.winner,nextServe:serve)
        let report = ShuttleReview(sampled:100,visible:90,sequences:[fault,winner])
        let a = AnalystRallyHighlights(report,opponent:false)
        let b = AnalystRallyHighlights(report,opponent:true)
        XCTAssertEqual([a.shots,a.winners,a.faults,a.won],[1,1,0,2])
        XCTAssertEqual([b.shots,b.winners,b.faults,b.won],[1,0,1,0])
    }

    func testPartialResultsRequireConfirmationForMeteredAccess() {
        let service = AutoStroke(time:1,mine:true,shot:.serve)
        let unknown = AutoRally(strokes:[service],end:4,finish:.unknown)
        let report = AnalystReport(id:UUID(),date:Date(),duration:10,doubles:false,
                                   mine:Movement(),opponent:nil,
                                   shuttle:ShuttleReview(sampled:100,visible:80,sequences:[unknown]))
        var state = AnalystAccess(token:UUID(),free:true,credits:0,member:false,store:true)
        XCTAssertTrue(report.requiresConfirmation(for:state))
        state.free = false
        state.credits = 1
        XCTAssertTrue(report.requiresConfirmation(for:state))
        state.member = true
        state.plan = "monthly"
        state.remaining = 3
        XCTAssertTrue(report.requiresConfirmation(for:state))
        state.plan = "coach"
        XCTAssertFalse(report.requiresConfirmation(for:state))
        state.member = false
        state.unlimited = true
        XCTAssertFalse(report.requiresConfirmation(for:state))
    }

    func testPartialReportSeparatesWinnersFromEndingsBeforeUnlock() {
        let service = AutoStroke(time:10,mine:true,shot:.serve)
        let known = AutoRally(strokes:[service],end:12,finish:.winner)
        let pointOnly = AutoRally(strokes:[service],end:12,finish:.unknown,nextServe:service)
        let lost = AutoRally(strokes:[service],end:12,finish:.unknown)
        func summary(_ rallies: [AutoRally]) -> AnalystRallyHighlights {
            AnalystRallyHighlights(ShuttleReview(sampled:100,visible:80,sequences:rallies),opponent:false)
        }
        let partial = summary([known,pointOnly,lost])
        XCTAssertEqual([partial.rallies,partial.decided,partial.endings],[3,2,1])
        XCTAssertTrue(partial.needsPreview(duration:60))
        XCTAssertFalse(summary([known,known,pointOnly]).needsPreview(duration:60))
        XCTAssertTrue(summary([known]).needsPreview(duration:300))
        XCTAssertTrue(summary([]).needsPreview(duration:0))
    }

    func testDeflectionRequiresLowReversalAndDefenderMovement() throws {
        let map = try XCTUnwrap(CourtMap(setup.corners))
        let start = screen(5.2,2.5), rest = screen(4,6.7)
        let arc = (0...30).map { i -> ShuttleDot in
            let image: FloorPoint
            if i <= 6 { image = start-FloorPoint(0.009,0.012)*Double(6-i) }
            else if i <= 10 { image = start-FloorPoint(0.005,0.012)*Double(i-6) }
            else { image = start-FloorPoint(0.020,0.048) + (rest-start+FloorPoint(0.020,0.048))*Double(i-10)/20 }
            return ShuttleDot(time:Double(i)*0.04,image:image,confidence:0.95)
        } + [ShuttleDot(time:1.8,image:rest,confidence:0.95)]
        func deflected(_ x: Double, near: Bool) throws -> Bool {
            let players = [PlayerFrame(time:0.25,feet:[FloorPoint(3.8,2.5)]),
                           PlayerFrame(time:0.8,feet:[FloorPoint(x,2.5)])]
            let engine = ShuttleAnalysis(map:map,setup:setup,players:players,
                                         classifier:try StrokeClassifier.load(),aspect:16.0/9)
            return engine.lowDeflection(arc,stop:1.8,defenderNear:near)
        }
        XCTAssertTrue(try deflected(5.1,near:false))
        XCTAssertFalse(try deflected(3.8,near:false))
        XCTAssertFalse(try deflected(5.1,near:true))
    }

    func testReboundAfterBriefSlowdownNeedsStableEvidence() throws {
        let engine = ShuttleAnalysis(map:try XCTUnwrap(CourtMap(setup.corners)),setup:setup,
                                     players:[],classifier:try StrokeClassifier.load(),aspect:16.0/9)
        let impact = screen(3,2.3)
        let offsets = [0.110,0.086,0.060,0.056,0.036,0.016,0,0.007,0.009,0.006,0,0,0,0,0,0,0,0,0]
        let dots = offsets.enumerated().map { i,y in
            ShuttleDot(time:Double(i)*0.04,image:impact-FloorPoint(0,y),confidence:i == 4 ? 0.47 : 0.94)
        }
        XCTAssertEqual(engine.finalFlight(dots,end:0.3,winnerNear:true,initial:.unknown),.winner)
        let weak = dots.map { ShuttleDot(time:$0.time,image:$0.image,confidence:0.42) }
        XCTAssertEqual(engine.finalFlight(weak,end:0.3,winnerNear:true,initial:.unknown),.unknown)
        XCTAssertEqual(engine.finalFlight(Array(dots.prefix(7)),end:0.3,winnerNear:true,initial:.unknown),.unknown)
    }

    func testFlightCorridorReflectsWithObliqueCamera() throws {
        var left = setup, right = setup
        left.corners = [FloorPoint(0.53,0.42),FloorPoint(0.79,0.43),
                        FloorPoint(0.96,0.88),FloorPoint(0.03,0.75)]
        right.corners = [1,0,3,2].map { i in FloorPoint(1-left.corners[i].x,left.corners[i].y) }
        let classifier = try StrokeClassifier.load()
        func engine(_ config: AnalystSetup) throws -> ShuttleAnalysis {
            ShuttleAnalysis(map:try XCTUnwrap(CourtMap(config.corners)),setup:config,
                            players:[],classifier:classifier)
        }
        for launch in [true,false] {
            let a = try engine(left).flightCorridor(launch:launch)
            let b = try engine(right).flightCorridor(launch:launch)
            XCTAssertEqual(a.lowerBound,1-b.upperBound,accuracy:0.0001)
            XCTAssertEqual(a.upperBound,1-b.lowerBound,accuracy:0.0001)
        }
    }
}
