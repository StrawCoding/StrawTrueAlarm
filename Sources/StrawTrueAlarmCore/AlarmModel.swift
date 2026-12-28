import Foundation

/// Calendar weekday. Raw values match `Calendar` (1 = Sunday).
public enum Weekday: Int, Codable, CaseIterable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday
}

/// Built-in tones use bundled, original PCM audio. Nil in legacy data means system default.
public enum AlarmTone: String, Codable, CaseIterable, Sendable {
    case system, sunrise, digital, bell, pulse
    case piano, chime, marimba, breeze, orbit, sonar, arcade, metro, retro, twinbell, urgent, beacon
    public var filename: String? { self == .system ? nil : "sta-\(rawValue).wav" }
    /// A tone added by a newer version must not make the whole alarm unreadable.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AlarmTone(rawValue: raw) ?? .system
    }
}

public extension Set where Element == Weekday {
    static var workdays: Set<Weekday> { [.monday, .tuesday, .wednesday, .thursday, .friday] }
    static var weekend: Set<Weekday> { [.saturday, .sunday] }
}

/// Decodes a saved alarm list one record at a time so one bad record does not lose the rest.
public enum AlarmArchive {
    private struct Failable: Decodable {
        let value: AlarmSpec?
        init(from decoder: Decoder) throws { value = try? AlarmSpec(from: decoder) }
    }
    public static func decode(_ data: Data) throws -> (alarms: [AlarmSpec], dropped: Int) {
        let records = try JSONDecoder().decode([Failable].self, from: data)
        let alarms = records.compactMap(\.value)
        return (alarms, records.count - alarms.count)
    }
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
    /// Missing in older records means enabled by default.
    public var snoozeEnabled: Bool? = nil
    public var allowsSnooze: Bool { snoozeEnabled ?? true }
    public var snoozeSeconds: TimeInterval? { allowsSnooze ? 300 : nil }
    /// Only populated after the native configuration has been registered.
    public var registeredSnooze: Bool? = nil
    /// Original occurrence to omit; nil means ordinary recurrence.
    public var skippedOccurrence: Date? = nil
    /// Fixed system bridge, retained until ordinary recurrence can safely resume.
    public var skipBridgeDate: Date? = nil
    /// Token identifies the current exception; stale stop intents cannot restore a newer exception.
    public var skipToken: UUID? = nil
    /// Date of the last pre-registered backup for the omitted weekday.
    public var skipCoverageUntil: Date? = nil
    /// Only set on temporary engine requests, not on ordinary logical alarms.
    public var restoreOwnerID: UUID? = nil

    public func systemRequest(id: UUID = UUID(), weekdays: Set<Weekday>, fixed: Date? = nil) -> AlarmSpec {
        AlarmSpec(id: id, hour: hour, minute: minute, weekdays: weekdays, label: label,
                  oneTimeDate: fixed, tone: tone, group: group, volumePercent: volumePercent,
                  importedSoundID: importedSoundID, importedSoundName: importedSoundName,
                  snoozeEnabled: snoozeEnabled)
    }
    /// Absolute fire date for a one-time alarm. Nil preserves legacy repeating behavior.
    public var oneTimeDate: Date? = nil
    public var tone: AlarmTone? = nil
    public var group: String? = nil
    public var importedSoundID: UUID? = nil
    public var importedSoundName: String? = nil
    public var selectedTone: AlarmTone { tone ?? .system }
    /// Nil/false retains the one-time alarm after its scheduled occurrence expires.
    public var deleteAfterFire: Bool? = nil
    /// Relative PCM gain, nil means unchanged iOS volume. Only supported for bundled tones.
    public var volumePercent: Int? = nil
    public var effectiveVolume: Int? {
        guard (importedSoundID != nil || selectedTone != .system), let volumePercent else { return nil }
        return min(100, max(10, (volumePercent / 10) * 10))
    }
    public var soundFilename: String? {
        if let id = importedSoundID {
            return "sta-import-\(id.uuidString)-\(effectiveVolume ?? 100).caf"
        }
        guard let gain = effectiveVolume, gain != 100 else { return selectedTone.filename }
        return "sta-\(selectedTone.rawValue)-\(gain).wav"
    }

    /// Rearm an expired, retained single occurrence at the same local clock time.
    public mutating func rearmExpiredOneTime(after now: Date, calendar: Calendar) {
        guard let date = oneTimeDate, date <= now, deleteAfterFire != true, isValidTime else { return }
        oneTimeDate = calendar.nextDate(after: now,
            matching: DateComponents(hour: hour, minute: minute, second: 0),
            matchingPolicy: .nextTime)
    }

    public init(
        id: UUID = UUID(),
        hour: Int,
        minute: Int,
        weekdays: Set<Weekday> = [],
        label: String = "",
        isEnabled: Bool = true,
        systemIDs: [String] = [],
        oneTimeDate: Date? = nil,
        tone: AlarmTone? = nil,
        group: String? = nil,
        deleteAfterFire: Bool? = nil,
        volumePercent: Int? = nil,
        importedSoundID: UUID? = nil,
        importedSoundName: String? = nil,
        snoozeEnabled: Bool? = nil
    ) {
        self.id = id
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
        self.label = label
        self.isEnabled = isEnabled
        self.systemIDs = systemIDs
        self.oneTimeDate = oneTimeDate
        self.tone = tone
        self.group = group
        self.deleteAfterFire = deleteAfterFire
        self.volumePercent = volumePercent
        self.importedSoundID = importedSoundID
        self.importedSoundName = importedSoundName
        self.snoozeEnabled = snoozeEnabled
    }

    public var isValidTime: Bool {
        (0...23).contains(hour) && (0...59).contains(minute)
    }
}
