import WidgetKit
import SwiftUI
import ActivityKit

struct LiveActivityView: View {
    let context: ActivityViewContext<TimerAttrs>
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(context.attributes.taskName).font(.caption).bold()
                if let rest = context.state.restEndsAt {
                    Text(timerInterval: Date()...rest, countsDown: true).font(.title3).monospacedDigit().bold()
                } else {
                    Text(context.state.startedAt, style: .timer).font(.title3).monospacedDigit()
                }
            }
            Button(intent: RestMinus15()) {
                Image(systemName: "minus.15.circle.fill").font(.title2)
            }
            Button(intent: RestPlus15()) {
                Image(systemName: "plus.15.circle.fill").font(.title2)
            }
        }
        .padding(.horizontal, 6)
    }
}

struct OtfLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerAttrs.self) { context in
            LiveActivityView(context: context)
                .padding(12)
                .background(Color.black.opacity(0.9))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.attributes.taskName).font(.caption)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack {
                        Button(intent: RestMinus15()) { Image(systemName: "minus.15.circle.fill") }
                        Button(intent: RestPlus15()) { Image(systemName: "plus.15.circle.fill") }
                    }
                }
            } compactLeading: {
                Text("OTF").font(.caption2)
            } compactTrailing: {
                if let rest = context.state.restEndsAt {
                    Text(timerInterval: Date()...rest, countsDown: true).font(.caption2).monospacedDigit()
                } else {
                    Text(context.state.startedAt, style: .timer).font(.caption2).monospacedDigit()
                }
            } minimal: {
                Image(systemName: "timer")
            }
        }
    }
}

@main
struct OtfProofWidgetBundle: WidgetBundle {
    var body: some Widget {
        OtfLiveActivity()
        ControlsWidget()
    }
}
