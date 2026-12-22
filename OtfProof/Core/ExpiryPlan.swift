import Foundation

struct ExpiryReminder: Equatable {
    let id: String
    let daysBefore: Int
    let fireAt: Date
}

enum ExpiryPlan {
    static let ids = ["profile-expiry-3d", "profile-expiry-1d"]

    /// Reminders still in the future; empty when there is no profile.
    static func reminders(expiration: Date?, now: Date) -> [ExpiryReminder] {
        guard let expiration else { return [] }
        return zip(ids, [3, 1]).compactMap { id, days in
            let fire = expiration.addingTimeInterval(-Double(days) * 86400)
            return fire > now ? ExpiryReminder(id: id, daysBefore: days, fireAt: fire) : nil
        }
    }
}
