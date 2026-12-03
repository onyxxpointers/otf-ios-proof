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
        let entries = (0..<12).map { ControlsEntry(date: Date().addingTimeInterval(Double($0) * 30)) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct ControlsWidgetView: View {
    let entry: ControlsEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("OTF controls").font(.caption).bold()
                Spacer()
                if WidgetState.bool("timerRunning") {
                    Text(Date(timeIntervalSince1970: WidgetState.num("timerStartedAt")), style: .timer).font(.caption).monospacedDigit()
                }
            }
            if WidgetState.bool("timerRunning") {
                HStack(spacing: 8) {
                    Text(WidgetState.str("timerTitle").isEmpty ? "activity" : WidgetState.str("timerTitle")).font(.caption2).lineLimit(1)
                    Spacer()
                    Button(intent: PauseTimer()) { Image(systemName: "pause.circle.fill").font(.title3) }
                    Button(intent: StopTimer()) { Image(systemName: "stop.circle.fill").font(.title3) }
                }
            }
            if let rest = SharedStore.restEndsAt(), rest > Date() {
                HStack(spacing: 8) {
                    Text("Rest").font(.caption2)
                    Text(timerInterval: Date()...rest, countsDown: true).font(.caption).monospacedDigit().bold()
                    Spacer()
                    Button(intent: RestMinus15()) { Image(systemName: "minus.15.circle.fill").font(.title3) }
                    Button(intent: RestPlus15()) { Image(systemName: "plus.15.circle.fill").font(.title3) }
                }
            }
            HStack(spacing: 8) {
                Text("Water \(Int(WidgetState.num("waterMl"))) ml").font(.caption2)
                Spacer()
                Button(intent: LogGlass()) { Image(systemName: "drop.circle.fill").font(.title3) }
            }
            if !WidgetState.str("topMit").isEmpty {
                HStack(spacing: 8) {
                    Text(WidgetState.str("topMit")).font(.caption2).lineLimit(1)
                    Spacer()
                    Button(intent: MarkDone()) { Image(systemName: "checkmark.circle.fill").font(.title3) }
                }
            }
            if !WidgetState.str("lastMoney").isEmpty {
                HStack(spacing: 8) {
                    Text(WidgetState.str("lastMoney")).font(.caption2).lineLimit(1)
                    Spacer()
                    Button(intent: FileMoney()) { Image(systemName: "tray.and.arrow.down.fill").font(.caption) }
                }
            }
        }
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
