import SwiftUI

@main
struct StrawTrueAlarmApp: App {
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("alarmAppearance") private var appearance = "dark"
    @State private var loaded = false
    @State private var permissionDenied = false
    @Environment(\.openURL) private var openURL

    var body: some Scene {
        WindowGroup {
            TabView {
                AlarmListView().tabItem { Label("鬧鐘", systemImage: "alarm.fill") }
                StatusView().tabItem { Label("設定", systemImage: "gearshape") }
            }
            .tint(AlarmTheme.accent)
            .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
            .environmentObject(model)
            .task {
                guard !loaded else { return }
                model.load()
                permissionDenied = !(await AlarmPermission.request())
                loaded = true
                await model.reconcile()
                #if APPSTORE
                await Membership.shared.start()
                CloudSyncController.shared.start(model: model)
                await CloudSyncController.shared.sync(model: model)
                #endif
            }
            .alert("鬧鐘權限未開啟", isPresented: $permissionDenied) {
                Button("前往設定") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("稍後", role: .cancel) {}
            } message: {
                Text("沒有權限時鬧鐘不會響。請在系統設定允許。")
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active && loaded {
                    Task {
                        await model.reconcile()
                        #if APPSTORE
                        await CloudSyncController.shared.sync(model: model)
                        #endif
                    }
                }
            }
        }
    }
}
