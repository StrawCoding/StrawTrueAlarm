import Foundation

public enum AlarmSchedulerError: LocalizedError, Equatable, Sendable {
    case invalidTime
    case noFutureFire
    case cancellationNotConfirmed(String)
    public var errorDescription: String? {
        switch self {
        case .invalidTime: return String(localized: "時間格式無效。", table: "Errors")
        case .noFutureFire: return String(localized: "請選擇未來的響鈴時間。", table: "Errors")
        case .cancellationNotConfirmed: return String(localized: "無法確認舊鬧鐘已取消。", table: "Errors")
        }
    }
}

/// Result of applying an explicit enabled/disabled state, verified by read-back.
public struct ApplyOutcome: Equatable, Sendable {
    public let alarmID: UUID
    public let desiredEnabled: Bool
    /// True if any owned system entry is still scheduled after the change.
    public let scheduledAfterApply: Bool
    public let provenance: Provenance

    public var matchesDesired: Bool { scheduledAfterApply == desiredEnabled }
}

/// Applies an explicit state to one owned alarm: cancel owned entries, schedule if enabled, then read back.
/// It never touches system entries that are not listed in `alarm.systemIDs`.
public actor AlarmScheduler {
    private let engine: AlarmEngine
    private let calendar: Calendar
    private let now: @Sendable () -> Date

    public init(
        engine: AlarmEngine,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.engine = engine
        self.calendar = calendar
        self.now = now
    }

    /// Preserve an existing native recurring alarm, including an alarm currently ringing.
    /// Legacy fixed schedules are migrated once, after successful system read-back.
    public func reconcile(_ alarm: AlarmSpec) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
        if alarm.isEnabled, alarm.oneTimeDate == nil, alarm.skipToken != nil,
           let skipped = alarm.skippedOccurrence {
            if now() > skipped {
                // Restore only when no surviving alarm is actively ringing or snoozing.
                var idle = true
                for id in alarm.systemIDs {
                    if try await engine.isScheduled(systemID: id),
                       !(try await engine.canRefreshConfiguration(systemID: id)) { idle = false }
                }
                if idle { return try await restoreSkipped(alarm) }
            }
            // Before the exception passes, do not replace the temporary native schedule.
            var present = true
            for id in alarm.systemIDs {
                if !(try await engine.isScheduled(systemID: id)) { present = false }
            }
            if !present && now() <= skipped {
                throw AlarmEngineError.scheduleFailed(String(localized: "略過排程的系統備援不完整，請取消略過後重試。", table: "Errors"))
            }
            let exists = try await isScheduled(alarm)
            return (alarm, ApplyOutcome(alarmID: alarm.id, desiredEnabled: true,
                scheduledAfterApply: exists, provenance: engine.provenance))
        }
        // Migrate the previous fixed bridge back to indefinite native recurrence.
        if alarm.isEnabled, alarm.oneTimeDate == nil, alarm.skippedOccurrence != nil || alarm.skipBridgeDate != nil {
            var restored = alarm
            restored.skippedOccurrence = nil
            restored.skipBridgeDate = nil
            return try await apply(restored)
        }
        // Migrate existing future alarms only when the engine confirms that they are
        // idle. Never cancel an active alert or snooze countdown just to update UI.
        if alarm.isEnabled, engine.supportsNativeRecurrence,
           alarm.registeredSnooze != alarm.allowsSnooze,
           alarm.systemIDs.count == 1, let id = alarm.systemIDs.first,
           try await engine.canRefreshConfiguration(systemID: id),
           let next = NextFireCalculator.nextFire(for: alarm, after: now(), calendar: calendar),
           next.timeIntervalSince(now()) > 60 {
            do {
                let result = try await apply(alarm)
                guard result.outcome.matchesDesired else {
                    throw AlarmEngineError.scheduleFailed(String(localized: "無法確認稍後提醒設定。", table: "Errors"))
                }
                return result
            } catch {
                let originalError = error
                // Best-effort restore the previous native configuration if replacement fails.
                var previous = alarm
                previous.snoozeEnabled = alarm.registeredSnooze ?? false
                let (restored, result) = try await apply(previous)
                guard result.matchesDesired else { throw originalError }
                var retry = restored
                retry.snoozeEnabled = alarm.snoozeEnabled
                return (retry, result)
            }
        }
        if alarm.isEnabled, let fixed = alarm.oneTimeDate {
            let aligned = alarm.realigningOneTime(calendar: calendar)
            if aligned.oneTimeDate != fixed, let moved = aligned.oneTimeDate, moved > now(), fixed > now() {
                return try await apply(aligned)
            }
            if try await isScheduled(alarm) {
                return (alarm, ApplyOutcome(alarmID: alarm.id, desiredEnabled: true,
                    scheduledAfterApply: true, provenance: engine.provenance))
            }
            if fixed <= now() {
                var completed = alarm
                completed.isEnabled = false
                completed.systemIDs = []
                completed.nativeRecurring = nil
                return (completed, ApplyOutcome(alarmID: alarm.id, desiredEnabled: false,
                    scheduledAfterApply: false, provenance: engine.provenance))
            }
            return try await apply(alarm)
        }
        if alarm.isEnabled, alarm.isValidTime, engine.supportsNativeRecurrence,
           alarm.nativeRecurring == true, alarm.systemIDs.count == 1,
           let id = alarm.systemIDs.first, try await engine.isScheduled(systemID: id) {
            return (alarm, ApplyOutcome(alarmID: alarm.id, desiredEnabled: true,
                scheduledAfterApply: true, provenance: engine.provenance))
        }
        return try await apply(alarm)
    }

    /// Install a complete temporary plan BEFORE cancelling the original alarm.
    /// The omitted weekday is covered by up to `backups` future fixed alarms. The system caps
    /// how many alarms an app may register, so fewer are used when it refuses. All other selected
    /// weekdays retain indefinite native recurrence. A stop intent restores the full rule.
    public func skipNext(_ alarm: AlarmSpec, backups: Int = 4) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
        guard engine.supportsNativeRecurrence, alarm.isEnabled, alarm.oneTimeDate == nil,
              alarm.skipToken == nil, let skipped = NextFireCalculator.nextFire(for: alarm, after: now(), calendar: calendar),
              skipped.timeIntervalSince(now()) > 60,
              let weekday = Weekday(rawValue: calendar.component(.weekday, from: skipped))
        else { throw AlarmEngineError.scheduleFailed(String(localized: "無法略過此鬧鐘，或距離響鈴不足一分鐘。", table: "Errors")) }
        for id in alarm.systemIDs {
            if try await engine.isScheduled(systemID: id),
               !(try await engine.canRefreshConfiguration(systemID: id)) {
                throw AlarmEngineError.scheduleFailed(String(localized: "鬧鐘正在響鈴或稍後提醒，請先停止當次。", table: "Errors"))
            }
        }
        var updated = alarm
        updated.skippedOccurrence = skipped
        updated.skipToken = UUID()
        let all = alarm.weekdays.isEmpty ? Set(Weekday.allCases) : alarm.weekdays
        let remaining = all.subtracting([weekday])
        var requests: [(AlarmSpec, Date)] = []
        var recurringCount = 0
        if !remaining.isEmpty {
            var recurring = alarm.systemRequest(weekdays: remaining)
            recurring.restoreOwnerID = alarm.id; recurring.skipToken = updated.skipToken
            guard let date = NextFireCalculator.nextFire(for: recurring, after: now(), calendar: calendar) else {
                throw AlarmSchedulerError.noFutureFire
            }
            requests.append((recurring, date))
            recurringCount = 1
        }
        var cursor = skipped
        for _ in 0..<max(1, backups) {
            let singleDay = alarm.systemRequest(weekdays: [weekday])
            guard let date = NextFireCalculator.nextFire(for: singleDay, after: cursor, calendar: calendar) else {
                throw AlarmSchedulerError.noFutureFire
            }
            var fixed = alarm.systemRequest(weekdays: [weekday], fixed: date)
            fixed.restoreOwnerID = alarm.id; fixed.skipToken = updated.skipToken
            requests.append((fixed, date))
            cursor = date
        }
        updated.skipBridgeDate = NextFireCalculator.nextFire(for: updated, after: now(), calendar: calendar)
        while true {
            do {
                updated.systemIDs = try await replaceStaged(oldIDs: alarm.systemIDs, requests: requests)
                break
            } catch let error as AlarmSchedulerError {
                throw error
            } catch {
                // Staging removed its partial plan; retry with one backup fewer.
                guard requests.count > recurringCount + 1 else { throw error }
                requests.removeLast()
            }
        }
        updated.skipCoverageUntil = requests.last?.1
        updated.nativeRecurring = false
        updated.registeredSnooze = alarm.allowsSnooze
        return (updated, ApplyOutcome(alarmID: alarm.id, desiredEnabled: true,
            scheduledAfterApply: true, provenance: engine.provenance))
    }

    /// Called from an alarm stop intent or foreground reconciliation. The new native
    /// schedule is read back before temporary backups are removed.
    public func restoreSkipped(_ alarm: AlarmSpec, cancelException: Bool = false) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
        guard alarm.isEnabled, alarm.oneTimeDate == nil, alarm.skipToken != nil,
              let skipped = alarm.skippedOccurrence, cancelException || now() > skipped
        else { throw AlarmEngineError.scheduleFailed(String(localized: "略過尚未結束。", table: "Errors")) }
        var updated = alarm
        updated.skipToken = nil; updated.skippedOccurrence = nil
        updated.skipBridgeDate = nil; updated.skipCoverageUntil = nil
        let request = updated.systemRequest(weekdays: updated.weekdays)
        guard let date = NextFireCalculator.nextFire(for: request, after: now(), calendar: calendar) else {
            throw AlarmSchedulerError.noFutureFire
        }
        var oldIDs = alarm.systemIDs
        while true {
            do {
                updated.systemIDs = try await replaceStaged(oldIDs: oldIDs, requests: [(request, date)])
                break
            } catch let error as AlarmSchedulerError {
                throw error
            } catch {
                // At the system limit there is no room to stage: release the farthest backup first.
                guard oldIDs.count > 1, let farthest = oldIDs.popLast() else { throw error }
                if try await engine.isScheduled(systemID: farthest) { try await engine.cancel(systemID: farthest) }
            }
        }
        updated.nativeRecurring = true
        updated.registeredSnooze = alarm.allowsSnooze
        return (updated, ApplyOutcome(alarmID: alarm.id, desiredEnabled: true,
            scheduledAfterApply: true, provenance: engine.provenance))
    }

    private func replaceStaged(oldIDs: [String], requests: [(AlarmSpec, Date)]) async throws -> [String] {
        var staged: [String] = []
        do {
            for (request, date) in requests {
                let id = try await engine.schedule(alarm: request, fireDate: date)
                staged.append(id)
                guard try await engine.isScheduled(systemID: id) else {
                    throw AlarmEngineError.scheduleFailed(String(localized: "無法確認新系統排程。", table: "Errors"))
                }
            }
            for id in oldIDs {
                guard try await engine.isScheduled(systemID: id) else { continue }
                do { try await engine.cancel(systemID: id) }
                catch { if try await engine.isScheduled(systemID: id) { throw error } }
                if try await engine.isScheduled(systemID: id) {
                    throw AlarmSchedulerError.cancellationNotConfirmed(id)
                }
            }
            return staged
        } catch {
            // Preserve the original plan on staging failure; remove any new partial plan.
            for id in staged { try? await engine.cancel(systemID: id) }
            throw error
        }
    }

    /// Preserve recurring schedules without cancelling them. Only stop an active alert.
    public func keepRecurrence(_ alarm: AlarmSpec) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
        guard alarm.isEnabled, alarm.oneTimeDate == nil, engine.supportsNativeRecurrence else {
            throw AlarmEngineError.scheduleFailed(String(localized: "此鬧鐘不支援原生重複排程。", table: "Errors"))
        }
        let (updated, outcome) = try await reconcile(alarm)
        guard outcome.matchesDesired, updated.nativeRecurring == true, updated.systemIDs.count == 1,
              let id = updated.systemIDs.first else {
            throw AlarmEngineError.scheduleFailed(String(localized: "無法確認重複排程。", table: "Errors"))
        }
        try await engine.stopCurrentOccurrence(systemID: id)
        guard try await engine.isScheduled(systemID: id) else {
            // A system that removed the schedule must not be reported as successful.
            return try await apply(updated)
        }
        return (updated, outcome)
    }

    /// Inventory is scoped to this app by the native engine. Keep every recorded
    /// enabled entry, including temporary skip coverage and snoozing alarms.
    public func removeOrphanedSchedules(keeping alarms: [AlarmSpec]) async throws {
        guard let registered = try await engine.registeredSystemIDs() else { return }
        let owned = Set(alarms.filter(\.isEnabled).flatMap(\.systemIDs))
        for id in registered.subtracting(owned).sorted() {
            guard try await engine.isScheduled(systemID: id) else { continue }
            do { try await engine.cancel(systemID: id) }
            catch { if try await engine.isScheduled(systemID: id) { throw error } }
            if try await engine.isScheduled(systemID: id) {
                throw AlarmSchedulerError.cancellationNotConfirmed(id)
            }
        }
    }

    public func isScheduled(_ alarm: AlarmSpec) async throws -> Bool {
        for id in alarm.systemIDs {
            if try await engine.isScheduled(systemID: id) { return true }
        }
        return false
    }

    public func apply(_ alarm: AlarmSpec) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
        guard alarm.isValidTime else { throw AlarmSchedulerError.invalidTime }

        // Validate before touching existing schedules.
        let fireDate = NextFireCalculator.nextFire(for: alarm, after: now(), calendar: calendar)
        if alarm.isEnabled && fireDate == nil { throw AlarmSchedulerError.noFutureFire }

        // 1. Remove only entries this app recorded for this alarm.
        var stillScheduled = false
        for systemID in alarm.systemIDs {
            // Expired one-shot alarms can disappear before cancellation. Absence is success.
            guard try await engine.isScheduled(systemID: systemID) else { continue }
            do {
                try await engine.cancel(systemID: systemID)
            } catch {
                // Do not swallow real cancellation failures or a failed read-back.
                if try await engine.isScheduled(systemID: systemID) { throw error }
            }
            if try await engine.isScheduled(systemID: systemID) {
                throw AlarmSchedulerError.cancellationNotConfirmed(systemID)
            }
        }

        var updated = alarm
        updated.systemIDs = []
        updated.nativeRecurring = nil
        updated.registeredSnooze = nil
        updated.skipBridgeDate = nil
        updated.skippedOccurrence = nil
        updated.skipToken = nil
        updated.skipCoverageUntil = nil
        updated.restoreOwnerID = nil

        // 2. Schedule only when enabled.
        if alarm.isEnabled {
            guard let fireDate else {
                throw AlarmSchedulerError.noFutureFire
            }
            let systemID = try await engine.schedule(alarm: updated, fireDate: fireDate)
            updated.systemIDs = [systemID]
            stillScheduled = try await engine.isScheduled(systemID: systemID)
            if stillScheduled {
                updated.nativeRecurring = engine.supportsNativeRecurrence && alarm.oneTimeDate == nil
                if engine.supportsNativeRecurrence { updated.registeredSnooze = alarm.allowsSnooze }
            }
        }

        // 3. Outcome reflects the read-back, not the intended state.
        let outcome = ApplyOutcome(
            alarmID: alarm.id,
            desiredEnabled: alarm.isEnabled,
            scheduledAfterApply: stillScheduled,
            provenance: engine.provenance
        )
        return (updated, outcome)
    }
}
