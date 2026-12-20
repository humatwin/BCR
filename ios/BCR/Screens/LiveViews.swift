import AVFoundation
import SwiftUI

/// Étiquette rouge « En direct » avec un point qui pulse (immobile si l'animation est réduite).
struct LiveBadge: View {
    var compact = false
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Brand.white)
                .frame(width: 6, height: 6)
                .opacity(pulse ? 0.35 : 1)
            Text("live.badge")
                .textCase(.uppercase)
        }
        .font((compact ? Font.caption2 : Font.caption).weight(.heavy))
        .foregroundStyle(Brand.white)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 3 : 4)
        .background(Brand.action, in: Capsule())
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// Lecture d'un flux en direct (HLS). On vérifie l'état toutes les demi-secondes pour afficher
/// « Connexion au direct… » puis, si le flux ne répond pas, « Diffusion indisponible ».
@MainActor
final class LivePlayback: ObservableObject {
    enum Phase { case connecting, playing, failed }

    let player = AVPlayer()
    @Published private(set) var state = Phase.connecting
    private var current: URL?

    func play(_ url: URL, muted: Bool) {
        if current != url {
            current = url
            state = .connecting
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
        }
        player.isMuted = muted
        player.play()
    }

    func pause() { player.pause() }

    func watch() async {
        while !Task.isCancelled {
            if player.currentItem?.status == .failed {
                state = .failed
            } else if player.timeControlStatus == .playing {
                state = .playing
            } else if state != .failed && player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                state = .connecting
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }
}

/// Image du direct avec ses états de connexion et d'échec.
struct LiveVideo: View {
    @ObservedObject var playback: LivePlayback
    var gravity: AVLayerVideoGravity = .resizeAspectFill

    var body: some View {
        ZStack {
            Brand.night
            PlayerLayerView(player: playback.player, gravity: gravity)
            switch playback.state {
            case .connecting:
                VStack(spacing: Brand.Space.sm) {
                    ProgressView().tint(Brand.white)
                    Text("live.loading").font(Brand.TypeStyle.caption)
                }
                .foregroundStyle(Brand.white.opacity(0.85))
            case .failed:
                Label("live.failed", systemImage: "wifi.exclamationmark")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.white.opacity(0.85))
                    .padding(Brand.Space.lg)
                    .multilineTextAlignment(.center)
            case .playing:
                EmptyView()
            }
        }
        .task { await playback.watch() }
    }
}

/// Petite notification en haut de l'accueil quand un direct est en cours. Un toucher ouvre le
/// direct en spectateur ; « Masquer » la retire jusqu'au prochain direct.
struct LiveBanner: View {
    let broadcasts: [LiveBroadcast]
    let open: (LiveBroadcast) -> Void
    let dismiss: () -> Void

    var body: some View {
        if let first = broadcasts.first {
            HStack(spacing: Brand.Space.md) {
                Button { open(first) } label: {
                    HStack(spacing: Brand.Space.md) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.white)
                            BCRMark(color: Brand.action).padding(6)
                        }
                        .frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: Brand.Space.sm) {
                                LiveBadge(compact: true)
                                if broadcasts.count > 1 {
                                    Text("live.count \(broadcasts.count)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Brand.soft)
                                }
                            }
                            Text(verbatim: first.event.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            if let court = first.court {
                                Text(verbatim: court)
                                    .font(Brand.TypeStyle.caption)
                                    .foregroundStyle(Brand.soft)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: Brand.Space.xs)
                        // « Regarder » : pastille ronde pour laisser la largeur au nom du tournoi.
                        Image(systemName: "play.fill")
                            .font(.footnote.weight(.heavy))
                            .frame(width: 34, height: 34)
                            .background(Brand.action, in: Circle())
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("live.banner \(first.event.title)"))
                .accessibilityHint(Text("live.join"))

                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.soft)
                        .frame(width: 32, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("live.dismiss"))
            }
            .foregroundStyle(Brand.white)
            .padding(.leading, Brand.Space.sm)
            .padding(.trailing, Brand.Space.xs)
            .padding(.vertical, Brand.Space.sm)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Brand.action.opacity(0.55)))
            .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
            .padding(.horizontal, Brand.Space.md)
            .padding(.top, Brand.Space.xs)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Direct dominant en tête de la fiche d'un tournoi : image pleine largeur en lecture muette,
/// choix du terrain s'il y en a plusieurs, puis « Rejoindre en spectateur » (plein écran, son).
struct LiveStage: View {
    let broadcasts: [LiveBroadcast]
    /// Faux pendant que le spectateur regarde en plein écran : l'image en tête se met en pause.
    let visible: Bool
    let join: (LiveBroadcast) -> Void

    @State private var selected: String?
    @StateObject private var playback = LivePlayback()

    private var current: LiveBroadcast? {
        broadcasts.first { $0.id == selected } ?? broadcasts.first
    }

    var body: some View {
        if let current {
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                Button { join(current) } label: {
                    LiveVideo(playback: playback)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .overlay(alignment: .topLeading) {
                            HStack(spacing: Brand.Space.sm) {
                                LiveBadge()
                                if let court = current.court {
                                    Text(verbatim: court)
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, Brand.Space.sm)
                                        .padding(.vertical, 4)
                                        .background(.ultraThinMaterial, in: Capsule())
                                }
                            }
                            .padding(Brand.Space.md)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.footnote.weight(.bold))
                                .frame(width: 36, height: 36)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(Brand.Space.md)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(Brand.white)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("live.banner \(current.event.title)"))
                .accessibilityHint(Text("live.join"))

                if broadcasts.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: Brand.Space.sm) {
                            ForEach(broadcasts) { item in
                                BCRPill(label: Text(verbatim: item.court ?? item.event.title),
                                        active: item.id == current.id) { selected = item.id }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }

                Button { join(current) } label: {
                    Label("live.join", systemImage: "play.fill")
                        .font(Brand.TypeStyle.label)
                        .foregroundStyle(Brand.white)
                        .frame(maxWidth: .infinity, minHeight: Brand.hitSize)
                        .background(Brand.action, in: RoundedRectangle(cornerRadius: Brand.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .onAppear { update() }
            .onDisappear { playback.pause() }
            .onValueChange(of: visible) { _ in update() }
            .onValueChange(of: selected) { _ in update() }
        }
    }

    private func update() {
        guard let current else { return }
        if visible { playback.play(current.playbackURL, muted: true) } else { playback.pause() }
    }
}

/// Le direct en plein écran, avec le son, comme spectateur. Image entière (aucun recadrage),
/// changement de terrain s'il y a plusieurs directs dans le tournoi.
struct LiveSpectatorView: View {
    let broadcasts: [LiveBroadcast]
    @State private var currentID: String
    @State private var muted = false
    @StateObject private var playback = LivePlayback()
    @Environment(\.dismiss) private var dismiss

    init(broadcasts: [LiveBroadcast], start: LiveBroadcast) {
        self.broadcasts = broadcasts.isEmpty ? [start] : broadcasts
        _currentID = State(initialValue: start.id)
    }

    private var current: LiveBroadcast {
        broadcasts.first { $0.id == currentID } ?? broadcasts[0]
    }

    var body: some View {
        ZStack {
            Brand.night.ignoresSafeArea()
            LiveVideo(playback: playback, gravity: .resizeAspect)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: Brand.Space.md) {
                    VStack(alignment: .leading, spacing: Brand.Space.xs) {
                        HStack(spacing: Brand.Space.sm) {
                            LiveBadge()
                            Label("live.spectator", systemImage: "eye")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Brand.white.opacity(0.85))
                        }
                        Text(verbatim: current.event.title)
                            .font(.headline)
                            .lineLimit(2)
                        if let court = current.court {
                            Text(verbatim: court)
                                .font(Brand.TypeStyle.caption)
                                .foregroundStyle(Brand.soft)
                        }
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.headline.weight(.bold))
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("live.close"))
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.top, Brand.Space.sm)

                Spacer()

                HStack(spacing: Brand.Space.sm) {
                    if broadcasts.count > 1 {
                        ScrollView(.horizontal) {
                            HStack(spacing: Brand.Space.sm) {
                                ForEach(broadcasts) { item in
                                    BCRPill(label: Text(verbatim: item.court ?? item.event.title),
                                            active: item.id == current.id) { currentID = item.id }
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    } else {
                        Spacer()
                    }
                    Button { muted.toggle() } label: {
                        Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(LocalizedStringKey(muted ? "live.sound.on" : "live.sound.off")))
                }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.bottom, Brand.Space.lg)
            }
            .foregroundStyle(Brand.white)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            // Le son du direct joue même si le téléphone est en mode silencieux.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            update()
        }
        .onDisappear { playback.pause() }
        .onValueChange(of: currentID) { _ in update() }
        .onValueChange(of: muted) { _ in update() }
    }

    private func update() {
        playback.play(current.playbackURL, muted: muted)
    }
}
