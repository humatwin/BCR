import AVFoundation
import SwiftUI
import UIKit

/// Vidéo d'ouverture : 3 s, 1080 × 1920, sans son (`BCRSplash.mp4`). Elle passe une fois au
/// lancement, par-dessus l'app qui démarre déjà dessous (session et premières lectures en
/// parallèle), puis s'efface en fondu sur sa dernière image, le logo BCR sur fond rouge.
@MainActor
enum SplashVideo {
    static let resource = "BCRSplash"
    static let fileExtension = "mp4"
    /// Filet de sécurité : la vidéo dure 3 s ; si la lecture bloque, l'app s'ouvre quand même.
    static let timeout: TimeInterval = 5
    /// Durée du fondu vers l'app.
    static let fadeOut: Double = 0.35

    static var url: URL? {
        Bundle.main.url(forResource: resource, withExtension: fileExtension)
    }

    /// Faut-il la montrer ? Non si « Réduire les animations » est activé, si le fichier manque,
    /// pendant les tests unitaires, ou en Debug avec `-BCRNoSplash` (captures de contrôle).
    /// Lit seulement les arguments du lancement en cours, jamais UserDefaults.
    static func shouldPlay(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        reduceMotion: Bool = UIAccessibility.isReduceMotionEnabled,
        hasVideo: Bool = url != nil
    ) -> Bool {
        if reduceMotion || !hasVideo { return false }
        if environment["XCTestConfigurationFilePath"] != nil { return false }
        #if DEBUG
        if arguments.contains("-BCRNoSplash") { return false }
        #endif
        return true
    }
}

/// Plein écran noir, vidéo en remplissage (rognée sur les bords en paysage ou sur les écrans
/// moins hauts), muette, sans interrompre la musique de l'utilisateur. Toucher l'écran la passe.
struct SplashVideoView: View {
    let onFinish: () -> Void

    var body: some View {
        ZStack {
            Color.black
            if let url = SplashVideo.url {
                SplashPlayerView(url: url, onFinish: onFinish)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { onFinish() }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "BCR"))
        .accessibilityAddTraits(.isImage)
        .statusBarHidden(true)
    }
}

private struct SplashPlayerView: UIViewRepresentable {
    let url: URL
    let onFinish: () -> Void

    func makeUIView(context: Context) -> PlayerView {
        // Ambiant : la vidéo n'a pas de son et ne doit pas couper une musique en cours.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .pause // garde la dernière image (logo) pendant le fondu
        player.preventsDisplaySleepDuringVideoPlayback = false

        let view = PlayerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        context.coordinator.observe(item: item, player: player)
        player.play()
        return view
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {}

    static func dismantleUIView(_ uiView: PlayerView, coordinator: Coordinator) {
        uiView.playerLayer.player?.pause()
        uiView.playerLayer.player = nil
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    @MainActor
    final class Coordinator {
        private let onFinish: () -> Void
        private var tokens: [NSObjectProtocol] = []
        private var status: NSKeyValueObservation?
        private var timeout: Task<Void, Never>?
        private var finished = false

        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        func observe(item: AVPlayerItem, player: AVPlayer) {
            let center = NotificationCenter.default
            for name in [AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.failedToPlayToEndTimeNotification] {
                tokens.append(center.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.finish() }
                })
            }
            status = item.observe(\.status) { [weak self] item, _ in
                guard item.status == .failed else { return }
                Task { @MainActor in self?.finish() }
            }
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(SplashVideo.timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.finish()
            }
        }

        func finish() {
            guard !finished else { return }
            finished = true
            stop()
            onFinish()
        }

        func stop() {
            tokens.forEach { NotificationCenter.default.removeObserver($0) }
            tokens.removeAll()
            status?.invalidate()
            status = nil
            timeout?.cancel()
            timeout = nil
        }
    }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
