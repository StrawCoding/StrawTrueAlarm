import Foundation

/// Calendar weekday. Raw values match `Calendar` (1 = Sunday).
public enum Weekday: Int, Codable, CaseIterable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday
}

/// An alarm owned by StrawTrueAlarm. The app's own store is the ownership proof:
/// only `systemIDs` recorded here may be cancelled or changed.
public struct AlarmSpec: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var hour: Int
    public var minute: Int
    /// Empty set means every day at hour:minute (the next matching time is computed each apply).
    public var weekdays: Set<Weekday>
    public var label: String
    public var isEnabled: Bool
    /// Identifiers returned by the engine when this alarm was scheduled.
    public var systemIDs: [String]
    /// Nil for legacy records; true only after native recurrence has been verified.
    public var nativeRecurring: Bool? = nil
    /// Absolute fire date for a one-time alarm. Nil preserves legacy repeating behavior.
    public var oneTimeDate: Date? = nil

    public init(
        id: UUID = UUID(),
        hour: Int,
        minute: Int,
        weekdays: Set<Weekday> = [],
        label: String = "",
        isEnabled: Bool = true,
        systemIDs: [String] = [],
        oneTimeDate: Date? = nil
    ) {
        self.id = id
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
        self.label = label
        self.isEnabled = isEnabled
        self.systemIDs = systemIDs
        self.oneTimeDate = oneTimeDate
    }

    public var isValidTime: Bool {
        (0...23).contains(hour) && (0...59).contains(minute)
    }
}
