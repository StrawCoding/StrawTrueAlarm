#if canImport(AlarmKit)
import Foundation
import SwiftUI
import AlarmKit
import ActivityKit
import StrawTrueAlarmCore

/// Metadata attached to each alarm. Empty: StrawTrueAlarm identifies its own alarms by UUID.
@available(iOS 26.1, *)
struct StrawAlarmMetadata: AlarmMetadata {}

/// iOS 26+ engine backed by the system AlarmKit. Each alarm uses the app's own UUID as its system ID.
/// Recurrence is owned by AlarmKit; the scheduler preserves verified recurring entries.
/// Unverified against a real device: see docs/MILESTONES.md (M0).
@available(iOS 26.1, *)
struct AlarmKitEngine: AlarmEngine {
    let provenance: Provenance = .system
    let supportsNativeRecurrence = true

    func schedule(alarm: AlarmSpec, fireDate: Date) async throws -> String {
        let state = try await AlarmManager.shared.requestAuthorization()
        guard state == .authorized else {
            throw AlarmEngineError.permissionDenied
        }

        let label = alarm.label
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: label.isEmpty ? "鬧鐘" : label)
        )
        let attributes = AlarmAttributes<StrawAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: StrawAlarmMetadata(),
            tintColor: .orange
        )
        let selected = alarm.weekdays.isEmpty ? Set(Weekday.allCases) : alarm.weekdays
        let days: [Locale.Weekday] = Weekday.allCases.filter { selected.contains($0) }.map { day in
            switch day {
            case .sunday: return .sunday
            case .monday: return .monday
            case .tuesday: return .tuesday
            case .wednesday: return .wednesday
            case .thursday: return .thursday
            case .friday: return .friday
            case .saturday: return .saturday
            }
        }
        let time = Alarm.Schedule.Relative.Time(hour: alarm.hour, minute: alarm.minute)
        let relative = Alarm.Schedule.Relative(time: time, repeats: .weekly(days))
        let sound: AlertConfiguration.AlertSound
        if let file = alarm.soundFilename {
            guard AlarmSoundLibrary.url(for: file) != nil else {
                throw AlarmEngineError.scheduleFailed("鈴聲資源遺失：\(file)")
            }
            sound = .named(file)
        } else { sound = .default }
        let configuration = AlarmManager.AlarmConfiguration<StrawAlarmMetadata>.alarm(
            schedule: alarm.oneTimeDate == nil ? .relative(relative) : .fixed(fireDate),
            attributes: attributes,
            sound: sound
        )
        _ = try await AlarmManager.shared.schedule(id: alarm.id, configuration: configuration)
        return alarm.id.uuidString
    }

    func cancel(systemID: String) async throws {
        guard let id = UUID(uuidString: systemID) else {
            throw AlarmEngineError.unknownSystemID(systemID)
        }
        try AlarmManager.shared.cancel(id: id)
    }

    func stopCurrentOccurrence(systemID: String) async throws {
        guard let id = UUID(uuidString: systemID) else { throw AlarmEngineError.unknownSystemID(systemID) }
        guard let entry = try AlarmManager.shared.alarms.first(where: { $0.id == id }) else {
            throw AlarmEngineError.unknownSystemID(systemID)
        }
        if entry.state == .alerting { try AlarmManager.shared.stop(id: id) }
        // Scheduled alarms are deliberately left untouched.
    }

    func isScheduled(systemID: String) async throws -> Bool {
        guard let id = UUID(uuidString: systemID) else {
            throw AlarmEngineError.unknownSystemID(systemID)
        }
        return try AlarmManager.shared.alarms.contains { $0.id == id }
    }
}
#endif
