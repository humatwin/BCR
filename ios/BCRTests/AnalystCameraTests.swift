import CoreImage
import simd
import XCTest
@testable import BCR

/// Mauvais cadrages : caméra déplacée, image large ou verticale, coin coupé, joueurs en trop.
final class AnalystCameraTests: XCTestCase {
    private let context = CIContext(options:[.cacheIntermediates:false,.workingColorSpace:NSNull()])
    private let size = CGSize(width:960,height:540)

    /// Décor fixe reproductible : des rectangles gris de tailles et de tons variés.
    private func scene(seed: UInt64 = 7) -> CIImage {
        var state = seed
        func next(_ n: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(n))
        }
        let canvas = CGContext(data:nil,width:960,height:540,bitsPerComponent:8,bytesPerRow:960*4,
                               space:CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        canvas.setFillColor(CGColor(gray:0.4,alpha:1))
        canvas.fill(CGRect(origin:.zero,size:size))
        for _ in 0..<220 {
            canvas.setFillColor(CGColor(gray:CGFloat(next(100))/100,alpha:1))
            canvas.fill(CGRect(x:next(940),y:next(520),width:12+next(70),height:12+next(50)))
        }
        return CIImage(cgImage:canvas.makeImage()!)
    }

    private func shifted(_ image: CIImage, _ transform: CGAffineTransform) -> CIImage {
        image.clampedToExtent().transformed(by:transform).cropped(to:CGRect(origin:.zero,size:size))
    }

    private func project(_ p: FloorPoint, _ h: simd_double3x3) -> FloorPoint {
        let q = h*SIMD3(p,1)
        return FloorPoint(q.x,q.y)/q.z
    }

    func testMovedCameraIsBroughtBackToTheReferenceFrame() {
        let motion = CameraMotion(context:context), image = scene()
        motion.start(image)
        XCTAssertTrue(motion.update(image))
        XCTAssertFalse(motion.moved)
        // Petit choc, puis trépied tourné de deux degrés.
        for t in [CGAffineTransform(translationX:24,y:-15),
                  CGAffineTransform(translationX:40,y:10).rotated(by:2 * .pi/180)] {
            XCTAssertTrue(motion.update(shifted(image,t)))
            XCTAssertTrue(motion.moved)
            for p in [CGPoint(x:200,y:120),CGPoint(x:760,y:150),CGPoint(x:480,y:400)] {
                let q = p.applying(t)
                let seen = FloorPoint(q.x/960,1-q.y/540), expected = FloorPoint(p.x/960,1-p.y/540)
                let error = (project(seen,motion.correction)-expected)*FloorPoint(960,540)
                XCTAssertLessThan(simd_length(error),1.5)
            }
        }
    }

    func testPlayerCrossingAStillViewDoesNotMoveTheCourt() {
        let motion = CameraMotion(context:context), image = scene()
        motion.start(image)
        for x in stride(from:0.0,through:800,by:40) {
            let player = CIImage(color:.white).cropped(to:CGRect(x:x,y:40,width:110,height:320))
            XCTAssertTrue(motion.update(player.composited(over:image)))
            XCTAssertFalse(motion.moved)
        }
    }

    func testAnotherSceneIsRefusedThenTheCourtIsFoundAgain() {
        let motion = CameraMotion(context:context), image = scene()
        motion.start(image)
        XCTAssertFalse(motion.update(scene(seed:99)))
        XCTAssertTrue(motion.lost)
        XCTAssertTrue(motion.update(image))
        XCTAssertFalse(motion.lost)
        XCTAssertFalse(motion.moved)
        // Sans recalage possible, le plan est lu tel quel, comme avant.
        motion.stop()
        XCTAssertTrue(motion.update(scene(seed:99)))
        XCTAssertFalse(motion.lost)
    }

    func testReadingRegionFollowsTheCourt() {
        // Vue déjà serrée : l'image entière reste lue comme avant.
        let tight = [FloorPoint(0.3,0.35),FloorPoint(0.7,0.35),FloorPoint(0.85,0.93),FloorPoint(0.15,0.93)]
        XCTAssertEqual(ShuttleDetector.region(tight,size:CGSize(width:1920,height:1080)),
                       CGRect(x:0,y:0,width:1,height:1))
        // Terrain petit dans une vue large : le cadre se resserre, garde le terrain et le format 16:9.
        let wide = tight.map { FloorPoint(0.5,0.5)+($0-FloorPoint(0.5,0.5))*0.5 }
        let near = ShuttleDetector.region(wide,size:CGSize(width:1920,height:1080))
        XCTAssertLessThan(near.width,0.65)
        XCTAssertEqual(near.width*1920/(near.height*1080),16/9.0,accuracy:0.001)
        for c in wide { XCTAssertTrue(near.contains(CGPoint(x:c.x,y:c.y))) }
        // Vidéo verticale : jamais d'image écrasée.
        let tall = ShuttleDetector.region(tight,size:CGSize(width:1080,height:1920))
        XCTAssertEqual(tall.width*1080/(tall.height*1920),16/9.0,accuracy:0.001)
        for c in tight { XCTAssertTrue(tall.contains(CGPoint(x:c.x,y:c.y))) }
    }

    func testCornerOutsideTheImageStillGivesTheCourt() throws {
        let corners = [FloorPoint(0.32,0.4),FloorPoint(0.68,0.4),FloorPoint(1.08,1.05),FloorPoint(-0.08,1.05)]
        let map = try XCTUnwrap(CourtMap(corners))
        let floor = try XCTUnwrap(map.floor(corners[2]))
        XCTAssertEqual(floor.x,6.1,accuracy:0.01)
        XCTAssertEqual(floor.y,13.4,accuracy:0.01)
        XCTAssertNil(CourtMap([corners[0],corners[1],FloorPoint(1.8,1.05),corners[3]]))
    }

    func testExtraPersonBesideTheCourtDoesNotReplaceThePlayer() {
        var picker = PlayerPicker(required:1)
        XCTAssertEqual(picker.pick([FloorPoint(2,9)],near:true,at:0),[FloorPoint(2,9)])
        // Juge assis au bord : la position suivie l'emporte sur l'ordre de détection.
        XCTAssertEqual(picker.pick([FloorPoint(6.3,8),FloorPoint(2.3,9.2)],near:true,at:0.2),[FloorPoint(2.3,9.2)])
        // Aucune mémoire de l'autre côté : le joueur le plus central est retenu.
        XCTAssertEqual(picker.pick([FloorPoint(-0.4,2),FloorPoint(3.4,3)],near:false,at:0.2),[FloorPoint(3.4,3)])
        // Une même personne vue par deux méthodes compte une fois.
        XCTAssertEqual(PlayerPicker.complete([FloorPoint(2,9)],with:[FloorPoint(2.3,9.2),FloorPoint(5,11)]),
                       [FloorPoint(2,9),FloorPoint(5,11)])
    }
}
