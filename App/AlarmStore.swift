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

    func load() throws -> [AlarmSpec] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([AlarmSpec].self, from: data)
    }

    func save(_ alarms: [AlarmSpec]) throws {
        let data = try JSONEncoder().encode(alarms)
        try data.write(to: url, options: .atomic)
    }
}
