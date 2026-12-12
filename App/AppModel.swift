import Foundation
import Combine
import StrawTrueAlarmCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var alarms: [AlarmSpec] = []
    @Published private(set) var verified: [UUID: Bool] = [:]
    @Published private(set) var isBusy = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var message: String?
    @Published private(set) var messageIsError = false
    let engineName: String
    private let scheduler: AlarmScheduler
    private let store: AlarmStore

    init(store: AlarmStore = AlarmStore(), engine: AlarmEngine? = nil) {
        self.store = store
        scheduler = AlarmScheduler(engine: engine ?? Self.makeEngine())
        engineName = Self.engineLabel
    }

    nonisolated static func makeEngine() -> AlarmEngine {
        #if canImport(AlarmKit)
        if #available(iOS 26.1, *) { return AlarmKitEngine() }
        #endif
        return NotificationEngine()
    }
    nonisolated static var engineLabel: String {
        #if canImport(AlarmKit)
        if #available(iOS 26.1, *) { return "AlarmKit（系統鬧鐘）" }
        #endif
        return "本機通知（後備）"
    }

    var isNative: Bool { engineName.hasPrefix("AlarmKit") }
    func report(_ text: String, error: Bool = false) {
        message = text
        messageIsError = error
    }
    func load() {
        do { alarms = try store.load() }
        catch { report("讀取資料失敗：\(error.localizedDescription)", error: true) }
    }

    @discardableResult
    func save(_ edited: AlarmSpec) async -> Bool {
        guard !isBusy else { report("正在同步，請再試一次。", error: true); return false }
        isBusy = true
        defer { isBusy = false }
        var desired = edited
        let prior = alarms.first { $0.id == edited.id }
        if let prior { desired.systemIDs = prior.systemIDs; desired.nativeRecurring = prior.nativeRecurring }
        do {
            let (updated, outcome) = try await scheduler.apply(desired)
            guard outcome.matchesDesired else {
                throw AlarmEngineError.scheduleFailed("系統回讀不符，請重新同步。")
            }
            upsert(updated)
            verified[updated.id] = outcome.scheduledAfterApply
            try store.save(alarms)
            report(updated.isEnabled ? "已確認系統排程" : "已停用")
            return true
        } catch {
            let reason = error.localizedDescription
            if let current = alarms.first(where: { $0.id == edited.id }) {
                verified[current.id] = try? await scheduler.isScheduled(current)
            }
            report("儲存失敗：\(reason)", error: true)
            return false
        }
    }

    func delete(_ alarm: AlarmSpec) async {
        guard !isBusy, let current = alarms.first(where: { $0.id == alarm.id }) else { return }
        isBusy = true
        defer { isBusy = false }
        var off = current
        off.isEnabled = false
        do {
            let (_, outcome) = try await scheduler.apply(off)
            guard outcome.matchesDesired else {
                throw AlarmEngineError.scheduleFailed("無法確認鬧鐘已取消。")
            }
            alarms.removeAll { $0.id == alarm.id }
            verified.removeValue(forKey: alarm.id)
            try store.save(alarms)
            report("已刪除鬧鐘")
        } catch {
            report("刪除失敗：\(error.localizedDescription)", error: true)
        }
    }

    func reconcile() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        var errors: [String] = []
        let snapshot = alarms
        for alarm in snapshot {
            do {
                if alarm.isEnabled {
                    let (updated, outcome) = try await scheduler.reconcile(alarm)
                    verified[alarm.id] = outcome.scheduledAfterApply
                    if outcome.matchesDesired { upsert(updated) }
                    else { errors.append("\(alarm.displayName)：系統回讀不符") }
                } else {
                    let exists = try await scheduler.isScheduled(alarm)
                    verified[alarm.id] = exists
                    if exists { errors.append("\(alarm.displayName)：停用但仍有排程") }
                }
            } catch {
                verified[alarm.id] = try? await scheduler.isScheduled(alarm)
                errors.append("\(alarm.displayName)：\(error.localizedDescription)")
            }
        }
        if alarms != snapshot {
            do { try store.save(alarms) }
            catch { errors.append("資料儲存失敗：\(error.localizedDescription)") }
        }
        lastSync = Date()
        if errors.isEmpty { report("已完成系統排程檢查") }
        else { report(errors.joined(separator: "\n"), error: true) }
    }

    func nextAlarm(after now: Date) -> (alarm: AlarmSpec, date: Date)? {
        alarms.compactMap { alarm -> (alarm: AlarmSpec, date: Date)? in
            guard verified[alarm.id] == true,
                  let date = NextFireCalculator.nextFire(for: alarm, after: now, calendar: .current)
            else { return nil }
            return (alarm, date)
        }.min { $0.date < $1.date }
    }
    private func upsert(_ alarm: AlarmSpec) {
        if let index = alarms.firstIndex(where: { $0.id == alarm.id }) { alarms[index] = alarm }
        else { alarms.append(alarm) }
    }
}
