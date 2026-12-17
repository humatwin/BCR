import Foundation
import simd

struct PlayerFrame: Sendable {
    let time: Double
    let feet: [FloorPoint]
}

struct AutoStroke: Codable, Sendable, Identifiable {
    let time: Double
    let mine: Bool
    let shot: RallyTag.Shot
    var id: Double { time }
}

struct AutoRally: Codable, Sendable, Identifiable {
    enum Finish: String, Codable, Sendable { case winner, out, net, unknown }
    let strokes: [AutoStroke]
    let end: Double
    let finish: Finish
    var id: Double { strokes.first?.time ?? end }
    var won: Bool? {
        guard let last = strokes.last, finish != .unknown else { return nil }
        return finish == .winner ? last.mine : !last.mine
    }
}

struct ShuttleReview: Codable, Sendable {
    let sampled: Int
    let visible: Int
    let sequences: [AutoRally]

    var usable: Bool {
        visible >= 12 && sequences.contains {
            $0.strokes.count >= 2 && $0.strokes.contains { $0.shot != .unknown }
        }
    }
}

/// Détection temporelle dans l'image. La projection au sol du volant est
/// réservée aux arrêts confirmés, jamais au sommet d'une trajectoire.
struct ShuttleAnalysis {
    private let map: CourtMap
    private let setup: AnalystSetup
    private let players: [PlayerFrame]
    private let classifier: StrokeClassifier
    private let scale: FloorPoint
    private let projection: simd_double3x3

    init(map: CourtMap, setup: AnalystSetup, players: [PlayerFrame], classifier: StrokeClassifier) {
        self.map = map
        self.setup = setup
        self.players = players
        self.classifier = classifier
        let c = setup.corners
        scale = FloorPoint(1080/(c[1].x-c[0].x+c[2].x-c[3].x),760/(c[2].y+c[3].y-c[0].y-c[1].y))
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
        var near: Bool { foot.y > 6.7 }
    }

    private func feet(at time: Double) -> [FloorPoint] {
        var l = 0, h = players.count
        while l < h {
            let mid = (l+h)/2
            if players[mid].time < time { l = mid+1 } else { h = mid }
        }
        return [l-1,l].filter { players.indices.contains($0) && abs(players[$0].time-time) <= 0.25 }
            .sorted { abs(players[$0].time-time) < abs(players[$1].time-time) }
            .flatMap { players[$0].feet }
    }

    func review(_ dots: [ShuttleDot], sampled: Int) throws -> ShuttleReview {
        var sequences = [AutoRally](), run = [ShuttleDot]()
        var visible = 0
        func finish(_ stop: Int? = nil) {
            if let rally = analyze(run,landing:stop) { sequences.append(rally) }
            run.removeAll(keepingCapacity:true)
        }
        for i in dots.indices {
            if i.isMultiple(of:512) { try Task.checkCancellation() }
            let dot = dots[i]
            if let last = run.last {
                let dt = dot.time-last.time
                guard dt > 0 else { continue }
                let gap = simd_length((dot.image-last.image)*scale)
                if i+1 < dots.count, gap > 55, dots[i+1].time-last.time < 0.14,
                   simd_length((dots[i+1].image-last.image)*scale) < gap*0.38 { continue }
                let highArc = max(last.image.y,dot.image.y) < 0.12 && dt < 1.25 && gap < 210
                let serving = run.count >= 5 && dt < 0.6 && gap < 48 &&
                    simd_length((run[run.count-5].image-last.image)*scale) < 9
                if (dt > 0.30 && !highArc && !serving) || gap > 3300*dt+30 ||
                    setup.isNear(at:last.time) != setup.isNear(at:dot.time) { finish() }
            }
            run.append(dot)
            visible += 1
            guard run.count >= 10 else { continue }
            // Une descente suivie d'un petit rebond ou d'un arrêt met fin à la séquence.
            var k = run.count-1
            while k > 0 && dot.time-run[k].time < 0.25 && run[k].time-run[k-1].time < 0.11 { k -= 1 }
            guard k >= 3, dot.time-run[k].time >= 0.24, run.count-k >= 6 else { continue }
            var approach = k-1
            while approach > 0 && run[k].time-run[approach].time < 0.12 { approach -= 1 }
            let dt = run[k].time-run[approach].time
            guard dt >= 0.09, dt <= 0.20,
                  (run[k].image.y-run[approach].image.y)*scale.y > 165*dt else { continue }
            // Mesurer le ralentissement autour de l'impact, même lorsque le volant glisse un peu.
            let impact = (k...min(k+3,run.count-1)).max { run[$0].image.y < run[$1].image.y } ?? k
            guard dot.time-run[impact].time >= 0.18,
                  run[impact...].allSatisfy({ simd_length(($0.image-run[impact].image)*scale) < 23 }),
                  abs(dot.image.y-run[impact].image.y)*scale.y < 13 else { continue }
            finish(impact)
        }
        finish()
        return ShuttleReview(sampled:sampled,visible:visible,sequences:sequences)
    }

    private func analyze(_ run: [ShuttleDot], landing: Int?) -> AutoRally? {
        let end = landing ?? run.count-1
        guard end >= 7, run[end].time-run[0].time >= 0.35 else { return nil }
        var contacts: [Contact] = []
        for i in 1..<end {
            let dot = run[i], t = dot.time
            var a = i-1, b = i+1
            while a > 0 && t-run[a].time < 0.09 { a -= 1 }
            while b < end && run[b].time-t < 0.09 { b += 1 }
            let before = t-run[a].time, after = run[b].time-t
            guard before >= 0.06, before < 0.21, after >= 0.06, after < 0.60 else { continue }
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
            let launch = contacts.isEmpty && i >= 3 && t-run[0].time >= 0.095 &&
                (hiddenLaunch || (simd_length(v) < 60 && simd_length(w) > 80 && w.y < -12))
            guard (reversal && turn > 155) || sideways || overhead || launch else { continue }
            guard simd_length(w) > 75 || hiddenLaunch, t < run[end].time-0.15 else { continue }
            let prior = contacts.last
            let competing = prior.map { t-run[$0.index].time < 0.235 } ?? false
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
                let strength = turn / (1 + side + abs(height-0.22) + penalty)
                if strength > best?.strength ?? 0 {
                    best = Contact(index:i,foot:foot,strength:strength,service:launch)
                }
            }
            guard let best else { continue }
            if competing, let prior {
                if best.strength > prior.strength { contacts[contacts.count-1] = best }
            } else { contacts.append(best) }
        }
        guard let last = contacts.last else { return nil }
        let finish = landing == nil ? AutoRally.Finish.unknown : outcome(run,hit:last.index,end:end,near:last.near)
        if contacts.count == 1 && finish == .unknown { return nil }
        let strokes = contacts.indices.map { i -> AutoStroke in
            let hit = contacts[i], time = run[hit.index].time
            let next = i+1 < contacts.count ? contacts[i+1] : nil
            let prev = i > 0 ? contacts[i-1] : nil
            let until = next?.index ?? end
            var shot: RallyTag.Shot = .unknown
            if hit.service { shot = .serve }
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
        return AutoRally(strokes:strokes,end:run[end].time,finish:finish)
    }

    func outcome(_ run: [ShuttleDot], hit: Int, end: Int, near: Bool) -> AutoRally.Finish {
        guard end > hit+4, run.count > end+3, run.last!.time-run[end].time >= 0.18,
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
                if (0.15...0.29).contains(delta.y/width), abs(delta.x) < width*0.24,
                   simd_length(incoming) > 430, simd_length(outgoing) < simd_length(incoming)*0.50 {
                    return .net
                }
            }
            return .unknown
        }
        guard across > 0.46, margin > -2.0 else { return .unknown }
        if margin < -0.22 { return .out }
        if margin > 0.22 { return .winner }
        return .unknown
    }
}
