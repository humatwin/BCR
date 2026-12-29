import AVKit
import SwiftUI

struct AnalystReportView: View {
    @State var report: AnalystReport
    let clip: AnalystClip?
    let sample: Bool
    var trajectory: [ShuttleDot] = []
    let persist: (AnalystReport) throws -> Void
    @State private var opponent = false
    @State private var player: AVPlayer?
    @State private var showTrail = true
    @State private var error = false
    // Extrait de démonstration de l'exemple (versions de test uniquement).
    @State private var demo: AnalystDemo.Clip?
    private var offset: Double { demo == nil ? 0 : AnalystDemo.offset }
    private var dots: [ShuttleDot] { demo?.dots ?? trajectory }
    @State private var demoLength: Double?
    @Environment(\.dynamicTypeSize) private var size

    private var stats: Movement { opponent ? (report.opponent ?? report.mine) : report.mine }
    private var d: Bool { report.doubles }
    /// Déplacements mesurés de façon fiable pour le côté affiché.
    private var moves: Bool { report.shuttle?.lowCamera != true && (!opponent || report.opponent != nil) }
    private func number(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(1))) }
    private func pct(_ x: Double) -> String { x.formatted(.percent.precision(.fractionLength(0))) }
    private func metres(_ x: Double) -> String { number(x) + " m" }
    private func pace(_ x: Double) -> String { number(x) + " m/s" }

    @State private var expanded = false
    @State private var reopened: AnalystClip?
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.scenePhase) private var phase

    // Sur les petits écrans et en texte agrandi, rendre toute la hauteur aux statistiques.
    private var pinned: Bool { height != .compact && !size.isAccessibilitySize }

    var body: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                if pinned, let player { stage(player) }
                ScrollView {
                    VStack(alignment: .leading, spacing: Brand.Space.lg) {
                        if !pinned, let player { stage(player).id("video") }
                        if sample {
                            Label("analyst.sample.note", systemImage: "info.circle").analystNote()
                        } else if player == nil && clip == nil {
                            AnalystReattach(duration: report.duration) { movie in
                                reopened = movie
                                player = AVPlayer(url: movie.url)
                            }
                        }
                        AnalystSummary(report: report, opponent: $opponent)
                        let guide = report.shuttle.map { review in
                            MatchGuide(review:review,opponent:opponent,doubles:d,mine:report.mine,other:report.opponent,
                                       playable:player != nil,play:{ play($0,reader) })
                        }
                        if let guide { guide }
                        DisclosureGroup("coach.more") {
                            VStack(alignment:.leading,spacing:Brand.Space.md) {
                                if let guide { guide.statistics }
                                if moves { moments(reader) }
                                if let review = report.shuttle {
                                    RallySummary(review:review,opponent:opponent,doubles:d,playable:player != nil) {
                                        play($0,reader)
                                    }
                                }
                                if moves {
                                    court
                                    details
                                }
                                if !report.rallies.isEmpty { rallyReview(reader) }
                            }.padding(.top,Brand.Space.md)
                        }.font(.headline)
                        Text("analyst.limitations").analystNote()
                    }
                    .padding(.horizontal, Brand.Space.lg)
                    .padding(.top, Brand.Space.md)
                    .padding(.bottom, Brand.Space.section)
                }
                .accessibilityIdentifier("analyst.statistics")
            }
        }
        .bcrPushedScreen("analyst.report")
        .onAppear {
            if player == nil, let clip { player = AVPlayer(url: clip.url) }
            if player == nil, sample, let clip = AnalystDemo.load() {
                demo = clip
                player = AVPlayer(url: clip.url)
                Task { demoLength = try? await AVURLAsset(url: clip.url).load(.duration).seconds }
            }
        }
        .onDisappear { if !expanded { player?.pause() } }
        .onChange(of: phase) { _, value in if value != .active { player?.pause() } }
        .fullScreenCover(isPresented: $expanded) {
            if let player {
                replayScreen(player, full: true)
                    .preferredColorScheme(.dark)
                    .statusBarHidden()
                    .persistentSystemOverlays(.hidden)
            }
        }
        .alert("analyst.saveError", isPresented: $error) { Button("OK") {} }
    }

    private func replayScreen(_ player: AVPlayer, full: Bool) -> some View {
        AnalystReplay(player: player, duration: demoLength ?? report.duration, expanded: full,
                      dots: showTrail ? dots : []) { expanded = !full }
    }

    private func stage(_ player: AVPlayer) -> some View {
        VStack(spacing: 0) {
            Brand.night.aspectRatio(16 / 9, contentMode: .fit)
                .overlay { if !expanded { replayScreen(player, full: false) } }
            HStack(spacing: Brand.Space.sm) {
                AnalystMediaTools(player: player).id(expanded)
                Spacer(minLength: 0)
                if !dots.isEmpty {
                    Toggle(isOn: $showTrail) { Text("analyst.replay.trail").frame(maxWidth: .infinity, alignment: .trailing) }
                        .font(Brand.TypeStyle.label).tint(Brand.action)
                        .accessibilityLabel("analyst.shuttle.trail")
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label(d ? LocalizedStringKey("analyst.doubles") : "analyst.singles", systemImage: "figure.badminton")
                        .font(Brand.TypeStyle.label).foregroundStyle(Brand.soft)
                }
            }
            .padding(.leading, Brand.Space.xs)
            .padding(.trailing, Brand.Space.md)
            .padding(.vertical, 2)
        }
        .background(Brand.raised)
        .clipShape(RoundedRectangle(cornerRadius: Brand.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Brand.radius, style: .continuous).strokeBorder(Brand.hairline))
        .padding(.horizontal, pinned ? Brand.Space.md : 0)
        .padding(.top, pinned ? Brand.Space.xs : 0)
    }

    private var court: some View {
        VStack(alignment:.leading,spacing:Brand.Space.md) {
            Text("analyst.heat").font(Brand.TypeStyle.section)
            Text("analyst.heat.detail").analystNote()
            VStack(spacing:3) {
                Text("analyst.net").font(Brand.TypeStyle.eyebrow)
                Rectangle().fill(Brand.white).frame(height:3)
                Grid(horizontalSpacing:3,verticalSpacing:3) {
                    ForEach(0..<3,id:\.self) { y in
                        GridRow {
                            ForEach(0..<3,id:\.self) { x in
                                let share = stats.zones[y*3+x] / stats.seconds
                                Text(pct(share))
                                    .font(.headline.monospacedDigit()).minimumScaleFactor(0.65).lineLimit(1)
                                    .frame(maxWidth:.infinity,minHeight:54)
                                    .background(Brand.action.opacity(min(1,share*3.8)))
                                    .background(Brand.pill)
                                    .accessibilityLabel("analyst.zone \(y+1) \(x+1) \(pct(share))")
                            }
                        }
                    }
                }
            }
            ForEach(0..<3,id:\.self) { i in
                let portion = stats.zones[(3*i)..<(3*i+3)].reduce(0,+)/stats.seconds
                row([LocalizedStringKey("analyst.front"),"analyst.middle","analyst.back"][i],pct(portion))
            }
            Divider()
            let left = stats.zones[0] + stats.zones[3] + stats.zones[6]
            let right = stats.zones[2] + stats.zones[5] + stats.zones[8]
            row("analyst.leftShare",pct(left/stats.seconds))
            row("analyst.rightShare",pct(right/stats.seconds))
        }.analystCard()
    }

    private var details: some View {
        VStack(alignment:.leading,spacing:Brand.Space.md) {
            Text("analyst.pace").font(Brand.TypeStyle.section)
            row(d ? "analyst.recap.team" : "analyst.recap.distance",metres(stats.distance))
            row("analyst.average",pace(stats.speed / (d ? 2 : 1)))
            if stats.peak > 0 { row("analyst.peak",pace(stats.peak)) }
            row("analyst.lateral",metres(stats.lateral))
            row("analyst.depth",metres(stats.depth))
            if let share = stats.fastShare {
                row("analyst.fast",pct(share))
                row("analyst.bursts",String(stats.fastRuns))
                Text("analyst.fast.info").analystNote()
            }
            if min(stats.firstTime,stats.seconds-stats.firstTime) >= 2 {
                row("analyst.first",pace(stats.firstDistance / stats.firstTime / (d ? 2 : 1)))
                row("analyst.second",pace((stats.distance - stats.firstDistance)/(stats.seconds - stats.firstTime)/(d ? 2 : 1)))
            }
            Divider()
            if d {
                Text("analyst.formation").font(Brand.TypeStyle.section)
                row("analyst.spacing",metres(stats.spacing/stats.seconds))
                row("analyst.parallel",pct(stats.parallel/stats.seconds))
                row("analyst.stack",pct(1-stats.parallel/stats.seconds))
            } else {
                Text("analyst.footwork").font(Brand.TypeStyle.section)
                row("analyst.netVisits",String(stats.netVisits))
                row("analyst.rearVisits",String(stats.rearVisits))
                row("analyst.reach",metres(stats.reach))
                row("analyst.returns",String(stats.recoveries.count))
                if let median = stats.medianReturn { row("analyst.median",number(median)+" s") }
                Text("analyst.return.info").analystNote()
            }
        }.analystCard()
    }

    @ViewBuilder private func moments(_ reader: ScrollViewProxy) -> some View {
        if stats.peak > 0 || stats.reach > 0 {
            VStack(alignment:.leading,spacing:Brand.Space.md) {
                Label("analyst.review",systemImage:"play.rectangle").font(Brand.TypeStyle.section)
                if stats.peak > 0 { replay("analyst.peak",stats.peakTime,reader) }
                if stats.reach > 0 { replay("analyst.reach",stats.widestTime,reader) }
                Text(cue).font(.callout).fixedSize(horizontal:false,vertical:true)
            }.analystCard()
        }
    }

    private var cue: LocalizedStringKey {
        if d { return stats.parallel > stats.seconds / 2 ? "analyst.cue.parallel" : "analyst.cue.stack" }
        if stats.zones[6...8].reduce(0,+) > stats.seconds * 0.4 { return "analyst.cue.back" }
        if stats.zones[0...2].reduce(0,+) > stats.seconds * 0.4 { return "analyst.cue.net" }
        return stats.lateral > stats.depth ? "analyst.cue.lateral" : "analyst.cue.depth"
    }

    private func play(_ t: Double, _ reader: ScrollViewProxy) {
        if !pinned { reader.scrollTo("video", anchor: .top) }
        player?.seek(to:CMTime(seconds:max(0,t-offset-1),preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero)
        player?.play()
    }

    private func replay(_ label: LocalizedStringKey, _ t: Double, _ reader: ScrollViewProxy) -> some View {
        Button { play(t,reader) } label: {
            HStack {
                Text(label).foregroundStyle(Brand.white)
                Spacer()
                Text(t.clockLabel).monospacedDigit()
                if player != nil { Image(systemName:"play.circle.fill") }
            }.foregroundStyle(Brand.accent).frame(minHeight:44)
        }.buttonStyle(.plain).disabled(player == nil)
    }

    private func row(_ key: LocalizedStringKey, _ value: String) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading)) : AnyLayout(HStackLayout())
        return layout {
            Text(key).font(.subheadline)
            Spacer(minLength:0)
            Text(value).font(Brand.TypeStyle.figures)
        }.accessibilityElement(children:.combine)
    }

    private func rallyReview(_ reader: ScrollViewProxy) -> some View {
        let entries = report.rallies
        let lengths = entries.map { $0.end - $0.start }
        let total = lengths.reduce(0,+)
        let shots = entries.map(\.shots).filter { $0 > 0 }
        return VStack(alignment:.leading,spacing:Brand.Space.md) {
            Text("analyst.tags").font(Brand.TypeStyle.section)
            Text("analyst.tags.info").analystNote()
            wins("analyst.points",entries)
            wins("analyst.serving",entries.filter(\.served))
            wins("analyst.receiving",entries.filter { !$0.served })
            wins("analyst.short",entries.filter { (1...4).contains($0.shots) })
            wins("analyst.medium",entries.filter { (5...8).contains($0.shots) })
            wins("analyst.long",entries.filter { $0.shots > 8 })
            row("analyst.duration",number(total/Double(entries.count))+" s")
            row("analyst.longest",number(lengths.max() ?? 0)+" s")
            if !shots.isEmpty { row("analyst.shots",number(Double(shots.reduce(0,+))/Double(shots.count))) }
            row("analyst.inPlay",pct(total/report.duration))
            // Anciennes annotations manuelles : seuls les coups gagnants, erreurs provoquées et fautes restent affichés.
            ForEach(RallyTag.Ending.allCases.dropFirst().filter { $0 != .unforced },id:\.self) { reason in
                let count = entries.filter { $0.ending == reason && $0.won == (reason == .winner) }.count
                row(LocalizedStringKey("analyst.outcome."+reason.rawValue),String(count))
            }
            ForEach(RallyTag.Shot.allCases.dropFirst(),id:\.self) { shot in
                wins(LocalizedStringKey("analyst.shot."+shot.rawValue),entries.filter { $0.shot == shot })
            }
            ForEach(entries) { entry in
                Divider()
                HStack {
                    replay(entry.won ? "analyst.won" : "analyst.lost",entry.start,reader)
                    Button {
                        var updated = report
                        updated.rallies.removeAll { $0.id == entry.id }
                        save(updated)
                    } label: { Image(systemName:"minus.circle").frame(width:44,height:44) }
                    .accessibilityLabel("analyst.removeTag")
                }
            }
        }.analystCard()
    }

    @ViewBuilder private func wins(_ title: LocalizedStringKey, _ entries: [RallyTag]) -> some View {
        if !entries.isEmpty {
            let n = entries.filter(\.won).count
            row(title,"\(n)/\(entries.count) · \(pct(Double(n)/Double(entries.count)))")
        }
    }

    private func save(_ value: AnalystReport) {
        do { try persist(value); report = value } catch { self.error = true }
    }
}
