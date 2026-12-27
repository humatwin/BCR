import AVFoundation
import CoreImage
import Foundation
import Vision

/// Deux joueurs, chevilles d'Apple Vision. Écrit aussi les mêmes images pour Android.
@main struct Players {
    static func main() async throws {
        let root = CommandLine.arguments[1], folder = CommandLine.arguments[2], context = CIContext()
        for id in CommandLine.arguments.dropFirst(3) {
            let url = URL(fileURLWithPath:root+"/"+id+".mp4")
            let (first,duration) = try await AnalystVideo.preview(url)
            guard let corners = AnalystCourtLines.detect(first) else { print("sans terrain",id); continue }
            let generator = AVAssetImageGenerator(asset:AVURLAsset(url:url))
            generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
            let xs = corners.map(\.x), ys = corners.map(\.y)
            // Cadre du terrain éloigné, agrandi, comme dans AnalystVideo.
            let top = max(0,ys.min()!-0.16), bottom = ys.min()!+(ys.max()!-ys.min()!)*0.55
            let far = CGRect(x:max(0,xs.min()!-0.05),y:top,width:min(1,xs.max()!+0.05)-max(0,xs.min()!-0.05),height:bottom-top)
            for i in 0..<20 {
                let t = duration*(Double(i)+0.5)/20
                guard let image = try? await generator.image(at:CMTime(seconds:t,preferredTimescale:600)).image else { continue }
                for (part,r) in [("tout",CGRect(x:0,y:0,width:1,height:1)),("loin",far)] {
                    let W = Double(image.width), H = Double(image.height)
                    let cut = image.cropping(to:CGRect(x:r.minX*W,y:r.minY*H,width:r.width*W,height:r.height*H).integral)!
                    let name = "\(id)-\(String(format:"%02d",i))-\(part).jpg"
                    try context.writeJPEGRepresentation(of:CIImage(cgImage:cut),to:URL(fileURLWithPath:folder+"/"+name),
                        colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!,options:[.init(rawValue:kCGImageDestinationLossyCompressionQuality as String):0.95])
                    let request = VNDetectHumanBodyPoseRequest()
                    try VNImageRequestHandler(cgImage:cut).perform([request])
                    let people = (request.results ?? []).map { body in
                        [VNHumanBodyPoseObservation.JointName.leftAnkle,.rightAnkle].map { j -> [Double] in
                            guard let p = try? body.recognizedPoint(j) else { return [0,0,0] }
                            return [p.location.x,1-p.location.y,Double(p.confidence)]
                        }
                    }
                    let line: [String:Any] = ["image":name,"chevilles":people,"cadre":[r.minX,r.minY,r.width,r.height].map(Double.init),"coins":corners.map { [$0.x,$0.y] }]
                    print(String(data:try JSONSerialization.data(withJSONObject:line),encoding:.utf8)!)
                }
            }
        }
    }
}
