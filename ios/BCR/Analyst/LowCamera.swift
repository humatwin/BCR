import Foundation
import simd

/// Caméra posée près du sol, derrière le terrain. Le regard est à hauteur des frappes :
/// ni la hauteur du volant ni les pieds ne disent qui frappe, et le joueur éloigné est
/// souvent caché. L'échange est donc résolu en entier, à partir de vols plausibles.
/// Le même calcul des vols départage les frappeurs en simple sur une caméra haute (`sides`, `missing`).
struct LowCamera {
    /// En dessous, le terrain est trop écrasé pour mesurer une profondeur.
    static let height = 3.0
    /// Étirement vertical maximal par rapport à l'image. De 1,30 à 1,52 sur les bons cadrages.
    static let stretch = 1.6
    /// Saut maximal entre deux images. Un smash du joueur proche passe tout près de l'objectif.
    static let speed = 9000.0

    struct Hit {
        let index: Int
        let near: Bool
        let foot: FloorPoint
        let service: Bool
    }

    private struct Sides { let near: FloorPoint?, far: FloorPoint? }
    private struct Node {
        let index: Int
        let turn: Double
        let launch: Bool
        let sides: Sides
        let reach: [Double]
    }
    private static let nearDepth = 10.0, farDepth = 3.2

    let camera: CourtCamera
    let aspect: Double
    let scale: FloorPoint
    let players: [PlayerFrame]

    /// Vrai si les coins décrivent une prise de vue trop basse pour les coups et les distances.
    static func applies(corners: [FloorPoint], aspect: Double) -> Bool {
        guard let map = CourtMap(corners), let camera = CourtCamera(map:map,aspect:aspect) else { return false }
        return camera.isLow
    }

    private func index(at time: Double) -> Int {
        var l = 0, h = players.count
        while l < h {
            let mid = (l+h)/2
            if players[mid].time < time { l = mid+1 } else { h = mid }
        }
        return l
    }

    /// Joueur du côté demandé, au plus près de l'instant. Absent s'il est masqué trop longtemps.
    private func player(at time: Double, near: Bool) -> FloorPoint? {
        let l = index(at:time)
        var best: (gap: Double, foot: FloorPoint)?
        func look(_ i: Int) -> Bool {
            let gap = abs(players[i].time-time)
            if gap > 0.7 || gap >= best?.gap ?? .infinity { return true }
            guard let foot = (players[i].feet+players[i].approximate).first(where:{ ($0.y > 6.7) == near }) else { return false }
            best = (gap,foot)
            return true
        }
        for i in (max(0,l-4)..<l).reversed() where look(i) { break }
        for i in l..<min(players.count,l+4) where look(i) { break }
        return best?.foot
    }

    /// Sens d'un vol entre deux frappes, en logit (positif : parti du joueur proche), et écart
    /// au carré, en mètres, à un vol plausible. Régression logistique ajustée sur 342 vols
    /// annotés de quatre matchs. Voir ANALYSTE.md, « Caméra basse ».
    private func direction(_ run: [ShuttleDot], _ a: Int, _ b: Int, _ from: Sides, _ to: Sides) -> (sign: Double, misfit: Double)? {
        guard b-a >= 5 else { return nil }
        let begin = run[a].time, total = run[b].time-begin
        func speed(_ i: Int, _ j: Int) -> Double {
            var length = 0.0
            for k in i..<j { length += simd_length((run[k+1].image-run[k].image)*FloorPoint(1,1/aspect)) }
            return length/(run[j].time-run[i].time)
        }
        let third = (b-a)/3
        // Un volant qui s'éloigne ralentit beaucoup plus dans l'image qu'un volant qui arrive.
        let pace = log((speed(a,a+third)+0.02)/(speed(b-third,b)+0.02))
        func fit(near: Bool) -> (x: Double, h: Double, feet: Double, below: Double)? {
            let p = near ? from.near : from.far, q = near ? to.far : to.near
            let ya = p?.y ?? (near ? Self.nearDepth : Self.farDepth), yb = q?.y ?? (near ? Self.farDepth : Self.nearDepth)
            guard let s = camera.section(run[a].image,depth:ya), let e = camera.section(run[b].image,depth:yb) else { return nil }
            var dx = 0.0, dh = 0.0, low = min(s.height,e.height), n = 0.0
            for i in stride(from:a,through:b,by:max(1,(b-a)/12)) {
                let u = (run[i].time-begin)/total
                // Freinage de l'air le long du terrain, puis chute sous la gravité.
                let along = (1-exp(-1.2*u))/(1-exp(-1.2))
                guard let c = camera.section(run[i].image,depth:ya+(yb-ya)*along) else { return nil }
                let x = c.x-(s.x+(e.x-s.x)*along)
                let h = c.height-(s.height+(e.height-s.height)*u+4*total*total*u*(1-u))
                dx += x*x; dh += h*h; low = min(low,c.height); n += 1
            }
            let feet = (p.map { abs(s.x-$0.x) } ?? 0.9)+(q.map { abs(e.x-$0.x) } ?? 0.9)
            return (sqrt(dx/n),sqrt(dh/n),feet,max(0,-low))
        }
        guard let away = fit(near:true), let back = fit(near:false) else { return nil }
        func clip(_ v: Double, _ limit: Double) -> Double { max(-limit,min(limit,v)) }
        let sign = -0.31 + 0.162*clip(pace,3)
            + 2.134*clip(log((back.x+0.1)/(away.x+0.1)),3)
            + 0.652*clip(log((back.h+0.1)/(away.h+0.1)),3)
            + 1.807*clip(back.feet-away.feet,3)
            + 1.278*clip(back.below-away.below,2)
        let best = sign > 0 ? away : back
        return (sign,best.x*best.x+best.h*best.h/(1+total*total))
    }

    private func nodes(_ run: [ShuttleDot], end: Int, rested: Bool) -> [Node] {
        var nodes = [Node]()
        for i in 1..<end {
            let dot = run[i], t = dot.time
            var a = i-1, b = i+1
            while a > 0 && t-run[a].time < 0.09 { a -= 1 }
            while b < end && run[b].time-t < 0.09 { b += 1 }
            let before = t-run[a].time, after = run[b].time-t
            guard before >= 0.06, before < 0.21, after >= 0.06, after < 0.60 else { continue }
            let v = (dot.image-run[a].image)*scale/before, w = (run[b].image-dot.image)*scale/after
            let turn = simd_length(w-v)
            let hiddenLaunch = after >= 0.22 && t-run[0].time > 0.30 &&
                (dot.image.y-run[b].image.y)*scale.y > 9 && simd_length(v) < 50 &&
                simd_length((dot.image-run[0].image)*scale) < 15
            if after >= 0.22 && !hiddenLaunch { continue }
            let launch = rested && i >= 3 && t-run[0].time >= 0.095 &&
                (hiddenLaunch || (simd_length(v) < 60 && simd_length(w) > 80 && w.y < -12))
            guard turn > 155 || launch, simd_length(w) > 75 || hiddenLaunch, t < run[end].time-0.15 else { continue }
            let sides = Sides(near:player(at:t,near:true),far:player(at:t,near:false))
            func reach(_ foot: FloorPoint?, _ depth: Double) -> Double {
                guard let s = camera.section(dot.image,depth:foot?.y ?? depth) else { return 9 }
                let x = foot.map { max(0,abs(s.x-$0.x)-1.3) } ?? 0.4
                let h = max(0,-s.height,s.height-3.2)/0.4
                return min(9,4*x*x+h*h)
            }
            let node = Node(index:i,turn:turn,launch:launch,sides:sides,
                            reach:[reach(sides.near,Self.nearDepth),reach(sides.far,Self.farDepth)])
            // Ne garder que la cassure la plus nette dans son voisinage.
            if let last = nodes.last, t-run[last.index].time < 0.10 {
                if turn > last.turn || (launch && !last.launch) { nodes[nodes.count-1] = node }
            } else { nodes.append(node) }
        }
        return nodes
    }

    /// Meilleure suite de frappes du passage. L'alternance reste un indice : deux frappes
    /// de suite du même joueur sont permises, avec un coût, si celle du milieu est perdue.
    func hits(_ run: [ShuttleDot], end: Int, rested: Bool) -> [Hit] {
        guard end > 1 else { return [] }
        let nodes = nodes(run,end:end,rested:rested)
        var score = [[Double]](), from = [[(node: Int, side: Int)]]()
        for j in nodes.indices {
            var best = [0.0,0.0], back = [(node:-1,side:0),(node:-1,side:0)]
            // Après un repos, la place du joueur proche désigne le serveur probable.
            let t = run[nodes[j].index].time
            if rested, t-run[0].time < 1.5 {
                if confirmsServe(near:true,at:t) { best[1] = -3 }
                else if confirmsServe(near:false,at:t) { best[0] = -3 }
            }
            for i in nodes.indices.prefix(j).reversed() {
                let dt = run[nodes[j].index].time-run[nodes[i].index].time
                if dt < 0.3 { continue }
                if dt > 6 { break }
                let flight = dt < 2.8 ? direction(run,nodes[i].index,nodes[j].index,nodes[i].sides,nodes[j].sides) : nil
                for side in 0...1 {
                    for prior in 0...1 {
                        var cost = dt < 1 ? 8.0 : 4.0
                        if side != prior {
                            cost = flight.map { Self.cost($0,near:prior == 0)+0.5*min(4,$0.misfit) } ?? 3
                        }
                        if nodes[j].launch { cost += 0.5 }
                        let total = score[i][prior]-cost
                        if total > best[side] { best[side] = total; back[side] = (i,prior) }
                    }
                }
            }
            let gain = 1.5+min(3,nodes[j].turn*0.004)
            score.append([best[0]+gain-nodes[j].reach[0],best[1]+gain-nodes[j].reach[1]])
            from.append(back)
        }
        var node = -1, side = 0, top = 0.0
        for j in nodes.indices {
            for s in 0...1 where score[j][s] > top { top = score[j][s]; node = j; side = s }
        }
        var result = [Hit]()
        while node >= 0 {
            let n = nodes[node], prior = from[node][side]
            let foot = (side == 0 ? n.sides.near : n.sides.far) ?? FloorPoint(3.05,side == 0 ? Self.nearDepth : Self.farDepth)
            result.append(Hit(index:n.index,near:side == 0,foot:foot,service:prior.node < 0 && n.launch))
            (node,side) = prior
        }
        return result.reversed()
    }

    /// Coût d'un vol parti du côté indiqué.
    private static func cost(_ flight: (sign: Double, misfit: Double), near: Bool) -> Double {
        min(8,log(1+exp(near ? -flight.sign : flight.sign)))
    }

    /// Mètres hors de portée du joueur, au carré. Sans joueur visible, un léger doute.
    private func reach(_ dot: ShuttleDot, _ foot: FloorPoint?, near: Bool) -> Double? {
        guard let p = camera.section(dot.image,depth:foot?.y ?? (near ? Self.nearDepth : Self.farDepth)) else { return nil }
        let x = foot.map { max(0,abs(p.x-$0.x)-1) } ?? 0.4, h = max(0,-p.height,p.height-3)/0.4
        return 4*x*x+h*h
    }

    private func sides(at time: Double) -> Sides { Sides(near:player(at:time,near:true),far:player(at:time,near:false)) }

    /// Position supposée du frappeur, même masqué.
    func foot(at time: Double, near: Bool) -> FloorPoint {
        player(at:time,near:near) ?? FloorPoint(3.05,near ? Self.nearDepth : Self.farDepth)
    }

    /// Frappeur de chaque contact déjà repéré, résolu sur tout l'échange. Choisis un par un,
    /// un coup manqué inverse les joueurs jusqu'à la fin. Ici, deux coups de suite du même
    /// joueur restent possibles, avec un coût, si les vols montrent qu'il en manque un.
    func sides(_ run: [ShuttleDot], hits: [Int], guess: [Bool], server: Bool?) -> [Bool] {
        var score = [[Double]](), from = [[Int]](), seen = [Sides]()
        for (j,k) in hits.enumerated() {
            let now = sides(at:run[k].time)
            var cost = [min(4,reach(run[k],now.near,near:true) ?? 4),min(4,reach(run[k],now.far,near:false) ?? 4)]
            cost[guess[j] ? 1 : 0] += 0.5
            if j == 0, let server { cost[server ? 1 : 0] += 6 }
            var back = [0,0]
            if j > 0 {
                let dt = run[k].time-run[hits[j-1]].time
                let flight = dt < 2.8 ? direction(run,hits[j-1],k,seen[j-1],now) : nil
                for side in 0...1 {
                    let paths = (0...1).map { prior in
                        score[j-1][prior]+(side == prior ? (dt < 1 ? 4 : 2)
                            : flight.map { Self.cost($0,near:prior == 0)+0.3*min(4,$0.misfit) } ?? 1)
                    }
                    back[side] = paths[0] <= paths[1] ? 0 : 1
                    cost[side] += paths[back[side]]
                }
            }
            score.append(cost); from.append(back); seen.append(now)
        }
        guard let last = score.last else { return [] }
        var side = last[0] <= last[1] ? 0 : 1, near = [Bool]()
        for back in from.reversed() { near.append(side == 0); side = back[side] }
        return near.reversed()
    }

    /// Coup adverse oublié entre deux coups du même joueur : une cassure à portée de
    /// l'adversaire, qui sépare un aller et un retour plausibles.
    func missing(_ run: [ShuttleDot], from: Int, to: Int, near: Bool) -> Int? {
        let start = run[from].time, stop = run[to].time, before = sides(at:start), after = sides(at:stop)
        var best: (score: Double, index: Int)?
        for i in from+1..<max(from+1,to) {
            let t = run[i].time
            guard t-start >= 0.3, stop-t >= 0.3 else { continue }
            var a = i-1, b = i+1
            while a > from && t-run[a].time < 0.09 { a -= 1 }
            while b < to && run[b].time-t < 0.09 { b += 1 }
            let turn = simd_length((run[b].image-run[i].image)*scale/(run[b].time-t)-(run[i].image-run[a].image)*scale/(t-run[a].time))
            guard t-run[a].time < 0.45, run[b].time-t < 0.45, turn > 90 else { continue }
            let now = sides(at:t)
            guard let reach = reach(run[i],near ? now.near : now.far,near:near), reach < 2 else { continue }
            func cost(_ flight: (sign: Double, misfit: Double)?, _ near: Bool) -> Double {
                flight.map { Self.cost($0,near:near)+0.3*min(4,$0.misfit) } ?? 1
            }
            let total = cost(direction(run,from,i,before,now),!near)+cost(direction(run,i,to,now,after),near)+reach
            guard total < 3 else { continue }
            let score = min(3,turn*0.004)-total
            if score > best?.score ?? -.infinity { best = (score,i) }
        }
        return best?.index
    }

    /// Le règlement place le serveur près de la ligne centrale et le receveur à l'écart.
    /// Le joueur proche, toujours visible, suffit donc à confirmer ou à écarter le serveur.
    func confirmsServe(near server: Bool, at time: Double) -> Bool {
        let l = index(at:time-1), feet = players[l...].prefix { $0.time <= time+0.1 }
            .compactMap { $0.feet.first { $0.y > 6.7 } }
        guard feet.count >= 2 else { return false }
        func median(_ v: [Double]) -> Double { v.sorted()[v.count/2] }
        guard (7.5...9.3).contains(median(feet.map(\.y))) else { return false }
        let offset = abs(median(feet.map(\.x))-3.05)
        return server ? offset < 0.55 : offset > 0.65
    }
}
