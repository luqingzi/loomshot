import AppIntents
import SwiftUI
import WidgetKit

/// 控制中心 / 锁屏 / 操作按钮 的「一键长截图」控件（iOS 18+）。
struct LoomControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "LoomShotControl") {
            ControlWidgetButton(action: OpenLoomShotIntent()) {
                Label("一键长截图", systemImage: "square.stack.3d.up.fill")
            }
        }
        .displayName("一键长截图")
        .description("打开 LoomShot，并立刻把新截图拼成长图。")
    }
}
