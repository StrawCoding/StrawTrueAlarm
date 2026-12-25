#if canImport(AlarmKit)
import Foundation
import SwiftUI
import AlarmKit
import ActivityKit
import AppIntents
import StrawTrueAlarmCore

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

        let label = alarm.label.isEmpty ? String(localized: "鬧鐘") : alarm.label
        let title = LocalizedStringResource(stringLiteral: label)
        let snoozeButton = AlarmButton(text: "稍後提醒", textColor: .white, systemImageName: "zzz")
        let alert = AlarmPresentation.Alert(
            title: title,
            secondaryButton: alarm.allowsSnooze ? snoozeButton : nil,
            secondaryButtonBehavior: alarm.allowsSnooze ? .countdown : nil
        )
        let presentation = AlarmPresentation(
            alert: alert,
            countdown: alarm.allowsSnooze ? AlarmPresentation.Countdown(title: title, pauseButton: nil) : nil
        )
        let attributes = AlarmAttributes<StrawAlarmMetadata>(
            presentation: presentation,
            metadata: StrawAlarmMetadata(label: label),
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
        if let file = alarm.soundFilename, !(alarm.importedSoundID != nil && AlarmSoundLibrary.url(for: file) == nil) {
            guard AlarmSoundLibrary.url(for: file) != nil else {
                throw AlarmEngineError.scheduleFailed(String(localized: "鈴聲資源遺失：\(file)", table: "Errors"))
            }
            sound = .named(file)
        } else { sound = .default }
        let schedule: Alarm.Schedule = alarm.oneTimeDate == nil ? .relative(relative) : .fixed(fireDate)
        typealias Configuration = AlarmManager.AlarmConfiguration<StrawAlarmMetadata>
        let stopIntent: RestoreSkippedAlarmIntent? = {
            guard let owner = alarm.restoreOwnerID, let token = alarm.skipToken else { return nil }
            return RestoreSkippedAlarmIntent(owner: owner, token: token)
        }()
        let configuration: Configuration
        if let seconds = alarm.snoozeSeconds {
            configuration = Configuration(
                countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: seconds),
                schedule: schedule, attributes: attributes,
                stopIntent: stopIntent, secondaryIntent: nil, sound: sound
            )
        } else {
            configuration = Configuration.alarm(schedule: schedule, attributes: attributes, stopIntent: stopIntent, sound: sound)
        }
        _ = try await AlarmManager.shared.schedule(id: alarm.id, configuration: configuration)
        return alarm.id.uuidString
    }

    func registeredSystemIDs() async throws -> Set<String>? {
        Set(try AlarmManager.shared.alarms.map { $0.id.uuidString })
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

    func canRefreshConfiguration(systemID: String) async throws -> Bool {
        guard let id = UUID(uuidString: systemID) else { return false }
        return try AlarmManager.shared.alarms.first(where: { $0.id == id })?.state == .scheduled
    }

    func isScheduled(systemID: String) async throws -> Bool {
        guard let id = UUID(uuidString: systemID) else {
            throw AlarmEngineError.unknownSystemID(systemID)
        }
        return try AlarmManager.shared.alarms.contains { $0.id == id }
    }
}
#endif
