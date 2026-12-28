import Foundation

/// Pure planning for the local-notification fallback (iOS 17–25).
/// iOS keeps at most 64 pending requests per app, shared by every alarm.
public enum NotificationPlan {
    public static let systemLimit = 64
    public static let burstInterval: TimeInterval = 45
    public static let maxBurst = 8

    /// Notifications per ringing, given how many weekday triggers each one needs and how many
    /// requests other alarms already use. Zero means this alarm does not fit.
    public static func burst(days: Int, otherPending: Int) -> Int {
        let free = systemLimit - otherPending
        guard days > 0, free >= days else { return 0 }
        let preferred = free > 32 ? 8 : free > 16 ? 4 : 2
        return min(maxBurst, max(1, preferred / days), free / days)
    }

    /// Weekday triggers needed: one when the alarm rings every day.
    public static func days(for weekdays: Set<Weekday>) -> [Weekday?] {
        weekdays.isEmpty || weekdays.count == 7 ? [nil] : weekdays.sorted { $0.rawValue < $1.rawValue }
    }

    public struct Slot: Equatable {
        public let index: Int
        public let components: DateComponents
    }

    /// Repeating trigger components, carrying into the next minute, hour and weekday.
    public static func slots(hour: Int, minute: Int, weekdays: Set<Weekday>, burst: Int) -> [Slot] {
        days(for: weekdays).flatMap { day in
            (0..<burst).map { index -> Slot in
                let total = hour * 3600 + minute * 60 + index * Int(burstInterval)
                var parts = DateComponents()
                parts.hour = (total / 3600) % 24
                parts.minute = (total % 3600) / 60
                parts.second = total % 60
                if let day { parts.weekday = (day.rawValue - 1 + total / 86_400) % 7 + 1 }
                return Slot(index: index, components: parts)
            }
        }
    }

    /// `sta-<uuid>-<epoch>-<index>[-w<day>]` -> (`sta-<uuid>-<epoch>`, index).
    public static func parse(_ identifier: String) -> (systemID: String, index: Int)? {
        let parts = identifier.split(separator: "-").map(String.init)
        guard parts.count >= 8, parts[0] == "sta", let index = Int(parts[7]) else { return nil }
        return (parts[0..<7].joined(separator: "-"), index)
    }
}
