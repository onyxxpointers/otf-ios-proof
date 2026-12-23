import SwiftUI
import HealthKit
import ActivityKit
import WidgetKit
import UserNotifications

@main
struct SpikeApp: App {
    init() { RenewalCenter.install() }
    var body: some Scene { WindowGroup { SpikeView().onOpenURL { RenewalCenter.handle($0) } } }
}

struct SpikeView: View {
    @State private var steps = "not read yet"
    @State private var activity = "not started"
    @State private var taps = 0
    @State private var card = "not shown"
    @State private var stepsRead: String?
    @State private var widgetSaw = false

    private func describe(_ dict: [String: Any]?) -> [String] {
        guard let dict else { return ["none found"] }
        return dict.keys.sorted().map { "\($0) = \(dict[$0]!)" }
    }

    var body: some View {
        let profile = ProvisionProfile.load()
        List {
            Section("Result") {
                Text(SpikeVerdict.health(signed: HealthAccess.isSigned(MachOEntitlements.ofRunningExecutable()), steps: stepsRead))
                Text(SpikeVerdict.widgetGroup(appCanOpen: Spike.groupAccessible, widgetSawIt: widgetSaw))
                Text(SpikeVerdict.buttons(taps: taps))
            }
            Section("Signed entitlements (this binary)") {
                ForEach(describe(MachOEntitlements.ofRunningExecutable()), id: \.self) { Text($0).font(.caption.monospaced()) }
            }
            Section("Provisioning profile") {
                Text("Expires: " + (profile?.expiration?.formatted(date: .abbreviated, time: .shortened) ?? "no profile"))
                ForEach(describe(profile?.entitlements), id: \.self) { Text($0).font(.caption.monospaced()) }
            }
            Section("App group") {
                Text("Resolved: \(Spike.group)")
                Text("Container accessible: \(Spike.groupAccessible ? "yes" : "NO")")
                Text("ALTAppGroups: \((Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String])?.joined(separator: ", ") ?? "absent")")
                Text("Bundle id: \(Bundle.main.bundleIdentifier ?? "?")")
            }
            Section("HealthKit") {
                Text("Steps today: \(steps)")
                Button("Read steps") { Task { await readSteps() } }
            }
            Section("Renewal card (silent)") {
                Button("Show renewal card") { showCard() }
                Text("Card: \(card)").accessibilityIdentifier("card-status")
            }
            Section("Widget and Live Activity") {
                Text("Live Activity: \(activity)")
                Text("Button taps seen by app: \(taps)")
                Button("Start Live Activity") { start() }
                Button("Refresh") { readGroup() }
            }
        }
        .onAppear {
            // The widget shows this value, proving both processes see the same group.
            Spike.defaults?.set(Date().formatted(date: .omitted, time: .standard), forKey: "appWrote")
            readGroup()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func readGroup() {
        taps = Spike.defaults?.integer(forKey: "taps") ?? 0
        widgetSaw = Spike.defaults?.bool(forKey: "widgetSaw") ?? false
    }

    private func showCard() {
        // Without a profile (simulator) the card shows a sample date.
        let deadline = RenewalCenter.expiry() ?? Date().addingTimeInterval(3 * 86400)
        // For the silent reminder that Snooze leaves behind.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        RenewalCenter.showCard(.init(state: .init(deadline: deadline), staleDate: nil, relevanceScore: 0))
        card = Activity<RenewalAttrs>.activities.isEmpty ? "could not start" : "shown"
    }

    private func start() {
        do {
            _ = try Activity<SpikeAttrs>.request(attributes: SpikeAttrs(), content: .init(state: .init(taps: 0), staleDate: nil), pushType: nil)
            activity = "started"
        } catch {
            activity = "failed: \(error.localizedDescription)"
        }
    }

    private func readSteps() async {
        guard HealthAccess.isSigned(MachOEntitlements.ofRunningExecutable()) else {
            steps = "not signed for HealthKit"
            return
        }
        let store = HKHealthStore()
        let type = HKQuantityType(.stepCount)
        do {
            try await store.requestAuthorization(toShare: [], read: [type])
            let start = Calendar.current.startOfDay(for: Date())
            let query = HKStatisticsQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: Date(), options: [])),
                options: .cumulativeSum)
            let total = try await query.result(for: store)?.sumQuantity()?.doubleValue(for: .count())
            steps = total.map { String(Int($0)) } ?? "no data (or read denied)"
            stepsRead = total.map { String(Int($0)) } ?? ""
        } catch {
            steps = "error: \(error.localizedDescription)"
            stepsRead = ""
        }
    }
}
