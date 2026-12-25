import Foundation

/// Export/import file. The file is untrusted input: device scheduling state is always dropped.
public enum AlarmBackup {
    public static let maxBytes = 1_000_000
    public static let maxAlarms = 500

    public struct Invalid: Error, Equatable {
        public init() {}
    }

    private struct File: Codable {
        var format = "strawtruealarm-backup"
        var version = 1
        var alarms: [AlarmSpec]
        var groups: [String]
    }

    public static func encode(_ snapshot: SyncSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(File(alarms: snapshot.alarms, groups: snapshot.groups))
    }

    public static func decode(_ data: Data) throws -> SyncSnapshot {
        guard data.count <= maxBytes, let file = try? JSONDecoder().decode(File.self, from: data),
              file.format == "strawtruealarm-backup", file.version == 1,
              file.alarms.count <= maxAlarms, file.alarms.allSatisfy(\.isValidTime),
              Set(file.alarms.map(\.id)).count == file.alarms.count,
              (file.groups + file.alarms.compactMap(\.group)).allSatisfy({ !$0.isEmpty && $0.count <= 40 })
        else { throw Invalid() }
        return SyncSnapshot(alarms: file.alarms, groups: file.groups)
    }

    /// Alarms in the file win; alarms only on this device are kept.
    public static func restoring(_ backup: SyncSnapshot, onto local: SyncSnapshot) -> SyncSnapshot {
        CloudSync.merge(base: nil, local: backup, remote: local)
    }
}
