import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import StrawTrueAlarmCore

struct TonePickerView: View {
    @Binding var alarm: AlarmSpec
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVAudioPlayer?
    @State private var previewError: String?
    @State private var importing = false
    @State private var importingURL = false
    @State private var library: [ImportedAlarmSound] = []
    @State private var working = false
    @State private var deleting: ImportedAlarmSound?
    @EnvironmentObject private var model: AppModel
    private var canAdjust: Bool { alarm.importedSoundID != nil || alarm.selectedTone != .system }

    var body: some View {
        List {
            ForEach(AlarmToneCategory.allCases, id: \.self) { category in
                Section {
                    ForEach(category.tones, id: \.self) { tone in
                        toneRow(tone)
                    }
                } header: {
                    Text(category.title)
                }
            }
            Section("我的鈴聲") {
                Button("從檔案匯入", systemImage: "square.and.arrow.down") { stop(); importing = true }
                    .disabled(working)
                if working { HStack { ProgressView(); Text("正在處理音訊") } }
                Button("youtube_import", systemImage: "link") { stop(); importingURL = true }
                ForEach(library) { item in
                    HStack {
                        Button {
                            stop(); alarm.importedSoundID = item.id; alarm.importedSoundName = item.name
                        } label: {
                            HStack {
                                Text(item.name).foregroundStyle(.primary)
                                Spacer()
                                if alarm.importedSoundID == item.id { Image(systemName: "checkmark").foregroundStyle(AlarmTheme.accent) }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Button {
                            var draft = alarm; draft.importedSoundID = item.id; preview(draft)
                        } label: { Image(systemName: "play.circle").font(.title2) }.buttonStyle(.borderless)
                            .accessibilityLabel(Text("試聽 \(item.name)"))
                    }
                    .swipeActions { Button("刪除", role: .destructive) { stop(); deleting = item } }
                }
                Text("可匯入你有權使用的原版 Apple 鈴聲檔或其他音訊（29 秒內）。iOS 不開放直接讀取完整時鐘鈴聲庫。").font(.footnote).foregroundStyle(.secondary)
            }
            Section("音量") {
                Toggle("使用 iOS 音量", isOn: Binding(get: { alarm.volumePercent == nil }, set: { useSystem in
                    stop(); alarm.volumePercent = useSystem ? nil : 80
                })).disabled(!canAdjust)
                if let gain = alarm.effectiveVolume {
                    HStack {
                        Image(systemName: "speaker.fill")
                        Slider(value: Binding(get: { Double(gain) }, set: { alarm.volumePercent = Int($0); stop() }), in: 10...100, step: 10)
                        Text("\(gain)%").monospacedDigit().frame(width: 48)
                    }
                }
                if canAdjust { Button("試聽目前鈴聲", systemImage: "play.circle") { preview(alarm) } }
                Text("獨立音量為相對音訊振幅，最大音量由 iOS 控制。").font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Button("停止試聽", systemImage: "stop.circle") { stop() }
                if let previewError { Text(previewError).foregroundStyle(.orange).font(.caption) }
            }
        }.navigationTitle("鬧鐘鈴聲")
        .onAppear { library = AlarmSoundLibrary.list() }
        .onDisappear { stop() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { stop() } }
        .sheet(isPresented: $importingURL) {
            OnlineSoundImportView { item in
                library = AlarmSoundLibrary.list()
                alarm.importedSoundID = item.id
                alarm.importedSoundName = item.name
                previewError = nil
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            guard case .success(let url) = result else {
                if case .failure(let error) = result { previewError = error.localizedDescription }
                return
            }
            working = true
            Task {
                defer { working = false }
                do {
                    let item = try await Task.detached(priority: .userInitiated) {
                        try AlarmSoundLibrary.importFile(url)
                    }.value
                    library = AlarmSoundLibrary.list()
                    alarm.importedSoundID = item.id; alarm.importedSoundName = item.name
                    previewError = nil
                } catch { previewError = error.localizedDescription }
            }
        }
        .confirmationDialog("刪除鈴聲？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { item in
            Button("刪除", role: .destructive) {
                Task {
                    if alarm.importedSoundID == item.id {
                        alarm.importedSoundID = nil; alarm.importedSoundName = nil
                        alarm.tone = .system; alarm.volumePercent = nil
                    }
                    await model.removeImportedSound(item.id)
                    AlarmSoundLibrary.delete(item.id)
                    library = AlarmSoundLibrary.list()
                }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("使用這個鈴聲的鬧鐘會改用系統預設。") }
    }
    private func toneRow(_ tone: AlarmTone) -> some View {
        HStack {
            Button {
                stop()
                alarm.tone = tone
                alarm.importedSoundID = nil
                alarm.importedSoundName = nil
                if tone == .system { alarm.volumePercent = nil }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tone.title).foregroundStyle(.primary)
                        Text(tone.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if alarm.importedSoundID == nil && alarm.selectedTone == tone {
                        Image(systemName: "checkmark").foregroundStyle(AlarmTheme.accent)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if tone.filename != nil {
                Button {
                    preview(AlarmSpec(hour: 0, minute: 0, tone: tone, volumePercent: alarm.volumePercent))
                } label: {
                    Image(systemName: "play.circle").font(.title2)
                }.buttonStyle(.borderless)
                    .accessibilityLabel(Text("試聽 \(tone.title)"))
            }
        }
    }

    private func preview(_ spec: AlarmSpec) {
        stop(); previewError = nil
        guard let name = spec.soundFilename, let url = AlarmSoundLibrary.url(for: name) else {
            previewError = String(localized: "找不到鈴聲資源。"); return
        }
        do {
            // Preview must be audible with the silent switch on, as an alarm would be.
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            let next = try AVAudioPlayer(contentsOf: url)
            player = next
            if !next.play() { previewError = String(localized: "無法試聽鈴聲。") }
        } catch { previewError = error.localizedDescription }
    }
    private func stop() {
        guard player != nil else { return }
        player?.stop(); player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
