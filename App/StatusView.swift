import SwiftUI

struct StatusView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Section("引擎") {
                    LabeledContent("目前引擎", value: model.engineName)
                    LabeledContent("結果來源", value: "系統（不是模擬）")
                }

                Section("鬧鐘") {
                    LabeledContent("已設定", value: "\(model.alarms.count)")
                    LabeledContent("已啟用", value: "\(model.alarms.filter { $0.isEnabled }.count)")
                }

                Section("已知限制") {
                    Text("免費 Apple ID 側載約每 7 天需重新簽署；過期後 App 無法開啟，已排程鬧鐘是否仍會響尚未驗證。")
                    Text("iOS 17–25 使用通知後備，不保證穿透靜音與專注模式。")
                    Text("實機響鈴、鎖屏停止與貪睡行為尚未在 iPhone 上驗證（M0）。")
                }
            }
            .navigationTitle("狀態")
        }
    }
}
