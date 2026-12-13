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
                    }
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
            do {
                let item = try AlarmSoundLibrary.importFile(result.get())
                library = AlarmSoundLibrary.list()
                alarm.importedSoundID = item.id; alarm.importedSoundName = item.name
                previewError = nil
            } catch { previewError = error.localizedDescription }
        }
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
                    .accessibilityLabel(Text("試聽目前鈴聲"))
            }
        }
    }

    private func preview(_ spec: AlarmSpec) {
        stop(); previewError = nil
        guard let name = spec.soundFilename, let url = AlarmSoundLibrary.url(for: name) else {
            previewError = String(localized: "找不到鈴聲資源。"); return
        }
        do {
            let next = try AVAudioPlayer(contentsOf: url)
            player = next
            if !next.play() { previewError = String(localized: "無法試聽鈴聲。") }
        } catch { previewError = error.localizedDescription }
    }
    private func stop() { player?.stop(); player = nil }
}
