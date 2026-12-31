import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LoomShotWidgetBundle: WidgetBundle {
    var body: some Widget {
        LoomLiveActivityWidget()
    }
}

private func progressValue(_ state: LoomActivityAttributes.ContentState) -> Double {
    guard state.total > 0 else { return 0 }
    if state.phase != "running" { return 1 }
    return max(0, min(1, Double(state.processed) / Double(state.total)))
}

private func phaseIcon(_ phase: String) -> String {
    switch phase {
    case "done": return "checkmark.circle.fill"
    case "failed": return "exclamationmark.triangle.fill"
    default: return "square.stack.3d.up.fill"
    }
}

struct LoomLockScreenView: View {
    let state: LoomActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: phaseIcon(state.phase))
                .font(.title2)
                .foregroundStyle(state.phase == "done" ? Color.green : (state.phase == "failed" ? Color.yellow : Color.orange))
            VStack(alignment: .leading, spacing: 4) {
                Text("LoomShot")
                    .font(.headline)
                Text(state.message)
                    .font(.caption)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                if state.phase == "running" {
                    ProgressView(value: progressValue(state))
                        .tint(.orange)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
    }
}

struct LoomLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LoomActivityAttributes.self) { context in
            LoomLockScreenView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.stack.3d.up.fill")
                            .foregroundStyle(.orange)
                        Text("LoomShot")
                            .font(.caption.bold())
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(state.phase == "running" ? "拼接中" : (state.phase == "done" ? "已完成" : "待处理"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.center) {
                    ProgressView(value: progressValue(state))
                        .tint(.orange)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(state.message)
                        .font(.footnote)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: "square.stack.3d.up.fill")
                    .foregroundStyle(.orange)
            } compactTrailing: {
                if state.phase == "running" {
                    ProgressView()
                        .scaleEffect(0.65)
                        .frame(width: 22, height: 22)
                } else {
                    Image(systemName: phaseIcon(state.phase))
                        .foregroundStyle(state.phase == "done" ? .green : .yellow)
                }
            } minimal: {
                Image(systemName: "square.stack.3d.up.fill")
                    .foregroundStyle(.orange)
            }
            .widgetURL(URL(string: "loomshot://current"))
            .keylineTint(.orange)
        }
    }
}
