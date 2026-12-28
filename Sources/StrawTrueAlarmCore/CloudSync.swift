import Foundation

/// The part of the alarm data that travels between devices.
public struct SyncSnapshot: Codable, Equatable, Sendable {
    public var alarms: [AlarmSpec]
    public var groups: [String]
    /// Alarms explicitly deleted on some device. Absent in data written by 1.0.x.
    public var deleted: [UUID]?

    public init(alarms: [AlarmSpec], groups: [String], deleted: [UUID] = []) {
        self.alarms = alarms.map(\.syncable)
        self.groups = groups.sorted()
        self.deleted = deleted.isEmpty ? nil : deleted.sorted { $0.uuidString < $1.uuidString }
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

public extension AlarmSpec {
    /// True when moving from this alarm to `other` needs no new system schedule. Group names are
    /// metadata; while a skip is active the label must not rebuild (and so cancel) the skip.
    func keepsSchedule(for other: AlarmSpec) -> Bool {
        var a = syncable, b = other.syncable
        a.group = nil; b.group = nil
        if skipToken != nil { a.label = ""; b.label = "" }
        return a == b
    }

    /// A one-time alarm means "this clock time". After a time zone change, move the stored instant
    /// to the nearest matching clock time so what is shown is what rings.
    func realigningOneTime(calendar: Calendar) -> AlarmSpec {
        guard let fixed = oneTimeDate, isValidTime else { return self }
        let parts = calendar.dateComponents([.hour, .minute], from: fixed)
        guard parts.hour != hour || parts.minute != minute else { return self }
        let match = DateComponents(hour: hour, minute: minute, second: 0)
        let candidates = [
            calendar.nextDate(after: fixed, matching: match, matchingPolicy: .nextTime),
            calendar.nextDate(after: fixed, matching: match, matchingPolicy: .nextTime, direction: .backward)
        ].compactMap { $0 }
        // Time zones differ by at most about half a day; anything farther is a different day.
        guard let nearest = candidates.min(by: { abs($0.timeIntervalSince(fixed)) < abs($1.timeIntervalSince(fixed)) }),
              abs(nearest.timeIntervalSince(fixed)) <= 13 * 3600
        else { return self }
        var copy = self
        copy.oneTimeDate = nearest
        return copy
    }
}

public enum CloudSync {
    static let maxDeleted = 1000

    /// Three-way merge. Absence alone never deletes: a deletion is either an explicit marker in
    /// `remote.deleted` or an alarm this device had synced (`base`) and then removed. A device whose
    /// iCloud data has not downloaded yet can therefore never wipe another device's alarms.
    /// Conflicts: an edit beats a deletion; two edits keep this device's version.
    public static func merge(base: SyncSnapshot?, local: SyncSnapshot, remote: SyncSnapshot?) -> SyncSnapshot {
        let b = index(base?.alarms ?? []), l = index(local.alarms), r = index(remote?.alarms ?? [])
        let locallyDeleted = Set(b.keys).subtracting(l.keys)
        var deleted = locallyDeleted.union(remote?.deleted ?? []).union(local.deleted ?? []).union(base?.deleted ?? [])
        guard let remote else {
            return SyncSnapshot(alarms: local.alarms, groups: local.groups,
                                deleted: Array(deleted.subtracting(l.keys).prefix(maxDeleted)))
        }
        let remoteDeleted = Set(remote.deleted ?? [])
        var order = local.alarms.map(\.id)
        order += remote.alarms.map(\.id).filter { l[$0] == nil }
        let alarms = order.compactMap { id -> AlarmSpec? in
            let old = b[id]
            switch (l[id], r[id]) {
            case let (mine?, theirs?):
                if mine == theirs { return mine }
                if mine == old { return theirs }
                return theirs == old ? mine : mine
            case let (mine?, nil):
                // Removed elsewhere only when marked, and only if this device did not edit it since.
                return remoteDeleted.contains(id) && mine == old ? nil : mine
            case let (nil, theirs?):
                return locallyDeleted.contains(id) && theirs == old ? nil : theirs
            default:
                return nil
            }
        }
        deleted.subtract(alarms.map(\.id))
        let bg = Set(base?.groups ?? []), lg = Set(local.groups), rg = Set(remote.groups)
        var groups = Set(lg.union(rg).filter { name in
            let mine = lg.contains(name), theirs = rg.contains(name)
            if mine == theirs { return mine }
            return mine == bg.contains(name) ? theirs : mine
        })
        groups.formUnion(alarms.compactMap(\.group))
        return SyncSnapshot(alarms: alarms, groups: Array(groups),
                            deleted: Array(deleted.sorted { $0.uuidString < $1.uuidString }.prefix(maxDeleted)))
    }

    private static func index(_ alarms: [AlarmSpec]) -> [UUID: AlarmSpec] {
        Dictionary(alarms.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
