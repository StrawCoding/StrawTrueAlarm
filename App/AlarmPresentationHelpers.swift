import SwiftUI
import StrawTrueAlarmCore

extension AlarmSpec {
    var displayName: String { label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(localized: "鬧鐘") : label }
    var soundTitle: String { importedSoundID == nil ? selectedTone.title : importedSoundName ?? String(localized: "匯入鈴聲") }
    var timeText: String { String(format: "%02d:%02d", hour, minute) }
    var repeatText: String {
        if let oneTimeDate { return isEnabled || oneTimeDate > Date() ? String(localized: "單次・") + oneTimeDate.formatted(.dateTime.month().day()) : String(localized: "單次") }
        let weekdaysOnly: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
        if weekdays.isEmpty || weekdays.count == 7 { return String(localized: "每天") }
        if weekdays == weekdaysOnly { return String(localized: "平日") }
        if weekdays == [.saturday, .sunday] { return String(localized: "週末") }
        return orderedDays.filter { weekdays.contains($0) }.map { $0.shortLabel }.joined(separator: "、")
    }
    var orderedDays: [Weekday] { [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday] }
    func duplicate() -> AlarmSpec {
        AlarmSpec(hour: hour, minute: minute, weekdays: weekdays, label: label, isEnabled: isEnabled, oneTimeDate: oneTimeDate, tone: tone, group: group, deleteAfterFire: deleteAfterFire, volumePercent: volumePercent, importedSoundID: importedSoundID, importedSoundName: importedSoundName, snoozeEnabled: snoozeEnabled)
    }
}
extension Weekday {
    var shortLabel: String { [String(localized: "日"), String(localized: "一"), String(localized: "二"), String(localized: "三"), String(localized: "四"), String(localized: "五"), String(localized: "六")][rawValue - 1] }
}
enum AlarmTheme {
    static let accent = Color(red: 1, green: 0.60, blue: 0.25)
    static let panel = Color(uiColor: .secondarySystemGroupedBackground)
    static let background = Color(uiColor: .systemGroupedBackground)
}

extension AlarmTone {
    var title: String {
        switch self {
        case .system: return String(localized: "系統預設")
        case .sunrise: return String(localized: "晨光")
        case .digital: return String(localized: "數位鬧鐘")
        case .bell: return String(localized: "清脆鐘聲")
        case .pulse: return String(localized: "節奏脈衝")
        }
    }
    var detail: String {
        switch self {
        case .system: return String(localized: "由 iOS 決定")
        case .sunrise: return String(localized: "柔和上行音階")
        case .digital: return String(localized: "規律雙音提示")
        case .bell: return String(localized: "明亮鐘聲")
        case .pulse: return String(localized: "快速重複音")
        }
    }
}
