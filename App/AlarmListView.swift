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
                    if model.messageIsError, let message = model.message {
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
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            HStack(spacing: 12) {
                Image(systemName: "alarm").font(.title2).foregroundStyle(AlarmTheme.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("下一個鬧鐘").font(.caption).foregroundStyle(.secondary)
                    if let next = model.nextAlarm(after: timeline.date) {
                        Text(next.date.formatted(.dateTime.weekday().month().day()))
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("沒有排程").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let next = model.nextAlarm(after: timeline.date) {
                    Text(next.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                        .font(.system(size: 32, weight: .light, design: .rounded)).monospacedDigit()
                }
            }.padding(14)
                .background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 18))
        }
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
                    if alarm.isEnabled && model.verified[alarm.id] == false {
                        Text("排程失敗").font(.caption).foregroundStyle(.orange)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            VStack(spacing: 10) {
                Toggle("啟用 \(alarm.displayName)", isOn: Binding(get: { alarm.isEnabled }, set: { enabled in
                    var edited = alarm
                    edited.isEnabled = enabled
                    if enabled, let date = edited.oneTimeDate, date <= Date(), edited.deleteAfterFire == true {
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
    private func add(_ alarm: AlarmSpec) { editor = Editor(alarm: alarm, isNew: true) }
}
