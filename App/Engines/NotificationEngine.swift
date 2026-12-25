import Foundation
import UserNotifications
import StrawTrueAlarmCore

/// iOS 17–25 fallback. Ringing is approximated by a burst of time-sensitive notifications.
/// It does NOT guarantee breaking through Silent or Focus, and it cannot match a real alarm.
struct NotificationEngine: AlarmEngine {
    /// Number of notifications per alarm, spaced by `burstInterval`.
    static let burstCount = 8
    static let burstInterval: TimeInterval = 45

    let provenance: Provenance = .system

    private var center: UNUserNotificationCenter { .current() }

    func schedule(alarm: AlarmSpec, fireDate: Date) async throws -> String {
        try await ensureAuthorized()
        let label = alarm.label
        let sound: UNNotificationSound
        if let file = alarm.soundFilename, !(alarm.importedSoundID != nil && AlarmSoundLibrary.url(for: file) == nil) {
            guard AlarmSoundLibrary.url(for: file) != nil else {
                throw AlarmEngineError.scheduleFailed(String(localized: "鈴聲資源遺失：\(file)", table: "Errors"))
            }
            sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: file))
        } else { sound = .default }

        let systemID = "sta-\(alarm.id.uuidString)-\(Int(fireDate.timeIntervalSince1970))"
        var added: [String] = []
        do {
            for index in 0..<Self.burstCount {
                let date = fireDate.addingTimeInterval(Double(index) * Self.burstInterval)
                let identifier = "\(systemID)-\(index)"

                let content = UNMutableNotificationContent()
                content.title = label.isEmpty ? String(localized: "鬧鐘") : label
                content.body = "StrawTrueAlarm"
                content.sound = sound
                content.interruptionLevel = .timeSensitive

                let parts = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute, .second], from: date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
                added.append(identifier)
            }
        } catch {
            // Roll back partial bursts so no orphan notifications remain.
            center.removePendingNotificationRequests(withIdentifiers: added)
            throw AlarmEngineError.scheduleFailed(error.localizedDescription)
        }
        return systemID
    }

    func cancel(systemID: String) async throws {
        let identifiers = (0..<Self.burstCount).map { "\(systemID)-\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func isScheduled(systemID: String) async throws -> Bool {
        let pending = await center.pendingNotificationRequests()
        return pending.contains { $0.identifier.hasPrefix(systemID + "-") }
    }

    private func ensureAuthorized() async throws {
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .timeSensitive])
            status = await center.notificationSettings().authorizationStatus
        }
        guard status == .authorized || status == .provisional else {
            throw AlarmEngineError.permissionDenied
        }
    }
}
