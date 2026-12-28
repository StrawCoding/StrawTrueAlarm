import SwiftUI
import Foundation
import StrawTrueAlarmCore
import YouTubeKit

/// Only allow redirects within YouTube's HTTPS media CDN for extracted streams.
private final class AudioDownloadRedirects: NSObject, URLSessionTaskDelegate {
    let youtube: Bool
    init(youtube: Bool) { self.youtube = youtube }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              !youtube || LocalOnlineAudio.isMediaURL(url) else {
            completionHandler(nil); return
        }
        completionHandler(request)
    }
}

private enum LocalOnlineAudio {
    static func isMediaURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil else { return false }
        return host == "googlevideo.com" || host.hasSuffix(".googlevideo.com")
    }

    /// No remote fallback, no account cookies, no credentials or third-party conversion endpoint.
    static func resolve(_ id: String) async throws -> URL {
        let streams = try await YouTube(videoID: id, methods: [.local]).streams
        try Task.checkCancellation()
        guard let stream = streams.filterAudioOnly().filter({ $0.fileExtension == .m4a && $0.isNativelyPlayable })
            .highestAudioBitrateStream(), isMediaURL(stream.url) else {
            throw AlarmEngineError.scheduleFailed(String(localized: "online_no_stream"))
        }
        return stream.url
    }

    /// Stream to disk in chunks rather than keeping an entire song in memory.
    /// The same explicit size limit applies even if Content-Length is absent.
    static func download(_ url: URL, youtube: Bool) async throws -> URL {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 240
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration, delegate: AudioDownloadRedirects(youtube: youtube), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw AlarmEngineError.scheduleFailed(String(localized: "online_http_error"))
        }
        let mime = (response.mimeType ?? "").lowercased()
        let ext: String
        if youtube && (mime == "audio/mp4" || mime == "audio/x-m4a" || mime == "application/octet-stream") { ext = "m4a" }
        else if mime == "audio/mpeg" || mime == "audio/mp3" { ext = "mp3" }
        else if ["audio/wav", "audio/x-wav", "audio/wave"].contains(mime) { ext = "wav" }
        else if ["audio/mp4", "audio/x-m4a", "audio/m4a"].contains(mime) { ext = "m4a" }
        else if mime == "audio/aac" { ext = "aac" }
        else if mime == "audio/x-caf" { ext = "caf" }
        else if mime == "application/octet-stream", ["mp3", "wav", "m4a", "aac", "caf"].contains(url.pathExtension.lowercased()) {
            ext = url.pathExtension.lowercased()
        } else {
            throw AlarmEngineError.scheduleFailed(String(localized: "online_not_audio"))
        }
        let limit = (youtube ? 64 : 12) * 1024 * 1024
        guard response.expectedContentLength <= Int64(limit) else {
            throw AlarmEngineError.scheduleFailed(String(localized: "online_local_limit"))
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var completed = false
        defer { if !completed { try? FileManager.default.removeItem(at: file) } }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        var chunk = Data()
        chunk.reserveCapacity(65536)
        var total = 0
        for try await byte in bytes {
            guard total < limit else { throw AlarmEngineError.scheduleFailed(String(localized: "online_local_limit")) }
            chunk.append(byte)
            total += 1
            if chunk.count >= 65536 {
                try Task.checkCancellation()
                try handle.write(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
            }
        }
        try Task.checkCancellation()
        guard total > 0, response.expectedContentLength < 0 || Int64(total) == response.expectedContentLength else {
            throw AlarmEngineError.scheduleFailed(String(localized: "online_http_error"))
        }
        try handle.write(contentsOf: chunk)
        try handle.synchronize()
        completed = true
        return file
    }
}

struct OnlineSoundImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var title = ""
    @State private var start = 0
    @State private var authorized = false
    @State private var busy = false
    @State private var processing = false
    @State private var failure: String?
    @State private var stage = "online_resolving"
    @State private var job: Task<Void, Never>?
    let onImport: (ImportedAlarmSound) -> Void

    private var source: URL? { OnlineSoundSource.httpsURL(link) }
    private var video: String? { OnlineSoundSource.videoID(link) }
    private var isYouTube: Bool { source.map(OnlineSoundSource.isYouTubeHost) ?? false }
    private var valid: Bool { source != nil && authorized && (!isYouTube || video != nil) }

    var body: some View {
        NavigationStack {
            Form {
                Section("youtube_import") {
                    TextField("online_link", text: $link)
                        .keyboardType(.URL).textContentType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("online_name", text: $title)
                    Stepper(value: $start, in: 0...3600, step: 5) {
                        Text("online_start \(start)")
                    }
                    Text("online_clip_help").font(.footnote).foregroundStyle(.secondary)
                    Text("online_local_help").font(.footnote).foregroundStyle(.secondary)
                }.disabled(busy)
                Section {
                    Toggle("online_authorized", isOn: $authorized).disabled(busy)
                    Button {
                        busy = true
                        failure = nil
                        job = Task { await fetch() }
                    } label: {
                        if busy { HStack { ProgressView(); Text(LocalizedStringKey(stage)) } }
                        else { Label("online_download", systemImage: "arrow.down.circle.fill") }
                    }.disabled(!valid || busy)
                    if busy && !processing {
                        Button("取消", role: .cancel) { job?.cancel() }
                    }
                    if let failure { Text(failure).foregroundStyle(.orange).font(.footnote) }
                }
            }
            .navigationTitle("youtube_import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { job?.cancel(); dismiss() }.disabled(processing)
                }
            }
            .interactiveDismissDisabled(busy)
            .onDisappear { if !processing { job?.cancel() } }
        }
    }

    @MainActor
    private func fetch() async {
        defer { busy = false; processing = false; job = nil }
        guard let source, valid else { return }
        let capturedName = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let capturedStart = start
        let fromYouTube = isYouTube
        let id = video
        do {
            stage = "online_resolving"
            let media: URL
            if fromYouTube, let id { media = try await LocalOnlineAudio.resolve(id) }
            else { media = source }
            try Task.checkCancellation()
            stage = "online_downloading"
            let file = try await LocalOnlineAudio.download(media, youtube: fromYouTube)
            defer { try? FileManager.default.removeItem(at: file) }
            try Task.checkCancellation()
            let name = capturedName.isEmpty ? (fromYouTube ? "YouTube \(id ?? "")" : source.deletingPathExtension().lastPathComponent) : capturedName
            // Once committing the CAF variants, avoid cancellation leaving a partially imported sound.
            processing = true
            stage = "online_converting"
            let item = try await Task.detached(priority: .userInitiated) {
                try AlarmSoundLibrary.importFile(file, name: name.isEmpty ? "Audio" : String(name.prefix(100)),
                                                 trimToLimit: true, startSeconds: capturedStart)
            }.value
            onImport(item)
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
