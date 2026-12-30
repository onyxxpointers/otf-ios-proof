import WidgetKit
import SwiftUI
import AppIntents

struct DayEntry: TimelineEntry {
    let date: Date
    let day: DaySummary?
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { DayEntry(date: Date(), day: nil) }
    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(DayEntry(date: Date(), day: DaySummary.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        // The app reloads this whenever the day changes; at midnight yesterday's ring goes.
        let now = Date()
        var entries = [DayEntry(date: now, day: DaySummary.load())]
        if let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) {
            entries.append(DayEntry(date: midnight, day: nil))
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(1800))))
    }
}

/// One arc for each area, as long as its share of the day, filling as it gets done.
struct DayRing: View {
    let day: DaySummary?
    let line: CGFloat

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            let areas = day?.areas.filter { $0.t > 0 } ?? []
            let total = max(1, areas.reduce(0) { $0 + $1.t })
            let gap = areas.count > 1 ? (line + 3) / (.pi * (side - line)) : 0
            ZStack {
                if areas.isEmpty {
                    Circle().stroke(Theme.area("none").opacity(0.28), lineWidth: line)
                }
                ForEach(Array(areas.enumerated()), id: \.offset) { i, a in
                    let start = CGFloat(areas.prefix(i).reduce(0) { $0 + $1.t }) / CGFloat(total) + gap / 2
                    let length = max(0.001, CGFloat(a.t) / CGFloat(total) - gap)
                    arc(start, length).stroke(Theme.area(a.k).opacity(0.28), style: StrokeStyle(lineWidth: line, lineCap: .round))
                    if a.d > 0 {
                        arc(start, length * CGFloat(a.d) / CGFloat(a.t))
                            .stroke(Theme.area(a.k), style: StrokeStyle(lineWidth: line, lineCap: .round))
                            .widgetAccentable()
                    }
                }
            }
            .rotationEffect(.degrees(-90))
            .padding(line / 2)
            .frame(width: side, height: side)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
    }

    private func arc(_ from: CGFloat, _ length: CGFloat) -> some Shape {
        Circle().trim(from: from, to: min(1, from + length))
    }
}

/// The ring with "2 of 9" inside.
struct CountedRing: View {
    let day: DaySummary?
    var line: CGFloat = 11

    var body: some View {
        DayRing(day: day, line: line)
            .overlay {
                VStack(spacing: -2) {
                    if let day, day.total > 0 {
                        Text("\(day.done)").font(.system(size: 26, weight: .heavy, design: .rounded))
                        Text("of \(day.total)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet)
                    } else {
                        Text("OTF").font(.system(size: 17, weight: .heavy, design: .rounded))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(line + 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(day.map { "\($0.done) of \($0.total) done" } ?? "OTF")
    }
}

struct WaterButton: View {
    var body: some View {
        Button(intent: LogGlass()) {
            HStack(spacing: 4) {
                Image(systemName: "drop.fill")
                Text("+250 ml")
            }
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(Theme.water)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(Theme.water.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Log a glass")
    }
}

struct SmallDay: View {
    let day: DaySummary?
    var body: some View {
        VStack(spacing: 8) {
            CountedRing(day: day)
            WaterButton()
        }
    }
}

struct MediumDay: View {
    let day: DaySummary?

    var body: some View {
        HStack(spacing: 14) {
            CountedRing(day: day).aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 4) {
                if let day, !day.next.isEmpty {
                    ForEach(day.next.prefix(3), id: \.title) { thing in row(thing) }
                } else {
                    Text(day == nil ? "Open OTF to see today" : day?.total == 0 ? "Nothing planned" : "All done")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.quiet)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// Only the circle ticks: a tap on the words opens the app, so a stray one completes nothing.
    private func row(_ thing: DaySummary.Thing) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(thing.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if !thing.h.isEmpty {
                    Text(thing.h).font(.system(size: 11)).foregroundStyle(Theme.quiet)
                }
            }
            Spacer(minLength: 0)
            Button(intent: TickThing(name: thing.title)) {
                Image(systemName: "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.area(thing.k))
                    .widgetAccentable()
                    .frame(width: 36)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done: \(thing.title)")
        }
        .frame(maxHeight: .infinity)
    }
}

/// Lock Screen, round: the ring and the count.
struct CircleDay: View {
    let day: DaySummary?
    var body: some View {
        DayRing(day: day, line: 5)
            .overlay {
                Text(day.map { "\($0.done)/\($0.total)" } ?? "OTF")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(9)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(day.map { "\($0.done) of \($0.total) done" } ?? "OTF")
    }
}

/// Lock Screen, wide: what is next.
struct NextUpRow: View {
    let day: DaySummary?
    var body: some View {
        let thing = day?.next.first
        VStack(alignment: .leading, spacing: 1) {
            Text(thing.map { $0.h.isEmpty ? "Next up" : "Next up \u{B7} \($0.h)" } ?? "Today")
                .font(.system(size: 13, weight: .semibold))
                .widgetAccentable()
            Text(thing?.title ?? (day == nil ? "Open OTF" : "Nothing left"))
                .font(.system(size: 15, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct DayWidgetView: View {
    let entry: DayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            CircleDay(day: entry.day).containerBackground(for: .widget) { Color.clear }
        case .accessoryRectangular:
            NextUpRow(day: entry.day).containerBackground(for: .widget) { Color.clear }
        default:
            Group {
                if family == .systemSmall { SmallDay(day: entry.day) } else { MediumDay(day: entry.day) }
            }
            .foregroundStyle(Theme.text)
            .containerBackground(for: .widget) { Theme.background }
        }
    }
}

struct ControlsWidget: Widget {
    let kind = "OtfControls"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DayProvider()) { entry in
            DayWidgetView(entry: entry)
        }
        .configurationDisplayName("Your day")
        .description("The day\u{2019}s ring, what is next, and water.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}
