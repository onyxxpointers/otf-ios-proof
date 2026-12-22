import XCTest

final class SleepMathTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Tallinn")!
        return c
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }
    private func i(_ a: Date, _ b: Date) -> DateInterval { DateInterval(start: a, end: b) }

    func testOverlappingSourcesCountOnce() {
        let out = SleepMath.minutesByWakeDay([i(at(9, 23), at(10, 7)), i(at(9, 23, 30), at(10, 6, 30)), i(at(10, 0), at(10, 7))], calendar: cal)
        XCTAssertEqual(out, ["2026-03-10": 480])
    }

    func testNightBeforeMidnightCountsForWakeDay() {
        let out = SleepMath.minutesByWakeDay([i(at(9, 22), at(9, 23, 30)), i(at(9, 23, 45), at(10, 6))], calendar: cal)
        XCTAssertEqual(out, ["2026-03-10": 90 + 375])
    }

    func testAwakeHourDoesNotSplitTheNight() {
        let out = SleepMath.minutesByWakeDay([i(at(9, 22), at(9, 23)), i(at(10, 0, 30), at(10, 6, 30))], calendar: cal)
        XCTAssertEqual(out, ["2026-03-10": 420])
    }

    func testAfternoonNapStaysOnItsOwnDay() {
        let out = SleepMath.minutesByWakeDay([i(at(9, 14), at(9, 15)), i(at(9, 23), at(10, 7))], calendar: cal)
        XCTAssertEqual(out, ["2026-03-09": 60, "2026-03-10": 480])
    }

    func testEmptyAndAdjacent() {
        XCTAssertEqual(SleepMath.minutesByWakeDay([], calendar: cal), [:])
        XCTAssertEqual(SleepMath.merge([i(at(1, 1), at(1, 2)), i(at(1, 2), at(1, 3))]), [i(at(1, 1), at(1, 3))])
    }
}

final class AppGroupTests: XCTestCase {
    private let base = "group.otf.proof"

    func testDefaultWhenNothingIsKnown() {
        XCTAssertEqual(AppGroup.resolve(base: base, altGroups: [], profileGroups: [], isAccessible: { _ in false }), base)
    }

    func testAltStoreRenameIsFollowed() {
        XCTAssertEqual(AppGroup.resolve(base: base, altGroups: ["group.otf.proof.ABCDE12345"], profileGroups: [], isAccessible: { _ in true }), "group.otf.proof.ABCDE12345")
    }

    func testProfileUsedWithoutAltKey() {
        let groups = ["group.app.otf.proof.widget.T1", "group.otf.proof.T1"]
        XCTAssertEqual(AppGroup.resolve(base: base, altGroups: [], profileGroups: groups, isAccessible: { _ in true }), "group.otf.proof.T1")
    }

    func testInaccessibleCandidatesAreIgnored() {
        XCTAssertEqual(AppGroup.resolve(base: base, altGroups: ["group.otf.proof.OLD"], profileGroups: ["group.otf.proof.NEW"], isAccessible: { $0.hasSuffix("NEW") }), "group.otf.proof.NEW")
    }

    func testAppAndWidgetAgreeRegardlessOfOrder() {
        let a = AppGroup.resolve(base: base, altGroups: ["group.otf.proof.T1", base], profileGroups: [], isAccessible: { _ in true })
        let b = AppGroup.resolve(base: base, altGroups: [base, "group.otf.proof.T1"], profileGroups: [], isAccessible: { _ in true })
        XCTAssertEqual(a, b)
        XCTAssertEqual(a, base)
    }

    func testSingleUnrecognisableGroupIsUsedButAmbiguityIsNot() {
        XCTAssertEqual(AppGroup.resolve(base: base, altGroups: [], profileGroups: ["group.zz"], isAccessible: { _ in true }), "group.zz")
        XCTAssertEqual(AppGroup.resolve(base: base, altGroups: [], profileGroups: ["group.zz", "group.yy"], isAccessible: { _ in true }), base)
    }
}

final class ProfileTests: XCTestCase {
    func testParsesPlistInsideBinaryEnvelope() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
        <key>ExpirationDate</key><date>2026-05-01T12:00:00Z</date>
        <key>Entitlements</key><dict><key>com.apple.security.application-groups</key><array><string>group.otf.proof.T1</string></array></dict>
        </dict></plist>
        """
        var data = Data([0x30, 0x82, 0xff, 0x00])
        data.append(Data(xml.utf8))
        data.append(Data([0x00, 0xfe, 0x31]))
        let p = ProvisionProfile(data: data)
        XCTAssertEqual(p?.expiration, ISO8601DateFormatter().date(from: "2026-05-01T12:00:00Z"))
        XCTAssertEqual(p?.appGroups, ["group.otf.proof.T1"])
        XCTAssertNil(ProvisionProfile(data: Data([1, 2, 3])))
    }

    func testAbsentProfile() {
        XCTAssertNil(ProvisionProfile.load(from: Bundle(for: ProfileTests.self)))
        XCTAssertEqual(ExpiryPlan.reminders(expiration: nil, now: Date()), [])
    }

    func testReminderTimes() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let day = 86400.0
        XCTAssertEqual(ExpiryPlan.reminders(expiration: now + 7 * day, now: now).map(\.fireAt), [now + 4 * day, now + 6 * day])
        XCTAssertEqual(ExpiryPlan.reminders(expiration: now + 2 * day, now: now).map(\.daysBefore), [1])
        XCTAssertEqual(ExpiryPlan.reminders(expiration: now - day, now: now), [])
    }
}

private final class FakeCenter: ReminderCenter {
    var pending: [String: Date] = [:]
    var delivered: Set<String> = []
    func removePending(_ ids: [String]) { ids.forEach { pending[$0] = nil } }
    func removeDelivered(_ ids: [String]) { delivered.subtract(ids) }
    func add(_ reminder: ExpiryReminder, now: Date) { pending[reminder.id] = reminder.fireAt }
}

final class ExpirySchedulerTests: XCTestCase {
    private let day = 86400.0
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private let suite = "expiry-tests-" + UUID().uuidString
    private let center = FakeCenter()
    private var scheduler: ExpiryScheduler { ExpiryScheduler(center: center, store: UserDefaults(suiteName: suite)!) }

    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    func testSchedulesThreeAndOneDayBefore() {
        scheduler.refresh(expiration: now + 7 * day, now: now)
        XCTAssertEqual(center.pending, ["profile-expiry-3d": now + 4 * day, "profile-expiry-1d": now + 6 * day])
    }

    func testRenewalReplacesOldRemindersAndClearsShownWarnings() {
        scheduler.refresh(expiration: now + 2 * day, now: now)
        center.delivered = ["profile-expiry-3d"]
        scheduler.refresh(expiration: now + 7 * day, now: now)
        XCTAssertEqual(center.pending, ["profile-expiry-3d": now + 4 * day, "profile-expiry-1d": now + 6 * day])
        XCTAssertTrue(center.delivered.isEmpty)
    }

    func testReopeningWithoutRenewalKeepsTheShownWarning() {
        scheduler.refresh(expiration: now + 7 * day, now: now)
        center.delivered = ["profile-expiry-3d"]
        scheduler.refresh(expiration: now + 7 * day, now: now + 5 * day)
        XCTAssertEqual(center.delivered, ["profile-expiry-3d"])
        XCTAssertEqual(center.pending, ["profile-expiry-1d": now + 6 * day])
    }

    func testProfileGoneCancelsEverything() {
        scheduler.refresh(expiration: now + 7 * day, now: now)
        scheduler.refresh(expiration: nil, now: now)
        XCTAssertTrue(center.pending.isEmpty)
    }

    func testRenewURLUsesSideStoreScheme() {
        XCTAssertEqual(Renewal.url.scheme, "sidestore")
    }
}

final class MachOTests: XCTestCase {
    func testReadsEntitlementsFromCodeSignature() throws {
        func le(_ v: UInt32) -> [UInt8] { withUnsafeBytes(of: v.littleEndian) { Array($0) } }
        func be(_ v: UInt32) -> [UInt8] { withUnsafeBytes(of: v.bigEndian) { Array($0) } }
        let plist = Array(try PropertyListSerialization.data(fromPropertyList: ["com.apple.developer.healthkit": true], format: .xml, options: 0))
        var file = le(0xfeedfacf) + le(0) + le(0) + le(2) + le(1) + le(16) + le(0) + le(0)
        let sigOffset = UInt32(file.count + 16)
        file += le(0x1d) + le(16) + le(sigOffset) + le(0)
        file += be(0xfade0cc0) + be(UInt32(20 + 8 + plist.count)) + be(1) + be(5) + be(20)
        file += be(0xfade7171) + be(UInt32(8 + plist.count)) + plist
        XCTAssertEqual(MachOEntitlements.read(Data(file))?["com.apple.developer.healthkit"] as? Bool, true)
        XCTAssertNil(MachOEntitlements.read(Data(file.prefix(40))))
    }
}

final class PolicyTests: XCTestCase {
    private let policy = BridgePolicy(url: URL(string: "https://otf-9q0.pages.dev/")!)

    func testOnlyMainFrameOfTheDashboard() {
        XCTAssertTrue(policy.allowsMessage(isMainFrame: true, scheme: "https", host: "otf-9q0.pages.dev", port: 0))
        XCTAssertTrue(policy.allows(URL(string: "https://otf-9q0.pages.dev:443/?action=file")))
        XCTAssertFalse(policy.allowsMessage(isMainFrame: false, scheme: "https", host: "otf-9q0.pages.dev", port: 0))
        XCTAssertFalse(policy.allows(URL(string: "http://otf-9q0.pages.dev/")))
        XCTAssertFalse(policy.allows(URL(string: "https://evil.otf-9q0.pages.dev/")))
        XCTAssertFalse(policy.allows(URL(string: "https://otf-9q0.pages.dev.evil.com/")))
        XCTAssertFalse(policy.allows(URL(string: "https://otf-9q0.pages.dev:8443/")))
        XCTAssertFalse(policy.allows(nil))
    }

    func testAuthGateOneAttemptPerActivation() {
        var gate = AuthGate()
        XCTAssertTrue(gate.begin())
        XCTAssertFalse(gate.begin())
        gate.finish()
        XCTAssertFalse(gate.begin(), "no second attempt in the same activation")
        gate.enteredBackground()
        XCTAssertTrue(gate.begin())
        gate.enteredBackground()
        XCTAssertFalse(gate.begin(), "never two at once")
    }

    func testBackgroundTaskIdentifierFollowsInfoPlist() {
        XCTAssertEqual(TaskIdentifier.resolve(permitted: ["app.otf.proof.T1.ringrefresh"], suffix: ".ringrefresh", fallback: "x"), "app.otf.proof.T1.ringrefresh")
        XCTAssertEqual(TaskIdentifier.resolve(permitted: [], suffix: ".ringrefresh", fallback: "x"), "x")
    }

    func testEveryRequestCarriesTheSyncCode() {
        for path in ["/ingest", "/ingest-history", "/installmark", "/cmd"] {
            let req = Backend.request(path, code: "code-1234", body: Data(), base: "http://stub")
            XCTAssertEqual(req?.value(forHTTPHeaderField: "x-sync-code"), "code-1234")
        }
        XCTAssertNil(Backend.request("/cmd", code: "", body: Data(), base: "http://stub"))
    }

    func testTimerPauseResume() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var t = TimerState()
        XCTAssertFalse(t.pause(at: t0))
        t.start(at: t0)
        XCTAssertTrue(t.pause(at: t0 + 60))
        XCTAssertFalse(t.pause(at: t0 + 70))
        XCTAssertEqual(t.elapsed(at: t0 + 500), 60)
        XCTAssertTrue(t.resume(at: t0 + 160))
        XCTAssertEqual(t.elapsed(at: t0 + 200), 100)
        XCTAssertTrue(t.stop())
        XCTAssertFalse(t.stop())
    }
}

private actor Server {
    var status = 404
    var accept: ([String]) -> [String] = { $0 }
    var requests: [URLRequest] = []

    func set(status: Int, accept: @escaping @Sendable ([String]) -> [String] = { $0 }) {
        self.status = status
        self.accept = accept
    }

    func handle(_ req: URLRequest) -> (Data, Int) {
        requests.append(req)
        let body = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any]
        let ids = (body?["cmds"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        let reply = try! JSONSerialization.data(withJSONObject: ["ok": true, "accepted": accept(ids)])
        return (reply, status)
    }
}

final class CommandQueueTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func sender(_ queue: CommandQueue, _ server: Server, code: String? = "code-1234") -> CommandSender {
        CommandSender(queue: queue, base: "http://stub", code: { code }, transport: { await server.handle($0) })
    }

    func testPersistsInOrderWithUniqueIds() {
        let q = CommandQueue(directory: dir)
        q.append(OtfCommand(.logWater))
        q.append(OtfCommand(.logWater))
        let again = CommandQueue(directory: dir).all()
        XCTAssertEqual(again.map(\.type), ["logWater", "logWater"])
        XCTAssertEqual(Set(again.map(\.id)).count, 2)
    }

    func testConcurrentAppendsFromSeveralHandlesAllSurvive() {
        DispatchQueue.concurrentPerform(iterations: 100) { _ in
            CommandQueue(directory: dir).append(OtfCommand(.markDone))
        }
        XCTAssertEqual(CommandQueue(directory: dir).all().count, 100)
    }

    func testWireFormat() throws {
        let c = OtfCommand(.timerPause, at: Date(timeIntervalSince1970: 12.5), id: "abc")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as? [String: Any])
        XCTAssertEqual(json["id"] as? String, "abc")
        XCTAssertEqual(json["type"] as? String, "timerPause")
        XCTAssertEqual(json["at"] as? Int, 12500)
        XCTAssertEqual((json["payload"] as? [String: Any])?.count, 0)
        let water = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(OtfCommand(.logWater, payload: .init(ml: 250)))) as? [String: Any])
        XCTAssertEqual((water["payload"] as? [String: Any])?["ml"] as? Int, 250)
        XCTAssertEqual(OtfCommand.Payload.markDone(title: "Read").title, "Read")
        XCTAssertNil(OtfCommand.Payload.markDone(title: "").title)
        XCTAssertNil(OtfCommand.Payload.markDone(title: String(repeating: "x", count: 300)).title)
    }

    func testNotFoundKeepsTheQueue() async {
        let q = CommandQueue(directory: dir)
        q.append(OtfCommand(.timerStop))
        let server = Server()
        await sender(q, server).flush()
        XCTAssertEqual(q.all().count, 1)
        let sent = await server.requests
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent.first?.url?.path, "/cmd")
        XCTAssertEqual(sent.first?.value(forHTTPHeaderField: "x-sync-code"), "code-1234")
    }

    func testRemovesOnlyAcceptedIds() async {
        let q = CommandQueue(directory: dir)
        q.append(OtfCommand(.logWater, id: "a"))
        q.append(OtfCommand(.markDone, id: "b"))
        let server = Server()
        await server.set(status: 200, accept: { $0.filter { $0 == "a" } })
        await sender(q, server).flush()
        XCTAssertEqual(q.all().map(\.id), ["b"])
    }

    func testAcceptedCommandsAreRemovedAndRetrySucceedsLater() async {
        let q = CommandQueue(directory: dir)
        q.append(OtfCommand(.timerPause, id: "a"))
        let server = Server()
        let s = sender(q, server)
        await s.flush()
        await server.set(status: 200)
        await s.flush(urgent: true)
        XCTAssertTrue(q.all().isEmpty)
    }

    func testEveryFailureStatusKeepsTheQueue() async {
        for status in [401, 404, 429, 500, 503] {
            let q = CommandQueue(directory: dir.appendingPathComponent("\(status)"))
            q.append(OtfCommand(.logWater))
            let server = Server()
            await server.set(status: status)
            await sender(q, server).flush()
            XCTAssertEqual(q.all().count, 1, "status \(status)")
        }
        struct Offline: Error {}
        let q = CommandQueue(directory: dir.appendingPathComponent("offline"))
        q.append(OtfCommand(.logWater))
        await CommandSender(queue: q, base: "http://stub", code: { "code-1234" }, transport: { _ in throw Offline() }).flush()
        XCTAssertEqual(q.all().count, 1)
    }

    func testBackoffGrowsAndIsCapped() {
        XCTAssertEqual((1...4).map { Backoff.delay(failures: $0, status: 500) }, [5, 10, 20, 40])
        XCTAssertEqual(Backoff.delay(failures: 30, status: 0), 900)
        XCTAssertEqual(Backoff.delay(failures: 1, status: 429), 60)
    }

    func testAutomaticRetryWaitsButATapDoesNot() async {
        let q = CommandQueue(directory: dir)
        q.append(OtfCommand(.logWater))
        let server = Server()
        let s = sender(q, server)
        await s.flush()
        await s.flush()
        var count = await server.requests.count
        XCTAssertEqual(count, 1, "inside the backoff window")
        await s.flush(urgent: true)
        count = await server.requests.count
        XCTAssertEqual(count, 2)
    }

    func testRateLimitIsRespectedEvenForATap() async {
        let q = CommandQueue(directory: dir)
        q.append(OtfCommand(.logWater))
        let server = Server()
        await server.set(status: 429)
        let s = sender(q, server)
        await s.flush()
        await s.flush(urgent: true)
        let count = await server.requests.count
        XCTAssertEqual(count, 1)
    }

    func testRejectedCommandsDoNotBlockLaterOnes() async {
        let q = CommandQueue(directory: dir)
        for n in 0..<51 { q.append(OtfCommand(.logWater, id: "id-\(n)")) }
        let server = Server()
        await server.set(status: 200, accept: { $0.filter { $0 != "id-0" } })
        await sender(q, server).flush()
        XCTAssertEqual(q.all().map(\.id), ["id-0"])
    }

    func testNoCodeSendsNothing() async {
        let q = CommandQueue(directory: dir)
        q.append(OtfCommand(.logWater))
        let server = Server()
        await sender(q, server, code: nil).flush()
        let sent = await server.requests
        XCTAssertEqual(sent.count, 0)
        XCTAssertEqual(q.all().count, 1)
    }

    func testCorruptFileIsSetAsideNotOverwritten() throws {
        let q = CommandQueue(directory: dir)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("commands.json"))
        XCTAssertTrue(q.append(OtfCommand(.logWater)))
        XCTAssertEqual(q.all().count, 1)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.contains { $0.contains("corrupt") })
    }
}
