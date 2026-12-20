import SwiftUI
import UIKit

// Jetons de l'app sombre, d'après la direction visuelle du 2026-12-15.
// Ils complètent Brand sans modifier le guide de l'étape 1.
extension Brand {
    /// Fond des écrans : noir pur.
    static let night = Color.black
    /// Barre du bas et en-têtes collants.
    static let chrome = Color(.sRGB, red: 0.110, green: 0.110, blue: 0.118)
    /// Pastilles inactives, champs de recherche, disques.
    static let pill = Color(.sRGB, red: 0.173, green: 0.173, blue: 0.180)
    /// Cartes posées sur le fond noir.
    static let raised = Color(.sRGB, red: 0.090, green: 0.090, blue: 0.098)
    /// Texte secondaire sur fond sombre.
    static let soft = Color.white.opacity(0.64)
    /// Séparateurs fins.
    static let hairline = Color.white.opacity(0.12)
    /// Victoire et progression.
    static let gain = Color(.sRGB, red: 0.45, green: 0.82, blue: 0.58)

    /// Grand bandeau rouge, du vif vers l'érable.
    static var redGradient: LinearGradient {
        LinearGradient(colors: [action, maple], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Fond des états vides : noir qui se réchauffe vers le rouge en bas d'écran.
    static var emberGradient: LinearGradient {
        LinearGradient(stops: [
            .init(color: night, location: 0),
            .init(color: night, location: 0.35),
            .init(color: maple.opacity(0.55), location: 0.8),
            .init(color: maple.opacity(0.85), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    /// Carte sombre générique, sans image.
    static var cardGradient: LinearGradient {
        LinearGradient(colors: [Color(white: 0.13), Color(white: 0.06)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Bandeaux : érable profond vers le noir, plus sobre qu'un aplat rouge.
    static var heroGradient: LinearGradient {
        LinearGradient(stops: [
            .init(color: action, location: 0),
            .init(color: maple, location: 0.45),
            .init(color: Color(.sRGB, red: 0.22, green: 0.04, blue: 0.08), location: 1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension Brand.TypeStyle {
    /// Grand titre d'écran : condensé, très gras, italique. Signature BCR, distincte de la référence.
    static let screenDisplay = Font.largeTitle.weight(.black).width(.condensed).italic()
    /// Titre de section, même famille que le grand titre.
    static let sectionDisplay = Font.title2.weight(.black).width(.condensed).italic()
    /// Petit surtitre rouge au-dessus des titres.
    static let eyebrow = Font.caption.weight(.bold)
    /// Rang dans un classement.
    static let rank = Font.title2.monospacedDigit().weight(.black).width(.condensed).italic()
    /// Titre centré des écrans, en majuscules.
    static let screenTitle = Font.title3.weight(.heavy)
    /// Titre de section, en majuscules.
    static let section = Font.headline.weight(.heavy)
    /// Gros titres des bandeaux.
    static let hero = Font.largeTitle.weight(.heavy)
    /// Libellés de la barre du bas.
    static let tab = Font.caption.weight(.medium)
    /// Grands chiffres (cotes).
    static let bigFigure = Font.title2.monospacedDigit().weight(.heavy)
}

// Images fournies avec l'app. Le logo de l'étape 1 et la feuille blanche du filigrane BCR.
@MainActor
enum BrandAssets {
    static let logo = Bundle.main.path(forResource: "BCRLogo", ofType: "png")
        .flatMap { UIImage(contentsOfFile: $0) }
    static let mark = Bundle.main.path(forResource: "BCRMark", ofType: "png")
        .flatMap { UIImage(contentsOfFile: $0) }
    /// Mini logo BCR (feuille rouge sur fond blanc arrondi) à la taille d'une icône de menu.
    /// Réduit d'avance : un menu iOS affiche une image à sa taille réelle.
    static let miniLogo: UIImage? = logo.map { image in
        let side: CGFloat = 22
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
            .image { _ in image.draw(in: CGRect(x: 0, y: 0, width: side, height: side)) }
            .withRenderingMode(.alwaysOriginal)
    }
}

/// Mini logo BCR, à la place d'un symbole système quand il faut désigner la cote BCR.
struct BCRMiniLogo: View {
    var size: CGFloat = 22

    var body: some View {
        Group {
            if let logo = BrandAssets.logo {
                Image(uiImage: logo).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "leaf.fill").resizable().aspectRatio(contentMode: .fit)
                    .foregroundStyle(Brand.action)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Feuille d'érable et volant BCR, teintable. Sert au bouton central et aux filigranes.
struct BCRMark: View {
    var color: Color = Brand.white

    var body: some View {
        Group {
            if let mark = BrandAssets.mark {
                Image(uiImage: mark)
                    .renderingMode(.template)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "leaf.fill").resizable().aspectRatio(contentMode: .fit)
            }
        }
        .foregroundStyle(color)
        .accessibilityHidden(true)
    }
}

/// Grande feuille décorative en arrière-plan, à la place des lettres géantes de la référence.
struct BCRWatermark: View {
    var opacity: Double = 0.07
    var size: CGFloat = 360

    var body: some View {
        BCRMark(color: Brand.white.opacity(opacity))
            .frame(width: size)
            .rotationEffect(.degrees(-12))
            .allowsHitTesting(false)
    }
}

/// Lignes d'un terrain de badminton vu de dessus, motif graphique des cartes et bandeaux.
struct BCRCourt: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        for fraction in [0.075, 0.925] {
            path.move(to: CGPoint(x: rect.minX + rect.width * fraction, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * fraction, y: rect.maxY))
        }
        for fraction in [0.057, 0.352, 0.5, 0.648, 0.943] {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * fraction))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * fraction))
        }
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.352))
        path.move(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.648))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

/// Terrain décoratif incliné, à poser en arrière-plan d'une carte.
struct BCRCourtMotif: View {
    var opacity: Double = 0.09
    var width: CGFloat = 170

    var body: some View {
        BCRCourt()
            .stroke(Brand.white.opacity(opacity), lineWidth: 1.2)
            .frame(width: width, height: width * 2.2)
            .rotationEffect(.degrees(-28))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
