#if canImport(AlarmKit)
import Foundation
import SwiftUI
import AlarmKit
import StrawTrueAlarmCore

/// Metadata attached to each alarm. Empty: StrawTrueAlarm identifies its own alarms by UUID.
@available(iOS 26.0, *)
struct StrawAlarmMetadata: AlarmMetadata {}

/// iOS 26+ engine backed by the system AlarmKit. Each alarm uses the app's own UUID as its system ID.
/// Recurrence is re-computed by the scheduler on launch and on foreground, not by AlarmKit.
/// Unverified against a real device: see docs/MILESTONES.md (M0).
@available(iOS 26.0, *)
struct AlarmKitEngine: AlarmEngine {
    let provenance: Provenance = .system

    func schedule(alarmID: UUID, label: String, fireDate: Date) async throws -> String {
        let state = try await AlarmManager.shared.requestAuthorization()
        guard state == .authorized else {
            throw AlarmEngineError.permissionDenied
        }

        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: label.isEmpty ? "鬧鐘" : label)
        )
        let attributes = AlarmAttributes<StrawAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: StrawAlarmMetadata(),
            tintColor: .orange
        )
        let configuration = AlarmManager.AlarmConfiguration<StrawAlarmMetadata>.alarm(
            schedule: .fixed(fireDate),
            attributes: attributes
        )
        _ = try await AlarmManager.shared.schedule(id: alarmID, configuration: configuration)
        return alarmID.uuidString
    }

    func cancel(systemID: String) async throws {
        guard let id = UUID(uuidString: systemID) else {
            throw AlarmEngineError.unknownSystemID(systemID)
        }
        try AlarmManager.shared.cancel(id: id)
    }

    func isScheduled(systemID: String) async throws -> Bool {
        guard let id = UUID(uuidString: systemID) else {
            throw AlarmEngineError.unknownSystemID(systemID)
        }
        return try AlarmManager.shared.alarms.contains { $0.id == id }
    }
}
#endif
