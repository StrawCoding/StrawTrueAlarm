#if APPSTORE
import Foundation
import Combine
import StrawTrueAlarmCore

/// Syncs alarms and groups through iCloud key-value storage. Members only.
/// Imported sound files stay on the device that imported them.
@MainActor
final class CloudSyncController: ObservableObject {
    static let shared = CloudSyncController()
    static let toggleKey = "sta.icloud.enabled"
    private let dataKey = "sta.sync.v1"
    private let cloud = NSUbiquitousKeyValueStore.default
    @Published private(set) var lastSync: Date?
    @Published private(set) var message: String?
    private var cancellables: Set<AnyCancellable> = []
    private var syncing = false
    private var pending = false

    /// What this device last synced, tied to the iCloud account it was synced with.
    private struct Base: Codable {
        var account: Data
        var snapshot: SyncSnapshot
    }
    private var baseURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("sync-base.json")
    }
    private var enabled: Bool { UserDefaults.standard.object(forKey: Self.toggleKey) as? Bool ?? true }
    /// Empty when the system exposes no Documents identity; account switches arrive as notifications.
    private var account: Data {
        FileManager.default.ubiquityIdentityToken
            .flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: false) } ?? Data()
    }

    func start(model: AppModel) {
        guard cancellables.isEmpty else { return }
        NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
                Task { await self?.received(reason: reason, model: model) }
            }
            .store(in: &cancellables)
        model.$alarms.map { _ in () }.merge(with: model.$groups.map { _ in () })
            .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            .sink { [weak self] in Task { await self?.sync(model: model) } }
            .store(in: &cancellables)
        cloud.synchronize()
    }

    private func received(reason: Int?, model: AppModel) async {
        if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
            message = String(localized: "鬧鐘資料超過 iCloud 上限。"); return
        }
        // A new account or a first download: forget the old history so nothing reads as deleted.
        if reason == NSUbiquitousKeyValueStoreAccountChange || reason == NSUbiquitousKeyValueStoreInitialSyncChange {
            try? FileManager.default.removeItem(at: baseURL)
        }
        await sync(model: model)
    }

    func sync(model: AppModel) async {
        guard enabled, Membership.shared.isMember, model.isLoaded else { return }
        if syncing || model.isBusy { pending = true; retry(model: model); return }
        syncing = true
        defer { syncing = false }
        pending = false

        var remote: SyncSnapshot?
        if let data = cloud.data(forKey: dataKey) {
            // Never overwrite cloud data this version cannot read.
            guard let decoded = try? JSONDecoder().decode(SyncSnapshot.self, from: data) else {
                message = String(localized: "iCloud 資料格式無法讀取，請更新 App。"); return
            }
            remote = decoded
        }
        let account = account
        var base: SyncSnapshot?
        if let data = try? Data(contentsOf: baseURL), let saved = try? JSONDecoder().decode(Base.self, from: data),
           saved.account == account {
            base = saved.snapshot
        }
        let local = model.syncSnapshot
        // A new device may not have downloaded yet: an empty device never writes first.
        if remote == nil && base == nil && local.alarms.isEmpty && local.groups.isEmpty { return }

        let merged = CloudSync.merge(base: base, local: local, remote: remote)
        guard let failed = await model.applySync(merged) else { return }
        do {
            if merged != remote {
                let data = try JSONEncoder().encode(merged)
                guard data.count < 900_000 else { message = String(localized: "鬧鐘資料超過 iCloud 上限。"); return }
                cloud.set(data, forKey: dataKey)
                cloud.synchronize()
            }
            try JSONEncoder().encode(Base(account: account, snapshot: merged)).write(to: baseURL, options: .atomic)
            lastSync = Date()
            message = failed.isEmpty ? nil : failed.joined(separator: "\n")
        } catch { message = error.localizedDescription }
    }

    /// Changes that arrive while busy are applied once the current work finishes.
    private var retrying = false
    private func retry(model: AppModel) {
        guard !retrying else { return }
        retrying = true
        Task {
            for _ in 0..<60 where pending {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if !syncing && !model.isBusy { await sync(model: model) }
            }
            retrying = false
        }
    }
}
#endif
