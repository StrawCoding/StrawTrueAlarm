import Foundation
import AVFoundation
import StrawTrueAlarmCore

struct ImportedAlarmSound: Codable, Identifiable {
    let id: UUID
    let name: String
}

enum AlarmSoundLibrary {
    static var directory: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds", isDirectory: true)
    }
    static func url(for filename: String) -> URL? {
        guard !filename.contains("/"), !filename.contains("\\") else { return nil }
        if let bundled = Bundle.main.url(forResource: filename, withExtension: nil) { return bundled }
        let local = directory.appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: local.path) ? local : nil
    }
    static func list() -> [ImportedAlarmSound] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap {
            guard let data = try? Data(contentsOf: $0),
                  let item = try? JSONDecoder().decode(ImportedAlarmSound.self, from: data),
                  url(for: "sta-import-\(item.id.uuidString)-100.caf") != nil else { return nil }
            return item
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// Public file picker import only. Create noninterleaved PCM variants under Library/Sounds.
    /// Keep all variants under 30 seconds for the notification fallback.
    static func importFile(_ url: URL, name: String? = nil, trimToLimit: Bool = false, startSeconds: Int = 0) throws -> ImportedAlarmSound {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        guard format.sampleRate > 0, format.sampleRate <= 96000, (1...2).contains(format.channelCount),
              file.length > 0, trimToLimit || file.length <= AVAudioFramePosition(format.sampleRate * 29)
        else { throw AlarmEngineError.scheduleFailed(String(localized: "請使用不超過 29 秒、單聲道或雙聲道的音訊。", table: "Errors")) }
        let start = AVAudioFramePosition(Double(max(0, startSeconds)) * format.sampleRate)
        guard start < file.length else { throw AlarmEngineError.scheduleFailed(String(localized: "online_invalid_start")) }
        file.framePosition = start
        let length = min(file.length - start, AVAudioFramePosition(format.sampleRate * 28))
        let count = trimToLimit ? length : file.length - start
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))
        else { throw AlarmEngineError.scheduleFailed(String(localized: "無法讀取音訊。", table: "Errors")) }
        try file.read(into: buffer)
        guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { throw AlarmEngineError.scheduleFailed(String(localized: "音訊內容無效。", table: "Errors")) }
        let frames = Int(buffer.frameLength)
        let original = (0..<Int(format.channelCount)).map { Array(UnsafeBufferPointer(start: channels[$0], count: frames)) }
        let item = ImportedAlarmSound(id: UUID(), name: name ?? url.deletingPathExtension().lastPathComponent)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var written: [URL] = []
        do {
            for gain in stride(from: 10, through: 100, by: 10) {
                let path = directory.appendingPathComponent("sta-import-\(item.id.uuidString)-\(gain).caf")
                written.append(path)
                for channel in 0..<original.count {
                    for index in 0..<frames { channels[channel][index] = original[channel][index] * Float(gain) / 100 }
                }
                let settings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
                    AVNumberOfChannelsKey: Int(format.channelCount), AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
                ]
                let out = try AVAudioFile(forWriting: path, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
                try out.write(from: buffer)
            }
            let metadata = directory.appendingPathComponent("\(item.id.uuidString).json")
            written.append(metadata)
            try JSONEncoder().encode(item).write(to: metadata, options: .atomic)
            return item
        } catch {
            for path in written { try? FileManager.default.removeItem(at: path) }
            throw error
        }
    }
}
