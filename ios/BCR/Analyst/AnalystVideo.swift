import AVFoundation
import Vision
import CoreImage
import CoreML
import simd

enum AnalystError: Error { case unreadable, shuttleLost, insufficient, unavailable, exhausted, account, pending, verification }

struct AnalystSetup: Sendable {
    var corners = CourtMap.initial
    var near = true
    var doubles = false
    var changes: [Double] = []
    /// Instant de l'image sur laquelle les coins ont été placés.
    var reference = 0.0
    func isNear(at time: Double) -> Bool {
        changes.filter { $0 <= time }.count.isMultiple(of: 2) ? near : !near
    }
}

/// Garde le bon nombre de joueurs par côté. Un juge ou un voisin au bord du terrain
/// ne doit pas interrompre le suivi : le point le plus proche de la dernière position l'emporte.
struct PlayerPicker {
    let required: Int
    private var last: [Bool: (points: [FloorPoint], time: Double)] = [:]

    init(required: Int) { self.required = required }

    static func complete(_ points: [FloorPoint], with extra: [FloorPoint]) -> [FloorPoint] {
        extra.reduce(into:points) { all, p in
            if all.allSatisfy({ simd_distance($0,p) > 0.9 }) { all.append(p) }
        }
    }

    mutating func pick(_ points: [FloorPoint], near: Bool, at time: Double, required count: Int? = nil) -> [FloorPoint] {
        let required = count ?? self.required
        var chosen = points
        if points.count > required {
            let known = last[near].flatMap { time-$0.time <= 1.5 ? $0.points : nil }
            let anchors = known ?? [FloorPoint(3.05,near ? 9.8 : 3.6)]
            chosen = Array(points.sorted { a, b in
                (anchors.map { simd_distance($0,a) }.min() ?? 0) < (anchors.map { simd_distance($0,b) }.min() ?? 0)
            }.prefix(required))
        }
        if chosen.count == self.required { last[near] = (chosen,time) }
        return chosen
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
        // Même tolérance que l'analyse : les coins et le recalage partent de la même image.
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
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
        let detectorNet = try ShuttleDetector(corners:setup.corners)
        try await detectorNet.background(asset,duration:duration,reference:setup.reference)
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
        let bodies = VNDetectHumanRectanglesRequest()
        bodies.upperBodyOnly = false
        var picker = PlayerPicker(required:setup.doubles ? 2 : 1)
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
            // Sans repère commun avec l'image de réglage, une position au sol serait fausse.
            guard t >= next, !detectorNet.lost else { continue }
            next = t + (duration > 900 ? 0.30 : 0.19)
            let found: PlayerFrame = try autoreleasepool {
                guard let pixel = CMSampleBufferGetImageBuffer(buffer) else { return PlayerFrame(time:t,feet:[]) }
                let image = CIImage(cvPixelBuffer: pixel).oriented(orientation)
                let size = image.extent.size
                if aspect == nil, size.height > 0 { aspect = Double(size.width/size.height) }
                /// Partie de l'image de réglage, normalisée depuis le haut gauche, retrouvée dans
                /// l'image courante même si la caméra a bougé.
                func area(_ part: CGRect) -> CGRect {
                    let ends = [(part.minX,part.minY),(part.maxX,part.minY),(part.maxX,part.maxY),(part.minX,part.maxY)]
                        .map { detectorNet.place(FloorPoint($0.0,$0.1)) }
                    let xs = ends.map(\.x), ys = ends.map { 1-$0.y }
                    let box = CGRect(x:xs.min() ?? 0,y:ys.min() ?? 0,width:(xs.max() ?? 1)-(xs.min() ?? 0),
                                     height:(ys.max() ?? 1)-(ys.min() ?? 0))
                        .intersection(CGRect(x:0,y:0,width:1,height:1))
                    guard box.width > 0.05, box.height > 0.05 else { return image.extent }
                    return CGRect(x:box.minX*size.width,y:box.minY*size.height,
                                  width:box.width*size.width,height:box.height*size.height).integral
                }
                let crop = area(CGRect(x:minX,y:1-top,width:maxX-minX,height:top-bottom))
                // Vue large ou verticale : agrandir le terrain pour les silhouettes aussi.
                let whole = detectorNet.region == CGRect(x:0,y:0,width:1,height:1)
                let court = whole ? image.extent : area(detectorNet.region)
                /// Position au sol dans le repère de l'image de réglage, même si la caméra a bougé.
                func ground(_ x: Double, _ y: Double) -> FloorPoint? {
                    map.floor(detectorNet.settle(FloorPoint(x / size.width, 1 - y / size.height)))
                }
                func cut(_ region: CGRect) -> CIImage {
                    image.cropped(to: region).transformed(by: .init(translationX: -region.minX, y: -region.minY))
                }
                /// Joueurs dont une seule cheville est lisible : position moins précise, en secours.
                var partial: [FloorPoint] = []
                func locate(_ request: VNDetectHumanBodyPoseRequest, _ region: CGRect) throws -> [FloorPoint] {
                    let cropped = cut(region)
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
                            return ground(region.minX + box.midX * region.width, region.minY + box.minY * region.height)
                        }
                    }
                    return (request.results ?? []).compactMap { body in
                        let feet = [VNHumanBodyPoseObservation.JointName.leftAnkle, .rightAnkle].compactMap {
                            try? body.recognizedPoint($0)
                        }.filter { $0.confidence >= 0.3 }
                        guard !feet.isEmpty else { return nil }
                        let x = feet.reduce(0) { $0 + $1.location.x } / Double(feet.count)
                        let y = feet.reduce(0) { $0 + $1.location.y } / Double(feet.count)
                        guard let foot = ground(region.minX + x * region.width, region.minY + y * region.height) else { return nil }
                        // Une cheville masquée par le filet ou par l'autre jambe ne fait pas perdre le joueur.
                        if feet.count == 1 { partial.append(foot); return nil }
                        return foot
                    }
                }
                /// Bas des silhouettes entières, pour un joueur dont la pose est illisible.
                func silhouettes(_ region: CGRect) -> [FloorPoint] {
                    guard detector == nil, (try? VNImageRequestHandler(ciImage: cut(region)).perform([bodies])) != nil else { return [] }
                    return (bodies.results ?? []).compactMap { body in
                        let box = body.boundingBox
                        guard body.confidence >= 0.4, box.minY > 0.005 else { return nil }
                        return ground(region.minX + box.midX * region.width, region.minY + box.minY * region.height)
                    }
                }
                let required = setup.doubles ? 2 : 1
                let all = try locate(request, court)
                var nearSide = all.filter { $0.y > 6.7 }
                var farSide = all.filter { $0.y < 6.7 }
                if detector != nil {
                    // Réduire l'arrière-plan autour du joueur proche pour le réseau 300 × 300.
                    let h = min(1,bottom + 0.42)
                    let foreground = CGRect(x:minX * size.width,y:0,
                                            width:(maxX-minX) * size.width,height:h * size.height).integral
                    if nearSide.count < required {
                        nearSide = try locate(request,foreground).filter { $0.y > 6.7 }
                    }
                    if farSide.count < required {
                        farSide = try locate(farRequest,crop).filter { $0.y < 6.7 }
                    }
                } else {
                    if farSide.count < required || setup.doubles {
                        let closer = try locate(farRequest, crop).filter { $0.y < 6.7 }
                        if closer.count >= farSide.count { farSide = closer }
                    }
                }
                let feet = picker.pick(nearSide, near: true, at: t) + picker.pick(farSide, near: false, at: t)
                // Positions de secours, gardées à part des chevilles bien lues.
                var approximate: [FloorPoint] = []
                if detector == nil {
                    for near in [true,false] {
                        let known = feet.filter { ($0.y > 6.7) == near }
                        guard known.count < required else { continue }
                        var side = PlayerPicker.complete(known,with:partial.filter { ($0.y > 6.7) == near })
                        if side.count < required {
                            side = PlayerPicker.complete(side,with:silhouettes(near ? court : crop).filter { ($0.y > 6.7) == near })
                        }
                        approximate += picker.pick(Array(side.dropFirst(known.count)),near:near,at:t,required:required-known.count)
                    }
                }
                return PlayerFrame(time:t,feet:feet,approximate:approximate)
            }
            players.append(found)
            let points = found.feet+found.approximate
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
        await trajectory?(detectorNet.screen)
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
