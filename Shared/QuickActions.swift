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
    /// 国内能直连的线路排前面：jsDelivr 各节点 → GitHub 代理 → raw（国内通常打不开）。
    static let mirrorURLs: [String] = [
        "https://cdn.jsdelivr.net/gh/luqingzi/loomshot@main/shortcuts/LoomShot-Auto.shortcut",
        "https://fastly.jsdelivr.net/gh/luqingzi/loomshot@main/shortcuts/LoomShot-Auto.shortcut",
        "https://gcore.jsdelivr.net/gh/luqingzi/loomshot@main/shortcuts/LoomShot-Auto.shortcut",
        "https://gh-proxy.com/https://raw.githubusercontent.com/luqingzi/loomshot/main/shortcuts/LoomShot-Auto.shortcut",
        "https://ghproxy.net/https://raw.githubusercontent.com/luqingzi/loomshot/main/shortcuts/LoomShot-Auto.shortcut",
        "https://raw.githubusercontent.com/luqingzi/loomshot/main/shortcuts/LoomShot-Auto.shortcut",
    ]
    static let shortcutName = "LoomShot 一键长截图"

    /// 一键导入：shortcuts://import-shortcut?url=...&name=...
    /// 手动按 RFC 3986 未保留字符做百分号编码，避免 URLComponents 在 query 里漏编码 & = 之类。
    static func importURL(remote: String) -> URL? {
        let u = enc(remote)
        let n = enc(shortcutName)
        return URL(string: "shortcuts://import-shortcut?url=\(u)&name=\(n)")
    }

    /// App 包里自带的那份已签名快捷指令（离线兜底）。
    static var bundledFileURL: URL? {
        Bundle.main.url(forResource: "LoomShot-Auto", withExtension: "shortcut")
    }

    /// 依次探测线路：真的能下到签名快捷指令（AEA1 / bplist）才算通。
    static func resolveReachableURL() async -> String? {
        for c in mirrorURLs {
            if await probe(c) { return c }
        }
        return nil
    }

    private static func probe(_ s: String) async -> Bool {
        guard let url = URL(string: s) else { return false }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 10
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200, data.count > 16 else { return false }
            let head = data.prefix(8)
            if head.starts(with: Data("AEA1".utf8)) { return true }
            if head.starts(with: Data("bplist00".utf8)) { return true }
            return false
        } catch {
            return false
        }
    }

    private static func enc(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}
