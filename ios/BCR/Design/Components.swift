import SwiftUI

// Composants de l'app sombre. Aucun ne montre de photo : avatars et visuels restent génériques
// tant que l'affichage des images n'est pas branché (décision du propriétaire, 2026-12-15).

/// En-tête centré des écrans principaux : titre en majuscules et sous-titre discret.
struct BCRScreenHeader: View {
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil

    var body: some View {
        VStack(spacing: Brand.Space.xs) {
            Text(title)
                .font(Brand.TypeStyle.screenTitle)
                .textCase(.uppercase)
                .tracking(0.8)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .textCase(.uppercase)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, Brand.Space.lg)
        .padding(.bottom, Brand.Space.lg)
    }
}

/// Titre de section avec lien « Voir tout » facultatif.
struct BCRSectionHeader: View {
    let title: LocalizedStringKey
    var actionTitle: LocalizedStringKey? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Brand.TypeStyle.section)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Brand.Space.sm)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: Brand.Space.xs) {
                        Text(actionTitle).textCase(.uppercase)
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(Brand.TypeStyle.label)
                    .foregroundStyle(Brand.action)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Pastille de filtre : rouge plein si active, gris sinon.
struct BCRPill: View {
    let title: LocalizedStringKey
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Brand.TypeStyle.label)
                .textCase(.uppercase)
                .lineLimit(1)
                .padding(.horizontal, Brand.Space.lg)
                .frame(minWidth: 56, minHeight: 40)
                .foregroundStyle(Brand.white)
                .background(active ? Brand.action : Brand.pill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Rangée de pastilles défilante.
struct BCRPillBar<Item: Hashable>: View {
    let items: [Item]
    @Binding var selected: Item
    let title: (Item) -> LocalizedStringKey

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Brand.Space.sm) {
                ForEach(items, id: \.self) { item in
                    BCRPill(title: title(item), active: item == selected) { selected = item }
                }
            }
            .padding(.horizontal, Brand.Space.lg)
        }
        .scrollIndicators(.hidden)
    }
}

/// Avatar générique : silhouette blanche sur disque anthracite. Jamais de photo pour l'instant.
struct BCRAvatar: View {
    var size: CGFloat = 52
    var ring: Color = Brand.hairline

    var body: some View {
        ZStack {
            Circle().fill(Brand.pill)
            Image(systemName: "person.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(Brand.white.opacity(0.85))
                .padding(size * 0.24)
                .offset(y: size * 0.04)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(ring, lineWidth: max(1, size / 28)))
        .accessibilityHidden(true)
    }
}

/// Nom de joueur sur deux poids : prénom fin, nom de famille gras, en majuscules.
struct BCRPlayerName: View {
    let name: String
    var large = false

    var body: some View {
        let parts = BCRFormat.nameParts(name)
        VStack(alignment: .leading, spacing: 0) {
            if !parts.given.isEmpty {
                Text(verbatim: parts.given)
                    .font(large ? .title2.weight(.light) : .body.weight(.light))
            }
            Text(verbatim: parts.family)
                .font(large ? .title.weight(.heavy) : .title3.weight(.heavy))
        }
        .textCase(.uppercase)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
    }
}

/// Champ de recherche en pilule avec loupe et bouton d'effacement.
struct BCRSearchField: View {
    let hint: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
            TextField(hint, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.soft)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("search.clear"))
            }
        }
        .padding(.horizontal, Brand.Space.lg)
        .frame(minHeight: 52)
        .background(Brand.pill, in: Capsule())
    }
}

/// Étiquette courte (dates d'un tournoi, statut).
struct BCRChip: View {
    let text: Text
    var tint: Color = Brand.white.opacity(0.18)

    var body: some View {
        text
            .font(Brand.TypeStyle.label.monospacedDigit())
            .padding(.horizontal, Brand.Space.md)
            .padding(.vertical, Brand.Space.sm)
            .background(tint, in: RoundedRectangle(cornerRadius: Brand.controlRadius))
    }
}

/// Pastille ronde blanche avec la feuille BCR, à la place d'un logo d'événement.
struct BCREventDisc: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle().fill(Brand.white)
            BCRMark(color: Brand.maple).padding(size * 0.2)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// État vide ou indisponible : dégradé noir vers rouge, feuille en filigrane.
struct BCREmptyState: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var actionTitle: LocalizedStringKey? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Brand.Space.md) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Brand.white.opacity(0.9))
                .padding(.bottom, Brand.Space.xs)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.heavy))
            Text(message)
                .font(Brand.TypeStyle.body)
                .foregroundStyle(Brand.white.opacity(0.8))
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(BCRButtonStyle(.important))
                    .frame(maxWidth: 280)
                    .padding(.top, Brand.Space.sm)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Brand.Space.section)
        .padding(.vertical, 56)
        .frame(maxWidth: .infinity)
        .background {
            ZStack(alignment: .bottomTrailing) {
                Brand.emberGradient
                BCRWatermark(opacity: 0.08, size: 300).offset(x: 70, y: 60)
            }
            .clipShape(RoundedRectangle(cornerRadius: Brand.radius))
        }
    }
}

/// Erreur de chargement avec bouton « Réessayer ».
struct BCRErrorState: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: Brand.Space.md) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28, weight: .semibold))
                .accessibilityHidden(true)
            Text(verbatim: message)
                .font(Brand.TypeStyle.body)
                .foregroundStyle(Brand.white.opacity(0.85))
                .multilineTextAlignment(.center)
            Button("retry", action: retry)
                .buttonStyle(BCRButtonStyle(.important))
                .frame(maxWidth: 220)
        }
        .padding(Brand.Space.section)
        .frame(maxWidth: .infinity)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
    }
}

/// Indicateur de chargement centré.
struct BCRLoading: View {
    var body: some View {
        ProgressView()
            .tint(Brand.white)
            .controlSize(.large)
            .frame(maxWidth: .infinity, minHeight: 160)
            .accessibilityLabel(Text("state.loading"))
    }
}

/// Bouton « Charger plus » en bas des listes paginées.
struct BCRLoadMore: View {
    let loading: Bool
    let action: () -> Void

    var body: some View {
        Group {
            if loading {
                ProgressView().tint(Brand.white).frame(maxWidth: .infinity, minHeight: 48)
            } else {
                Button("list.more", action: action)
                    .buttonStyle(BCRButtonStyle(.secondary))
            }
        }
        .padding(.top, Brand.Space.sm)
    }
}
