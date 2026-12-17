import Accelerate
import AVFoundation
import CoreImage
import CoreML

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
    private(set) var dots: [ShuttleDot] = []
    private(set) var sampled = 0

    init() throws {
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

    func background(_ asset: AVAsset, duration: Double) async throws {
        let generator = AVAssetImageGenerator(asset:asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:960,height:960)
        generator.requestedTimeToleranceBefore = CMTime(seconds:0.1,preferredTimescale:600)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
        var samples = [[UInt8]]()
        for i in 0..<9 {
            try Task.checkCancellation()
            let time = CMTime(seconds:duration * (Double(i)+0.5)/9,preferredTimescale:600)
            if let frame = try? await generator.image(at:time).image {
                render(CIImage(cgImage:frame))
                samples.append(rgba)
            }
        }
        guard !samples.isEmpty else { throw AnalystError.unreadable }
        // Médiane exacte par canal, calculée une seule fois pour le plan fixe.
        var values = Array(repeating:UInt8(0),count:samples.count)
        for i in rgba.indices {
            for k in samples.indices { values[k] = samples[k][i] }
            values.sort()
            rgba[i] = values[values.count/2]
        }
        pack(0)
    }

    private func render(_ image: CIImage) {
        let scaled = image.transformed(by:.init(
            scaleX:512/image.extent.width,y:288/image.extent.height))
        rgba.withUnsafeMutableBytes { buffer in
            context.render(scaled,toBitmap:buffer.baseAddress!,rowBytes:512*4,
                           bounds:scaled.extent,format:.RGBA8,colorSpace:space)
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
        render(image)
        times.append(time)
        sampled += 1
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
                dots.append(ShuttleDot(time:t,image:center/count/FloorPoint(512,288),confidence:peak))
            }
        }
        times.removeAll(keepingCapacity:true)
    }
}
