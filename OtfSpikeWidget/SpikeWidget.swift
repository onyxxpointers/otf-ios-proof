import WidgetKit
import SwiftUI
import ActivityKit

struct SpikeEntry: TimelineEntry {
    let date: Date
}

struct SpikeProvider: TimelineProvider {
    func placeholder(in context: Context) -> SpikeEntry { SpikeEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (SpikeEntry) -> Void) { completion(SpikeEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SpikeEntry>) -> Void) {
        // Read back by the app: proof that the widget opened the same group.
        if Spike.groupAccessible { Spike.defaults?.set(true, forKey: "widgetSaw") }
        completion(Timeline(entries: [SpikeEntry(date: Date())], policy: .never))
    }
}

struct SpikeStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OtfSpike", provider: SpikeProvider()) { _ in
            VStack(alignment: .leading, spacing: 4) {
                Text("OTF spike").font(.headline)
                Text(Spike.groupAccessible ? "group OK" : "group MISSING").font(.caption)
                Text(Spike.group).font(.caption2).lineLimit(2)
                Text("app wrote: \(Spike.defaults?.string(forKey: "appWrote") ?? "nothing")").font(.caption2)
                Text("taps: \(Spike.defaults?.integer(forKey: "taps") ?? 0)").font(.caption2)
            }
            .containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("OTF spike")
        .description("Signing test.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SpikeActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SpikeAttrs.self) { context in
            HStack {
                Text("Spike taps: \(context.state.taps)")
                Spacer()
                Button(intent: SpikeTap()) { Text("Tap") }
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    Button(intent: SpikeTap()) { Text("Tap (\(context.state.taps))") }
                }
            } compactLeading: {
                Text("Spike")
            } compactTrailing: {
                Text("\(context.state.taps)")
            } minimal: {
                Text("\(context.state.taps)")
            }
        }
    }
}

@main
struct SpikeWidgetBundle: WidgetBundle {
    var body: some Widget {
        SpikeStatusWidget()
        SpikeActivity()
        RenewalCardActivity()
    }
}
