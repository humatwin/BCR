import SwiftUI
import UIKit

/// Retours haptiques légers, réservés aux choix de l'utilisateur (onglet, filtre, discipline).
/// Jamais pour un chargement ni une erreur, pour rester discret.
@MainActor
enum BCRHaptics {
    /// Un choix a changé : onglet, filtre, discipline.
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Une action importante a réussi (association de fiche, nouvelle division).
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// Squelette de chargement à la forme du contenu attendu, à la place d'une roue qui tourne.
/// Pulsation douce, supprimée quand « Réduire les animations » est actif.
struct BCRSkeletonList: View {
    enum Style {
        /// Cartes de tournoi : bloc calendrier, titre, sous-titre.
        case card
        /// Lignes de classement ou de joueur : rang, avatar, nom, valeur.
        case row
    }

    var rows = 5
    var style: Style = .row

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    /// Largeurs variées pour que le squelette ne ressemble pas à une grille.
    private static let widths: [CGFloat] = [148, 112, 164, 124, 136]

    var body: some View {
        VStack(spacing: style == .card ? Brand.Space.sm : Brand.Space.lg) {
            ForEach(0..<rows, id: \.self) { index in
                line(index)
            }
        }
        .padding(.top, style == .row ? Brand.Space.sm : 0)
        .opacity(dimmed ? 0.45 : 1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dimmed = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("state.loading"))
    }

    @ViewBuilder
    private func line(_ index: Int) -> some View {
        let width = Self.widths[index % Self.widths.count]
        switch style {
        case .card:
            HStack(spacing: Brand.Space.lg) {
                bar(width: 56, height: 60, radius: 12)
                VStack(alignment: .leading, spacing: Brand.Space.sm) {
                    bar(width: width + 40, height: 14)
                    bar(width: 72, height: 10)
                }
                Spacer(minLength: 0)
            }
            .padding(Brand.Space.md)
            .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        case .row:
            HStack(spacing: Brand.Space.md) {
                bar(width: 22, height: 20, radius: 4)
                Circle().fill(Brand.pill).frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: Brand.Space.sm) {
                    bar(width: width, height: 14)
                    bar(width: 76, height: 10)
                }
                Spacer(minLength: 0)
                bar(width: 52, height: 16, radius: 4)
            }
        }
    }

    private func bar(width: CGFloat, height: CGFloat, radius: CGFloat = 6) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Brand.pill)
            .frame(width: width, height: height)
    }
}
