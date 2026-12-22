import SwiftUI
import WidgetKit
import ActivityKit

private struct RenewalButtons: View {
    var body: some View {
        HStack(spacing: 10) {
            Link(destination: RenewalAttrs.renewLink) {
                Text("Renew now").font(.subheadline.bold()).padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Color.orange)).foregroundStyle(.black)
            }
            Button(intent: SnoozeSigningIntent()) { Text("Snooze 3h").font(.subheadline) }
                .tint(.gray)
        }
    }
}

private struct RenewalText: View {
    let deadline: Date?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Renew this app").font(.headline)
            if let deadline {
                Text("Stops opening \(deadline.formatted(.dateTime.weekday(.abbreviated).hour().minute()))").font(.caption)
            }
        }
    }
}

struct RenewalCardActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RenewalAttrs.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                RenewalText(deadline: context.state.deadline)
                RenewalButtons()
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.black.opacity(0.9))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { RenewalText(deadline: context.state.deadline) }
                DynamicIslandExpandedRegion(.bottom) { RenewalButtons() }
            } compactLeading: {
                Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(.orange)
            } compactTrailing: {
                Text("Renew").font(.caption2)
            } minimal: {
                Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(.orange)
            }
        }
    }
}
