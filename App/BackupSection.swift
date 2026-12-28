import SwiftUI
import UniformTypeIdentifiers
import StrawTrueAlarmCore

private struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { .init(regularFileWithContents: data) }
}

struct BackupSection: View {
    @EnvironmentObject private var model: AppModel
    @State private var document: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: SyncSnapshot?
    @State private var message: String?

    var body: some View {
        Section {
            Button("匯出鬧鐘", systemImage: "square.and.arrow.up") {
                do {
                    document = BackupDocument(data: try AlarmBackup.encode(model.syncSnapshot))
                    message = nil
                    exporting = true
                } catch { message = error.localizedDescription }
            }
            Button("匯入鬧鐘", systemImage: "square.and.arrow.down") { importing = true }
                .disabled(model.isBusy)
            if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("匯出與匯入")
        } footer: {
            Text("包含鬧鐘與群組，不含匯入的鈴聲檔。")
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "StrawTrueAlarm-backup") { result in
            if case .failure(let error) = result { message = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= AlarmBackup.maxBytes else { throw AlarmBackup.Invalid() }
                pending = try AlarmBackup.decode(Data(contentsOf: url))
                message = nil
            } catch is AlarmBackup.Invalid {
                message = String(localized: "這不是有效的鬧鐘備份檔。")
            } catch { message = error.localizedDescription }
        }
        .confirmationDialog("匯入鬧鐘？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button("匯入") {
                guard let backup = pending else { return }
                pending = nil
                Task {
                    guard let failed = await model.applySync(AlarmBackup.restoring(backup, onto: model.syncSnapshot)) else {
                        message = String(localized: "匯入失敗，請再試一次。"); return
                    }
                    var lines = [String(localized: "匯入完成：\(backup.alarms.count) 個鬧鐘")]
                    if !failed.isEmpty {
                        lines.append(String(localized: "以下 \(failed.count) 個鬧鐘沒有排程成功，不會響："))
                        lines += failed
                    }
                    message = lines.joined(separator: "\n")
                }
            }
            Button("取消", role: .cancel) { pending = nil }
        } message: {
            Text("相同的鬧鐘會以檔案內容覆蓋，其他鬧鐘保留。")
        }
    }
}
