import Foundation

/// Where a result came from. UI must show `.mock` as simulated, never as a system change.
public enum Provenance: String, Codable, Sendable {
    case system
    case mock
}

public enum AlarmEngineError: LocalizedError, Equatable, Sendable {
    case permissionDenied
    case scheduleFailed(String)
    case unknownSystemID(String)
    public var errorDescription: String? {
        switch self {
        case .permissionDenied: return String(localized: "鬧鐘或通知權限未開啟。請檢查系統設定。", table: "Errors")
        case .scheduleFailed(let detail): return detail
        case .unknownSystemID: return String(localized: "系統鬧鐘識別碼無效。", table: "Errors")
        }
    }
}

/// Adapter over the platform alarm facility (AlarmKit on iOS 26+, notifications on iOS 17–25, or a mock).
/// Implementations must be explicit: `schedule` creates exactly one entry, `cancel` removes only the given ID,
/// and `isScheduled` is the read-back used to verify every change.
public protocol AlarmEngine: Sendable {
    var provenance: Provenance { get }
    var supportsNativeRecurrence: Bool { get }
    func registeredSystemIDs() async throws -> Set<String>?
    func schedule(alarm: AlarmSpec, fireDate: Date) async throws -> String
    func cancel(systemID: String) async throws
    func isScheduled(systemID: String) async throws -> Bool
    func stopCurrentOccurrence(systemID: String) async throws
    func canRefreshConfiguration(systemID: String) async throws -> Bool
}

public extension AlarmEngine {
    var supportsNativeRecurrence: Bool { false }
    func registeredSystemIDs() async throws -> Set<String>? { nil }
    func canRefreshConfiguration(systemID: String) async throws -> Bool { false }
    func stopCurrentOccurrence(systemID: String) async throws {
        throw AlarmEngineError.scheduleFailed(String(localized: "不支援停止當次響鈴。", table: "Errors"))
    }
}
