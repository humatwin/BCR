import SwiftUI

struct StyleGuide: View {
    enum Section: CaseIterable {
        case identity, controls, states

        var title: LocalizedStringKey {
            switch self {
            case .identity: "tab.identity"
            case .controls: "tab.controls"
            case .states: "tab.states"
            }
        }
    }

    @State private var section = Section.identity

    var body: some View {
        ScrollView { page }
            .background(Brand.canvas)
            .scrollDismissesKeyboard(.interactively)
    }

    private static let logo = Bundle.main.path(forResource: "BCRLogo", ofType: "png")
        .flatMap { UIImage(contentsOfFile: $0) }

    var page: some View {
        VStack(spacing: 0) {
            VStack(spacing: Brand.Space.xs) {
                HStack(spacing: Brand.Space.sm) {
                    if let logo = Self.logo {
                        Image(uiImage: logo)
                            .resizable().aspectRatio(contentMode: .fit)
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: Brand.controlRadius))
                            .accessibilityHidden(true)
                    }
                    Text("brand").fixedSize().font(Brand.TypeStyle.wordmark).foregroundStyle(Brand.accent)
                    Spacer()
                    Text("guide").font(Brand.TypeStyle.label).foregroundStyle(Brand.muted)
                }
                .padding(.horizontal, Brand.Space.xl)
                .padding(.top, Brand.Space.sm)

                BCRTabs(items: Section.allCases, selected: $section, title: { $0.title })
                    .padding(.horizontal, Brand.Space.md)
            }
            .background(Brand.surface)
            Divider()
            Group {
                switch section {
                case .identity: IdentityPreview()
                case .controls: ControlsPreview()
                case .states: StatesPreview()
                }
            }
            .padding(Brand.Space.xl)
            .frame(maxWidth: 620)
        }
        .background(Brand.canvas)
        .font(Brand.TypeStyle.body)
        .tint(Brand.accent)
    }
}

#Preview("FR") { StyleGuide().environment(\.locale, Locale(identifier: "fr_CA")) }
#Preview("EN") { StyleGuide().environment(\.locale, Locale(identifier: "en_CA")) }
