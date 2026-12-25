import Accelerate
import AVFoundation
import CoreImage
import CoreML
import simd

struct ShuttleDot: Sendable {
    let time: Double
    let image: FloorPoint
    let confidence: Float
}

/// TrackNetV3 reçoit le fond médian et huit images RVB consécutives, par plans.
final class ShuttleDetector {
    private let model: MLModel
    private let input: MLMultiArray
    private let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull()])
    private let space = CGColorSpaceCreateDeviceRGB()
    private let pixels = 512 * 288
    private var rgba = [UInt8](repeating:0,count:512*288*4)
    private var times: [Double] = []
    /// Positions stabilisées, dans le repère de l'image de réglage : elles servent aux mesures.
    private(set) var dots: [ShuttleDot] = []
    /// Les mêmes positions dans chaque image d'origine : elles servent au tracé sur la vidéo.
    private(set) var screen: [ShuttleDot] = []
    private(set) var sampled = 0
    private let corners: [FloorPoint]
    private let motion: CameraMotion
    private var fixes: [simd_double3x3] = []
    private var backdrop: CIImage?
    /// Partie de l'image lue par le réseau, normalisée depuis le haut gauche. Peut dépasser l'image.
    private(set) var region = CGRect(x:0,y:0,width:1,height:1)
    /// Vrai tant que l'image courante n'a plus de repère commun avec l'image de réglage.
    var lost: Bool { motion.lost }

    init(corners: [FloorPoint]) throws {
        self.corners = corners
        motion = CameraMotion(context:context)
        guard let url = Bundle.main.url(forResource:"AnalystTrackNet",withExtension:"mlmodelc") else {
            throw AnalystError.unavailable
        }
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #endif
        model = try MLModel(contentsOf:url,configuration:config)
        input = try MLMultiArray(shape:[1,27,288,512],dataType:.float32)
    }

    /// Cadre 16:9 où le terrain occupe la même place que dans les vidéos d'entraînement du réseau.
    /// Une vidéo large ou verticale garde ainsi un volant de plusieurs pixels.
    static func region(_ corners: [FloorPoint], size: CGSize) -> CGRect {
        let whole = CGRect(x:0,y:0,width:1,height:1)
        let W = Double(size.width), H = Double(size.height)
        let xs = corners.map { $0.x*W }, ys = corners.map { $0.y*H }
        guard W > 0, H > 0, let left = xs.min(), let right = xs.max(),
              let top = ys.min(), let bottom = ys.max() else { return whole }
        let full = max(W,H*16/9)
        // Largeur du terrain, puis hauteur du terrain avec l'espace pour les volants hauts.
        var w = max((right-left)/0.60,(bottom-top)/0.60*16/9)
        // Une vue déjà serrée reste entière.
        if w > full*0.65, (1.6...1.95).contains(W/H) { return whole }
        w = min(w,full)
        let h = w*9/16
        let x = w <= W ? min(max(0,(left+right-w)/2),W-w) : (W-w)/2
        let y = h <= H ? min(max(0,bottom-0.93*h),H-h) : (H-h)/2
        return CGRect(x:x/W,y:y/H,width:w/W,height:h/H)
    }

    /// Position de l'image courante ramenée dans l'image de réglage.
    func settle(_ point: FloorPoint) -> FloorPoint { Self.move(point,motion.correction) }

    /// Position de l'image de réglage retrouvée dans l'image courante.
    func place(_ point: FloorPoint) -> FloorPoint { Self.move(point,motion.correction.inverse) }

    private static func move(_ point: FloorPoint, _ h: simd_double3x3) -> FloorPoint {
        let q = h * SIMD3(point,1)
        return FloorPoint(q.x,q.y)/q.z
    }

    /// `reference` : instant de l'image sur laquelle les coins ont été placés.
    func background(_ asset: AVAsset, duration: Double, reference: Double) async throws {
        let generator = AVAssetImageGenerator(asset:asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:960,height:960)
        generator.requestedTimeToleranceBefore = CMTime(seconds:0.1,preferredTimescale:600)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
        guard let first = try? await generator.image(at:CMTime(seconds:reference,preferredTimescale:600)).image else {
            throw AnalystError.unreadable
        }
        motion.start(CIImage(cgImage:first))
        region = Self.region(corners,size:CGSize(width:first.width,height:first.height))
        var pictures = [CIImage]()
        for i in 0..<9 {
            try Task.checkCancellation()
            let time = CMTime(seconds:duration * (Double(i)+0.5)/9,preferredTimescale:600)
            if let frame = try? await generator.image(at:time).image { pictures.append(CIImage(cgImage:frame)) }
        }
        guard !pictures.isEmpty else { throw AnalystError.unreadable }
        func read() -> [[UInt8]] {
            pictures.compactMap { picture in
                // Une vue différente (gros plan, ralenti) fausserait le fond.
                guard motion.update(picture) else { return nil }
                render(picture)
                return rgba
            }
        }
        var samples = read()
        if samples.count < min(3,pictures.count) {
            // Image de réglage inutilisable (main devant l'objectif, titre) : plan supposé fixe.
            motion.stop()
            samples = read()
        }
        motion.rewind()
        // Médiane exacte par canal, calculée une seule fois pour le plan fixe.
        var values = Array(repeating:UInt8(0),count:samples.count)
        for i in rgba.indices {
            for k in samples.indices { values[k] = samples[k][i] }
            values.sort()
            rgba[i] = values[values.count/2]
        }
        pack(0)
        backdrop = CIImage(bitmapData:Data(rgba),bytesPerRow:512*4,size:CGSize(width:512,height:288),
                           format:.RGBA8,colorSpace:nil)
    }

    private func render(_ image: CIImage) {
        let W = image.extent.width, H = image.extent.height
        let part = CGRect(x:region.minX*W,y:(1-region.maxY)*H,width:region.width*W,height:region.height*H)
        let target = CGRect(x:0,y:0,width:512,height:288)
        var scaled: CIImage
        if motion.moved {
            func corner(_ x: Double, _ y: Double) -> CIVector {
                let p = settle(FloorPoint(x,y))
                return CIVector(x:(p.x-region.minX)/region.width*512,
                                y:288-(p.y-region.minY)/region.height*288)
            }
            // Réduire en haute qualité d'abord : le recalage seul sauterait un volant de quelques pixels.
            let shrink = min(1,2*max(512/part.width,288/part.height))
            scaled = image.transformed(by:.init(scaleX:shrink,y:shrink))
                .applyingFilter("CIPerspectiveTransform",parameters:[
                    "inputTopLeft":corner(0,0),"inputTopRight":corner(1,0),
                    "inputBottomRight":corner(1,1),"inputBottomLeft":corner(0,1)])
        } else {
            scaled = image.transformed(by:.init(translationX:-part.minX,y:-part.minY))
                .transformed(by:.init(scaleX:512/part.width,y:288/part.height))
        }
        // Hors de l'image, le fond médian évite un faux mouvement au bord.
        if let backdrop, !scaled.extent.insetBy(dx:-1,dy:-1).contains(target) {
            scaled = scaled.composited(over:backdrop)
        }
        rgba.withUnsafeMutableBytes { buffer in
            context.render(scaled,toBitmap:buffer.baseAddress!,rowBytes:512*4,
                           bounds:target,format:.RGBA8,colorSpace:space)
        }
    }

    private func pack(_ slot: Int) {
        let base = input.dataPointer.assumingMemoryBound(to:Float.self) + slot * 3 * pixels
        rgba.withUnsafeBufferPointer { source in
            for c in 0..<3 {
                vDSP_vfltu8(source.baseAddress! + c,4,base + c*pixels,1,vDSP_Length(pixels))
            }
        }
        var scale: Float = 1/255
        vDSP_vsmul(base,1,&scale,base,1,vDSP_Length(pixels*3))
    }

    func observe(_ image: CIImage, at time: Double) throws {
        sampled += 1
        // Sans repère commun, aucune position ne serait fiable : l'image compte comme non lue.
        guard motion.update(image) else { return }
        render(image)
        fixes.append(motion.correction)
        times.append(time)
        pack(times.count)
        if times.count == 8 { try flush() }
    }

    func flush() throws {
        guard !times.isEmpty else { return }
        // Ne jamais compter les images de remplissage du dernier groupe.
        for i in times.count..<8 { pack(i+1) }
        let features = try MLDictionaryFeatureProvider(dictionary:["frames":input])
        let result = try model.prediction(from:features)
        guard let output = result.featureValue(for:"heatmaps")?.multiArrayValue,
              output.dataType == .float32, output.shape == [1,8,288,512],
              output.strides[3] == 1, output.strides[2] == 512 else { throw AnalystError.unavailable }
        let base = output.dataPointer.assumingMemoryBound(to:Float.self)
        for (i,t) in times.enumerated() {
            let plane = base + i * output.strides[1].intValue
            var peak: Float = 0, index: vDSP_Length = 0
            vDSP_maxvi(plane,1,&peak,&index,vDSP_Length(pixels))
            guard peak.isFinite, peak >= 0.40 else { continue }
            let u = Int(index) % 512, v = Int(index) / 512
            var center = FloorPoint.zero, count = 0.0
            for y in max(0,v-5)...min(287,v+5) {
                for x in max(0,u-5)...min(511,u+5) where plane[y*512+x] > max(0.35,peak*0.55) {
                    center += FloorPoint(Double(x)+0.5,Double(y)+0.5)
                    count += 1
                }
            }
            if count > 0 {
                let p = FloorPoint(region.minX,region.minY)
                    + center/count/FloorPoint(512,288)*FloorPoint(region.width,region.height)
                dots.append(ShuttleDot(time:t,image:p,confidence:peak))
                screen.append(ShuttleDot(time:t,image:Self.move(p,fixes[i].inverse),confidence:peak))
            }
        }
        times.removeAll(keepingCapacity:true)
        fixes.removeAll(keepingCapacity:true)
    }
}
