import Foundation

public enum AlarmSchedulerError: LocalizedError, Equatable, Sendable {
    case invalidTime
    case noFutureFire
    case cancellationNotConfirmed(String)
    public var errorDescription: String? {
        switch self {
        case .invalidTime: return "時間格式無效。"
        case .noFutureFire: return "請選擇未來的響鈴時間。"
        case .cancellationNotConfirmed: return "無法確認舊鬧鐘已取消。"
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
        calendar: Calendar = .current,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.engine = engine
        self.calendar = calendar
        self.now = now
    }

    /// Preserve an existing native recurring alarm, including an alarm currently ringing.
    /// Legacy fixed schedules are migrated once, after successful system read-back.
    public func reconcile(_ alarm: AlarmSpec) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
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
                    throw AlarmEngineError.scheduleFailed("無法確認稍後提醒設定。")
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

    /// Preserve recurring schedules without cancelling them. Only stop an active alert.
    public func keepRecurrence(_ alarm: AlarmSpec) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
        guard alarm.isEnabled, alarm.oneTimeDate == nil, engine.supportsNativeRecurrence else {
            throw AlarmEngineError.scheduleFailed("此鬧鐘不支援原生重複排程。")
        }
        let (updated, outcome) = try await reconcile(alarm)
        guard outcome.matchesDesired, updated.nativeRecurring == true, updated.systemIDs.count == 1,
              let id = updated.systemIDs.first else {
            throw AlarmEngineError.scheduleFailed("無法確認重複排程。")
        }
        try await engine.stopCurrentOccurrence(systemID: id)
        guard try await engine.isScheduled(systemID: id) else {
            // A system that removed the schedule must not be reported as successful.
            return try await apply(updated)
        }
        return (updated, outcome)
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
