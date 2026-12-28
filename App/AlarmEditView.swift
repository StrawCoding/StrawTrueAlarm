import SwiftUI
import StrawTrueAlarmCore

struct AlarmEditView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    private let isNew: Bool
    @State private var draft: AlarmSpec
    @State private var time: Date
    @State private var recurrence: Recurrence
    @State private var selected: Set<Weekday>
    @State private var error: String?
    @State private var saving = false
    @State private var confirmDisable = false
    @State private var pickedDate = false

    enum Recurrence: String, CaseIterable { case once = "單次", daily = "每天", weekdays = "平日", weekend = "週末", custom = "自訂" }

    init(alarm: AlarmSpec, isNew: Bool) {
        self.isNew = isNew
        _draft = State(initialValue: alarm)
        var editable = alarm
        if !alarm.isEnabled { editable.rearmExpiredOneTime(after: Date(), calendar: .current) }
        let date = editable.oneTimeDate ?? Calendar.current.date(bySettingHour: alarm.hour, minute: alarm.minute, second: 0, of: Date()) ?? Date()
        _time = State(initialValue: date)
        _selected = State(initialValue: alarm.weekdays.isEmpty ? Set(Weekday.allCases) : alarm.weekdays)
        let mode: Recurrence = alarm.oneTimeDate != nil ? .once : alarm.weekdays.isEmpty || alarm.weekdays.count == 7 ? .daily : alarm.weekdays == .workdays ? .weekdays : alarm.weekdays == .weekend ? .weekend : .custom
        _recurrence = State(initialValue: mode)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let token = liveSkipToken {
                    Section {
                        Text("此鬧鐘正在略過下一次。只能改名稱與群組；要改時間或鈴聲請先取消略過。").font(.footnote)
                        Button("取消略過", systemImage: "arrow.uturn.backward") {
                            saving = true
                            Task {
                                await model.restoreSkippedAlarm(draft.id, token: token, cancelException: true)
                                if liveSkipToken == nil { draft.skipToken = nil; draft.skippedOccurrence = nil }
                                else { error = model.message }
                                saving = false
                            }
                        }.disabled(saving || model.isBusy)
                    }
                }
                Section {
                    DatePicker("響鈴時間", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden()
                        .frame(maxWidth: .infinity)
                    if recurrence == .once {
                        DatePicker("日期", selection: Binding(get: { time }, set: { time = $0; pickedDate = true }), in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                        Toggle("完成後自動刪除", isOn: Binding(get: { draft.deleteAfterFire == true }, set: { draft.deleteAfterFire = $0 }))
                        Text(LocalizedStringKey(draft.deleteAfterFire == true ? "響鈴時間已過且排程結束後，於下次同步移除。" : "完成後保留並停用；再次開啟時使用原時間，日期自動調整為今天或明天。"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("重複方式") {
                    Picker("週期", selection: $recurrence) {
                        ForEach(Recurrence.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }.pickerStyle(.segmented)
                    if recurrence == .custom {
                        HStack(spacing: 5) {
                            ForEach(draft.orderedDays, id: \.self) { day in
                                Button {
                                    if selected.contains(day) { selected.remove(day) } else { selected.insert(day) }
                                } label: {
                                    Text(day.shortLabel).font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                        .foregroundStyle(selected.contains(day) ? Color.black : Color.primary)
                                        .background(selected.contains(day) ? AlarmTheme.accent : Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                                }.buttonStyle(.plain).accessibilityLabel("星期\(day.shortLabel)")
                                    .accessibilityAddTraits(selected.contains(day) ? .isSelected : [])
                            }
                        }
                        if selected.isEmpty { Text("至少選擇一天").foregroundStyle(.orange).font(.caption) }
                    }
                }
                Section("鬧鐘設定") {
                    TextField("名稱（選填）", text: $draft.label)
                    Toggle("啟用鬧鐘", isOn: $draft.isEnabled)
                    if model.isNative {
                        Toggle("稍後提醒", isOn: Binding(get: { draft.allowsSnooze }, set: { draft.snoozeEnabled = $0 }))
                        if draft.allowsSnooze { LabeledContent("延後時間", value: String(localized: "5 分鐘")) }
                    } else {
                        LabeledContent("稍後提醒", value: String(localized: "此 iOS 版本不支援"))
                    }
                }
                Section("鈴聲與分類") {
                    NavigationLink {
                        TonePickerView(alarm: $draft)
                    } label: {
                        LabeledContent("鬧鐘鈴聲", value: draft.soundTitle)
                    }
                    if let volume = draft.effectiveVolume {
                        LabeledContent("音量", value: String(localized: "\(volume)%（相對）"))
                    } else {
                        LabeledContent("音量", value: String(localized: "iOS 預設"))
                    }
                    Picker("群組", selection: $draft.group) {
                        Text("未分類").tag(String?.none)
                        ForEach(model.groups, id: \.self) { name in Text(name).tag(Optional(name)) }
                    }
                }
                Section("排程預覽") {
                    if draft.isEnabled, let next = nextDate {
                        LabeledContent("下次響鈴", value: next.formatted(date: .abbreviated, time: .shortened))
                    } else {
                        Text(LocalizedStringKey(draft.isEnabled ? "請選擇有效的未來時間" : "儲存後不會響鈴")).foregroundStyle(.secondary)
                    }
                }
                if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) } }
            }
            .navigationTitle(LocalizedStringKey(isNew ? "新增鬧鐘" : "編輯鬧鐘"))
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("關閉鬧鐘", isPresented: $confirmDisable, titleVisibility: .visible) {
                if model.isNative && draft.skipToken == nil {
                    Button("略過下一次，之後自動恢復") {
                        saving = true
                        Task {
                            // Keep name, tone and group edits, then skip.
                            var edited = prepared
                            edited.isEnabled = true
                            if !(await model.save(edited)) { error = model.message; saving = false; return }
                            if await model.skipNextAlarms([draft.id]) { draft.isEnabled = true; dismiss() }
                            else { error = model.message ?? String(localized: "無法確認後續排程。") }
                            saving = false
                        }
                    }
                }
                Button("永久關閉", role: .destructive) { save(prepared) }
                Button("取消", role: .cancel) {}
            } message: { Text(LocalizedStringKey(model.isNative && draft.skipToken == nil
                ? "下一次不響，之後恢復原排程。系統會預先註冊備援鬧鐘。" : "關閉後不會再響，直到重新開啟。")) }
            .interactiveDismissDisabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() }
                    else { Button("儲存") { requestSave() }.bold().disabled(!valid || model.isBusy) }
                }
            }
        }
    }
    private var prepared: AlarmSpec {
        var alarm = draft
        let parts = Calendar.current.dateComponents([.hour,.minute], from: time)
        alarm.hour = parts.hour ?? 0
        alarm.minute = parts.minute ?? 0
        alarm.oneTimeDate = recurrence == .once ? oneTimeInstant : nil
        if recurrence != .once { alarm.deleteAfterFire = nil }
        switch recurrence {
        case .once, .daily: alarm.weekdays = []
        case .weekdays: alarm.weekdays = .workdays
        case .weekend: alarm.weekdays = .weekend
        case .custom: alarm.weekdays = selected
        }
        return alarm
    }
    /// Unless a date was chosen, a time already past today means tomorrow.
    private var oneTimeInstant: Date? {
        guard let start = Calendar.current.dateInterval(of: .minute, for: time)?.start else { return nil }
        guard !pickedDate, start <= Date() else { return start }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: start)
        return Calendar.current.nextDate(after: Date(), matching: parts, matchingPolicy: .nextTime)
    }
    private var liveSkipToken: UUID? { model.alarms.first { $0.id == draft.id }?.skipToken }
    private var nextDate: Date? { NextFireCalculator.nextFire(for: prepared, after: Date(), calendar: .current) }
    private var valid: Bool { (recurrence != .custom || !selected.isEmpty) && (!draft.isEnabled || nextDate != nil) }
    private func requestSave() {
        if !isNew, !draft.isEnabled, recurrence != .once,
           let original = model.alarms.first(where: { $0.id == draft.id }),
           original.isEnabled, original.oneTimeDate == nil,
           original.hour == prepared.hour, original.minute == prepared.minute, original.weekdays == prepared.weekdays {
            confirmDisable = true
        } else { save(prepared) }
    }
    private func save(_ value: AlarmSpec) {
        saving = true
        error = nil
        Task {
            if await model.save(value) { dismiss() }
            else { error = model.message ?? String(localized: "儲存失敗，請再試一次。") }
            saving = false
        }
    }
}
