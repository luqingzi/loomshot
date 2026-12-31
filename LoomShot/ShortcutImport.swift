import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// .shortcut 的 UTType（系统未必有内置声明，取不到就退回 .data）。
let shortcutUTType: UTType = UTType(filenameExtension: "shortcut") ?? .data

/// 把打包在 App 里的快捷指令文件导出给「文件」App。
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

/// 「下载快捷指令」的统一入口：
/// 1) 先按线路顺序探测，找到能真正下载到签名文件的地址，再交给 shortcuts://import-shortcut；
/// 2) 全部线路不通（例如没挂梯子时 raw.githubusercontent.com 被墙）→ 本地导入：
///    先直接让「快捷指令」App 打开 App 包里自带的 .shortcut，不行再导出到「文件」。
@MainActor
final class ShortcutImportModel: ObservableObject {

    @Published var busy = false
    @Published var fallbackPrompt = false
    @Published var exporterPresented = false
    @Published var exportDoc: ShortcutFileDocument?
    @Published var infoTitle: String?
    @Published var infoMessage: String?

    func begin(open: @escaping (URL) -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            let remote = await LoomShortcutLink.resolveReachableURL()
            busy = false
            if let remote, let u = LoomShortcutLink.importURL(remote: remote) {
                open(u)
            } else {
                fallbackPrompt = true
            }
        }
    }

    func useLocalFile() {
        guard let file = LoomShortcutLink.bundledFileURL else {
            infoTitle = "没有本地文件"
            infoMessage = "这个安装包里没有自带快捷指令文件。"
            return
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("LoomShot 一键长截图.shortcut")
        try? FileManager.default.removeItem(at: tmp)
        do {
            try FileManager.default.copyItem(at: file, to: tmp)
        } catch {
            exportData(Data(), from: file)
            return
        }
        let url = tmp
        UIApplication.shared.open(url, options: [:]) { [weak self] ok in
            Task { @MainActor in
                guard let self else { return }
                if !ok {
                    self.exportData(Data(), from: url)
                }
            }
        }
    }

    private func exportData(_ data: Data, from url: URL) {
        let d = (try? Data(contentsOf: url)) ?? data
        exportDoc = ShortcutFileDocument(data: d)
        exporterPresented = true
    }

    func exportFinished(_ result: Result<URL, Error>) {
        switch result {
        case .success:
            infoTitle = "已保存到「文件」"
            infoMessage = "打开「文件」App，点一下「LoomShot 一键长截图.shortcut」→ 点「添加快捷指令」，再回到 LoomShot 继续下一步。"
        case .failure(let e):
            if (e as NSError).code == NSUserCancelledError { return }
            infoTitle = "保存失败"
            infoMessage = e.localizedDescription
        }
    }
}
