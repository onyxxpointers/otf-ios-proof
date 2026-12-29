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
    /// The "Renewal done" action ran, after the refresh in the person's shortcut. No date
    /// came with it either, and the app cannot check it.
    var shortcutAt: Date?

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

/// Who said a renewal happened, when nothing gave its end date.
enum RenewalClaim: Equatable {
    case person, shortcut
}

enum SigningState: Equatable {
    /// The end date is known. `renewedAt` is set when a renewal reported it.
    case exact(until: Date, renewedAt: Date?)
    /// Reported on a known day; the end date is estimated as that day plus seven.
    case about(until: Date, renewedAt: Date, by: RenewalClaim)
    /// Still running after the last known date, so it was renewed; until when is unknown.
    case renewedSince(Date)
    /// No profile (simulator).
    case unsigned

    static func resolve(bundled: Date?, record: SigningRecord, now: Date) -> SigningState {
        let exact = [bundled, record.reportedUntil].compactMap { $0 }.max()
        var claims: [(at: Date, by: RenewalClaim)] = []
        if let date = record.confirmedAt { claims.append((date, .person)) }
        if let date = record.shortcutAt { claims.append((date, .shortcut)) }
        let claim = claims.max { $0.at < $1.at }
        let estimate = claim?.at.addingTimeInterval(SigningRecord.lifetime)
        // A known date within a day of the estimate, or later, wins over it.
        if let claim, let estimate, estimate > now, exact.map({ $0 < estimate.addingTimeInterval(-86400) }) ?? true {
            return .about(until: estimate, renewedAt: claim.at, by: claim.by)
        }
        guard let exact else { return .unsigned }
        if exact > now {
            return .exact(until: exact, renewedAt: exact == record.reportedUntil ? record.reportedAt : nil)
        }
        return .renewedSince(max(exact, estimate ?? exact))
    }

    /// The date reminders aim at. Never shown as fact.
    var reminderDeadline: Date? {
        switch self {
        case .exact(let until, _), .about(let until, _, _): return until
        // Still running past every known date: renewals work. There is no date to warn
        // about, and asking on every opening would only be noise.
        case .renewedSince, .unsigned: return nil
        }
    }

    /// Set when there is no date at all to go by.
    var unknownSince: Date? {
        if case .renewedSince(let date) = self { return date }
        return nil
    }

    /// What the page's Settings is told: a date only when renewal looks to be failing, which is
    /// a last day with no newer date and nothing reported. SideStore reports nothing and does
    /// not change the bundle, so before that day there is nothing to say either way.
    func settings(now: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> (expires: Date?, sentence: String) {
        let fine = (expires: Date?.none, sentence: "No renewal problem seen.")
        switch self {
        case .exact(let until, _):
            return until.timeIntervalSince(now) <= Renewal.warning ? (until, sentence(locale: locale, timeZone: timeZone)) : fine
        case .about(let until, _, _):
            return until.timeIntervalSince(now) <= Renewal.warning ? (nil, sentence(locale: locale, timeZone: timeZone)) : fine
        case .renewedSince, .unsigned:
            return fine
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
        case .about(let until, let renewed, .person):
            return "Renewed \(text(renewed, "dMMM")), good until about \(text(until, "dMMM"))."
        case .about(let until, let renewed, .shortcut):
            return "A renewal was reported on \(text(renewed, "dMMM")), so good until about \(text(until, "dMMM"))."
        case .renewedSince(let date):
            return "Renewed after \(text(date, "dMMM")). The new end date is not known."
        case .unsigned:
            return "No signing date."
        }
    }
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
        out.shortcutAt = nil
        return out
    }
}
