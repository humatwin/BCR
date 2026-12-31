import Foundation
import simd

/// Caméra posée près du sol, derrière le terrain. Le regard est à hauteur des frappes :
/// ni la hauteur du volant ni les pieds ne disent qui frappe, et le joueur éloigné est
/// souvent caché. L'échange est donc résolu en entier, à partir de vols plausibles.
/// Sur une caméra haute, en simple, le même calcul des vols complète le réseau des frappes (`rally`).
struct LowCamera {
    /// En dessous, le terrain est trop écrasé pour mesurer une profondeur.
    static let height = 3.0
    /// Étirement vertical maximal par rapport à l'image. De 1,30 à 1,52 sur les bons cadrages.
    static let stretch = 1.6
    /// Saut maximal entre deux images. Un smash du joueur proche passe tout près de l'objectif.
    static let speed = 9000.0
    /// Équilibre entre coups oubliés et coups en trop (`rally`). Plus haut : moins d'oublis, plus d'ajouts.
    private static let boldness = 2.0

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

    private func nodes(_ run: [ShuttleDot], end: Int, rested: Bool, turn least: Double = 155, exit: Double = 75) -> [Node] {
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
            guard turn > least || launch, simd_length(w) > exit || hiddenLaunch, t < run[end].time-0.15 else { continue }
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

    /// Place habituelle d'un joueur dont on ne voit pas la frappe.
    func foot(near: Bool) -> FloorPoint { FloorPoint(3.05,near ? Self.nearDepth : Self.farDepth) }

    /// Description d'une cassure pour le réseau. Les vitesses latérales sont retournées dans le
    /// sens de la cassure : une frappe vers la gauche et son reflet donnent la même entrée.
    private func features(_ run: [ShuttleDot], end: Int, _ nodes: [Node], _ j: Int) -> [Double] {
        let n = nodes[j], i = n.index, dot = run[i], t = dot.time
        func squash(_ v: Double) -> Double { (v < 0 ? -1 : 1)*log(1+abs(v)/60) }
        var f = [n.launch ? 1 : 0,Double(dot.confidence),dot.image.y]
        for window in [0.06,0.09,0.2,0.4] {
            var a = i, b = i
            while a > 0 && t-run[a].time < window { a -= 1 }
            while b < end && run[b].time-t < window { b += 1 }
            let before = t-run[a].time, after = run[b].time-t
            let v = before > 0 ? (dot.image-run[a].image)*scale/before : .zero
            let w = after > 0 ? (run[b].image-dot.image)*scale/after : .zero
            let flip = w.x-v.x < 0 ? -1.0 : 1, sv = simd_length(v), sw = simd_length(w)
            f += [squash(v.x)*flip,squash(v.y),squash(w.x)*flip,squash(w.y),log(1+simd_length(w-v)/60),
                  simd_dot(v,w)/(sv*sw+100),log((sw+60)/(sv+60)),min(before,1),min(after,1)]
        }
        for (foot,depth) in [(n.sides.near,Self.nearDepth),(n.sides.far,Self.farDepth)] {
            let y = foot?.y ?? depth, s = camera.section(dot.image,depth:y)
            let x = s.map { abs($0.x-(foot?.x ?? 3.05)) } ?? 9, h = s?.height ?? 9
            f += [foot == nil ? 0 : 1,min(x,4),min(max(h,-2),6),max(0,x-1.3),max(0,-h),max(0,min(h,8)-3),abs(y-6.7)]
        }
        // Une cassure isolée est plus sûre que la voisine d'une cassure plus nette.
        let rival = nodes.indices.filter { $0 != j && abs(run[nodes[$0].index].time-t) < 0.35 }.map { nodes[$0].turn }.max() ?? 0
        f += [j > 0 ? min(2,t-run[nodes[j-1].index].time) : 2,
              j+1 < nodes.count ? min(2,run[nodes[j+1].index].time-t) : 2,log((n.turn+60)/(rival+60))]
        return f
    }

    /// Vol entre deux frappes, mesuré en mètres entre les deux joueurs : hauteurs à 0, 10, 25, 50, 75
    /// et 100 % du temps, sommet, montées et vitesses au départ et à l'arrivée, écart latéral, trous.
    func shape(_ run: [ShuttleDot], from a: Int, to b: Int, _ p: FloorPoint, _ q: FloorPoint) -> [Double] {
        guard b > a else { return Array(repeating:0,count:17) }
        let begin = run[a].time, total = max(0.01,run[b].time-begin)
        func cap(_ v: Double, _ low: Double, _ high: Double) -> Double { max(low,min(high,v)) }
        func at(_ i: Int) -> (x: Double, height: Double) {
            let u = (run[i].time-begin)/total, along = (1-exp(-1.2*u))/(1-exp(-1.2))
            return camera.section(run[i].image,depth:p.y+(q.y-p.y)*along) ?? (3.05,1.5)
        }
        func closest(_ t: Double) -> Int { (a...b).min { abs(run[$0].time-t) < abs(run[$1].time-t) } ?? a }
        func speed(_ i: Int, _ j: Int, depth: Double) -> Double {
            guard let u = camera.section(run[i].image,depth:depth), let v = camera.section(run[j].image,depth:depth) else { return 0 }
            return cap(simd_length(FloorPoint(u.x-v.x,u.height-v.height))/max(0.03,abs(run[i].time-run[j].time)),0,80)
        }
        var f = [0,0.1,0.25,0.5,0.75,1].map { cap(at(closest(begin+$0*total)).height,-2,9) }
        f.append(cap((a...b).map { at($0).height }.max() ?? 0,-2,10))
        let first = at(a), last = at(b)
        for window in [0.1,0.2] {
            let i = closest(begin+window), j = closest(begin+total-window)
            f += [cap((at(i).height-first.height)/max(0.03,run[i].time-begin),-40,40),
                  cap((last.height-at(j).height)/max(0.03,run[b].time-run[j].time),-40,40),
                  speed(a,i,depth:p.y),speed(j,b,depth:q.y)]
        }
        f += [abs(cap(last.x-first.x,-7,7)),Double((a..<b).filter { run[$0+1].time-run[$0].time > 0.11 }.count)]
        return f
    }

    /// Caméra haute : meilleure suite de frappes de l'échange. Le réseau note chaque cassure,
    /// les vols entre deux frappes départagent les joueurs. Avec un service reconnu, l'échange
    /// part de lui (`server`). Un coup perdu reste possible : il n'inverse pas les suivants.
    func rally(_ run: [ShuttleDot], end: Int, rested: Bool, server: Bool?, net: StrokeClassifier) -> [Hit] {
        guard end > 1 else { return [] }
        var nodes = nodes(run,end:end,rested:rested,turn:70,exit:40)
        if server != nil {
            nodes.removeAll { run[$0.index].time-run[0].time < 0.28 }
            let now = Sides(near:player(at:run[0].time,near:true),far:player(at:run[0].time,near:false))
            nodes.insert(Node(index:0,turn:0,launch:true,sides:now,reach:[0,0]),at:0)
        }
        var score = [[Double]](), from = [[(node: Int, side: Int)]]()
        for j in nodes.indices {
            let t = run[nodes[j].index].time, open = server == nil || j == 0 ? 0 : -60.0
            var gain = [0.0,0.0], best = [open,open], back = [(node:-1,side:0),(node:-1,side:0)]
            if j == 0, let server { gain[server ? 1 : 0] = -40 }
            else {
                let odds = net.contact(features(run,end:end,nodes,j))
                gain = [odds.near+Self.boldness,odds.far+Self.boldness]
            }
            for i in nodes.indices.prefix(j).reversed() {
                let dt = t-run[nodes[i].index].time
                if dt < 0.28 { continue }
                if dt > 6 { break }
                let flight = dt <= 2.8 ? direction(run,nodes[i].index,nodes[j].index,nodes[i].sides,nodes[j].sides) : nil
                for side in 0...1 {
                    for prior in 0...1 {
                        let cost = side == prior ? (dt < 1 ? 5 : 2.5)
                            : flight.map { 0.5*Self.cost($0,near:prior == 0)+0.3*min(4,$0.misfit) } ?? 1
                        if score[i][prior]-cost > best[side] { best[side] = score[i][prior]-cost; back[side] = (i,prior) }
                    }
                }
            }
            score.append([best[0]+gain[0],best[1]+gain[1]])
            from.append(back)
        }
        var node = -1, side = 0, top = server == nil ? 0 : -Double.infinity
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
