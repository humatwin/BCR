import simd
import XCTest
@testable import BCR

/// Caméra posée près du sol : scène simulée en trois dimensions, joueur éloigné souvent caché.
final class LowCameraTests: XCTestCase {
    private let aspect = 16.0/9

    /// Caméra horizontale centrée derrière le terrain. Coordonnées en mètres, y depuis le fond éloigné.
    private struct View {
        let height: Double, depth: Double, focal: Double, aspect: Double
        func image(_ x: Double, _ y: Double, _ h: Double) -> FloorPoint {
            let z = depth-y
            return FloorPoint(0.5+focal*(x-3.05)/z/aspect,0.5+focal*(height-h)/z)
        }
        var corners: [FloorPoint] { [image(0,0,0),image(6.1,0,0),image(6.1,13.4,0),image(0,13.4,0)] }
    }
    private var low: View { View(height:1.6,depth:21,focal:1.5,aspect:aspect) }

    private func setup(_ view: View) -> AnalystSetup {
        var setup = AnalystSetup()
        setup.corners = view.corners
        setup.near = true
        return setup
    }

    private struct Shot { let time: Double, near: Bool, x: Double }

    /// Volant tenu avant le service, puis un vol par frappe. Le joueur éloigné n'est jamais visible.
    private func scene(_ rallies: [[Shot]], view: View) -> (dots: [ShuttleDot], players: [PlayerFrame]) {
        var dots = [ShuttleDot](), players = [PlayerFrame]()
        func depth(_ near: Bool) -> Double { near ? 9 : 3.2 }
        for shots in rallies {
            let first = shots[0], last = shots[shots.count-1]
            var t = first.time-1
            while t < first.time {
                dots.append(ShuttleDot(time:t,image:view.image(first.x,depth(first.near),1.3),confidence:0.9))
                t += 1/30.0
            }
            for (a,b) in zip(shots,shots.dropFirst()) {
                let total = b.time-a.time, frames = Int((total*30).rounded())
                for k in 0..<frames {
                    let u = Double(k)/Double(frames), along = (1-exp(-1.2*u))/(1-exp(-1.2))
                    dots.append(ShuttleDot(time:a.time+u*total,
                        image:view.image(a.x+(b.x-a.x)*along,depth(a.near)+(depth(b.near)-depth(a.near))*along,
                                         1.4+4*total*total*u*(1-u)),confidence:0.9))
                }
            }
            t = first.time-1.5
            while t < last.time+1 {
                // Au service, placement réglementaire. Ensuite, le joueur suit ses frappes.
                let next = shots.first { $0.near && $0.time >= t }
                let x = t <= first.time+0.1 ? (first.near ? 3.3 : 4.3) : next?.x ?? 3.05
                let y = t <= first.time+0.1 ? 8.4 : 9.0
                players.append(PlayerFrame(time:t,feet:[FloorPoint(x,y)]))
                t += 0.3
            }
        }
        return (dots,players)
    }

    private func rally(at start: Double, serverNear: Bool) -> [Shot] {
        let x = serverNear ? [3.4,1.2,4.8,1.6,4.6,1.4] : [2.8,4.7,1.3,4.5,1.5,4.8]
        return x.indices.map { Shot(time:start+Double($0)*0.9,near:$0.isMultiple(of:2) == serverNear,x:x[$0]) }
    }

    private func review(_ rallies: [[Shot]]) throws -> ShuttleReview {
        let view = low, setup = setup(view), scene = scene(rallies,view:view)
        let map = try XCTUnwrap(CourtMap(setup.corners))
        return try ShuttleAnalysis(map:map,setup:setup,players:scene.players,classifier:.load(),aspect:aspect)
            .review(scene.dots,sampled:scene.dots.count)
    }

    func testCameraHeightComesFromTheCourtLines() throws {
        for height in [1.2,1.6,2.5,5.0,9.0] {
            // Focale plus courte en hauteur, pour garder le terrain près de l'image.
            let view = View(height:height,depth:24,focal:height < 3 ? 2 : 1,aspect:aspect)
            let map = try XCTUnwrap(CourtMap(view.corners))
            XCTAssertEqual(try XCTUnwrap(CourtCamera(map:map,aspect:aspect)).height,height,accuracy:0.02)
            XCTAssertEqual(LowCamera.applies(corners:view.corners,aspect:aspect),height < LowCamera.height)
        }
    }

    func testReferenceFramingsAreNotLow() {
        let framings = [[0.2861,0.4606,0.7222,0.4606,0.7903,0.9458,0.2153,0.9458],
                        [0.2736,0.3547,0.7278,0.3744,0.8000,0.8350,0.1917,0.8399],
                        [0.2569,0.3966,0.7611,0.3966,0.9306,0.9507,0.0903,0.9507]]
        for c in framings {
            let corners = stride(from:0,to:8,by:2).map { FloorPoint(c[$0],c[$0+1]) }
            XCTAssertFalse(LowCamera.applies(corners:corners,aspect:aspect))
        }
        XCTAssertTrue(LowCamera.applies(corners:[FloorPoint(0.4058,0.5991),FloorPoint(0.6530,0.5990),
                                                 FloorPoint(0.8580,0.8080),FloorPoint(0.1718,0.8014)],aspect:aspect))
    }

    func testHiddenOpponentStillGetsTheirShots() throws {
        for serverNear in [true,false] {
            let shots = rally(at:3,serverNear:serverNear)
            let result = try review([shots])
            XCTAssertEqual(result.lowCamera,true)
            let hits = result.sequences.flatMap(\.strokes)
            // La dernière frappe n'a pas de vol de sortie : elle n'est pas observable.
            for shot in shots.dropLast() {
                let hit = try XCTUnwrap(hits.min { abs($0.time-shot.time) < abs($1.time-shot.time) })
                XCTAssertEqual(hit.time,shot.time,accuracy:0.2)
                XCTAssertEqual(hit.mine,shot.near,"\(shot.time)")
            }
            XCTAssertLessThanOrEqual(hits.count,shots.count)
        }
    }

    func testNextServeGivesThePointWithoutNamingShotsOrEndings() throws {
        let servers = [true,false,false,true,true,false,true,false]
        let result = try review(servers.enumerated().map { rally(at:3+Double($0.offset)*20,serverNear:$0.element) })
        XCTAssertEqual(result.sequences.count,servers.count)
        XCTAssertEqual(result.sequences.dropLast().map(\.won),servers.dropFirst().map { Optional($0) })
        XCTAssertNil(result.sequences.last?.won)
        XCTAssertTrue(result.sequences.allSatisfy { $0.finish == .unknown })
        XCTAssertTrue(result.sequences.flatMap(\.strokes).allSatisfy { [.serve,.unknown].contains($0.shot) })
        XCTAssertTrue(result.usable)
    }

    func testWarmUpBeforeTheFirstServeIsIgnored() throws {
        // Échauffement : le volant est déjà en vol au début du passage visible.
        let warm = rally(at:3,serverNear:true)
        let match = (0..<8).map { rally(at:203+Double($0)*20,serverNear:$0.isMultiple(of:2)) }
        let view = low, setup = setup(view)
        var scene = scene([warm]+match,view:view)
        scene.dots.removeAll { $0.time < 3.45 }
        let result = try ShuttleAnalysis(map:XCTUnwrap(CourtMap(setup.corners)),setup:setup,players:scene.players,
                                         classifier:.load(),aspect:aspect).review(scene.dots,sampled:scene.dots.count)
        XCTAssertGreaterThan(try XCTUnwrap(result.sequences.first).id,200)
        XCTAssertEqual(result.sequences.count,match.count)
    }

    func testReducedReportHidesStyleAndAdviceAndAsksFirst() {
        let strokes = (0..<40).map { AutoStroke(time:Double($0),mine:$0.isMultiple(of:2),shot:.lift) }
        let rallies = strokes.map { AutoRally(strokes:[$0],end:$0.time+0.5,finish:.winner) }
        var moves = Movement()
        moves.seconds = 100
        moves.zones[7] = 90
        func report(_ low: Bool?) -> AnalystReport {
            AnalystReport(id:UUID(),date:.now,duration:60,doubles:false,mine:moves,opponent:nil,
                          shuttle:ShuttleReview(sampled:100,visible:100,sequences:rallies,lowCamera:low))
        }
        let full = MatchProfile(report(nil).shuttle!,opponent:false,doubles:false,movement:moves)
        XCTAssertNotNil(full.style)
        XCTAssertFalse(full.advice.isEmpty)
        let reduced = MatchProfile(report(true).shuttle!,opponent:false,doubles:false,movement:moves)
        XCTAssertNil(reduced.style)
        XCTAssertTrue(reduced.advice.isEmpty)
        XCTAssertNil(reduced.rear)
        XCTAssertEqual(reduced.shots,20)
        let access = AnalystAccess(token:UUID(),free:true,credits:0,member:false,store:true)
        XCTAssertFalse(report(nil).requiresConfirmation(for:access))
        XCTAssertTrue(report(true).requiresConfirmation(for:access))
    }

    func testOldReportsStillOpen() throws {
        let data = Data(#"{"sampled":20,"visible":20,"sequences":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(ShuttleReview.self,from:data).lowCamera)
    }
}
