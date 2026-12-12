import Foundation

public enum AlarmSchedulerError: Error, Equatable, Sendable {
    case invalidTime
    case noFutureFire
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

    public func apply(_ alarm: AlarmSpec) async throws -> (updated: AlarmSpec, outcome: ApplyOutcome) {
        guard alarm.isValidTime else { throw AlarmSchedulerError.invalidTime }

        // 1. Remove only entries this app recorded for this alarm.
        var stillScheduled = false
        for systemID in alarm.systemIDs {
            try await engine.cancel(systemID: systemID)
            if try await engine.isScheduled(systemID: systemID) {
                stillScheduled = true
            }
        }

        var updated = alarm
        updated.systemIDs = []

        // 2. Schedule only when enabled.
        if alarm.isEnabled {
            guard let fireDate = NextFireCalculator.nextFire(for: alarm, after: now(), calendar: calendar) else {
                throw AlarmSchedulerError.noFutureFire
            }
            let systemID = try await engine.schedule(alarmID: alarm.id, label: alarm.label, fireDate: fireDate)
            updated.systemIDs = [systemID]
            stillScheduled = try await engine.isScheduled(systemID: systemID)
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
