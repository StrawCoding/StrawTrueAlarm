import Foundation

/// In-memory engine for unit tests and previews only. Its results are always `.mock`.
public actor MockEngine: AlarmEngine {
    public nonisolated let provenance: Provenance = .mock

    private var scheduled: [String: Date] = [:]
    public private(set) var cancelledIDs: [String] = []
    private var failNextSchedule = false
    private var capacity = Int.max
    private var alerting = Set<String>()
    public private(set) var stoppedIDs: [String] = []
    private var sequence = 0

    public nonisolated let supportsNativeRecurrence: Bool
    public private(set) var lastScheduledAlarm: AlarmSpec?
    private let strictCancellation: Bool

    public init(nativeRecurrence: Bool = false, strictCancellation: Bool = false) {
        self.supportsNativeRecurrence = nativeRecurrence
        self.strictCancellation = strictCancellation
    }

    public func expire(systemID: String) {
        scheduled.removeValue(forKey: systemID)
    }

    /// Simulates the system's cap on alarms per app.
    public func limit(to count: Int) { capacity = count }

    public func injectScheduleFailure() {
        failNextSchedule = true
    }

    public func schedule(alarm: AlarmSpec, fireDate: Date) async throws -> String {
        if scheduled.count >= capacity { throw AlarmEngineError.scheduleFailed("limit") }
        if failNextSchedule {
            failNextSchedule = false
            throw AlarmEngineError.scheduleFailed("injected")
        }
        lastScheduledAlarm = alarm
        sequence += 1
        let systemID = "mock-\(alarm.id.uuidString)-\(sequence)"
        scheduled[systemID] = fireDate
        return systemID
    }

    public func cancel(systemID: String) async throws {
        cancelledIDs.append(systemID)
        if strictCancellation && scheduled[systemID] == nil {
            throw AlarmEngineError.unknownSystemID(systemID)
        }
        scheduled.removeValue(forKey: systemID)
    }

    public func canRefreshConfiguration(systemID: String) async throws -> Bool {
        scheduled[systemID] != nil && !alerting.contains(systemID)
    }
    public func markAlerting(_ id: String) { alerting.insert(id) }
    public func stopCurrentOccurrence(systemID: String) async throws {
        guard scheduled[systemID] != nil else { throw AlarmEngineError.unknownSystemID(systemID) }
        if alerting.remove(systemID) != nil { stoppedIDs.append(systemID) }
    }

    public func isScheduled(systemID: String) async throws -> Bool {
        scheduled[systemID] != nil
    }
}
