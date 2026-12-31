import Foundation
import simd

typealias FloorPoint = SIMD2<Double>

/// Adaptation de Badminton-Tracker (court.py, insights.py). Coordonnées de l'image
/// normalisées depuis le haut gauche. Coins extérieurs du double, sens horaire.
struct CourtMap: Sendable {
    let inverse: simd_double3x3
    static let initial = [FloorPoint(0.35,0.35), FloorPoint(0.65,0.35),
                          FloorPoint(0.8,0.9), FloorPoint(0.2,0.9)]

    /// Un coin coupé par le bord de l'image se place dans la marge autour d'elle.
    static let reach = -0.5...1.5

    init?(_ p: [FloorPoint]) {
        guard p.count == 4, p.allSatisfy({ Self.reach.contains($0.x) && Self.reach.contains($0.y) }),
              p[1].x - p[0].x > 0.06, p[2].x - p[3].x > 0.09,
              p[3].y - p[0].y > 0.1, p[2].y - p[1].y > 0.1 else { return nil }
        for i in p.indices {
            let a = p[(i+1)%4] - p[i], b = p[(i+2)%4] - p[(i+1)%4]
            guard a.x*b.y - a.y*b.x > 0.008 else { return nil }
        }
        // Transformation projective du carré unité vers le quadrilatère, puis inversion.
        let u = p[1] - p[2], v = p[3] - p[2]
        let d = simd_double2x2(columns: (u, v)).inverse * (p[0] - p[1] + p[2] - p[3])
        let m = simd_double3x3(columns: (
            SIMD3(p[1] * (1 + d.x) - p[0], d.x),
            SIMD3(p[3] * (1 + d.y) - p[0], d.y), SIMD3(p[0], 1)))
        guard abs(m.determinant) > 0.0001 else { return nil }
        inverse = m.inverse
    }

    func floor(_ p: FloorPoint) -> FloorPoint? {
        let h = inverse * SIMD3(p, 1)
        guard h.z > 0.00001 else { return nil }
        let point = FloorPoint(h.x * 6.1, h.y * 13.4) / h.z
        guard (-0.5...6.6).contains(point.x), (-0.5...13.9).contains(point.y) else { return nil }
        return point
    }

    /// Axe horizontal du joueur face au filet. Profondeur comptée depuis le filet.
    static func half(_ p: FloorPoint, near: Bool) -> FloorPoint? {
        guard near ? p.y > 6.7 : p.y < 6.7 else { return nil }
        return FloorPoint(near ? p.x : 6.1 - p.x, abs(p.y - 6.7))
    }
}

/// Port Swift de OneEuroFilter (Jaan Tollander de Balsch). Réinitialisé après une perte de suivi.
private struct EuroFilter {
    var position: FloorPoint
    var velocity = FloorPoint.zero

    mutating func update(_ p: FloorPoint, dt: Double) -> FloorPoint {
        func alpha(_ cutoff: Double) -> Double {
            let r = 2 * Double.pi * dt * cutoff
            return r / (1 + r)
        }
        velocity += alpha(1) * ((p - position) / dt - velocity)
        position += alpha(0.8 + 0.4 * simd_length(velocity)) * (p - position)
        return position
    }
}

/// Spécialisation 1D de SwiftKMeansPlusPlus (Dale Price), k = 2.
/// Tirage pondéré à graine fixe pour reproduire la même analyse. Pas de groupe vide.
enum PaceGroups {
    static func threshold(_ speeds: [Double]) -> Double? {
        guard speeds.count >= 8 else { return nil }
        var low = speeds[speeds.count / 2]
        let weights = speeds.map { ($0-low)*($0-low) }
        let sum = weights.reduce(0,+)
        guard sum > 0.0001 else { return nil }
        var target = sum * 0.61803398875
        guard let index = weights.firstIndex(where: { target -= $0; return target < 0 }) else { return nil }
        var high = speeds[index]
        if low > high { swap(&low, &high) }
        for _ in 0..<32 {
            var a = 0.0, b = 0.0, n = 0
            for value in speeds {
                if value <= (low + high) / 2 { a += value; n += 1 } else { b += value }
            }
            guard n > 0, n < speeds.count else { return nil }
            let x = a / Double(n), y = b / Double(speeds.count - n)
            let shift = abs(x-low) + abs(y-high)
            low = x
            high = y
            if shift < 0.001 { break }
        }
        return high - low >= 0.6 && high >= 1.2 ? (low + high) / 2 : nil
    }
}

struct Movement: Codable, Sendable {
    var seconds = 0.0
    var distance = 0.0
    var lateral = 0.0
    var depth = 0.0
    var zones = Array(repeating: 0.0, count: 9)
    var peak = 0.0
    var peakTime = 0.0
    var fastShare: Double?
    var fastRuns = 0
    var recoveries: [Double] = []
    var widestTime = 0.0
    var reach = 0.0
    var netVisits = 0
    var rearVisits = 0
    var parallel = 0.0
    var spacing = 0.0
    var firstDistance = 0.0
    var firstTime = 0.0
    var speed: Double { distance / max(seconds, 0.001) }
    var medianReturn: Double? {
        guard !recoveries.isEmpty else { return nil }
        let values = recoveries.sorted()
        return (values[values.count/2] + values[(values.count-1)/2]) / 2
    }
    func reliable(_ duration: Double) -> Bool {
        distance >= 0.65 && seconds >= min(5, duration * 0.6) && seconds >= max(1.5, duration * 0.25)
    }
}

struct AnalystReport: Codable, Sendable, Identifiable {
    let id: UUID
    let date: Date
    let duration: Double
    let doubles: Bool
    let mine: Movement
    let opponent: Movement?
    var rallies: [RallyTag] = []
    var usedBoxes: Bool?
    var shuttle: ShuttleReview?
}

struct MovementTracker {
    let doubles: Bool
    let duration: Double
    private var last: [FloorPoint] = []
    private var filters: [EuroFilter] = []
    private var time = -1.0
    private var excursion: Double?
    private var band: Int?
    private var segments: [(start: Double, dt: Double, speed: Double)] = []
    private var stats = Movement()

    init(doubles: Bool, duration: Double) {
        self.doubles = doubles
        self.duration = duration
    }

    mutating func reset() {
        time = -1
        last = []
        excursion = nil
        band = nil
    }

    mutating func observe(_ points: [FloorPoint], at t: Double) {
        guard points.count == (doubles ? 2 : 1) else { reset(); return }
        var p = points
        let dt = t - time
        if doubles && last.count == 2 {
            // Appariement de moindre déplacement. Aucune attribution individuelle en double.
            if distance(last[0], p[1]) + distance(last[1], p[0]) < distance(last[0], p[0]) + distance(last[1], p[1]) {
                p.swapAt(0,1)
            }
        }
        defer { last = p; time = t }
        guard time >= 0, dt > 0, dt <= 0.55,
              zip(p,last).allSatisfy({ distance($0,$1) <= dt * 12 }) else {
            reset()
            filters = p.map { EuroFilter(position: $0) }
            return
        }
        var metres = 0.0
        var current: [FloorPoint] = []
        for i in p.indices {
            let before = filters[i].position
            let now = filters[i].update(p[i], dt: dt)
            current.append(now)
            let delta = now - before
            if simd_length(delta) >= 0.08 {
                metres += simd_length(delta)
                stats.lateral += abs(delta.x)
                stats.depth += abs(delta.y)
            }
            let column = min(2,max(0,Int(now.x / 6.1 * 3)))
            let row = min(2,max(0,Int(now.y / 6.7 * 3)))
            stats.zones[row*3 + column] += dt / Double(p.count)
        }
        stats.seconds += dt
        stats.distance += metres
        segments.append((time, dt, metres / dt / Double(p.count)))
        if t <= duration / 2 {
            stats.firstDistance += metres
            stats.firstTime += dt
        }
        if doubles {
            let diff = current[0] - current[1]
            stats.spacing += simd_length(diff) * dt
            if abs(diff.x) >= abs(diff.y) { stats.parallel += dt }
        } else {
            let q = current[0]
            let radius = distance(q, FloorPoint(3.05, 3.35))
            if radius > stats.reach { stats.reach = radius; stats.widestTime = t }
            if radius >= 2 && excursion == nil { excursion = t }
            if radius <= 1, let away = excursion {
                stats.recoveries.append(t-away)
                excursion = nil
            }
            let next = q.y < 1.98 ? 0 : q.y >= 4.5 ? 2 : 1
            if next != band && band != nil {
                if next == 0 { stats.netVisits += 1 }
                if next == 2 { stats.rearVisits += 1 }
            }
            band = next
        }
    }

    func finish() -> Movement {
        var result = stats
        let threshold = PaceGroups.threshold(segments.map(\.speed))
        var fastTime = 0.0, run = 0.0, end = -1.0
        var window: [(start: Double, dt: Double, speed: Double)] = []
        for s in segments {
            if abs(s.start - end) > 0.001 { window.removeAll(); run = 0 }
            end = s.start + s.dt
            window.append(s)
            while window.count > 1, end - window[1].start >= 1 { window.removeFirst() }
            let span = end - window[0].start
            if span >= 0.95 {
                let speed = window.reduce(0) { $0 + $1.dt * $1.speed } / span
                if speed > result.peak { result.peak = speed; result.peakTime = window[0].start }
            }
            if let threshold, s.speed > threshold {
                if run < 0.5 && run+s.dt >= 0.5 { result.fastRuns += 1 }
                fastTime += s.dt
                run += s.dt
            } else { run = 0 }
        }
        if threshold != nil { result.fastShare = fastTime / result.seconds }
        return result
    }
}

struct RallyTag: Codable, Sendable, Identifiable {
    enum Shot: String, Codable, CaseIterable { case unknown, serve, smash, clear, drop, drive, net, lift, block }
    enum Ending: String, Codable, CaseIterable { case unknown, winner, forced, unforced, fault }
    var id = UUID()
    var start: Double
    var end: Double
    var served = true
    var won = true
    var shot: Shot = .unknown
    var ending: Ending = .unknown
    var shots: Int = 0

    func fits(_ existing: [RallyTag], duration: Double) -> Bool {
        start >= 0 && end > start && end <= duration && existing.allSatisfy { end <= $0.start || start >= $0.end }
    }
}

/// Modèle sténopé à pixels carrés et centre optique au milieu de l’image.
/// Les deux directions du terrain doivent donner la même échelle métrique.
/// La hauteur estimée n'est valable que dans le plan de profondeur demandé.
struct CourtCamera {
    private let ground: simd_double3x3
    private let vertical: SIMD3<Double>

    /// `tolerance` : écart admis entre les axes du terrain et un angle droit, dû aux coins placés à la main.
    init?(map: CourtMap, aspect: Double, tolerance: Double = 0.12) {
        guard aspect.isFinite, aspect > 0 else { return nil }
        let projection = map.inverse.inverse
        func centered(_ v: SIMD3<Double>) -> FloorPoint {
            FloorPoint((v.x - 0.5*v.z)*aspect, v.y - 0.5*v.z)
        }
        let x = projection.columns.0/6.1, y = projection.columns.1/13.4
        let denominator = y.z*y.z - x.z*x.z
        guard abs(denominator) > 1e-10 else { return nil }
        let f2 = (simd_length_squared(centered(x)) - simd_length_squared(centered(y)))/denominator
        guard (0.04...100).contains(f2) else { return nil }
        let f = sqrt(f2)
        let a = SIMD3(centered(x), x.z*f), b = SIMD3(centered(y), y.z*f)
        let length = simd_length(a)
        guard length > 0, abs(simd_dot(a,b)) < tolerance*length*length else { return nil }
        let up = simd_normalize(simd_cross(b,a))*length
        let z = up.z/f
        vertical = SIMD3(up.x/aspect+0.5*z, up.y+0.5*z, z)
        ground = simd_double3x3(columns:(x,y,projection.columns.2))
    }

    /// Hauteur de l'objectif au-dessus du sol, en mètres.
    var height: Double {
        let c = simd_double3x3(columns:(ground.columns.0,vertical,ground.columns.1)).inverse * ground.columns.2
        return -c.y
    }
    var isLow: Bool { (0.2..<LowCamera.height).contains(height) }

    /// Intersection du rayon de visée et du plan vertical à la profondeur y.
    func section(_ image: FloorPoint, depth: Double) -> (x: Double, height: Double)? {
        let plane = simd_double3x3(columns:(ground.columns.0,vertical,ground.columns.2+depth*ground.columns.1))
        guard abs(plane.determinant) > 1e-10 else { return nil }
        let h = plane.inverse * SIMD3(image,1)
        guard h.z > 0.00001 else { return nil }
        return (h.x/h.z,h.y/h.z)
    }
}
