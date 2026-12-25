import SwiftUI
import UserNotifications
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Ask for alarm permission at launch instead of at the first save.
enum AlarmPermission {
    /// Shows the system prompt when undecided. False means the user has denied it.
    static func request() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.1, *) {
            var state = AlarmManager.shared.authorizationState
            if state == .notDetermined {
                // A failed request is not a denial; the next save asks again.
                guard let answer = try? await AlarmManager.shared.requestAuthorization() else { return true }
                state = answer
            }
            return state != .denied
        }
        #endif
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .timeSensitive])
        }
        return await center.notificationSettings().authorizationStatus != .denied
    }
}
