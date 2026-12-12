import Foundation

/// Pure function: computes the next fire date strictly after `date`.
/// No timers, no background work. Returns nil when disabled or the time is invalid.
public enum NextFireCalculator {
    public static func nextFire(for alarm: AlarmSpec, after date: Date, calendar: Calendar) -> Date? {
        guard alarm.isEnabled, alarm.isValidTime else { return nil }
        if let fixed = alarm.oneTimeDate { return fixed > date ? fixed : nil }

        let date = max(date, alarm.skipToken != nil ? alarm.skippedOccurrence ?? date : date)

        func components(weekday: Weekday?) -> DateComponents {
            var c = DateComponents()
            c.hour = alarm.hour
            c.minute = alarm.minute
            c.second = 0
            c.weekday = weekday?.rawValue
            return c
        }

        if alarm.weekdays.isEmpty {
            return calendar.nextDate(
                after: date,
                matching: components(weekday: nil),
                matchingPolicy: .nextTime
            )
        }

        return alarm.weekdays
            .compactMap { weekday in
                calendar.nextDate(
                    after: date,
                    matching: components(weekday: weekday),
                    matchingPolicy: .nextTime
                )
            }
            .min()
    }
}
