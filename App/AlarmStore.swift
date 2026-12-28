import Foundation
import StrawTrueAlarmCore

/// JSON file in Application Support. This file is the app's ownership record for its alarms.
struct AlarmStore {
    let url: URL

    init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.url = base.appendingPathComponent("alarms.json")
        }
    }

    /// `dropped` counts unreadable records; the original file is copied aside before anyone can overwrite it.
    func load() throws -> (alarms: [AlarmSpec], dropped: Int) {
        guard FileManager.default.fileExists(atPath: url.path) else { return ([], 0) }
        let result = try AlarmArchive.decode(Data(contentsOf: url))
        if result.dropped > 0 { try preserve() }
        return result
    }

    /// Keep a copy of the current file for recovery.
    func preserve() throws {
        let copy = url.deletingLastPathComponent()
            .appendingPathComponent("alarms-damaged-\(Int(Date().timeIntervalSince1970)).json")
        try FileManager.default.copyItem(at: url, to: copy)
    }

    func save(_ alarms: [AlarmSpec]) throws {
        let data = try JSONEncoder().encode(alarms)
        try data.write(to: url, options: .atomic)
    }
}
