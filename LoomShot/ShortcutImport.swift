import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// .shortcut 的 UTType（系统未必有内置声明，取不到就退回 .data）。
let shortcutUTType: UTType = UTType(filenameExtension: "shortcut") ?? .data

/// 把打包在 App 里的快捷指令文件导出给「文件」App（备用）。
struct ShortcutFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [shortcutUTType] }

    var data: Data
    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// 「下载快捷指令」的统一入口。
///
/// iOS 的 shortcuts://import-shortcut 只接受 iCloud 分享链接（icloud.com/shortcuts/…），
/// 指向任意 https 的 .shortcut 一律报「提供的快捷指令 URL 无效」。所以改走本地文件：
/// 把 App 自带、已签名、内置「截屏时」触发器的 .shortcut 放进 Documents——
/// Info.plist 开了 UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace，
/// 所以它在「文件」App 的 我的 iPhone → LoomShot 里直接能看到。
/// 用户点一下这个文件 → 快捷指令弹出导入页 → 点「添加快捷指令」。
@MainActor
final class ShortcutImportModel: ObservableObject {

    @Published var busy = false
    @Published var infoTitle: String?
    @Published var infoMessage: String?
    @Published var offerFilesApp = false

    /// 本次点按钮后是否离开过 App（用来判断是不是真的跳到了「快捷指令」/「文件」）。
    private var didLeave = false
    private var bgObserver: NSObjectProtocol?

    init() {
        bgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.didLeave = true }
        }
    }

    deinit {
        if let o = bgObserver { NotificationCenter.default.removeObserver(o) }
    }

    /// 「文件」App 里可见的快捷指令文件位置：我的 iPhone → LoomShot。
    static var documentURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LoomShot 一键长截图.shortcut")
    }

    static let filesHint = "打开「文件」App → 我的 iPhone → LoomShot → 点一下「LoomShot 一键长截图.shortcut」→ 点「添加快捷指令」。"

    /// 把包里自带的已签名快捷指令复制到 Documents（内容不同才覆盖），返回文件位置。
    @discardableResult
    static func installBundledShortcut() -> URL? {
        guard let dst = documentURL else { return nil }
        var src: URL? = LoomShortcutLink.bundledFileURL
        if src == nil {
            src = Bundle.main.url(forResource: "LoomShot-Auto", withExtension: "shortcut")
                ?? Bundle.main.url(forResource: "LoomShot 一键长截图", withExtension: "shortcut")
        }
        guard let src, let srcData = try? Data(contentsOf: src) else {
            return FileManager.default.fileExists(atPath: dst.path) ? dst : nil
        }
        let dstData = try? Data(contentsOf: dst)
        if srcData != dstData {
            try? FileManager.default.removeItem(at: dst)
            do { try FileManager.default.copyItem(at: src, to: dst) } catch { return nil }
        }
        return dst
    }

    /// 点「下载快捷指令」：先装好文件，再试着直接交给「快捷指令」App；
    /// 如果系统不让我们直接打开，就弹提示，让用户去「文件」里点（带一键打开「文件」按钮）。
    func begin() {
        guard let file = Self.installBundledShortcut() else {
            infoTitle = "没有找到快捷指令文件"
            infoMessage = "这个安装包里没有自带快捷指令文件。"
            offerFilesApp = false
            return
        }
        didLeave = false
        UIApplication.shared.open(file, options: [:]) { [weak self] ok in
            Task { @MainActor in
                guard let self else { return }
                if !ok {
                    self.infoTitle = "快捷指令已存到「文件」"
                    self.infoMessage = Self.filesHint
                    self.offerFilesApp = true
                }
            }
        }
        // 兜底：1.2 秒后如果 App 还在前台、也没跳走过，说明系统没把文件交给「快捷指令」，
        // 直接告诉用户文件在「文件」App 的哪里。
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else { return }
            if self.infoTitle == nil && !self.didLeave && UIApplication.shared.applicationState == .active {
                self.pointToFiles()
            }
        }
    }

    /// 再问一句要不要去「文件」里点它（用户点开在线导入等其它入口时可复用）。
    func pointToFiles() {
        infoTitle = "快捷指令已存到「文件」"
        infoMessage = Self.filesHint
        offerFilesApp = true
    }

    /// 打开「文件」App，尽量直接跳到 我的 iPhone → LoomShot 这个目录。
    func openFilesApp() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        if let dir, let u = URL(string: "shareddocuments://\(dir.path)") {
            UIApplication.shared.open(u) { ok in
                if !ok, let v = URL(string: "shareddocuments://") {
                    UIApplication.shared.open(v)
                }
            }
            return
        }
        if let u = URL(string: "shareddocuments://") {
            UIApplication.shared.open(u)
        }
    }
}
