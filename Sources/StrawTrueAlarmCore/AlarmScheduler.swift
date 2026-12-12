import Foundation

public enum AlarmSchedulerError: Error, Equatable, Sendable {
    case invalidTime
    case noFutureFire
    case cancellationNotConfirmed(String)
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
        if alarm.isEnabled, alarm.isValidTime, engine.supportsNativeRecurrence,
           alarm.nativeRecurring == true, alarm.systemIDs.count == 1,
           let id = alarm.systemIDs.first, try await engine.isScheduled(systemID: id) {
            return (alarm, ApplyOutcome(alarmID: alarm.id, desiredEnabled: true,
                scheduledAfterApply: true, provenance: engine.provenance))
        }
        return try await apply(alarm)
    }

    public func apply(_ alarm: AlarmSpec) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
        guard alarm.isValidTime else { throw AlarmSchedulerError.invalidTime }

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

        // 2. Schedule only when enabled.
        if alarm.isEnabled {
            guard let fireDate = NextFireCalculator.nextFire(for: alarm, after: now(), calendar: calendar) else {
                throw AlarmSchedulerError.noFutureFire
            }
            let systemID = try await engine.schedule(alarm: alarm, fireDate: fireDate)
            updated.systemIDs = [systemID]
            stillScheduled = try await engine.isScheduled(systemID: systemID)
            if stillScheduled { updated.nativeRecurring = engine.supportsNativeRecurrence }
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
