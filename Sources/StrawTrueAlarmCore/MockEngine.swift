import Foundation

/// In-memory engine for unit tests and previews only. Its results are always `.mock`.
public actor MockEngine: AlarmEngine {
    public nonisolated let provenance: Provenance = .mock

    private var scheduled: [String: Date] = [:]
    public private(set) var cancelledIDs: [String] = []
    private var failNextSchedule = false
    private var sequence = 0

    public init() {}

    public func injectScheduleFailure() {
        failNextSchedule = true
    }

    public func schedule(alarmID: UUID, label: String, fireDate: Date) async throws -> String {
        if failNextSchedule {
            failNextSchedule = false
            throw AlarmEngineError.scheduleFailed("injected")
        }
        sequence += 1
        let systemID = "mock-\(alarmID.uuidString)-\(sequence)"
        scheduled[systemID] = fireDate
        return systemID
    }

    public func cancel(systemID: String) async throws {
        cancelledIDs.append(systemID)
        scheduled.removeValue(forKey: systemID)
    }

    public func isScheduled(systemID: String) async throws -> Bool {
        scheduled[systemID] != nil
    }
}
