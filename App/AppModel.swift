import Foundation
import Combine
import StrawTrueAlarmCore

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    /// Alarms a batch skip could not change; they will still ring.
    @Published var skipFailure: String?
    private var hasLoaded = false
    /// The saved file could not be read. Nothing may be written until the user decides.
    @Published private(set) var loadFailed = false
    /// Some records were unreadable: their system alarms must not be pruned as orphans.
    private var keepUnknownSchedules = false
    @Published private(set) var alarms: [AlarmSpec] = []
    @Published private(set) var groups: [String] = []
    private let groupKey = "sta.alarm.groups.v1"
    @Published private(set) var verified: [UUID: Bool] = [:]
    @Published private(set) var isBusy = false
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

    var isNative: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.1, *) { return true }
        #endif
        return false
    }

    nonisolated static func makeEngine() -> AlarmEngine {
        #if canImport(AlarmKit)
        if #available(iOS 26.1, *) { return AlarmKitEngine() }
        #endif
        return NotificationEngine()
    }
    nonisolated static var engineLabel: String {
        #if canImport(AlarmKit)
        if #available(iOS 26.1, *) { return String(localized: "AlarmKit（系統鬧鐘）", table: "Errors") }
        #endif
        return String(localized: "本機通知（後備）", table: "Errors")
    }

    func report(_ text: String, error: Bool = false) {
        message = text
        messageIsError = error
    }
    func load() {
        guard !hasLoaded else { return }
        do {
            let result = try store.load()
            alarms = result.alarms
            finishLoading()
            if result.dropped > 0 {
                keepUnknownSchedules = true
                report(String(localized: "有 \(result.dropped) 筆鬧鐘無法讀取，原始檔案已另存備份。", table: "Errors"), error: true)
            }
        } catch {
            loadFailed = true
            report(String(localized: "讀取資料失敗：\(error.localizedDescription)", table: "Errors"), error: true)
        }
    }

    private func finishLoading() {
        hasLoaded = true
        loadFailed = false
        groups = Array(Set((UserDefaults.standard.stringArray(forKey: groupKey) ?? []) + alarms.compactMap(\.group))).sorted()
    }

    /// Explicit user choice after a damaged file: keep a copy, then start with an empty list.
    func startOverAfterLoadFailure() {
        guard loadFailed else { return }
        do {
            try store.preserve()
            alarms = []
            keepUnknownSchedules = true
            try store.save([])
            finishLoading()
            report(String(localized: "已另存損壞檔案並重新開始。", table: "Errors"))
        } catch { report(String(localized: "儲存失敗：\(error.localizedDescription)", table: "Errors"), error: true) }
    }

    private var canWrite: Bool {
        if !hasLoaded { report(String(localized: "鬧鐘資料尚未讀取成功，無法變更。", table: "Errors"), error: true) }
        return hasLoaded
    }

    @discardableResult
    func save(_ edited: AlarmSpec) async -> Bool {
        guard canWrite else { return false }
        guard !isBusy else { report(String(localized: "正在同步，請再試一次。", table: "Errors"), error: true); return false }
        isBusy = true
        defer { isBusy = false }
        return await performSave(edited)
    }

    /// Name and group only: the running system schedule (including a skip) is left alone.
    private func saveMetadata(_ prior: AlarmSpec, group: String?, label: String) -> Bool {
        var updated = prior
        updated.group = group
        updated.label = label
        let previous = alarms
        upsert(updated)
        do {
            try store.save(alarms)
            report(String(localized: "已啟用", table: "Errors"))
            return true
        } catch {
            alarms = previous
            report(String(localized: "儲存失敗：\(error.localizedDescription)", table: "Errors"), error: true)
            return false
        }
    }

    private func performSave(_ edited: AlarmSpec) async -> Bool {
        var desired = edited
        let prior = alarms.first { $0.id == edited.id }
        if let prior {
            if prior.skipToken != nil && edited.isEnabled {
                var candidate = edited
                candidate.systemIDs = prior.systemIDs
                if prior.keepsSchedule(for: candidate) { return saveMetadata(prior, group: edited.group, label: edited.label) }
                report(String(localized: "此鬧鐘正在略過，請先取消略過再編輯。", table: "Errors"), error: true)
                return false
            }
            desired.systemIDs = prior.systemIDs; desired.nativeRecurring = prior.nativeRecurring
            desired.registeredSnooze = prior.registeredSnooze
            // Changes to the actual recurrence invalidate any previous skip exception.
            if desired.hour != prior.hour || desired.minute != prior.minute || desired.weekdays != prior.weekdays || desired.oneTimeDate != prior.oneTimeDate {
                desired.skippedOccurrence = nil; desired.skipBridgeDate = nil
            }
            if !prior.isEnabled && desired.isEnabled && desired.oneTimeDate == prior.oneTimeDate {
                desired.rearmExpiredOneTime(after: Date(), calendar: .autoupdatingCurrent)
            }
        }
        do {
            if let prior, prior.soundFilename != desired.soundFilename, let file = desired.soundFilename,
               AlarmSoundLibrary.url(for: file) == nil {
                throw AlarmEngineError.scheduleFailed(String(localized: "找不到所選鈴聲，請重新選擇。", table: "Errors"))
            }
            let (updated, outcome) = try await scheduler.apply(desired)
            guard outcome.matchesDesired else {
                throw AlarmEngineError.scheduleFailed(String(localized: "系統回讀不符，請重新同步。", table: "Errors"))
            }
            upsert(updated)
            verified[updated.id] = outcome.scheduledAfterApply
            try store.save(alarms)
            if let group = updated.group, !groups.contains(group) { groups.append(group); persistGroups() }
            report(updated.isEnabled ? String(localized: "已啟用", table: "Errors") : String(localized: "已停用", table: "Errors"))
            return true
        } catch {
            let reason = error.localizedDescription
            // A failed change must not silently leave a previously working alarm unscheduled.
            if let prior, prior.isEnabled, prior.skipToken == nil,
               (try? await scheduler.isScheduled(prior)) != true,
               let restored = try? await scheduler.apply(prior) {
                upsert(restored.updated)
                try? store.save(alarms)
            }
            if let current = alarms.first(where: { $0.id == edited.id }) {
                verified[current.id] = try? await scheduler.isScheduled(current)
            }
            report(String(localized: "儲存失敗：\(reason)", table: "Errors"), error: true)
            return false
        }
    }

    /// Group changes are metadata only: never cancel or recreate a running alarm.
    @discardableResult
    func moveAlarms(_ ids: Set<UUID>, to destination: String?, create: Bool = false) -> Bool {
        guard canWrite, !isBusy else { return false }
        let name = destination?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name {
            guard !name.isEmpty, name.count <= 40,
                  create ? !groups.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) : groups.contains(name)
            else { report(String(localized: "群組名稱無效或已存在。", table: "Errors"), error: true); return false }
        }
        let next = alarms.map { alarm -> AlarmSpec in
            guard ids.contains(alarm.id) else { return alarm }
            var copy = alarm; copy.group = name; return copy
        }
        do {
            try store.save(next)
            alarms = next
            if create, let name { groups.append(name); persistGroups() }
            report(String(localized: "已更新群組", table: "Errors"))
            return true
        } catch { report(String(localized: "群組更新失敗：\(error.localizedDescription)", table: "Errors"), error: true); return false }
    }

    @discardableResult
    func renameGroup(_ old: String, to new: String) -> Bool {
        guard canWrite, !isBusy, groups.contains(old) else { return false }
        let name = new.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == old { return true }
        guard !name.isEmpty, name.count <= 40, !groups.contains(where: { $0 != old && $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            report(String(localized: "群組名稱無效或已存在。", table: "Errors"), error: true); return false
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
            report(String(localized: "已重新命名", table: "Errors"))
            return true
        } catch { report(String(localized: "群組更新失敗：\(error.localizedDescription)", table: "Errors"), error: true); return false }
    }

    func removeGroup(_ name: String) {
        guard canWrite, !isBusy else { return }
        let previous = alarms
        for index in alarms.indices where alarms[index].group == name { alarms[index].group = nil }
        do {
            try store.save(alarms)
            groups.removeAll { $0 == name }
            persistGroups()
            report(String(localized: "已移除群組，鬧鐘保留於未分類", table: "Errors"))
        } catch {
            alarms = previous
            report(String(localized: "群組更新失敗：\(error.localizedDescription)", table: "Errors"), error: true)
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
                let (updated, outcome) = try await scheduler.skipNext(alarm, backups: targets.count > 1 ? 2 : 4)
                guard outcome.matchesDesired else { throw AlarmEngineError.scheduleFailed(String(localized: "略過驗證失敗。", table: "Errors")) }
                upsert(updated); verified[updated.id] = true
                try store.save(alarms)
            } catch { failures.append("\(alarm.displayName)：\(error.localizedDescription)") }
        }
        report(failures.isEmpty ? String(localized: "已略過下一次", table: "Errors") : failures.joined(separator: "\n"), error: !failures.isEmpty)
        skipFailure = failures.isEmpty ? nil : failures.joined(separator: "\n")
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
            guard outcome.matchesDesired else { throw AlarmEngineError.scheduleFailed(String(localized: "恢復週期驗證失敗。", table: "Errors")) }
            upsert(updated); verified[id] = true
            try store.save(alarms)
            report(String(localized: "已恢復完整週期", table: "Errors"))
        } catch { report(String(localized: "恢復週期失敗：\(error.localizedDescription)", table: "Errors"), error: true) }
    }

    func setGroup(_ group: String?, enabled: Bool) async {
        guard !isBusy else { return }
        await setAlarms(Set(alarms.filter { $0.group == group }.map(\.id)), enabled: enabled, label: group ?? String(localized: "未分類", table: "Errors"))
    }
    func setAlarms(_ ids: Set<UUID>, enabled: Bool, label: String = String(localized: "所選鬧鐘", table: "Errors")) async {
        guard !isBusy else { return }
        let targets = alarms.filter { ids.contains($0.id) && $0.isEnabled != enabled }
        guard !targets.isEmpty else { report(String(localized: "群組已符合設定", table: "Errors")); return }
        isBusy = true
        defer { isBusy = false }
        var succeeded = 0
        var failures: [String] = []
        for var alarm in targets {
            alarm.isEnabled = enabled
            if await performSave(alarm) { succeeded += 1 }
            else { failures.append("\(alarm.timeText) \(alarm.displayName)：\(message ?? String(localized: "未知"))") }
        }
        let action = enabled ? String(localized: "啟用", table: "Errors") : String(localized: "停用", table: "Errors")
        let result = String(localized: "\(label)：\(action) \(succeeded)/\(targets.count) 筆", table: "Errors")
        report(([result] + failures).joined(separator: "\n"), error: !failures.isEmpty)
    }
    private func persistGroups() {
        groups.sort()
        UserDefaults.standard.set(groups, forKey: groupKey)
    }
    func delete(_ alarm: AlarmSpec) async {
        guard canWrite, !isBusy, let current = alarms.first(where: { $0.id == alarm.id }) else { return }
        isBusy = true
        defer { isBusy = false }
        var off = current
        off.isEnabled = false
        do {
            let (_, outcome) = try await scheduler.apply(off)
            guard outcome.matchesDesired else {
                throw AlarmEngineError.scheduleFailed(String(localized: "無法確認鬧鐘已取消。", table: "Errors"))
            }
            alarms.removeAll { $0.id == alarm.id }
            verified.removeValue(forKey: alarm.id)
            try store.save(alarms)
            report(String(localized: "已刪除鬧鐘", table: "Errors"))
        } catch {
            report(String(localized: "刪除失敗：\(error.localizedDescription)", table: "Errors"), error: true)
        }
    }

    func reconcile() async {
        guard hasLoaded, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        var errors: [String] = []
        let snapshot = alarms
        // Never prune against an unreadable store or a partially saved plan.
        do {
            if !keepUnknownSchedules { try await scheduler.removeOrphanedSchedules(keeping: snapshot) }
        } catch {
            report(String(localized: "系統排程清理失敗：\(error.localizedDescription)", table: "Errors"), error: true)
            return
        }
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
                    else { errors.append(String(localized: "\(alarm.displayName)：系統回讀不符", table: "Errors")) }
                } else {
                    let exists = try await scheduler.isScheduled(alarm)
                    verified[alarm.id] = exists
                    if exists { errors.append(String(localized: "\(alarm.displayName)：停用但仍有排程", table: "Errors")) }
                }
            } catch {
                verified[alarm.id] = try? await scheduler.isScheduled(alarm)
                errors.append("\(alarm.displayName)：\(error.localizedDescription)")
            }
        }
        if alarms != snapshot {
            do { try store.save(alarms) }
            catch { errors.append(String(localized: "資料儲存失敗：\(error.localizedDescription)", table: "Errors")) }
        }
        if errors.isEmpty { message = nil; messageIsError = false }
        else { report(errors.joined(separator: "\n"), error: true) }
    }

    var isLoaded: Bool { hasLoaded }
    var syncSnapshot: SyncSnapshot { SyncSnapshot(alarms: alarms, groups: groups) }

    /// Make this device match a merged snapshot. Only alarms whose schedule differs are
    /// rescheduled, so a ringing or skipped alarm that did not change is left alone.
    /// Returns nil when nothing could be applied or saved, otherwise the alarms that failed.
    func applySync(_ merged: SyncSnapshot) async -> [String]? {
        guard hasLoaded, !isBusy else { return nil }
        isBusy = true
        defer { isBusy = false }
        var failures: [String] = []
        let wanted = Set(merged.alarms.map(\.id))
        for alarm in alarms where !wanted.contains(alarm.id) {
            var off = alarm
            off.isEnabled = false
            do {
                let (_, outcome) = try await scheduler.apply(off)
                guard outcome.matchesDesired else { throw AlarmEngineError.scheduleFailed(String(localized: "無法確認鬧鐘已取消。", table: "Errors")) }
                alarms.removeAll { $0.id == alarm.id }
                verified.removeValue(forKey: alarm.id)
            } catch { failures.append("\(alarm.displayName)：\(error.localizedDescription)") }
        }
        for incoming in merged.alarms {
            let prior = alarms.first { $0.id == incoming.id }
            if prior?.syncable == incoming { continue }
            if var kept = prior, kept.keepsSchedule(for: incoming) {
                kept.group = incoming.group
                kept.label = incoming.label
                upsert(kept)
                continue
            }
            var desired = incoming
            desired.systemIDs = prior?.systemIDs ?? []
            if desired.isEnabled, let fixed = desired.oneTimeDate, fixed <= Date() { desired.isEnabled = false }
            do {
                let (updated, outcome) = try await scheduler.apply(desired)
                upsert(updated)
                verified[updated.id] = outcome.scheduledAfterApply
                if !outcome.matchesDesired { failures.append(String(localized: "\(updated.displayName)：系統回讀不符", table: "Errors")) }
            } catch {
                // Keep the data; the next reconcile retries the system schedule.
                upsert(desired)
                verified[desired.id] = false
                failures.append("\(desired.displayName)：\(error.localizedDescription)")
            }
        }
        // Assigning an unchanged list still publishes, which would start another sync forever.
        if groups.sorted() != merged.groups {
            groups = merged.groups
            persistGroups()
        }
        do { try store.save(alarms) }
        catch {
            report(String(localized: "儲存失敗：\(error.localizedDescription)", table: "Errors"), error: true)
            return nil
        }
        if !failures.isEmpty { report(failures.joined(separator: "\n"), error: true) }
        return failures
    }

    /// Stop using a deleted imported sound: affected alarms fall back to the system default.
    func removeImportedSound(_ soundID: UUID) async {
        guard canWrite else { return }
        for var alarm in alarms where alarm.importedSoundID == soundID {
            alarm.importedSoundID = nil; alarm.importedSoundName = nil
            alarm.tone = .system; alarm.volumePercent = nil
            if alarm.skipToken != nil, let token = alarm.skipToken {
                await restoreSkippedAlarm(alarm.id, token: token, cancelException: true)
                guard var restored = alarms.first(where: { $0.id == alarm.id }) else { continue }
                restored.importedSoundID = nil; restored.importedSoundName = nil
                restored.tone = .system; restored.volumePercent = nil
                _ = await save(restored)
            } else { _ = await save(alarm) }
        }
    }

    func dismissMessage() { message = nil; messageIsError = false }

    func nextAlarm(after now: Date) -> (alarm: AlarmSpec, date: Date)? {
        alarms.compactMap { alarm -> (alarm: AlarmSpec, date: Date)? in
            guard verified[alarm.id] == true,
                  let date = NextFireCalculator.nextFire(for: alarm, after: now, calendar: .autoupdatingCurrent)
            else { return nil }
            return (alarm, date)
        }.min { $0.date < $1.date }
    }
    private func upsert(_ alarm: AlarmSpec) {
        if let index = alarms.firstIndex(where: { $0.id == alarm.id }) { alarms[index] = alarm }
        else { alarms.append(alarm) }
    }
}
