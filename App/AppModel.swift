import Foundation
import Combine
import StrawTrueAlarmCore

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    private var hasLoaded = false
    @Published private(set) var alarms: [AlarmSpec] = []
    @Published private(set) var groups: [String] = []
    private let groupKey = "sta.alarm.groups.v1"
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
        guard !hasLoaded else { return }
        do {
            alarms = try store.load()
            hasLoaded = true
            groups = Array(Set((UserDefaults.standard.stringArray(forKey: groupKey) ?? []) + alarms.compactMap(\.group))).sorted()
        }
        catch { report("讀取資料失敗：\(error.localizedDescription)", error: true) }
    }

    @discardableResult
    func save(_ edited: AlarmSpec) async -> Bool {
        guard !isBusy else { report("正在同步，請再試一次。", error: true); return false }
        isBusy = true
        defer { isBusy = false }
        return await performSave(edited)
    }

    private func performSave(_ edited: AlarmSpec) async -> Bool {
        var desired = edited
        let prior = alarms.first { $0.id == edited.id }
        if let prior {
            if prior.skipToken != nil && edited.isEnabled {
                report("此鬧鐘正在略過，請先取消略過再編輯。", error: true)
                return false
            }
            desired.systemIDs = prior.systemIDs; desired.nativeRecurring = prior.nativeRecurring
            // Changes to the actual recurrence invalidate any previous skip exception.
            if desired.hour != prior.hour || desired.minute != prior.minute || desired.weekdays != prior.weekdays || desired.oneTimeDate != prior.oneTimeDate {
                desired.skippedOccurrence = nil; desired.skipBridgeDate = nil
            }
            if !prior.isEnabled && desired.isEnabled && desired.oneTimeDate == prior.oneTimeDate {
                desired.rearmExpiredOneTime(after: Date(), calendar: .current)
            }
        }
        do {
            if let prior, prior.soundFilename != desired.soundFilename, let file = desired.soundFilename,
               AlarmSoundLibrary.url(for: file) == nil {
                throw AlarmEngineError.scheduleFailed("找不到所選鈴聲，請重新選擇。")
            }
            let (updated, outcome) = try await scheduler.apply(desired)
            guard outcome.matchesDesired else {
                throw AlarmEngineError.scheduleFailed("系統回讀不符，請重新同步。")
            }
            upsert(updated)
            verified[updated.id] = outcome.scheduledAfterApply
            try store.save(alarms)
            if let group = updated.group, !groups.contains(group) { groups.append(group); persistGroups() }
            report(updated.isEnabled ? "已啟用" : "已停用")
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

    func createGroup(_ name: String) {
        guard !isBusy else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 40, !groups.contains(where: { $0.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) else {
            report("群組名稱不可空白、重複或超過 40 字。", error: true); return
        }
        groups.append(trimmed)
        persistGroups()
        report("已新增群組")
    }
    /// Group changes are metadata only: never cancel or recreate a running alarm.
    @discardableResult
    func moveAlarms(_ ids: Set<UUID>, to destination: String?, create: Bool = false) -> Bool {
        guard !isBusy else { return false }
        let name = destination?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name {
            guard !name.isEmpty, name.count <= 40,
                  create ? !groups.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) : groups.contains(name)
            else { report("群組名稱無效或已存在。", error: true); return false }
        }
        let next = alarms.map { alarm -> AlarmSpec in
            guard ids.contains(alarm.id) else { return alarm }
            var copy = alarm; copy.group = name; return copy
        }
        do {
            try store.save(next)
            alarms = next
            if create, let name { groups.append(name); persistGroups() }
            report("已更新群組")
            return true
        } catch { report("群組更新失敗：\(error.localizedDescription)", error: true); return false }
    }

    @discardableResult
    func renameGroup(_ old: String, to new: String) -> Bool {
        guard !isBusy, groups.contains(old) else { return false }
        let name = new.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == old { return true }
        guard !name.isEmpty, name.count <= 40, !groups.contains(where: { $0 != old && $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            report("群組名稱無效或已存在。", error: true); return false
        }
        let next = alarms.map { alarm -> AlarmSpec in
            var copy = alarm
            if copy.group == old { copy.group = name }
            return copy
        }
        do {
            try store.save(next)
            alarms = next
            groups = groups.map { $0 == old ? name : $0 }
            persistGroups()
            report("已重新命名")
            return true
        } catch { report("群組更新失敗：\(error.localizedDescription)", error: true); return false }
    }

    func removeGroup(_ name: String) {
        guard !isBusy else { return }
        let previous = alarms
        for index in alarms.indices where alarms[index].group == name { alarms[index].group = nil }
        do {
            try store.save(alarms)
            groups.removeAll { $0 == name }
            persistGroups()
            report("已移除群組，鬧鐘保留於未分類")
        } catch {
            alarms = previous
            report("群組更新失敗：\(error.localizedDescription)", error: true)
        }
    }
    @discardableResult
    func skipNextAlarms(_ ids: Set<UUID>) async -> Bool {
        guard !isBusy, isNative else { return false }
        isBusy = true
        defer { isBusy = false }
        let targets = alarms.filter { ids.contains($0.id) && $0.isEnabled && $0.oneTimeDate == nil && $0.skipToken == nil }
        var failures: [String] = []
        for alarm in targets {
            do {
                let (updated, outcome) = try await scheduler.skipNext(alarm)
                guard outcome.matchesDesired else { throw AlarmEngineError.scheduleFailed("略過驗證失敗。") }
                upsert(updated); verified[updated.id] = true
                try store.save(alarms)
            } catch { failures.append("\(alarm.displayName)：\(error.localizedDescription)") }
        }
        report(failures.isEmpty ? "已略過下一次" : failures.joined(separator: "\n"), error: !failures.isEmpty)
        return !targets.isEmpty && failures.isEmpty
    }

    /// LiveActivityIntent runs in the app process, even when invoked from the lock screen.
    /// Token validation prevents an old callback from changing a newer alarm.
    func restoreSkippedAlarm(_ id: UUID, token: UUID?, cancelException: Bool = false) async {
        load()
        guard hasLoaded else { return }
        // A simultaneous foreground operation can briefly own the scheduler.
        for _ in 0..<30 {
            if !isBusy { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard !isBusy, let alarm = alarms.first(where: { $0.id == id }),
              alarm.isEnabled, alarm.skipToken != nil, token == alarm.skipToken else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let (updated, outcome) = try await scheduler.restoreSkipped(alarm, cancelException: cancelException)
            guard outcome.matchesDesired else { throw AlarmEngineError.scheduleFailed("恢復週期驗證失敗。") }
            upsert(updated); verified[id] = true
            try store.save(alarms)
            report("已恢復完整週期")
        } catch { report("恢復週期失敗：\(error.localizedDescription)", error: true) }
    }

    /// Do not replace a healthy repeating schedule with a finite bridge.
    @discardableResult
    func keepRecurringAlarms(_ ids: Set<UUID>) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        defer { isBusy = false }
        let targets = alarms.filter { ids.contains($0.id) && $0.isEnabled && $0.oneTimeDate == nil }
        var failures: [String] = []
        for alarm in targets {
            do {
                let (updated, outcome) = try await scheduler.keepRecurrence(alarm)
                guard outcome.matchesDesired && updated.nativeRecurring == true else {
                    throw AlarmEngineError.scheduleFailed("無法確認後續重複排程。")
                }
                upsert(updated)
                verified[updated.id] = true
            } catch {
                verified[alarm.id] = try? await scheduler.isScheduled(alarm)
                failures.append("\(alarm.displayName)：\(error.localizedDescription)")
            }
        }
        do { try store.save(alarms) }
        catch { failures.append("儲存失敗：\(error.localizedDescription)") }
        report(failures.isEmpty ? "已保留後續排程" : failures.joined(separator: "\n"), error: !failures.isEmpty)
        return failures.isEmpty
    }

    func setGroup(_ group: String?, enabled: Bool) async {
        guard !isBusy else { return }
        await setAlarms(Set(alarms.filter { $0.group == group }.map(\.id)), enabled: enabled, label: group ?? "未分類")
    }
    func setAlarms(_ ids: Set<UUID>, enabled: Bool, label: String = "所選鬧鐘") async {
        guard !isBusy else { return }
        let targets = alarms.filter { ids.contains($0.id) && $0.isEnabled != enabled }
        guard !targets.isEmpty else { report("群組已符合設定"); return }
        isBusy = true
        defer { isBusy = false }
        var succeeded = 0
        var failures: [String] = []
        for var alarm in targets {
            alarm.isEnabled = enabled
            if await performSave(alarm) { succeeded += 1 }
            else { failures.append("\(alarm.timeText) \(alarm.displayName)：\(message ?? "未知錯誤")") }
        }
        let result = "\(label)：\(enabled ? "啟用" : "停用") \(succeeded)/\(targets.count) 筆"
        report(([result] + failures).joined(separator: "\n"), error: !failures.isEmpty)
    }
    private func persistGroups() {
        groups.sort()
        UserDefaults.standard.set(groups, forKey: groupKey)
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
                    if outcome.matchesDesired {
                        if alarm.deleteAfterFire == true, alarm.oneTimeDate != nil, !updated.isEnabled {
                            alarms.removeAll { $0.id == alarm.id }
                            verified.removeValue(forKey: alarm.id)
                        } else { upsert(updated) }
                    }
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
        if errors.isEmpty { message = nil; messageIsError = false }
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
