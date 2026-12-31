import Foundation
import simd

struct PlayerFrame: Sendable {
    let time: Double
    let feet: [FloorPoint]
    /// Une seule cheville ou bas de silhouette. Assez précis pour attribuer une frappe et
    /// mesurer un déplacement, pas pour reconnaître la posture d'un service.
    var approximate: [FloorPoint] = []
}

struct AutoStroke: Codable, Sendable, Identifiable {
    let time: Double
    let mine: Bool
    let shot: RallyTag.Shot
    // Position du frappeur en simple, absente si le suivi est ambigu.
    var rearCourt: Bool?
    var id: Double { time }
}

struct AutoRally: Codable, Sendable, Identifiable {
    enum Finish: String, Codable, Sendable {
        case winner, out, net, unknown

        func pointWon(last: AutoStroke?) -> Bool? {
            guard let last else { return nil }
            switch self {
            case .winner: return last.mine
            case .net, .out: return !last.mine
            case .unknown: return nil
            }
        }
    }
    let strokes: [AutoStroke]
    let end: Double
    let finish: Finish
    // Indice indépendant de la chute, absent des anciens rapports.
    var nextServe: AutoStroke?
    // Qualification manuelle uniquement, sans altérer le verdict du moteur.
    var unforced: Bool?
    var id: Double { strokes.first?.time ?? end }
    var won: Bool? { nextServe?.mine ?? finish.pointWon(last:strokes.last) }
}

struct ShuttleReview: Codable, Sendable {
    let sampled: Int
    let visible: Int
    var sequences: [AutoRally]
    /// Caméra trop basse : échanges et joueurs seulement. Absent des anciens rapports.
    var lowCamera: Bool?

    var usable: Bool {
        visible >= 12 && sequences.contains {
            $0.strokes.count >= 2 && (lowCamera == true || $0.strokes.contains { $0.shot != .unknown })
        }
    }
}

/// Détection temporelle dans l'image. La projection au sol du volant est
/// réservée aux arrêts confirmés, jamais au sommet d'une trajectoire.
struct ShuttleAnalysis {
    private let camera: CourtCamera?
    private let map: CourtMap
    private let setup: AnalystSetup
    private let players: [PlayerFrame]
    private let classifier: StrokeClassifier
    private let scale: FloorPoint
    private let projection: simd_double3x3
    /// Présent en simple quand la caméra est posée près du sol.
    private let low: LowCamera?
    /// Vols en trois dimensions, en simple, quand la perspective est exploitable.
    private let flights: LowCamera?

    init(map: CourtMap, setup: AnalystSetup, players: [PlayerFrame], classifier: StrokeClassifier, aspect: Double? = nil) {
        camera = aspect.flatMap { CourtCamera(map:map,aspect:$0) }
        self.map = map
        self.setup = setup
        self.players = players
        self.classifier = classifier
        let c = setup.corners
        let across = 1080/(c[1].x-c[0].x+c[2].x-c[3].x), down = 760/(c[2].y+c[3].y-c[0].y-c[1].y)
        // Un terrain écrasé par une caméra basse ne doit pas étirer la hauteur des frappes.
        let limit = aspect.flatMap { $0 > 0 ? LowCamera.stretch*across/$0 : nil } ?? down
        let scale = FloorPoint(across,min(down,limit))
        self.scale = scale
        flights = setup.doubles ? nil : aspect.flatMap { aspect in
            CourtCamera(map:map,aspect:aspect,tolerance:0.5).map {
                LowCamera(camera:$0,aspect:aspect,scale:scale,players:players)
            }
        }
        low = camera?.isLow == true ? flights : nil
        projection = map.inverse.inverse
    }

    private func screen(_ p: FloorPoint) -> FloorPoint {
        let s = projection * SIMD3(p.x/6.1,p.y/13.4,1)
        return FloorPoint(s.x,s.y)/s.z
    }

    private struct Contact {
        let index: Int
        let foot: FloorPoint
        let strength: Double
        let service: Bool
        var receiverOnly = false
        var near: Bool { !receiverOnly && foot.y > 6.7 }
    }

    /// On attend le début de la séquence suivante avant de publier le point.
    private struct Detection {
        let rally: AutoRally
        let serve: AutoStroke?
        let tentativeFinish: AutoRally.Finish
        var terminal: TerminalEvidence?
        var tail = [ShuttleDot]()
    }

    /// L'impact et l'arrêt peuvent être séparés par un rebond ou une glissade.
    /// Le côté du point vient du service suivant, indépendamment de la dernière
    /// frappe visible, qui peut précéder une reprise masquée.
    struct TerminalEvidence {
        let near: Bool
        let margin: Double
        let net: Bool
        let time: Double
        var settledAtNet = false

        func finish(winnerNear: Bool) -> AutoRally.Finish {
            if net { return .net }
            if near == winnerNear && margin < -0.04 { return .out }
            if near != winnerNear && margin > 0.04 { return .winner }
            return .unknown
        }
    }

    func terminalEvidence(_ dots: [ShuttleDot], end: Double) -> TerminalEvidence? {
        guard !setup.doubles, dots.count >= 8 else { return nil }
        let width = (screen(FloorPoint(6.1,6.7)).x-screen(FloorPoint(0,6.7)).x)*scale.x
        guard width > 0 else { return nil }
        // Après un passage au ruban, même si le contact avec les mailles
        // est occulté, chercher un arrêt durable à la base du filet.
        for i in 2..<(dots.count-5) {
            let dot = dots[i]
            guard abs(dot.time-end) < 2.8, let p = map.floor(dot.image),
                  abs(p.y-6.7) < 0.80, (0...6.1).contains(p.x) else { continue }
            let still = dots[i...].prefix { $0.time-dot.time <= 0.4 }
            let stable = still.filter { $0.confidence >= 0.50 && simd_length(($0.image-dot.image)*scale) < 18 }
            guard stable.count >= max(5,still.count-1), let first = stable.first,
                  let last = stable.last, last.time-first.time >= 0.16 else { continue }
            let tape = dots[..<i].reversed().prefix { dot.time-$0.time <= 1.6 }
            let high = tape.filter { sample in
                let d = (dot.image-sample.image)*scale/width
                return sample.confidence >= 0.50 && abs(d.x) < 0.15 && (0.15...0.36).contains(d.y)
            }
            guard high.count >= 2, let low = high.first, let top = high.last, low.time-top.time >= 0.035,
                  tape.contains(where: { sample in
                      let d = (dot.image-sample.image)*scale/width
                      return sample.confidence >= 0.50 && sample.time > top.time && abs(d.x) < 0.10 && (0.035...0.26).contains(d.y)
                  }) else { continue }
            return TerminalEvidence(near:p.y > 6.7,margin:0,net:true,time:dot.time,settledAtNet:true)
        }
        return impactEvidence(dots,end:end,width:width)
    }

    private func impactEvidence(_ dots: [ShuttleDot], end: Double, width: Double) -> TerminalEvidence? {
        func delta(_ i: Int, _ j: Int) -> FloorPoint { (dots[i].image-dots[j].image)*scale }
        var best: TerminalEvidence?
        var bestScore = 0.0
        for i in 2..<(dots.count-4) {
            let hit = dots[i]
            guard hit.time >= end-3.8, hit.time <= end+0.9, hit.confidence >= 0.50 else { continue }
            var a = i-2
            while a > 0 && hit.time-dots[a].time < 0.12 { a -= 1 }
            let dt = hit.time-dots[a].time
            let fall = delta(i,a).y
            guard (0.07...0.21).contains(dt), fall > 145*dt,
                  (a..<i).allSatisfy({ j in
                      let gap = dots[j+1].time-dots[j].time
                      return dots[j].confidence >= 0.50 && gap > 0 && gap <= 0.11 && simd_length(delta(j+1,j)) < 2500*gap
                  }) else { continue }
            // Le premier freinage doit être suivi d'une stabilisation proche.
            let post = dots[i+2].time-hit.time
            guard post > 0, post <= 0.15, delta(i+2,i).y/post < 0.4*fall/dt else { continue }
            var rest: Int?
            for j in i..<(dots.count-3) {
                if dots[j].time-hit.time > 1.05 { break }
                if simd_length(delta(j,i)) > width*0.18 { continue }
                var k = j+3
                while k+1 < dots.count && dots[k].time-dots[j].time < 0.18 { k += 1 }
                guard (0.12...0.32).contains(dots[k].time-dots[j].time),
                      (j...k).allSatisfy({ simd_length(delta($0,j)) < 17 && dots[$0].confidence >= 0.5 }) else { continue }
                rest = j
                break
            }
            guard let rest else { continue }
            // Un point isolé peut venir du court voisin. Une autre trajectoire
            // suivie entre la descente et l'arrêt exclut ce premier impact.
            let close = simd_length(delta(rest,i)) < 26
            guard close || ((i...rest).filter { simd_length(delta($0,i)) > 150 }.count <= 1 &&
                  flight(dots[i...rest]) <= 0.52) else { continue }
            let h = map.inverse * SIMD3(hit.image,1)
            guard h.z > 0.0001 else { continue }
            let p = FloorPoint(h.x*6.1,h.y*13.4)/h.z
            let margin = min(p.x-0.46,5.64-p.x,p.y,13.4-p.y)
            guard margin > -1.5 else { continue }
            let base = screen(FloorPoint(p.x,6.7))
            let toNet = abs(p.y-6.7)
            // Un smash bloqué dans les mailles peut paraître tomber dans
            // le fond du terrain. Vérifier le freinage et la chute qui suit.
            let height = (base.y-hit.image.y)*scale.y/width
            let continued = dots.indices.dropFirst(i+2).prefix { dots[$0].time-hit.time < 0.6 }
            var net = (0.07...0.24).contains(height) && fall/dt > 750 &&
                continued.contains { delta($0,i).y > 32 && abs(delta($0,i).x) < 40 }
            if toNet < 1.8 && (0...6.1).contains(p.x) {
                // Chute au pied du filet ou volant qui s'attarde sur le ruban.
                for j in (0..<i).reversed() {
                    let elapsed = hit.time-dots[j].time
                    if elapsed > 0.95 { break }
                    let d = (base-dots[j].image)*scale/width
                    guard elapsed > 0.16, (0.16...0.30).contains(d.y), abs(d.x) < 0.18 else { continue }
                    let tape = j+3 < i && dots[j+3].time-dots[j].time <= 0.18 &&
                        simd_length(delta(j+3,j)) < 9 && abs(d.x) < 0.07
                    if toNet < 0.95 || tape { net = true; break }
                }
            }
            guard net || toNet > 0.95 else { continue }
            // Le volant peut rester accroché dans le filet. Un arrêt dans
            // sa hauteur sans progression latérale reste ambigu.
            if !net && (0.08...0.26).contains(height) && margin > 0.55 &&
                abs(delta(min(i+10,dots.count-1),i).x) < 12 { continue }
            // Privilégier un freinage marqué, près de la fin estimée.
            let score = (net ? 2.0 : 0) + min(1,fall/dt/500) + Double(hit.confidence)
                - abs(hit.time-end)*0.24 - (dots[rest].time-hit.time)*0.25
            if score > bestScore {
                bestScore = score
                best = TerminalEvidence(near:p.y > 6.7,margin:margin,net:net,time:hit.time)
            }
        }
        return best
    }

    /// Une frappe peut dévier le volant avant qu’il ne touche le sol.
    /// Tester la rupture de trajectoire à la profondeur des joueurs, sans
    /// prendre la projection au sol d'un point en vol pour un rebond.
    private func reachable(_ dot: ShuttleDot, near: Bool) -> Bool {
        guard let camera else { return false }
        return feet(at:dot.time).contains { foot in
            guard (foot.y > 6.7) == near,
                  let p = camera.section(dot.image,depth:foot.y) else { return false }
            return abs(p.x-foot.x) < 1.6 && (0.08...3.3).contains(p.height)
        }
    }

    /// Après une défense en extension, la dernière position peut être
    /// celle d'un volant qui a roulé jusqu'au filet. Chercher une déviation
    /// basse, un déplacement du joueur vers le point et une perte de suivi
    /// entre le vol en diagonale et la position de repos.
    func lowDeflection(_ dots: [ShuttleDot], stop: Double, defenderNear: Bool) -> Bool {
        guard let camera else { return false }
        let arc = dots.filter { (0...2.4).contains(stop-$0.time) && $0.confidence >= 0.5 }
        guard arc.count >= 12, let rest = arc.last, let floor = map.floor(rest.image),
              abs(floor.y-6.7) < 0.45 else { return false }
        let gap = zip(arc,arc.dropFirst()).first { a,b in b.time-a.time > 0.28 && stop-b.time < 0.28 }
        guard let (before,after) = gap, after.time-before.time < 1,
              stop-after.time < 0.28, simd_length((before.image-rest.image)*scale) < 90 else { return false }
        for i in 3..<(arc.count-4) {
            let dot = arc[i], a = arc[i-3], b = arc[i+3]
            guard (0.4...1.4).contains(before.time-dot.time),
                  (0.08...0.19).contains(dot.time-a.time), (0.08...0.19).contains(b.time-dot.time),
                  let p = map.floor(dot.image), (p.y > 6.7) == defenderNear,
                  abs(p.y-6.7) > 2, (0.46...5.64).contains(p.x) else { continue }
            let incoming = (dot.image-a.image)*scale
            let returnPath = (b.image-dot.image)*scale
            guard incoming.y > 14, returnPath.y < -15, abs(incoming.x) > 12,
                  incoming.x*returnPath.x < 0, (rest.image.x-dot.image.x)*incoming.x < 0 else { continue }
            let nearby = feet(at:dot.time+0.10).filter { ($0.y > 6.7) == defenderNear }
            guard nearby.contains(where: { foot in
                guard let section = camera.section(dot.image,depth:foot.y) else { return false }
                return abs(section.x-foot.x) < 1.9 && abs(section.height) < 0.55
            }) else { continue }
            if feet(at:dot.time+0.55).contains(where: { foot in
                (foot.y > 6.7) == defenderNear && abs(foot.x-p.x) < 0.85 &&
                nearby.contains { abs(foot.x-$0.x) > 1.1 }
            }) { return true }
        }
        return false
    }

    /// Rattraper les impacts brièvement masqués et contrôler les chutes
    /// près des lignes avec le prochain service. En l’absence de freinage
    /// ou de stabilisation mesurable, garder le verdict initial.
    func finalFlight(_ dots: [ShuttleDot], end: Double, winnerNear: Bool,
                             initial: AutoRally.Finish) -> AutoRally.Finish {
        guard !setup.doubles, let camera, dots.count >= 8 else { return initial }
        let width = (screen(FloorPoint(6.1,6.7)).x-screen(FloorPoint(0,6.7)).x)*scale.x
        guard width > 0 else { return initial }
        var candidates = [(time:Double,point:FloorPoint,stop:FloorPoint,side:Double,rebound:Bool)]()
        for i in 2..<(dots.count-4) {
            let hit = dots[i]
            guard (-3.2...1.3).contains(hit.time-end), hit.confidence >= 0.50 else { continue }
            let a = dots[i-2], b = dots[i-1], dt = hit.time-a.time
            guard (0.04...0.16).contains(dt), min(a.confidence,b.confidence) >= 0.5 else { continue }
            let v = (hit.image-a.image)*scale/dt
            guard v.y > 120, simd_length(v) < 2500,
                  b.image.y > a.image.y, hit.image.y >= b.image.y-0.004 else { continue }
            let next = dots[i+1], gap = next.time-hit.time
            guard gap > 0, gap <= 0.15,
                  (next.image.y-hit.image.y)*scale.y/gap < v.y*0.55 else { continue }
            let post = dots[(i+1)...].prefix { $0.time-hit.time < 0.64 }
            guard post.count >= 4, let last = post.last, last.time-hit.time >= 0.16,
                  post.allSatisfy({ simd_length(($0.image-hit.image)*scale) < width*0.19 }),
                  post.suffix(4).allSatisfy({ $0.confidence >= 0.5 && simd_length(($0.image-last.image)*scale) < 14 }) else { continue }
            func projected(_ dot: ShuttleDot) -> FloorPoint {
                let h = map.inverse * SIMD3(dot.image,1)
                return FloorPoint(h.x*6.1,h.y*13.4)/max(h.z,0.00001)
            }
            // Lissage du détecteur : le premier ralentissement peut
            // précéder le bas du rebond de quelques images. Conserver
            // uniquement une descente continue vers ce premier minimum.
            var bottom = hit
            var weak = 0
            for sample in post.prefix(4) {
                if sample.confidence < 0.5 { weak += 1 }
                guard sample.time-hit.time <= 0.17, weak <= 1, sample.confidence >= 0.45,
                      sample.image.y >= bottom.image.y,
                      simd_length((sample.image-bottom.image)*scale) < 22 else { break }
                bottom = sample
            }
            let p = projected(hit), q = projected(last)
            let low = projected(bottom)
            if initial == .unknown, bottom.confidence >= 0.6, abs(p.y-6.7) > 3.5, (low.y > 6.7) != winnerNear,
               min(low.x-0.46,5.64-low.x,low.y,13.4-low.y) > 0.28,
               (bottom.image.y-hit.image.y)*scale.y > 12, simd_distance(low,q) < 0.55,
               post.contains(where:{ $0.time > bottom.time && (bottom.image.y-$0.image.y)*scale.y > 3 }) {
                candidates.append((bottom.time,low,q,v.x,true))
                continue
            }
            guard (-1...7.1).contains(p.x), (-1.6...15).contains(p.y) else { continue }
            if let prev = candidates.last, hit.time-prev.time < 0.55 { continue }
            candidates.append((hit.time,p,q,v.x,false))
        }
        guard let impact = candidates.last else { return initial }
        if impact.rebound { return .winner }
        let p = impact.point, rest = impact.stop
        let near = p.y > 6.7
        let netDistance = abs(p.y-6.7)
        let margin = min(p.x-0.46,5.64-p.x,p.y,13.4-p.y)
        let stopMargin = min(rest.x-0.46,5.64-rest.x,rest.y,13.4-rest.y)
        // Ne pas confondre une sortie latérale qui longe le poteau avec
        // un volant ralenti dans les mailles.
        if near == winnerNear && margin < -0.08 && netDistance > 0.65 && stopMargin < 0 {
            return .out
        }
        let approach = dots.filter { (0.04...0.7).contains(impact.time-$0.time) && $0.confidence >= 0.50 }
        // Près du poteau, un vol qui tombe sans freinage du côté du
        // gagnant longe parfois la ligne au lieu de heurter le filet.
        if initial == .unknown && near == winnerNear && netDistance > 1 && abs(margin) < 0.18 &&
            abs(stopMargin) < 0.28 && abs(impact.side) > 20 && margin < stopMargin,
           let first = approach.first, let last = approach.last, last.time-first.time > 0.42,
           zip(approach,approach.dropFirst()).allSatisfy({ a,b in
               b.time-a.time <= 0.10 && b.image.y > a.image.y
           }) { return .out }
        if netDistance < 2.1 && abs(rest.y-6.7) < 1.7 {
            if margin < -0.1 && stopMargin < -0.1 && netDistance > 0.65 {
                return .out
            }
            // Le ruban peut dévier le volant sans arrêter l'échange.
            // Vérifier de quel côté il rebondit et finit sa course.
            if initial == .net, near != winnerNear, netDistance > 0.60,
               (rest.y-6.7)*(p.y-6.7) > 0, abs(rest.y-6.7) > netDistance,
               margin > 0.12, stopMargin > 0.12, approach.count >= 7,
               let early = approach.first, let late = approach.last,
               abs(early.image.x-late.image.x)*scale.x > 15,
               dots.contains(where: { sample in
                   (0.7...1.4).contains(impact.time-sample.time) && sample.confidence >= 0.5 &&
                   abs(sample.image.x-late.image.x)*scale.x > width*0.10 &&
                   (sample.image.x-early.image.x)*(early.image.x-late.image.x) > 0
               }),
               approach.contains(where:{ reachable($0,near:near) }) {
                return .winner
            }
            // Un amorti qui file en diagonale sous le ruban avec une
            // fente du receveur peut s'arrêter près du pied du filet.
            if initial == .net && near != winnerNear && netDistance > 0.48 && margin > 0.06,
               abs(impact.side) > 90 && impact.side*(rest.x-p.x) > 0,
               approach.suffix(6).contains(where:{ reachable($0,near:near) }) {
                return .winner
            }
            let heights = approach.compactMap { camera.section($0.image,depth:6.7) }
            let stopped = heights.filter { (0.80...1.57).contains($0.height) }
            if (stopped.count >= 3 || (netDistance < 0.28 && abs(rest.y-6.7) < 0.38)) && netDistance < 1.85 && abs(impact.side) < 300 {
                return .net
            }
        }
        guard initial == .unknown, netDistance > 1.3 else { return initial }
        // À hauteur du filet une immobilisation sans glissement
        // peut correspondre à un volant dans les mailles.
        if netDistance < 5.8 && abs(rest.y-p.y) < 0.55 && abs(impact.side) < 150 { return initial }
        if near != winnerNear && margin > -0.5 && (margin > 0.04 || stopMargin < -0.1) && stopMargin > -1.35 { return .winner }
        if near == winnerNear && margin < -0.04 && stopMargin < -0.1 { return .out }
        if near == winnerNear, netDistance > 6.45, abs(margin) < 0.16,
           abs(stopMargin) < 0.14, abs(rest.y-6.7) > netDistance, abs(impact.side) < 80 {
            return .out
        }
        return initial
    }

    private func resolved(_ detection: Detection, before serve: AutoStroke?, continuous: Bool = false) -> AutoRally {
        let rally = detection.rally
        // Une longue pause ne relie deux points que dans un match où les
        // deux préparations sont visibles, sans reprise intermédiaire.
        let limit = continuous ? 100.0 : 35.0
        guard let serve, (0.75...limit).contains(serve.time - rally.end),
              !setup.changes.contains(where: { $0 > rally.end && $0 <= serve.time }) else {
            // Sans confirmation du service, une chute au filet doit suivre
            // une frappe récente, distincte du rebond.
            guard let trace = detection.terminal, trace.settledAtNet, rally.finish == .unknown,
                  let last = rally.strokes.last, (0.18...(detection.tail.isEmpty ? 1.9 : 0.95)).contains(trace.time-last.time) else { return rally }
            return AutoRally(strokes:rally.strokes,end:rally.end,finish:.net)
        }
        // Le serveur donne le côté gagnant. Une chute contradictoire ne permet
        // plus d'attribuer une faute ou un coup gagnant au dernier frappeur.
        let finish = rally.finish == .unknown ? detection.tentativeFinish : rally.finish
        let agrees = finish.pointWon(last:rally.strokes.last) == serve.mine
        let inferred = detection.terminal?.finish(winnerNear:serve.mine == setup.isNear(at:rally.end)) ?? .unknown
        let cause = inferred != .unknown ? inferred : (agrees ? finish : .unknown)
        let winnerNear = serve.mine == setup.isNear(at:rally.end)
        var decision = finalFlight(detection.tail,end:rally.end,winnerNear:winnerNear,initial:cause)
        if decision == .net, let trace = detection.terminal, trace.settledAtNet,
           lowDeflection(detection.tail,stop:trace.time,defenderNear:!winnerNear) {
            decision = .winner
        }
        return AutoRally(strokes:rally.strokes,end:rally.end,finish:decision,nextServe:serve)
    }

    private func playerIndex(at time: Double) -> Int {
        var l = 0, h = players.count
        while l < h {
            let mid = (l+h)/2
            if players[mid].time < time { l = mid+1 } else { h = mid }
        }
        return l
    }

    private func feet(at time: Double) -> [FloorPoint] {
        let l = playerIndex(at:time)
        return [l-1,l].filter { players.indices.contains($0) && abs(players[$0].time-time) <= 0.25 }
            .sorted { abs(players[$0].time-time) < abs(players[$1].time-time) }
            .flatMap { players[$0].feet+players[$0].approximate }
    }

    private struct ServiceStart {
        let time: Double
        let foot: FloorPoint
        let strong: Bool
        var receiverOnly = false
        var near: Bool { !receiverOnly && foot.y > 6.7 }
    }

    private func pair(_ frame: PlayerFrame) -> (near: FloorPoint, far: FloorPoint)? {
        guard frame.feet.count == 2, let near = frame.feet.first(where: { $0.y > 6.7 }),
              let far = frame.feet.first(where: { $0.y < 6.7 }) else { return nil }
        return (near,far)
    }

    /// Durée de vol réellement suivie, sans compter les sauts d'une silhouette
    /// à l'autre, les points immobiles et les images manquantes.
    private func flight(_ dots: ArraySlice<ShuttleDot>) -> Double {
        var duration = 0.0
        for (a,b) in zip(dots,dots.dropFirst()) {
            let dt = b.time-a.time
            guard dt > 0, dt < 0.11, min(a.confidence,b.confidence) >= 0.50 else { continue }
            let speed = simd_distance(a.image*scale,b.image*scale)/dt
            if (85...2200).contains(speed) { duration += dt }
        }
        return duration
    }

    /// Régression logistique sur les positions des deux joueurs au service
    /// (ShuttleSet, 36 matchs). Comparer les deux hypothèses dans le repère
    /// du terrain afin de rendre le choix indépendant du côté de la caméra.
    static func servicePreference(near: FloorPoint, far: FloorPoint) -> Double {
        let lateral = abs(far.x-3.05) - abs(near.x-3.05)
        let a = abs(far.y-6.7), b = abs(near.y-6.7)
        return 6.83076*lateral + 0.07326*(a-b) + 0.17860*(a*a-b*b)
    }

    /// Le couloir de vol s'élargit du côté où les lignes divergent le
    /// plus. Une caméra placée à droite doit donner le reflet de la vue
    /// prise à gauche, y compris pour l’exclusion d’un terrain voisin.
    func flightCorridor(launch: Bool) -> ClosedRange<Double> {
        let left = screen(FloorPoint(0,6.7)).x, right = screen(FloorPoint(6.1,6.7)).x
        let c = setup.corners
        let skew = (c[0].x-c[3].x) - (c[2].x-c[1].x)
        let offset = min(1,max(-1,skew/0.30)) * (launch ? 0.0575 : 0.02)
        let margin = launch ? 0.0825 : 0.10
        return (left-margin-offset)...(right+margin-offset)
    }

    /// Caméra basse en simple. Le joueur éloigné peut rester masqué durant
    /// presque tout le match. N'utiliser alors que des préparations répétées
    /// au premier plan, avec déplacement puis vol dans le couloir du terrain.
    private func foregroundStarts(_ dots: [ShuttleDot]) throws -> [ServiceStart] {
        guard let first = players.first, let last = players.last, last.time-first.time > 80,
              players.filter({ pair($0) != nil }).count*5 < players.count else { return [] }
        func foreground(_ frame: PlayerFrame) -> FloorPoint? {
            let feet = frame.feet.filter { $0.y > 6.7 }
            return feet.count == 1 ? feet[0] : nil
        }
        let feet = players.map(foreground)
        guard feet.compactMap({ $0 }).count*3 > players.count else { return [] }
        let corridor = flightCorridor(launch:true)
        var cursor = 0, poses = [(time:Double,foot:FloorPoint)]()
        for i in players.indices where i >= 3 {
            if i.isMultiple(of:512) { try Task.checkCancellation() }
            let t = players[i].time
            guard let foot = feet[i], (8.65...10.6).contains(foot.y), abs(foot.x-3.05) < 2.35,
                  (0.55...1.15).contains(t-players[i-3].time) else { continue }
            let still = feet[(i-3)...i].compactMap { $0 }
            guard still.count == 4, still.allSatisfy({ simd_distance(foot,$0) <= 0.28 }) else { continue }
            var response = 0.0, travel = 0.0
            for j in players.indices.dropFirst(i+1) {
                let dt = players[j].time-t
                if dt > 2.5 { break }
                guard let next = feet[j] else { continue }
                travel = max(travel,simd_distance(foot,next))
                if dt <= 1.65 { response = travel }
            }
            guard response >= 0.34, travel >= 0.62 else { continue }
            while cursor < dots.count, dots[cursor].time < t-0.2 { cursor += 1 }
            let launch = dots[cursor...].prefix { $0.time < t+3.5 }.filter {
                corridor.contains($0.image.x)
            }
            guard flight(launch.prefix { $0.time < t+1.7 }) > 0.16,
                  flight(launch[...]) > 0.44 else { continue }
            let ready = still.reduce(FloorPoint.zero,+)/4
            if let prior = poses.last, t-prior.time < 2 {
                if (simd_distance(prior.foot,ready) > 0.45 || t-prior.time >= 1.4),
                   abs(prior.foot.y-9.3) < abs(ready.y-9.3) { continue }
                poses.removeLast()
            }
            poses.append((t,ready))
        }
        // Caler le centre sur les deux positions de service proches de la
        // médiane du court. Les pieds vus en oblique sont souvent décalés.
        let xs = poses.map(\.foot.x).filter { abs($0-3.05) < 0.75 }.sorted()
        var lower = 0, count = 0, center = 3.05
        for (i,x) in xs.enumerated() {
            while x-xs[lower] > 0.66 { lower += 1 }
            if i-lower+1 > count {
                count = i-lower+1
                center = (xs[lower]+x)/2
            }
        }
        guard count >= 4, abs(center-3.05) <= 0.4 else { return [] }
        var starts = [ServiceStart]()
        for (i,pose) in poses.enumerated() {
            if i.isMultiple(of:64) { try Task.checkCancellation() }
            let (time,foot) = pose
            let distance = abs(foot.x-center)
            guard distance < 0.39 || distance > 0.53 else { continue }
            let radius = distance > 0.8 ? FloorPoint(0.27,0.92) : FloorPoint(0.38,0.38)
            guard poses.lazy.filter({ simd_length(($0.foot-foot)/radius) < 1 }).prefix(3).count == 3 else { continue }
            if let prior = starts.last, time-prior.time < 8 { continue }
            starts.append(ServiceStart(time:time-(distance < 0.39 ? 0.24 : 0),foot:foot,strong:false,receiverOnly:distance > 0.53))
        }
        // Écarter les préparations isolées de l’échauffement.
        let firstRun = starts.indices.first { i in
            i+2 < starts.count && starts[i+2].time-starts[i].time < 65
        }
        guard let firstRun else { return [] }
        starts.removeFirst(firstRun)
        guard starts.count >= 6, starts.contains(where:{ $0.receiverOnly }),
              let a = starts.first, let b = starts.last, b.time-a.time <= Double(starts.count-1)*60 else { return [] }
        return starts
    }

    /// En simple, chercher une préparation stable en diagonale. Le joueur
    /// le plus près de la ligne centrale est le serveur probable. Il faut
    /// aussi un départ du receveur et un vol soutenu du volant.
    private func serviceStarts(_ dots: [ShuttleDot]) throws -> [ServiceStart] {
        guard !setup.doubles, !dots.isEmpty else { return [] }
        var result = [ServiceStart]()
        var cursor = 0
        for i in players.indices {
            if i.isMultiple(of:512) { try Task.checkCancellation() }
            let frame = players[i], t = frame.time
            guard let ready = pair(frame),
                  frame.feet.allSatisfy({ (1.65...5.3).contains(abs($0.y-6.7)) && abs($0.x-3.05) < 1.85 }),
                  (ready.near.x-3.05)*(ready.far.x-3.05) < 0.12 else { continue }
            let preference = Self.servicePreference(near:ready.near,far:ready.far)
            let near = abs(ready.near.x-3.05) < abs(ready.far.x-3.05)
            let server = near ? ready.near : ready.far
            let receiver = near ? ready.far : ready.near
            guard abs(server.x-3.05) < 0.65, abs(receiver.x-3.05)-abs(server.x-3.05) > 0.34 else { continue }
            let prior = players[..<i].reversed().prefix { t-$0.time <= 1.0 }.compactMap { previous in
                pair(previous).map { (previous.time,$0) }
            }
            guard prior.count >= 2, let first = prior.last, t-first.0 >= 0.58,
                  prior.allSatisfy({ _,p in
                      max(simd_distance(p.near,ready.near),simd_distance(p.far,ready.far)) < 0.42
                  }) else { continue }
            var response = 0.0, recovery = 0.0
            for next in players[(i+1)...].prefix(while: { $0.time-t <= 2.4 }) {
                for foot in next.feet {
                    if (foot.y > 6.7) == near {
                        recovery = max(recovery,simd_distance(foot,server))
                    } else if next.time-t <= 1.05 {
                        response = max(response,simd_distance(foot,receiver))
                    }
                }
            }
            guard response > 0.46 else { continue }
            while cursor < dots.count && dots[cursor].time < t-0.30 { cursor += 1 }
            let launch = dots[cursor...].prefix { $0.time < t+1.25 }
            let tracked = flight(launch)
            // Si les silhouettes se superposent à la reprise, exiger une
            // fente franche et davantage de vol suivi.
            guard tracked >= 0.28, recovery > 0.47 || (response > 0.85 && tracked > 0.60) else { continue }
            let strong = prior.allSatisfy { _,p in
                max(simd_distance(p.near,ready.near),simd_distance(p.far,ready.far)) < 0.33
            }
            guard strong || (abs(preference) >= 2.5 && (preference > 0) == near && tracked > 0.48) else { continue }
            // Prendre la dernière posture stable avant la reprise, au milieu
            // de l'intervalle d'échantillonnage des joueurs.
            let time = t-min(0.15,(t-players[i-1].time)/2)
            if let prior = result.last, time-prior.time < 2 {
                if prior.strong && !strong { continue }
                result.removeLast()
            }
            result.append(ServiceStart(time:time,foot:server,strong:strong))
        }
        if result.count < 3 {
            let alternative = try foregroundStarts(dots)
            if !alternative.isEmpty { return alternative }
        }
        // Une seconde posture incertaine pendant un échange en cours ne
        // constitue pas un nouveau départ, même en cas de perte du volant.
        let span = (result.last?.time ?? 0) - (result.first?.time ?? 0)
        if result.count < 3 || span > Double(result.count-1)*60 { return result.filter(\.strong) }
        return result.indices.compactMap { i in
            let candidate = result[i]
            if i > 0 && !candidate.strong && candidate.time-result[i-1].time < 8 { return nil }
            return candidate
        }
    }

    private func moving(_ a: PlayerFrame, _ b: PlayerFrame) -> Bool {
        let dt = b.time-a.time
        guard dt > 0, dt < 0.55 else { return false }
        return a.feet.contains { p in
            b.feet.contains { q in
                (p.y > 6.7) == (q.y > 6.7) && (2.25...11).contains(simd_distance(p,q)/dt)
            }
        }
    }

    /// Chercher la fin d'activité des deux joueurs en même temps que la
    /// perte du volant. Un dégagé peut sortir du cadre pendant plusieurs pas.
    private func playEnd(_ dots: ArraySlice<ShuttleDot>, from start: Double, until stop: Double,
                         playerIndex: inout Int) -> Double {
        var time = start, lastFlight = start, lastMove = start
        var cursor = dots.startIndex
        while time < stop, time-lastFlight <= 2.4, time-lastMove <= 2.8 {
            while cursor < dots.endIndex && dots[cursor].time < time { cursor += 1 }
            guard cursor < dots.endIndex else { break }
            let span = dots[cursor...].prefix { $0.time < time+0.8 }
            let tracked = flight(span)
            if tracked > 0.24 { lastFlight = time+0.8 }
            // Une pause du volant sur le terrain bloque les trajectoires
            // parasites captées ensuite, notamment sur le court voisin.
            if time > start+1, span.count >= 6, let first = span.first, let last = span.last,
               last.time-first.time >= 0.50, map.floor(first.image) != nil,
               span.allSatisfy({ simd_distance($0.image*scale,first.image*scale) < 16 }) {
                return min(time+0.35,stop)
            }
            while playerIndex+1 < players.count, players[playerIndex].time <= time+0.4 {
                let a = players[playerIndex], b = players[playerIndex+1]
                playerIndex += 1
                if a.time >= time-0.25, moving(a,b),
                   (pair(a) != nil && pair(b) != nil) || tracked > 0.36 {
                    lastMove = time+0.6
                }
            }
            time += 0.4
        }
        return min(stop,lastFlight,max(start+1.8,lastMove+1.5))
    }

    /// Repérer aussi le jeu entre deux mises en jeu reconnues. Si le départ
    /// d'un échange a été manqué, son successeur ne doit pas valider le point
    /// d'avant. Un déplacement isolé pour ramasser le volant ne suffit pas.
    private func interveningPlay(_ dots: ArraySlice<ShuttleDot>, allowSingle: Bool = false) -> Bool {
        guard let first = dots.first, let last = dots.last, last.time-first.time >= 0.6 else { return false }
        let low = playerIndex(at:first.time)
        var cursor = dots.startIndex
        var prior: Double?
        for i in low..<players.count {
            let t = players[i].time
            if t > last.time || i+1 >= players.count { break }
            guard allowSingle || (pair(players[i]) != nil && pair(players[i+1]) != nil), moving(players[i],players[i+1]) else { continue }
            while cursor < dots.endIndex && dots[cursor].time < t-0.6 { cursor += 1 }
            if flight(dots[cursor...].prefix { $0.time < t+0.6 }) > 0.30 {
                if let prior, t-prior <= 2.4 { return true }
                prior = t
            }
        }
        return false
    }

    private func reviewMatch(_ dots: [ShuttleDot], sampled: Int, starts: [ServiceStart]) throws -> ShuttleReview {
        var sequences = [AutoRally]()
        var cursor = 0, playerIndex = 0
        // En l'absence d'une cadence régulière, conserver aussi les extraits
        // sans préparation visible, notamment dans les vidéos montées.
        let span = (starts.last?.time ?? 0) - (starts.first?.time ?? 0)
        let regular = starts.count >= 3 && span <= Double(starts.count-1)*60
        let foreground = starts.contains { $0.receiverOnly }
        var pending: Detection?
        for i in 0...starts.count {
            try Task.checkCancellation()
            let start = i < starts.count ? starts[i] : nil
            let boundary = start.map { $0.time-0.75 } ?? Double.infinity
            let gap = dots[cursor...].prefix { $0.time < boundary }
            if foreground && i > 0 && flight(gap) > 1.8 && interveningPlay(gap,allowSingle:true) {
                if let pending { sequences.append(resolved(pending,before:nil)) }
                pending = nil
            }
            if (!regular && !gap.isEmpty) || interveningPlay(gap) {
                let next = start.map { AutoStroke(time:$0.time,mine:$0.near == setup.isNear(at:$0.time),shot:.serve) }
                let fragments = try reviewFlights(gap,sampled:gap.count,following:next).sequences
                // En match continu, une remise isolée ou un ramassage
                // ne justifie pas un point. Un vol soutenu non résolu
                // interdit néanmoins la liaison au service suivant.
                // Avant le premier service reconnu, écarter l'échauffement : garder les
                // seuls échanges soutenus qui le précèdent de peu.
                let games = fragments.filter { game in
                    if !regular { return true }
                    if i == 0, let start { return game.strokes.count >= 4 && start.time-game.end < 90 }
                    return game.strokes.count >= 3 || game.strokes.first?.shot == .serve
                }
                if !regular || !games.isEmpty || flight(gap) >= 1.2 {
                    if let pending { sequences.append(resolved(pending,before:nil)) }
                    pending = nil
                    sequences += games
                }
            }
            guard let start else { break }
            let next = i+1 < starts.count ? starts[i+1].time-0.75 : Double.infinity
            let stop = min(next,setup.changes.filter { $0 > start.time }.min() ?? next)
            while cursor < dots.count && dots[cursor].time < start.time { cursor += 1 }
            let window = dots[cursor...].prefix { $0.time <= stop }
            var end = playEnd(window,from:start.time,until:stop,playerIndex:&playerIndex)
            if regular && (foreground || end-start.time < 8) {
                // Une brève perte de suivi en plein vol ne clôt pas le rallye.
                let more = window.drop { $0.time < end+0.25 }.prefix { $0.time < end+4.2 }
                if let first = more.first, first.time-end <= 2.6,
                   interveningPlay(more,allowSingle:foreground) || (flight(more) > 0.78 && first.image.y < 0.16) {
                    end = playEnd(window.drop { $0.time < first.time },from:first.time,until:stop,playerIndex:&playerIndex)
                }
            }
            var run = [ShuttleDot]()
            var landing: Int?
            for dot in window.prefix(while: { $0.time <= end+0.36 }) {
                if let last = run.last, dot.time <= last.time { continue }
                run.append(dot)
                if let impact = landingIndex(run), foreground || run[impact].time > end-2.5 {
                    landing = impact
                    break
                }
            }
            var detection = analyze(run,landing:landing ?? landingIndex(run,atBreak:true),start:start,continuous:regular)
            if foreground, let current = detection, let last = current.rally.strokes.last,
               current.rally.end-last.time > 6.5 {
                // Un ramassage ou un volant voisin longtemps après la
                // dernière frappe visible ne qualifie pas la fin de jeu.
                let rally = AutoRally(strokes:current.rally.strokes,end:current.rally.end,finish:.unknown)
                detection = Detection(rally:rally,serve:current.serve,tentativeFinish:.unknown)
            } else if let finish = detection?.rally.end {
                let tail = window.drop(while: { $0.time < finish-4 }).prefix { $0.time <= finish+1.8 }
                let samples = Array(tail)
                detection?.terminal = terminalEvidence(samples,end:finish)
                if regular { detection?.tail = samples }
            }
            if regular, !foreground, let current = detection, current.rally.strokes.count == 1,
               current.rally.end-start.time < 1, current.terminal == nil,
               current.rally.finish == .unknown { continue }
            if let pending {
                sequences.append(resolved(pending,before:detection?.serve,continuous:regular && !foreground))
            }
            pending = detection
            while cursor < dots.count && dots[cursor].time < min(end+1,stop) { cursor += 1 }
        }
        if let pending { sequences.append(resolved(pending,before:nil)) }
        return ShuttleReview(sampled:sampled,visible:dots.count,sequences:sequences)
    }

    func review(_ dots: [ShuttleDot], sampled: Int) throws -> ShuttleReview {
        if low != nil { return try reviewLow(dots,sampled:sampled) }
        let raw = try segment(dots, sampled: sampled)
        guard !setup.doubles else {
            return ShuttleReview(sampled:raw.sampled,visible:raw.visible,sequences:raw.sequences,
                                 lowCamera:camera?.isLow == true ? true : nil)
        }
        let enriched = raw.sequences.map { rally in
            let strokes = rally.strokes.map { stroke in
                var shot = stroke
                let near = stroke.mine == setup.isNear(at:stroke.time)
                let distances = feet(at:stroke.time).filter {
                    ($0.y > 6.7) == near && (0...13.4).contains($0.y) && (0...6.1).contains($0.x)
                }.map { abs($0.y - 6.7) }
                if let first = distances.first, distances.allSatisfy({ ($0 >= 4.47) == (first >= 4.47) }) {
                    shot.rearCourt = first >= 4.47
                }
                return shot
            }
            return AutoRally(strokes:strokes,end:rally.end,finish:rally.finish,nextServe:rally.nextServe)
        }
        return ShuttleReview(sampled:sampled,visible:raw.visible,sequences:enriched)
    }

    /// Caméra basse : regrouper les passages d'un même échange, écarter les ramassages et
    /// l'échauffement, puis ne donner le point qu'à partir d'un service suivant confirmé.
    /// La profondeur est trop imprécise pour nommer les coups ou la fin de l'échange.
    private func reviewLow(_ dots: [ShuttleDot], sampled: Int) throws -> ShuttleReview {
        func changes(_ a: Double, _ b: Double) -> Bool { setup.changes.contains { $0 > a && $0 <= b } }
        var groups = [(strokes: [AutoStroke], end: Double)]()
        for part in try reviewFlights(dots[...],sampled:sampled,following:nil).sequences {
            guard let first = part.strokes.first, let last = part.strokes.last else { continue }
            let end = min(part.end,last.time+3)
            if let prior = groups.last, let stroke = prior.strokes.last, first.time-stroke.time < 4,
               !changes(stroke.time,first.time) {
                groups[groups.count-1] = (prior.strokes+part.strokes,end)
            } else { groups.append((part.strokes,end)) }
        }
        var rallies = groups.compactMap { group -> (strokes: [AutoStroke], end: Double, serve: AutoStroke?)? in
            guard let first = group.strokes.first, let last = group.strokes.last, group.strokes.count > 1,
                  last.time-first.time < 2.2*Double(group.strokes.count-1) else { return nil }
            var strokes = group.strokes, serve: AutoStroke?
            if served(first,in:dots) {
                let stroke = AutoStroke(time:first.time,mine:first.mine,shot:.serve)
                strokes[0] = stroke
                serve = stroke
            }
            return (strokes,group.end,serve)
        }
        let serves = rallies.compactMap(\.serve?.time)
        // Un match montre des services réguliers. Dans un court extrait, tout garder.
        if serves.count >= 6 {
            let begin = zip(serves,serves.dropFirst()).first { $1-$0 < 90 }?.0 ?? serves[0]
            rallies.removeAll { $0.strokes[0].time < begin || ($0.strokes.count < 3 && $0.serve == nil) }
        }
        let sequences = rallies.indices.map { i -> AutoRally in
            let rally = rallies[i]
            var next: AutoStroke?
            if i+1 < rallies.count, let serve = rallies[i+1].serve, (0.75...40).contains(serve.time-rally.end),
               !changes(rally.end,serve.time) { next = serve }
            return AutoRally(strokes:rally.strokes,end:rally.end,finish:.unknown,nextServe:next)
        }
        return ShuttleReview(sampled:sampled,visible:dots.count,sequences:sequences,lowCamera:true)
    }

    /// Première frappe précédée d'un volant calme, avec le joueur proche à sa place réglementaire.
    /// Un volant déjà en vol signifie que le service a été manqué.
    private func served(_ stroke: AutoStroke, in dots: [ShuttleDot]) -> Bool {
        guard let low else { return false }
        var l = 0, h = dots.count
        while l < h {
            let mid = (l+h)/2
            if dots[mid].time < stroke.time-1.4 { l = mid+1 } else { h = mid }
        }
        let before = dots[l...].prefix { $0.time <= stroke.time-0.03 }
        return flight(before.prefix { $0.time < stroke.time-0.6 }) <= 0.2 &&
            flight(before.drop { $0.time < stroke.time-0.6 }) <= 0.2 &&
            low.confirmsServe(near:stroke.mine == setup.isNear(at:stroke.time),at:stroke.time)
    }

    private func segment(_ dots: [ShuttleDot], sampled: Int) throws -> ShuttleReview {
        let starts = try serviceStarts(dots)
        guard !starts.isEmpty else { return try reviewFlights(dots[...],sampled:sampled,following:nil) }
        if starts.contains(where:{ $0.receiverOnly }) {
            let corridor = flightCorridor(launch:false)
            // Limiter la contamination des terrains voisins en hauteur,
            // sans tronquer les chutes près des lignes latérales.
            let baseline = min(setup.corners[0].y,setup.corners[1].y)
            let filtered = dots.filter { dot in
                corridor.contains(dot.image.x) || dot.image.y > baseline+0.025
            }
            let result = try reviewMatch(filtered,sampled:sampled,starts:starts)
            return ShuttleReview(sampled:sampled,visible:dots.count,sequences:result.sequences)
        }
        return try reviewMatch(dots,sampled:sampled,starts:starts)
    }

    private func reviewFlights(_ dots: ArraySlice<ShuttleDot>, sampled: Int, following: AutoStroke?) throws -> ShuttleReview {
        var sequences = [AutoRally](), run = [ShuttleDot]()
        var pending: Detection?
        var visible = 0
        var lastFlight: Double?
        func finish(_ stop: Int? = nil) {
            defer { run.removeAll(keepingCapacity:true) }
            let rested = lastFlight.map { (run.first?.time ?? $0)-$0 >= 2.2 } ?? true
            let detection = analyze(run,landing:stop ?? landingIndex(run,atBreak:true),rested:rested)
            // Ignorer les restes immobiles au sol, sans sauter par-dessus
            // une trajectoire en mouvement dont les contacts ont été perdus.
            if detection == nil {
                guard let first = run.first, let last = run.last, last.time-first.time >= 0.35,
                      run.contains(where: { simd_length(($0.image-first.image)*scale) > 55 }) else { return }
            }
            if let pending { sequences.append(resolved(pending,before:detection?.serve)) }
            pending = detection
            lastFlight = run.last?.time
        }
        let speed = low == nil ? 3300 : LowCamera.speed
        for i in dots.indices {
            if i.isMultiple(of:512) { try Task.checkCancellation() }
            let dot = dots[i]
            if let last = run.last {
                let dt = dot.time-last.time
                guard dt > 0 else { continue }
                let gap = simd_length((dot.image-last.image)*scale)
                if i+1 < dots.endIndex, gap > 55, dots[i+1].time-last.time < 0.14,
                   simd_length((dots[i+1].image-last.image)*scale) < gap*0.38 { continue }
                let highArc = max(last.image.y,dot.image.y) < 0.12 && dt < 1.25 && gap < 210
                let serving = run.count >= 5 && dt < 0.6 && gap < 48 &&
                    simd_length((run[run.count-5].image-last.image)*scale) < 9
                let flying = dt > 0.30 && dt <= 1.60 && run.count >= 4 &&
                    run.suffix(8).contains { simd_length(($0.image-last.image)*scale) > 30 } &&
                    landingIndex(run,atBreak:true) == nil
                if (dt > 0.30 && !highArc && !serving && !flying) || gap > speed*dt+30 ||
                    setup.isNear(at:last.time) != setup.isNear(at:dot.time) { finish() }
            }
            run.append(dot)
            visible += 1
            if let impact = landingIndex(run) { finish(impact) }
        }
        finish()
        if let pending { sequences.append(resolved(pending,before:pending.serve == nil ? nil : following)) }
        return ShuttleReview(sampled:sampled,visible:visible,sequences:sequences)
    }

    /// Descente puis arrêt ou petit rebond. Si le suivi s'interrompt juste
    /// après l'impact, chercher aussi un arrêt plus court et plus serré.
    private func landingIndex(_ run: [ShuttleDot], atBreak: Bool = false) -> Int? {
        guard run.count >= 10, let dot = run.last else { return nil }
        var start = run.count-1
        while start > 0 && dot.time-run[start].time < 0.25 && run[start].time-run[start-1].time < 0.11 { start -= 1 }
        guard start >= 3, run.count-start >= 4,
              atBreak || (dot.time-run[start].time >= 0.24 && run.count-start >= 6) else { return nil }
        let limit = atBreak ? run.count-4 : start
        for k in start...limit {
            var approach = k-1
            while approach > 0 && run[k].time-run[approach].time < 0.12 { approach -= 1 }
            let dt = run[k].time-run[approach].time
            guard dt >= 0.09, dt <= 0.20,
                  (run[k].image.y-run[approach].image.y)*scale.y > 165*dt else { continue }
            let impact = (k...min(k+3,run.count-1)).max { run[$0].image.y < run[$1].image.y } ?? k
            let rest = dot.time-run[impact].time
            let brief = rest < 0.18
            guard !brief || (atBreak && rest >= 0.12),
                  run[impact...].allSatisfy({ simd_length(($0.image-run[impact].image)*scale) < (brief ? 12 : 23) }),
                  abs(dot.image.y-run[impact].image.y)*scale.y < (brief ? 6 : 13) else { continue }
            return impact
        }
        return nil
    }

    private func analyze(_ run: [ShuttleDot], landing: Int?, start: ServiceStart? = nil, rested: Bool = true, continuous: Bool = false) -> Detection? {
        let end = landing ?? run.count-1
        guard end >= 7, run[end].time-run[0].time >= 0.35 else { return nil }
        if let low {
            let strokes = low.hits(run,end:end,rested:rested).map {
                AutoStroke(time:run[$0.index].time,mine:$0.near == setup.isNear(at:run[$0.index].time),shot:.unknown)
            }
            guard !strokes.isEmpty else { return nil }
            return Detection(rally:AutoRally(strokes:strokes,end:run[end].time,finish:.unknown),serve:nil,tentativeFinish:.unknown)
        }
        let contacts = flights.map { flights in
            flights.rally(run,end:end,rested:rested,server:start.map(\.near),net:classifier).map { hit in
                if let start, hit.index == 0 {
                    return Contact(index:0,foot:start.foot,strength:0,service:true,receiverOnly:start.receiverOnly)
                }
                return Contact(index:hit.index,foot:hit.foot,strength:0,service:hit.service)
            }
        } ?? contacts(run,end:end,start:start,rested:rested,continuous:continuous)
        guard let last = contacts.last else { return nil }
        let finish = landing == nil ? AutoRally.Finish.unknown : outcome(run,hit:last.index,end:end,near:last.near)
        let strokes = contacts.indices.map { i -> AutoStroke in
            let hit = contacts[i]
            let time = i == 0 ? start?.time ?? run[hit.index].time : run[hit.index].time
            let next = i+1 < contacts.count ? contacts[i+1] : nil
            let prev = i > 0 && !contacts[i-1].receiverOnly ? contacts[i-1] : nil
            let until = next?.index ?? end
            var shot: RallyTag.Shot = .unknown
            if hit.service { shot = .serve }
            else if let flights {
                let to = next?.foot ?? flights.foot(near:!hit.near)
                shot = classifier.predict(flight:run[until].time-time,from:hit.foot,to:to,
                                          incoming:prev.map { time-run[$0.index].time },previous:prev?.foot,
                                          receiver:next.map { $0.near != hit.near } ?? false,last:next == nil,
                                          shape:flights.shape(run,from:hit.index,to:until,hit.foot,to),
                                          before:flights.shape(run,from:prev?.index ?? hit.index,to:hit.index,prev?.foot ?? hit.foot,hit.foot))
            }
            else if let next, next.near != hit.near {
                let dt = run[until].time-time
                let incoming = prev.map { time-run[$0.index].time }
                let rise = (run[hit.index].image.y-(run[hit.index...until].map(\.image.y).min() ?? 0))*scale.y
                if rise > 160 && dt > 1.08 && abs(next.foot.y-6.7) > 3.8 {
                    shot = abs(hit.foot.y-6.7) > 4.6 ? .clear : .lift
                } else {
                    shot = classifier.predict(flight:dt,from:hit.foot,to:next.foot,
                                              incoming:incoming,previous:prev?.foot)
                }
            } else if next == nil && finish != .unknown {
                // Dernier coup sans receveur. Seules les signatures franches sont classées.
                let dt = run[until].time-time
                let depth = abs(hit.foot.y-6.7)
                let rise = (run[hit.index].image.y-(run[hit.index...until].map(\.image.y).min() ?? 0))*scale.y
                if rise > 145 && dt > 1.05 { shot = depth > 4.4 ? .clear : .lift }
                else if depth < 2.6 && dt < 1 && rise < 95 { shot = .net }
                else if depth > 4 && rise < 80 {
                    let first = run[hit.index+1]
                    let speed = simd_length((first.image-run[hit.index].image)*scale)/(first.time-time)
                    if dt < 0.72 || (finish == .net && speed > 1250) { shot = .smash }
                }
            }
            return AutoStroke(time:time,mine:hit.near == setup.isNear(at:time),shot:shot)
        }
        let serve = start != nil || reliableServe(contacts,run:run,landing:landing) ? strokes.first : nil
        guard contacts.count > 1 || finish != .unknown || serve != nil else { return nil }
        let tentative = landing != nil && finish == .unknown
            ? outcome(run,hit:last.index,end:end,near:last.near,withServe:true) : .unknown
        return Detection(rally:AutoRally(strokes:strokes,end:run[end].time,finish:finish),
                         serve:serve,tentativeFinish:tentative)
    }

    /// Contacts choisis un par un, en double ou sans perspective exploitable.
    private func contacts(_ run: [ShuttleDot], end: Int, start: ServiceStart?, rested: Bool, continuous: Bool) -> [Contact] {
        var contacts: [Contact] = []
        if let start {
            contacts.append(Contact(index:0,foot:start.foot,strength:0,service:true,receiverOnly:start.receiverOnly))
        }
        for i in 1..<end {
            let dot = run[i], t = dot.time
            if let start, t-start.time < 0.28 { continue }
            var a = i-1, b = i+1
            while a > 0 && t-run[a].time < 0.09 { a -= 1 }
            while b < end && run[b].time-t < 0.09 { b += 1 }
            let before = t-run[a].time, after = run[b].time-t
            guard before >= 0.06, before < 0.21, after >= 0.06, after < 0.60 else { continue }
            if start != nil && (a..<b).contains(where: { j in
                let dt = run[j+1].time-run[j].time
                return simd_length((run[j+1].image-run[j].image)*scale) > 3300*dt+30
            }) { continue }
            let v = (dot.image-run[a].image)*scale/before
            let w = (run[b].image-dot.image)*scale/after
            let turn = simd_length(w-v)
            let reversal = v.y > 45 && w.y < -42
            let sideways = abs(v.x-w.x) > 125 && (v.x*w.x <= 0 || abs(w.x) > 2*abs(v.x))
            let overhead = v.y > 40 && w.y-v.y > 170 && w.y > 1.45*v.y &&
                (w.y-v.y > 305 || abs(w.x-v.x) > 88)
            let hiddenLaunch = after >= 0.22 && after < 0.60 && t-run[0].time > 0.30 &&
                (dot.image.y-run[b].image.y)*scale.y > 9 && simd_length(v) < 50 &&
                simd_length((dot.image-run[0].image)*scale) < 15
            if after >= 0.22 && !hiddenLaunch { continue }
            let launch = rested && contacts.isEmpty && i >= 3 && t-run[0].time >= 0.095 &&
                (hiddenLaunch || (simd_length(v) < 60 && simd_length(w) > 80 && w.y < -12))
            guard (reversal && turn > 155) || sideways || overhead || launch else { continue }
            guard simd_length(w) > 75 || hiddenLaunch, t < run[end].time-0.15 else { continue }
            let prior = contacts.last
            let competing = prior.map { t-run[$0.index].time < 0.235 } ?? false
            // Un premier échantillon tardif peut être suivi d’une déviation
            // quasi immédiate. Elle ne remplace pas le service déjà confirmé.
            if competing, prior?.service == true, start != nil { continue }
            let previous = competing ? contacts.dropLast().last : prior
            var best: Contact?
            for foot in feet(at:t) {
                let near = foot.y > 6.7
                let delta = (screen(foot)-dot.image)*scale
                let width = (screen(FloorPoint(6.1,foot.y)).x-screen(FloorPoint(0,foot.y)).x)*scale.x
                guard width > 0 else { continue }
                let height = delta.y/width, side = abs(delta.x)/width
                guard (-0.015...0.52).contains(height), side < 0.35 else { continue }
                if !reversal && !sideways && !launch && (near || height < 0.23) { continue }
                if launch && (height > 0.28 || side > 0.17) { continue }
                if let previous, near == previous.near && t-run[previous.index].time < 1.05 { continue }
                let penalty = previous.map { $0.near == near ? 0.42 : 0 } ?? 0
                // Deux silhouettes peuvent se superposer. À la profondeur
                // du joueur, pénaliser les contacts hors de portée.
                var reachPenalty = 0.0
                if continuous, let section = camera?.section(dot.image,depth:foot.y) {
                    if abs(section.x-foot.x) > 1.6 || !(0.05...3.3).contains(section.height) {
                        reachPenalty = 1
                    }
                }
                let strength = turn / (1 + side + abs(height-0.22) + penalty + reachPenalty)
                if strength > best?.strength ?? 0 {
                    best = Contact(index:i,foot:foot,strength:strength,service:launch)
                }
            }
            guard let best else { continue }
            if competing, let prior {
                if best.strength > prior.strength { contacts[contacts.count-1] = best }
            } else { contacts.append(best) }
        }
        return contacts
    }

    /// Un simple premier contact ne suffit pas. Vérifier le départ à l'arrêt,
    /// la position du serveur et la réception ou la chute du service.
    private func reliableServe(_ contacts: [Contact], run: [ShuttleDot], landing: Int?) -> Bool {
        guard let first = contacts.first, first.service, abs(first.foot.y-6.7) >= 1.65 else { return false }
        let hit = run[first.index]
        let still = run[...first.index].reversed().prefix { hit.time-$0.time <= 0.20 }
        let until = contacts.dropFirst().first?.index ?? landing
        guard still.count >= 4, let start = still.last, hit.time-start.time >= 0.09,
              still.allSatisfy({ simd_length(($0.image-hit.image)*scale) < 12 }),
              still.contains(where: { $0.confidence >= 0.50 }),
              let until, (0.18...3).contains(run[until].time-hit.time),
              run[first.index...until].contains(where: {
                  $0.confidence >= 0.50 && simd_length(($0.image-hit.image)*scale) > 26
              }) else { return false }
        return contacts.count == 1 || contacts[1].near != first.near
    }

    func outcome(_ run: [ShuttleDot], hit: Int, end: Int, near: Bool, withServe: Bool = false) -> AutoRally.Finish {
        guard end > hit+4, run.count > end+3, run.last!.time-run[end].time >= (withServe ? 0.12 : 0.18),
              run[end].time-run[hit].time >= 0.18, run[end].time-run[hit].time < 3,
              (hit+1...end).allSatisfy({ run[$0].time-run[$0-1].time <= 0.18 }),
              run[end...].allSatisfy({ simd_length(($0.image-run[end].image)*scale) < 23 }),
              run[end-3...end].allSatisfy({ $0.confidence >= 0.50 }) else { return .unknown }
        let h = map.inverse * SIMD3(run[end].image,1)
        guard h.z > 0.0001 else { return .unknown }
        let p = FloorPoint(h.x*6.1,h.y*13.4)/h.z
        let across = (6.7-p.y) * (near ? 1.0 : -1.0)
        let edge = setup.doubles ? 0.0 : 0.46
        let margin = min(p.x-edge,6.1-edge-p.x,p.y,13.4-p.y)
        if abs(across) < 0.46 && (0...6.1).contains(p.x) {
            // Une cassure au niveau du ruban puis une chute vers la base du filet.
            let base = screen(FloorPoint(p.x,6.7))
            let width = (screen(FloorPoint(6.1,6.7)).x-screen(FloorPoint(0,6.7)).x)*scale.x
            for i in (hit+1)..<(end-2) {
                let delta = (base-run[i].image)*scale
                let incoming = (run[i].image-run[i-1].image)*scale/(run[i].time-run[i-1].time)
                let outgoing = (run[i+2].image-run[i].image)*scale/(run[i+2].time-run[i].time)
                let slowerImpact = withServe && abs(across) < 0.25 && outgoing.y > 0 &&
                    simd_length(incoming) > 260 && abs(delta.x) < width*0.12
                if (0.15...0.29).contains(delta.y/width), abs(delta.x) < width*0.24,
                   (simd_length(incoming) > 430 || slowerImpact), simd_length(outgoing) < simd_length(incoming)*0.50 {
                    return .net
                }
            }
            return .unknown
        }
        guard across > 0.46, margin > -2.0 else { return .unknown }
        // Une chute proche de la ligne reste exploitable si le service
        // suivant la corrobore. Sur la ligne même, seule l'équipe est connue.
        let clearance = withServe ? 0.08 : 0.22
        if margin < -clearance { return .out }
        if margin > clearance { return .winner }
        return .unknown
    }
}
