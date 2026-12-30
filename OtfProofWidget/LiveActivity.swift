import WidgetKit
import SwiftUI
import ActivityKit

func otfClock(_ seconds: TimeInterval) -> String {
    let s = Int(seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

struct TimerText: View {
    let state: TimerAttrs.ContentState
    var body: some View {
        if let rest = state.restEndsAt, rest > Date() {
            Text(timerInterval: Date()...rest, countsDown: true)
        } else if state.paused {
            Text(otfClock(state.pausedElapsed))
        } else {
            Text(state.startedAt, style: .timer)
        }
    }
}

struct TimerButtons: View {
    let state: TimerAttrs.ContentState
    var restOnly = false
    var body: some View {
        HStack(spacing: 10) {
            if state.restEndsAt != nil {
                Button(intent: RestMinus15()) { Image(systemName: "minus.circle.fill") }.accessibilityLabel("Take 15 seconds off")
                Button(intent: RestPlus15()) { Image(systemName: "plus.circle.fill") }.accessibilityLabel("Add 15 seconds")
            }
            if restOnly {
                EmptyView()
            } else if state.paused {
                Button(intent: ResumeTimer()) { Image(systemName: "play.circle.fill") }.accessibilityLabel("Resume")
            } else {
                Button(intent: PauseTimer()) { Image(systemName: "pause.circle.fill") }.accessibilityLabel("Pause")
            }
            if !restOnly {
                Button(intent: StopTimer()) { Image(systemName: "stop.circle.fill") }.accessibilityLabel("Stop")
            }
        }
        .font(.title2)
    }
}

struct LiveActivityView: View {
    let context: ActivityViewContext<TimerAttrs>
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(context.attributes.taskName).font(.caption).bold().lineLimit(1)
                if context.attributes.taskName == LiveTimer.restName && context.isStale {
                    Text("Over").font(.title3).bold()
                } else {
                    TimerText(state: context.state).font(.title3).monospacedDigit().bold()
                }
            }
            Spacer()
            TimerButtons(state: context.state, restOnly: context.attributes.taskName == LiveTimer.restName)
        }
        .padding(.horizontal, 6)
    }
}

struct OtfLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerAttrs.self) { context in
            LiveActivityView(context: context)
                .foregroundStyle(.white)
                .padding(12)
                .background(Color.black.opacity(0.9))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.attributes.taskName).font(.caption).lineLimit(1).padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerText(state: context.state).font(.caption).monospacedDigit()
                        .multilineTextAlignment(.trailing).padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TimerButtons(state: context.state, restOnly: context.attributes.taskName == LiveTimer.restName)
                }
            } compactLeading: {
                Text("OTF").font(.caption2)
            } compactTrailing: {
                TimerText(state: context.state).font(.caption2).monospacedDigit()
                    .multilineTextAlignment(.trailing).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: context.state.paused ? "pause" : "timer")
            }
        }
    }
}

@main
struct OtfProofWidgetBundle: WidgetBundle {
    var body: some Widget {
        OtfLiveActivity()
        ControlsWidget()
        RenewalCardActivity()
    }
}
