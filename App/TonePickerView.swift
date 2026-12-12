import SwiftUI
import AVFoundation
import StrawTrueAlarmCore

struct TonePickerView: View {
    @Binding var selection: AlarmTone
    @Binding var volume: Int?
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
                            if tone == .system { volume = nil }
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
            Section("音量") {
                Toggle("使用 iOS 音量", isOn: Binding(get: { volume == nil }, set: { useSystem in
                    stop()
                    if useSystem { volume = nil }
                    else if selection != .system { volume = 80 }
                })).disabled(selection == .system)
                if let gain = volume, selection != .system {
                    HStack {
                        Image(systemName: "speaker.fill")
                        Slider(value: Binding(get: { Double(gain) }, set: { volume = Int($0); stop() }), in: 10...100, step: 10)
                        Text("\(gain)%").monospacedDigit().frame(width: 48)
                    }
                    Button("試聽目前音量", systemImage: "play.circle") { preview(selection) }
                }
                Text(selection == .system ? "系統預設鈴聲只能使用 iOS 音量；選擇內建鈴聲即可自訂相對音量。" : "相對音量可調 10–100%，實際最大音量仍由 iOS 控制。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Button("停止試聽", systemImage: "stop.circle") { stop() }
                if let previewError { Text(previewError).foregroundStyle(.orange).font(.caption) }
                Text("系統預設音效不提供試聽。試聽使用所選音訊，播放音量仍受裝置媒體音量影響。").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("鬧鐘鈴聲")
            .onDisappear { stop() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { stop() } }
    }
    private func preview(_ tone: AlarmTone) {
        stop()
        previewError = nil
        let spec = AlarmSpec(hour: 0, minute: 0, tone: tone, volumePercent: volume)
        guard let name = spec.soundFilename, let url = Bundle.main.url(forResource: name, withExtension: nil) else {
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
