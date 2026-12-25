import CoreGraphics
import CoreImage
import Foundation
import simd

/// Recale chaque image sur celle où le terrain a été repéré. Alignement direct
/// (Lucas-Kanade inverse, Baker et Matthews 2004) sur des points contrastés, avec
/// poids robustes : les joueurs et le volant sont écartés comme valeurs aberrantes.
/// Une caméra fixe garde la matrice identité et la lecture d'origine.
final class CameraMotion {
    private struct Level {
        let width: Int, height: Int
        let points: [SIMD2<Double>]     // pixels du niveau
        let values: [Double]
        let steepest: [[Double]]        // 8 dérivées par point
    }
    private struct Plane { let width: Int, height: Int; var data: [Float] }

    private let context: CIContext
    private var levels: [Level] = []
    private let width = 384
    private var height = 216
    /// Référence -> image courante, pixels du niveau le plus fin.
    private var warp = matrix_identity_double3x3
    private(set) var quality = 1.0
    /// Image courante -> référence, coordonnées normalisées depuis le haut gauche.
    private(set) var correction = matrix_identity_double3x3
    private(set) var moved = false
    private(set) var lost = false
    private var steady = 0
    private var held = matrix_identity_double3x3
    private var count = 0
    /// Accord habituel de cette vidéo, moyenne glissante.
    private var usual = 1.0

    init(context: CIContext) { self.context = context }

    func start(_ image: CIImage) {
        height = max(64,Int((Double(width)*Double(image.extent.height/image.extent.width)).rounded()))
        let fine = plane(image)
        levels = pyramid(fine).map(Self.level)
        rewind()
    }

    /// Renonce au recalage : toutes les images sont lues telles quelles.
    func stop() {
        levels = []
        rewind()
    }

    /// Repart de l'image de réglage, par exemple avant de relire la vidéo depuis le début.
    func rewind() {
        warp = matrix_identity_double3x3
        held = warp
        correction = warp
        quality = 1
        moved = false
        lost = false
        steady = 0
        count = 0
        usual = 1
    }

    /// Faux si l'image ne montre pas la même scène (coupure, passage devant l'objectif).
    @discardableResult
    func update(_ image: CIImage) -> Bool {
        guard !levels.isEmpty else { return true }
        // Caméra immobile depuis une seconde : un contrôle toutes les huit images suffit.
        count += 1
        if steady >= 32 && !lost && !count.isMultiple(of:8) { return true }
        let planes = pyramid(plane(image))
        var (candidate,score) = align(planes,from:warp,first:lost ? 0 : 1)
        // Une vidéo peu contrastée a toujours un accord modeste : seule une chute signale un saut.
        if score < min(0.55,0.75*usual) {
            for start in coarse(planes[0]) {
                let (w,s) = align(planes,from:start,first:0)
                if s > score { candidate = w; score = s }
                if score > 0.7 { break }
            }
        }
        // Après un saut, continuer tant que l'accord avec l'image de réglage progresse.
        for _ in 0..<4 where score >= 0.30 && score < 0.95 && score < 0.97*usual {
            let (w,s) = align(planes,from:candidate,first:1)
            guard s > score+0.005 else { break }
            candidate = w; score = s
        }
        quality = score
        // Mesuré : autre scène au plus 0,20, même plan de club compressé au moins 0,37.
        lost = score < 0.30
        guard !lost else { return false }
        usual += 0.1*(score-usual)
        // Un grand joueur qui traverse un plan fixe ne doit pas simuler un
        // mouvement : la position déjà retenue l'emporte à qualité égale.
        let level = levels[levels.count-1], fine = planes[planes.count-1]
        let best = spread(level,fine,candidate)
        if spread(level,fine,matrix_identity_double3x3) <= best*1.25+0.5 { candidate = matrix_identity_double3x3 }
        else if spread(level,fine,held) <= best*1.25+0.5 { candidate = held }
        held = candidate
        warp = candidate
        let n = simd_double3x3(diagonal:SIMD3(Double(width),Double(height),1))
        let next = n.inverse*warp.inverse*n
        // Sous un demi-pixel en 1280, garder la correction en place.
        if shift(next,correction) > 0.0006 { correction = next/next[2][2]; steady = 0 } else { steady += 1 }
        moved = shift(correction,matrix_identity_double3x3) > 0.0016
        if !moved { correction = matrix_identity_double3x3 }
        return true
    }

    private func shift(_ a: simd_double3x3, _ b: simd_double3x3) -> Double {
        [SIMD3(0.2,0.3,1),SIMD3(0.8,0.3,1),SIMD3(0.85,0.95,1),SIMD3(0.15,0.95,1)].map { p in
            let u = a*p, v = b*p
            return simd_length(SIMD2(u.x,u.y)/u.z-SIMD2(v.x,v.y)/v.z)
        }.max() ?? 0
    }

    private func plane(_ image: CIImage) -> Plane {
        var bytes = [UInt8](repeating:0,count:width*height)
        let e = image.extent
        let small = image.transformed(by:.init(translationX:-e.minX,y:-e.minY))
            .transformed(by:.init(scaleX:CGFloat(width)/e.width,y:CGFloat(height)/e.height),highQualityDownsample:true)
        bytes.withUnsafeMutableBytes {
            context.render(small,toBitmap:$0.baseAddress!,rowBytes:width,bounds:CGRect(x:0,y:0,width:width,height:height),
                           format:.R8,colorSpace:nil)
        }
        return Self.contrast(Plane(width:width,height:height,data:bytes.map(Float.init)))
    }

    /// Retirer la moyenne locale : l'exposition automatique ne compte plus.
    private static func contrast(_ p: Plane) -> Plane {
        let w = p.width, h = p.height, r = 12
        var sum = [Double](repeating:0,count:(w+1)*(h+1))
        for y in 0..<h {
            var row = 0.0
            for x in 0..<w { row += Double(p.data[y*w+x]); sum[(y+1)*(w+1)+x+1] = sum[y*(w+1)+x+1]+row }
        }
        var out = p
        for y in 0..<h {
            let a = max(0,y-r), b = min(h,y+r+1)
            for x in 0..<w {
                let c = max(0,x-r), d = min(w,x+r+1)
                let mean = (sum[b*(w+1)+d]-sum[a*(w+1)+d]-sum[b*(w+1)+c]+sum[a*(w+1)+c])/Double((b-a)*(d-c))
                out.data[y*w+x] = max(-60,min(60,p.data[y*w+x]-Float(mean)))
            }
        }
        return out
    }

    private func pyramid(_ p: Plane) -> [Plane] {
        var out = [p]
        for _ in 0..<2 {
            let s = out[0], w = s.width/2, h = s.height/2
            var d = [Float](repeating:0,count:w*h)
            for y in 0..<h { for x in 0..<w {
                let i = 2*y*s.width+2*x
                d[y*w+x] = (s.data[i]+s.data[i+1]+s.data[i+s.width]+s.data[i+s.width+1])/4
            } }
            out.insert(Plane(width:w,height:h,data:d),at:0)
        }
        return out
    }

    private static func level(_ p: Plane) -> Level {
        let w = p.width, h = p.height
        // Au plus un point par petite case, pour couvrir toute l'image.
        let cell = max(2,w/96)
        var points = [SIMD2<Double>](), values = [Double](), steepest = [[Double]]()
        for cy in stride(from:2,to:h-2-cell,by:cell) {
            for cx in stride(from:2,to:w-2-cell,by:cell) {
                var best: Float = 0, at = (0,0)
                for y in cy..<(cy+cell) { for x in cx..<(cx+cell) {
                    let gx = p.data[y*w+x+1]-p.data[y*w+x-1], gy = p.data[(y+1)*w+x]-p.data[(y-1)*w+x]
                    let g = gx*gx+gy*gy
                    if g > best { best = g; at = (x,y) }
                } }
                guard best > 64 else { continue }
                let (x,y) = at
                let gx = Double(p.data[y*w+x+1]-p.data[y*w+x-1])*Double(w)/2, gy = Double(p.data[(y+1)*w+x]-p.data[(y-1)*w+x])*Double(w)/2
                let u = (Double(x)-Double(w)/2)/Double(w), v = (Double(y)-Double(h)/2)/Double(w)
                points.append(SIMD2(Double(x),Double(y)))
                values.append(Double(p.data[y*w+x]))
                let k = -(gx*u+gy*v)
                steepest.append([gx*u,gx*v,gx,gy*u,gy*v,gy,k*u,k*v])
            }
        }
        return Level(width:w,height:h,points:points,values:values,steepest:steepest)
    }

    private func align(_ planes: [Plane], from start: simd_double3x3, first: Int) -> (simd_double3x3,Double) {
        var current = start, score = 0.0
        for l in first..<levels.count {
            let level = levels[l], plane = planes[l], w = level.width, h = level.height
            guard level.points.count >= 60 else { continue }
            let f = Double(w)/Double(width)
            let toLevel = simd_double3x3(diagonal:SIMD3(f,f,1))
            var m = toLevel*current*toLevel.inverse
            let center = simd_double3x3(rows:[SIMD3(Double(w),0,Double(w)/2),SIMD3(0,Double(w),Double(h)/2),SIMD3(0,0,1)])
            let uncenter = center.inverse
            var residual = [Double](repeating:0,count:level.points.count), inside = [Bool](repeating:false,count:level.points.count)
            var sigma = 20.0
            for round in 0..<(l == levels.count-1 ? 8 : 14) {
                for i in level.points.indices {
                    let q = m*SIMD3(level.points[i],1)
                    let x = q.x/q.z, y = q.y/q.z
                    inside[i] = q.z > 0.1 && x >= 1 && y >= 1 && x < Double(w-2) && y < Double(h-2)
                    guard inside[i] else { continue }
                    let ix = Int(x), iy = Int(y), a = x-Double(ix), b = y-Double(iy), j = iy*w+ix
                    let top = Double(plane.data[j])*(1-a)+Double(plane.data[j+1])*a
                    let low = Double(plane.data[j+w])*(1-a)+Double(plane.data[j+w+1])*a
                    residual[i] = top*(1-b)+low*b-level.values[i]
                }
                if round < 6 {
                    var sizes = residual.indices.filter { inside[$0] }.map { abs(residual[$0]) }
                    guard sizes.count >= 40 else { return (start,0) }
                    sizes.sort()
                    sigma = max(3,1.48*sizes[sizes.count/2])
                }
                var hessian = [Double](repeating:0,count:64), b = [Double](repeating:0,count:8)
                for i in level.points.indices where inside[i] {
                    let r = residual[i]/(3*sigma)
                    guard abs(r) < 1 else { continue }
                    let weight = (1-r*r)*(1-r*r), s = level.steepest[i]
                    s.withUnsafeBufferPointer { s in
                        for c in 0..<8 {
                            let v = weight*s[c]
                            b[c] += v*residual[i]
                            for d in c..<8 { hessian[c*8+d] += v*s[d] }
                        }
                    }
                }
                for c in 0..<8 { for d in 0..<c { hessian[c*8+d] = hessian[d*8+c] }; hessian[c*9] *= 1.0005; hessian[c*9] += 1e-6 }
                guard let p = Self.solve(hessian,b) else { return (start,0) }
                let delta = simd_double3x3(rows:[SIMD3(1+p[0],p[1],p[2]),SIMD3(p[3],1+p[4],p[5]),SIMD3(p[6],p[7],1)])
                m = m*(center*delta.inverse*uncenter)
                m = m/m[2][2]
                guard m[0][0].isFinite, m[1][1].isFinite else { return (start,0) }
                if p.map(abs).max()!*Double(w) < 0.02 { break }
            }
            current = toLevel.inverse*m*toLevel
            // Corrélation des points contrastés, sans les plus grands écarts.
            var ab = 0.0, aa = 0.0, bb = 0.0, count = 0
            for i in level.points.indices where inside[i] {
                let t = level.values[i], v = residual[i]+t
                ab += t*v; aa += t*t; bb += v*v; count += 1
            }
            score = count*5 < level.points.count*2 ? 0 : ab/max(1,sqrt(aa*bb))
        }
        // Mouvement plausible d'un même cadrage.
        let c = SIMD3(Double(width)/2,Double(height)/2,1), q = current*c
        let scale = abs(current[0][0]*current[1][1]-current[0][1]*current[1][0])
        if simd_length(SIMD2(q.x,q.y)/q.z-SIMD2(c.x,c.y)) > 0.45*Double(width) || !(0.5...2).contains(scale) { return (start,0) }
        return (current,score)
    }

    /// Écart médian des points contrastés, insensible aux joueurs.
    private func spread(_ level: Level, _ plane: Plane, _ m: simd_double3x3) -> Double {
        let w = level.width, h = level.height
        var sizes = [Double]()
        sizes.reserveCapacity(level.points.count)
        for i in level.points.indices {
            let q = m*SIMD3(level.points[i],1), x = q.x/q.z, y = q.y/q.z
            guard q.z > 0.1, x >= 1, y >= 1, x < Double(w-2), y < Double(h-2) else { continue }
            let ix = Int(x), iy = Int(y), a = x-Double(ix), b = y-Double(iy), j = iy*w+ix
            let top = Double(plane.data[j])*(1-a)+Double(plane.data[j+1])*a
            let low = Double(plane.data[j+w])*(1-a)+Double(plane.data[j+w+1])*a
            sizes.append(abs(top*(1-b)+low*b-level.values[i]))
        }
        guard sizes.count*5 >= level.points.count*2 else { return .infinity }
        sizes.sort()
        return sizes[sizes.count/2]
    }

    /// Grand déplacement soudain : meilleures translations et rotations sur la plus petite image.
    private func coarse(_ plane: Plane) -> [simd_double3x3] {
        let level = levels[0], w = level.width, h = level.height
        guard !level.points.isEmpty else { return [] }
        let step = max(1,level.points.count/500)
        let picks = Swift.stride(from:0,to:level.points.count,by:step).map { $0 }
        var found = [(Double,simd_double3x3)]()
        let f = Double(width)/Double(w)
        let up = simd_double3x3(diagonal:SIMD3(f,f,1))
        for angle in [0.0,-3,3,-6,6] {
            let c = cos(angle * .pi/180), s = sin(angle * .pi/180), cx = Double(w)/2, cy = Double(h)/2
            var best = -1.0, at = matrix_identity_double3x3
            for ty in Swift.stride(from:-h/4,through:h/4,by:2) { for tx in Swift.stride(from:-w/4,through:w/4,by:2) {
                var ab = 0.0, aa = 1.0, bb = 1.0, n = 0
                for i in picks {
                    let p = level.points[i]
                    let x = Int(c*(p.x-cx)-s*(p.y-cy)+cx+0.5)+tx, y = Int(s*(p.x-cx)+c*(p.y-cy)+cy+0.5)+ty
                    guard x >= 0, y >= 0, x < w, y < h else { continue }
                    let v = Double(plane.data[y*w+x]), t = level.values[i]
                    ab += v*t; aa += t*t; bb += v*v; n += 1
                }
                let score = n*2 < picks.count ? 0 : ab/sqrt(aa*bb)
                if score > best {
                    best = score
                    at = simd_double3x3(rows:[SIMD3(c,-s,cx-c*cx+s*cy+Double(tx)),SIMD3(s,c,cy-s*cx-c*cy+Double(ty)),SIMD3(0,0,1)])
                }
            } }
            found.append((best,up*at*up.inverse))
        }
        return found.sorted { $0.0 > $1.0 }.prefix(3).map(\.1)
    }

    private static func solve(_ matrix: [Double], _ right: [Double]) -> [Double]? {
        var a = matrix, b = right
        let n = 8
        for k in 0..<n {
            let pivot = (k..<n).max { abs(a[$0*n+k]) < abs(a[$1*n+k]) }!
            guard abs(a[pivot*n+k]) > 1e-12 else { return nil }
            if pivot != k { for j in 0..<n { a.swapAt(k*n+j,pivot*n+j) }; b.swapAt(k,pivot) }
            for i in (k+1)..<n {
                let f = a[i*n+k]/a[k*n+k]
                if f == 0 { continue }
                for j in k..<n { a[i*n+j] -= f*a[k*n+j] }
                b[i] -= f*b[k]
            }
        }
        for k in (0..<n).reversed() {
            for j in (k+1)..<max(n,k+1) { b[k] -= a[k*n+j]*b[j] }
            b[k] /= a[k*n+k]
        }
        return b
    }
}

private func / (m: simd_double3x3, s: Double) -> simd_double3x3 { m*(1/s) }
