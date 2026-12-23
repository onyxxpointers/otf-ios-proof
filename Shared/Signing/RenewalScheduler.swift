import Foundation

/// Where scheduled reminders live (the notification centre, or a fake in tests).
protocol ReminderBackend: Sendable {
    func scheduled() async -> Set<UUID>
    func schedule(_ id: UUID, at date: Date, expiry: Date?) async throws
    func cancel(_ id: UUID) async
}

/// Keeps what is scheduled equal to the plan. Everything is scheduled ahead of time because
/// the app cannot launch once the signature has expired.
actor RenewalScheduler {
    struct State: Codable, Equatable {
        var expiry: Date?
        var unknownSince: Date?
        var entries: [UUID: Date] = [:]
        var snoozeAt: Date?
    }

    static let key = "renewalState"
    private let store: UserDefaults
    private let backend: any ReminderBackend
    private var busy: Task<Void, Never>?

    init(store: UserDefaults, backend: any ReminderBackend) {
        self.store = store
        self.backend = backend
    }

    var state: State {
        store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private func save(_ s: State) { store.set(try? JSONEncoder().encode(s), forKey: Self.key) }

    /// Calls run one after another; actor reentrancy would otherwise interleave them.
    private func serial(_ work: @escaping () async -> Void) async {
        while let running = busy { await running.value }
        let task = Task {
            await work()
            self.busy = nil
        }
        busy = task
        await task.value
    }

    func refresh(expiry: Date?, unknownSince: Date? = nil, now: Date = Date(), calendar: Calendar = .current) async {
        await serial { await self.apply(expiry, unknownSince, now, calendar) }
    }

    func snooze(expiry: Date?, now: Date = Date(), calendar: Calendar = .current) async {
        await serial {
            // A new expiry would clear the snooze in apply(), so record it first.
            if self.state.expiry != expiry { await self.apply(expiry, nil, now, calendar) }
            var s = self.state
            s.snoozeAt = RenewalSchedule.snoozeDate(expiry: expiry, now: now, calendar: calendar) ?? s.snoozeAt
            self.save(s)
            await self.apply(expiry, s.unknownSince, now, calendar)
        }
    }

    private func apply(_ expiry: Date?, _ unknownSince: Date?, _ now: Date, _ calendar: Calendar) async {
        var s = state
        // A new expiry date (the app was renewed) drops everything, shown or pending.
        if s.expiry != expiry || s.unknownSince != unknownSince {
            for id in s.entries.keys { await backend.cancel(id) }
            s = State(expiry: expiry, unknownSince: unknownSince)
        }

        var wanted = Set(RenewalSchedule.dates(expiry: expiry, now: now, calendar: calendar))
        wanted.formUnion(RenewalSchedule.weekly(since: unknownSince, now: now, calendar: calendar))
        if let snooze = s.snoozeAt, snooze > now { wanted.insert(snooze) }

        let present = await backend.scheduled()
        for (id, date) in s.entries where date > now && (!wanted.contains(date) || !present.contains(id)) {
            await backend.cancel(id)
            s.entries[id] = nil
        }
        let have = Set(s.entries.values)
        for date in wanted.subtracting(have).sorted() {
            let id = UUID()
            do {
                try await backend.schedule(id, at: date, expiry: expiry)
                s.entries[id] = date
            } catch {
                break // Refused: the earliest ones are in, retried next time.
            }
        }
        save(s)
    }

    func nextDate(now: Date = Date()) -> Date? { state.entries.values.filter { $0 > now }.min() }
    func count(now: Date = Date()) -> Int { state.entries.values.filter { $0 > now }.count }
}
