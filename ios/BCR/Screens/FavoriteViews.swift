import SwiftUI

/// L'étoile est indépendante du lien vers la fiche, y compris pour VoiceOver.
struct FavoriteButton: View {
    private let item: Item

    private enum Item {
        case player(String, String)
        case event(EventSummary)
    }

    init(id: String, name: String) { item = .player(id, name) }
    init(event: EventSummary) { item = .event(event) }

    private var name: String {
        switch item {
        case .player(_, let name): name
        case .event(let event): event.title
        }
    }

    private var selected: Bool {
        switch item {
        case .player(let id, _): favorites.contains(id)
        case .event(let event): favorites.contains(event: event)
        }
    }

    @ObservedObject private var favorites = FavoritesStore.shared

    var body: some View {
        Button {
            BCRHaptics.selection()
            switch item {
            case .player(let id, let name): favorites.toggle(id: id, name: name)
            case .event(let event): favorites.toggle(event: event)
            }
        } label: {
            Image(systemName: selected ? "star.fill" : "star")
                .font(.title3.weight(.semibold))
                .foregroundStyle(selected ? Brand.action : Brand.soft)
                .frame(minWidth: Brand.hitSize, minHeight: Brand.hitSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(selected ? "favorites.remove" : "favorites.add")))
        .accessibilityValue(Text(verbatim: name))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PlayerLinkRow: View {
    let hit: ProfileHit

    var body: some View {
        HStack(spacing: Brand.Space.xs) {
            NavigationLink(value: Route.player(id: hit.idBcr)) {
                PlayerRow(hit: hit)
            }
            .buttonStyle(.plain)
            FavoriteButton(id: hit.idBcr, name: hit.name)
        }
    }
}

struct FavoritesSection: View {
    @ObservedObject private var favorites = FavoritesStore.shared

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Text("favorites.title")
                .font(Brand.TypeStyle.section)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, Brand.Space.sm)
            if favorites.players.isEmpty {
                Label("favorites.empty", systemImage: "star")
                    .font(.subheadline)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Brand.Space.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
            } else {
                ForEach(favorites.players) { player in
                    PlayerLinkRow(hit: ProfileHit(idBcr: player.id, name: player.name, kind: nil))
                    Divider().overlay(Brand.hairline)
                }
            }
        }
    }
}
