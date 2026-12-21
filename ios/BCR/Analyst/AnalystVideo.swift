import AVFoundation
import Vision
import CoreImage
import CoreML

enum AnalystError: Error { case unreadable, shuttleLost, insufficient, unavailable, exhausted, account, pending, verification }

struct AnalystSetup: Sendable {
    var corners = CourtMap.initial
    var near = true
    var doubles = false
    var changes: [Double] = []
    func isNear(at time: Double) -> Bool {
        changes.filter { $0 <= time }.count.isMultiple(of: 2) ? near : !near
    }
}

enum AnalystVideo {
    static func preview(_ url: URL, at second: Double = 0) async throws -> (CGImage, Double) {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, (2...10800).contains(duration) else { throw AnalystError.unreadable }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1440, height: 1440)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        let image = try await generator.image(at: CMTime(seconds: second, preferredTimescale: 600)).image
        return (image, duration)
    }

    /// Décodage séquentiel sans audio. Les points de la trajectoire restent en mémoire
    /// pour la relecture initiale. Aucune image ni empreinte de la personne n'est envoyée.
    static func analyze(url: URL, setup: AnalystSetup,
                        trajectory: (@Sendable ([ShuttleDot]) async -> Void)? = nil,
                        progress: @Sendable (Double) async -> Void) async throws -> AnalystReport {
        guard let map = CourtMap(setup.corners) else { throw AnalystError.unreadable }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, (2...10800).contains(duration),
              let track = try await asset.loadTracks(withMediaType: .video).first else { throw AnalystError.unreadable }
        let transform = try await track.load(.preferredTransform)
        let orientation = orientation(transform)
        let detectorNet = try ShuttleDetector()
        try await detectorNet.background(asset,duration:duration)
        var players: [PlayerFrame] = []
        var aspect: Double?
        var nextShuttle = 0.0
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw AnalystError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw AnalystError.unreadable }
        defer { if reader.status == .reading { reader.cancelReading() } }
        // Le simulateur iOS peut manquer du modèle de pose système. Le détecteur
        // MobileNetV2 + SSDLite embarqué permet alors de suivre le bas des silhouettes.
        var detector: VNCoreMLRequest?
        #if targetEnvironment(simulator)
        detector = try personDetector()
        #endif
        let request = VNDetectHumanBodyPoseRequest()
        let farRequest = VNDetectHumanBodyPoseRequest()
        // Un second cadrage isole le terrain éloigné pour les silhouettes plus petites.
        let net = map.inverse.inverse * SIMD3<Double>(0.5,0.5,1)
        let bottom = max(0, 1 - net.y / net.z - 0.025)
        let minX = max(0, min(setup.corners[0].x, setup.corners[3].x) - 0.02)
        let maxX = min(1, max(setup.corners[1].x, setup.corners[2].x) + 0.02)
        let top = min(1, 1 - min(setup.corners[0].y,setup.corners[1].y) + 0.28)
        var mine = MovementTracker(doubles: setup.doubles, duration: duration)
        var other = MovementTracker(doubles: setup.doubles, duration: duration)
        var lastNear = setup.near
        var next = 0.0, lastUpdate = -1.0
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let t = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            guard t.isFinite, t >= 0, t <= duration else { continue }
            if t >= nextShuttle, let pixel = CMSampleBufferGetImageBuffer(buffer) {
                try autoreleasepool {
                    try detectorNet.observe(CIImage(cvPixelBuffer:pixel).oriented(orientation),at:t)
                }
                nextShuttle = t + 1.0/32
            }
            guard t >= next else { continue }
            next = t + (duration > 900 ? 0.30 : 0.19)
            let points: [FloorPoint] = try autoreleasepool {
                guard let pixel = CMSampleBufferGetImageBuffer(buffer) else { return [] }
                let image = CIImage(cvPixelBuffer: pixel).oriented(orientation)
                let size = image.extent.size
                if aspect == nil, size.height > 0 { aspect = Double(size.width/size.height) }
                let crop = CGRect(x: minX * size.width, y: bottom * size.height,
                                  width: (maxX-minX) * size.width, height: (top-bottom) * size.height).integral
                func locate(_ request: VNDetectHumanBodyPoseRequest, _ region: CGRect) throws -> [FloorPoint] {
                    let cropped = image.cropped(to: region).transformed(by: .init(translationX: -region.minX, y: -region.minY))
                    if detector == nil {
                        do { try VNImageRequestHandler(ciImage: cropped).perform([request]) }
                        catch { detector = try personDetector() }
                    }
                    if let detector {
                        try VNImageRequestHandler(ciImage: cropped).perform([detector])
                        let boxes = detector.results as? [VNRecognizedObjectObservation] ?? []
                        return boxes.compactMap { detection in
                            guard let label = detection.labels.first, label.identifier == "person",
                                  label.confidence >= 0.45 else { return nil }
                            let box = detection.boundingBox
                            guard box.minY > 0.005, box.height > 0.07 else { return nil }
                            return map.floor(FloorPoint((region.minX + box.midX * region.width) / size.width,
                                                       1 - (region.minY + box.minY * region.height) / size.height))
                        }
                    }
                    return (request.results ?? []).compactMap { body in
                        guard let left = try? body.recognizedPoint(.leftAnkle),
                              let right = try? body.recognizedPoint(.rightAnkle),
                              min(left.confidence, right.confidence) >= 0.3 else { return nil }
                        let x = (left.location.x + right.location.x) / 2
                        let y = (left.location.y + right.location.y) / 2
                        return map.floor(FloorPoint((region.minX + x * region.width) / size.width,
                                                   1 - (region.minY + y * region.height) / size.height))
                    }
                }
                let all = try locate(request, image.extent)
                if detector != nil {
                    // Réduire l'arrière-plan autour du joueur proche pour le réseau 300 × 300.
                    let h = min(1,bottom + 0.42)
                    let foreground = CGRect(x:minX * size.width,y:0,
                                            width:(maxX-minX) * size.width,height:h * size.height).integral
                    let required = setup.doubles ? 2 : 1
                    var nearSide = all.filter { $0.y > 6.7 }
                    var farSide = all.filter { $0.y < 6.7 }
                    if nearSide.count < required {
                        nearSide = try locate(request,foreground).filter { $0.y > 6.7 }
                    }
                    if farSide.count < required {
                        farSide = try locate(farRequest,crop).filter { $0.y < 6.7 }
                    }
                    return nearSide + farSide
                }
                if all.contains(where: { $0.y < 6.7 }) && !setup.doubles { return all }
                let far = try locate(farRequest, crop).filter { $0.y < 6.7 }
                return far.isEmpty ? all : all.filter { $0.y > 6.7 } + far
            }
            players.append(PlayerFrame(time:t,feet:points))
            let near = setup.isNear(at: t)
            if near != lastNear { mine.reset(); other.reset(); lastNear = near }
            mine.observe(points.compactMap { CourtMap.half($0, near: near) }, at: t)
            other.observe(points.compactMap { CourtMap.half($0, near: !near) }, at: t)
            if t - lastUpdate >= max(0.4, duration/500) {
                await progress(t/duration)
                lastUpdate = t
            }
        }
        try Task.checkCancellation()
        guard reader.status == .completed else { throw AnalystError.unreadable }
        try detectorNet.flush()
        let primary = mine.finish(), opponent = other.finish()
        guard primary.reliable(duration) else { throw AnalystError.insufficient }
        let analyzer = ShuttleAnalysis(map:map,setup:setup,players:players,classifier:try StrokeClassifier.load(),aspect:aspect)
        let review = try analyzer.review(detectorNet.dots,sampled:detectorNet.sampled)
        guard review.usable else { throw AnalystError.shuttleLost }
        await trajectory?(detectorNet.dots)
        return AnalystReport(id: UUID(), date: Date(), duration: duration, doubles: setup.doubles,
                             mine: primary, opponent: opponent.reliable(duration) ? opponent : nil,
                             usedBoxes: detector != nil, shuttle:review)
    }

    private static func personDetector() throws -> VNCoreMLRequest {
        guard let url = Bundle.main.url(forResource:"AnalystPerson",withExtension:"mlmodelc") else {
            throw AnalystError.unavailable
        }
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #endif
        let model = try MLModel(contentsOf:url,configuration:config)
        let request = VNCoreMLRequest(model:try VNCoreMLModel(for:model))
        request.imageCropAndScaleOption = .scaleFill
        return request
    }

    private static func orientation(_ m: CGAffineTransform) -> CGImagePropertyOrientation {
        if abs(m.b) > abs(m.a) {
            if m.b > 0 { return m.c < 0 ? .right : .leftMirrored }
            return m.c > 0 ? .left : .rightMirrored
        }
        if m.a < 0 { return m.d < 0 ? .down : .upMirrored }
        return m.d < 0 ? .downMirrored : .up
    }
}
