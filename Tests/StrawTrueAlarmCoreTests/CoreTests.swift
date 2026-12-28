import XCTest
@testable import StrawTrueAlarmCore

final class NextFireCalculatorTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = h; c.minute = min
        return calendar.date(from: c)!
    }

    func testOneShotPicksNextOccurrenceToday() {
        let alarm = AlarmSpec(hour: 7, minute: 30)
        // 2026-12-12 is a Saturday
        let next = NextFireCalculator.nextFire(for: alarm, after: date(2026, 12, 12, 6, 0), calendar: calendar)
        XCTAssertEqual(next, date(2026, 12, 12, 7, 30))
    }

    func testOneShotRollsToTomorrowWhenPassed() {
        let alarm = AlarmSpec(hour: 7, minute: 30)
        let next = NextFireCalculator.nextFire(for: alarm, after: date(2026, 12, 12, 8, 0), calendar: calendar)
        XCTAssertEqual(next, date(2026, 12, 13, 7, 30))
    }

    func testWeeklyPicksEarliestSelectedWeekday() {
        // Monday only, asked on Saturday -> Monday 2026-12-14
        let alarm = AlarmSpec(hour: 7, minute: 30, weekdays: [.monday])
        let next = NextFireCalculator.nextFire(for: alarm, after: date(2026, 12, 12, 10, 0), calendar: calendar)
        XCTAssertEqual(next, date(2026, 12, 14, 7, 30))
    }

    func testWeeklyMultipleDaysPicksSoonest() {
        let alarm = AlarmSpec(hour: 7, minute: 0, weekdays: [.monday, .sunday])
        // Saturday -> Sunday 2026-12-13 comes before Monday
        let next = NextFireCalculator.nextFire(for: alarm, after: date(2026, 12, 12, 10, 0), calendar: calendar)
        XCTAssertEqual(next, date(2026, 12, 13, 7, 0))
    }

    func testResultIsStrictlyAfterReferenceDate() {
        let alarm = AlarmSpec(hour: 7, minute: 30)
        let exact = date(2026, 12, 12, 7, 30)
        let next = NextFireCalculator.nextFire(for: alarm, after: exact, calendar: calendar)
        XCTAssertEqual(next, date(2026, 12, 13, 7, 30))
    }

    func testDisabledAlarmHasNoFireDate() {
        let alarm = AlarmSpec(hour: 7, minute: 30, isEnabled: false)
        XCTAssertNil(NextFireCalculator.nextFire(for: alarm, after: date(2026, 12, 12, 6, 0), calendar: calendar))
    }

    func testInvalidTimeHasNoFireDate() {
        let alarm = AlarmSpec(hour: 25, minute: 0)
        XCTAssertNil(NextFireCalculator.nextFire(for: alarm, after: date(2026, 12, 12, 6, 0), calendar: calendar))
    }
}

final class AlarmSchedulerTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }()

    private var referenceNow: Date {
        var c = DateComponents()
        c.year = 2026; c.month = 12; c.day = 12; c.hour = 6
        return calendar.date(from: c)!
    }

    private func makeScheduler(_ engine: MockEngine) -> AlarmScheduler {
        let now = referenceNow
        return AlarmScheduler(engine: engine, calendar: calendar, now: { now })
    }

    func testEnableSchedulesAndReadsBack() async throws {
        let engine = MockEngine()
        let scheduler = makeScheduler(engine)
        let alarm = AlarmSpec(hour: 7, minute: 30)

        let (updated, outcome) = try await scheduler.apply(alarm)

        XCTAssertEqual(updated.systemIDs.count, 1)
        XCTAssertTrue(outcome.matchesDesired)
        XCTAssertEqual(outcome.provenance, .mock)
    }

    func testDisableCancelsOwnedEntryAndReadsBackOff() async throws {
        let engine = MockEngine()
        let scheduler = makeScheduler(engine)
        var alarm = AlarmSpec(hour: 7, minute: 30)
        let (scheduled, _) = try await scheduler.apply(alarm)

        alarm = scheduled
        alarm.isEnabled = false
        let (disabled, outcome) = try await scheduler.apply(alarm)

        XCTAssertTrue(disabled.systemIDs.isEmpty)
        XCTAssertFalse(outcome.scheduledAfterApply)
        XCTAssertTrue(outcome.matchesDesired)
    }

    func testEnableIsIdempotentAndReplacesOwnedEntry() async throws {
        let engine = MockEngine()
        let scheduler = makeScheduler(engine)
        let (first, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        let (second, outcome) = try await scheduler.apply(first)

        XCTAssertEqual(second.systemIDs.count, 1)
        XCTAssertNotEqual(first.systemIDs, second.systemIDs)
        XCTAssertTrue(outcome.matchesDesired)
        let cancelled = await engine.cancelledIDs
        XCTAssertEqual(cancelled, first.systemIDs)
    }

    func testNeverCancelsEntriesNotOwnedByAlarm() async throws {
        let engine = MockEngine()
        let scheduler = makeScheduler(engine)
        let (owned, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        let (unrelated, _) = try await scheduler.apply(AlarmSpec(hour: 8, minute: 30))
        var alarm = owned
        alarm.isEnabled = false
        _ = try await scheduler.apply(alarm)
        let cancelled = await engine.cancelledIDs
        XCTAssertEqual(cancelled, owned.systemIDs)
        let remains = try await engine.isScheduled(systemID: unrelated.systemIDs[0])
        XCTAssertTrue(remains)
    }

    func testScheduleFailurePropagatesAndDoesNotReportSuccess() async {
        let engine = MockEngine()
        await engine.injectScheduleFailure()
        let scheduler = makeScheduler(engine)

        do {
            _ = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
            XCTFail("expected failure")
        } catch {
            XCTAssertEqual(error as? AlarmEngineError, .scheduleFailed("injected"))
        }
    }

    func testInvalidTimeIsRejectedBeforeAnyEngineCall() async throws {
        let engine = MockEngine()
        let scheduler = makeScheduler(engine)

        do {
            _ = try await scheduler.apply(AlarmSpec(hour: 7, minute: 60))
            XCTFail("expected invalidTime")
        } catch {
            XCTAssertEqual(error as? AlarmSchedulerError, .invalidTime)
        }
        let cancelled = await engine.cancelledIDs
        XCTAssertTrue(cancelled.isEmpty)
    }

    func testExpiredLegacyAlarmIsRepairedWithoutCancellingMissingID() async throws {
        let engine = MockEngine(nativeRecurrence: true, strictCancellation: true)
        let scheduler = makeScheduler(engine)
        let legacy = AlarmSpec(hour: 7, minute: 30, weekdays: [.monday], systemIDs: ["expired"])
        let (updated, result) = try await scheduler.reconcile(legacy)
        XCTAssertTrue(result.matchesDesired)
        XCTAssertEqual(updated.nativeRecurring, true)
        let cancelled = await engine.cancelledIDs
        XCTAssertTrue(cancelled.isEmpty)
        let requested = await engine.lastScheduledAlarm
        XCTAssertEqual(requested?.weekdays, [.monday])
    }

    func testNativeRecurringAlarmIsPreservedOnForeground() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        let (first, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        let (second, result) = try await scheduler.reconcile(first)
        XCTAssertEqual(first, second)
        XCTAssertTrue(result.matchesDesired)
        let cancelled = await engine.cancelledIDs
        XCTAssertTrue(cancelled.isEmpty)
    }

    func testMissingRecurringAlarmIsRecreated() async throws {
        let engine = MockEngine(nativeRecurrence: true, strictCancellation: true)
        let scheduler = makeScheduler(engine)
        let (first, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        await engine.expire(systemID: first.systemIDs[0])
        let (second, result) = try await scheduler.reconcile(first)
        XCTAssertNotEqual(first.systemIDs, second.systemIDs)
        XCTAssertTrue(result.matchesDesired)
    }

    func testLegacyExistingAlarmIsMigratedOnce() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        var (legacy, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        legacy.nativeRecurring = nil
        let (migrated, _) = try await scheduler.reconcile(legacy)
        let (again, _) = try await scheduler.reconcile(migrated)
        XCTAssertEqual(migrated, again)
        XCTAssertEqual(migrated.nativeRecurring, true)
        let cancelled = await engine.cancelledIDs
        XCTAssertEqual(cancelled, legacy.systemIDs)
    }

    func testOneTimeUsesAbsoluteDateAndDoesNotRepeat() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        let future = referenceNow.addingTimeInterval(120)
        let (scheduled, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30, oneTimeDate: future))
        XCTAssertEqual(scheduled.nativeRecurring, false)
        XCTAssertEqual(NextFireCalculator.nextFire(for: scheduled, after: referenceNow, calendar: calendar), future)
        XCTAssertNil(NextFireCalculator.nextFire(for: scheduled, after: future, calendar: calendar))
        let (same, _) = try await scheduler.reconcile(scheduled)
        XCTAssertEqual(same, scheduled)
        await engine.expire(systemID: scheduled.systemIDs[0])
        let later = future.addingTimeInterval(1)
        let laterScheduler = AlarmScheduler(engine: engine, calendar: calendar, now: { later })
        let (completed, outcome) = try await laterScheduler.reconcile(scheduled)
        XCTAssertFalse(completed.isEnabled)
        XCTAssertTrue(outcome.matchesDesired)
        XCTAssertTrue(completed.systemIDs.isEmpty)
    }

    func testInvalidOneTimeEditPreservesOldSchedule() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        var (alarm, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        alarm.oneTimeDate = referenceNow.addingTimeInterval(-1)
        do {
            _ = try await scheduler.apply(alarm)
            XCTFail("Expected expired date rejection")
        } catch {
            XCTAssertEqual(error as? AlarmSchedulerError, .noFutureFire)
        }
        let exists = try await engine.isScheduled(systemID: alarm.systemIDs[0])
        XCTAssertTrue(exists)
    }

    func testLegacyJSONDecodesWithoutOneTimeDate() throws {
        let alarm = AlarmSpec(hour: 7, minute: 30)
        let data = try JSONEncoder().encode(alarm)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "oneTimeDate")
        json.removeValue(forKey: "nativeRecurring")
        let legacy = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(AlarmSpec.self, from: legacy)
        XCTAssertNil(decoded.oneTimeDate)
        XCTAssertNil(decoded.nativeRecurring)
    }

    func testToneAndGroupRoundTrip() throws {
        let alarm = AlarmSpec(hour: 7, minute: 0, tone: .bell, group: "上課")
        let restored = try JSONDecoder().decode(AlarmSpec.self, from: JSONEncoder().encode(alarm))
        XCTAssertEqual(restored.selectedTone, .bell)
        XCTAssertEqual(restored.group, "上課")
        XCTAssertEqual(restored.selectedTone.filename, "sta-bell.wav")
    }

    func testLegacyToneAndGroupDefaults() throws {
        let alarm = AlarmSpec(hour: 7, minute: 0)
        let restored = try JSONDecoder().decode(AlarmSpec.self, from: JSONEncoder().encode(alarm))
        XCTAssertEqual(restored.selectedTone, .system)
        XCTAssertNil(restored.group)
        XCTAssertNil(restored.selectedTone.filename)
    }

    func testRetainedOneTimeRearmsTodayOrTomorrow() throws {
        let expired = referenceNow.addingTimeInterval(-86400)
        var alarm = AlarmSpec(hour: 7, minute: 30, isEnabled: false, oneTimeDate: expired)
        alarm.rearmExpiredOneTime(after: referenceNow, calendar: calendar)
        let today = try XCTUnwrap(alarm.oneTimeDate)
        XCTAssertTrue(calendar.isDate(today, inSameDayAs: referenceNow))
        XCTAssertEqual(calendar.component(.hour, from: today), 7)
        XCTAssertEqual(calendar.component(.minute, from: today), 30)
        let later = referenceNow.addingTimeInterval(3*3600)
        alarm.rearmExpiredOneTime(after: later, calendar: calendar)
        let tomorrow = try XCTUnwrap(alarm.oneTimeDate)
        XCTAssertEqual(calendar.component(.day, from: tomorrow), 13)
        XCTAssertEqual(calendar.component(.hour, from: tomorrow), 7)
    }

    func testDeleteAfterFireIsNotRearmed() {
        let expired = referenceNow.addingTimeInterval(-3600)
        var alarm = AlarmSpec(hour: 7, minute: 30, oneTimeDate: expired, deleteAfterFire: true)
        alarm.rearmExpiredOneTime(after: referenceNow, calendar: calendar)
        XCTAssertEqual(alarm.oneTimeDate, expired)
    }

    func testVolumeAndCompletionSettingsRoundTrip() throws {
        let alarm = AlarmSpec(hour: 7, minute: 0, tone: .bell, deleteAfterFire: true, volumePercent: 40)
        let restored = try JSONDecoder().decode(AlarmSpec.self, from: JSONEncoder().encode(alarm))
        XCTAssertEqual(restored.soundFilename, "sta-bell-40.wav")
        XCTAssertEqual(restored.deleteAfterFire, true)
        XCTAssertEqual(restored.effectiveVolume, 40)
        XCTAssertNil(AlarmSpec(hour: 7, minute: 0, volumePercent: 40).soundFilename)
        XCTAssertEqual(AlarmSpec(hour: 7, minute: 0, tone: .bell).soundFilename, "sta-bell.wav")
    }

    func testImportedSoundRoundTripAndVolume() throws {
        let id = UUID()
        let alarm = AlarmSpec(hour: 7, minute: 0, volumePercent: 40, importedSoundID: id, importedSoundName: "My ringtone")
        let restored = try JSONDecoder().decode(AlarmSpec.self, from: JSONEncoder().encode(alarm))
        XCTAssertEqual(restored.soundFilename, "sta-import-\(id.uuidString)-40.caf")
        XCTAssertEqual(restored.importedSoundName, "My ringtone")
        XCTAssertEqual(restored.effectiveVolume, 40)
    }

    func testKeepRecurrenceStopsOnlyCurrentAlertWithoutRescheduling() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        let (alarm, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        let id = try XCTUnwrap(alarm.systemIDs.first)
        await engine.markAlerting(id)
        let (kept, outcome) = try await scheduler.keepRecurrence(alarm)
        XCTAssertEqual(kept, alarm)
        XCTAssertTrue(outcome.matchesDesired)
        let stopped = await engine.stoppedIDs
        let cancelled = await engine.cancelledIDs
        XCTAssertEqual(stopped, [id])
        XCTAssertTrue(cancelled.isEmpty)
    }

    func testKeepScheduledRecurrenceDoesNotCancelOrSkipFuture() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        let (alarm, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30, weekdays: [.monday]))
        let (kept, _) = try await scheduler.keepRecurrence(alarm)
        XCTAssertEqual(kept, alarm)
        let stopped = await engine.stoppedIDs
        let cancelled = await engine.cancelledIDs
        XCTAssertTrue(stopped.isEmpty)
        XCTAssertTrue(cancelled.isEmpty)
        XCTAssertEqual(NextFireCalculator.nextFire(for: kept, after: referenceNow, calendar: calendar),
                       NextFireCalculator.nextFire(for: alarm, after: referenceNow, calendar: calendar))
    }

    func testLegacySkipBridgeMigratesBackToNativeRecurrence() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        var (legacy, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        legacy.skippedOccurrence = referenceNow.addingTimeInterval(5400)
        legacy.skipBridgeDate = referenceNow.addingTimeInterval(91800)
        legacy.nativeRecurring = false
        let (restored, result) = try await scheduler.reconcile(legacy)
        XCTAssertTrue(result.matchesDesired)
        XCTAssertEqual(restored.nativeRecurring, true)
        XCTAssertNil(restored.skippedOccurrence)
        XCTAssertNil(restored.skipBridgeDate)
        let request = await engine.lastScheduledAlarm
        XCTAssertNil(request?.oneTimeDate)
    }

    func testSnoozeDefaultsToFiveMinutesAndCanBeDisabled() throws {
        let original = AlarmSpec(hour: 7, minute: 0)
        XCTAssertTrue(original.allowsSnooze)
        XCTAssertEqual(original.snoozeSeconds, 300)
        var disabled = original
        disabled.snoozeEnabled = false
        let restored = try JSONDecoder().decode(AlarmSpec.self, from: JSONEncoder().encode(disabled))
        XCTAssertFalse(restored.allowsSnooze)
        XCTAssertNil(restored.snoozeSeconds)
    }

    func testNativeSnoozeSettingRecordedAndRecurringSchedulePreserved() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        let (first, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 0))
        XCTAssertEqual(first.registeredSnooze, true)
        let (same, _) = try await scheduler.reconcile(first)
        XCTAssertEqual(same, first)
        var disabled = first
        disabled.snoozeEnabled = false
        let (updated, _) = try await scheduler.apply(disabled)
        XCTAssertEqual(updated.registeredSnooze, false)
        XCTAssertEqual(updated.nativeRecurring, true)
    }

    func testDailySkipPreRegistersFourBackupsAndNativeOtherDays() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        let (original, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30))
        let next = try XCTUnwrap(NextFireCalculator.nextFire(for: original, after: referenceNow, calendar: calendar))
        let (skipped, outcome) = try await scheduler.skipNext(original)
        XCTAssertTrue(outcome.matchesDesired)
        XCTAssertEqual(skipped.systemIDs.count, 5)
        XCTAssertEqual(skipped.skippedOccurrence, next)
        XCTAssertEqual(skipped.skipCoverageUntil, calendar.date(byAdding: .day, value: 28, to: next))
        XCTAssertEqual(NextFireCalculator.nextFire(for: skipped, after: referenceNow, calendar: calendar), calendar.date(byAdding: .day, value: 1, to: next))
        let (preserved, _) = try await scheduler.reconcile(skipped)
        XCTAssertEqual(preserved, skipped)
        let later = next.addingTimeInterval(120)
        let restoreScheduler = AlarmScheduler(engine: engine, calendar: calendar, now: { later })
        let (restored, _) = try await restoreScheduler.restoreSkipped(skipped)
        XCTAssertNil(restored.skipToken)
        XCTAssertEqual(restored.nativeRecurring, true)
        XCTAssertEqual(restored.systemIDs.count, 1)
    }

    func testSkipUsesFewerBackupsAtSystemLimitAndCanStillRestore() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        var originals: [AlarmSpec] = []
        for minute in 0..<3 { originals.append(try await scheduler.apply(AlarmSpec(hour: 7, minute: minute)).updated) }
        await engine.limit(to: 9)
        var skipped: [AlarmSpec] = []
        for alarm in originals { skipped.append(try await scheduler.skipNext(alarm, backups: 2).updated) }
        XCTAssertEqual(skipped.map(\.systemIDs.count), [3, 3, 2])
        await engine.limit(to: 8)
        let later = try XCTUnwrap(skipped[0].skippedOccurrence).addingTimeInterval(600)
        let restorer = AlarmScheduler(engine: engine, calendar: calendar, now: { later })
        for alarm in skipped {
            let (restored, _) = try await restorer.restoreSkipped(alarm)
            XCTAssertEqual(restored.systemIDs.count, 1)
            let exists = try await restorer.isScheduled(restored)
            XCTAssertTrue(exists)
        }
    }

    func testWeeklySkipStagingFailurePreservesOriginal() async throws {
        let engine = MockEngine(nativeRecurrence: true)
        let scheduler = makeScheduler(engine)
        let (original, _) = try await scheduler.apply(AlarmSpec(hour: 7, minute: 30, weekdays: [.monday]))
        await engine.limit(to: 1)
        do {
            _ = try await scheduler.skipNext(original)
            XCTFail("Expected failure")
        } catch {}
        let stillExists = try await scheduler.isScheduled(original)
        XCTAssertTrue(stillExists)
        await engine.limit(to: 100)
        let (skipped, _) = try await scheduler.skipNext(original)
        XCTAssertEqual(skipped.systemIDs.count, 4)
        let next = try XCTUnwrap(skipped.skippedOccurrence)
        XCTAssertEqual(NextFireCalculator.nextFire(for: skipped, after: referenceNow, calendar: calendar), calendar.date(byAdding: .day, value: 7, to: next))
    }

    func testDonationLinksFailClosedAndOnlyAllowConfiguredAmounts() {
        XCTAssertNil(SupportConfiguration.destination(for: 60, links: [:]))
        XCTAssertNil(SupportConfiguration.destination(for: 60, links: ["60": ""]))
        XCTAssertNil(SupportConfiguration.destination(for: 60, links: ["60": "http://example.com/pay"]))
        XCTAssertNil(SupportConfiguration.destination(for: 60, links: ["60": "https://user:pass@example.com/pay"]))
        XCTAssertNil(SupportConfiguration.destination(for: 999, links: ["999": "https://example.com/pay"]))
        XCTAssertEqual(SupportConfiguration.destination(for: 60, links: ["60": "https://example.com/pay60"])?.absoluteString,
                       "https://example.com/pay60")
    }

    func testOnlineAudioURLAndYouTubeIDValidation() {
        XCTAssertEqual(OnlineSoundSource.videoID("https://youtu.be/abcdefghijk?t=10"), "abcdefghijk")
        XCTAssertEqual(OnlineSoundSource.videoID("https://www.youtube.com/watch?v=abcdefghijk"), "abcdefghijk")
        XCTAssertEqual(OnlineSoundSource.videoID("https://www.youtube.com/shorts/abcdefghijk"), "abcdefghijk")
        XCTAssertNil(OnlineSoundSource.videoID("https://youtube.com.example.com/watch?v=abcdefghijk"))
        XCTAssertNil(OnlineSoundSource.videoID("https://youtube.com/watch?v=bad"))
        XCTAssertNil(OnlineSoundSource.httpsURL("http://example.com/a.mp3"))
        XCTAssertNil(OnlineSoundSource.httpsURL("https://user:password@example.com/a.mp3"))
        XCTAssertNotNil(OnlineSoundSource.httpsURL("https://example.com/a.mp3"))
    }

    func testExpandedBuiltInToneCatalogAndGainFilenames() throws {
        XCTAssertEqual(AlarmTone.allCases.count, 17)
        XCTAssertNil(AlarmTone.system.filename)
        let bundled = AlarmTone.allCases.filter { $0 != .system }
        XCTAssertEqual(Set(bundled.compactMap(\.filename)).count, 16)
        for tone in bundled {
            for gain in stride(from: 10, through: 100, by: 10) {
                let alarm = AlarmSpec(hour: 7, minute: 0, tone: tone, volumePercent: gain)
                let expected = "sta-\(tone.rawValue)\(gain == 100 ? "" : "-\(gain)").wav"
                XCTAssertEqual(alarm.soundFilename, expected)
                let decoded = try JSONDecoder().decode(AlarmSpec.self, from: JSONEncoder().encode(alarm))
                XCTAssertEqual(decoded.tone, tone)
            }
        }
        XCTAssertEqual(AlarmTone(rawValue: "sunrise"), .sunrise)
        XCTAssertEqual(AlarmTone(rawValue: "digital"), .digital)
        XCTAssertEqual(AlarmTone(rawValue: "bell"), .bell)
        XCTAssertEqual(AlarmTone(rawValue: "pulse"), .pulse)
    }
}

final class CloudSyncTests: XCTestCase {
    private let a = AlarmSpec(hour: 7, minute: 0, label: "a")
    private let b = AlarmSpec(hour: 8, minute: 0, label: "b")
    private func snap(_ alarms: [AlarmSpec], _ groups: [String] = []) -> SyncSnapshot {
        SyncSnapshot(alarms: alarms, groups: groups)
    }

    func testMissingRemoteNeverDeletes() {
        XCTAssertEqual(CloudSync.merge(base: snap([a]), local: snap([a]), remote: nil), snap([a]))
    }
    func testFirstSyncIsUnion() {
        XCTAssertEqual(CloudSync.merge(base: nil, local: snap([a]), remote: snap([b])).alarms.map(\.id), [a.id, b.id])
    }
    func testDeletionPropagatesBothWays() {
        let marked = SyncSnapshot(alarms: [], groups: [], deleted: [a.id])
        XCTAssertTrue(CloudSync.merge(base: snap([a]), local: snap([a]), remote: marked).alarms.isEmpty)
        let gone = CloudSync.merge(base: snap([a]), local: snap([]), remote: snap([a]))
        XCTAssertTrue(gone.alarms.isEmpty)
        XCTAssertEqual(gone.deleted, [a.id])
    }

    /// A second device that wrote before the cloud copy arrived must not lose its alarms.
    func testLateDownloadNeverDeletes() {
        let first = CloudSync.merge(base: nil, local: snap([b]), remote: nil)
        let later = CloudSync.merge(base: first, local: snap([b]), remote: snap([a]))
        XCTAssertEqual(Set(later.alarms.map(\.id)), [a.id, b.id])
    }

    func testReimportedAlarmClearsItsDeletionMarker() {
        let merged = CloudSync.merge(base: snap([]), local: snap([a]),
                                     remote: SyncSnapshot(alarms: [], groups: [], deleted: [a.id]))
        XCTAssertEqual(merged.alarms.map(\.id), [a.id])
        XCTAssertNil(merged.deleted)
    }

    func testGroupChangeKeepsScheduleAndOneTimeFollowsTimeZone() {
        var moved = a; moved.group = "work"
        XCTAssertTrue(a.keepsSchedule(for: moved))
        var later = a; later.minute = 5
        XCTAssertFalse(a.keepsSchedule(for: later))
        var taipei = Calendar(identifier: .gregorian); taipei.timeZone = TimeZone(identifier: "Asia/Taipei")!
        var tokyo = taipei; tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let instant = taipei.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 7))!
        let once = AlarmSpec(hour: 7, minute: 0, oneTimeDate: instant)
        XCTAssertEqual(once.realigningOneTime(calendar: tokyo).oneTimeDate, instant.addingTimeInterval(-3600))
        XCTAssertEqual(once.realigningOneTime(calendar: taipei), once)
    }

    func testDamagedRecordsAndUnknownTonesDoNotLoseTheRest() throws {
        var json = String(data: try JSONEncoder().encode([AlarmSpec(hour: 7, minute: 0, tone: .bell)]), encoding: .utf8)!
        json = json.replacingOccurrences(of: "\"bell\"", with: "\"future-tone\"")
        json.insert(contentsOf: "{\"hour\":1},", at: json.index(after: json.startIndex))
        let result = try AlarmArchive.decode(Data(json.utf8))
        XCTAssertEqual(result.dropped, 1)
        XCTAssertEqual(result.alarms.first?.selectedTone, .system)
    }
    func testEditBeatsDeletion() {
        var edited = a; edited.hour = 9
        XCTAssertEqual(CloudSync.merge(base: snap([a]), local: snap([]), remote: snap([edited])).alarms.first?.hour, 9)
        XCTAssertEqual(CloudSync.merge(base: snap([a]), local: snap([edited]), remote: snap([])).alarms.first?.hour, 9)
    }
    func testOnlyChangedSideWins() {
        var edited = a; edited.isEnabled = false
        XCTAssertEqual(CloudSync.merge(base: snap([a]), local: snap([a]), remote: snap([edited])), snap([edited]))
        XCTAssertEqual(CloudSync.merge(base: snap([a]), local: snap([edited]), remote: snap([a])), snap([edited]))
    }
    func testDeviceStateIsNotSynced() {
        var scheduled = a; scheduled.systemIDs = ["x"]; scheduled.skipToken = UUID()
        XCTAssertEqual(snap([scheduled]), snap([a]))
    }
    func testGroupRemoval() {
        XCTAssertEqual(CloudSync.merge(base: snap([], ["work"]), local: snap([], ["work"]), remote: snap([])).groups, [])
        XCTAssertEqual(CloudSync.merge(base: nil, local: snap([], ["work"]), remote: snap([], ["home"])).groups, ["home", "work"])
    }
}

final class AlarmBackupTests: XCTestCase {
    private let a = AlarmSpec(hour: 7, minute: 0, label: "a", group: "work")

    func testRoundTrip() {
        let snapshot = SyncSnapshot(alarms: [a], groups: ["work"])
        XCTAssertEqual(try? AlarmBackup.decode(AlarmBackup.encode(snapshot)), snapshot)
    }
    func testDeviceStateInFileIsDropped() {
        var owned = a; owned.systemIDs = ["foreign"]
        let text = String(decoding: try! AlarmBackup.encode(SyncSnapshot(alarms: [a], groups: [])), as: UTF8.self)
        let tampered = text.replacingOccurrences(of: "\"systemIDs\" : [", with: "\"systemIDs\" : [\"foreign\"")
        XCTAssertTrue(tampered != text)
        XCTAssertEqual(try? AlarmBackup.decode(Data(tampered.utf8)).alarms.first?.systemIDs, [])
    }
    func testRejectsBadInput() {
        var bad = a; bad.hour = 99
        XCTAssertTrue((try? AlarmBackup.decode(Data("{}".utf8))) == nil)
        XCTAssertTrue((try? AlarmBackup.decode(AlarmBackup.encode(SyncSnapshot(alarms: [bad], groups: [])))) == nil)
        XCTAssertTrue((try? AlarmBackup.decode(AlarmBackup.encode(SyncSnapshot(alarms: [a, a], groups: [])))) == nil)
    }
    func testImportKeepsOtherAlarmsAndFileWins() {
        var newer = a; newer.hour = 9
        let other = AlarmSpec(hour: 8, minute: 0)
        let result = AlarmBackup.restoring(SyncSnapshot(alarms: [newer], groups: []),
                                           onto: SyncSnapshot(alarms: [a, other], groups: ["home"]))
        XCTAssertEqual(result.alarms.map(\.hour), [9, 8])
        XCTAssertEqual(result.groups, ["home", "work"])
    }
}

final class NotificationPlanTests: XCTestCase {
    func testBudgetNeverExceedsSystemLimit() {
        var used = 0, scheduled = 0
        while case let burst = NotificationPlan.burst(days: 1, otherPending: used), burst > 0 {
            used += burst; scheduled += 1
        }
        XCTAssertLessThanOrEqual(used, NotificationPlan.systemLimit)
        XCTAssertGreaterThanOrEqual(scheduled, 12)
        XCTAssertEqual(NotificationPlan.burst(days: 5, otherPending: 60), 0)
    }

    func testRepeatingSlotsCarryIntoTheNextDay() {
        let slots = NotificationPlan.slots(hour: 23, minute: 59, weekdays: [.saturday], burst: 3)
        XCTAssertEqual(slots.map(\.components.weekday), [7, 7, 1])
        XCTAssertEqual(slots[2].components.hour, 0)
        XCTAssertEqual(slots[2].components.second, 30)
    }

    func testIdentifierParsing() {
        let id = "sta-\(UUID().uuidString)-1800000000"
        XCTAssertEqual(NotificationPlan.parse(id + "-3-w2")?.systemID, id)
        XCTAssertEqual(NotificationPlan.parse(id + "-3")?.index, 3)
        XCTAssertNil(NotificationPlan.parse("other"))
    }
}
