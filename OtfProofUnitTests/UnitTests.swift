import XCTest
import UserNotifications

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
    }
}

private final class FakeBackend: ReminderBackend, @unchecked Sendable {
    var items: [UUID: Date] = [:]
    var cancelled = 0
    var limit = Int.max
    struct Full: Error {}
    func scheduled() async -> Set<UUID> { Set(items.keys) }
    func schedule(_ id: UUID, at date: Date, expiry: Date?) async throws {
        guard items.count < limit else { throw Full() }
        items[id] = date
    }
    func cancel(_ id: UUID) async { if items.removeValue(forKey: id) != nil { cancelled += 1 } }
    var dates: [Date] { items.values.sorted() }
}

private func calendar(_ zone: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: zone)!
    return c
}

final class RenewalScheduleTests: XCTestCase {
    private let cal = calendar("Europe/Tallinn")

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 6) -> Date {
        cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    private func march(_ day: Int, _ hour: Int) -> Date { at(day, hour, month: 3) }
    private func text(_ dates: [Date]) -> [String] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = cal.timeZone
        f.dateFormat = "d HH:mm"
        return dates.map(f.string)
    }

    func testDailyFromThreeDaysThenEveryTwoHours() {
        let out = RenewalSchedule.dates(expiry: at(10, 14), now: at(4, 12), calendar: cal)
        XCTAssertEqual(text(out), ["7 11:00", "8 11:00", "9 11:00", "9 14:00", "9 16:00", "9 18:00", "9 20:00", "10 10:00", "10 12:00"])
    }

    func testOnlyBetweenTenAndNineInTheEveningWhateverTheExpiryTime() {
        for hour in 0..<24 {
            for zone in ["Europe/Tallinn", "Asia/Tokyo", "America/Los_Angeles"] {
                let c = calendar(zone)
                let expiry = c.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: hour, minute: 30))!
                let now = c.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 12))!
                let out = RenewalSchedule.dates(expiry: expiry, now: now, calendar: c)
                XCTAssertFalse(out.isEmpty)
                for date in out {
                    let h = c.component(.hour, from: date)
                    XCTAssertTrue(h >= 10 && h < 21 && date < expiry, "expiry hour \(hour) \(zone) gave \(h)")
                }
            }
        }
    }

    func testExpiryOvernightPromptsTheEveningBefore() {
        for hour in [0, 3, 9] {
            let out = RenewalSchedule.dates(expiry: at(10, hour), now: at(1, 12), calendar: cal)
            XCTAssertEqual(text(out).last, "9 20:00", "expiry at \(hour)")
        }
    }

    func testLastChanceStaysInsideTheWindow() {
        XCTAssertEqual(text(RenewalSchedule.dates(expiry: at(10, 3), now: at(9, 20, 20), calendar: cal)), ["9 20:30"])
        XCTAssertEqual(text(RenewalSchedule.dates(expiry: at(10, 3), now: at(9, 20, 50), calendar: cal)), ["9 20:55"])
        XCTAssertEqual(RenewalSchedule.dates(expiry: at(10, 3), now: at(9, 21, 30), calendar: cal), [])
    }

    func testNothingWithoutExpiryOrAfterIt() {
        XCTAssertEqual(RenewalSchedule.dates(expiry: nil, now: at(1, 12), calendar: cal), [])
        XCTAssertEqual(RenewalSchedule.dates(expiry: at(1, 11), now: at(1, 12), calendar: cal), [])
    }

    func testSnoozeIsThreeHoursInsideTheWindow() {
        let far = at(12, 12)
        func snooze(_ expiry: Date?, _ now: Date) -> [String] {
            RenewalSchedule.snoozeDate(expiry: expiry, now: now, calendar: cal).map { text([$0]) } ?? []
        }
        XCTAssertEqual(snooze(far, at(9, 12)), ["9 15:00"])
        XCTAssertEqual(snooze(far, at(9, 18)), ["10 10:00"])
        XCTAssertEqual(snooze(far, at(9, 4)), ["9 10:00"])
        XCTAssertEqual(snooze(nil, at(9, 12)), ["9 15:00"])
        XCTAssertEqual(snooze(at(9, 14), at(9, 12)), ["9 13:00"])
        XCTAssertEqual(snooze(at(10, 8), at(9, 19)), ["9 20:55"])
        XCTAssertEqual(snooze(at(10, 8), at(9, 21, 30)), [])
    }

    func testDaylightSavingKeepsWallClockTimes() {
        // Tallinn moves from UTC+2 to UTC+3 on 29 March 2026.
        let out = RenewalSchedule.dates(expiry: march(31, 14), now: march(20, 12), calendar: cal)
        XCTAssertEqual(Array(text(out).prefix(3)), ["28 11:00", "29 11:00", "30 11:00"])
        XCTAssertEqual(out[1].timeIntervalSince(out[0]), 23 * 3600)
        let snoozed = RenewalSchedule.snoozeDate(expiry: march(31, 14), now: march(28, 23), calendar: cal)!
        XCTAssertEqual(text([snoozed]), ["29 10:00"])
    }

    func testTimeZoneChangeMovesTheSlots() {
        let expiry = at(10, 14)
        let tokyo = calendar("Asia/Tokyo")
        XCTAssertNotEqual(RenewalSchedule.dates(expiry: expiry, now: at(1, 12), calendar: tokyo),
                          RenewalSchedule.dates(expiry: expiry, now: at(1, 12), calendar: cal))
    }

    func testSheetAtThreeDaysAndCardOnlyInTheWindow() {
        let expiry = at(10, 14)
        XCTAssertFalse(RenewalSchedule.promptDue(expiry: expiry, now: at(7, 13), snoozedUntil: nil))
        XCTAssertTrue(RenewalSchedule.promptDue(expiry: expiry, now: at(7, 14), snoozedUntil: nil))
        XCTAssertFalse(RenewalSchedule.promptDue(expiry: expiry, now: at(8, 12), snoozedUntil: at(8, 14)))
        XCTAssertTrue(RenewalSchedule.promptDue(expiry: expiry, now: at(8, 14), snoozedUntil: at(8, 14)))
        XCTAssertTrue(RenewalSchedule.promptDue(expiry: expiry, now: at(8, 1), snoozedUntil: at(8, 14)), "clock moved back")
        XCTAssertFalse(RenewalSchedule.promptDue(expiry: nil, now: at(8, 14), snoozedUntil: nil))
        XCTAssertTrue(RenewalSchedule.cardDue(expiry: expiry, now: at(8, 10), snoozedUntil: nil, calendar: cal))
        XCTAssertFalse(RenewalSchedule.cardDue(expiry: expiry, now: at(8, 9, 59), snoozedUntil: nil, calendar: cal))
        XCTAssertFalse(RenewalSchedule.cardDue(expiry: expiry, now: at(8, 21), snoozedUntil: nil, calendar: cal))
        XCTAssertFalse(RenewalSchedule.cardDue(expiry: expiry, now: at(8, 12), snoozedUntil: at(8, 14), calendar: cal))
    }

    func testTheReminderNamesTheVPN() {
        XCTAssertTrue(SigningNotifications.content(expiry: nil).body.contains("WireGuard"))
    }

    func testNoReminderHasASound() {
        let content = SigningNotifications.content(expiry: at(10, 14))
        XCTAssertNil(content.sound)
        XCTAssertEqual(content.interruptionLevel, .passive)
        XCTAssertEqual(content.categoryIdentifier, "EXPIRY")
    }

    func testRenewURLUsesSideStoreScheme() {
        XCTAssertEqual(Renewal.url.absoluteString, "sidestore://refresh-all")
    }
}

final class SigningStateTests: XCTestCase {
    private let day: TimeInterval = 86400
    /// 23 Dec 2026 12:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_798_027_200)
    private func later(_ days: Double) -> Date { now.addingTimeInterval(days * day) }
    private func say(_ state: SigningState) -> String {
        state.sentence(locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!)
    }

    func testBundledDateIsUsedWhenNothingElseIsKnown() {
        let state = SigningState.resolve(bundled: later(2), record: SigningRecord(), now: now)
        XCTAssertEqual(state, .exact(until: later(2), renewedAt: nil))
        XCTAssertEqual(state.knownExpiry, later(2))
    }

    func testAReportedDateReplacesTheStaleBundledOne() {
        let record = SigningRecord(reportedUntil: later(7), reportedAt: now)
        let state = SigningState.resolve(bundled: later(1), record: record, now: now)
        XCTAssertEqual(state, .exact(until: later(7), renewedAt: now))
        XCTAssertTrue(say(state).hasPrefix("Renewed 23 Dec, good until"), say(state))
    }

    func testAReinstallBeatsAnOlderReport() {
        let record = SigningRecord(reportedUntil: later(2), reportedAt: later(-5))
        XCTAssertEqual(SigningState.resolve(bundled: later(7), record: record, now: now), .exact(until: later(7), renewedAt: nil))
    }

    func testAConfirmationGivesAnEstimateThatIsSaidToBeOne() {
        let state = SigningState.resolve(bundled: later(1), record: SigningRecord(confirmedAt: now), now: now)
        XCTAssertEqual(state, .about(until: later(7), renewedAt: now, by: .person))
        XCTAssertEqual(say(state), "Renewed 23 Dec, good until about 30 Dec.")
        XCTAssertNil(state.knownExpiry, "an estimate is never reported as the date")
        XCTAssertEqual(state.reminderDeadline, later(7))
    }

    func testAnOldConfirmationDoesNotHideAFreshInstall() {
        let record = SigningRecord(confirmedAt: later(-0.1))
        XCTAssertEqual(SigningState.resolve(bundled: later(6.95), record: record, now: now), .exact(until: later(6.95), renewedAt: nil))
    }

    func testStillRunningPastTheBundledDateMeansRenewedForAnUnknownTime() {
        let state = SigningState.resolve(bundled: later(-1), record: SigningRecord(), now: now)
        XCTAssertEqual(state, .renewedSince(later(-1)))
        XCTAssertNil(state.knownExpiry)
        XCTAssertEqual(say(state), "Renewed after 22 Dec. The new end date is not known.")
        XCTAssertNil(state.reminderDeadline)
    }

    func testSettingsStaysQuietUntilTheLastDay() {
        let early = SigningState.exact(until: later(3), renewedAt: nil).settings(now: now)
        XCTAssertNil(early.expires)
        XCTAssertEqual(early.sentence, "No renewal problem seen.")
        XCTAssertNil(SigningState.renewedSince(later(-1)).settings(now: now).expires, "running past the date: renewing works")
        XCTAssertEqual(SigningState.unsigned.settings(now: now).sentence, "No renewal problem seen.")
    }

    func testSettingsSaysSoOnTheLastDay() {
        let last = SigningState.exact(until: later(1), renewedAt: nil).settings(now: now)
        XCTAssertEqual(last.expires, later(1))
        XCTAssertTrue(last.sentence.hasPrefix("It stops opening"), last.sentence)
        let estimate = SigningState.about(until: later(0.5), renewedAt: later(-6.5), by: .person).settings(now: now)
        XCTAssertNil(estimate.expires, "an estimate is never shown as a date")
        XCTAssertTrue(estimate.sentence.contains("about"), estimate.sentence)
    }

    func testAShortcutReportIsSaidToBeOne() {
        let state = SigningState.resolve(bundled: later(1), record: SigningRecord(shortcutAt: now), now: now)
        XCTAssertEqual(state, .about(until: later(7), renewedAt: now, by: .shortcut))
        XCTAssertEqual(say(state), "A renewal was reported on 23 Dec, so good until about 30 Dec.")
        XCTAssertNil(state.knownExpiry)
    }

    func testTheNewerClaimCounts() {
        let record = SigningRecord(confirmedAt: later(-3), shortcutAt: later(-1))
        XCTAssertEqual(SigningState.resolve(bundled: later(-4), record: record, now: now),
                       .about(until: later(6), renewedAt: later(-1), by: .shortcut))
    }

    /// A month of nightly renewals never brings up a reminder, although the bundle's date is long past.
    func testNightlyReportsKeepTheAppQuiet() {
        let installed = later(7)
        for night in 1...30 {
            let at = later(Double(night))
            let state = SigningState.resolve(bundled: installed, record: SigningRecord(shortcutAt: at), now: at.addingTimeInterval(3600))
            XCTAssertFalse(RenewalSchedule.promptDue(expiry: state.reminderDeadline, now: at.addingTimeInterval(3600), snoozedUntil: nil), "night \(night)")
        }
    }

    func testWhenReportsStopTheWarningStartsThreeDaysBeforeTheEnd() {
        let record = SigningRecord(shortcutAt: now)
        func due(_ days: Double) -> Bool {
            let state = SigningState.resolve(bundled: later(-20), record: record, now: later(days))
            return RenewalSchedule.promptDue(expiry: state.reminderDeadline, now: later(days), snoozedUntil: nil)
        }
        XCTAssertFalse(due(3.9))
        XCTAssertTrue(due(4.1))
        XCTAssertTrue(due(6.9))
        // Still running after that: it was renewed after all.
        XCTAssertFalse(due(7.1))
    }

    func testOldRecordsStillDecode() throws {
        let old = try JSONDecoder().decode(SigningRecord.self, from: Data("{\"confirmedAt\":0}".utf8))
        XCTAssertNil(old.shortcutAt)
        XCTAssertNotNil(old.confirmedAt)
    }

    func testNoProfileMeansNoDate() {
        XCTAssertEqual(SigningState.resolve(bundled: nil, record: SigningRecord(), now: now), SigningState.unsigned)
        XCTAssertNil(SigningState.unsigned.reminderDeadline)
    }

    func testRecordSurvivesStorage() {
        let store = UserDefaults(suiteName: "signing-record-test")!
        store.removePersistentDomain(forName: "signing-record-test")
        XCTAssertEqual(SigningRecord.load(store), SigningRecord())
        SigningRecord(reportedUntil: later(7), reportedAt: now).save(store)
        XCTAssertEqual(SigningRecord.load(store), SigningRecord(reportedUntil: later(7), reportedAt: now))
    }

    private func report(_ until: Double, host: String = "renewed") -> SigningRecord? {
        RenewalReport.apply(URL(string: "otfrenew://\(host)?until=\(Int(later(until).timeIntervalSince1970))")!,
                            to: SigningRecord(confirmedAt: later(-1)), now: now)
    }

    func testASuccessReportIsRecorded() {
        let record = report(7)
        XCTAssertEqual(record?.reportedUntil, later(7))
        XCTAssertEqual(record?.reportedAt, now)
        XCTAssertNil(record?.confirmedAt)
    }

    func testImplausibleReportsAreIgnored() {
        XCTAssertNil(report(-1), "in the past")
        XCTAssertNil(report(30), "longer than a free profile lasts")
        XCTAssertNil(report(7, host: "renew"))
        XCTAssertNil(RenewalReport.apply(URL(string: "otfrenew://renewed")!, to: SigningRecord(), now: now))
    }

}

final class SignedForTests: XCTestCase {
    func testHealthNeedsTheEntitlement() {
        XCTAssertTrue(HealthAccess.isSigned(["com.apple.developer.healthkit": true]))
        XCTAssertFalse(HealthAccess.isSigned(["com.apple.security.application-groups": ["group.x"]]))
        XCTAssertTrue(HealthAccess.isSigned(nil))
    }

    func testSpikeSaysPlainlyWhatWorks() {
        XCTAssertTrue(SpikeVerdict.health(signed: false, steps: nil).hasPrefix("Health: NOT OK"))
        XCTAssertEqual(SpikeVerdict.health(signed: true, steps: "41"), "Health: OK. Read 41 steps.")
        XCTAssertTrue(SpikeVerdict.health(signed: true, steps: "").hasPrefix("Health: NOT OK"))
        XCTAssertTrue(SpikeVerdict.widgetGroup(appCanOpen: false, widgetSawIt: true).hasPrefix("Widget group: NOT OK"))
        XCTAssertEqual(SpikeVerdict.widgetGroup(appCanOpen: true, widgetSawIt: true), "Widget group: OK.")
        XCTAssertEqual(SpikeVerdict.buttons(taps: 1), "Buttons: OK.")
        XCTAssertNotEqual(SpikeVerdict.buttons(taps: 0), "Buttons: OK.")
    }

    func testSibootGroupNameIsFoundAmongSeveral() {
        let groups = ["group.something.else", "group.app.otf.proof.TEAM123456"]
        XCTAssertEqual(AppGroup.resolve(base: "group.otf.proof", altGroups: [], profileGroups: groups, isAccessible: { _ in true }),
                       "group.app.otf.proof.TEAM123456")
    }
}

final class RenewalSchedulerTests: XCTestCase {
    private let cal = calendar("Europe/Tallinn")
    private let suite = "renewal-tests-" + UUID().uuidString
    private let pending = FakeBackend()
    private lazy var scheduler = RenewalScheduler(store: UserDefaults(suiteName: suite)!, backend: pending)

    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    private func at(_ day: Int, _ hour: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour))!
    }
    private func refresh(_ expiry: Date?, _ now: Date, _ c: Calendar? = nil) async {
        await scheduler.refresh(expiry: expiry, now: now, calendar: c ?? cal)
    }
    private func plan(_ expiry: Date, _ now: Date) -> [Date] {
        RenewalSchedule.dates(expiry: expiry, now: now, calendar: cal)
    }

    func testSchedulesEverythingAheadAndIsStable() async {
        await refresh(at(10, 14), at(1, 12))
        XCTAssertEqual(pending.dates, plan(at(10, 14), at(1, 12)))
        let ids = Set(pending.items.keys)
        await refresh(at(10, 14), at(2, 12))
        XCTAssertEqual(Set(pending.items.keys), ids)
        XCTAssertEqual(pending.cancelled, 0)
    }

    func testRenewalCancelsEveryOldReminder() async {
        await refresh(at(10, 14), at(8, 12))
        let old = Set(pending.items.keys)
        await refresh(at(17, 14), at(8, 13))
        XCTAssertTrue(old.isDisjoint(with: pending.items.keys))
        XCTAssertEqual(pending.dates, plan(at(17, 14), at(8, 13)))
    }

    func testSnoozeAddsOneReminderThreeHoursOnAndSurvivesRefresh() async {
        await refresh(at(10, 14), at(8, 11))
        await scheduler.snooze(expiry: at(10, 14), now: at(8, 12), calendar: cal)
        XCTAssertTrue(pending.dates.contains(at(8, 15)))
        await refresh(at(10, 14), at(8, 13))
        XCTAssertTrue(pending.dates.contains(at(8, 15)))
        await scheduler.snooze(expiry: at(10, 14), now: at(8, 13), calendar: cal)
        XCTAssertTrue(pending.dates.contains(at(8, 16)))
        XCTAssertFalse(pending.dates.contains(at(8, 15)), "snoozes do not pile up")
    }

    func testRenewalDropsAPendingSnooze() async {
        await refresh(at(10, 14), at(8, 11))
        await scheduler.snooze(expiry: at(10, 14), now: at(8, 12), calendar: cal)
        await refresh(at(17, 14), at(8, 13))
        XCTAssertEqual(pending.dates, plan(at(17, 14), at(8, 13)))
    }

    func testTimeZoneChangeReschedules() async {
        await refresh(at(10, 14), at(1, 12))
        let tokyo = calendar("Asia/Tokyo")
        await refresh(at(10, 14), at(1, 12), tokyo)
        XCTAssertEqual(pending.dates, RenewalSchedule.dates(expiry: at(10, 14), now: at(1, 12), calendar: tokyo))
    }

    func testDeliveredReminderIsNotCancelledByAnUnchangedRefresh() async {
        await refresh(at(10, 14), at(8, 10))
        await refresh(at(10, 14), at(8, 11))
        XCTAssertTrue(pending.dates.contains(at(8, 11)))
    }

    func testReminderRemovedBySystemIsPutBack() async {
        await refresh(at(10, 14), at(1, 12))
        pending.items = [:]
        await refresh(at(10, 14), at(1, 13))
        XCTAssertEqual(pending.dates, plan(at(10, 14), at(1, 13)))
    }

    func testRefusalKeepsTheEarliest() async {
        pending.limit = 2
        await refresh(at(10, 14), at(1, 12))
        XCTAssertEqual(pending.dates, Array(plan(at(10, 14), at(1, 12)).prefix(2)))
    }

    func testNoProfileMeansNoReminders() async {
        await refresh(at(10, 14), at(1, 12))
        await refresh(nil, at(1, 13))
        XCTAssertTrue(pending.items.isEmpty)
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
        XCTAssertEqual(OtfCommand.Payload.markDone(taskId: "t1", title: "Read"), .init(taskId: "t1"))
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

final class PageTests: XCTestCase {
    func testEveryMessageThePageSendsIsUnderstood() {
        for name in ["timerStart", "timerStop", "timerPause", "timerResume", "timerState", "restStart", "restAdjust", "restSkip", "reminders",
                     "waterLog", "taskDone", "moneyLine", "moneyMoved", "storePasscode", "faceNow", "profileInfo", "renew",
                     "payTaken", "overlayClosed"] {
            XCTAssertNotNil(PageCommand(message: ["cmd": name]), name)
        }
        XCTAssertNil(PageCommand(message: ["cmd": "nope"]))
        XCTAssertNil(PageCommand(message: [:]))
    }

    func testIconChoices() {
        XCTAssertEqual(IconChoice.all.count, 12)
        XCTAssertEqual(IconChoice.all[1], IconChoice(id: "Icon02", label: "Blue"))
        XCTAssertEqual(IconChoice.all[11].preview, "PreviewIcon12")
        XCTAssertNil(IconChoice.all[1].alternateName(primary: "Icon02"))
        XCTAssertEqual(IconChoice.all[6].alternateName(primary: "Icon02"), "Icon07")
        XCTAssertEqual(IconChoice.label(alternate: nil, primary: "Icon02"), "Blue")
        XCTAssertEqual(IconChoice.label(alternate: "Icon07", primary: "Icon02"), "Goal")
        let info: [String: Any] = ["CFBundleIcons": ["CFBundlePrimaryIcon": ["CFBundleIconName": "Icon02"]]]
        XCTAssertEqual(IconChoice.primaryName(info: info), "Icon02")
        XCTAssertEqual(IconChoice.primaryName(info: [:]), "")
    }
}

final class LookTests: XCTestCase {
    func testTheLookMessageIsUnderstood() {
        XCTAssertEqual(PageCommand(message: ["cmd": "look", "choice": "dark"]), .look)
        XCTAssertEqual(LookChoice(message: ["cmd": "look", "choice": "light"]), .light)
        XCTAssertEqual(LookChoice(message: ["cmd": "look", "choice": "dark"]), .dark)
        XCTAssertEqual(LookChoice(message: ["cmd": "look", "choice": "auto"]), .auto)
    }

    func testAnUnknownOrMissingChoiceLeavesItToThePhone() {
        XCTAssertEqual(LookChoice(message: ["cmd": "look"]), .auto)
        XCTAssertEqual(LookChoice(message: ["cmd": "look", "choice": "sepia"]), .auto)
        XCTAssertEqual(LookChoice(message: ["cmd": "look", "choice": 1]), .auto)
    }
}

final class UnknownEndTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Tallinn")!
        return c
    }()
    private func at(_ day: Int, _ hour: Int) -> Date { cal.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))! }
    private let suite = "unknown-end-test"
    private let pending = FakeBackend()
    private func scheduler() -> RenewalScheduler { RenewalScheduler(store: UserDefaults(suiteName: suite)!, backend: pending) }

    override func setUp() { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }

    func testOnlyAnUnknownEndHasAStartingDay() {
        XCTAssertEqual(SigningState.renewedSince(at(1, 9)).unknownSince, at(1, 9))
        XCTAssertNil(SigningState.exact(until: at(9, 9), renewedAt: nil).unknownSince)
        XCTAssertNil(SigningState.unsigned.unknownSince)
    }

    func testOneReminderAWeekAtElevenWhateverTheDayItIsAskedOn() {
        let since = at(1, 9)
        XCTAssertEqual(RenewalSchedule.weekly(since: since, now: at(1, 10), calendar: cal), [at(2, 11), at(9, 11), at(16, 11), at(23, 11)])
        XCTAssertEqual(RenewalSchedule.weekly(since: since, now: at(10, 12), calendar: cal).first, at(16, 11))
        XCTAssertEqual(RenewalSchedule.weekly(since: nil, now: at(1, 10), calendar: cal), [])
    }

    func testWeeklyRemindersStayPutAndGoWhenADateArrives() async {
        let since = at(1, 9)
        await scheduler().refresh(expiry: nil, unknownSince: since, now: at(1, 12), calendar: cal)
        XCTAssertEqual(pending.dates, [at(2, 11), at(9, 11), at(16, 11), at(23, 11)])
        await scheduler().refresh(expiry: nil, unknownSince: since, now: at(1, 20), calendar: cal)
        XCTAssertEqual(pending.dates, [at(2, 11), at(9, 11), at(16, 11), at(23, 11)])
        await scheduler().refresh(expiry: at(20, 12), now: at(3, 12), calendar: cal)
        XCTAssertEqual(pending.dates, RenewalSchedule.dates(expiry: at(20, 12), now: at(3, 12), calendar: cal))
    }

    func testTheWeeklyReminderIsSilentAndClaimsNoDate() {
        let content = SigningNotifications.unknownEndContent()
        XCTAssertNil(content.sound)
        XCTAssertEqual(content.interruptionLevel, .passive)
        XCTAssertEqual(content.categoryIdentifier, Renewal.unknownCategory)
    }
}

final class TimerReconcileTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var timer: PageTimer { PageTimer(startedAt: start, pausedAt: nil, pausedTotal: 0, title: "Gym") }
    private func action(_ page: PageTimerState, running: Bool = true, startedAt: Date? = nil, card: Bool = true) -> TimerReconcile.Action {
        TimerReconcile.action(page: page, running: running, startedAt: startedAt ?? start, hasCard: card)
    }

    func testReadsWhatThePageStores() {
        XCTAssertEqual(PageTimerState(answer: nil), .unreadable)
        XCTAssertEqual(PageTimerState(answer: "garbage"), .unreadable)
        XCTAssertEqual(PageTimerState(answer: "none"), PageTimerState.stopped)
        let answer = #"{"startedAt":1800000000000,"pausedAt":1800000060000,"pausedTotal":5000,"title":""}"#
        XCTAssertEqual(PageTimerState(answer: answer), .running(PageTimer(startedAt: start, pausedAt: start.addingTimeInterval(60), pausedTotal: 5, title: "activity")))
    }

    func testAStoppedOrDiscardedTimerEndsItsCard() {
        XCTAssertEqual(action(.stopped), .end)
        XCTAssertEqual(action(.stopped, card: false), .end)
        XCTAssertEqual(action(.stopped, running: false), .end)
        XCTAssertEqual(action(.stopped, running: false, card: false), .keep)
    }

    func testAnotherSessionReplacesTheCard() {
        XCTAssertEqual(action(.running(timer), startedAt: start.addingTimeInterval(2)), .keep)
        XCTAssertEqual(action(.running(timer), startedAt: start.addingTimeInterval(-600)), .replace(timer))
    }

    func testAStopOnTheCardIsNotUndoneByAPageThatHasNotHeard() {
        XCTAssertEqual(action(.running(timer), running: false, card: false), .keep)
        XCTAssertEqual(action(.running(timer), running: false), .end)
    }

    func testNothingIsConcludedWithoutThePage() {
        XCTAssertEqual(action(.unreadable), .keep)
    }
}

final class ReminderPlanTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return c
    }
    private var tallinn: Calendar { calendar("Europe/Tallinn") }
    private func at(_ month: Int, _ day: Int, _ hour: Int) -> Date {
        tallinn.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }
    private func item(_ id: String, _ date: String, _ time: String = "18:00") -> ReminderList.Item {
        ReminderList.Item(id: "otf.rem." + id, date: date, time: time, title: id, body: "b")
    }
    private func row(_ id: String, _ date: Date) -> [String: Any] {
        ["id": id, "at": Int(date.timeIntervalSince1970), "title": "Gym", "body": "Starts at 18:00."]
    }

    func testReadsOnlyAListItUnderstands() {
        let good = row("otf.rem.a", at(1, 5, 18))
        XCTAssertNil(ReminderList(message: ["items": [good]], calendar: tallinn))
        XCTAssertNil(ReminderList(message: ["v": 2, "items": [good]], calendar: tallinn))
        XCTAssertNil(ReminderList(message: ["v": 1], calendar: tallinn))
        XCTAssertEqual(ReminderList(message: ["v": 1, "items": [Any]()], calendar: tallinn)?.items, [])
        // An id that is not the page's could replace one of the app's own notifications.
        let list = ReminderList(message: ["v": 1, "items": [good, row("rest", at(1, 5, 18)), ["id": "otf.rem.b"], 7]], calendar: tallinn)
        XCTAssertEqual(list?.items, [ReminderList.Item(id: "otf.rem.a", date: "2027-01-05", time: "18:00", title: "Gym", body: "Starts at 18:00.")])
    }

    func testNearestFirstWithinTheLimit() {
        let list = ReminderList(items: [item("late", "2027-01-09"), item("past", "2027-01-01"), item("soon", "2027-01-05"), item("mid", "2027-01-07")])
        let plan = ReminderPlan.next(list, now: at(1, 4, 12), calendar: tallinn, limit: 2)
        XCTAssertEqual(plan.map(\.id), ["otf.rem.soon", "otf.rem.mid"])
    }

    func testOnlyAPermissionThatShowsSomethingCounts() {
        XCTAssertTrue(ReminderPlan.reaches(.authorized, shownIn: [.disabled, .enabled, .disabled]))
        XCTAssertFalse(ReminderPlan.reaches(.authorized, shownIn: [.disabled, .disabled, .disabled]))
        XCTAssertFalse(ReminderPlan.reaches(.denied, shownIn: [.enabled, .enabled, .enabled]))
        XCTAssertFalse(ReminderPlan.reaches(.notDetermined, shownIn: [.enabled]))
    }

    func testRoomLeavesSpaceForTheOtherNotifications() {
        XCTAssertEqual(ReminderPlan.room(otherPending: 0), 61)
        XCTAssertEqual(ReminderPlan.room(otherPending: 20), 41)
        XCTAssertEqual(ReminderPlan.room(otherPending: 70), 0)
    }

    func testTimesStayOnTheWallClockThroughZonesAndClockChanges() {
        let list = ReminderList(items: [item("a", "2027-03-27"), item("b", "2027-03-29")])
        for zone in ["Europe/Tallinn", "America/New_York"] {
            let plan = ReminderPlan.next(list, now: at(3, 1, 12), calendar: calendar(zone), limit: 10)
            XCTAssertEqual(plan.map { $0.when.hour }, [18, 18])
            XCTAssertNil(plan.first?.when.timeZone)
        }
    }

    func testTheSameIdTwiceIsOneReminder() {
        let list = ReminderList(items: [item("a", "2027-01-05"), item("a", "2027-01-05")])
        XCTAssertEqual(ReminderPlan.next(list, now: at(1, 4, 12), calendar: tallinn, limit: 10).count, 1)
    }
}

final class PayLinkTests: XCTestCase {
    private func url(_ s: String) -> URL { URL(string: s)! }
    private let noon = Date(timeIntervalSince1970: 1_798_192_800) // 2026-12-25 10:00 UTC
    private let utc = TimeZone(identifier: "UTC")!

    private func built(_ amount: String?, _ merchant: String?, _ card: String?) -> String {
        PayLink.query(amount: amount, merchant: merchant, card: card, at: noon, timeZone: utc)
    }
    private func value(_ name: String, in query: String) -> String? {
        URLComponents(string: "otfproof://pay?" + query)?.queryItems?.first { $0.name == name }?.value
    }

    func testOnlyThePayLinkIsTaken() {
        XCTAssertEqual(PayLink.query(from: url("otfproof://pay?amount=1&shop=a%26b")), "amount=1&shop=a%26b")
        XCTAssertEqual(PayLink.query(from: url("OTFPROOF://PAY?amount=")), "amount=")
        for other in ["otfproof://other?amount=1", "otfrenew://pay?amount=1", "https://pay?amount=1", "otfproof:pay?amount=1"] {
            XCTAssertFalse(PayLink.matches(url(other)), other)
            XCTAssertNil(PayLink.query(from: url(other)), other)
        }
        XCTAssertNil(PayLink.query(from: url("otfproof://pay")))
    }

    func testATooLongQueryIsDroppedWhole() {
        let longest = "amount=" + String(repeating: "1", count: PayLink.limit - 7)
        XCTAssertEqual(PayLink.query(from: url("otfproof://pay?" + longest))?.count, 900)
        XCTAssertNil(PayLink.query(from: url("otfproof://pay?" + longest + "1")))
    }

    func testTheQueryReachesThePageAsText() throws {
        let nasty = "a\"b'</script>%\n\u{2028});alert(1)//"
        let script = PayLink.script(nasty)
        XCTAssertFalse(script.contains("\n"))
        let start = try XCTUnwrap(script.range(of: "window.otfNativeOpen('pay', "))
        let end = try XCTUnwrap(script.range(of: ") : (window.location.href"))
        let literal = String(script[start.upperBound..<end.lowerBound])
        let back = try JSONSerialization.jsonObject(with: Data(literal.utf8), options: [.fragmentsAllowed]) as? String
        XCTAssertEqual(back, nasty)
    }

    func testTheActionEncodesItsFields() {
        let q = built(" PLN 1,234.50 ", "A&B + C=D #1", "Visa")
        XCTAssertEqual(q, "amount=PLN%201%2C234.50&shop=A%26B%20%2B%20C%3DD%20%231&card=Visa&t=2026-12-25T10%3A00%3A00")
        XCTAssertEqual(value("shop", in: q), "A&B + C=D #1")
        XCTAssertEqual(PayLink.query(from: url("otfproof://pay?" + q)), q)
    }

    func testMissingFieldsStillOpenTheForm() {
        XCTAssertEqual(built(nil, nil, nil), "amount=&shop=&card=&t=2026-12-25T10%3A00%3A00")
    }

    func testNamesAreShortenedAndAnAmountNeverIs() {
        let q = built(String(repeating: "9", count: 41), String(repeating: "m", count: 200), String(repeating: "c", count: 200))
        XCTAssertEqual(value("amount", in: q), "")
        XCTAssertEqual(value("shop", in: q), String(repeating: "m", count: 60))
        XCTAssertEqual(value("card", in: q), String(repeating: "c", count: 40))
    }

    func testTheActionStaysWithinTheLimit() {
        let q = built("12", String(repeating: "\u{1F600}", count: 60), String(repeating: "\u{1F600}", count: 40))
        XCTAssertLessThanOrEqual(q.count, PayLink.limit)
        XCTAssertEqual(value("amount", in: q), "12")
        XCTAssertNotNil(value("t", in: q))
    }
}

final class WaitingPaymentsTests: XCTestCase {
    private var folder = URL(fileURLWithPath: NSTemporaryDirectory())
    private var file: URL { folder.appendingPathComponent("pay/waiting.json") }
    private let day: TimeInterval = 86400
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    override func setUp() {
        folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func queue() -> WaitingPayments { WaitingPayments(file: file) }
    private func held() -> [String] { queue().all(now: now).map(\.query) }

    func testAPaymentSurvivesUntilThePageHasTakenIt() {
        var before = queue()
        before.add("amount=1", now: now)
        XCTAssertEqual(before.handOver(now: now), "amount=1")
        // The app is closed before the unlock; the next run hands it over again.
        var after = queue()
        XCTAssertEqual(after.handOver(now: now), "amount=1")
        after.taken("amount=1", now: now)
        XCTAssertEqual(held(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testOneAtATimeOldestFirstAndOncePerPage() {
        var q = queue()
        q.add("amount=1", now: now)
        q.add("amount=2", now: now)
        XCTAssertEqual(q.handOver(now: now), "amount=1")
        XCTAssertNil(q.handOver(now: now), "the page still has one to take")
        q.pageReloaded()
        XCTAssertEqual(q.handOver(now: now), "amount=1")
        q.notDelivered("amount=1")
        XCTAssertEqual(q.handOver(now: now), "amount=1")
        q.taken("amount=1", now: now)
        XCTAssertEqual(q.handOver(now: now), "amount=2")
        q.taken("amount=2", now: now)
        XCTAssertNil(q.handOver(now: now))
    }

    func testTheSameLinkTwiceIsOnePayment() {
        var q = queue()
        q.add("amount=1", now: now)
        q.add("amount=1", now: now)
        XCTAssertEqual(held(), ["amount=1"])
    }

    func testAConfirmationMayComeBackEncodedDifferently() {
        var q = queue()
        q.add("shop=a'b%20c", now: now)
        q.taken("shop=a%27b%20c", now: now)
        XCTAssertEqual(held(), [])
    }

    func testOnlyTheNewestTwentyAreKept() {
        var q = queue()
        for n in 1...25 { q.add("amount=\(n)", now: now) }
        XCTAssertEqual(held(), (6...25).map { "amount=\($0)" })
    }

    func testOldOnesAreDroppedAfterTwoWeeks() {
        var q = queue()
        q.add("amount=1", now: now - 15 * day)
        q.add("amount=2", now: now - 13 * day)
        XCTAssertEqual(held(), ["amount=2"])
        XCTAssertEqual(q.handOver(now: now), "amount=2")
    }

    func testADamagedFileDoesNotStopNewPayments() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        var q = queue()
        q.add("amount=1", now: now)
        XCTAssertEqual(held(), ["amount=1"])
    }

    func testNothingIsHandedOverAnOpenSheet() {
        XCTAssertTrue(PayLink.script("a=1").hasPrefix("document.documentElement.classList.contains('has-overlay') ? false : "))
    }
}
