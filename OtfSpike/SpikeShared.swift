import Foundation
import ActivityKit
import AppIntents
import WidgetKit

enum Spike {
    static let group = AppGroup.resolve(base: "group.otf.spike")
    static var defaults: UserDefaults? { UserDefaults(suiteName: group) }
    static var groupAccessible: Bool { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil }
}

struct SpikeAttrs: ActivityAttributes {
    struct ContentState: Codable, Hashable { var taps: Int }
}

struct SpikeTap: LiveActivityIntent {
    static var title: LocalizedStringResource = "Count a tap"
    func perform() async throws -> some IntentResult {
        for activity in Activity<SpikeAttrs>.activities {
            let next = activity.content.state.taps + 1
            Spike.defaults?.set(next, forKey: "taps")
            await activity.update(.init(state: .init(taps: next), staleDate: nil))
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
