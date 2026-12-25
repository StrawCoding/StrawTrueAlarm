import Foundation

/// The part of the alarm data that travels between devices.
public struct SyncSnapshot: Codable, Equatable, Sendable {
    public var alarms: [AlarmSpec]
    public var groups: [String]

    public init(alarms: [AlarmSpec], groups: [String]) {
        self.alarms = alarms.map(\.syncable)
        self.groups = groups.sorted()
    }
}

public extension AlarmSpec {
    /// Device-local scheduling state (system IDs, skip exceptions) never leaves the device:
    /// only the device that registered a system alarm owns it.
    var syncable: AlarmSpec {
        var copy = self
        copy.systemIDs = []
        copy.nativeRecurring = nil
        copy.registeredSnooze = nil
        copy.skippedOccurrence = nil
        copy.skipBridgeDate = nil
        copy.skipToken = nil
        copy.skipCoverageUntil = nil
        copy.restoreOwnerID = nil
        return copy
    }
}

public enum CloudSync {
    /// Three-way merge. `base` is what this device last synced, so a missing alarm can be told
    /// apart from a deleted one. A missing `remote` never deletes anything.
    /// Conflicts: an edit beats a deletion; two edits keep this device's version.
    public static func merge(base: SyncSnapshot?, local: SyncSnapshot, remote: SyncSnapshot?) -> SyncSnapshot {
        guard let remote else { return local }
        let b = index(base?.alarms ?? []), l = index(local.alarms), r = index(remote.alarms)
        var order = local.alarms.map(\.id)
        order += remote.alarms.map(\.id).filter { l[$0] == nil }
        let alarms = order.compactMap { id -> AlarmSpec? in
            let old = b[id], mine = l[id], theirs = r[id]
            if mine == theirs { return mine }
            if let old {
                if mine == old { return theirs }
                if theirs == old { return mine }
            }
            return mine ?? theirs
        }
        let bg = Set(base?.groups ?? []), lg = Set(local.groups), rg = Set(remote.groups)
        var groups = Set(lg.union(rg).filter { name in
            let mine = lg.contains(name), theirs = rg.contains(name)
            if mine == theirs { return mine }
            return mine == bg.contains(name) ? theirs : mine
        })
        groups.formUnion(alarms.compactMap(\.group))
        return SyncSnapshot(alarms: alarms, groups: Array(groups))
    }

    private static func index(_ alarms: [AlarmSpec]) -> [UUID: AlarmSpec] {
        Dictionary(alarms.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
