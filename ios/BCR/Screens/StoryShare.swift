import LinkPresentation
import SwiftUI
import UIKit

// Partage commun de la fiche et du face-à-face : aperçu de l'image, puis trois gestes. Instagram
// n'accepte qu'une image seule ; Messages et WhatsApp prennent aussi le texte et le lien ; le lien
// copié sert à l'autocollant « Lien » d'une story.

/// Image prête à partager, avec son nom et le texte qui l'accompagne (lien de l'App Store compris).
struct StoryShare: Identifiable {
    let id = UUID()
    let image: UIImage
    let title: String
    let message: String
}

/// Image à partager, avec son aperçu (vignette et nom) en tête de la feuille de partage.
private final class StoryImageSource: NSObject, UIActivityItemSource {
    let image: UIImage
    let title: String

    init(image: UIImage, title: String) {
        self.image = image
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { image }

    func activityViewController(_ controller: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { image }

    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        let provider = NSItemProvider(object: image)
        metadata.imageProvider = provider
        metadata.iconProvider = provider
        return metadata
    }
}

/// Feuille de partage d'iOS.
private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    let completed: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, done, _, _ in if done { completed() } }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension View {
    /// Ouvre l'aperçu de partage. Un partage terminé est un bon moment pour demander une note, une
    /// fois l'aperçu refermé.
    func storyShareSheet(_ item: Binding<StoryShare?>) -> some View {
        modifier(StorySharePresenter(item: item))
    }
}

private struct StorySharePresenter: ViewModifier {
    @Binding var item: StoryShare?
    @State private var completed = false

    func body(content: Content) -> some View {
        content.sheet(item: $item, onDismiss: {
            if completed { ReviewPrompt.shared.ask() }
            completed = false
        }) { story in
            StoryShareSheet(story: story) { completed = true }
        }
    }
}

/// Aperçu de l'image et choix du partage.
private struct StoryShareSheet: View {
    let story: StoryShare
    let completed: () -> Void
    @State private var sending: Sending?
    @State private var copied = false

    private enum Sending: Int, Identifiable {
        case image, link
        var id: Int { rawValue }
    }

    var body: some View {
        VStack(spacing: Brand.Space.md) {
            Image(uiImage: story.image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, Brand.Space.sm)
                .accessibilityLabel(Text(verbatim: story.title))
            Button { sending = .image } label: { Label("share.image", systemImage: "photo") }
                .buttonStyle(BCRButtonStyle(.important))
            Button { sending = .link } label: { Label("share.link", systemImage: "message") }
                .buttonStyle(BCRButtonStyle(.secondary))
            Button {
                UIPasteboard.general.url = AppLink.store
                BCRHaptics.success()
                copied = true
            } label: {
                Label(LocalizedStringKey(copied ? "share.copied" : "share.copy"), systemImage: copied ? "checkmark" : "link")
            }
            .buttonStyle(BCRButtonStyle(.secondary))
            Text("share.copy.hint")
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
                .multilineTextAlignment(.center)
        }
        .padding(Brand.Space.lg)
        .padding(.top, Brand.Space.md)
        .background(Brand.night.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .sheet(item: $sending) { kind in
            ActivitySheet(items: items(kind), completed: completed)
                .presentationDetents([.medium, .large])
        }
    }

    private func items(_ kind: Sending) -> [Any] {
        let image = StoryImageSource(image: story.image, title: story.title)
        return kind == .image ? [image] : [image, story.message]
    }
}

/// Bas des images partagées : invitation à rejoindre BCR et code QR de l'App Store. Aucun badge
/// officiel d'Apple : un texte et le symbole système suffisent.
struct StoryCallToAction: View {
    let message: LocalizedStringKey

    var body: some View {
        HStack(spacing: 28) {
            Image(systemName: "apple.logo")
                .font(.system(size: 64, weight: .semibold))
            VStack(alignment: .leading, spacing: 6) {
                Text("share.cta.title")
                    .font(.system(size: 42, weight: .black))
                    .lineLimit(2).minimumScaleFactor(0.6)
                Text(message)
                    .font(.system(size: 30, weight: .medium))
                    .lineLimit(2).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            if let code = AppLink.qrCode() {
                Image(uiImage: code).interpolation(.none)
            }
        }
        .foregroundStyle(Color.black)
        .padding(.leading, 40)
        .padding(.trailing, 24)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
    }
}

/// Photo ronde d'un joueur sur une image partagée, ou la silhouette.
struct StoryAvatar: View {
    let photo: UIImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let photo {
                Image(uiImage: photo).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.black.opacity(0.3)
                    Image(systemName: "person.fill").resizable().aspectRatio(contentMode: .fit)
                        .padding(size * 0.22).foregroundStyle(Color.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white, lineWidth: 8))
    }
}
