import Foundation
import AppIntents
import UniformTypeIdentifiers

enum LoomIntentError: LocalizedError {
    case noResult(String)

    var errorDescription: String? {
        switch self {
        case .noResult(let msg): return msg
        }
    }
}

/// 快捷指令动作：获取长截图。
/// 自动读取自上次处理以来新拍的连续截图，拼接成一张长图，并返回给快捷指令。
struct GetLongScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "获取长截图"
    static var description = IntentDescription("自动识别最近的连续截图，并把它们拼接成一张长图，返回拼接结果。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        // 连拍等待：等一小会儿，让紧接着的截图也进入本次处理。
        let wait = Pref.waitSeconds
        if wait > 0 {
            try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000)
        }

        let out = await StitchRunner.runAuto(fromIntent: true)

        if let rec = out.record, let file = makeFile(rec) {
            return .result(value: file, dialog: IntentDialog("\(out.message)"))
        }

        // 没有新的长图：把最近一次的长图返回去，方便快捷指令继续往下做。
        if let last = LoomStore.loadRecords().last, let file = makeFile(last) {
            return .result(value: file, dialog: IntentDialog("\(out.message)"))
        }

        throw LoomIntentError.noResult(out.message)
    }

    private func makeFile(_ rec: ResultRecord) -> IntentFile? {
        guard let url = LoomStore.exportURL(rec) else { return nil }
        let isJpeg = rec.format.lowercased() == "jpg" || rec.format.lowercased() == "jpeg"
        return IntentFile(fileURL: url, filename: LoomStore.exportName(rec), type: isJpeg ? .jpeg : .png)
    }
}

struct LoomShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetLongScreenshotIntent(),
            phrases: [
                "用 \(.applicationName) 获取长截图",
                "用 \(.applicationName) 拼接长截图",
                "\(.applicationName) 长截图"
            ],
            shortTitle: "获取长截图",
            systemImageName: "square.stack.3d.up.fill"
        )
    }
}
