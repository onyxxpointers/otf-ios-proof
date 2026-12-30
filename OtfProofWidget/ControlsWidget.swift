import WidgetKit
import SwiftUI
import ActivityKit

struct ControlsEntry: TimelineEntry {
    let date: Date
}

struct ControlsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ControlsEntry { ControlsEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (ControlsEntry) -> Void) { completion(ControlsEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ControlsEntry>) -> Void) {
        // State changes reload the timeline explicitly; the only timed change is the rest ending.
        var entries = [ControlsEntry(date: Date())]
        if let rest = SharedStore.restEndsAt(), rest > Date() { entries.append(ControlsEntry(date: rest)) }
        completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(1800))))
    }
}

/// The Lock Screen has room for two short rows.
struct LockControlsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Water \(Int(WidgetState.num("waterMl"))) ml").font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Button(intent: LogGlass()) { Image(systemName: "drop.circle.fill").font(.body) }.accessibilityLabel("Log a glass")
            }
            if !WidgetState.str("topMit").isEmpty {
                HStack(spacing: 6) {
                    Text(WidgetState.str("topMit")).font(.caption).lineLimit(1)
                    Spacer(minLength: 0)
                    Button(intent: MarkDone()) { Image(systemName: "checkmark.circle.fill").font(.body) }.accessibilityLabel("Mark done")
                }
            }
        }
        .buttonStyle(.plain)
        .containerBackground(for: .widget) { Color.clear }
    }
}

struct ControlsWidgetView: View {
    let entry: ControlsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryRectangular { LockControlsView() } else { home }
    }

    @ViewBuilder private var home: some View {
        let timer = SharedStore.timer()
        VStack(alignment: .leading, spacing: 8) {
            if family != .systemSmall || timer.running {
                HStack {
                    Text("OTF").font(.caption).bold()
                    Spacer()
                    if timer.paused {
                        Text(otfClock(timer.elapsed(at: Date()))).font(.caption).monospacedDigit()
                    } else if timer.running {
                        Text(timer.effectiveStart, style: .timer).font(.caption).monospacedDigit()
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            if timer.running {
                HStack(spacing: 8) {
                    Text(SharedStore.taskName()).font(.caption2).lineLimit(1)
                    Spacer()
                    if timer.paused {
                        Button(intent: ResumeTimer()) { Image(systemName: "play.circle.fill").font(.title3) }.accessibilityLabel("Resume")
                    } else {
                        Button(intent: PauseTimer()) { Image(systemName: "pause.circle.fill").font(.title3) }.accessibilityLabel("Pause")
                    }
                    Button(intent: StopTimer()) { Image(systemName: "stop.circle.fill").font(.title3) }.accessibilityLabel("Stop")
                }
            }
            if let rest = SharedStore.restEndsAt(), rest > Date() {
                HStack(spacing: 8) {
                    Text("Rest").font(.caption2)
                    Text(timerInterval: Date()...rest, countsDown: true).font(.caption).monospacedDigit().bold()
                    Spacer()
                    Button(intent: RestMinus15()) { Image(systemName: "minus.15.circle.fill").font(.title3) }.accessibilityLabel("Take 15 seconds off")
                    Button(intent: RestPlus15()) { Image(systemName: "plus.15.circle.fill").font(.title3) }.accessibilityLabel("Add 15 seconds")
                }
            }
            HStack(spacing: 8) {
                Text("Water \(Int(WidgetState.num("waterMl"))) ml").font(.caption2)
                Spacer()
                Button(intent: LogGlass()) { Image(systemName: "drop.circle.fill").font(.title3) }.accessibilityLabel("Log a glass")
            }
            if !WidgetState.str("topMit").isEmpty {
                HStack(spacing: 8) {
                    Text(WidgetState.str("topMit")).font(.caption2).lineLimit(2)
                    Spacer()
                    Button(intent: MarkDone()) { Image(systemName: "checkmark.circle.fill").font(.title3) }.accessibilityLabel("Mark done")
                }
            }
            if !WidgetState.str("lastMoney").isEmpty {
                HStack(spacing: 8) {
                    Text(WidgetState.str("lastMoney")).font(.caption2).lineLimit(1)
                    Spacer()
                    Button(intent: FileMoney()) { Image(systemName: "tray.and.arrow.down.fill").font(.caption) }.accessibilityLabel("Say why")
                }
            }
        }
        .foregroundStyle(.white)
        .padding(10)
        .containerBackground(for: .widget) { Color.black.opacity(0.9) }
    }
}

struct ControlsWidget: Widget {
    let kind = "OtfControls"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ControlsProvider()) { entry in
            ControlsWidgetView(entry: entry)
        }
        .configurationDisplayName("OTF controls")
        .description("Timer, rest, water, must-do and money, without opening the app.")
        .supportedFamilies([.systemMedium, .systemSmall, .accessoryRectangular])
    }
}
