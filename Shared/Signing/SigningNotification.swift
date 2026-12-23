import Foundation
import UserNotifications

func renewalDeadline(_ expiry: Date?) -> String {
    expiry.map { $0.formatted(.dateTime.weekday(.abbreviated).hour().minute()) } ?? "soon"
}

/// Silent backup reminders in their own category: no sound (so no vibration) and passive,
/// so they never light the screen or interrupt.
struct SigningNotifications: ReminderBackend {
    private let prefix = "signing-"
    /// A reminder aimed at an estimated date must not state it.
    var dateIsKnown: @Sendable () -> Bool = {
        SigningState.resolve(bundled: ProvisionProfile.load()?.expiration, record: .load(), now: Date()).knownExpiry != nil
    }

    static func content(expiry: Date?) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "App signature expires \(renewalDeadline(expiry))"
        content.body = "Open OTF and tap Renew now, or it stops opening. \(Renewal.requirement)"
        content.categoryIdentifier = Renewal.category
        content.threadIdentifier = Renewal.category
        content.sound = nil
        content.interruptionLevel = .passive
        return content
    }

    var endIsUnknown: @Sendable () -> Bool = {
        SigningState.resolve(bundled: ProvisionProfile.load()?.expiration, record: .load(), now: Date()).unknownSince != nil
    }

    static func unknownEndContent() -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Did OTF get renewed?"
        content.body = "OTF does not know when it stops opening. Open it to answer, or renew."
        content.categoryIdentifier = Renewal.unknownCategory
        content.threadIdentifier = Renewal.category
        content.sound = nil
        content.interruptionLevel = .passive
        return content
    }

    private func id(_ id: UUID) -> String { prefix + id.uuidString }

    func scheduled() async -> Set<UUID> {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return Set(pending.compactMap { $0.identifier.hasPrefix(prefix) ? UUID(uuidString: String($0.identifier.dropFirst(prefix.count))) : nil })
    }

    func schedule(_ uuid: UUID, at date: Date, expiry: Date?) async throws {
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id(uuid), content: endIsUnknown() ? Self.unknownEndContent() : Self.content(expiry: dateIsKnown() ? expiry : nil), trigger: trigger))
    }

    func cancel(_ uuid: UUID) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id(uuid)])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id(uuid)])
    }
}
