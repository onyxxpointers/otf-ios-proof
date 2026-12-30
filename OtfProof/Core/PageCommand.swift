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
    /// The page's own Look setting, so the status bar can match it.
    case look

    init?(message: [String: Any]) {
        guard let name = message["cmd"] as? String else { return nil }
        self.init(rawValue: name)
    }
}

/// What `{cmd:"look", choice}` asks for. `auto`, and anything unknown, leaves it to the phone.
enum LookChoice: String {
    case auto, light, dark

    init(message: [String: Any]) {
        self = (message["choice"] as? String).flatMap(LookChoice.init(rawValue:)) ?? .auto
    }
}
