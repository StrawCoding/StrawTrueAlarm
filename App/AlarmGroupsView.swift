import SwiftUI
import StrawTrueAlarmCore

struct AlarmGroupsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var newName = ""
    @State private var creating = false
    @State private var pending: String?
    @State private var editor: AlarmSpec?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("依分類集中管理鬧鐘。批量操作逐筆交由系統驗證，失敗項目會列出原因。").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(model.groups, id: \.self) { group in groupSection(group) }
                groupSection(nil)
                if let message = model.message {
                    Section("操作結果") {
                        Label(message, systemImage: model.messageIsError ? "exclamationmark.triangle" : "checkmark.circle")
                            .font(.footnote).foregroundStyle(model.messageIsError ? Color.orange : Color.secondary)
                    }
                }
            }
            .navigationTitle("鬧鐘群組")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { newName = ""; creating = true } label: { Image(systemName: "plus.circle.fill") }
                        .disabled(model.isBusy).accessibilityLabel("新增群組")
                }
            }
            .sheet(item: $editor) { alarm in AlarmEditView(alarm: alarm, isNew: false) }
            .alert("新增群組", isPresented: $creating) {
                TextField("例如：上課、起床", text: $newName)
                Button("取消", role: .cancel) {}
                Button("建立") { model.createGroup(newName) }
            }
            .alert("移除群組？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
                Button("取消", role: .cancel) { pending = nil }
                Button("移除", role: .destructive) {
                    if let group = pending { model.removeGroup(group) }
                    pending = nil
                }
            } message: { Text("不會刪除或關閉鬧鐘，只會將其移至未分類。") }
        }
    }
    private func groupSection(_ group: String?) -> some View {
        let alarms = model.alarms.filter { $0.group == group }.sorted { $0.timeText < $1.timeText }
        let active = alarms.filter { $0.isEnabled }.count
        let confirmed = alarms.filter { $0.isEnabled && model.verified[$0.id] == true }.count
        return Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(group ?? "未分類").font(.headline)
                    Text("\(active)/\(alarms.count) 啟用 · \(confirmed) 已確認").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let group {
                    Menu {
                        Button(role: .destructive) { pending = group } label: { Label("移除群組", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }.disabled(model.isBusy)
                }
            }
            HStack {
                Button { Task { await model.setGroup(group, enabled: true) } } label: {
                    Label("全部開啟", systemImage: "checkmark.circle")
                }.buttonStyle(.borderedProminent).disabled(model.isBusy || active == alarms.count)
                Button { Task { await model.setGroup(group, enabled: false) } } label: {
                    Label("全部關閉", systemImage: "power")
                }.buttonStyle(.bordered).disabled(model.isBusy || active == 0)
            }.frame(maxWidth: .infinity)
            if alarms.isEmpty { Text("在鬧鐘編輯頁選擇此群組，即可加入。").font(.caption).foregroundStyle(.secondary) }
            ForEach(alarms) { alarm in
                Button { editor = alarm } label: {
                    HStack {
                        Text(alarm.timeText).monospacedDigit().font(.title3)
                        Text(alarm.displayName).font(.subheadline)
                        Spacer()
                        Text(alarm.isEnabled ? (model.verified[alarm.id] == true ? "已確認" : "待確認") : "停用")
                            .font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption)
                    }.foregroundStyle(.primary)
                }.buttonStyle(.plain)
            }
        }
    }
}
