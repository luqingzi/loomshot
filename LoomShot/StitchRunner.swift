import Foundation
import Photos
import UIKit

/// 自动拼接流程的总调度：读截图 → 拼接 → 输出（相册 / 剪贴板 / 删除原图）→ 历史 / 草稿。
@MainActor
enum StitchRunner {

    struct Outcome {
        var record: ResultRecord? = nil
        var draft: DraftRecord? = nil
        var message: String = ""
        var stitched: Bool = false
        var noNew: Bool = false
        var needManual: Bool = false
    }

    static var isRunning = false

    // MARK: - 自动路径（快捷指令 / 首页按钮）

    static func runAuto(fromIntent: Bool = false) async -> Outcome {
        if isRunning { return Outcome(message: "正在拼接中，请稍候…") }
        isRunning = true
        defer { isRunning = false }

        NotificationService.requestAuthorizationIfNeeded()

        let status = await PhotoService.requestAccess()
        guard status == .authorized || status == .limited else {
            let msg = "没有相册访问权限。请到 设置 → LoomShot → 照片 中允许访问。"
            Pref.lastStatus = msg
            return Outcome(message: msg)
        }

        let cutoff = Pref.cutoff
        var assets = PhotoService.screenshots(since: cutoff)
        if assets.isEmpty {
            let msg = "没有新的截图。"
            Pref.lastStatus = msg
            return Outcome(message: msg, noNew: true)
        }
        if assets.count < 2 {
            let msg = "只有 1 张新截图，至少需要 2 张。"
            Pref.lastStatus = msg
            return Outcome(message: msg)
        }
        if assets.count > 60 { assets = Array(assets.suffix(60)) }

        let fmt = Pref.format
        let quality = Pref.quality
        StitchActivityManager.shared.start(total: assets.count, message: "可继续截图，自动续拼")

        let providers: [ShotProvider] = assets.map { asset in
            ShotProvider(id: asset.localIdentifier, load: { PhotoService.loadCGImage(asset: asset) })
        }

        do {
            let res = try await Task.detached(priority: .userInitiated) {
                try StitchEngine.run(providers: providers, format: fmt, quality: quality, maxCount: 60) { done, total in
                    Task { @MainActor in
                        StitchActivityManager.shared.update(processed: min(done, total), total: max(total, 1), message: "可继续截图，自动续拼")
                    }
                }
            }.value

            let consumedCount = max(1, min(res.consumed, assets.count))
            let nextCutoff = (assets[consumedCount - 1].creationDate ?? Date()).addingTimeInterval(0.001)

            guard let rec = res.record else {
                // 这批截图里没有能对齐的重叠（比如不相关的截图），跳过它们
                Pref.cutoff = nextCutoff
                Pref.lastStatus = res.message
                StitchActivityManager.shared.finish(phase: "failed", message: "没有可拼接的截图", total: assets.count)
                if Pref.manualNotify {
                    NotificationService.notify(title: "没有找到可拼接的截图", body: res.message)
                }
                return Outcome(message: res.message)
            }

            let recData = (try? Data(contentsOf: LoomStore.imageURL(rec))) ?? Data()

            var actions: [String] = []
            var savedToPhotos = false
            var copied = false
            if Pref.savePhotos {
                savedToPhotos = await PhotoService.saveImageData(recData, format: fmt)
                if savedToPhotos { actions.append("已保存到相册") }
            }
            if Pref.copyClipboard {
                ClipboardService.copyImageData(recData, format: fmt)
                copied = true
                actions.append("已复制到剪贴板")
            }
            var msg = "长图" + (actions.isEmpty ? "已生成。" : actions.joined(separator: "并") + "。")
            if res.leftover > 0 { msg += "另有 \(res.leftover) 张没有重叠。" }
            Pref.lastStatus = msg
            Pref.cutoff = nextCutoff
            LoomStore.clearDraft()

            if Pref.deleteOriginals && (savedToPhotos || copied) && !fromIntent {
                // v1.3.3：绝不由快捷指令「删除照片」（相册筛选条件不可靠，曾误删整个相册）。
                // 只在 App 内运行且用户明确开启「自动拼接后删除原图」时，由 App 删除这一批参与拼接的截图（系统会弹确认）。
                let used = Array(assets.prefix(consumedCount))
                if !used.isEmpty { await PhotoService.delete(assets: used) }
            }

            StitchActivityManager.shared.finish(phase: "done", message: msg + " \(rec.width)×\(rec.height)", total: assets.count)
            return Outcome(record: rec, message: msg, stitched: true)
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? "拼接失败：\(error.localizedDescription)"
            Pref.lastStatus = msg
            StitchActivityManager.shared.finish(phase: "failed", message: msg, total: assets.count)
            return Outcome(message: msg)
        }
    }

    // MARK: - 手动拼接（相册选图）

    /// 用用户选中的图片数据执行自动分析。
    static func analyze(images: [CGImage], ids: [String]) -> (plan: StitchPlan, width: Int, height: Int)? {
        guard images.count >= 2 else { return nil }
        let w0 = images[0].width
        let h0 = images[0].height
        var sigs: [FrameSig] = []
        for img in images {
            guard img.width == w0, img.height == h0, let s = StitchEngine.makeSig(img) else { return nil }
            sigs.append(s)
        }
        var aligns: [FrameAlignment?] = []
        for i in 0..<(sigs.count - 1) {
            aligns.append(StitchEngine.align(reference: sigs[i], next: sigs[i + 1]))
        }
        let bands = StitchEngine.stickyBands(sigs: sigs, aligns: aligns, start: 0, end: sigs.count - 1)
        let top = bands.top
        let bottom = bands.bottom
        let C = h0 - top - bottom
        guard C > 20 else { return nil }

        var kept: [Int] = [0]
        var offsets: [Int] = []
        for k in 1..<sigs.count {
            if let a = aligns[k - 1] {
                if a.offset <= C {
                    offsets.append(max(1, a.offset))
                    kept.append(k)
                } else {
                    offsets.append(-1)
                    kept.append(k)
                }
            } else if StitchEngine.isDuplicate(reference: sigs[k - 1], next: sigs[k]) {
                continue
            } else {
                offsets.append(-1)
                kept.append(k)
            }
        }
        let plan = StitchPlan(top: top, bottom: bottom, kept: kept, offsets: offsets)
        return (plan, w0, h0)
    }
}
