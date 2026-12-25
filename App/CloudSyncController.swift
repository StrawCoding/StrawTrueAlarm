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

    func start(model: AppModel) {
        guard cancellables.isEmpty else { return }
        NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { await self?.sync(model: model) } }
            .store(in: &cancellables)
        model.$alarms.map { _ in () }.merge(with: model.$groups.map { _ in () })
            .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            .sink { [weak self] in Task { await self?.sync(model: model) } }
            .store(in: &cancellables)
        cloud.synchronize()
    }

    func sync(model: AppModel) async {
        guard !syncing, enabled, Membership.shared.isMember, model.isLoaded, !model.isBusy else { return }
        guard let token = FileManager.default.ubiquityIdentityToken,
              let account = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
        else { message = String(localized: "請先在系統設定登入 iCloud。"); return }
        syncing = true
        defer { syncing = false }

        var remote: SyncSnapshot?
        if let data = cloud.data(forKey: dataKey) {
            // Never overwrite cloud data this version cannot read.
            guard let decoded = try? JSONDecoder().decode(SyncSnapshot.self, from: data) else {
                message = String(localized: "iCloud 資料格式無法讀取，請更新 App。"); return
            }
            remote = decoded
        }
        var base: SyncSnapshot?
        if let data = try? Data(contentsOf: baseURL), let saved = try? JSONDecoder().decode(Base.self, from: data),
           saved.account == account {
            base = saved.snapshot
        }
        let local = model.syncSnapshot
        // A new device may not have downloaded yet: an empty device never writes first.
        if remote == nil && local.alarms.isEmpty && local.groups.isEmpty { return }

        let merged = CloudSync.merge(base: base, local: local, remote: remote)
        guard await model.applySync(merged) else { return }
        do {
            if merged != remote {
                let data = try JSONEncoder().encode(merged)
                guard data.count < 900_000 else { message = String(localized: "鬧鐘資料超過 iCloud 上限。"); return }
                cloud.set(data, forKey: dataKey)
                cloud.synchronize()
            }
            try JSONEncoder().encode(Base(account: account, snapshot: merged)).write(to: baseURL, options: .atomic)
            lastSync = Date(); message = nil
        } catch { message = error.localizedDescription }
    }
}
#endif
