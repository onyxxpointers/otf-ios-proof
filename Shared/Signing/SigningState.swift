import Foundation

/// What the app may honestly say about its signature.
///
/// siboot and SideStore renew by installing a new profile in iOS. The bundle, and with it
/// `embedded.mobileprovision`, stays as it was, and no API lets an app read the profiles
/// installed on the phone. So the app knows only what the bundle says, what the renewal
/// itself reported, what the person confirmed, and the fact that it is still running.
struct SigningRecord: Codable, Equatable {
    /// End date reported by the renewal (phone/otf-renew.py reads it from siboot).
    var reportedUntil: Date?
    var reportedAt: Date?
    /// The person said a renewal finished; no date came with it.
    var confirmedAt: Date?

    static let key = "signingRecord"
    /// A free Apple Account's profile lasts seven days.
    static let lifetime: TimeInterval = 7 * 86400

    static func load(_ store: UserDefaults = .standard) -> SigningRecord {
        store.data(forKey: key).flatMap { try? JSONDecoder().decode(SigningRecord.self, from: $0) } ?? SigningRecord()
    }

    func save(_ store: UserDefaults = .standard) {
        store.set(try? JSONEncoder().encode(self), forKey: SigningRecord.key)
    }
}

enum SigningState: Equatable {
    /// The end date is known. `renewedAt` is set when a renewal reported it.
    case exact(until: Date, renewedAt: Date?)
    /// Renewed on a known day; the end date is that day plus seven.
    case about(until: Date, renewedAt: Date)
    /// Still running after the last known date, so it was renewed; until when is unknown.
    case renewedSince(Date)
    /// No profile (simulator).
    case unsigned

    static func resolve(bundled: Date?, record: SigningRecord, now: Date) -> SigningState {
        let exact = [bundled, record.reportedUntil].compactMap { $0 }.max()
        if let confirmed = record.confirmedAt {
            let until = confirmed.addingTimeInterval(SigningRecord.lifetime)
            // A known date within a day of the estimate, or later, wins over it.
            if until > now, exact.map({ $0 < until.addingTimeInterval(-86400) }) ?? true {
                return .about(until: until, renewedAt: confirmed)
            }
        }
        guard let exact else { return .unsigned }
        if exact > now {
            return .exact(until: exact, renewedAt: exact == record.reportedUntil ? record.reportedAt : nil)
        }
        let estimate = record.confirmedAt?.addingTimeInterval(SigningRecord.lifetime)
        return .renewedSince(max(exact, estimate ?? exact))
    }

    /// The date reminders aim at. Never shown as fact.
    var reminderDeadline: Date? {
        switch self {
        case .exact(let until, _), .about(let until, _): return until
        // A renewal made while reminders were showing lasts at least this long.
        case .renewedSince(let date): return date.addingTimeInterval(4 * 86400)
        case .unsigned: return nil
        }
    }

    /// Only a date that is really known.
    var knownExpiry: Date? {
        if case .exact(let until, _) = self { return until }
        return nil
    }

    func sentence(locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        func text(_ date: Date, _ template: String) -> String {
            let f = DateFormatter()
            f.locale = locale
            f.timeZone = timeZone
            f.setLocalizedDateFormatFromTemplate(template)
            return f.string(from: date)
        }
        switch self {
        case .exact(let until, let renewed):
            if let renewed { return "Renewed \(text(renewed, "dMMM")), good until \(text(until, "EEEdMMMHHmm"))." }
            return "It stops opening \(text(until, "EEEdMMMHHmm"))."
        case .about(let until, let renewed):
            return "Renewed \(text(renewed, "dMMM")), good until about \(text(until, "dMMM"))."
        case .renewedSince(let date):
            return "Renewed after \(text(date, "dMMM")). The new end date is not known."
        case .unsigned:
            return "No signing date."
        }
    }
}

/// Which renewal tool "Renew now" uses.
enum RenewRoute: Equatable {
    case shortcut, sideStore, unavailable

    static func choose(shortcutSetUp: Bool, sideStoreInstalled: Bool) -> RenewRoute {
        if shortcutSetUp { return .shortcut }
        return sideStoreInstalled ? .sideStore : .unavailable
    }

    static let unavailableLine = "Make the \u{201C}Renew OTF\u{201D} shortcut from the setup guide, then switch it on in this screen."
}

/// `otfrenew://renewed?until=<unix seconds>`, opened by a renewal that succeeded.
enum RenewalReport {
    static func apply(_ url: URL, to record: SigningRecord, now: Date) -> SigningRecord? {
        guard url.scheme == "otfrenew", url.host == "renewed",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "until" })?.value,
              let seconds = TimeInterval(value) else { return nil }
        let until = Date(timeIntervalSince1970: seconds)
        // Anything else can open this link, so only a plausible free-account date counts.
        guard until > now, until <= now.addingTimeInterval(SigningRecord.lifetime + 86400) else { return nil }
        var out = record
        out.reportedUntil = until
        out.reportedAt = now
        out.confirmedAt = nil
        return out
    }
}
