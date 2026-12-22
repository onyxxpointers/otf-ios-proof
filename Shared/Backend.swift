import Foundation

/// The one place that builds worker requests, so every call carries the sync code.
enum Backend {
    static let codeHeader = "x-sync-code"

    static var baseURL: String {
        #if targetEnvironment(simulator)
        // Simulator builds never reach the live worker; tests point this at a local stub.
        return ProcessInfo.processInfo.environment["OTF_SYNC_URL"] ?? "http://127.0.0.1:8787"
        #else
        return "https://otf-sync.clipping-onyxpointmanagement-net.workers.dev"
        #endif
    }

    static func request(_ path: String, code: String, body: Data, base: String = Backend.baseURL) -> URLRequest? {
        guard !code.isEmpty, let url = URL(string: base + path) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(code, forHTTPHeaderField: codeHeader)
        req.httpBody = body
        req.timeoutInterval = 10
        return req
    }

    static func send(_ req: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await URLSession.shared.data(for: req)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
