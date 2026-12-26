import CoreImage.CIFilterBuiltins
import UIKit

/// Lien public de l'app. Sans pays : l'App Store ouvre la boutique de la personne.
enum AppLink {
    static let store = URL(string: "https://apps.apple.com/app/id6758222166")!

    /// Code QR noir sur blanc, `module` pixels par carré, sans lissage.
    static func qrCode(for url: URL = store, module: CGFloat = 7) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: module, y: module)),
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
