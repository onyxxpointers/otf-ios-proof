import Foundation

/// Every message the dashboard can send to the app.
enum PageCommand: String, CaseIterable {
    case timerStart, timerStop, timerPause, timerResume
    /// Sent by the app's own script whenever the page stores its timer.
    case timerState
    case restStart, restAdjust, restSkip
    case waterLog, taskDone, moneyLine, moneyMoved
    case storePasscode, faceNow, profileInfo
    case renew, icons
    case reminders
    /// Sent by the app's own script about a card payment (see `WaitingPayments`).
    case payTaken, overlayClosed

    init?(message: [String: Any]) {
        guard let name = message["cmd"] as? String else { return nil }
        self.init(rawValue: name)
    }
}
