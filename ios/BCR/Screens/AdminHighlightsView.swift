import AVKit
import PhotosUI
import SwiftUI

struct AdminHighlightsView: View {
    @ObservedObject private var account = AccountStore.shared
    @State private var items: [AdminHighlight] = []
    @State private var busy = false
    @State private var creating = false
    @State private var failure: String?
    @State private var pending: (AdminHighlight, AdminHighlight.Review)?
    @State private var editing: AdminHighlight?
    @State private var deleting: AdminHighlight?
    @State private var publishing: AdminHighlight?
    @State private var preview: WebPage?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Brand.Space.lg) {
                Button { creating = true } label: {
                    Label("highlights.add", systemImage: "plus")
                }
                .buttonStyle(BCRButtonStyle(.important))
                Text("highlights.rule").font(.callout).foregroundStyle(Brand.soft)
                if busy { BCRLoading() }
                if let failure {
                    BCRErrorState(message: failure) { Task { await load() } }
                }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: Brand.Space.sm) {
                        Text(verbatim: item.title.text ?? "").font(.headline)
                        if let caption = item.caption { Text(verbatim: caption) }
                        Text(LocalizedStringKey("highlights.status." + item.status.rawValue))
                            .font(.subheadline).foregroundStyle(Brand.soft)
                        if item.status == .consent {
                            Button("highlights.publish") { publishing = item }
                                .buttonStyle(BCRButtonStyle(.important))
                        }
                        HStack {
                            if HighlightMedia.base != nil && item.waiting != "clip" {
                                Button("announcement.preview") {
                                    Task {
                                        do { preview = try await WebPage(url: HighlightMedia.signedURL(item.id, admin: true)) }
                                        catch { failure = BCRError.from(error).text }
                                    }
                                }
                            }
                            Spacer()
                            Menu {
                                if let code = item.kind?.code, HighlightKind(rawValue: code) != nil {
                                    Button("highlights.edit") { editing = item }
                                }
                                ForEach(item.actions, id: \.self) { action in
                                    Button(LocalizedStringKey("highlights." + action.rawValue)) { pending = (item, action) }
                                }
                                Button("highlights.delete", role: .destructive) { deleting = item }
                            } label: {
                                Label("highlights.manage", systemImage: "ellipsis.circle")
                                    .frame(minHeight: Brand.hitSize)
                            }
                        }
                    }
                    .padding(Brand.Space.lg)
                    .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
                }
            }
            .padding(Brand.Space.lg)
            .disabled(busy || !account.isAdmin)
        }
        .bcrPushedScreen("home.reels")
        .refreshable { await load() }
        .task { await load() }
        .sheet(isPresented: $creating, onDismiss: { Task { await load() } }) {
            HighlightEditor(existing: Set(items.map(\.id)))
        }
        .sheet(item: $editing, onDismiss: { Task { await load() } }) { item in
            HighlightEditor(existing: [], original: item)
        }
        .alert("highlights.deleteTitle", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button("highlights.delete", role: .destructive) { Task { await load(removal: item) } }
            Button("action.cancel", role: .cancel) {}
        } message: { item in
            Text(verbatim: [item.title.text, item.caption].compactMap { $0 }.joined(separator: "\n")) + Text("\n\n") + Text("highlights.deleteWarning")
        }
        .sheet(item: $preview) { HighlightPreview(url: $0.url) }
        .alert("highlights.publish", isPresented: Binding(
            get: { publishing != nil }, set: { if !$0 { publishing = nil } }
        ), presenting: publishing) { item in
            Button("highlights.confirm") { Task { await load(publication: item) } }
            Button("action.cancel", role: .cancel) {}
        } message: { item in
            Text(verbatim: item.title.text ?? "") + Text("\n\n") + Text("highlights.rights")
        }
        .confirmationDialog(Text(verbatim: pending?.0.title.text ?? ""),
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            if let (item, action) = pending {
                Button(LocalizedStringKey("highlights." + action.rawValue),
                       role: action == .discard ? .destructive : nil) {
                    Task { await load(review: (item, action)) }
                }
            }
        }
    }

    private func load(review: (AdminHighlight, AdminHighlight.Review)? = nil, publication: AdminHighlight? = nil, removal: AdminHighlight? = nil) async {
        guard account.isAdmin, !busy else { return }
        busy = true
        defer { busy = false }
        failure = nil
        do {
            if let removal { try await HighlightMedia.deleteConfirmed(removal) }
            if let publication { try await HighlightService.publishAfterRightsConfirmation(publication) }
            if let (item, action) = review { try await HighlightService.review(item, action: action) }
            items = try await HighlightService.list("bcr_admin_highlights_v1", params: ["p_state": "all"])
        } catch is CancellationError {
        } catch { failure = BCRError.from(error).text }
    }
}

private struct HighlightPreview: View {
    @State private var player: AVPlayer
    init(url: URL) { _player = State(initialValue: AVPlayer(url: url)) }
    var body: some View {
        VideoPlayer(player: player).onDisappear { player.pause() }
    }
}

private struct HighlightEditor: View {
    let existing: Set<String>
    let original: AdminHighlight?

    init(existing: Set<String>, original: AdminHighlight? = nil) {
        self.existing = existing
        self.original = original
        if let original, let code = original.kind?.code, let kind = HighlightKind(rawValue: code) {
            _draft = State(initialValue: HighlightDraft(clip: original.id, kind: kind, caption: original.caption ?? ""))
        }
    }
    @Environment(\.dismiss) private var dismiss
    @State private var draft = HighlightDraft()
    @State private var clips: [HighlightClip] = []
    @State private var recordings: [String: HighlightRecording] = [:]
    @State private var local = true
    @State private var selection: PhotosPickerItem?
    @State private var file: AnalystClip?
    @State private var event: EventTitle?
    @State private var busy = false
    @State private var failure: String?
    @State private var remotePreview: URL?
    @State private var loadingClips = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let original {
                        Text(verbatim: original.title.text ?? "")
                        if original.visible { Text("highlights.liveEdit").font(.footnote) }
                    } else {
                        Picker("highlights.source", selection: $local) {
                            Text("highlights.photos").tag(true)
                            Text("highlights.clips").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: local) {
                            draft.clip = ""
                            failure = nil
                            remotePreview = nil
                        }
                        if local { fromPhotos } else { fromClips }
                    }
                }
                Section {
                    Picker("highlights.kind", selection: $draft.kind) {
                        ForEach(HighlightKind.allCases, id: \.self) { kind in
                            Text(LocalizedStringKey("highlights.kind." + kind.rawValue)).tag(kind)
                        }
                    }
                    TextField("highlights.caption", text: $draft.caption, axis: .vertical)
                    if !draft.validCaption { Text("highlights.invalid").foregroundStyle(Brand.action) }
                } footer: { if original == nil { Text("highlights.rule") } }
                if let failure { Text(verbatim: failure).foregroundStyle(Brand.action) }
                if busy { ProgressView() }
                Button(original == nil ? LocalizedStringKey("highlights.submit") : "announcement.save") { Task { await submit() } }
                    .disabled(!draft.validCaption || (original == nil && (local ? file == nil || event == nil || HighlightMedia.base == nil : draft.clip.isEmpty)))
            }
            .disabled(busy)
            .navigationTitle(original == nil ? Text("highlights.add") : Text("highlights.editTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() }.disabled(busy) }
            }
            .interactiveDismissDisabled(busy)
        }
        .preferredColorScheme(.dark)
        .tint(Brand.action)
    }

    @ViewBuilder
    private var fromPhotos: some View {
        PhotosPicker(selection: $selection, matching: .videos, preferredItemEncoding: .compatible) {
            Label("highlights.choose", systemImage: "video.badge.plus")
        }
        .onChange(of: selection) { _, item in
            if let item { Task { await choose(item) } }
        }
        if let file { HighlightPreview(url: file.url).id(file.url).frame(height: 260) }
        Text("highlights.limits").font(.caption).foregroundStyle(Brand.soft)
        NavigationLink {
            TargetSearch(kind: .event) { id, title in
                draft.clip = ""
                event = EventTitle(id: id, title: title)
            }
        } label: {
            if let event { Text(verbatim: event.title) } else { Text("announcement.link.event.prompt") }
        }
        if HighlightMedia.base == nil {
            Text("highlights.unconfigured").font(.footnote).foregroundStyle(Brand.soft)
        }
    }

    @ViewBuilder
    private var fromClips: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            if loadingClips { ProgressView() }
            else if clips.isEmpty { Text("highlights.empty") }
            else {
                Picker("highlights.clip", selection: $draft.clip) {
                    Text("highlights.choose").tag("")
                    ForEach(clips) { clip in
                        Text(verbatim: clipTitle(clip)).tag(clip.id)
                    }
                }
                if let remotePreview {
                    HighlightPreview(url: remotePreview).id(remotePreview).frame(height: 260)
                }
            }
        }
        .task {
            loadingClips = true
            defer { loadingClips = false }
            do {
                let sources: [HighlightRecording] = try await HighlightService.list("bcr_admin_video_recordings_v1")
                recordings = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
                let all: [HighlightClip] = try await HighlightService.list("bcr_admin_video_clips_v1")
                clips = all.filter { $0.available && !existing.contains($0.id) }
            } catch { if !Task.isCancelled { failure = BCRError.from(error).text } }
        }
        .task(id: draft.clip) {
            remotePreview = nil
            guard !draft.clip.isEmpty, HighlightMedia.base != nil else { return }
            remotePreview = try? await HighlightMedia.signedURL(draft.clip, admin: true)
        }
    }

    private func clipTitle(_ clip: HighlightClip) -> String {
        let source = recordings[clip.recordingId]
        let range = AnalystTimeline.time(Double(clip.startMs)/1000, duration: Double(clip.endMs)/1000) + " – " + AnalystTimeline.time(Double(clip.endMs)/1000, duration: Double(clip.endMs)/1000)
        return [source?.event.title, source?.day, source?.court, range].compactMap { $0 }.joined(separator: " · ")
    }

    private func choose(_ item: PhotosPickerItem) async {
        busy = true
        defer { busy = false; selection = nil }
        file = nil
        draft.clip = ""
        failure = nil
        do {
            guard let video = try await item.loadTransferable(type: AnalystClip.self),
                  let bytes = try video.url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  bytes <= HighlightMedia.maxBytes else { throw BCRError.format }
            let asset = AVURLAsset(url: video.url)
            let seconds = try await asset.load(.duration).seconds
            guard (5...60).contains(seconds),
                  let track = try await asset.loadTracks(withMediaType: .video).first else { throw BCRError.format }
            let size = try await track.load(.naturalSize)
            guard max(size.width, size.height) >= 640, min(size.width, size.height) >= 360 else {
                throw BCRError.format
            }
            file = video
        } catch { failure = AppLanguage.string("highlights.limits") }
    }

    private func submit() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        failure = nil
        do {
            if let original {
                try await HighlightService.update(original, draft: draft)
                dismiss()
                return
            }
            if local, draft.clip.isEmpty, let file, let event {
                draft.clip = try await HighlightMedia.upload(file.url, event: event.id)
            }
            if try await HighlightService.submit(draft) {
                failure = AppLanguage.string("highlights.duplicate")
            } else { dismiss() }
        } catch { failure = BCRError.from(error).text }
    }
}
