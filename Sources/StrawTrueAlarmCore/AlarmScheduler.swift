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
        if alarm.isEnabled, let skipped = alarm.skippedOccurrence, alarm.oneTimeDate == nil {
            let current = now()
            let present = try await isScheduled(alarm)
            if current <= skipped {
                if present, alarm.skipBridgeDate != nil {
                    return (alarm, ApplyOutcome(alarmID: alarm.id, desiredEnabled: true,
                        scheduledAfterApply: true, provenance: engine.provenance))
                }
                return try await apply(alarm)
            }
            // Do not replace a bridge that is about to ring or is still ringing.
            if present, let bridge = alarm.skipBridgeDate, bridge.timeIntervalSince(current) <= 60 {
                return (alarm, ApplyOutcome(alarmID: alarm.id, desiredEnabled: true,
                    scheduledAfterApply: true, provenance: engine.provenance))
            }
            var restored = alarm
            restored.skippedOccurrence = nil
            restored.skipBridgeDate = nil
            return try await apply(restored)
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
        updated.skipBridgeDate = nil
        if !alarm.isEnabled { updated.skippedOccurrence = nil }

        // 2. Schedule only when enabled.
        if alarm.isEnabled {
            guard let fireDate else {
                throw AlarmSchedulerError.noFutureFire
            }
            var request = alarm
            if alarm.skippedOccurrence != nil && alarm.oneTimeDate == nil {
                // AlarmKit has no recurrence exception API. Pre-register the following
                // occurrence as a fixed alarm instead of relying on background execution.
                request.oneTimeDate = fireDate
                updated.skipBridgeDate = fireDate
            }
            let systemID = try await engine.schedule(alarm: request, fireDate: fireDate)
            updated.systemIDs = [systemID]
            stillScheduled = try await engine.isScheduled(systemID: systemID)
            if stillScheduled { updated.nativeRecurring = engine.supportsNativeRecurrence && request.oneTimeDate == nil }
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
