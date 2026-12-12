import SwiftUI
import StrawTrueAlarmCore

struct AlarmEditView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private let isNew: Bool
    @State private var draft: AlarmSpec
    @State private var time: Date

    init(alarm: AlarmSpec, isNew: Bool) {
        self.isNew = isNew
        _draft = State(initialValue: alarm)
        _time = State(initialValue: Calendar.current.date(
            bySettingHour: alarm.hour, minute: alarm.minute, second: 0, of: Date()) ?? Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("時間", selection: $time, displayedComponents: .hourAndMinute)

                Section("重複（不選＝每天）") {
                    ForEach(Weekday.allCases, id: \.self) { weekday in
                        Toggle(Calendar.current.shortWeekdaySymbols[weekday.rawValue - 1], isOn: binding(for: weekday))
                    }
                }

                Section("名稱") {
                    TextField("鬧鐘名稱", text: $draft.label)
                }

                Section {
                    Toggle("啟用", isOn: $draft.isEnabled)
                }
            }
            .navigationTitle(isNew ? "新增鬧鐘" : "編輯鬧鐘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { save() }
                }
            }
        }
    }

    private func binding(for weekday: Weekday) -> Binding<Bool> {
        Binding(
            get: { draft.weekdays.contains(weekday) },
            set: { isOn in
                if isOn {
                    draft.weekdays.insert(weekday)
                } else {
                    draft.weekdays.remove(weekday)
                }
            }
        )
    }

    private func save() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        draft.hour = parts.hour ?? draft.hour
        draft.minute = parts.minute ?? draft.minute
        let toSave = draft
        Task {
            await model.save(toSave)
            dismiss()
        }
    }
}
