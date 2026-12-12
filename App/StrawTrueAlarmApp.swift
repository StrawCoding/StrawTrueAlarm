import SwiftUI

@main
struct StrawTrueAlarmApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView {
                AlarmListView()
                    .tabItem { Label("鬧鐘", systemImage: "alarm") }
                StatusView()
                    .tabItem { Label("狀態", systemImage: "info.circle") }
            }
            .environmentObject(model)
            .task {
                model.load()
                await model.reconcile()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await model.reconcile() }
                }
            }
        }
    }
}
