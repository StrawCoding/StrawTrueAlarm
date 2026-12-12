import SwiftUI
import StrawTrueAlarmCore

struct AlarmListView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingNew = false
    @State private var editing: AlarmSpec?

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.alarms) { alarm in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(timeText(alarm))
                                .font(.largeTitle.monospacedDigit())
                            Text(subtitle(alarm))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("啟用", isOn: enabledBinding(alarm))
                            .labelsHidden()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = alarm }
                }
                .onDelete { offsets in
                    let targets = offsets.map { model.alarms[$0] }
                    Task {
                        for target in targets {
                            await model.delete(target)
                        }
                    }
                }
            }
            .overlay {
                if model.alarms.isEmpty {
                    ContentUnavailableView("尚無鬧鐘", systemImage: "alarm", description: Text("點右上角新增"))
                }
            }
            .navigationTitle("鬧鐘")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingNew = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("新增鬧鐘")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let message = model.message {
                    Text(message)
                        .font(.footnote)
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(Color(.secondarySystemBackground))
                }
            }
            .sheet(isPresented: $showingNew) {
                AlarmEditView(alarm: AlarmSpec(hour: 7, minute: 0), isNew: true)
            }
            .sheet(item: $editing) { alarm in
                AlarmEditView(alarm: alarm, isNew: false)
            }
        }
    }

    /// Explicit state: the new value is written, never a blind flip of the stored value.
    private func enabledBinding(_ alarm: AlarmSpec) -> Binding<Bool> {
        Binding(
            get: { alarm.isEnabled },
            set: { newValue in
                var next = alarm
                next.isEnabled = newValue
                Task { await model.save(next) }
            }
        )
    }

    private func timeText(_ alarm: AlarmSpec) -> String {
        String(format: "%02d:%02d", alarm.hour, alarm.minute)
    }

    private func subtitle(_ alarm: AlarmSpec) -> String {
        let days = alarm.weekdays.isEmpty
            ? "每天"
            : Weekday.allCases
                .filter { alarm.weekdays.contains($0) }
                .map { Calendar.current.shortWeekdaySymbols[$0.rawValue - 1] }
                .joined(separator: " ")
        return alarm.label.isEmpty ? days : "\(days)・\(alarm.label)"
    }
}
