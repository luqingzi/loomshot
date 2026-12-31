import AppIntents
import Foundation

/// 「一键长截图」入口：桌面小组件 / 锁屏 / 控制中心 / 操作按钮共用。
/// 作用：打开 App 并通知 App 立刻把新截图拼成长图。
struct OpenLoomShotIntent: AppIntent {
    static var title: LocalizedStringResource = "一键长截图"
    static var description = IntentDescription("打开 LoomShot，并立刻把新截图拼成长图。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // App 进入前台后会读取这个标记，并立即开始拼接。
        UserDefaults.standard.set(true, forKey: "state.forceRunOnce")
        return .result(dialog: IntentDialog("正在打开 LoomShot…"))
    }
}
