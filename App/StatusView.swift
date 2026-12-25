import SwiftUI
import StrawTrueAlarmCore

struct StatusView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @AppStorage("alarmAppearance") private var appearance = "dark"

    var body: some View {
        NavigationStack {
            List {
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
                #if APPSTORE
                Section("會員") {
                    NavigationLink {
                        MembershipView()
                    } label: { Label("會員與 iCloud 同步", systemImage: "icloud") }
                }
                #else
                Section("支持開發") {
                    NavigationLink {
                        SupportView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(AlarmTheme.accent)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("支持 StrawTrueAlarm")
                                Text("完全自願・所有功能免費")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                #endif
                BackupSection()
                Section("關於") {
                    LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? String(localized: "未知"))
                    Link("GitHub 原始碼", destination: URL(string: "https://github.com/StrawCoding/StrawTrueAlarm")!)
                }
            }
            .navigationTitle("設定")
        }
    }
}
