import Foundation

struct OtfCommand: Codable, Equatable {
    enum Kind: String { case timerPause, timerResume, timerStop, logWater, markDone }
    let id: String
    let type: String
    let at: Int64
    var payload: [String: String] = [:]

    init(_ kind: Kind, at date: Date = Date(), id: String = UUID().uuidString.lowercased()) {
        self.id = id
        self.type = kind.rawValue
        self.at = Int64(date.timeIntervalSince1970 * 1000)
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

/// Sends the queue to `POST /cmd`. Only ids the server lists as accepted are removed, so
/// a 404, an offline phone or a malformed reply leaves everything queued for next time.
actor CommandSender {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private let queue: CommandQueue
    private let code: @Sendable () -> String?
    private let base: String
    private let transport: Transport
    private var inFlight: Task<Void, Never>?

    init(queue: CommandQueue, base: String, code: @escaping @Sendable () -> String?, transport: @escaping Transport) {
        self.queue = queue
        self.base = base
        self.code = code
        self.transport = transport
    }

    /// Returns after a pass that started after this call, so the caller's command was tried.
    func flush() async {
        while let running = inFlight { await running.value }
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
        while true {
            let batch = Array(queue.all().prefix(50))
            guard !batch.isEmpty, let code = code(),
                  let body = try? JSONEncoder().encode(Batch(cmds: batch)),
                  let req = Backend.request("/cmd", code: code, body: body, base: base),
                  let (data, status) = try? await transport(req), status == 200,
                  let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.ok else { return }
            let accepted = Set(reply.accepted).intersection(batch.map(\.id))
            guard !accepted.isEmpty else { return }
            queue.remove(ids: accepted)
        }
    }
}
