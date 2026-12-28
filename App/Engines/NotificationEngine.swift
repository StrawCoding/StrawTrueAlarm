import Foundation
import UserNotifications
import StrawTrueAlarmCore

/// iOS 17–25 fallback. Ringing is approximated by a burst of notifications.
/// It does NOT guarantee breaking through Silent or Focus, and it cannot match a real alarm.
/// Weekly alarms use repeating triggers, so they keep ringing without the app being opened.
struct NotificationEngine: AlarmEngine {
    static let category = "sta.alarm"
    static let stopAction = "sta.alarm.stop"
    static let systemIDKey = "systemID"

    let provenance: Provenance = .system

    private var center: UNUserNotificationCenter { .current() }

    func schedule(alarm: AlarmSpec, fireDate: Date) async throws -> String {
        try await ensureAuthorized()
        let label = alarm.label
        let sound = try AlarmSoundLibrary.scheduleFile(for: alarm)
            .map { UNNotificationSound(named: UNNotificationSoundName(rawValue: $0)) } ?? .default

        let systemID = "sta-\(alarm.id.uuidString)-\(Int(fireDate.timeIntervalSince1970))"
        let repeats = alarm.oneTimeDate == nil
        let days = repeats ? NotificationPlan.days(for: alarm.weekdays).count : 1
        let burst = NotificationPlan.burst(days: days, otherPending: await center.pendingNotificationRequests().count)
        guard burst > 0 else {
            throw AlarmEngineError.scheduleFailed(String(localized: "通知數量已達 iOS 上限，請停用部分鬧鐘。", table: "Errors"))
        }

        var requests: [(String, UNCalendarNotificationTrigger)] = []
        if repeats {
            let now = Date()
            for slot in NotificationPlan.slots(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.weekdays, burst: burst) {
                let trigger = UNCalendarNotificationTrigger(dateMatching: slot.components, repeats: true)
                // Rescheduling while this alarm is ringing must not replay the rest of the burst.
                if slot.index > 0, let next = trigger.nextTriggerDate(),
                   next.addingTimeInterval(-Double(slot.index) * NotificationPlan.burstInterval) <= now { continue }
                let day = slot.components.weekday.map { "-w\($0)" } ?? ""
                requests.append(("\(systemID)-\(slot.index)\(day)", trigger))
            }
        } else {
            for index in 0..<burst {
                let date = fireDate.addingTimeInterval(Double(index) * NotificationPlan.burstInterval)
                let parts = Calendar.autoupdatingCurrent.dateComponents(
                    [.year, .month, .day, .hour, .minute, .second], from: date)
                requests.append(("\(systemID)-\(index)", UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }

        var added: [String] = []
        do {
            for (identifier, trigger) in requests {
                let content = UNMutableNotificationContent()
                content.title = label.isEmpty ? String(localized: "鬧鐘") : label
                content.body = "StrawTrueAlarm"
                content.sound = sound
                content.interruptionLevel = .timeSensitive
                content.categoryIdentifier = Self.category
                content.userInfo = [Self.systemIDKey: systemID]
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
                added.append(identifier)
            }
            let pending = Set(await center.pendingNotificationRequests().map(\.identifier))
            guard added.allSatisfy(pending.contains) else {
                throw AlarmEngineError.scheduleFailed(String(localized: "通知數量已達 iOS 上限，請停用部分鬧鐘。", table: "Errors"))
            }
        } catch {
            // Roll back partial bursts so no orphan notifications remain.
            center.removePendingNotificationRequests(withIdentifiers: added)
            throw AlarmEngineError.scheduleFailed(error.localizedDescription)
        }
        return systemID
    }

    private func identifiers(of systemID: String) async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(systemID + "-") }
    }

    func registeredSystemIDs() async throws -> Set<String>? {
        Set(await center.pendingNotificationRequests().compactMap { NotificationPlan.parse($0.identifier)?.systemID })
    }

    func cancel(systemID: String) async throws {
        center.removePendingNotificationRequests(withIdentifiers: await identifiers(of: systemID))
    }

    func isScheduled(systemID: String) async throws -> Bool {
        !(await identifiers(of: systemID)).isEmpty
    }

    /// Stop the current ringing: drop its remaining follow-ups. The first trigger of a weekly
    /// alarm stays, and the next foreground sync restores the follow-ups for later days.
    func silence(systemID: String) async {
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(systemID + "-") }
        let remove = pending.filter { request in
            guard request.trigger?.repeats == true else { return true }
            return (NotificationPlan.parse(request.identifier)?.index ?? 0) > 0
        }
        center.removePendingNotificationRequests(withIdentifiers: remove.map(\.identifier))
        let delivered = await center.deliveredNotifications().map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter { $0.hasPrefix(systemID + "-") })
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

/// Shows alarms while the app is open and handles the Stop button.
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationResponder()

    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let stop = UNNotificationAction(identifier: NotificationEngine.stopAction,
                                        title: String(localized: "停止"), options: [])
        center.setNotificationCategories([UNNotificationCategory(
            identifier: NotificationEngine.category, actions: [stop], intentIdentifiers: [])])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let systemID = response.notification.request.content.userInfo[NotificationEngine.systemIDKey] as? String
        else { return }
        await NotificationEngine().silence(systemID: systemID)
    }
}
