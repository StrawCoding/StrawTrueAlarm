import SwiftUI
import AVFoundation
import StrawTrueAlarmCore

struct TonePickerView: View {
    @Binding var selection: AlarmTone
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVAudioPlayer?
    @State private var previewError: String?
    var body: some View {
        List {
            Section("選擇鈴聲") {
                ForEach(AlarmTone.allCases, id: \.self) { tone in
                    HStack {
                        Button {
                            selection = tone
                            stop()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tone.title).foregroundStyle(.primary)
                                    Text(tone.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selection == tone { Image(systemName: "checkmark").foregroundStyle(AlarmTheme.accent) }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if tone.filename != nil {
                            Button { preview(tone) } label: {
                                Image(systemName: "play.circle").font(.title2)
                            }.buttonStyle(.borderless).accessibilityLabel("試聽\(tone.title)")
                        }
                    }
                }
            }
            Section {
                Button("停止試聽", systemImage: "stop.circle") { stop() }
                if let previewError { Text(previewError).foregroundStyle(.orange).font(.caption) }
                Text("系統預設音效不提供試聽。自訂內建鈴聲由 App 音訊資源提供；實際響鈴音量由 iOS 管理。").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("鬧鐘鈴聲")
            .onDisappear { stop() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { stop() } }
    }
    private func preview(_ tone: AlarmTone) {
        stop()
        previewError = nil
        guard let name = tone.filename, let url = Bundle.main.url(forResource: name, withExtension: nil) else {
            previewError = "找不到鈴聲資源。"; return
        }
        do {
            let next = try AVAudioPlayer(contentsOf: url)
            player = next
            if !next.play() { previewError = "無法試聽鈴聲。" }
        } catch { previewError = error.localizedDescription }
    }
    private func stop() { player?.stop(); player = nil }
}
