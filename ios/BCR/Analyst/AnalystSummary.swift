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
                if report.opponent != nil {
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
                    metric(report.doubles ? "analyst.recap.team" : "analyst.recap.distance",
                           decimal(numbers.distance), unit: "m")
                    metric("analyst.recap.average", decimal(numbers.mean), unit: "m/s")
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
