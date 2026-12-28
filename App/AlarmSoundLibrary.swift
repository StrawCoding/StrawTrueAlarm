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
    /// The sound file both engines should play. Nil means the system default, which is also the
    /// fallback for an imported sound this device does not have.
    static func scheduleFile(for alarm: AlarmSpec) throws -> String? {
        guard let file = alarm.soundFilename else { return nil }
        if url(for: file) != nil { return file }
        if alarm.importedSoundID != nil { return nil }
        throw AlarmEngineError.scheduleFailed(String(localized: "鈴聲資源遺失：\(file)", table: "Errors"))
    }
    static func url(for filename: String) -> URL? {
        guard !filename.contains("/"), !filename.contains("\\") else { return nil }
        if let bundled = Bundle.main.url(forResource: filename, withExtension: nil) { return bundled }
        let local = directory.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        return makeVariant(local)
    }
    static func exists(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent("sta-import-\(id.uuidString)-100.caf").path)
    }
    static func delete(_ id: UUID) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.contains(id.uuidString) {
            try? FileManager.default.removeItem(at: file)
        }
    }
    /// Quieter copies are made only when an alarm asks for them: `…-<gain>.caf` from `…-100.caf`.
    private static func makeVariant(_ target: URL) -> URL? {
        let name = target.deletingPathExtension().lastPathComponent
        guard target.pathExtension == "caf", name.hasPrefix("sta-import-"), let dash = name.lastIndex(of: "-"),
              let gain = Int(name[name.index(after: dash)...]), (10..<100).contains(gain) else { return nil }
        let source = directory.appendingPathComponent("\(name[..<dash])-100.caf")
        do {
            let file = try AVAudioFile(forReading: source, commonFormat: .pcmFormatFloat32, interleaved: false)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
            else { return nil }
            try file.read(into: buffer)
            guard let channels = buffer.floatChannelData else { return nil }
            for channel in 0..<Int(buffer.format.channelCount) {
                for index in 0..<Int(buffer.frameLength) { channels[channel][index] *= Float(gain) / 100 }
            }
            try write(buffer, to: target)
            return target
        } catch {
            try? FileManager.default.removeItem(at: target)
            return nil
        }
    }
    private static func write(_ buffer: AVAudioPCMBuffer, to path: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: buffer.format.sampleRate,
            AVNumberOfChannelsKey: Int(buffer.format.channelCount), AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
        ]
        let out = try AVAudioFile(forWriting: path, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try out.write(from: buffer)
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
    /// Import a local or downloaded audio file. Create PCM variants under Library/Sounds.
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
        guard buffer.frameLength > 0 else { throw AlarmEngineError.scheduleFailed(String(localized: "音訊內容無效。", table: "Errors")) }
        let item = ImportedAlarmSound(id: UUID(), name: name ?? url.deletingPathExtension().lastPathComponent)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let full = directory.appendingPathComponent("sta-import-\(item.id.uuidString)-100.caf")
        let metadata = directory.appendingPathComponent("\(item.id.uuidString).json")
        do {
            try write(buffer, to: full)
            try JSONEncoder().encode(item).write(to: metadata, options: .atomic)
            return item
        } catch {
            for path in [full, metadata] { try? FileManager.default.removeItem(at: path) }
            throw error
        }
    }
}
