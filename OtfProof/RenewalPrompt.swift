import SwiftUI

/// The in-app half of the reminder: a full-screen sheet with exactly two choices.
@MainActor
final class RenewalPromptModel: ObservableObject {
    static let shared = RenewalPromptModel()
    @Published var shown = false
    @Published var deadline: Date?
    @Published var reminders = ""

    func update() async {
        let expiry = RenewalCenter.expiry()
        deadline = expiry
        shown = RenewalSchedule.promptDue(expiry: expiry, now: Date(), snoozedUntil: RenewalCenter.snoozedUntil)
        await RenewalCenter.refresh()
        let count = await RenewalCenter.scheduler.count()
        let next = await RenewalCenter.scheduler.nextDate()
        reminders = next.map { "\(count) silent reminders set, next \($0.formatted(.dateTime.weekday(.abbreviated).hour().minute()))" } ?? "No further reminders set"
    }

    func snooze() {
        shown = false
        Task { await RenewalCenter.snooze() }
    }
}

struct RenewalPromptView: View {
    @ObservedObject var model: RenewalPromptModel
    @AppStorage(Renewal.useShortcutKey) private var useShortcut = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 64)).foregroundStyle(.orange)
            Text("Renew OTF").font(.largeTitle.bold())
            if let deadline = model.deadline {
                Text("It stops opening \(deadline.formatted(.dateTime.weekday(.wide).day().month().hour().minute())).")
                    .font(.title3).multilineTextAlignment(.center)
            }
            Text(Renewal.requirement).font(.headline).multilineTextAlignment(.center)
            Toggle("Use my \"\(Renewal.shortcutName)\" shortcut (optional)", isOn: $useShortcut)
                .font(.footnote)
            Text(model.reminders).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("renewal-status")
            Spacer()
            Button { RenewalCenter.requestRenew() } label: { Text("Renew now").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
            Button { model.snooze() } label: { Text("Snooze 3 hours").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .padding(32)
        .interactiveDismissDisabled()
    }
}
