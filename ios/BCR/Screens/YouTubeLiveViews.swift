import AVFoundation
import SwiftUI
import WebKit

// Live YouTube de BCR (migration 40) : notification en haut de l'accueil, puis écran du live
// avec le lecteur YouTube et le score. Le tableau de score à l'antenne est déjà dans la vidéo
// (OBS) : le bloc de score sous l'image n'est qu'un résumé lisible et accessible.

// MARK: Lecteur

/// Lecteur YouTube intégré. L'identifiant est validé avant d'entrer dans la page ; les liens
/// qui sortent du lecteur s'ouvrent dans Safari au lieu de remplacer l'image.
struct YouTubePlayer: UIViewRepresentable {
    enum Phase { case connecting, ready, failed }

    let videoID: String
    @Binding var phase: Phase

    /// Identifie l'app auprès de YouTube : `https://<identifiant du paquet>`.
    private static var origin: String {
        "https://" + (Bundle.main.bundleIdentifier ?? "ca.bcrapp.designpreview").lowercased()
    }

    func makeCoordinator() -> Coordinator { Coordinator(phase: $phase) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.navigationDelegate = context.coordinator
        context.coordinator.baseURL = URL(string: Self.origin)
        load(videoID, in: view, context: context)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        // Les mises à jour du score ne rechargent pas la vidéo.
        guard context.coordinator.loaded != videoID else { return }
        load(videoID, in: view, context: context)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
    }

    private func load(_ id: String, in view: WKWebView, context: Context) {
        guard let url = YouTubeEmbed.playerURL(videoID: id, origin: Self.origin) else { return }
        let source = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000}iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style>
        </head><body><iframe src="\(source)" allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
        allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """
        context.coordinator.loaded = id
        context.coordinator.phase = $phase
        DispatchQueue.main.async { phase = .connecting }
        view.loadHTMLString(html, baseURL: context.coordinator.baseURL)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loaded: String?
        var baseURL: URL?
        var phase: Binding<Phase>

        init(phase: Binding<Phase>) { self.phase = phase }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { phase.wrappedValue = .ready }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            phase.wrappedValue = .failed
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            phase.wrappedValue = .failed
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            if url == baseURL || url.scheme == "about" || YouTubeEmbed.isPlayerHost(url.host) {
                return decisionHandler(.allow)
            }
            if action.navigationType == .linkActivated, url.scheme == "https" {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}

// MARK: Notification de l'accueil

/// Bannière en haut de l'accueil : « En direct » seulement quand l'administrateur a passé le live
/// en direct, « À venir » tant qu'il est programmé. Un toucher ouvre le live ; « Masquer » la
/// retire pour ce live.
struct YouTubeLiveBanner: View {
    let live: YouTubeLive
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            Button(action: open) {
                HStack(spacing: Brand.Space.md) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.white)
                        BCRMark(color: Brand.action).padding(6)
                    }
                    .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        if live.isOnAir {
                            LiveBadge(compact: true)
                        } else {
                            Text("live.upcoming")
                                .textCase(.uppercase)
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(Brand.soft)
                        }
                        Text(verbatim: live.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(verbatim: "\(live.playerA) – \(live.playerB)")
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                            .lineLimit(1)
                    }
                    Spacer(minLength: Brand.Space.xs)
                    Image(systemName: "play.fill")
                        .font(.footnote.weight(.heavy))
                        .frame(width: 34, height: 34)
                        .background(Brand.action, in: Circle())
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(live.isOnAir ? "live.banner \(live.title)" : "live.upcoming.banner \(live.title)"))
            .accessibilityHint(Text("live.watch"))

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
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Brand.action.opacity(live.isOnAir ? 0.55 : 0.25)))
        .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
        .padding(.horizontal, Brand.Space.md)
        .padding(.top, Brand.Space.xs)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: Écran du live

/// Le live en plein écran : lecteur YouTube, titre et résumé du score. Relit le live toutes les
/// quinze secondes ; quand l'administrateur le termine, la vidéo est retirée et un message le dit.
struct YouTubeLiveView: View {
    let initial: YouTubeLive
    @ObservedObject private var directory = LiveDirectory.shared
    @Environment(\.dismiss) private var dismiss
    @State private var phase = YouTubePlayer.Phase.connecting

    private var live: YouTubeLive? { directory.youtube?.id == initial.id ? directory.youtube : nil }

    var body: some View {
        ZStack {
            Brand.night.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                if let live, let id = live.videoID {
                    YouTubePlayer(videoID: id, phase: $phase)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay {
                            switch phase {
                            case .connecting:
                                VStack(spacing: Brand.Space.sm) {
                                    ProgressView().tint(Brand.white)
                                    Text("live.loading").font(Brand.TypeStyle.caption)
                                }
                                .foregroundStyle(Brand.white.opacity(0.85))
                                .allowsHitTesting(false)
                            case .failed:
                                Label("live.failed", systemImage: "wifi.exclamationmark")
                                    .font(Brand.TypeStyle.caption)
                                    .foregroundStyle(Brand.white.opacity(0.85))
                                    .padding(Brand.Space.lg)
                                    .multilineTextAlignment(.center)
                            case .ready:
                                EmptyView()
                            }
                        }
                        .accessibilityLabel(Text(verbatim: live.title))
                    if live.board { ScoreSummary(live: live).padding(Brand.Space.lg) }
                    Spacer(minLength: 0)
                } else {
                    Spacer()
                    Label("live.ended", systemImage: "checkmark.circle")
                        .font(Brand.TypeStyle.label)
                        .foregroundStyle(Brand.white.opacity(0.85))
                    Spacer()
                }
            }
            .foregroundStyle(Brand.white)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            // Le son du live joue même si le téléphone est en mode silencieux.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                await directory.refreshYouTube()
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Brand.Space.md) {
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                if live?.isOnAir == true {
                    LiveBadge()
                } else if live != nil {
                    Text("live.upcoming")
                        .textCase(.uppercase)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Brand.soft)
                }
                Text(verbatim: live?.title ?? initial.title)
                    .font(.headline)
                    .lineLimit(2)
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
        .padding(.vertical, Brand.Space.sm)
    }
}

/// Résumé du score sous la vidéo : manches gagnées, points de la manche et joueur au service.
private struct ScoreSummary: View {
    let live: YouTubeLive

    var body: some View {
        VStack(spacing: Brand.Space.sm) {
            row(name: live.playerA, games: live.gamesA, points: live.scoreA, serving: live.server == "a")
            Divider().overlay(Brand.hairline)
            row(name: live.playerB, games: live.gamesB, points: live.scoreB, serving: live.server == "b")
        }
        .padding(Brand.Space.md)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Brand.hairline))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    private func row(name: String, games: Int, points: Int, serving: Bool) -> some View {
        HStack(spacing: Brand.Space.md) {
            Image(systemName: "circle.fill")
                .font(.system(size: 8))
                .foregroundStyle(Brand.action)
                .opacity(serving ? 1 : 0)
                .accessibilityHidden(true)
            Text(verbatim: name).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            Spacer()
            Text(verbatim: "\(games)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Brand.soft)
                .frame(minWidth: 28)
            Text(verbatim: "\(points)")
                .font(.title2.weight(.heavy).monospacedDigit())
                .frame(minWidth: 44, alignment: .trailing)
        }
    }

    private var spoken: String {
        let games = String(localized: "live.games"), points = String(localized: "live.points")
        return "\(live.playerA) \(live.gamesA) – \(live.gamesB) \(live.playerB), \(games). "
            + "\(live.scoreA) – \(live.scoreB) \(points)."
    }
}
