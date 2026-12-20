import SwiftUI
import WidgetKit

@main
struct BCRWidgets: WidgetBundle {
    var body: some Widget {
        RatingWidget()
        NationalWidget()
    }
}

private struct RatingWidget: Widget {
    var body: some WidgetConfiguration { configuration(national: false) }
}

private struct NationalWidget: Widget {
    var body: some WidgetConfiguration { configuration(national: true) }
}

@MainActor
private func configuration(national: Bool) -> some WidgetConfiguration {
    StaticConfiguration(kind: national ? "BCR.National" : "BCR.Rating", provider: Provider()) { entry in
        RankingCard(entry: entry, national: national)
            .environment(\.locale, Locale(identifier: entry.snapshot?.language ?? Locale.current.identifier))
            .widgetURL(URL(string: "bcr-player://profile"))
    }
    .configurationDisplayName(Text(national ? "widget.canada" : "widget.bcr"))
    .description(Text(national ? "widget.canada.detail" : "widget.bcr.detail"))
    .supportedFamilies([.systemSmall, .systemMedium])
}

private struct RankingEntry: TimelineEntry {
    let date: Date
    let snapshot: PlayerSnapshot?
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> RankingEntry { RankingEntry(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (RankingEntry) -> Void) {
        completion(RankingEntry(date: .now, snapshot: PlayerSnapshot.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<RankingEntry>) -> Void) {
        let entry = RankingEntry(date: .now, snapshot: PlayerSnapshot.read())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(3600))))
    }
}

private struct RankingCard: View {
    @Environment(\.widgetFamily) private var family
    let entry: RankingEntry
    let national: Bool

    private var rows: [PlayerSnapshot.Row] {
        guard let snapshot = entry.snapshot else { return [] }
        return national ? snapshot.national : snapshot.bcr
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "leaf.fill").widgetAccentable()
                Text(verbatim: national ? "Badminton Canada" : "BCR")
                    .fontWeight(.black)
                Spacer(minLength: 0)
                if family == .systemMedium, let updated = entry.snapshot?.updated {
                    Text(updated, format: .dateTime.day().month(.abbreviated)).foregroundStyle(.secondary)
                }
            }
            .font(.caption.bold())
            if let first = rows.first {
                Spacer(minLength: 0)
                if family == .systemSmall || rows.count == 1 {
                    discipline(first)
                    HStack(alignment: .center, spacing: 6) {
                        rank(first).font(.system(.largeTitle, design: .rounded, weight: .black))
                        movement(first)
                    }
                    value(first).font(.subheadline.bold())
                    if let edition = first.edition {
                        Text(verbatim: edition).font(.caption2).foregroundStyle(.secondary)
                    } else if family == .systemSmall, let updated = entry.snapshot?.updated {
                        Text(updated, format: .dateTime.day().month(.abbreviated)).font(.caption2)
                    }
                } else {
                    ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { index, row in
                        if index != 0 { Divider().overlay(.white.opacity(0.22)) }
                        HStack(spacing: 6) {
                            rank(row).font(.system(.headline, design: .rounded, weight: .black))
                            movement(row)
                            discipline(row)
                            Spacer(minLength: 0)
                            value(row).font(.caption.bold())
                        }
                    }
                }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                Text(entry.snapshot == nil ? "widget.connect" : "widget.empty")
                    .font(.subheadline.bold()).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .privacySensitive()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .lineLimit(1).minimumScaleFactor(0.68)
        .monospacedDigit()
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.59, green: 0.01, blue: 0.13), Color(white: 0.085), .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func discipline(_ row: PlayerSnapshot.Row) -> some View {
        Text(verbatim: [row.discipline, row.area].filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.caption.weight(.semibold))
    }

    private func rank(_ row: PlayerSnapshot.Row) -> some View {
        Text(verbatim: row.rank.map { "#\($0)" } ?? "—")
    }

    @ViewBuilder private func movement(_ row: PlayerSnapshot.Row) -> some View {
        if let previous = row.previous, let rank = row.rank, previous != rank {
            Label("\(abs(previous - rank))", systemImage: previous > rank ? "arrow.up" : "arrow.down")
                .font(.caption2.bold()).fixedSize()
                .foregroundStyle(previous > rank ? Color.mint : Color.orange)
        }
    }

    @ViewBuilder private func value(_ row: PlayerSnapshot.Row) -> some View {
        if let value = row.value {
            if national { Text("widget.points \(value)") } else { Text("widget.rating \(value)") }
        }
    }
}
