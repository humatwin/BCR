import SwiftUI

struct IdentityPreview: View {
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.section) {
            VStack(alignment: .leading, spacing: 0) {
                Text("slogan.first")
                Text("slogan.second")
            }
            .font(Brand.TypeStyle.display)
            .foregroundStyle(Brand.white)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .padding(Brand.Space.xl)
            .frame(maxWidth: .infinity, minHeight: 165, alignment: .leading)
            .background {
                ZStack(alignment: .trailing) {
                    LinearGradient(colors: [Brand.maple, Brand.action],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    CourtLines()
                        .stroke(Brand.white.opacity(0.42), lineWidth: 1.6)
                        .aspectRatio(0.46, contentMode: .fit)
                        .scaleEffect(1.65)
                        .rotationEffect(.degrees(28))
                        .mask(LinearGradient(colors: [.clear, .white],
                                             startPoint: .leading, endPoint: .trailing))
                        .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Brand.radius))

            VStack(alignment: .leading, spacing: Brand.Space.md) {
                Text("palette").heading()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 175 : (size > .large ? 110 : 76)),
                                              spacing: Brand.Space.sm)], spacing: Brand.Space.md) {
                    ForEach(Brand.Swatch.allCases, id: \.self) { swatch in
                        VStack(alignment: .leading, spacing: Brand.Space.xs) {
                            RoundedRectangle(cornerRadius: Brand.controlRadius)
                                .fill(swatch.color)
                                .frame(height: 67)
                                .overlay(RoundedRectangle(cornerRadius: Brand.controlRadius)
                                    .strokeBorder(Brand.line.opacity(0.4)))
                                .padding(.bottom, Brand.Space.xs)
                            Text(swatch.name).font(Brand.TypeStyle.label)
                            Text(verbatim: swatch.hex).font(Brand.TypeStyle.code).foregroundStyle(Brand.muted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            VStack(alignment: .leading, spacing: Brand.Space.md) {
                Text("type").heading()
                BCRCard {
                    VStack(spacing: Brand.Space.md) {
                        specimen("type.display", "sample.display", Brand.TypeStyle.display)
                        Divider()
                        specimen("type.body", "sample.body", Brand.TypeStyle.body)
                        Divider()
                        specimen("type.figures", "sample.figures", Brand.TypeStyle.figures)
                    }
                }
            }
        }
    }

    private func specimen(_ name: LocalizedStringKey, _ example: LocalizedStringKey,
                          _ font: Font) -> some View {
        let layout = size > .large ? AnyLayout(VStackLayout(alignment: .leading))
                                               : AnyLayout(HStackLayout())
        return layout {
            Text(example).font(font)
            if !size.isAccessibilitySize { Spacer() }
            Text(name).font(Brand.TypeStyle.caption).foregroundStyle(Brand.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// Les lignes de terrain restent décoratives, quelle que soit la longueur du slogan.
private struct CourtLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func line(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat) {
            path.move(to: CGPoint(x: x * rect.width, y: y * rect.height))
            path.addLine(to: CGPoint(x: endX * rect.width, y: endY * rect.height))
        }
        for x: CGFloat in [0, 0.075, 0.925, 1] { line(x, 0, x, 1) }
        for y: CGFloat in [0, 0.057, 0.352, 0.5, 0.648, 0.943, 1] { line(0, y, 1, y) }
        line(0.5, 0, 0.5, 0.352)
        line(0.5, 0.648, 0.5, 1)
        return path
    }
}

extension Text {
    func heading() -> some View {
        font(Brand.TypeStyle.heading).accessibilityAddTraits(.isHeader)
    }
}
