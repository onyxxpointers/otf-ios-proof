import ActivityKit
import AppIntents
import Foundation

/// The renewal card. Shared by app and widget extension.
struct RenewalAttrs: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var deadline: Date?
    }
    /// Delivered to the containing app, which then opens SideStore: a Live Activity link
    /// cannot open another app directly.
    static let renewLink = URL(string: "otfrenew://renew")!
}

/// Filled in by the app at launch. The intent below is performed in the app's process, but
/// its type also has to compile into the widget, which cannot use UIKit's application object.
enum SigningActions {
    static var snooze: () async -> Void = {}
}

struct SnoozeSigningIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Snooze the renewal card"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await SigningActions.snooze()
        return .result()
    }
}
