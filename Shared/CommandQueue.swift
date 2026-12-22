import Foundation

struct OtfCommand: Codable, Equatable {
    enum Kind: String { case timerPause, timerResume, timerStop, logWater, markDone }

    /// What the web app's applyNativeCmds reads: `ml` for logWater, `taskId` (preferred) or `title`
    /// for markDone. Absent fields are left out, so an empty payload encodes as `{}`.
    struct Payload: Codable, Equatable {
        var ml: Int?
        var title: String?
        var taskId: String?

        /// The worker drops commands whose payload exceeds 512 bytes. A shortened title
        /// would match nothing, so an oversized one is omitted.
        static func markDone(taskId: String = "", title: String) -> Payload {
            // An id cannot drift onto another task, so it goes alone when known.
            if !taskId.isEmpty, taskId.utf8.count <= 200 { return Payload(taskId: taskId) }
            return Payload(title: title.isEmpty || title.utf8.count > 200 ? nil : title)
        }
    }

    let id: String
    let type: String
    let at: Int64
    var payload = Payload()

    init(_ kind: Kind, payload: Payload = Payload(), at date: Date = Date(), id: String = UUID().uuidString.lowercased()) {
        self.id = id
        self.type = kind.rawValue
        self.at = Int64(date.timeIntervalSince1970 * 1000)
        self.payload = payload
    }
}

/// Persistent FIFO in a directory shared by app and widget. A lock file makes each
/// read-modify-write atomic across processes.
final class CommandQueue {
    private let file: URL
    private let lockFile: URL

    init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent("commands.json")
        lockFile = directory.appendingPathComponent("commands.lock")
    }

    private func locked<T>(_ body: () -> T) -> T {
        let fd = open(lockFile.path, O_CREAT | O_RDWR, 0o600)
        if fd >= 0 { flock(fd, LOCK_EX) }
        defer { if fd >= 0 { flock(fd, LOCK_UN); close(fd) } }
        return body()
    }

    /// nil means the file exists but cannot be read right now, so it must not be overwritten.
    private func load() -> [OtfCommand]? {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        guard let data = try? Data(contentsOf: file) else { return nil }
        if let list = try? JSONDecoder().decode([OtfCommand].self, from: data) { return list }
        let aside = file.appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970))")
        try? FileManager.default.moveItem(at: file, to: aside)
        return []
    }

    private func save(_ list: [OtfCommand]) -> Bool {
        guard let data = try? JSONEncoder().encode(list) else { return false }
        return (try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    @discardableResult
    func append(_ command: OtfCommand) -> Bool {
        locked {
            guard var list = load() else { return false }
            list.append(command)
            return save(list)
        }
    }

    func all() -> [OtfCommand] { locked { load() ?? [] } }

    func remove(ids: Set<String>) {
        locked {
            guard let list = load() else { return }
            _ = save(list.filter { !ids.contains($0.id) })
        }
    }
}

/// Delay before the next automatic retry.
enum Backoff {
    static func delay(failures: Int, status: Int) -> TimeInterval {
        let base = min(5 * pow(2, Double(max(0, failures - 1))), 900)
        return status == 429 ? max(base, 60) : base
    }
}

/// Sends the queue to `POST /cmd`. Only ids the server lists as accepted are removed, so
/// 401, 404, 429, 5xx, no network or a malformed reply leave everything queued. After a
/// failure it retries with growing delays while the process lives; a new tap or an app
/// activation (`urgent`) tries at once, except while rate limited.
actor CommandSender {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private let queue: CommandQueue
    private let code: @Sendable () -> String?
    private let base: String
    private let transport: Transport
    private let now: @Sendable () -> Date
    private var inFlight: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var failures = 0
    private var retryAt = Date.distantPast
    private var rateLimited = false

    init(queue: CommandQueue, base: String, code: @escaping @Sendable () -> String?, transport: @escaping Transport, now: @escaping @Sendable () -> Date = { Date() }) {
        self.queue = queue
        self.base = base
        self.code = code
        self.transport = transport
        self.now = now
    }

    /// Returns after a pass that started after this call, so the caller's command was tried
    /// (unless a backoff window applies).
    func flush(urgent: Bool = false) async {
        while let running = inFlight { await running.value }
        if now() < retryAt && (!urgent || rateLimited) { return }
        let task = Task {
            await self.drain()
            self.inFlight = nil
        }
        inFlight = task
        await task.value
    }

    private struct Batch: Encodable { let cmds: [OtfCommand] }
    private struct Reply: Decodable { let ok: Bool; let accepted: [String] }

    private func drain() async {
        var tried: Set<String> = []
        while true {
            // Commands the server did not accept stay queued but must not block later ones.
            let batch = Array(queue.all().filter { !tried.contains($0.id) }.prefix(50))
            guard !batch.isEmpty, let code = code(),
                  let body = try? JSONEncoder().encode(Batch(cmds: batch)),
                  let req = Backend.request("/cmd", code: code, body: body, base: base) else { return }
            tried.formUnion(batch.map(\.id))
            guard let (data, status) = try? await transport(req) else { return failed(status: 0) }
            guard status == 200, let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.ok else { return failed(status: status) }
            let accepted = Set(reply.accepted).intersection(batch.map(\.id))
            guard !accepted.isEmpty else { return failed(status: status) }
            queue.remove(ids: accepted)
            failures = 0
            retryAt = .distantPast
            rateLimited = false
            retry?.cancel()
        }
    }

    private func failed(status: Int) {
        failures += 1
        let delay = Backoff.delay(failures: failures, status: status)
        retryAt = now().addingTimeInterval(delay)
        rateLimited = status == 429
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay + 0.1))
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }
}
