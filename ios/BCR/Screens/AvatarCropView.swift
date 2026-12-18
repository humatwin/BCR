import SwiftUI

struct AvatarPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
    let data: Data
}

/// Le décalage est une fraction du côté du cadre. L'aperçu et le JPEG utilisent le même rectangle.
struct AvatarCrop: Sendable, Equatable {
    var zoom: CGFloat = 1
    var offset = CGSize.zero

    func rect(_ image: CGSize, side: CGFloat) -> CGRect {
        let scale = side * zoom / min(image.width, image.height)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        func origin(_ length: CGFloat, _ delta: CGFloat) -> CGFloat {
            min(0, max(side - length, (side - length) / 2 + delta * side))
        }
        return CGRect(x: origin(size.width, offset.width), y: origin(size.height, offset.height),
                      width: size.width, height: size.height)
    }

    func adjusted(_ image: CGSize, zoom value: CGFloat, translation: CGSize = .zero) -> Self {
        var next = Self(zoom: min(5, max(1, value)))
        next.offset.width = offset.width * next.zoom / zoom + translation.width
        next.offset.height = offset.height * next.zoom / zoom + translation.height
        let area = next.rect(image, side: 1)
        next.offset = CGSize(width: area.midX - 0.5, height: area.midY - 0.5)
        return next
    }
}

struct AvatarCropView: View {
    let image: UIImage
    let confirm: (AvatarCrop) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var crop = AvatarCrop()
    @GestureState private var drag = CGSize.zero
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Brand.Space.xl) {
                    Text("avatar.crop.help").font(.callout).foregroundStyle(Brand.soft)
                    GeometryReader { proxy in
                        let side = max(1, proxy.size.width)
                        let frame = adjusted(side, drag, pinch).rect(image.size, side: side)
                        Image(uiImage: image).resizable()
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                            .frame(width: side, height: side)
                            .clipped()
                            .overlay {
                                ZStack {
                                    Color.black.opacity(0.62)
                                    Circle().blendMode(.destinationOut)
                                }.compositingGroup()
                                Circle().strokeBorder(Brand.white, lineWidth: 2)
                            }
                            .contentShape(Rectangle())
                            .gesture(DragGesture().updating($drag) { value, state, _ in
                                state = value.translation
                            }.onEnded { crop = adjusted(side, $0.translation, 1) })
                            .simultaneousGesture(MagnificationGesture().updating($pinch) { value, state, _ in
                                state = value
                            }.onEnded { crop = adjusted(side, .zero, $0) })
                            .accessibilityLabel(Text("avatar.crop"))
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 390)
                    HStack {
                        Image(systemName: "minus.magnifyingglass")
                        Slider(value: Binding(get: { crop.zoom }, set: { crop = crop.adjusted(image.size, zoom: $0) }),
                               in: 1...5) { Text("avatar.zoom") }
                        Image(systemName: "plus.magnifyingglass")
                    }
                    Button("reset") { crop = AvatarCrop() }
                }
                .padding(Brand.Space.xl)
            }
            .background(Brand.night)
            .navigationTitle(Text("avatar.crop"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("apply") { confirm(crop) } }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Brand.action)
        .interactiveDismissDisabled()
    }

    private func adjusted(_ side: CGFloat, _ drag: CGSize, _ pinch: CGFloat) -> AvatarCrop {
        crop.adjusted(image.size, zoom: crop.zoom * pinch,
                      translation: CGSize(width: drag.width / side, height: drag.height / side))
    }
}
