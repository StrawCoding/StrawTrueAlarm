import SwiftUI
import StrawTrueAlarmCore

struct AlarmListView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editor: Editor?
    @State private var pendingDelete: AlarmSpec?
    @State private var search = ""
    @State private var filter = Filter.all
    @AppStorage("alarmSort") private var sort = "time"
    enum Filter: String, CaseIterable { case all = "全部", enabled = "啟用", disabled = "停用" }
    struct Editor: Identifiable {
        let id = UUID()
        let alarm: AlarmSpec
        let isNew: Bool
    }

    private var visible: [AlarmSpec] {
        model.alarms.filter { alarm in
            (filter == .all || (filter == .enabled) == alarm.isEnabled)
            && (search.isEmpty || "\(alarm.displayName) \(alarm.timeText) \(alarm.repeatText) \(alarm.group ?? "") \(alarm.selectedTone.title)".localizedCaseInsensitiveContains(search))
        }.sorted { a, b in
            if sort == "enabled", a.isEnabled != b.isEnabled { return a.isEnabled }
            if a.timeText == b.timeText { return a.id.uuidString < b.id.uuidString }
            return a.timeText < b.timeText
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    hero
                    quickActions
                    HStack {
                        Text("我的鬧鐘").font(.title2.bold())
                        Spacer()
                        Text("\(model.alarms.filter { $0.isEnabled }.count) / \(model.alarms.count) 啟用")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Picker("篩選", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    if visible.isEmpty {
                        ContentUnavailableView(search.isEmpty ? "沒有符合的鬧鐘" : "找不到鬧鐘", systemImage: "alarm", description: Text("使用右上角的＋新增，或調整篩選。"))
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(visible) { alarm in alarmCard(alarm) }
                        }
                    }
                    if let message = model.message {
                        Label(message, systemImage: model.messageIsError ? "exclamationmark.triangle.fill" : "checkmark.circle")
                            .font(.footnote).foregroundStyle(model.messageIsError ? Color.orange : Color.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(16)
            }
            .background(AlarmTheme.background)
            .navigationTitle("StrawAlarm")
            .searchable(text: $search, prompt: "搜尋名稱或時間")
            .refreshable { await model.reconcile() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("排序", selection: $sort) {
                            Text("依時間").tag("time")
                            Text("啟用優先").tag("enabled")
                        }
                        Button { Task { await model.reconcile() } } label: { Label("同步排程", systemImage: "arrow.clockwise") }
                    } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("管理鬧鐘")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { add(AlarmSpec(hour: 7, minute: 0)) } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                        .accessibilityLabel("新增鬧鐘")
                }
            }
            .sheet(item: $editor) { item in AlarmEditView(alarm: item.alarm, isNew: item.isNew) }
            .alert("刪除鬧鐘？", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
                Button("取消", role: .cancel) { pendingDelete = nil }
                Button("刪除", role: .destructive) {
                    if let alarm = pendingDelete { Task { await model.delete(alarm) } }
                    pendingDelete = nil
                }
            } message: { Text("將取消這筆 App 自己建立的系統排程。") }
        }
    }

    private var hero: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("下一次響鈴", systemImage: "alarm.fill").font(.subheadline.weight(.semibold))
                    Spacer()
                    if model.isBusy { ProgressView().tint(.white) }
                    else { Image(systemName: "waveform.path").foregroundStyle(.orange) }
                }.foregroundStyle(.white.opacity(0.8))
                if let next = model.nextAlarm(after: timeline.date) {
                    Text(next.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                        .font(.system(size: 54, weight: .light, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text(next.alarm.displayName + " · " + next.date.formatted(.dateTime.weekday().month().day()))
                        .font(.subheadline)
                    let seconds = max(0, Int(next.date.timeIntervalSince(timeline.date)))
                    Text(String(format: "距離響鈴 %02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60))
                        .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
                } else {
                    Text("尚無已確認的鬧鐘").font(.title2.bold())
                    Text("新增鬧鐘或重新同步，確認系統排程。").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                }
                Label(model.isNative ? "系統 AlarmKit" : "通知後備模式", systemImage: "shield")
                    .font(.caption.weight(.medium)).foregroundStyle(.orange)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(LinearGradient(colors: [Color(red: 0.19, green: 0.20, blue: 0.26), Color(red: 0.08, green: 0.09, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26))
        }
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("快速新增").font(.headline)
            HStack(spacing: 8) {
                quick("平日起床", icon: "sunrise") {
                    add(AlarmSpec(hour: 7, minute: 0, weekdays: [.monday,.tuesday,.wednesday,.thursday,.friday], label: "起床"))
                }
                quick("週末", icon: "moon.stars") {
                    add(AlarmSpec(hour: 9, minute: 0, weekdays: [.saturday,.sunday], label: "週末"))
                }
                quick("2 分鐘測試", icon: "timer") {
                    let date = Calendar.current.date(byAdding: .minute, value: 2, to: Date()) ?? Date().addingTimeInterval(120)
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                    add(AlarmSpec(hour: parts.hour ?? 0, minute: parts.minute ?? 0, label: "響鈴測試", oneTimeDate: date))
                }
            }
        }
    }
    private func quick(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title2).foregroundStyle(AlarmTheme.accent)
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain)
    }

    private func alarmCard(_ alarm: AlarmSpec) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                editor = Editor(alarm: alarm, isNew: false)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(alarm.timeText).font(.system(size: 38, weight: .light, design: .rounded)).monospacedDigit()
                    Text(alarm.displayName + " · " + alarm.repeatText).font(.subheadline).lineLimit(2)
                    Text([alarm.group, alarm.selectedTone.title].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        Image(systemName: statusIcon(alarm))
                        Text(statusText(alarm))
                    }.font(.caption2.weight(.medium)).foregroundStyle(statusColor(alarm))
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            VStack(spacing: 10) {
                Toggle("啟用 \(alarm.displayName)", isOn: Binding(get: { alarm.isEnabled }, set: { enabled in
                    var edited = alarm
                    edited.isEnabled = enabled
                    if enabled, let date = edited.oneTimeDate, date <= Date() {
                        editor = Editor(alarm: edited, isNew: false)
                    } else { Task { await model.save(edited) } }
                })).labelsHidden().disabled(model.isBusy)
                Menu {
                    Button { editor = Editor(alarm: alarm, isNew: false) } label: { Label("編輯", systemImage: "pencil") }
                    Button { add(alarm.duplicate()) } label: { Label("複製", systemImage: "plus.square.on.square") }
                    Button(role: .destructive) { pendingDelete = alarm } label: { Label("刪除", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 30) }
                    .accessibilityLabel("鬧鐘選單")
            }
        }.padding(16).background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 20))
    }
    private func statusText(_ alarm: AlarmSpec) -> String {
        if !alarm.isEnabled { return model.verified[alarm.id] == true ? "停用但仍有排程" : "已停用" }
        switch model.verified[alarm.id] {
        case true?: return "系統已確認"
        case false?: return "未找到系統排程"
        case nil: return "待確認"
        }
    }
    private func statusIcon(_ alarm: AlarmSpec) -> String {
        if !alarm.isEnabled { return model.verified[alarm.id] == true ? "exclamationmark.triangle" : "minus.circle" }
        return model.verified[alarm.id] == true ? "checkmark.shield" : "exclamationmark.circle"
    }
    private func statusColor(_ alarm: AlarmSpec) -> Color {
        if !alarm.isEnabled { return model.verified[alarm.id] == true ? .orange : .secondary }
        return model.verified[alarm.id] == true ? .green : .orange
    }
    private func add(_ alarm: AlarmSpec) { editor = Editor(alarm: alarm, isNew: true) }
}
