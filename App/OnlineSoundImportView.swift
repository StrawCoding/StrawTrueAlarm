import SwiftUI
import Foundation
import StrawTrueAlarmCore

private final class NoDownloadRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct OnlineSoundImportView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("sta.audio.converter.endpoint") private var endpoint = ""
    @State private var link = ""
    @State private var title = ""
    @State private var token = ""
    @State private var start = 0
    @State private var authorized = false
    @State private var busy = false
    @State private var failure: String?
    @State private var job: Task<Void, Never>?
    let onImport: (ImportedAlarmSound) -> Void

    private var source: URL? { OnlineSoundSource.httpsURL(link) }
    private var video: String? { OnlineSoundSource.videoID(link) }
    private var needsServer: Bool { source.map(OnlineSoundSource.isYouTubeHost) ?? false }
    private var valid: Bool {
        guard source != nil, authorized else { return false }
        return !needsServer || (video != nil && OnlineSoundSource.httpsURL(endpoint) != nil && !token.isEmpty)
    }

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
                }
                if needsServer {
                    Section("online_server") {
                        TextField("https://example.com/v1/clip", text: $endpoint)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("online_token", text: $token)
                            .textContentType(.password)
                        Text("online_server_help").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Toggle("online_authorized", isOn: $authorized)
                    Button {
                        busy = true
                        failure = nil
                        job = Task { await fetch() }
                    } label: {
                        if busy { ProgressView() }
                        else { Label("online_download", systemImage: "arrow.down.circle.fill") }
                    }.disabled(!valid || busy)
                    if busy {
                        Button("取消", role: .cancel) { job?.cancel() }
                    }
                    if let failure { Text(failure).foregroundStyle(.orange).font(.footnote) }
                }
            }
            .navigationTitle("youtube_import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { job?.cancel(); dismiss() }
                }
            }
            .interactiveDismissDisabled(busy)
            .onDisappear { job?.cancel() }
        }
    }

    @MainActor
    private func fetch() async {
        defer { busy = false; job = nil }
        guard let source, valid else { return }
        let capturedName = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let capturedStart = start
        let isVideo = needsServer
        let request: URLRequest
        if isVideo {
            guard let video, let url = OnlineSoundSource.httpsURL(endpoint) else { return }
            var req = URLRequest(url: url, timeoutInterval: 180)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["video_id": video, "start": capturedStart, "authorized": true])
            request = req
        } else {
            request = URLRequest(url: source, timeoutInterval: 60)
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 180
        cfg.timeoutIntervalForResource = 210
        let session = URLSession(configuration: cfg, delegate: NoDownloadRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw AlarmEngineError.scheduleFailed(String(localized: "online_http_error"))
            }
            let mime = (response.mimeType ?? "").lowercased()
            guard mime.hasPrefix("audio/") || mime == "application/octet-stream" else {
                throw AlarmEngineError.scheduleFailed(String(localized: "online_not_audio"))
            }
            let limit = 12 * 1024 * 1024
            guard response.expectedContentLength <= Int64(limit) else {
                throw AlarmEngineError.scheduleFailed(String(localized: "online_too_large"))
            }
            var data = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard data.count < limit else { throw AlarmEngineError.scheduleFailed(String(localized: "online_too_large")) }
                data.append(byte)
            }
            try Task.checkCancellation()
            let ext: String
            if isVideo || mime == "audio/mpeg" { ext = "mp3" }
            else if ["audio/wav", "audio/x-wav"].contains(mime) { ext = "wav" }
            else if ["audio/mp4", "audio/x-m4a"].contains(mime) { ext = "m4a" }
            else if mime == "audio/aac" { ext = "aac" }
            else { ext = source.pathExtension.isEmpty ? "mp3" : String(source.pathExtension.prefix(8)) }
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
            defer { try? FileManager.default.removeItem(at: tmp) }
            try data.write(to: tmp, options: .atomic)
            let name = capturedName.isEmpty ? (isVideo ? "YouTube \(video ?? "")" : source.deletingPathExtension().lastPathComponent) : capturedName
            let item = try await Task.detached(priority: .userInitiated) {
                try AlarmSoundLibrary.importFile(tmp, name: name.isEmpty ? "Audio" : String(name.prefix(100)),
                                                 trimToLimit: true, startSeconds: isVideo ? 0 : capturedStart)
            }.value
            try Task.checkCancellation()
            onImport(item)
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
