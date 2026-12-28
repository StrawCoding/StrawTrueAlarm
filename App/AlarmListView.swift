import SwiftUI
import StrawTrueAlarmCore

struct AlarmListView: View {
    var body: some View { NavigationStack { AlarmCollectionView(group: nil) } }
}

struct AlarmCollectionView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let group: String?
    @State private var editor: Editor?
    @State private var pendingDelete: AlarmSpec?
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var selecting = false
    @State private var selected = Set<UUID>()
    @State private var moving = false
    @State private var rename = false
    @State private var newName = ""
    @State private var removing = false
    @State private var createEmpty = false
    @State private var shutdown: Shutdown?
    @ScaledMetric(relativeTo: .largeTitle) private var cardTimeSize: CGFloat = 38
    @ScaledMetric(relativeTo: .title) private var heroTimeSize: CGFloat = 32
    struct Shutdown: Identifiable {
        let id = UUID()
        let ids: Set<UUID>
        let canSkip: Bool
        let includesOneTime: Bool
    }
    @AppStorage("alarmSort") private var sort = "time"
    enum Filter: String, CaseIterable { case all = "全部", enabled = "啟用", disabled = "停用" }
    struct Editor: Identifiable {
        let id = UUID()
        let alarm: AlarmSpec
        let isNew: Bool
    }

    private var matching: [AlarmSpec] {
        model.alarms.filter { alarm in
            (group == nil || alarm.group == group)
            && (filter == .all || (filter == .enabled) == alarm.isEnabled)
            && (search.isEmpty || "\(alarm.displayName) \(alarm.timeText) \(alarm.repeatText) \(alarm.group ?? "") \(alarm.soundTitle)".localizedCaseInsensitiveContains(search))
        }.sorted { a, b in
            if sort == "enabled", a.isEnabled != b.isEnabled { return a.isEnabled }
            if a.minuteOfDay == b.minuteOfDay { return a.id.uuidString < b.id.uuidString }
            return a.minuteOfDay < b.minuteOfDay
        }
    }
    private var visible: [AlarmSpec] {
        group == nil && !selecting ? matching.filter { $0.group == nil } : matching
    }
    private var folders: [String] {
        guard group == nil, !selecting else { return [] }
        return model.groups.filter { name in
            (search.isEmpty && filter == .all) || matching.contains { $0.group == name }
            || (filter == .all && name.localizedCaseInsensitiveContains(search))
        }
    }
    private var groupAlarms: [AlarmSpec] { model.alarms.filter { $0.group == group } }

    var body: some View {
        managedAlerts
    }

    private var navigationContent: some View {
        scrollContent
        .background(AlarmTheme.background)
        .sensoryFeedback(.selection, trigger: selected)
        .navigationTitle(group ?? String(localized: "鬧鐘"))
        .searchable(text: $search, prompt: "搜尋鬧鐘或群組")
        .refreshable { await model.reconcile() }
        .toolbar { collectionToolbar }
        .safeAreaInset(edge: .bottom) { selectionBar }
        .safeAreaInset(edge: .top) { errorBanner }
        .onChange(of: filter) { _, _ in selected.formIntersection(visible.map(\.id)) }
        .onChange(of: search) { _, _ in selected.formIntersection(visible.map(\.id)) }
    }

    private var shutdownContent: some View {
        navigationContent
        .confirmationDialog("關閉鬧鐘", isPresented: Binding(get: { shutdown != nil }, set: { if !$0 { shutdown = nil } }), titleVisibility: .visible, presenting: shutdown) { request in
            if request.canSkip {
                Button("略過下一次，之後自動恢復") { Task { await model.skipNextAlarms(request.ids) } }
            }
            Button("永久關閉", role: .destructive) { Task { await model.setAlarms(request.ids, enabled: false) } }
            Button("取消", role: .cancel) {}
        } message: { request in
            Text(LocalizedStringKey(!request.canSkip ? "關閉後不會再響，直到重新開啟。"
                : request.includesOneTime ? "略過僅處理重複鬧鐘，單次鬧鐘維持原設定。" : "下一次不響，之後恢復原排程。系統會預先註冊備援鬧鐘。"))
        }
    }

    private var managedAlerts: some View {
        shutdownContent
        .sheet(item: $editor) { item in AlarmEditView(alarm: item.alarm, isNew: item.isNew) }
        .sheet(isPresented: $moving, onDismiss: { if !selecting { selected.removeAll() } }) {
            GroupMoveSheet(ids: selected) {
                moving = false; selecting = false; selected.removeAll()
            }
        }
        .alert("部分鬧鐘未略過，仍會響鈴", isPresented: Binding(get: { model.skipFailure != nil }, set: { if !$0 { model.skipFailure = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(model.skipFailure ?? "") }
        .alert("新增群組", isPresented: $createEmpty) {
            TextField("群組名稱", text: $newName)
            Button("取消", role: .cancel) {}
            Button("建立") { _ = model.moveAlarms([], to: newName, create: true) }
        }
        .alert("重新命名群組", isPresented: $rename) {
            TextField("群組名稱", text: $newName)
            Button("取消", role: .cancel) {}
            Button("儲存") { if let group, model.renameGroup(group, to: newName) { dismiss() } }
        }
        .alert("移除群組？", isPresented: $removing) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { if let group { model.removeGroup(group); if !model.groups.contains(group) { dismiss() } } }
        } message: { Text("鬧鐘會移回首頁，不會刪除或停用。") }
        .alert("刪除鬧鐘？", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("刪除", role: .destructive) {
                if let alarm = pendingDelete { Task { await model.delete(alarm) } }
                pendingDelete = nil
            }
        }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if group == nil && !selecting { hero }
                if let group, !selecting { groupControls(group) }
                Picker("篩選", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }.pickerStyle(.segmented)
                folderSection
                selectionHeader
                alarmSection
            }.padding(16)
        }
    }

    @ViewBuilder
    private var errorBanner: some View {
        if model.messageIsError, let message = model.message {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(message).frame(maxWidth: .infinity, alignment: .leading).lineLimit(6)
                    Button { model.dismissMessage() } label: { Image(systemName: "xmark").frame(width: 44, height: 28) }
                        .accessibilityLabel("關閉訊息")
                }
                if model.loadFailed {
                    Button("另存損壞檔案並重新開始") { model.startOverAfterLoadFailure() }.buttonStyle(.bordered)
                }
            }
            .font(.footnote).foregroundStyle(AlarmTheme.accent)
            .padding(12).background(AlarmTheme.panel)
        }
    }

    @ViewBuilder
    private var folderSection: some View {
        if !folders.isEmpty {
            Text("群組").font(.headline)
            LazyVStack(spacing: 10) {
                ForEach(folders, id: \.self) { folder in folderCard(folder) }
            }
        }
    }

    @ViewBuilder
    private var selectionHeader: some View {
        if selecting {
            HStack {
                Text("已選取 \(selected.count) 筆").font(.subheadline.weight(.medium))
                Spacer()
                Button("全選顯示項目") { selected.formUnion(visible.map(\.id)) }
                    .font(.subheadline)
            }
        } else if group == nil && !visible.isEmpty {
            Text("鬧鐘").font(.headline)
        }
    }

    @ViewBuilder
    private var alarmSection: some View {
        if visible.isEmpty && folders.isEmpty {
            ContentUnavailableView("沒有鬧鐘", systemImage: "alarm", description: Text("點右上角＋新增鬧鐘，或調整篩選。"))
        } else {
            LazyVStack(spacing: 10) {
                ForEach(visible) { alarm in alarmCard(alarm) }
            }
        }
    }

    @ToolbarContentBuilder
    private var collectionToolbar: some ToolbarContent {
            ToolbarItem(placement: .topBarLeading) {
                if selecting {
                    Button("完成") { selecting = false; selected.removeAll() }
                } else if group == nil {
                    Menu {
                        Button { selecting = true } label: { Label("選取鬧鐘", systemImage: "checkmark.circle") }
                        Button { newName = ""; createEmpty = true } label: { Label("新增群組", systemImage: "folder.badge.plus") }
                        Picker("排序", selection: $sort) {
                            Text("依時間").tag("time")
                            Text("啟用優先").tag("enabled")
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !selecting {
                    Menu {
                        Button { add(AlarmSpec(hour: 7, minute: 0, group: group)) } label: { Label("新增鬧鐘", systemImage: "plus") }
                        Button { selecting = true } label: { Label("選取鬧鐘", systemImage: "checkmark.circle") }
                        if group == nil {
                            Button { newName = ""; createEmpty = true } label: { Label("新增群組", systemImage: "folder.badge.plus") }
                        } else {
                            Button { newName = group ?? ""; rename = true } label: { Label("重新命名", systemImage: "pencil") }
                            Button(role: .destructive) { removing = true } label: { Label("移除群組", systemImage: "folder.badge.minus") }
                        }
                    } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .accessibilityLabel("新增及管理")
                }
            }
        }

    @ViewBuilder
    private var selectionBar: some View {
            if selecting {
                HStack {
                    Button { moving = true } label: { Label("移至群組", systemImage: "folder") }.buttonStyle(.borderedProminent)
                    Spacer()
                    Button("開啟") { Task { await model.setAlarms(selected, enabled: true) } }.buttonStyle(.bordered)
                    Button("關閉") { requestShutdown(selected) }.buttonStyle(.bordered)
                }.disabled(selected.isEmpty || model.isBusy).padding(12).background(AlarmTheme.panel)
            }
        }

    private var hero: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            HStack(spacing: 12) {
                Image(systemName: "alarm").font(.title2).foregroundStyle(AlarmTheme.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("下一個鬧鐘").font(.caption).foregroundStyle(.secondary)
                    if let next = model.nextAlarm(after: timeline.date) {
                        Text(next.date.formatted(.dateTime.weekday().month().day())).font(.subheadline).foregroundStyle(.secondary)
                    } else { Text("沒有排程").font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                if let next = model.nextAlarm(after: timeline.date) {
                    Text(next.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: heroTimeSize, weight: .light, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
            }.padding(14).background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private func folderCard(_ name: String) -> some View {
        let items = model.alarms.filter { $0.group == name }
        let active = items.filter(\.isEnabled).count
        return HStack(spacing: 12) {
            NavigationLink {
                AlarmGroupsView(name: name)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill").font(.title).foregroundStyle(AlarmTheme.accent)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(name).font(.headline)
                        Text("\(items.count) 個鬧鐘 · \(active) 個啟用").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button("全部開啟", systemImage: "checkmark.circle") { Task { await model.setGroup(name, enabled: true) } }
                Button("全部關閉", systemImage: "power") { requestShutdown(Set(items.map(\.id))) }
            } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44) }.disabled(model.isBusy).accessibilityLabel("群組操作")
        }.padding(14).background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private func groupControls(_ name: String) -> some View {
        let active = groupAlarms.filter(\.isEnabled).count
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(groupAlarms.count) 個鬧鐘 · \(active) 個啟用").font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button("全部開啟", systemImage: "checkmark.circle") { Task { await model.setGroup(name, enabled: true) } }.buttonStyle(.borderedProminent).disabled(active == groupAlarms.count || model.isBusy)
                Button("全部關閉", systemImage: "power") { requestShutdown(Set(groupAlarms.map(\.id))) }.buttonStyle(.bordered).disabled(active == 0 || model.isBusy)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private func alarmCard(_ alarm: AlarmSpec) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                if selecting {
                    Image(systemName: selected.contains(alarm.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(selected.contains(alarm.id) ? AlarmTheme.accent : .secondary)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(alarm.timeText).font(.system(size: cardTimeSize, weight: .light, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(alarm.displayName + " · " + alarm.repeatText).font(.subheadline).lineLimit(2)
                    Text([selecting && group == nil ? alarm.group : nil, alarm.soundTitle].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    if let skipped = alarm.skippedOccurrence, alarm.skipToken != nil {
                        Text("略過 \(skipped.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if alarm.isEnabled && model.verified[alarm.id] == false { Text("排程失敗").font(.caption).foregroundStyle(.orange) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            // Mutually exclusive gestures: releasing a long press must never open the editor
            // or toggle the selection a second time. The switch and menu remain independent.
            .gesture(
                LongPressGesture(minimumDuration: 0.45, maximumDistance: 12)
                    .exclusively(before: TapGesture())
                    .onEnded { result in
                        switch result {
                        case .first: beginSelection(alarm)
                        case .second: activate(alarm)
                        }
                    }
            )
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(selecting && selected.contains(alarm.id) ? .isSelected : [])
            .accessibilityAction { activate(alarm) }
            .accessibilityAction(named: Text("選取鬧鐘")) { beginSelection(alarm) }
            if !selecting {
                Toggle("啟用 \(alarm.displayName)", isOn: Binding(get: { alarm.isEnabled }, set: { enabled in
                    if !enabled && alarm.oneTimeDate == nil { requestShutdown([alarm.id]); return }
                    var edited = alarm; edited.isEnabled = enabled
                    if enabled, let date = edited.oneTimeDate, date <= Date(), edited.deleteAfterFire == true { editor = Editor(alarm: edited, isNew: false) }
                    else { Task { await model.save(edited) } }
                })).labelsHidden().disabled(model.isBusy)
                Menu {
                    if let token = alarm.skipToken {
                        Button("取消略過", systemImage: "arrow.uturn.backward") {
                            Task { await model.restoreSkippedAlarm(alarm.id, token: token, cancelException: true) }
                        }
                    }
                    Button("編輯", systemImage: "pencil") { editor = Editor(alarm: alarm, isNew: false) }
                    Button("複製", systemImage: "plus.square.on.square") { add(alarm.duplicate()) }
                    Button("移至群組", systemImage: "folder") { selected = [alarm.id]; moving = true }
                    Button("刪除", systemImage: "trash", role: .destructive) { pendingDelete = alarm }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                .accessibilityLabel("更多操作")
            }
        }.padding(14).background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 20))
    }
    private func requestShutdown(_ ids: Set<UUID>) {
        let active = model.alarms.filter { ids.contains($0.id) && $0.isEnabled }
        let recurring = active.filter { $0.oneTimeDate == nil }
        if recurring.isEmpty {
            Task { await model.setAlarms(ids, enabled: false) }
        } else {
            shutdown = Shutdown(ids: ids, canSkip: model.isNative && recurring.contains { $0.skipToken == nil }, includesOneTime: active.contains { $0.oneTimeDate != nil })
        }
    }
    private func beginSelection(_ alarm: AlarmSpec) {
        guard !model.isBusy else { return }
        if !selecting { selected.removeAll() }
        selected.insert(alarm.id)
        selecting = true
    }
    private func activate(_ alarm: AlarmSpec) {
        if selecting {
            if selected.contains(alarm.id) { selected.remove(alarm.id) }
            else { selected.insert(alarm.id) }
        } else {
            editor = Editor(alarm: alarm, isNew: false)
        }
    }
    private func add(_ alarm: AlarmSpec) { editor = Editor(alarm: alarm, isNew: true) }
}

struct GroupMoveSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let ids: Set<UUID>
    let onSuccess: () -> Void
    @State private var name = ""
    var body: some View {
        NavigationStack {
            List {
                Section("建立新群組") {
                    TextField("群組名稱", text: $name)
                    Button("建立並加入 \(ids.count) 筆鬧鐘", systemImage: "folder.badge.plus") { move(name, create: true) }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section("移至既有群組") {
                    ForEach(model.groups, id: \.self) { group in
                        Button { move(group) } label: { Label(group, systemImage: "folder") }
                    }
                    Button("移回首頁（未分類）", systemImage: "tray") { move(nil) }
                }
                if model.messageIsError, let message = model.message { Section { Text(message).foregroundStyle(.orange) } }
            }.navigationTitle("移至群組").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
    private func move(_ group: String?, create: Bool = false) {
        if model.moveAlarms(ids, to: group, create: create) { onSuccess() }
    }
}
