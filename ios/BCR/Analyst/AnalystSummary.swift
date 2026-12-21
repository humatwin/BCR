import SwiftUI

/// Valeurs du côté sélectionné. En double les distances sont cumulées,
/// mais les vitesses correspondent déjà à un joueur pour la pointe.
struct AnalystHighlights {
    let distance: Double
    let mean: Double
    let peak: Double?
    let coverage: Double

    init(stats: Movement, doubles: Bool, duration: Double) {
        distance = stats.distance
        mean = stats.speed / (doubles ? 2 : 1)
        peak = stats.peak > 0 ? stats.peak : nil
        coverage = duration > 0 ? min(1, max(0, stats.seconds / duration)) : 0
    }
}

/// Le service suivant peut donner le point sans préciser la nature de la fin.
struct AnalystRallyHighlights {
    let rallies: Int
    var shots = 0
    var won = 0
    var decided = 0
    var endings = 0
    var winners = 0
    var faults = 0

    init(_ review: ShuttleReview, opponent: Bool) {
        rallies = review.sequences.count
        for sequence in review.sequences {
            for stroke in sequence.strokes where stroke.mine != opponent { shots += 1 }
            guard let result = sequence.won else { continue }
            decided += 1
            if sequence.finish != .unknown { endings += 1 }
            if result != opponent { won += 1 }
            // Le service peut confirmer le point malgré une reprise cachée.
            // Conserver les frappes réellement observées dans leur camp.
            switch sequence.finish {
            case .winner where result != opponent: winners += 1
            case .net where result == opponent, .out where result == opponent: faults += 1
            default: break
            }
        }
    }
}

extension AnalystRallyHighlights {
    /// Cette alerte décrit la couverture des résultats, pas leur précision.
    /// Elle ne modifie ni les droits ni les règles de consommation.
    func needsPreview(duration: Double) -> Bool {
        rallies == 0 || min(decided,endings)*3 < rallies*2 || duration > Double(rallies)*90
    }
}

extension AnalystReport {
    func requiresConfirmation(for access: AnalystAccess) -> Bool {
        guard !access.hasUnlimitedAccess, let shuttle else { return false }
        let results = AnalystRallyHighlights(shuttle,opponent:false)
        return results.needsPreview(duration:duration)
    }
}

struct AnalystSummary: View {
    let report: AnalystReport
    @Binding var opponent: Bool
    @Environment(\.dynamicTypeSize) private var size
    private var stats: Movement { opponent ? report.opponent ?? report.mine : report.mine }
    private var numbers: AnalystHighlights {
        AnalystHighlights(stats: stats, doubles: report.doubles, duration: report.duration)
    }
    private var large: Bool { size >= .xxLarge }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            let header = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: Brand.Space.sm))
                               : AnyLayout(HStackLayout(spacing: Brand.Space.md))
            header {
                Text("analyst.recap").font(Brand.TypeStyle.sectionDisplay).textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader).fixedSize(horizontal: !large, vertical: true)
                if report.opponent != nil || report.shuttle != nil {
                    if !large { Spacer(minLength: 0) }
                    BCRSegmented(items: [false, true], selected: $opponent) {
                        $0 ? "analyst.otherSide" : "analyst.mySide"
                    }
                    .frame(maxWidth: large ? .infinity : 234)
                }
            }
            let rally = report.shuttle.map { AnalystRallyHighlights($0, opponent: opponent) }
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                let line = large ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                line {
                    Label(rally == nil ? LocalizedStringKey("analyst.estimate") : "analyst.shuttle.title",
                          systemImage: "figure.badminton")
                    if let rally {
                        if !large { Spacer(minLength: 0) }
                        Text("analyst.recap.rallies \(rally.rallies)")
                    }
                }
                .font(Brand.TypeStyle.eyebrow).textCase(.uppercase).tracking(0.5)
                let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: Brand.Space.sm))
                                   : AnyLayout(HStackLayout(alignment: .top, spacing: Brand.Space.sm))
                layout {
                    if let rally { metric("analyst.recap.shots", String(rally.shots)) }
                    if rally == nil {
                        metric(report.doubles ? "analyst.recap.team" : "analyst.recap.distance",
                           decimal(numbers.distance), unit: "m")
                        metric("analyst.recap.average", decimal(numbers.mean), unit: "m/s")
                    }
                    if rally == nil, let peak = numbers.peak {
                        metric("analyst.recap.peak", decimal(peak), unit: "m/s")
                    }
                }
                Divider().overlay(Brand.white.opacity(0.32))
                if let rally {
                    layout {
                        metric("analyst.recap.winners", String(rally.winners), compact: true)
                        metric("analyst.recap.faults", String(rally.faults), compact: true)
                        metric("analyst.recap.score", rally.decided > 0 ? "\(rally.won)/\(rally.decided)" : "—", compact: true)
                    }
                    if rally.rallies > rally.endings {
                        Text("analyst.preview.ends \(rally.endings) \(rally.rallies)").font(Brand.TypeStyle.caption)
                    }
                    if rally.rallies > rally.decided {
                        Text("analyst.recap.unknown \(rally.rallies - rally.decided)").font(Brand.TypeStyle.caption)
                    }
                } else {
                    coverageInfo
                }
            }
            .padding(Brand.Space.lg)
            .background(Brand.heroGradient.overlay(alignment: .trailing) {
                BCRCourtMotif(opacity: 0.09, width: 125).offset(x: 55)
            })
            .clipShape(RoundedRectangle(cornerRadius: Brand.radius, style: .continuous))
            .foregroundStyle(Brand.white)
            if report.doubles { Text("analyst.team.info").analystNote() }
        }
    }

    private var coverageInfo: some View {
        let coverage = numbers.coverage.formatted(.percent.precision(.fractionLength(0)))
        let times = decimal(stats.seconds) + " / " + decimal(report.duration) + " s"
        let footer = large ? AnyLayout(VStackLayout(alignment: .leading))
                           : AnyLayout(HStackLayout(spacing: Brand.Space.xs))
        return footer {
            Label("analyst.recap.coverage \(coverage)", systemImage: "viewfinder")
            if !large { Spacer(minLength: 0) }
            Text(times).monospacedDigit()
        }.font(Brand.TypeStyle.caption).accessibilityElement(children: .combine)
    }

    private func decimal(_ n: Double) -> String { n.formatted(.number.precision(.fractionLength(1))) }

    private func metric(_ title: LocalizedStringKey, _ value: String, unit: String = "", compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(compact ? Brand.TypeStyle.bigFigure : Brand.TypeStyle.screenDisplay).monospacedDigit()
                if !unit.isEmpty { Text(verbatim: unit).font(Brand.TypeStyle.eyebrow) }
            }.lineLimit(1).minimumScaleFactor(0.58)
            Text(title).font(Brand.TypeStyle.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: value + " " + unit))
    }
}

struct MatchOverview {
    enum Phase: String, CaseIterable {
        case serve, receive, short, medium, long, net
        var label: LocalizedStringKey { LocalizedStringKey("coach." + rawValue) }
        var drill: LocalizedStringKey { LocalizedStringKey("coach.drill." + rawValue) }
    }

    struct Record {
        var total = 0, decided = 0, won = 0
        var rate: Double { Double(won) / Double(max(1,decided)) }
        var result: String {
            decided == 0 ? "—" : "\(won)/\(decided) · " + rate.formatted(.percent.precision(.fractionLength(0)))
        }
        mutating func add(_ win: Bool?) {
            total += 1
            if let win { decided += 1; if win { won += 1 } }
        }
    }

    var phases = [Phase:Record]()
    var earlyServe = 0, earlyReceive = 0, losses = 0
    var rear = 0, classifiedRear = 0, highRear = 0, rushed = 0, shots = 0, unknown = 0
    var longest: AutoRally?
    var strokes = 0, rallies = 0, winners = 0, direct = 0, reviewed = 0
    var errors = [Int]()
    var average: Double { Double(strokes) / Double(max(1,rallies)) }
    var ratio: String {
        guard reviewed == errors.count, direct > 0 else { return "—" }
        return (Double(winners)/Double(direct)).formatted(.number.precision(.fractionLength(2)))
    }
    func record(_ phase: Phase) -> Record { phases[phase] ?? Record() }
    // Comparer des situations répétées, sans transformer un petit échantillon en diagnostic.
    private var supported: [Phase] {
        Phase.allCases.filter {
            let r = record($0)
            return r.decided >= 6 && r.decided * 3 >= r.total * 2
        }
    }
    var best: Phase? {
        guard supported.count >= 2,
              let best = supported.max(by:{ record($0).rate < record($1).rate }),
              supported.contains(where:{ record($0).rate < record(best).rate }) else { return nil }
        return best
    }
    var strength: Phase? {
        supported.filter { record($0).rate >= 0.55 }.max { record($0).rate < record($1).rate }
    }
    var focus: Phase? {
        supported.filter { $0 != strength }.min { record($0).rate < record($1).rate }
    }

    init(_ review: ShuttleReview, opponent: Bool) {
        for (index, rally) in review.sequences.enumerated() {
            let hits = rally.strokes
            guard let start = hits.first else { continue }
            rallies += 1
            strokes += hits.count
            if hits.count > (longest?.strokes.count ?? 0) { longest = rally }
            let win = rally.won.map { $0 != opponent }
            let length: Phase = hits.count <= 3 ? .short : (hits.count <= 8 ? .medium : .long)
            phases[length,default:Record()].add(win)
            if win == false {
                if start.shot == .serve { losses += 1 }
                if rally.finish == .net || rally.finish == .out {
                    errors.append(index)
                    if let value = rally.unforced { reviewed += 1; if value { direct += 1 } }
                }
            } else if win == true && rally.finish == .winner { winners += 1 }
            if start.shot == .serve {
                let serving = start.mine != opponent
                phases[serving ? .serve : .receive,default:Record()].add(win)
                if hits.count <= 3 && win == false {
                    if serving { earlyServe += 1 } else { earlyReceive += 1 }
                }
            }
            var net = false
            for (i,hit) in hits.enumerated() where hit.mine != opponent {
                shots += 1
                if hit.shot == .unknown { unknown += 1 }
                if hit.shot == .net { net = true }
                guard i > 0, hit.rearCourt == true, hit.shot != .serve,
                      hits[i-1].mine != hit.mine else { continue }
                let delay = hit.time - hits[i-1].time
                guard delay > 0 else { continue }
                rear += 1
                if hit.shot != .unknown { classifiedRear += 1 }
                if hit.shot == .clear || hit.shot == .lift { highRear += 1 }
                if delay <= 0.8 { rushed += 1 }
            }
            if net { phases[.net,default:Record()].add(win) }
        }
    }
}

struct MatchGuide: View {
    let review: ShuttleReview
    let opponent: Bool
    let doubles: Bool
    let sample: Bool
    let playable: Bool
    let play: (Double) -> Void
    let mark: (Int,Bool?) -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let side = MatchOverview(review,opponent:opponent)
        VStack(alignment:.leading,spacing:Brand.Space.md) {
            Text("coach.title").font(Brand.TypeStyle.section).accessibilityAddTraits(.isHeader)
            if let phase = side.strength {
                insight("coach.strong", "star.fill", phase, side)
            } else if let phase = side.best {
                insight("coach.best", "chart.bar.fill", phase, side)
            }
            if let phase = side.focus {
                insight("coach.focus", "scope", phase, side)
            }
            if side.strength == nil && side.focus == nil {
                Text("coach.sparse").analystNote()
            } else {
                Text("coach.basis").analystNote()
                Divider()
                Label("coach.practice",systemImage:"figure.badminton").font(.headline)
                if let phase = side.focus {
                    Text(phase.drill)
                    if phase == .short {
                        Text("coach.split \(side.earlyServe) \(side.earlyReceive)").analystNote()
                    }
                }
                if let phase = side.strength { Text(phase.drill) }
            }
        }.analystCard()
    }

    @ViewBuilder var statistics: some View {
        let a = MatchOverview(review,opponent:false)
        let b = MatchOverview(review,opponent:true)
        let side = opponent ? b : a
        DisclosureGroup("analyst.compare") {
            VStack(alignment:.leading,spacing:Brand.Space.md) {
                pair("analyst.recap.winners",String(a.winners),String(b.winners))
                pair("coach.errors",String(a.errors.count),String(b.errors.count))
                pair("coach.ue",ue(a),ue(b))
                pair("coach.ratio",a.ratio,b.ratio)
                Text("coach.ueHelp").analystNote()
                Divider()
                pair("coach.early",early(a),early(b))
                pair("coach.earlyServe",String(a.earlyServe),String(b.earlyServe))
                pair("coach.earlyReceive",String(a.earlyReceive),String(b.earlyReceive))
                Text("coach.points").font(.headline)
                ForEach(MatchOverview.Phase.allCases,id:\.self) { phase in
                    pair(phase.label,a.record(phase).result,b.record(phase).result)
                }
                Text("coach.netHelp").analystNote()
                if !doubles {
                    pair("coach.rear",rear(a),rear(b))
                    pair("coach.high",high(a),high(b))
                    Text("coach.rearHelp").analystNote()
                }
                pair("analyst.shot.unknown",a.shots == 0 ? "—" : "\(a.unknown)/\(a.shots)",b.shots == 0 ? "—" : "\(b.unknown)/\(b.shots)")
                Text("coach.unknown").analystNote()
            }.padding(.top,Brand.Space.md)
        }.analystCard()
        DisclosureGroup("coach.length") {
            VStack(alignment:.leading,spacing:Brand.Space.sm) {
                Text("coach.average \(side.average.formatted(.number.precision(.fractionLength(1))))")
                ForEach([MatchOverview.Phase.short,.medium,.long],id:\.self) { phase in
                    let count = side.record(phase).total
                    HStack { Text(phase.label); Spacer(); Text(verbatim:"\(count)/\(side.rallies)") }
                    ProgressView(value:Double(count)/Double(max(1,side.rallies))).tint(Brand.action)
                }
                if let rally = side.longest {
                    Button { play(rally.id) } label: {
                        Label("coach.longest \(rally.strokes.count) \(rally.id.clockLabel)",systemImage:playable ? "play.circle" : "clock")
                    }.disabled(!playable)
                    Text(verbatim:"\(rally.id.clockLabel) – \(rally.end.clockLabel) · \((rally.end-rally.id).formatted(.number.precision(.fractionLength(1)))) s").analystNote()
                }
                Text("coach.detected").analystNote()
            }.padding(.top,Brand.Space.md)
        }.analystCard()
        if !side.errors.isEmpty {
            DisclosureGroup("coach.review \(side.reviewed) \(side.errors.count)") {
                Text("coach.ueHelp").analystNote()
                if sample { Text("coach.demo").analystNote() }
                ForEach(side.errors,id:\.self) { i in
                    let rally = review.sequences[i]
                    Divider()
                    Button { play(rally.id) } label: {
                        Label(rally.id.clockLabel,systemImage:playable ? "play.circle" : "clock")
                        Text(rally.finish == .net ? LocalizedStringKey("analyst.shuttle.finish.net") : "analyst.shuttle.finish.out")
                    }.disabled(!playable)
                    Picker("coach.kind",selection:Binding<Bool?>(get:{ rally.unforced },set:{ mark(i,$0) })) {
                        Text("coach.unsure").tag(nil as Bool?)
                        Text("coach.direct").tag(true as Bool?)
                        Text("coach.forced").tag(false as Bool?)
                    }.pickerStyle(.menu)
                }
            }.analystCard()
        }
    }

    private func ue(_ s: MatchOverview) -> String {
        s.errors.isEmpty || s.reviewed < s.errors.count ? "—" : String(s.direct)
    }
    private func early(_ s: MatchOverview) -> String {
        s.losses == 0 || s.record(.serve).total+s.record(.receive).total == 0 ? "—" : "\(s.earlyServe+s.earlyReceive)/\(s.losses)"
    }
    private func high(_ s: MatchOverview) -> String {
        guard s.classifiedRear > 0 else { return "—" }
        return "\(s.highRear)/\(s.classifiedRear) · " + (Double(s.highRear)/Double(s.classifiedRear)).formatted(.percent.precision(.fractionLength(0)))
    }
    private func rear(_ s: MatchOverview) -> String {
        guard s.rear > 0 else { return "—" }
        return "\(s.rushed)/\(s.rear) · " + (Double(s.rushed)/Double(s.rear)).formatted(.percent.precision(.fractionLength(0)))
    }
    private func insight(_ title: LocalizedStringKey,_ icon: String,_ phase: MatchOverview.Phase,_ s: MatchOverview) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Label(title,systemImage:icon).font(.subheadline.bold()).foregroundStyle(Brand.accent)
            Text(phase.label).font(.headline)
            Text(s.record(phase).result).font(Brand.TypeStyle.figures)
        }.accessibilityElement(children:.combine)
    }
    private func pair(_ title: LocalizedStringKey,_ left: String,_ right: String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.subheadline)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading)) : AnyLayout(HStackLayout())
            layout {
                column("analyst.mySide", left, !opponent)
                column("analyst.otherSide", right, opponent)
            }
        }
    }
    private func column(_ title: LocalizedStringKey,_ value: String,_ selected: Bool) -> some View {
        VStack(alignment:.leading) {
            Text(title).font(.caption)
            Text(value).monospacedDigit().bold()
        }.frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(selected ? Brand.accent : Brand.white)
    }
}
