import Foundation

struct ExpiryReminder: Equatable {
    let id: String
    let daysBefore: Int
    let fireAt: Date
}

enum Renewal {
    /// Opens SideStore. Its URL handler (SideStore/DeepLinks/URLHandler.swift) has hosts for
    /// install, source, pairing, certificate and appbackupresponse, but none that refreshes,
    /// so this only brings SideStore to the front.
    static let url = URL(string: "sidestore://")!
    static let category = "EXPIRY"
    static let action = "RENEW"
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

protocol ReminderCenter {
    func removePending(_ ids: [String])
    func removeDelivered(_ ids: [String])
    func add(_ reminder: ExpiryReminder, now: Date)
}

struct ExpiryScheduler {
    static let storedKey = "scheduledExpiry"
    let center: ReminderCenter
    let store: UserDefaults

    /// Replaces whatever was scheduled with reminders for the current profile. When the
    /// expiry date has changed (the app was renewed), warnings already shown go too.
    func refresh(expiration: Date?, now: Date = Date()) {
        center.removePending(ExpiryPlan.ids)
        if store.object(forKey: Self.storedKey) as? Date != expiration { center.removeDelivered(ExpiryPlan.ids) }
        for reminder in ExpiryPlan.reminders(expiration: expiration, now: now) { center.add(reminder, now: now) }
        store.set(expiration, forKey: Self.storedKey)
    }
}
