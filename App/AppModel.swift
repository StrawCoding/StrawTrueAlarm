import Foundation
import Combine
import StrawTrueAlarmCore

/// Owns the alarm list and drives the scheduler. Only alarms stored here are ever modified.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var alarms: [AlarmSpec] = []
    @Published var message: String?

    let engineName: String
    private let scheduler: AlarmScheduler
    private let store: AlarmStore
    private var operationInProgress = false

    init(store: AlarmStore = AlarmStore(), engine: AlarmEngine? = nil) {
        self.store = store
        let chosen = engine ?? AppModel.makeEngine()
        self.scheduler = AlarmScheduler(engine: chosen)
        self.engineName = AppModel.engineLabel
    }

    /// Selects the system engine for this OS. Both options are system-backed; there is no mock in the app.
    nonisolated static func makeEngine() -> AlarmEngine {
        #if canImport(AlarmKit)
        if #available(iOS 26.1, *) {
            return AlarmKitEngine()
        }
        #endif
        return NotificationEngine()
    }

    nonisolated static var engineLabel: String {
        #if canImport(AlarmKit)
        if #available(iOS 26.1, *) {
            return "AlarmKit（系統鬧鐘）"
        }
        #endif
        return "本機通知（後備，不保證穿透靜音）"
    }

    func load() {
        do {
            alarms = try store.load()
        } catch {
            message = "讀取鬧鐘資料失敗：\(error.localizedDescription)"
        }
    }

    /// Applies an explicit enabled/disabled state, verifies by read-back, then persists.
    /// On failure the stored state is left unchanged, so the UI never shows an unverified change.
    func save(_ edited: AlarmSpec) async {
        guard !operationInProgress else {
            message = "鬧鐘正在同步，請再試一次。"
            return
        }
        operationInProgress = true
        defer { operationInProgress = false }
        do {
            let (updated, outcome) = try await scheduler.apply(edited)
            guard outcome.matchesDesired else {
                message = "讀回與預期不符，未儲存。請到系統鬧鐘確認。"
                return
            }
            upsert(updated)
            persist()
            message = updated.isEnabled ? "已排程" : "已停用"
        } catch {
            message = "排程失敗：\(error.localizedDescription)"
        }
    }

    /// Disables (cancelling owned system entries) before removing the local record.
    func delete(_ alarm: AlarmSpec) async {
        guard !operationInProgress else {
            message = "鬧鐘正在同步，請再試一次。"
            return
        }
        operationInProgress = true
        defer { operationInProgress = false }
        var off = alarm
        off.isEnabled = false
        do {
            let (_, outcome) = try await scheduler.apply(off)
            guard outcome.matchesDesired else {
                message = "無法確認系統鬧鐘已取消，未刪除。"
                return
            }
            alarms.removeAll { $0.id == alarm.id }
            persist()
        } catch {
            message = "刪除失敗：\(error.localizedDescription)"
        }
    }

    /// Migrates legacy alarms and repairs missing entries; preserves healthy native recurrence.
    func reconcile() async {
        guard !operationInProgress else { return }
        operationInProgress = true
        defer { operationInProgress = false }
        if message?.hasPrefix("重新排程失敗") == true { message = nil }
        var changed = false
        for alarm in alarms where alarm.isEnabled {
            do {
                let (updated, outcome) = try await scheduler.reconcile(alarm)
                if outcome.matchesDesired {
                    if updated != alarm {
                        upsert(updated)
                        changed = true
                    }
                } else {
                    message = "部分鬧鐘讀回不符，請檢查狀態頁。"
                }
            } catch {
                message = "重新排程失敗：\(error.localizedDescription)"
            }
        }
        if changed { persist() }
    }

    private func upsert(_ alarm: AlarmSpec) {
        if let index = alarms.firstIndex(where: { $0.id == alarm.id }) {
            alarms[index] = alarm
        } else {
            alarms.append(alarm)
        }
    }

    private func persist() {
        do {
            try store.save(alarms)
        } catch {
            message = "儲存失敗：\(error.localizedDescription)"
        }
    }
}
