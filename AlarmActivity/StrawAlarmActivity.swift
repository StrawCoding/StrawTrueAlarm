import SwiftUI
import WidgetKit
import ActivityKit
import AlarmKit
import StrawTrueAlarmCore

@main
struct StrawAlarmWidgetBundle: WidgetBundle {
    var body: some Widget { StrawAlarmActivity() }
}

struct StrawAlarmActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<StrawAlarmMetadata>.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "alarm.fill").font(.title2).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.attributes.metadata?.label ?? "鬧鐘").font(.headline)
                    Text("稍後提醒").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                countdown(context.state).font(.title2.monospacedDigit())
            }.padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "alarm.fill").foregroundStyle(.orange)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context.state).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.attributes.metadata?.label ?? "稍後提醒").lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: "alarm.fill").foregroundStyle(.orange)
            } compactTrailing: {
                countdown(context.state).monospacedDigit()
            } minimal: {
                Image(systemName: "alarm.fill").foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private func countdown(_ state: AlarmPresentationState) -> some View {
        switch state.mode {
        case .countdown(let countdown):
            Text(timerInterval: min(countdown.startDate, countdown.fireDate)...countdown.fireDate, countsDown: true)
        case .paused:
            Text("已暫停")
        case .alert:
            Text("響鈴")
        @unknown default:
            Text("鬧鐘")
        }
    }
}
