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
        // Not over an open sheet: the next payment waits here, on disk, until the form is done.
        return "document.documentElement.classList.contains('has-overlay') ? false : "
            + "(window.otfNativeOpen ? window.otfNativeOpen('pay', \(s)) : (window.location.href = './#pay?' + \(s)), true)"
    }
}

/// Payments waiting for the page, kept on disk so that closing the app loses none. One at a
/// time is handed over, oldest first, and it is removed only when the page has taken it.
struct WaitingPayments {
    struct Item: Codable, Equatable {
        let query: String
        let at: Date
    }

    static let most = 20
    static let life: TimeInterval = 14 * 86400

    private let file: URL
    /// Handed to the page that is loaded now, and not yet taken by it.
    private var sent: String?

    init(file: URL) { self.file = file }

    /// nil when the file is there but cannot be read, so that it is not written over.
    private func load(_ now: Date) -> [Item]? {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        guard let data = try? Data(contentsOf: file) else { return nil }
        // A damaged file holds nothing that could be opened.
        let items = (try? JSONDecoder().decode([Item].self, from: data)) ?? []
        return items.filter { now.timeIntervalSince($0.at) < Self.life }
    }

    private func save(_ items: [Item]) {
        guard !items.isEmpty else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(items).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func all(now: Date = Date()) -> [Item] { load(now) ?? [] }

    mutating func add(_ query: String, now: Date = Date()) {
        guard var items = load(now), !items.contains(where: { $0.query == query }) else { return }
        items.append(Item(query: query, at: now))
        save(Array(items.suffix(Self.most)))
    }

    /// What to hand over now; nothing while the page still has one to take.
    mutating func handOver(now: Date = Date()) -> String? {
        guard let items = load(now) else { return nil }
        if let sent, items.contains(where: { $0.query == sent }) { return nil }
        sent = items.first?.query
        return sent
    }

    /// The page did not get it after all.
    mutating func notDelivered(_ query: String) {
        if sent == query { sent = nil }
    }

    /// A newly loaded page has not been given anything.
    mutating func pageReloaded() { sent = nil }

    /// The page has taken it over. The address it comes back from may encode more characters.
    mutating func taken(_ query: String, now: Date = Date()) {
        func plain(_ s: String) -> String { s.removingPercentEncoding ?? s }
        guard let items = load(now) else { return }
        save(items.filter { plain($0.query) != plain(query) })
        if let sent, plain(sent) == plain(query) { self.sent = nil }
    }
}
