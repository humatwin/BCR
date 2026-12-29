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
        // Caméra basse : le rapport est réduit, le dire avant tout débit.
        if shuttle.lowCamera == true { return true }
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
            // Uniquement des valeurs mesurées : échanges, frappes et déplacements.
            let rally = report.shuttle.map { AnalystRallyHighlights($0, opponent: opponent) }
            let strokes = report.shuttle.map { $0.sequences.reduce(0) { $0 + $1.strokes.count } } ?? 0
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                Label(rally == nil ? LocalizedStringKey("analyst.estimate") : "analyst.shuttle.title",
                      systemImage: "figure.badminton")
                    .font(Brand.TypeStyle.eyebrow).textCase(.uppercase).tracking(0.5)
                let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: Brand.Space.sm))
                                   : AnyLayout(HStackLayout(alignment: .top, spacing: Brand.Space.sm))
                if let rally {
                    layout {
                        metric("analyst.recap.ralliesCount", String(rally.rallies))
                        metric("analyst.recap.shots", String(rally.shots))
                        metric("analyst.recap.perRally",
                               rally.rallies > 0 ? decimal(Double(strokes) / Double(rally.rallies)) : "0")
                    }
                }
                // Caméra basse : la profondeur est trop imprécise pour une distance.
                if report.shuttle?.lowCamera != true {
                    if rally != nil { Divider().overlay(Brand.white.opacity(0.32)) }
                    layout {
                        metric(report.doubles ? "analyst.recap.team" : "analyst.recap.distance",
                               String(Int(numbers.distance.rounded())), unit: "m", compact: rally != nil)
                        metric("analyst.recap.average", decimal(numbers.mean), unit: "m/s", compact: rally != nil)
                        if let peak = numbers.peak {
                            metric("analyst.recap.peak", decimal(peak), unit: "m/s", compact: rally != nil)
                        }
                    }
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

/// Profil de jeu d'un côté, construit uniquement à partir des frappes reconnues,
/// de la longueur des échanges et des déplacements mesurés. Aucun résultat de point.
struct MatchProfile {
    /// Familles de coups usuelles au badminton.
    enum Group: String, CaseIterable {
        case attack, net, build, defence
        var shots: [RallyTag.Shot] {
            switch self {
            case .attack: [.smash, .drive]
            case .net: [.net, .block]
            case .build: [.clear, .drop]
            case .defence: [.lift]
            }
        }
        var label: LocalizedStringKey { LocalizedStringKey("coach.group." + rawValue) }
        var style: LocalizedStringKey { LocalizedStringKey("coach.style." + rawValue) }
        var detail: LocalizedStringKey { LocalizedStringKey("coach.style." + rawValue + ".detail") }
    }

    enum Length: String, CaseIterable {
        case short, medium, long
        var label: LocalizedStringKey { LocalizedStringKey("coach." + rawValue) }
        init(_ strokes: Int) { self = strokes <= 3 ? .short : (strokes <= 8 ? .medium : .long) }
    }

    /// Conseils d'entraînement courants, du plus prioritaire au moins prioritaire.
    enum Advice: String, CaseIterable {
        case lowerLifts, attack, vary, net, rear, front, rotation, defence, start, finish, split
        var title: LocalizedStringKey { LocalizedStringKey("coach.advice." + rawValue) }
        var drill: LocalizedStringKey { LocalizedStringKey("coach.advice." + rawValue + ".drill") }
    }

    /// En dessous, la répartition des coups ne sert pas à orienter les conseils.
    static let minimumShots = 20

    var rallies = 0, strokes = 0, shots = 0
    var counts = [RallyTag.Shot: Int]()
    var lengths = [Length: Int]()
    var longest: AutoRally?
    var rear: Double?, front: Double?, parallel: Double?
    /// Caméra basse : ni types de coups ni zones, donc ni style ni conseil.
    var limited = false

    /// Frappes reconnues hors service.
    var classified: Int { Group.allCases.reduce(0) { $0 + count($1) } }
    var average: Double { Double(strokes) / Double(max(1, rallies)) }
    var reliable: Bool { !limited && classified >= Self.minimumShots }

    func count(_ group: Group) -> Int { group.shots.reduce(0) { $0 + (counts[$1] ?? 0) } }
    func share(_ group: Group) -> Double { Double(count(group)) / Double(max(1, classified)) }

    var style: Group? {
        guard reliable else { return nil }
        return Group.allCases.max { share($0) < share($1) }
    }

    init(_ review: ShuttleReview, opponent: Bool, doubles: Bool, movement: Movement?) {
        limited = review.lowCamera == true
        for rally in review.sequences where !rally.strokes.isEmpty {
            rallies += 1
            strokes += rally.strokes.count
            lengths[Length(rally.strokes.count), default: 0] += 1
            if rally.strokes.count > (longest?.strokes.count ?? 0) { longest = rally }
            for hit in rally.strokes where hit.mine != opponent {
                shots += 1
                if !limited && hit.shot != .unknown && hit.shot != .serve { counts[hit.shot, default: 0] += 1 }
            }
        }
        guard !limited, let movement, movement.seconds >= 30 else { return }
        rear = movement.zones[6...8].reduce(0, +) / movement.seconds
        front = movement.zones[0...2].reduce(0, +) / movement.seconds
        if doubles { parallel = movement.parallel / movement.seconds }
    }

    /// Trois conseils au plus, toujours au moins deux, sauf si la caméra est trop basse.
    var advice: [Advice] {
        guard !limited else { return [] }
        var list = [Advice]()
        if reliable {
            if share(.defence) >= 0.25 { list.append(.lowerLifts) }
            if share(.attack) < 0.15 { list.append(.attack) }
            if share(.build) >= 0.40 { list.append(.vary) }
            if share(.net) < 0.15 { list.append(.net) }
        }
        if let rear, rear >= 0.40 { list.append(.rear) } else if let front, front >= 0.40 { list.append(.front) }
        if let parallel { list.append(parallel >= 0.60 ? .rotation : (parallel <= 0.35 ? .defence : .split)) }
        if rallies >= 5 {
            if average <= 4 { list.append(.start) } else if average >= 10 { list.append(.finish) }
        }
        for extra in [Advice.split, .start] where list.count < 3 && !list.contains(extra) { list.append(extra) }
        var seen = Set<Advice>()
        return Array(list.filter { seen.insert($0).inserted }.prefix(3))
    }
}

struct MatchGuide: View {
    let review: ShuttleReview
    let opponent: Bool
    let doubles: Bool
    let mine: Movement?
    let other: Movement?
    let playable: Bool
    let play: (Double) -> Void
    @Environment(\.dynamicTypeSize) private var type

    private var side: MatchProfile {
        MatchProfile(review, opponent: opponent, doubles: doubles, movement: opponent ? other : mine)
    }
    private func pct(_ x: Double) -> String { x.formatted(.percent.precision(.fractionLength(0))) }

    var body: some View {
        let profile = side
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            Text("coach.title").font(Brand.TypeStyle.section).accessibilityAddTraits(.isHeader)
            if let style = profile.style {
                VStack(alignment: .leading, spacing: 4) {
                    Label("coach.style", systemImage: "figure.badminton")
                        .font(.subheadline.bold()).foregroundStyle(Brand.accent)
                    Text(style.style).font(.headline)
                    Text(style.detail).font(.callout).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
                ForEach(MatchProfile.Group.allCases, id: \.self) { group in
                    VStack(spacing: 6) {
                        HStack {
                            Text(group.label).font(.subheadline)
                            Spacer()
                            Text(pct(profile.share(group))).font(Brand.TypeStyle.figures)
                        }
                        ProgressView(value: profile.share(group)).tint(Brand.action).accessibilityHidden(true)
                    }.accessibilityElement(children: .combine)
                }
            }
            if profile.rallies > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Label("coach.rhythm", systemImage: "metronome").font(.subheadline.bold()).foregroundStyle(Brand.accent)
                    Text(LocalizedStringKey("coach.rhythm." + MatchProfile.Length(Int(profile.average.rounded())).rawValue))
                        .font(.headline)
                    Text("coach.average \(profile.average.formatted(.number.precision(.fractionLength(1))))").font(.callout)
                }.accessibilityElement(children: .combine)
            }
            if !profile.advice.isEmpty {
                Divider()
                Label("coach.practice", systemImage: "checklist").font(.headline)
                ForEach(Array(profile.advice.enumerated()), id: \.element) { index, advice in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "\(index + 1). ").bold() + Text(advice.title).bold()
                        if let fact = fact(advice, profile) { Text(fact).font(.callout).foregroundStyle(Brand.accent) }
                        Text(advice.drill).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }.accessibilityElement(children: .combine)
                }
            }
        }.analystCard()
    }

    /// Le chiffre du match qui justifie le conseil, quand il existe.
    private func fact(_ advice: MatchProfile.Advice, _ p: MatchProfile) -> LocalizedStringKey? {
        switch advice {
        case .lowerLifts: return key("coach.fact.lift \(pct(p.share(.defence)))")
        case .attack: return key("coach.fact.attack \(pct(p.share(.attack)))")
        case .vary: return key("coach.fact.build \(pct(p.share(.build)))")
        case .net: return key("coach.fact.net \(pct(p.share(.net)))")
        case .rear:
            guard let value = p.rear else { return nil }
            return key("coach.fact.rear \(pct(value))")
        case .front:
            guard let value = p.front else { return nil }
            return key("coach.fact.front \(pct(value))")
        case .rotation, .defence:
            guard let value = p.parallel else { return nil }
            return key("coach.fact.parallel \(pct(value))")
        // Le rythme des échanges est déjà affiché juste au-dessus.
        case .start, .finish, .split: return nil
        }
    }
    private func key(_ value: LocalizedStringKey) -> LocalizedStringKey { value }

    @ViewBuilder var statistics: some View {
        let a = MatchProfile(review, opponent: false, doubles: doubles, movement: mine)
        let b = MatchProfile(review, opponent: true, doubles: doubles, movement: other)
        let profile = opponent ? b : a
        DisclosureGroup("analyst.compare") {
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                pair("analyst.recap.shots", String(a.shots), String(b.shots))
                if !profile.limited {
                    ForEach([RallyTag.Shot.smash, .drive, .clear, .drop, .net, .block, .lift], id: \.self) { shot in
                        pair(LocalizedStringKey("analyst.shot." + shot.rawValue),
                             String(a.counts[shot] ?? 0), String(b.counts[shot] ?? 0))
                    }
                    ForEach(MatchProfile.Group.allCases, id: \.self) { group in
                        pair(group.label, a.reliable ? pct(a.share(group)) : "—", b.reliable ? pct(b.share(group)) : "—")
                    }
                }
            }.padding(.top, Brand.Space.md)
        }.analystCard()
        DisclosureGroup("coach.length") {
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                Text("coach.average \(profile.average.formatted(.number.precision(.fractionLength(1))))")
                ForEach(MatchProfile.Length.allCases, id: \.self) { length in
                    let count = profile.lengths[length] ?? 0
                    HStack { Text(length.label); Spacer(); Text(verbatim: "\(count)/\(profile.rallies)") }
                    ProgressView(value: Double(count) / Double(max(1, profile.rallies))).tint(Brand.action)
                }
                if let rally = profile.longest {
                    Button { play(rally.id) } label: {
                        Label("coach.longest \(rally.strokes.count) \(rally.id.clockLabel)",
                              systemImage: playable ? "play.circle" : "clock")
                    }.disabled(!playable)
                }
            }.padding(.top, Brand.Space.md)
        }.analystCard()
    }

    private func pair(_ title: LocalizedStringKey, _ left: String, _ right: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                column("analyst.mySide", left, !opponent)
                column("analyst.otherSide", right, opponent)
            }
        }
    }
    private func column(_ title: LocalizedStringKey, _ value: String, _ selected: Bool) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption)
            Text(value).monospacedDigit().bold()
        }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(selected ? Brand.accent : Brand.white)
    }
}
