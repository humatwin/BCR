import SwiftUI

// Identité visuelle des divisions : un même écusson, une couleur sobre par palier, toujours
// accompagnée du nom écrit (la couleur n'est jamais le seul indice). Palier 1 Bronze à 6 Élite.

extension Brand {
    /// Couleur d'un palier, lisible sur fond noir (contraste supérieur à 4,5 pour 1).
    static func division(_ tier: Int) -> Color {
        switch tier {
        case 1: Color(.sRGB, red: 0.690, green: 0.478, blue: 0.333)   // Bronze #B07A55
        case 2: Color(.sRGB, red: 0.663, green: 0.690, blue: 0.722)   // Argent #A9B0B8
        case 3: Color(.sRGB, red: 0.784, green: 0.651, blue: 0.349)   // Or #C8A659
        case 4: Color(.sRGB, red: 0.561, green: 0.702, blue: 0.690)   // Platine #8FB3B0
        case 5: Color(.sRGB, red: 0.557, green: 0.651, blue: 0.878)   // Diamant #8EA6E0
        case 6: Color(.sRGB, red: 0.949, green: 0.949, blue: 0.949)   // Élite #F2F2F2
        default: soft
        }
    }
}

/// Écusson d'un palier. L'Élite garde un filet rouge BCR.
struct BCRDivisionMark: View {
    let tier: Int
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: "shield.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Brand.division(tier))
            .overlay {
                if tier >= 6 {
                    Image(systemName: "shield")
                        .font(.system(size: size, weight: .semibold))
                        .foregroundStyle(Brand.action)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Écusson et nom de la division, tels que reçus du serveur.
struct BCRDivisionLabel: View {
    let tier: Int
    let name: LocalizedName
    var font: Font = Brand.TypeStyle.caption.weight(.semibold)

    var body: some View {
        HStack(spacing: 4) {
            BCRDivisionMark(tier: tier, size: 11)
            Text(verbatim: name.text())
                .font(font)
                .foregroundStyle(Brand.division(tier))
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("division.a11y \(name.text())"))
    }
}

/// Fine barre d'avancement vers le palier suivant, ou vers la première division.
struct BCRProgressBar: View {
    let value: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.pill)
                Capsule().fill(tint)
                    .frame(width: max(proxy.size.width * min(max(value, 0), 1), value > 0 ? 6 : 0))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

extension Brand {
    /// Distingue les noms Élite du rouge des favoris et des scores.
    static let eliteName = Color(.sRGB, red: 1, green: 0.85, blue: 0.43)
}

extension View {
    @ViewBuilder
    func bcrElite(_ active: Bool) -> some View {
        if active {
            self.foregroundStyle(Brand.eliteName)
                .background {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Brand.eliteName.opacity(0.13))
                        .padding(.horizontal, -Brand.Space.xs)
                }
                .accessibilityHint(Text("player.elite"))
        } else {
            self
        }
    }

    func bcrPlayerHighlight(_ id: String?) -> some View {
        modifier(PlayerHighlight(playerID: id))
    }
}

private struct PlayerHighlight: ViewModifier {
    let playerID: String?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let directory = EliteDirectory.shared
        let active = playerID.map { directory.status(for: $0).isElite } ?? false
        content.bcrElite(active)
            .task(id: scenePhase == .active ? playerID : nil) {
                guard let playerID, scenePhase == .active else { return }
                await directory.watch(playerID)
            }
    }
}
