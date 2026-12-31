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

            let rec = res.record
            let recData = (try? Data(contentsOf: LoomStore.imageURL(rec))) ?? Data()

            if !res.autoOK {
                // 部分截图无法自动对齐 → 留草稿给手动拼接
                let draft = DraftRecord(id: UUID(), createdAt: Date(), assetIDs: res.plan.kept.map { assets[$0].localIdentifier },
                                        top: res.plan.top, bottom: res.plan.bottom, offsets: res.plan.offsets,
                                        sourceWidth: res.record.sourceWidth, sourceHeight: res.record.sourceHeight,
                                        note: "有 \(res.plan.offsets.filter { $0 < 0 }.count) 处未能自动对齐，请手动微调")
                LoomStore.saveDraft(draft)
                Pref.cutoff = (assets.last?.creationDate ?? Date()).addingTimeInterval(0.001)
                Pref.lastStatus = "有截图未能自动对齐，已保存为手动拼接草稿。"
                StitchActivityManager.shared.finish(phase: "failed", message: "需要手动对齐", total: assets.count)
                NotificationService.notify(title: "需要手动拼接", body: "有截图未能自动对齐，点开 LoomShot 手动微调。")
                return Outcome(record: rec, draft: draft, message: Pref.lastStatus, stitched: false, needManual: true)
            }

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
            let msg = "长图" + (actions.isEmpty ? "已生成。" : actions.joined(separator: "并") + "。")
            Pref.lastStatus = msg
            Pref.cutoff = (assets.last?.creationDate ?? Date()).addingTimeInterval(0.001)
            LoomStore.clearDraft()

            if Pref.deleteOriginals && (savedToPhotos || copied) {
                if fromIntent {
                    // 快捷指令触发：原截图放进「LoomShot 原图」相册，由快捷指令的「删除照片」动作删除
                    StitchActivityManager.shared.setPhase("deleting", message: "删除中…")
                    await PhotoService.addToPendingAlbum(assets)
                } else {
                    await PhotoService.delete(assets: assets)
                }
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
        var thumbs: [GrayThumb] = []
        let w0 = images.first?.width ?? 0
        let h0 = images.first?.height ?? 0
        for img in images {
            guard img.width == w0, img.height == h0, let t = StitchEngine.makeThumb(img) else { return nil }
            thumbs.append(t)
        }
        guard thumbs.count >= 2 else { return nil }
        let bands = StitchEngine.fixedBands(thumbs)
        let hThumb = thumbs[0].h
        let topPx = Int((Double(bands.top) * Double(h0) / Double(max(hThumb, 1))).rounded())
        let bottomPx = Int((Double(bands.bottom) * Double(h0) / Double(max(hThumb, 1))).rounded())
        let C = h0 - topPx - bottomPx
        guard C > 20 else { return nil }
        var kept: [Int] = [0]
        var offsets: [Int] = []
        for i in 1..<thumbs.count {
            guard let dThumb = StitchEngine.estimateDelta(prev: thumbs[i - 1], cur: thumbs[i], top: bands.top, bottom: bands.bottom) else {
                kept.append(i)
                offsets.append(-1)
                continue
            }
            if dThumb == 0 { continue }
            let ch = thumbs[i].h - bands.top - bands.bottom
            var d = Int((Double(dThumb) * Double(C) / Double(max(ch, 1))).rounded())
            d = max(1, min(d, C - 1))
            kept.append(i)
            offsets.append(d)
        }
        let plan = StitchPlan(top: topPx, bottom: bottomPx, kept: kept, offsets: offsets)
        return (plan, w0, h0)
    }
}
