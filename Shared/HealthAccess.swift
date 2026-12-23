import Foundation

/// siboot does not turn HealthKit on by itself, so an installed copy may not be signed for it.
enum HealthAccess {
    /// Unreadable entitlements (simulator) count as signed: HealthKit then answers itself.
    static func isSigned(_ entitlements: [String: Any]?) -> Bool {
        guard let entitlements else { return true }
        return entitlements["com.apple.developer.healthkit"] as? Bool == true
    }

    static let title = "Apple Health is off for this copy"
    static let advice = "Steps and sleep will not sync; everything else works. To add it: in siboot open Tools, Entitlements, turn on HealthKit, then install OTF again."
}
