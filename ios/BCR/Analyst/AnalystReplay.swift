import AVFoundation
import PhotosUI
import SwiftUI

/// Toute la relecture, y compris en plein écran, utilise le même AVPlayer.
enum AnalystTimeline {
    static func bounded(_ seconds: Double, duration: Double) -> Double {
        guard seconds.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(max(0, seconds), duration)
    }

    static func matches(_ seconds: Double, duration: Double) -> Bool {
        seconds.isFinite && seconds >= 2 && abs(seconds - duration) < 0.08
    }

    static func time(_ seconds: Double, duration: Double) -> String {
        let t = Int(bounded(seconds, duration: duration))
        return duration >= 3600 ? String(format: "%d:%02d:%02d", t/3600, t/60 % 60, t%60)
                                : String(format: "%02d:%02d", t/60, t%60)
    }
}

struct AnalystReplay: View {
    let player: AVPlayer
    let duration: Double
    let expanded: Bool
    let dots: [ShuttleDot]
    let resize: () -> Void

    @State private var position = 0.0
    @State private var playing = false
    @State private var scrubbing = false
    @State private var resume = false
    @State private var failed = false
    @State private var showControls = true
    @State private var interaction = 0
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var visible: Bool { showControls || !playing || scrubbing || voiceOver }
    private var atEnd: Bool { position >= duration - 0.04 }
    private func time(_ t: Double) -> String { AnalystTimeline.time(t, duration: duration) }

    var body: some View {
        ZStack {
            Brand.night.ignoresSafeArea()
            PlayerLayerView(player: player, gravity: .resizeAspect)
                .overlay {
                    if !dots.isEmpty {
                        ShuttleTrail(player: player, dots: dots)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .ignoresSafeArea(edges: expanded ? .all : [])
                .accessibilityHidden(true)
            Color.clear.contentShape(Rectangle()).onTapGesture {
                showControls.toggle()
                interaction += 1
            }.accessibilityHidden(true)
            if failed {
                Label("analyst.replay.failed", systemImage: "exclamationmark.triangle")
                    .font(.callout).padding()
            } else if visible {
                VStack(spacing: 0) {
                    if expanded {
                        HStack(spacing: Brand.Space.sm) {
                            AnalystMediaTools(player: player)
                            Spacer()
                            resizeButton
                        }.padding(.horizontal, Brand.Space.md)
                    }
                    Spacer(minLength: 0)
                    timeline
                }
                transport
            }
            if failed && expanded {
                VStack { HStack { Spacer(); resizeButton }; Spacer() }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Brand.white)
        .task {
            while !Task.isCancelled {
                let active = player.timeControlStatus != .paused
                if active != playing {
                    playing = active
                    showControls = true
                    interaction += 1
                }
                if !scrubbing {
                    position = AnalystTimeline.bounded(player.currentTime().seconds, duration: duration)
                }
                failed = player.currentItem?.status == .failed
                try? await Task.sleep(for: .milliseconds(active ? 120 : 300))
            }
        }
        .task(id: interaction) {
            guard playing, showControls, !scrubbing else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { showControls = false }
        }
        .accessibilityAction(.escape) { if expanded { resize() } }
    }

    private var transport: some View {
        HStack(spacing: Brand.Space.xl) {
            jump(-5)
            Button {
                if playing {
                    player.pause()
                } else {
                    if atEnd { seek(0) }
                    player.play()
                }
                interaction += 1
            } label: {
                Image(systemName: playing ? "pause.fill" : (atEnd ? "arrow.counterclockwise" : "play.fill"))
                    .font(.title2.bold()).frame(width: 58, height: 58)
                    .background(Brand.night.opacity(0.68), in: Circle())
                    .overlay(Circle().strokeBorder(Brand.white.opacity(0.4)))
            }
            .accessibilityIdentifier("analyst.playPause")
            .accessibilityLabel(playing ? Text("analyst.replay.pause") :
                (atEnd ? Text("analyst.replay.restart") : Text("analyst.replay.play")))
            jump(5)
        }
    }

    private func jump(_ offset: Double) -> some View {
        Button { seek(position + offset) } label: {
            Image(systemName: offset > 0 ? "goforward.5" : "gobackward.5")
                .font(.title3.weight(.semibold)).frame(width: 44, height: 44)
                .background(Brand.night.opacity(0.54), in: Circle())
        }
        .accessibilityLabel(offset > 0 ? Text("analyst.replay.ahead") : Text("analyst.replay.back"))
    }

    private var resizeButton: some View {
        Button(action: resize) {
            Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.body.bold()).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(expanded ? Text("analyst.replay.collapse") : Text("analyst.replay.expand"))
        .accessibilityIdentifier(expanded ? "analyst.collapse" : "analyst.expand")
    }

    private var timeline: some View {
        HStack(spacing: Brand.Space.sm) {
            Text(time(position)).accessibilityHidden(true)
            Slider(value: Binding(get: { position }, set: { seek($0) }),
                   in: 0...duration, onEditingChanged: { editing in
                if editing {
                    resume = player.timeControlStatus != .paused
                    player.pause()
                } else if resume && !atEnd {
                    player.play()
                }
                scrubbing = editing
                interaction += 1
            })
            .tint(Brand.action)
            .accessibilityLabel("analyst.seek")
            .accessibilityValue(Text("\(time(position)) / \(time(duration))"))
            Text(time(duration)).accessibilityHidden(true)
            if !expanded { resizeButton }
        }
        .font(.caption.monospacedDigit().weight(.semibold))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.leading, Brand.Space.lg)
        .padding(.trailing, expanded ? Brand.Space.lg : Brand.Space.xs)
        .padding(.top, Brand.Space.md)
        .padding(.bottom, expanded ? Brand.Space.md : Brand.Space.xs)
        .background(LinearGradient(colors: [.clear, Brand.night.opacity(0.84)], startPoint: .top, endPoint: .bottom))
    }

    private func seek(_ seconds: Double) {
        let target = AnalystTimeline.bounded(seconds, duration: duration)
        position = target
        interaction += 1
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

/// Les réglages sont portés par le lecteur, même au retour du plein écran.
struct AnalystMediaTools: View {
    let player: AVPlayer
    @State private var muted = false
    @State private var rate: Float = 1

    var body: some View {
        HStack(spacing: 0) {
            Button {
                player.isMuted.toggle()
                muted = player.isMuted
            } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(muted ? Text("analyst.replay.unmute") : Text("analyst.replay.mute"))
            Menu {
                Picker("analyst.replay.speed", selection: Binding(get: { rate }, set: { value in
                    player.defaultRate = value
                    if player.rate > 0 { player.rate = value }
                    rate = value
                })) {
                    ForEach([Float(0.25), 0.5, 0.75, 1, 1.5, 2], id: \.self) { speed in
                        Text(verbatim: speed.formatted() + "×").tag(speed)
                    }
                }
            } label: {
                Text(verbatim: rate.formatted() + "×").font(.subheadline.bold())
                    .frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel("analyst.replay.speed")
             .accessibilityValue(Text(verbatim: rate.formatted() + "×"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Brand.white)
        .onAppear { muted = player.isMuted; rate = player.defaultRate }
    }
}

/// Une réouverture ne lance aucune analyse et ne modifie pas le rapport.
struct AnalystReattach: View {
    let duration: Double
    let attach: (AnalystClip) -> Void
    @State private var selection: PhotosPickerItem?
    @State private var failed = false

    var body: some View {
        let loading = selection != nil
        // Même place et même format que le lecteur : la vidéo suivie est le premier élément du rapport.
        VStack(spacing: Brand.Space.sm) {
            Image(systemName: "scope").font(.title).foregroundStyle(Brand.accent).accessibilityHidden(true)
            Text("analyst.replay.title").font(.headline).multilineTextAlignment(.center)
            PhotosPicker(selection: $selection, matching: .videos, preferredItemEncoding: .current) {
                if !loading {
                    Label("analyst.replay.choose", systemImage: "play.rectangle")
                } else {
                    ProgressView("analyst.wait")
                }
            }.buttonStyle(BCRButtonStyle(.secondary)).disabled(selection != nil)
            Text(failed ? LocalizedStringKey("analyst.replay.mismatch") : "analyst.replay.hint")
                .analystNote().multilineTextAlignment(.center)
        }
        .padding(Brand.Space.lg)
        .frame(maxWidth: .infinity, minHeight: 200)
        .background(Brand.night.overlay { BCRCourtMotif(opacity: 0.08, width: 180) })
        .clipShape(RoundedRectangle(cornerRadius: Brand.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Brand.radius, style: .continuous).strokeBorder(Brand.hairline))
        .foregroundStyle(Brand.white)
        .task(id: selection) {
            guard let selection else { return }
            failed = false
            defer { self.selection = nil }
            do {
                guard let clip = try await selection.loadTransferable(type: AnalystClip.self) else {
                    throw AnalystError.unreadable
                }
                let (_, seconds) = try await AnalystVideo.preview(clip.url)
                try Task.checkCancellation()
                guard AnalystTimeline.matches(seconds, duration: duration) else { throw AnalystError.unreadable }
                attach(clip)
            } catch { failed = !Task.isCancelled }
        }
    }
}
