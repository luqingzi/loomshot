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

/// 随 App 发布的「已签名 + 自带截屏时自动化」快捷指令。
enum LoomShortcutLink {
    /// 仓库里那份已签名的 .shortcut（AEA1，signing_mode=anyone，任何人都能导入）。
    static let remoteURLString = "https://raw.githubusercontent.com/luqingzi/loomshot/main/shortcuts/LoomShot-Auto.shortcut"
    static let shortcutName = "LoomShot 一键长截图"

    /// 一键导入：shortcuts://import-shortcut?url=...&name=...
    /// 手动按 RFC 3986 未保留字符做百分号编码，避免 URLComponents 在 query 里漏编码 & = 之类。
    static var importURL: URL? {
        let u = enc(remoteURLString)
        let n = enc(shortcutName)
        return URL(string: "shortcuts://import-shortcut?url=\(u)&name=\(n)")
    }

    private static func enc(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}
