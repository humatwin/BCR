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

    /// Même échelle que `ShuttleAnalysis` : elle fixe le seuil des cassures de trajectoire.
    private func scale(_ view: View) -> FloorPoint {
        let c = view.corners, across = 1080/(c[1].x-c[0].x+c[2].x-c[3].x)
        return FloorPoint(across,min(760/(c[2].y+c[3].y-c[0].y-c[1].y),LowCamera.stretch*across/aspect))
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

    /// Caméra haute, joueurs visibles des deux côtés. `hidden` : coup dont le volant n'est pas suivi.
    private func highRally(serverNear: Bool, hidden: Int? = nil) throws -> (shots: [Shot], hits: [(time: Double, near: Bool)]) {
        let view = View(height:6,depth:24,focal:1.4,aspect:aspect)
        let shots = rally(at:3,serverNear:serverNear), scene = scene([shots],view:view)
        let camera = try XCTUnwrap(CourtCamera(map:XCTUnwrap(CourtMap(view.corners)),aspect:aspect))
        XCTAssertFalse(camera.isLow)
        let players = scene.players.map { frame in
            PlayerFrame(time:frame.time,feet:frame.feet+[FloorPoint(shots.first { !$0.near && $0.time >= frame.time }?.x ?? 3.05,3.2)])
        }
        let dots = scene.dots.filter { dot in hidden.map { abs(dot.time-shots[$0].time) > 0.24 } ?? true }
        let flights = LowCamera(camera:camera,aspect:aspect,scale:scale(view),players:players)
        let hits = flights.rally(dots,end:dots.count-1,rested:true,server:nil,net:try .load())
        return (shots,hits.map { (dots[$0.index].time,$0.near) })
    }

    /// Chaque frappe visible est trouvée, au bon joueur, sans ajout au milieu d'un vol.
    func testLearnedContactsFollowTheRally() throws {
        for serverNear in [true,false] {
            let (shots,hits) = try highRally(serverNear:serverNear)
            for hit in hits {
                let shot = try XCTUnwrap(shots.min { abs($0.time-hit.time) < abs($1.time-hit.time) })
                XCTAssertEqual(hit.time,shot.time,accuracy:0.2)
                XCTAssertEqual(hit.near,shot.near,"\(shot.time)")
            }
            XCTAssertGreaterThanOrEqual(hits.count,shots.count-2)
            XCTAssertLessThanOrEqual(hits.count,shots.count)
        }
    }

    /// Un coup caché ne doit pas inverser les joueurs jusqu'à la fin de l'échange.
    func testMissedShotDoesNotSwapTheFollowingPlayers() throws {
        for serverNear in [true,false] {
            let (shots,hits) = try highRally(serverNear:serverNear,hidden:2)
            for shot in shots[3...4] {
                let hit = try XCTUnwrap(hits.first { abs($0.time-shot.time) < 0.2 },"\(shot.time)")
                XCTAssertEqual(hit.near,shot.near,"\(shot.time)")
            }
        }
    }

    /// Après le même lob adverse, la forme du vol distingue un dégagé, un smash et un amorti.
    func testFlightShapeNamesTheShot() throws {
        let view = View(height:6,depth:24,focal:1.4,aspect:aspect), classifier = try StrokeClassifier.load()
        let camera = try XCTUnwrap(CourtCamera(map:XCTUnwrap(CourtMap(view.corners)),aspect:aspect))
        let flights = LowCamera(camera:camera,aspect:aspect,scale:scale(view),players:[])
        func shot(_ total: Double, to: FloorPoint, from high: Double, down low: Double, near: Bool) -> RallyTag.Shot {
            let hitter = FloorPoint(3,near ? 11.8 : 1.6), opponent = FloorPoint(3.6,near ? 4.6 : 8.8)
            var run = [ShuttleDot]()
            func fly(at start: Double, for t: Double, _ a: FloorPoint, _ b: FloorPoint, _ ha: Double, _ hb: Double) {
                let frames = Int(t*30)
                for k in 0..<frames {
                    let u = Double(k)/Double(frames), p = a+(b-a)*(1-exp(-1.2*u))/(1-exp(-1.2))
                    run.append(ShuttleDot(time:start+u*t,image:view.image(p.x,p.y,ha+(hb-ha)*u+4*t*t*u*(1-u)),confidence:0.9))
                }
            }
            fly(at:0,for:1.4,opponent,hitter,0.5,high)
            let hit = run.count
            fly(at:1.4,for:total,hitter,to,high,low)
            run.append(ShuttleDot(time:1.4+total,image:view.image(to.x,to.y,low),confidence:0.9))
            let shape = flights.shape(run,from:hit,to:run.count-1,hitter,to)
            XCTAssertEqual(shape[0],high,accuracy:0.05)
            return classifier.predict(flight:total,from:hitter,to:to,incoming:1.4,previous:opponent,receiver:true,last:false,
                                      shape:shape,before:flights.shape(run,from:0,to:hit,opponent,hitter))
        }
        for near in [true,false] {
            func depth(_ y: Double) -> Double { near ? y : 13.4-y }
            XCTAssertEqual(shot(1.4,to:FloorPoint(2,depth(1)),from:2.5,down:2.3,near:near),.clear)
            XCTAssertEqual(shot(0.45,to:FloorPoint(1.8,depth(3.2)),from:2.7,down:0.8,near:near),.smash)
            XCTAssertEqual(shot(0.9,to:FloorPoint(2,depth(4.8)),from:2.5,down:0.8,near:near),.drop)
        }
    }

    /// Coins placés à la main, un peu de travers : assez pour le sens des vols, pas pour mesurer une hauteur.
    func testSkewedCornersStillGiveFlightDirections() throws {
        let corners = [FloorPoint(0.2736,0.3547),FloorPoint(0.7278,0.3744),FloorPoint(0.8000,0.8350),FloorPoint(0.1917,0.8399)]
        let map = try XCTUnwrap(CourtMap(corners))
        XCTAssertNil(CourtCamera(map:map,aspect:aspect))
        XCTAssertNotNil(CourtCamera(map:map,aspect:aspect,tolerance:0.5))
        XCTAssertFalse(LowCamera.applies(corners:corners,aspect:aspect))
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
