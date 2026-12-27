import AVFoundation
import CoreImage
import Foundation

/// Référence iPhone sur Mac : code Swift actuel, une ligne JSON par vidéo.
@main struct Reference {
    static func main() async throws {
        let root = CommandLine.arguments[1]
        for id in CommandLine.arguments.dropFirst(2) {
            let url = URL(fileURLWithPath:root+"/"+id+".mp4")
            let preview = try await AnalystVideo.preview(url)
            let found = AnalystCourtLines.detect(preview.0)
            // Sans terrain trouvé : cadre large, l'image entière est lue.
            let corners = found ?? [FloorPoint(0.2,0.3),FloorPoint(0.8,0.3),FloorPoint(0.95,0.95),FloorPoint(0.05,0.95)]
            let asset = AVURLAsset(url:url)
            let track = try await asset.loadTracks(withMediaType:.video)[0]
            let detector = try ShuttleDetector(corners:corners)
            try await detector.background(asset,duration:preview.1,reference:0)
            let reader = try AVAssetReader(asset:asset)
            let output = AVAssetReaderTrackOutput(track:track,outputSettings:[
                kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarFullRange])
            reader.add(output)
            guard reader.startReading() else { throw AnalystError.unreadable }
            var next = 0.0, times = [Double]()
            let start = Date()
            while let buffer = output.copyNextSampleBuffer() {
                let t = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
                times.append(t)
                if t >= next, let pixel = CMSampleBufferGetImageBuffer(buffer) {
                    try autoreleasepool { try detector.observe(CIImage(cvPixelBuffer:pixel),at:t) }
                    next = t+1.0/32
                }
            }
            try detector.flush()
            let index = Dictionary(uniqueKeysWithValues:times.enumerated().map { ($1,$0) })
            let r = detector.region
            let line: [String:Any] = ["id":id,"frames":times.count,"sampled":detector.sampled,
                "seconds":Date().timeIntervalSince(start),"court":found != nil,
                "corners":corners.map { [$0.x,$0.y] },
                "region":[r.minX,r.minY,r.width,r.height].map(Double.init),
                "dots":detector.screen.map { [Double(index[$0.time]!),$0.image.x,$0.image.y,Double($0.confidence)] }]
            print(String(data:try JSONSerialization.data(withJSONObject:line),encoding:.utf8)!)
            fflush(stdout)
        }
    }
}
