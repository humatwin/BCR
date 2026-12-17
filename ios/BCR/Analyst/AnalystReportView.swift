import AVKit
import SwiftUI

struct AnalystReportView: View {
    @State var report: AnalystReport
    let clip: AnalystClip?
    let sample: Bool
    let persist: (AnalystReport) throws -> Void
    @State private var opponent = false
    @State private var player: AVPlayer?
    @State private var draft: RallyTag?
    @State private var start: Double?
    @State private var error = false
    @State private var overlap = false
    @Environment(\.dynamicTypeSize) private var size

    private var stats: Movement { opponent ? (report.opponent ?? report.mine) : report.mine }
    private var d: Bool { report.doubles }
    private func number(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(1))) }
    private func pct(_ x: Double) -> String { x.formatted(.percent.precision(.fractionLength(0))) }
    private func metres(_ x: Double) -> String { number(x) + " m" }
    private func pace(_ x: Double) -> String { number(x) + " m/s" }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment:.leading,spacing:Brand.Space.lg) {
                    if sample {
                        Label("analyst.sample.note",systemImage:"info.circle").analystNote()
                    }
                    if let player {
                        VideoPlayer(player:player).aspectRatio(16/9,contentMode:.fit)
                            .clipShape(RoundedRectangle(cornerRadius:Brand.controlRadius)).id("video")
                        rallyButtons(player)
                    }
                    if report.opponent != nil {
                        Picker("analyst.compare",selection:$opponent) {
                            Text("analyst.mySide").tag(false)
                            Text("analyst.otherSide").tag(true)
                        }.pickerStyle(.segmented)
                    }
                    overview
                    if report.usedBoxes == true { Text("analyst.boxes").analystNote() }
                    if stats.seconds / report.duration < 0.65 {
                        Label("analyst.partial",systemImage:"exclamationmark.triangle").foregroundStyle(Brand.accent)
                    }
                    court
                    moments(reader)
                    details
                    if !report.rallies.isEmpty { rallyReview(reader) }
                    Text("analyst.limitations").analystNote()
                }.padding(Brand.Space.lg)
            }
        }
        .bcrPushedScreen("analyst.report")
        .onAppear { if player == nil, let clip { player = AVPlayer(url:clip.url) } }
        .onDisappear { player?.pause() }
        .sheet(item:$draft) { entry in
            RallyEditor(entry:entry) { new in
                var updated = report
                updated.rallies.append(new)
                updated.rallies.sort { $0.start < $1.start }
                save(updated)
                start = nil
            }
            .preferredColorScheme(.dark).tint(Brand.action)
        }
        .alert("analyst.saveError",isPresented:$error) { Button("OK") {} }
    }

    private var overview: some View {
        VStack(alignment:.leading,spacing:Brand.Space.sm) {
            Label("analyst.estimate",systemImage:"figure.badminton")
                .font(Brand.TypeStyle.eyebrow).textCase(.uppercase).tracking(1)
            Text(metres(stats.distance)).font(Brand.TypeStyle.screenDisplay)
            Text(d ? LocalizedStringKey("analyst.totalTeam") : "analyst.distance").font(.subheadline.bold())
            Divider().overlay(Brand.white.opacity(0.4))
            row("analyst.coverage",pct(stats.seconds / report.duration))
            row("analyst.observed",number(stats.seconds)+" / "+number(report.duration)+" s")
        }
        .padding(Brand.Space.xl)
        .background(Brand.heroGradient, in: RoundedRectangle(cornerRadius:22, style:.continuous))
        .foregroundStyle(Brand.white)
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
            if d { Text("analyst.team.info").analystNote() }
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

    private func replay(_ label: LocalizedStringKey, _ t: Double, _ reader: ScrollViewProxy) -> some View {
        Button {
            reader.scrollTo("video",anchor:.top)
            player?.seek(to:CMTime(seconds:max(0,t-1),preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero)
            player?.play()
        } label: {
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

    private func rallyButtons(_ player: AVPlayer) -> some View {
        VStack(alignment:.leading,spacing:Brand.Space.sm) {
            Text("analyst.tag.info").analystNote()
            Button {
                let t = player.currentTime().seconds
                guard t.isFinite else { return }
                overlap = false
                if let start {
                    player.pause()
                    let entry = RallyTag(start:start,end:min(t,report.duration))
                    if entry.fits(report.rallies,duration:report.duration) { draft = entry }
                    else { overlap = true }
                } else { start = max(0,t); player.play() }
            } label: {
                if let start { Text("analyst.tag.end \(start.clockLabel)") }
                else { Text("analyst.tag.start") }
            }.buttonStyle(BCRButtonStyle(.secondary))
            if start != nil { Button("analyst.cancel") { start = nil; overlap = false } }
            if overlap { Text("analyst.overlap").foregroundStyle(Brand.accent) }
        }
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
            ForEach(RallyTag.Ending.allCases.dropFirst(),id:\.self) { reason in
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

private struct RallyEditor: View {
    @State var entry: RallyTag
    let save: (RallyTag) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Picker("analyst.server",selection:$entry.served) {
                    Text("analyst.serving").tag(true)
                    Text("analyst.receiving").tag(false)
                }
                Picker("analyst.point",selection:$entry.won) {
                    Text("analyst.won").tag(true)
                    Text("analyst.lost").tag(false)
                }
                Picker("analyst.ending",selection:$entry.ending) {
                    ForEach(RallyTag.Ending.allCases,id:\.self) { item in
                        Text(LocalizedStringKey("analyst.ending."+item.rawValue)).tag(item)
                    }
                }
                Picker("analyst.lastShot",selection:$entry.shot) {
                    ForEach(RallyTag.Shot.allCases,id:\.self) { item in
                        Text(LocalizedStringKey("analyst.shot."+item.rawValue)).tag(item)
                    }
                }
                Stepper(value:$entry.shots,in:0...300) {
                    if entry.shots == 0 { Text("analyst.noShots") }
                    else { Text("analyst.count \(entry.shots)") }
                }
                Button("analyst.save") { save(entry); dismiss() }
            }
            .navigationTitle("analyst.tag")
            .toolbar { Button("analyst.cancel") { dismiss() } }
        }
    }
}
