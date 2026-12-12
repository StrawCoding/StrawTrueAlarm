import SwiftUI
import StrawTrueAlarmCore

struct StatusView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @AppStorage("alarmAppearance") private var appearance = "dark"

    var body: some View {
        NavigationStack {
            List {
                Section("系統排程診斷") {
                    LabeledContent("引擎", value: model.engineName)
                    LabeledContent("本機啟用", value: "\(model.alarms.filter { $0.isEnabled }.count)")
                    LabeledContent("系統已確認", value: "\(model.alarms.filter { $0.isEnabled && model.verified[$0.id] == true }.count)")
                    LabeledContent("最後同步", value: model.lastSync?.formatted(date: .abbreviated, time: .shortened) ?? "尚未同步")
                    Button {
                        Task { await model.reconcile() }
                    } label: {
                        HStack {
                            Label("立即重新檢查", systemImage: "arrow.clockwise")
                            Spacer()
                            if model.isBusy { ProgressView() }
                        }
                    }.disabled(model.isBusy)
                    if let message = model.message {
                        Text(message).font(.footnote).foregroundStyle(model.messageIsError ? Color.orange : Color.secondary)
                    }
                }
                Section("逐筆回讀") {
                    if model.alarms.isEmpty { Text("尚無鬧鐘").foregroundStyle(.secondary) }
                    ForEach(model.alarms) { alarm in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(alarm.timeText + " · " + alarm.displayName)
                                Text(alarm.repeatText).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let present = model.verified[alarm.id] {
                                Text(present ? "存在" : "不存在")
                                    .foregroundStyle(present == alarm.isEnabled ? Color.green : Color.orange)
                            } else { Text("未知").foregroundStyle(.secondary) }
                        }.font(.subheadline)
                    }
                }
                Section("外觀與權限") {
                    Picker("外觀", selection: $appearance) {
                        Text("深色").tag("dark")
                        Text("淺色").tag("light")
                        Text("跟隨系統").tag("system")
                    }
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: { Label("開啟 App 系統設定", systemImage: "gear") }
                }
                Section("使用限制") {
                    Text("系統回讀代表排程存在，不代表已通過實際響鈴測試。")
                    Text("免費側載約每 7 天需要續簽；過期、重新開機及 LiveContainer 下的行為未完整驗證。")
                    if !model.isNative { Text("通知後備不保證穿透靜音／專注模式，重複排程可能需要重新開啟 App。") }
                    Text("關鍵起床鬧鐘請先保留 iOS 時鐘作備援。")
                }.font(.footnote)
                Section("關於") {
                    LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "未知")
                    Link("GitHub 原始碼", destination: URL(string: "https://github.com/StrawCoding/StrawTrueAlarm")!)
                }
            }
            .navigationTitle("設定與診斷")
        }
    }
}
