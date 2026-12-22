import Foundation

/// The bridge can read the stored passcode back into the page, so it only talks to the
/// main frame of the dashboard's own origin.
struct BridgePolicy {
    let scheme: String
    let host: String
    let port: Int

    init(url: URL) {
        scheme = url.scheme?.lowercased() ?? ""
        host = url.host?.lowercased() ?? ""
        port = url.port ?? 0
    }

    private func normalised(_ p: Int, _ s: String) -> Int {
        p != 0 ? p : (s == "https" ? 443 : 80)
    }

    func allows(scheme s: String, host h: String, port p: Int) -> Bool {
        !host.isEmpty && s.lowercased() == scheme && h.lowercased() == host && normalised(p, s.lowercased()) == normalised(port, scheme)
    }

    func allows(_ url: URL?) -> Bool {
        guard let url, let s = url.scheme, let h = url.host else { return false }
        return allows(scheme: s, host: h, port: url.port ?? 0)
    }

    func allowsMessage(isMainFrame: Bool, scheme s: String, host h: String, port p: Int) -> Bool {
        isMainFrame && allows(scheme: s, host: h, port: p)
    }
}
