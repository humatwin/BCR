import AVKit
import SwiftUI

struct ShuttleTrail: View {
    let player: AVPlayer
    let dots: [ShuttleDot]

    var body: some View {
        TimelineView(.animation(minimumInterval:1.0/30)) { _ in
            let time = player.currentTime().seconds
            let video = player.currentItem?.presentationSize ?? .zero
            Canvas { context, size in
                guard video.width > 0, video.height > 0, time.isFinite else { return }
                let rect = AVMakeRect(aspectRatio:video,insideRect:CGRect(origin:.zero,size:size))
                var left = 0, right = dots.count
                while left < right {
                    let mid = (left+right)/2
                    if dots[mid].time <= time+0.015 { left = mid+1 } else { right = mid }
                }
                var next = time
                var path = Path()
                for i in stride(from:left-1,through:0,by:-1) {
                    let dot = dots[i]
                    if next-dot.time > 0.075 || time-dot.time > 0.22 { break }
                    let point = CGPoint(x:rect.minX+rect.width*dot.image.x,y:rect.minY+rect.height*dot.image.y)
                    if i == left-1 {
                        path.move(to:point)
                        let ring = Path(ellipseIn:CGRect(x:point.x-6,y:point.y-6,width:12,height:12))
                        context.stroke(ring,with:.color(Brand.white),lineWidth:2)
                    } else { path.addLine(to:point) }
                    next = dot.time
                }
                context.stroke(path,with:.color(Brand.accent),lineWidth:2)
            }
        }
    }
}

struct RallySummary: View {
    let review: ShuttleReview
    let opponent: Bool
    let doubles: Bool
    let playable: Bool
    let play: (Double) -> Void
    @Environment(\.dynamicTypeSize) private var size
    @State private var limit = 10

    private func metric(_ title: LocalizedStringKey, _ value: String) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading)) : AnyLayout(HStackLayout())
        return layout {
            Text(title).font(.subheadline)
            Spacer(minLength:0)
            Text(value).font(Brand.TypeStyle.figures)
        }.accessibilityElement(children:.combine)
    }

    private func key(_ shot: RallyTag.Shot) -> LocalizedStringKey {
        LocalizedStringKey("analyst.shot."+shot.rawValue)
    }

    var body: some View {
        let sequences = review.sequences
        let shots = sequences.flatMap(\.strokes).filter { $0.mine != opponent }
        let decided = sequences.filter { $0.won != nil }
        let last = decided.filter { $0.strokes.last?.mine == !opponent }
        let winners = last.filter { $0.finish == .winner }.count
        let coverage = Double(review.visible)/Double(max(1,review.sampled))
        VStack(alignment:.leading,spacing:Brand.Space.md) {
            Label("analyst.shuttle.title",systemImage:"figure.badminton")
                .font(Brand.TypeStyle.eyebrow).textCase(.uppercase).tracking(1)
            Text("analyst.shuttle.count \(shots.count)").font(Brand.TypeStyle.screenDisplay)
            metric("analyst.shuttle.winners",String(winners))
            metric("analyst.shuttle.errors",String(last.count-winners))
            Divider().overlay(Brand.white.opacity(0.45))
            if !decided.isEmpty {
                metric("analyst.points","\(decided.filter { $0.won == !opponent }.count) / \(decided.count)")
            }
            metric("analyst.shuttle.unknown",String(sequences.count-decided.count))
        }
        .padding(Brand.Space.xl)
        .background(Brand.heroGradient,in:RoundedRectangle(cornerRadius:22,style:.continuous))
        .foregroundStyle(Brand.white)
        VStack(alignment:.leading,spacing:Brand.Space.md) {
            Text("analyst.shuttle.mix").font(Brand.TypeStyle.section)
            ForEach(RallyTag.Shot.allCases,id:\.self) { shot in
                let count = shots.filter { $0.shot == shot }.count
                if count > 0 {
                    VStack(spacing:6) {
                        metric(key(shot),String(count))
                        ProgressView(value:Double(count)/Double(max(shots.count,1)))
                            .tint(shot == .unknown ? Brand.soft : Brand.action).accessibilityHidden(true)
                    }
                }
            }
            if shots.isEmpty { Text("analyst.shuttle.none").analystNote() }
            Divider()
            metric("analyst.shuttle.visibility",coverage.formatted(.percent.precision(.fractionLength(0))))
            Text("analyst.shuttle.explain").analystNote()
            if doubles { Text("analyst.shuttle.doubles").analystNote() }
        }.analystCard()
        VStack(alignment:.leading,spacing:Brand.Space.md) {
            Text("analyst.shuttle.timeline").font(Brand.TypeStyle.section)
            Text("analyst.shuttle.help").analystNote()
            ForEach(sequences.prefix(limit)) { sequence in
                Divider()
                DisclosureGroup {
                    ForEach(sequence.strokes) { stroke in
                        Button { play(stroke.time) } label: {
                            HStack {
                                Text(stroke.time.clockLabel).font(.caption.monospacedDigit())
                                VStack(alignment:.leading) {
                                    Text(key(stroke.shot)).foregroundStyle(Brand.white)
                                    Text(stroke.mine ? LocalizedStringKey("analyst.mySide") : "analyst.otherSide")
                                        .analystNote()
                                }
                                Spacer()
                                if playable { Image(systemName:"play.circle.fill") }
                            }.frame(minHeight:44).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(!playable)
                    }
                    if playable {
                        Button("analyst.shuttle.replay") { play(sequence.end-0.75) }
                            .buttonStyle(BCRButtonStyle(.secondary))
                    }
                } label: {
                    VStack(alignment:.leading,spacing:5) {
                        HStack {
                            Text(sequence.id.clockLabel+" – "+sequence.end.clockLabel).monospacedDigit()
                            if let won = sequence.won {
                                Text(won != opponent ? LocalizedStringKey("analyst.won") : "analyst.lost")
                                    .foregroundStyle(Brand.accent)
                            }
                        }.font(.subheadline.bold())
                        Text(LocalizedStringKey("analyst.shuttle.finish."+sequence.finish.rawValue))
                            .font(.callout)
                        Text("analyst.shuttle.count \(sequence.strokes.count)").analystNote()
                    }
                }
            }
            if sequences.count > limit {
                Button("analyst.shuttle.more") { limit += 20 }.buttonStyle(BCRButtonStyle(.secondary))
            }
        }.analystCard()
    }
}
