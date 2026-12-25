import SwiftUI

/// The in-app half of the reminder: a full-screen sheet with exactly two choices.
@MainActor
final class RenewalPromptModel: ObservableObject {
    static let shared = RenewalPromptModel()
    @Published var shown = false
    /// A reminder, as opposed to the screen opened by hand.
    @Published var due = false
    @Published var showIcons = false
    /// Only a test changes it, to have the icon picker rebuilt.
    @Published var redraw = 0
    private var opened = false
    @Published var sentence: String?
    @Published var reminders = ""

    func update() async {
        let state = RenewalCenter.state
        let expiry = state.reminderDeadline
        sentence = state == .unsigned ? nil : state.sentence()
        due = RenewalSchedule.promptDue(expiry: expiry, now: Date(), snoozedUntil: RenewalCenter.snoozedUntil)
        shown = due || opened
        await RenewalCenter.refresh()
        let count = await RenewalCenter.scheduler.count()
        let next = await RenewalCenter.scheduler.nextDate()
        reminders = next.map { "\(count) silent reminders set, next \($0.formatted(.dateTime.weekday(.abbreviated).hour().minute()))" } ?? "No further reminders set"
    }

    /// From the web page's buttons, at any time.
    func open(icons: Bool = false) {
        opened = true
        shown = true
        showIcons = icons && IconSwitch.offered
        Task { await update() }
    }

    func close() {
        opened = false
        shown = false
    }

    func snooze() {
        close()
        Task { await RenewalCenter.snooze() }
    }
}

struct RenewalPromptView: View {
    @ObservedObject var model: RenewalPromptModel
    @AppStorage(Renewal.useShortcutKey) private var useShortcut = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: model.due ? "exclamationmark.triangle.fill" : "arrow.clockwise.circle")
                .font(.system(size: 64)).foregroundStyle(model.due ? Color.orange : Color.accentColor)
            Text("Renew OTF").font(.largeTitle.bold())
            if let sentence = model.sentence {
                Text(sentence).font(.title3).multilineTextAlignment(.center)
            }
            Text(Renewal.requirement).font(.headline).multilineTextAlignment(.center)
            Toggle("I made the \"\(Renewal.shortcutName)\" shortcut", isOn: $useShortcut)
                .font(.footnote)
            Text("For nightly renewing, put \"Renewal done\" after SideStore's \"Refresh All Apps\" in your shortcut.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text(model.reminders).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("renewal-status")
            if IconSwitch.offered {
                Button { model.showIcons = true } label: {
                    Text("App icon").font(.footnote).frame(minWidth: 88, minHeight: 44).contentShape(Rectangle())
                }
            }
            Spacer()
            Button { RenewalCenter.requestRenew() } label: { Text("Renew now").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
            if model.due {
                Button { model.snooze() } label: { Text("Snooze 3 hours").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
            } else {
                Button { model.close() } label: { Text("Close").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
        .padding(32)
        .interactiveDismissDisabled()
        .sheet(isPresented: $model.showIcons) { IconPicker(redraw: model.redraw) }
    }
}
