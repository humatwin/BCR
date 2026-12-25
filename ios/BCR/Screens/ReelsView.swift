import AVFoundation
import SwiftUI
import UIKit

/// Seul le fil public décide des vidéos diffusables.
struct Reel: Identifiable, Hashable {
    let id: Int
    let highlight: PublishedHighlight?
    static let placeholders = (0..<4).map { Reel(id: $0, highlight: nil) }
}

/// Affiches déjà décodées, pour les montrer dès la première image de l'écran.
@MainActor
private enum HighlightImages {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    static func now(_ clip: String) -> UIImage? {
        if let image = memory.object(forKey: clip as NSString) { return image }
        guard let file = HighlightStore.shared.cached(clip, .poster),
              let image = UIImage(contentsOfFile: file.path) else { return nil }
        memory.setObject(image, forKey: clip as NSString)
        return image
    }
}

/// Affiche d'un moment fort, gardée sur l'iPhone.
private struct HighlightImage: View {
    let clip: String
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image = image ?? HighlightImages.now(clip) { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: clip) {
                guard (try? await HighlightStore.shared.load(clip, .poster)) != nil else { return }
                image = HighlightImages.now(clip)
            }
    }
}

struct HighlightPoster: View {
    let item: PublishedHighlight

    var body: some View {
        ZStack {
            Brand.heroGradient
            HighlightImage(clip: item.id)
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            Image(systemName: "play.circle.fill").font(.largeTitle)
            VStack {
                Spacer()
                Text(verbatim: item.title.text)
                    .font(.caption.bold()).lineLimit(3)
                    .frame(width: 108, alignment: .leading).padding(.bottom, Brand.Space.md)
            }
        }
        .foregroundStyle(Brand.white)
        .frame(width: 132, height: 235)
        .clipShape(RoundedRectangle(cornerRadius: Brand.radius))
    }
}

/// Lecteur plein écran façon Reels : une vidéo par écran, glisser vers le haut pour la suivante,
/// vers le bas pour la précédente, toucher pour mettre en pause.
struct ReelsViewer: View {
    let reels: [Reel]
    @State private var index: Int
    @Environment(\.dismiss) private var dismiss

    init(reels: [Reel], start: Int) {
        self.reels = reels
        _index = State(initialValue: min(max(start, 0), max(reels.count - 1, 0)))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Brand.night.ignoresSafeArea()
            VerticalPager(count: reels.count, index: $index) { position, active in
                ReelPage(reel: reels[position], position: position, count: reels.count, active: active,
                         current: reels[index].highlight?.id)
            }
            .ignoresSafeArea()
            .task(id: index) { await prepareNext() }

            HStack {
                Text("home.reels")
                    .font(Brand.TypeStyle.sectionDisplay)
                    .textCase(.uppercase)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("reels.close"))
            }
            .foregroundStyle(Brand.white)
            .padding(.horizontal, Brand.Space.lg)
            .padding(.top, Brand.Space.sm)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    /// Garder deux vidéos d'avance, comme la personne fait défiler vers le haut.
    private func prepareNext() async {
        let next = reels.dropFirst(index + 1).prefix(2).compactMap(\.highlight?.id)
        await HighlightTiming.letCurrentStart(reels[index].highlight?.id)
        guard !Task.isCancelled else { return }
        await HighlightStore.shared.prefetch(next, network: .saver)
    }
}

private enum HighlightTiming {
    /// Une vidéo encore en lecture directe garde le réseau pour elle au départ.
    static func letCurrentStart(_ clip: String?) async {
        guard let clip, !HighlightStore.shared.has(clip, .clip) else { return }
        try? await Task.sleep(for: .seconds(1))
    }
}

/// Pile verticale paginée, compatible iOS 16. Seuls l'écran visible et ses voisins sont créés,
/// pour qu'une vidéo ne soit chargée qu'au moment où elle peut apparaître.
struct VerticalPager<Page: View>: View {
    let count: Int
    @Binding var index: Int
    @ViewBuilder let page: (_ position: Int, _ active: Bool) -> Page

    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack {
                ForEach(visible, id: \.self) { position in
                    page(position, position == index)
                        .frame(width: geometry.size.width, height: height)
                        .offset(y: CGFloat(position - index) * height + resisted(drag))
                        .transition(.identity)
                        .accessibilityHidden(position != index)
                }
            }
            .animation(reduceMotion ? nil : .interactiveSpring(response: 0.38, dampingFraction: 0.88), value: index)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .updating($drag) { value, state, _ in state = value.translation.height }
                    .onEnded { value in
                        let travel = value.translation.height
                        let predicted = value.predictedEndTranslation.height
                        if (travel < -height * 0.18 || predicted < -height * 0.5), index < count - 1 {
                            index += 1
                        } else if (travel > height * 0.18 || predicted > height * 0.5), index > 0 {
                            index -= 1
                        }
                    }
            )
            .accessibilityScrollAction { edge in
                switch edge {
                case .bottom where index < count - 1: index += 1
                case .top where index > 0: index -= 1
                default: break
                }
            }
        }
    }

    private var visible: [Int] {
        guard count > 0 else { return [] }
        return Array(max(0, index - 1)...min(count - 1, index + 1))
    }

    /// Résistance au-delà du premier et du dernier écran.
    private func resisted(_ offset: CGFloat) -> CGFloat {
        let atEdge = (index == 0 && offset > 0) || (index == count - 1 && offset < 0)
        return atEdge ? offset / 3 : offset
    }
}

/// Un écran du lecteur : la vidéo si elle existe, sinon un emplacement BCR « à venir ».
private struct ReelPage: View {
    let reel: Reel
    let position: Int
    let count: Int
    let active: Bool
    /// Vidéo à l'écran, qui passe avant ses voisines.
    let current: String?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let item = reel.highlight {
                SignedHighlightVideo(clip: item.id, active: active, current: current)
            } else {
                placeholder
            }
            LinearGradient(colors: [.clear, Brand.night.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                if let item = reel.highlight {
                    Text(verbatim: item.title.text).font(.headline)
                    if let caption = item.caption { Text(verbatim: caption).font(.callout) }
                } else {
                    Text("reels.placeholder.title")
                        .font(Brand.TypeStyle.screenDisplay)
                        .textCase(.uppercase)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("reels.placeholder.body")
                        .font(.callout)
                        .foregroundStyle(Brand.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Brand.Space.sm) {
                    if position < count - 1 {
                        Label("reels.next", systemImage: "chevron.up")
                    }
                    Spacer()
                    Text(verbatim: "\(position + 1) / \(count)")
                        .monospacedDigit()
                }
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
                .padding(.top, Brand.Space.sm)
            }
            .foregroundStyle(Brand.white)
            .padding(.horizontal, Brand.Space.lg)
            .padding(.bottom, 48)
            .allowsHitTesting(false)
        }
        .clipped()
        .accessibilityElement(children: .combine)
    }

    private var placeholder: some View {
        ZStack {
            Brand.heroGradient
            BCRCourtMotif(opacity: 0.1, width: 320).offset(x: 80, y: -60)
            Image(systemName: "play.fill")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Brand.white.opacity(0.9))
                .frame(width: 88, height: 88)
                .background(Brand.white.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
        }
    }
}

/// Vidéo d'un moment fort : depuis l'iPhone si elle y est déjà, sinon en lecture directe pendant
/// qu'une copie est gardée pour la prochaine fois. L'affiche reste visible jusqu'à la première image.
private struct SignedHighlightVideo: View {
    let clip: String
    let active: Bool
    let current: String?
    @State private var url: URL?
    @State private var signedAt = Date.distantPast
    @State private var failed = false
    @State private var attempt = 0
    @State private var started = false
    /// Attente assez longue pour mériter une roue. Avant, l'affiche suffit.
    @State private var slow = false

    private struct Load: Hashable {
        let active: Bool
        let attempt: Int
    }

    var body: some View {
        ZStack {
            Brand.night
            HighlightImage(clip: clip)
            if let url {
                ReelVideo(clip: clip, url: url, active: active, started: $started).id(url)
            }
            if failed {
                VStack {
                    Text("highlights.unavailable")
                    Button("retry") { attempt += 1 }
                }
                .padding(Brand.Space.lg)
                .background(Brand.night.opacity(0.7), in: RoundedRectangle(cornerRadius: Brand.radius))
            } else if waiting && slow {
                ProgressView().tint(Brand.white)
            }
        }
        .task(id: Load(active: active, attempt: attempt)) { await prepare() }
        .task(id: waiting) {
            slow = false
            guard waiting else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { slow = true }
        }
        .task(id: started) {
            // La lecture a démarré : garder une copie sans ralentir le départ.
            guard started, url?.isFileURL == false else { return }
            _ = try? await HighlightStore.shared.load(clip, .clip)
        }
    }

    private var waiting: Bool { active && !started }

    private func prepare() async {
        failed = false
        if let file = HighlightStore.shared.cached(clip, .clip) {
            show(file)
            return
        }
        guard active else {
            // Vidéo voisine : la préparer, lecteur compris, après celle à l'écran.
            await HighlightTiming.letCurrentStart(current)
            guard !Task.isCancelled,
                  let file = try? await HighlightStore.shared.load(clip, .clip, network: .saver),
                  !Task.isCancelled else { return }
            show(file)
            return
        }
        // Un lien dure 60 secondes : le garder s'il est encore bon, sinon en demander un autre.
        if url != nil, Date().timeIntervalSince(signedAt) < 45 { return }
        // Une coupure brève se répare seule avant d'afficher une erreur.
        for pause in [0.5, 1.5, nil] as [Double?] {
            if let signed = try? await HighlightMedia.signedURL(clip) {
                guard !Task.isCancelled else { return }
                signedAt = Date()
                show(signed)
                return
            }
            guard !Task.isCancelled else { return }
            guard let pause else { break }
            try? await Task.sleep(for: .seconds(pause))
        }
        if !Task.isCancelled { failed = true }
    }

    private func show(_ new: URL) {
        guard url != new else { return }
        started = false
        url = new
    }
}

/// Vidéo en boucle, plein cadre, sans commandes. Lecture seulement quand l'écran est visible ;
/// un toucher met en pause ou relance.
private struct ReelVideo: View {
    let url: URL
    let active: Bool
    @Binding var started: Bool
    @StateObject private var playback: ReelPlayback
    @State private var paused = false

    init(clip: String, url: URL, active: Bool, started: Binding<Bool>) {
        self.url = url
        self.active = active
        _started = started
        _playback = StateObject(wrappedValue: ReelPlayers.shared.take(clip) ?? ReelPlayback())
    }

    var body: some View {
        PlayerLayerView(player: playback.player)
            .contentShape(Rectangle())
            .onTapGesture { paused.toggle() }
            .overlay {
                if paused {
                    Image(systemName: "play.fill")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Brand.white.opacity(0.9))
                        .frame(width: 88, height: 88)
                        .background(Brand.night.opacity(0.35), in: Circle())
                        .allowsHitTesting(false)
                }
            }
            .onAppear { playback.load(url) }
            .onReceive(playback.$started) { if $0 { started = true } }
            .onChange(of: active) { update() }
            .onChange(of: paused) { update() }
            .task { update() }
            .onDisappear { playback.player.pause() }
    }

    private func update() {
        if active && !paused { playback.player.play() } else { playback.player.pause() }
    }
}

/// Lecteur préparé avant le toucher, pour le premier moment fort de l'accueil. Un seul à la fois,
/// et rien sans fichier local : aucune donnée n'est téléchargée ici.
@MainActor
final class ReelPlayers {
    static let shared = ReelPlayers()
    private var ready: (clip: String, playback: ReelPlayback)?

    private init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ReelPlayers.shared.ready = nil }
        }
    }

    func prepare(_ clip: String) {
        guard ready?.clip != clip, let file = HighlightStore.shared.cached(clip, .clip) else { return }
        let playback = ReelPlayback()
        playback.load(file)
        ready = (clip, playback)
    }

    fileprivate func take(_ clip: String) -> ReelPlayback? {
        guard let ready, ready.clip == clip else { return nil }
        self.ready = nil
        return ready.playback
    }
}

@MainActor
private final class ReelPlayback: ObservableObject {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var loaded: URL?
    private var status: NSKeyValueObservation?
    /// Vrai dès que l'image avance pour la première fois.
    @Published private(set) var started = false

    func load(_ url: URL) {
        guard loaded != url else { return }
        loaded = url
        player.isMuted = false
        // Un fichier local n'a rien à attendre : démarrer aussitôt.
        player.automaticallyWaitsToMinimizeStalling = !url.isFileURL
        status = player.observe(\.timeControlStatus) { [weak self] player, _ in
            guard player.timeControlStatus == .playing else { return }
            Task { @MainActor in self?.started = true }
        }
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    }
}

/// Couche AVPlayer sans commandes système. Plein cadre par défaut (comme un Reel) ; le
/// spectateur d'un direct voit l'image entière (`.resizeAspect`).
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspectFill

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.videoGravity = gravity
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
        if view.playerLayer.videoGravity != gravity { view.playerLayer.videoGravity = gravity }
    }

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
