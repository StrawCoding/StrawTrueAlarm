import SwiftUI
import StrawTrueAlarmCore

extension AlarmSpec {
    var displayName: String { label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "鬧鐘" : label }
    var soundTitle: String { importedSoundID == nil ? selectedTone.title : importedSoundName ?? "匯入鈴聲" }
    var timeText: String { String(format: "%02d:%02d", hour, minute) }
    var repeatText: String {
        if let oneTimeDate { return isEnabled || oneTimeDate > Date() ? "單次・" + oneTimeDate.formatted(.dateTime.month().day()) : "單次" }
        let weekdaysOnly: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
        if weekdays.isEmpty || weekdays.count == 7 { return "每天" }
        if weekdays == weekdaysOnly { return "平日" }
        if weekdays == [.saturday, .sunday] { return "週末" }
        return orderedDays.filter { weekdays.contains($0) }.map { $0.shortLabel }.joined(separator: "、")
    }
    var orderedDays: [Weekday] { [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday] }
    func duplicate() -> AlarmSpec {
        AlarmSpec(hour: hour, minute: minute, weekdays: weekdays, label: label, isEnabled: isEnabled, oneTimeDate: oneTimeDate, tone: tone, group: group, deleteAfterFire: deleteAfterFire, volumePercent: volumePercent, importedSoundID: importedSoundID, importedSoundName: importedSoundName, snoozeEnabled: snoozeEnabled)
    }
}
extension Weekday {
    var shortLabel: String { ["日", "一", "二", "三", "四", "五", "六"][rawValue - 1] }
}
enum AlarmTheme {
    static let accent = Color(red: 1, green: 0.60, blue: 0.25)
    static let panel = Color(uiColor: .secondarySystemGroupedBackground)
    static let background = Color(uiColor: .systemGroupedBackground)
}

extension AlarmTone {
    var title: String {
        switch self {
        case .system: return "系統預設"
        case .sunrise: return "晨光"
        case .digital: return "數位鬧鐘"
        case .bell: return "清脆鐘聲"
        case .pulse: return "節奏脈衝"
        }
    }
    var detail: String {
        switch self {
        case .system: return "由 iOS 決定"
        case .sunrise: return "柔和上行音階"
        case .digital: return "規律雙音提示"
        case .bell: return "明亮鐘聲"
        case .pulse: return "快速重複音"
        }
    }
}
