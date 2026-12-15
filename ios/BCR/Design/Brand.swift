import SwiftUI

enum Brand {
    // Les mêmes valeurs alimentent les composants et les échantillons du guide.
    enum Swatch: Int, CaseIterable {
        case maple = 0x951B30
        case action = 0xD9232E
        case white = 0xFFFFFF
        case arena = 0x121212

        var hex: String { String(format: "#%06X", rawValue) }
        var color: Color {
            Color(.sRGB, red: Double(rawValue >> 16) / 255,
                  green: Double((rawValue >> 8) & 255) / 255,
                  blue: Double(rawValue & 255) / 255)
        }

        var name: LocalizedStringKey {
            switch self {
            case .maple: "color.maple"
            case .action: "color.action"
            case .white: "color.white"
            case .arena: "color.arena"
            }
        }
    }

    static let maple = Swatch.maple.color
    static let action = Swatch.action.color
    static let white = Swatch.white.color
    static let arena = Swatch.arena.color
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let muted = Color(uiColor: UIColor { traits in
        UIColor(white: traits.userInterfaceStyle == .dark ? 0.76 : 0.36, alpha: 1)
    })
    static let line = Color(uiColor: .separator)
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.56, blue: 0.59, alpha: 1)
            : UIColor(maple)
    })

    enum TypeStyle {
        static let wordmark = Font.title.bold().weight(.black).italic()
        static let display = Font.largeTitle.weight(.heavy).width(.condensed).italic()
        static let heading = Font.title3.bold()
        static let body = Font.body
        static let label = Font.subheadline.weight(.semibold)
        static let caption = Font.caption.weight(.medium)
        static let figures = Font.body.monospacedDigit().weight(.semibold)
        static let code = Font.caption.monospaced()
    }

    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let section: CGFloat = 24
    }

    static let radius: CGFloat = 18
    static let controlRadius: CGFloat = 12
    static let hitSize: CGFloat = 48
}
