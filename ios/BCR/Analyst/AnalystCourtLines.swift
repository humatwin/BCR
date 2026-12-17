import CoreGraphics
import Foundation

/// Suggestion pour un terrain entier, vu de derrière. Cherche deux lignes de fond
/// et vérifie les lignes latérales du simple et du double dans la perspective du terrain.
enum AnalystCourtLines {
    private struct Baseline {
        let left: FloorPoint
        let right: FloorPoint
        let support: Int
        var width: Double { right.x-left.x }
    }

    static func detect(_ image: CGImage) -> [FloorPoint]? {
        let w = 720, h = 406
        guard image.width > 0, image.height > 0,
              let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
                                  space:CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue),
              let buffer = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        var mask = [Bool](repeating:false,count:w*h)
        for i in mask.indices {
            let r = Int(buffer[4*i]), g = Int(buffer[4*i+1]), b = Int(buffer[4*i+2])
            let low = min(r,g,b)
            mask[i] = low > 110 && max(r,g,b) > 180 && max(r,g,b)-low < 115
        }
        func line(_ y: Int, _ slope: Int) -> Baseline? {
            func row(_ x: Int) -> Int { y + (x-w/2)*slope/360 }
            var xs = [Int]()
            var start = -1, last = -1, count = 0
            var best: Baseline?
            func record() {
                guard count > 116, count > (best?.support ?? 0), start < w/2, last > w/2,
                      Double(count) > 0.68*Double(last-start) else { return }
                var a = 0, b = xs.count-1
                while a < b-9 && xs[a+7]-xs[a] > 10 { a += 1 }
                while b > a+9 && xs[b]-xs[b-7] > 10 { b -= 1 }
                let l = xs[a], r = xs[b]
                guard r-l > 116 else { return }
                best = Baseline(left:FloorPoint(Double(l),Double(row(l))),
                                right:FloorPoint(Double(r),Double(row(r))),support:b-a)
            }
            for x in 1..<(w-1) {
                let j = row(x)
                guard j > 0 && j < h-1 else { continue }
                let k = j*w+x
                if mask[k] || mask[k-w] || mask[k+w] {
                    if x-last > 28 || start == -1 { record(); start = x; count = 0; xs.removeAll(keepingCapacity:true) }
                    xs.append(x)
                    count += 1
                    last = x
                }
            }
            record()
            return best
        }
        var lines = [Baseline]()
        for y in 28..<(h-3) {
            var best: Baseline?
            for m in [0,-2,2,-4,4,-7,7,-10,10,-14,14] {
                if let l = line(y,m), l.support > best?.support ?? 0 { best = l }
            }
            if let best { lines.append(best) }
        }
        var highest = 0.0, corners: [FloorPoint]?
        for a in lines where a.left.y < 0.60*Double(h) {
            for b in lines where b.left.y > 0.56*Double(h) && b.left.y-a.left.y > 0.23*Double(h) {
                guard b.width > a.width*1.08, b.width < a.width*3,
                      b.left.x < a.left.x+10, b.right.x > a.right.x-10 else { continue }
                var total = 0, weakest = 51
                for x in [0.0,0.46/6.1,1-0.46/6.1,1.0] {
                    let start = a.left+(a.right-a.left)*x, end = b.left+(b.right-b.left)*x
                    var hits = 0
                    for j in 1...50 {
                        let p = start + (end-start)*(Double(j)/51)
                        let k = Int(p.y.rounded())*w+Int(p.x.rounded())
                        if k > 2 && k < mask.count-2 && (mask[k] || mask[k-1] || mask[k+1] || mask[k-2] || mask[k+2]) {
                            hits += 1
                        }
                    }
                    weakest = min(weakest,hits)
                    total += hits
                }
                // Les lignes de service du double peuvent aussi traverser le terrain entier.
                // Favoriser les lignes les plus éloignées, puis examiner la continuité.
                let value = Double(total)+0.40*(b.left.y-a.left.y)+0.10*Double(a.support+b.support)
                if weakest >= 21, total >= 132, value > highest {
                    highest = value
                    corners = [a.left,a.right,b.right,b.left].map { $0/FloorPoint(Double(w),Double(h)) }
                }
            }
        }
        guard let corners, CourtMap(corners) != nil else { return nil }
        return corners
    }
}
