import Foundation

/// `otfproof://pay?amount=...&shop=...&t=...`: a card payment on its way to the page's expense
/// form. The app only carries it; the page reads it and saves nothing without a tap.
enum PayLink {
    static let scheme = "otfproof"
    static let host = "pay"
    static let limit = 900

    static func matches(_ url: URL) -> Bool {
        url.scheme?.lowercased() == scheme && url.host?.lowercased() == host
    }

    /// Still percent-encoded and otherwise untouched. A query that is too long is refused
    /// whole: a cut amount would read as a smaller one.
    static func query(from url: URL) -> String? {
        guard matches(url),
              let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery,
              !q.isEmpty, q.utf16.count <= limit else { return nil }
        return q
    }

    /// The same query, built from the fields of the Shortcuts action. A value the phone left
    /// empty is fine: the form opens and it is typed there.
    static func query(amount: String?, merchant: String?, card: String?, at date: Date, timeZone: TimeZone = .current) -> String {
        func trimmed(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        /// Names may be shortened.
        func name(_ s: String?, _ longest: Int) -> String {
            var out = String.UnicodeScalarView()
            out.append(contentsOf: trimmed(s).unicodeScalars.prefix(longest))
            return String(out)
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func pair(_ key: String, _ value: String) -> String {
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.timeZone = timeZone
        stamp.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

        // An amount is never shortened; one too long to be a sum of money is left out.
        let sum = trimmed(amount)
        var parts = [pair("amount", sum.unicodeScalars.count <= 40 ? sum : ""),
                     pair("shop", name(merchant, 60)),
                     pair("card", name(card, 40)),
                     pair("t", stamp.string(from: date))]
        // Long names in another script grow eightfold and more when encoded.
        if parts.joined(separator: "&").utf16.count > limit { parts.remove(at: 2) }
        if parts.joined(separator: "&").utf16.count > limit { parts.remove(at: 1) }
        return parts.joined(separator: "&")
    }

    /// Hands the query to the page as a string literal, never as script. A page that has no
    /// hook yet gets it in the address, where it waits for the unlock just the same.
    static func script(_ query: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: query, options: [.fragmentsAllowed])) ?? Data("\"\"".utf8)
        let s = String(decoding: data, as: UTF8.self)
        return "window.otfNativeOpen ? window.otfNativeOpen('pay', \(s)) : (window.location.href = './#pay?' + \(s)); true"
    }
}

/// Holds a payment until the page has loaded. The newest one wins and each is handed over once.
struct PayInbox {
    private var waiting: String?

    mutating func put(_ query: String) { waiting = query }

    mutating func take() -> String? {
        defer { waiting = nil }
        return waiting
    }

    /// The page could not run it (its process had been ended): kept for the reload, unless a
    /// newer one has arrived.
    mutating func giveBack(_ query: String) {
        if waiting == nil { waiting = query }
    }
}
