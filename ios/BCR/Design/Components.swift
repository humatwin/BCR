import SwiftUI

// Composants de l'app sombre. Aucun ne montre de photo : avatars et visuels restent génériques
// tant que l'affichage des images n'est pas branché (décision du propriétaire, 2026-12-15).

/// En-tête des écrans principaux : grand titre condensé italique, centré, sans surtitre.
struct BCRScreenHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(Brand.TypeStyle.screenDisplay)
            .textCase(.uppercase)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, Brand.Space.xl)
            .padding(.bottom, Brand.Space.sm)
    }
}

/// Titre de section condensé italique, petite étiquette facultative et lien « Voir tout ».
struct BCRSectionHeader: View {
    let title: LocalizedStringKey
    var badge: LocalizedStringKey? = nil
    var actionTitle: LocalizedStringKey? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: Brand.Space.sm) {
            Text(title)
                .font(Brand.TypeStyle.sectionDisplay)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            if let badge { BCRSoonBadge(title: badge) }
            Spacer(minLength: Brand.Space.sm)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: Brand.Space.xs) {
                        Text(actionTitle)
                        Image(systemName: "arrow.right").imageScale(.small)
                    }
                    .font(Brand.TypeStyle.label)
                    .foregroundStyle(Brand.white.opacity(0.8))
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Sélecteur à deux ou trois segments, en pilule. Le segment actif est plein, en érable.
struct BCRSegmented<Item: Hashable>: View {
    let items: [Item]
    @Binding var selected: Item
    let title: (Item) -> LocalizedStringKey

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.self) { item in
                let active = item == selected
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { selected = item }
                } label: {
                    Text(title(item))
                        .font(Brand.TypeStyle.label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(active ? Brand.white : Brand.soft)
                        .background(active ? Brand.maple : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Brand.pill, in: Capsule())
    }
}

/// Pastille de filtre : rouge plein si active, gris sinon.
struct BCRPill: View {
    let label: Text
    let active: Bool
    let action: () -> Void

    init(title: LocalizedStringKey, active: Bool, action: @escaping () -> Void) {
        self.init(label: Text(title), active: active, action: action)
    }

    init(label: Text, active: Bool, action: @escaping () -> Void) {
        self.label = label
        self.active = active
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            label
                .font(Brand.TypeStyle.label)
                .textCase(.uppercase)
                .lineLimit(1)
                .padding(.horizontal, Brand.Space.lg)
                .frame(minWidth: 56, minHeight: 40)
                .foregroundStyle(active ? Brand.white : Brand.white.opacity(0.75))
                .background(active ? Brand.action : Color.clear, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? Color.clear : Brand.hairline, lineWidth: 1))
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

/// Avatar : photo de profil de la fiche quand le titulaire en a déposé une, sinon silhouette blanche
/// sur disque anthracite.
struct BCRAvatar: View {
    var size: CGFloat = 52
    var ring: Color = Brand.hairline
    /// Fiche dont on montre la photo de profil, si le titulaire en a déposé une (migration 24).
    /// Sans fiche ou sans photo : la silhouette générique.
    var player: String? = nil
    @ObservedObject private var avatars = AvatarCache.shared

    init(size: CGFloat = 52, ring: Color = Brand.hairline, player: String? = nil) {
        self.size = size
        self.ring = ring
        self.player = player
    }

    var body: some View {
        ZStack {
            Circle().fill(Brand.pill)
            Image(systemName: "person.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(Brand.white.opacity(0.85))
                .padding(size * 0.24)
                .offset(y: size * 0.04)
            if let player, let url = avatars.url(for: player) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    }
                }
                .id(url)
            }
        }
        .task(id: player) {
            if let player { avatars.request([player]) }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(ring, lineWidth: max(1, size / 28)))
        .padding(max(2, size / 26))
        .background(Circle().fill(Brand.heroGradient))
        .accessibilityHidden(true)
    }
}

/// Nom de joueur sur deux poids : prénom fin, nom de famille gras, en majuscules.
struct BCRPlayerName: View {
    let name: String
    let id: String?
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
        .bcrPlayerHighlight(id)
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

/// Bloc calendrier : mois en rouge, jours en gros chiffres. Remplace un logo d'événement.
struct BCRDateBlock: View {
    let start: String?
    let end: String?
    var size: CGFloat = 64

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: BCRFormat.monthLabel(start, end))
                .font(.caption2.weight(.heavy))
                .textCase(.uppercase)
                .foregroundStyle(Brand.white)
                .frame(maxWidth: .infinity, minHeight: size * 0.3)
                .background(Brand.maple)
            Text(verbatim: BCRFormat.dayLabel(start, end))
                .font(.title3.monospacedDigit().weight(.black).width(.condensed))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, Brand.Space.xs)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: size, height: size * 1.05)
        .background(Brand.pill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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

/// Carte verticale 9:16 d'un moment fort tiré des lives ; un toucher ouvre le lecteur plein écran.
/// Vide tant que l'étape backend des moments forts n'est pas livrée : aucune vidéo ni vignette inventée.
struct BCRReelPlaceholder: View {
    var width: CGFloat = 150

    var body: some View {
        ZStack {
            Brand.cardGradient
            BCRCourtMotif(opacity: 0.08, width: width * 0.8).offset(x: width * 0.15)
            Image(systemName: "play.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Brand.white.opacity(0.85))
                .frame(width: 48, height: 48)
                .background(Brand.white.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                Spacer()
                Capsule().fill(Brand.white.opacity(0.18)).frame(width: width * 0.62, height: 8)
                Capsule().fill(Brand.white.opacity(0.1)).frame(width: width * 0.4, height: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Brand.Space.md)
        }
        .frame(width: width, height: width * 16 / 9)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Brand.hairline))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Petite étiquette cerclée de rouge (« Bientôt »).
struct BCRSoonBadge: View {
    var title: LocalizedStringKey = "soon"

    var body: some View {
        Text(title)
            .font(Brand.TypeStyle.eyebrow)
            .textCase(.uppercase)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Brand.Space.sm)
            .padding(.vertical, 3)
            .foregroundStyle(Brand.action)
            .overlay(Capsule().strokeBorder(Brand.action.opacity(0.7)))
    }
}

/// Entrée visible d'une fonction du backend qui n'est pas encore branchée dans l'app
/// (souvent parce qu'elle exige un compte). Atténuée, non interactive, marquée « Bientôt ».
struct BCRSoonRow: View {
    let icon: String
    let title: LocalizedStringKey
    var detail: LocalizedStringKey? = nil

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Brand.white.opacity(0.7))
                .frame(width: 40, height: 40)
                .background(Brand.pill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.white.opacity(0.85))
                if let detail {
                    Text(detail)
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Brand.Space.sm)
            BCRSoonBadge()
        }
        .padding(.vertical, Brand.Space.sm)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("soon.hint"))
    }
}

/// Groupe de lignes « Bientôt » dans une carte, avec un titre de section.
struct BCRSoonGroup<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            Text(title)
                .font(Brand.TypeStyle.eyebrow)
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Brand.soft)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, Brand.Space.md)
                .padding(.vertical, Brand.Space.xs)
                .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Brand.hairline))
        }
    }
}

/// Fonctions en préparation regroupées sous une seule ligne « À venir », fermée par défaut,
/// pour qu'une liste de « Bientôt » ne fasse pas paraître l'app inachevée.
struct BCRSoonFold<Content: View>: View {
    let count: Int
    @ViewBuilder let content: Content
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                BCRHaptics.selection()
                withAnimation(.easeInOut(duration: 0.25)) { open.toggle() }
            } label: {
                HStack(spacing: Brand.Space.md) {
                    Image(systemName: "sparkles")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Brand.white.opacity(0.7))
                        .frame(width: 40, height: 40)
                        .background(Brand.pill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("soon.fold.title").font(.subheadline.weight(.semibold))
                        Text("soon.fold.count \(count)")
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                    }
                    Spacer(minLength: Brand.Space.sm)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Brand.soft)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Brand.white)
                .frame(minHeight: Brand.hitSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(open ? "soon.fold.open" : "soon.fold.closed"))
            if open {
                Divider().overlay(Brand.hairline)
                content
            }
        }
        .padding(.horizontal, Brand.Space.md)
        .padding(.vertical, Brand.Space.xs)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Variation de rang depuis la semaine précédente : flèche et nombre de places, ou « Nouveau ».
/// Rang inchangé : rien d'affiché, la couleur n'est jamais le seul indice (flèche et nombre).
struct BCRMovement: View {
    let movement: String?
    let rank: Int
    let previous: Int?

    private var move: RankMove { RankMove(movement: movement, rank: rank, previous: previous) }

    var body: some View {
        switch move {
        case .up(let delta), .down(let delta):
            let up = move.isUp
            HStack(spacing: 2) {
                Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                    .imageScale(.small)
                Text(verbatim: "\(delta)")
            }
            .font(.caption.monospacedDigit().weight(.bold))
            .foregroundStyle(up ? Brand.gain : Brand.action)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(up ? "rankings.move.up \(delta)" : "rankings.move.down \(delta)"))
        case .new:
            Text("rankings.move.new")
                .font(.caption2.weight(.heavy))
                .textCase(.uppercase)
                .foregroundStyle(Brand.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Brand.maple, in: Capsule())
        case .none:
            EmptyView()
        }
    }
}

/// Variation de rang lue dans `movement` (up, down, same, new). Un écart nul ou un rang
/// précédent absent ne s'affiche pas : jamais de « ▲ 0 ».
enum RankMove: Equatable {
    case up(Int)
    case down(Int)
    case new
    case none

    init(movement: String?, rank: Int, previous: Int?) {
        switch movement {
        case "up", "down":
            let delta = abs((previous ?? rank) - rank)
            if delta == 0 {
                self = .none
            } else {
                self = movement == "up" ? .up(delta) : .down(delta)
            }
        case "new":
            self = .new
        default:
            self = .none
        }
    }

    var isUp: Bool {
        if case .up = self { return true }
        return false
    }
}

/// Pastille qui ouvre un menu (discipline, province, âge…) : libellé et chevron, rouge quand un
/// filtre autre que celui par défaut est choisi. Remplace les rangées de pastilles pour désencombrer.
struct BCRMenuPill<Content: View>: View {
    let label: Text
    var active = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: Brand.Space.sm) {
                label
                Image(systemName: "chevron.down").font(.caption.weight(.heavy))
            }
            .font(Brand.TypeStyle.label)
            .lineLimit(1)
            .padding(.horizontal, Brand.Space.md)
            .frame(minHeight: 36)
            .foregroundStyle(Brand.white)
            .background(active ? Brand.action : Brand.pill, in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityValue(label)
    }
}
