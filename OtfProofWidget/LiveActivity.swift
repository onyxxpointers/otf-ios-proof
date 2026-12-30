import WidgetKit
import SwiftUI
import AppIntents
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

extension TimerAttrs.ContentState {
    var resting: Bool { restEndsAt.map { $0 > Date() } ?? false }
    var colour: Color { Theme.area(resting ? "phy" : area.isEmpty ? "none" : area) }
}

struct CardButton<I: LiveActivityIntent>: View {
    let intent: I
    var symbol = ""
    var word = ""
    let label: String
    let colour: Color

    var body: some View {
        Button(intent: intent) {
            Group {
                if word.isEmpty { Image(systemName: symbol) } else { Text(word) }
            }
            .font(.system(size: 18, weight: .heavy, design: .rounded))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(colour)
            .frame(width: 50, height: 44)
            .background(colour.opacity(0.2), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct TimerButtons: View {
    let state: TimerAttrs.ContentState
    var restOnly = false
    var body: some View {
        HStack(spacing: 8) {
            if state.restEndsAt != nil {
                CardButton(intent: RestMinus15(), word: "-15", label: "Take 15 seconds off", colour: state.colour)
                CardButton(intent: RestPlus15(), word: "+15", label: "Add 15 seconds", colour: state.colour)
            }
            if !restOnly {
                if state.paused {
                    CardButton(intent: ResumeTimer(), symbol: "play.fill", label: "Resume", colour: state.colour)
                } else {
                    CardButton(intent: PauseTimer(), symbol: "pause.fill", label: "Pause", colour: state.colour)
                }
                CardButton(intent: StopTimer(), symbol: "stop.fill", label: "Stop", colour: state.colour)
            }
        }
    }
}

struct LiveActivityView: View {
    let context: ActivityViewContext<TimerAttrs>
    var body: some View {
        let rest = context.attributes.taskName == LiveTimer.restName
        let colour = rest ? Theme.area("phy") : context.state.colour
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Circle().fill(colour).frame(width: 9, height: 9)
                    Text(context.attributes.taskName)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Group {
                    if rest && context.isStale {
                        Text("Over")
                    } else {
                        TimerText(state: context.state)
                    }
                }
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TimerButtons(state: context.state, restOnly: rest)
        }
        .foregroundStyle(Theme.text)
        .padding(14)
    }
}

struct OtfLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerAttrs.self) { context in
            LiveActivityView(context: context)
                .activityBackgroundTint(Theme.background)
                .activitySystemActionForegroundColor(Theme.text)
        } dynamicIsland: { context in
            let rest = context.attributes.taskName == LiveTimer.restName
            let colour = rest ? Theme.area("phy") : context.state.colour
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Circle().fill(colour).frame(width: 9, height: 9)
                        Text(context.attributes.taskName).font(.system(size: 14, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7)
                    }
                    .padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerText(state: context.state)
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(colour)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TimerButtons(state: context.state, restOnly: rest)
                }
            } compactLeading: {
                Circle().stroke(colour, lineWidth: 3).frame(width: 14, height: 14).padding(.leading, 4)
            } compactTrailing: {
                TimerText(state: context.state)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(colour)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: context.state.paused ? "pause.fill" : "timer").foregroundStyle(colour)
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
