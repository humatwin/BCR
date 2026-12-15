import SwiftUI

struct BCRCard<Content: View>: View {
    var dark = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Brand.Space.lg)
            .background(dark ? Brand.arena : Brand.surface,
                        in: RoundedRectangle(cornerRadius: Brand.radius))
            .transformEnvironment(\.colorScheme) { if dark { $0 = .dark } }
    }
}

struct BCRButtonStyle: ButtonStyle {
    enum Kind { case primary, important, secondary }
    let kind: Kind
    @Environment(\.isEnabled) private var enabled

    init(_ kind: Kind = .primary) { self.kind = kind }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Brand.controlRadius)
        configuration.label
            .font(Brand.TypeStyle.label)
            .padding(.horizontal, Brand.Space.md)
            .padding(.vertical, Brand.Space.sm)
            .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
            .foregroundStyle(kind == .secondary ? Brand.accent : Brand.white)
            .background(kind == .secondary ? Color.clear :
                        (kind == .important ? Brand.action : Brand.maple), in: shape)
            .overlay(shape.strokeBorder(kind == .secondary ? Brand.accent : .clear))
            .contentShape(shape)
            .opacity(!enabled ? 0.7 : configuration.isPressed ? 0.85 : 1)
    }
}

struct BCRBadge: View {
    let title: Text
    var emphasized = false

    var body: some View {
        title
            .font(Brand.TypeStyle.caption)
            .padding(.vertical, Brand.Space.xs)
            .padding(.horizontal, Brand.Space.sm)
            .foregroundStyle(emphasized ? Brand.white : Brand.accent)
            .background(emphasized ? Brand.action : Brand.accent.opacity(0.1), in: Capsule())
    }
}

struct BCRField: View {
    let title: LocalizedStringKey
    let hint: LocalizedStringKey
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            Text(title).font(Brand.TypeStyle.label).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(hint))
                .focused($focused)
                .padding(.horizontal, Brand.Space.md)
                .frame(minHeight: Brand.hitSize)
                .overlay(RoundedRectangle(cornerRadius: Brand.controlRadius)
                    .strokeBorder(focused ? Brand.accent : Brand.muted, lineWidth: focused ? 2 : 1))
        }
    }
}

// Sélection locale d’une section. Aucune dépendance à la session du joueur.
struct BCRTabs<Item: Hashable>: View {
    let items: [Item]
    @Binding var selected: Item
    let title: (Item) -> LocalizedStringKey
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size > .xxLarge ? AnyLayout(VStackLayout(spacing: 0))
                                            : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(items, id: \.self) { item in
                let active = item == selected
                Button { selected = item } label: {
                    Text(title(item))
                        .font(Brand.TypeStyle.label)
                        .foregroundStyle(active ? Brand.accent : Brand.muted)
                        .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            if active { Capsule().fill(Brand.accent).frame(height: 3) }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
}
