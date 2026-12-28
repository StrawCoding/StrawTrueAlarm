import SwiftUI
import UIKit
import StrawTrueAlarmCore

extension AlarmSpec {
    var displayName: String { label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(localized: "鬧鐘") : label }
    var soundTitle: String {
        guard let id = importedSoundID else { return selectedTone.title }
        let name = importedSoundName ?? String(localized: "匯入鈴聲")
        return AlarmSoundLibrary.exists(id) ? name : String(localized: "\(name)（此裝置沒有，改用系統預設）")
    }
    /// Follows the system 12/24-hour setting, like every other time in the app.
    var timeText: String {
        let date = Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: hour, minute: minute)) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
    var minuteOfDay: Int { hour * 60 + minute }
    var repeatText: String {
        if let oneTimeDate { return isEnabled || oneTimeDate > Date() ? String(localized: "單次・") + oneTimeDate.formatted(.dateTime.month().day()) : String(localized: "單次") }
        if weekdays.isEmpty || weekdays.count == 7 { return String(localized: "每天") }
        if weekdays == .workdays { return String(localized: "平日") }
        if weekdays == .weekend { return String(localized: "週末") }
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
    /// Darker in light mode so small orange text and icons stay readable on white.
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.60, blue: 0.25, alpha: 1)
            : UIColor(red: 0.72, green: 0.34, blue: 0.02, alpha: 1)
    })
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
        case .piano: return String(localized: "tone_piano")
        case .chime: return String(localized: "tone_chime")
        case .marimba: return String(localized: "tone_marimba")
        case .breeze: return String(localized: "tone_breeze")
        case .orbit: return String(localized: "tone_orbit")
        case .sonar: return String(localized: "tone_sonar")
        case .arcade: return String(localized: "tone_arcade")
        case .metro: return String(localized: "tone_metro")
        case .retro: return String(localized: "tone_retro")
        case .twinbell: return String(localized: "tone_twinbell")
        case .urgent: return String(localized: "tone_urgent")
        case .beacon: return String(localized: "tone_beacon")
        }
    }
    var detail: String {
        switch self {
        case .system: return String(localized: "由 iOS 決定")
        case .sunrise: return String(localized: "柔和上行音階")
        case .digital: return String(localized: "規律雙音提示")
        case .bell: return String(localized: "明亮鐘聲")
        case .pulse: return String(localized: "快速重複音")
        case .piano: return String(localized: "tone_piano_detail")
        case .chime: return String(localized: "tone_chime_detail")
        case .marimba: return String(localized: "tone_marimba_detail")
        case .breeze: return String(localized: "tone_breeze_detail")
        case .orbit: return String(localized: "tone_orbit_detail")
        case .sonar: return String(localized: "tone_sonar_detail")
        case .arcade: return String(localized: "tone_arcade_detail")
        case .metro: return String(localized: "tone_metro_detail")
        case .retro: return String(localized: "tone_retro_detail")
        case .twinbell: return String(localized: "tone_twinbell_detail")
        case .urgent: return String(localized: "tone_urgent_detail")
        case .beacon: return String(localized: "tone_beacon_detail")
        }
    }
}

/// Presentation-only grouping; stored tone raw values remain unchanged.
enum AlarmToneCategory: String, CaseIterable {
    case system, gentle, electronic, classic, alert

    var title: String {
        String(localized: LocalizedStringResource(stringLiteral: "tone_category_" + rawValue))
    }

    var tones: [AlarmTone] {
        switch self {
        case .system: return [.system]
        case .gentle: return [.sunrise, .piano, .chime, .marimba, .breeze]
        case .electronic: return [.digital, .pulse, .orbit, .sonar, .arcade]
        case .classic: return [.bell, .retro, .twinbell, .metro]
        case .alert: return [.urgent, .beacon]
        }
    }
}
