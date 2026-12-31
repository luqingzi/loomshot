import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// 缩放后的灰度缩略图，用于快速比对。
struct GrayThumb {
    var w: Int
    var h: Int
    var px: [UInt8]
}

struct ShotProvider {
    let id: String
    let load: () -> CGImage?
}

enum StitchFailure: Error {
    case tooFew
    case sizeMismatch
    case noContent
    case composeFailed
    case encodeFailed
    case saveFailed
}

struct StitchRunResult {
    let record: ResultRecord
    let plan: StitchPlan
    let count: Int
    let autoOK: Bool
}

enum LoomError: LocalizedError {
    case tooFew
    case sizeMismatch
    case noContent
    case composeFailed
    case encodeFailed
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .tooFew: return "至少需要 2 张截图才能拼接。"
        case .sizeMismatch: return "这些截图的尺寸不一致，无法拼接。"
        case .noContent: return "截图没有足够的可拼接内容。"
        case .composeFailed: return "生成长图失败（内存不足？）。"
        case .encodeFailed: return "编码长图失败。"
        case .saveFailed: return "保存长图失败。"
        }
    }
}

enum StitchEngine {

    // MARK: - 编码 / 缩略图

    static func encode(_ cg: CGImage, format: LoomImageFormat, quality: CGFloat = 0.9) -> Data? {
        let data = NSMutableData()
        let uti: CFString = (format == .png ? UTType.png.identifier : UTType.jpeg.identifier) as CFString
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, uti, 1, nil) else { return nil }
        var props: [CFString: Any] = [:]
        if format == .jpeg {
            props[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    static func imageFrom(data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func thumbnail(from cg: CGImage, maxWidth: Int, maxHeight: Int) -> CGImage? {
        let s = min(CGFloat(maxWidth) / CGFloat(max(cg.width, 1)),
                    CGFloat(maxHeight) / CGFloat(max(cg.height, 1)), 1)
        let w = max(1, Int((CGFloat(cg.width) * s).rounded()))
        let h = max(1, Int((CGFloat(cg.height) * s).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    // MARK: - 灰度缩略图

    static func makeThumb(_ cg: CGImage, width: Int = 96) -> GrayThumb? {
        let w = max(8, width)
        let h = max(8, Int((Double(cg.height) * Double(w) / Double(max(cg.width, 1))).rounded()))
        var data = [UInt8](repeating: 0, count: w * h)
        let ok: Bool = data.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        return GrayThumb(w: w, h: h, px: data)
    }

    // MARK: - 行差异

    static func meanAbsDiff(_ a: GrayThumb, _ ya: Int, _ b: GrayThumb, _ yb: Int, rows: Int) -> Double {
        guard rows > 0 else { return 0 }
        let w = a.w
        var sum = 0
        var n = 0
        a.px.withUnsafeBufferPointer { pa in
            b.px.withUnsafeBufferPointer { pb in
                for r in 0..<rows {
                    let ia = (ya + r) * w
                    let ib = (yb + r) * w
                    if ia < 0 || ib < 0 || ia + w > a.px.count || ib + w > b.px.count { continue }
                    for x in 0..<w {
                        let d = Int(pa[ia + x]) - Int(pb[ib + x])
                        sum += d < 0 ? -d : d
                        n += 1
                    }
                }
            }
        }
        return n > 0 ? Double(sum) / Double(n) : 0
    }

    /// 每张截图顶部/底部「固定不动」的界面条高度（缩略图行）。
    static func fixedBands(_ thumbs: [GrayThumb]) -> (top: Int, bottom: Int) {
        guard thumbs.count >= 2, let first = thumbs.first else { return (0, 0) }
        let w = first.w
        let h = first.h
        let maxTop = max(1, Int(Double(h) * 0.18))
        let maxBottom = max(1, Int(Double(h) * 0.18))
        func fixed(_ r: Int) -> Bool {
            var bad = 0
            for x in 0..<w {
                var mn = 255
                var mx = 0
                for t in thumbs {
                    let v = Int(t.px[r * w + x])
                    if v < mn { mn = v }
                    if v > mx { mx = v }
                }
                if mx - mn > 12 { bad += 1 }
            }
            return Double(bad) <= Double(w) * 0.25
        }
        var top = 0
        while top < maxTop && fixed(top) { top += 1 }
        var bottom = 0
        while bottom < maxBottom && fixed(h - 1 - bottom) { bottom += 1 }
        return (top, bottom)
    }

    // MARK: - 估算滚动距离（缩略图行）

    static func estimateDelta(prev: GrayThumb, cur: GrayThumb, top: Int, bottom: Int) -> Int? {
        let ct0 = top
        let ct1 = cur.h - bottom
        let pt0 = top
        let pt1 = prev.h - bottom
        let ch = ct1 - ct0
        let ph = pt1 - pt0
        guard ch > 24, ph > 24, ch == ph else { return nil }

        // 内容完全一致 → 重复截图
        if meanAbsDiff(prev, pt0, cur, ct0, rows: ch) < 1.5 { return 0 }

        let tw = max(4, min(22, ch / 8))
        var candidates: [(d: Int, score: Double)] = []

        for f in [0.05, 0.20, 0.42, 0.68] {
            let ts = ct0 + Int(Double(ch) * f)
            guard ts + tw <= ct1 else { continue }
            let dMax = min(ch - tw, ts - pt0)
            guard dMax >= 1 else { continue }
            var bestScore = Double.infinity
            var bestD = 0
            for d in 1...dMax {
                let s = meanAbsDiff(cur, ts, prev, ts - d, rows: tw)
                if s < bestScore { bestScore = s; bestD = d }
            }
            guard bestScore < 6.0 else { continue }
            let full = meanAbsDiff(cur, ct0 + bestD, prev, pt0, rows: ch - bestD)
            if full <= 5.5 {
                candidates.append((bestD, full))
            }
        }

        guard let best = candidates.min(by: { $0.score < $1.score }) else { return nil }
        // 分数接近时优先更大的重叠（更小的 d）
        let near = candidates.filter { $0.score <= best.score + 0.25 }
        return near.map { $0.d }.min() ?? best.d
    }

    // MARK: - 全分辨率微调

    private struct GrayBand {
        var w: Int
        var rows: Int
        var px: [UInt8]
    }

    /// 横向缩到 maxWidth、纵向保持原样（行号即源像素行号），便于逐行对齐。
    private static func grayBand(_ cg: CGImage, y: Int, height: Int, maxWidth: Int = 240) -> GrayBand? {
        guard height > 0, y >= 0, y + height <= cg.height else { return nil }
        let w = max(8, min(maxWidth, cg.width))
        guard let crop = cg.cropping(to: CGRect(x: 0, y: y, width: cg.width, height: height)) else { return nil }
        var data = [UInt8](repeating: 0, count: w * height)
        let ok: Bool = data.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: height,
                                      bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: height))
            return true
        }
        guard ok else { return nil }
        return GrayBand(w: w, rows: height, px: data)
    }

    /// 在缩略图估算值附近，用全分辨率条带把偏移量精修到像素级。
    static func refineDelta(prev: CGImage, cur: CGImage, approx: Int, top: Int, bottom: Int) -> Int {
        let H = cur.height
        let C = H - top - bottom
        guard C > 40 else { return approx }
        let overlap = C - approx
        guard overlap > 20 else { return approx }
        let bandH = min(24, max(4, overlap / 4))
        let maxD = min(16, max(0, (overlap - bandH) / 2 - 1))
        guard maxD > 0 else { return approx }
        // cur 的条带固定在重叠区中部；prev 的条带覆盖 ±maxD 的所有候选
        let rCur = top + approx + max(0, (overlap - bandH) / 2)
        let prevStart = rCur - (approx + maxD)
        guard prevStart >= top, rCur + bandH <= H - bottom,
              prevStart + bandH + 2 * maxD <= H - bottom else { return approx }
        guard let curBand = grayBand(cur, y: rCur, height: bandH),
              let prevBand = grayBand(prev, y: prevStart, height: bandH + 2 * maxD) else { return approx }
        guard curBand.rows == bandH, prevBand.rows == bandH + 2 * maxD, curBand.w == prevBand.w else { return approx }
        let rows = curBand.rows
        let w = curBand.w

        var bestD = approx
        var bestScore = Double.infinity
        curBand.px.withUnsafeBufferPointer { pc in
            prevBand.px.withUnsafeBufferPointer { pp in
                for off in 0...2 * maxD {
                    // prev 候选行 = prevStart + off + r，对应 δ = approx + maxD - off
                    var sum = 0
                    var n = 0
                    for r in 0..<rows {
                        let ib = (off + r) * w
                        let ia = r * w
                        var c = 0
                        while c < w {
                            let d = Int(pc[ia + c]) - Int(pp[ib + c])
                            sum += d < 0 ? -d : d
                            n += 1
                            c += 2
                        }
                    }
                    let score = n > 0 ? Double(sum) / Double(n) : 0
                    if score < bestScore {
                        bestScore = score
                        bestD = approx + maxD - off
                    }
                }
            }
        }
        guard bestScore < 12 else { return approx }
        return max(1, bestD)
    }

    // MARK: - 合成

    /// 合成。`images` 依次对应 `plan.kept`；offsets 长度 = images.count - 1（-1 视为无重叠，整段保留）。
    ///
    /// 采用「顶部裁切」参数化：前 n-1 张各保留顶部 δ_{i+1} 行，最后一张保留完整内容区 C 行。
    /// 这样第 i 条接缝的位置就是 δ_1 + … + δ_i，拖动接缝时手柄能精确跟手。
    static func compose(images: [CGImage], top: Int, bottom: Int, offsets: [Int], scale: CGFloat, outputWidth: Int) throws -> CGImage {
        guard let first = images.first else { throw LoomError.tooFew }
        let H = first.height
        let C = H - top - bottom
        guard C > 0 else { throw LoomError.noContent }
        let outW = max(1, outputWidth)
        let n = images.count

        var segSrc: [Int] = []
        for i in 0..<n {
            if i < n - 1 {
                let d = i < offsets.count ? offsets[i] : -1
                segSrc.append(d <= 0 ? C : max(1, min(d, C)))
            } else {
                segSrc.append(C)
            }
        }
        let heights = segSrc.map { max(1, Int((CGFloat($0) * scale).rounded())) }
        let outH = heights.reduce(0, +)
        guard outH > 0 else { throw LoomError.noContent }
        guard let ctx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw LoomError.composeFailed
        }
        ctx.interpolationQuality = .medium

        var yOut = 0
        for (i, img) in images.enumerated() {
            let srcH = segSrc[i]
            guard srcH > 0, top + srcH <= img.height,
                  let crop = img.cropping(to: CGRect(x: 0, y: top, width: img.width, height: srcH)) else {
                throw LoomError.composeFailed
            }
            let dest = CGRect(x: 0, y: outH - yOut - heights[i], width: outW, height: heights[i])
            ctx.draw(crop, in: dest)
            yOut += heights[i]
        }
        guard let out = ctx.makeImage() else { throw LoomError.composeFailed }
        return out
    }

    // MARK: - 管线

    /// 对一组截图执行：分析 → 合成 → 编码 → 入库。`providers` 按时间正序。
    static func run(providers: [ShotProvider], format: LoomImageFormat, quality: LoomQuality, maxCount: Int = 60, onProgress: ((Int, Int) -> Void)? = nil) throws -> StitchRunResult {
        guard providers.count >= 2 else { throw LoomError.tooFew }
        let chosen = Array(providers.suffix(maxCount))

        // Pass 1：缩略图 + 尺寸
        var thumbs: [GrayThumb] = []
        var width = 0
        var height = 0
        var ids: [String] = []
        let totalSteps = chosen.count * 2
        var p1 = 0
        for p in chosen {
            p1 += 1
            onProgress?(p1, totalSteps)
            guard let cg = p.load(), let t = makeThumb(cg) else { continue }
            if width == 0 {
                width = cg.width
                height = cg.height
            } else if cg.width != width || cg.height != height {
                throw LoomError.sizeMismatch
            }
            thumbs.append(t)
            ids.append(p.id)
        }
        guard thumbs.count >= 2 else { throw LoomError.tooFew }
        guard let first = thumbs.first else { throw LoomError.tooFew }
        let bands = fixedBands(thumbs)
        let topThumb = bands.top
        let bottomThumb = bands.bottom
        let hThumb = first.h
        let topPx = Int((Double(topThumb) * Double(height) / Double(max(hThumb, 1))).rounded())
        let bottomPx = Int((Double(bottomThumb) * Double(height) / Double(max(hThumb, 1))).rounded())
        let C = height - topPx - bottomPx
        guard C > 20 else { throw LoomError.noContent }

        // 偏移估算（缩略图 → 像素）
        var deltas: [Int] = []
        var keptIdx: [Int] = [0]
        for i in 1..<thumbs.count {
            guard let dThumb = estimateDelta(prev: thumbs[i - 1], cur: thumbs[i], top: topThumb, bottom: bottomThumb) else {
                // 未能对齐：保留，δ 记为 -1
                keptIdx.append(i)
                deltas.append(-1)
                continue
            }
            if dThumb == 0 { continue }  // 重复截图
            let ch = thumbs[i].h - topThumb - bottomThumb
            var dPx = Int((Double(dThumb) * Double(C) / Double(max(ch, 1))).rounded())
            dPx = max(1, min(dPx, C - 1))
            keptIdx.append(i)
            deltas.append(dPx)
        }
        guard keptIdx.count >= 2 else { throw LoomError.tooFew }

        // Pass 2：精修 + 合成
        let scale = outputScale(width: width, quality: quality)
        let outW = max(1, Int((CGFloat(width) * scale).rounded()))

        // 精修需要相邻两张全分辨率图；这里直接逐张加载并在合成时使用同一张图
        var images: [CGImage] = []
        var refined: [Int] = []
        var prevImage: CGImage? = nil
        for (k, idx) in keptIdx.enumerated() {
            onProgress?(chosen.count + k + 1, totalSteps)
            let p = chosen[idx]
            guard let cg = p.load() else {
                // 缺图：整段放弃
                throw LoomError.noContent
            }
            if k == 0 {
                images.append(cg)
                prevImage = cg
                continue
            }
            var d = deltas[k - 1]
            if d > 0, let prev = prevImage {
                d = refineDelta(prev: prev, cur: cg, approx: d, top: topPx, bottom: bottomPx)
            }
            refined.append(d)
            images.append(cg)
            prevImage = cg
        }

        let full = try compose(images: images, top: topPx, bottom: bottomPx, offsets: refined, scale: scale, outputWidth: outW)
        guard let data = encode(full, format: format) else { throw LoomError.encodeFailed }

        let plan = StitchPlan(top: topPx, bottom: bottomPx, kept: keptIdx, offsets: refined)
        let autoOK = refined.allSatisfy { $0 > 0 }
        let keptIDs = keptIdx.map { chosen[$0].id }
        guard let rec = LoomStore.createRecord(cgImage: full, data: data, format: format, count: keptIdx.count,
                                               assetIDs: keptIDs, top: topPx, bottom: bottomPx,
                                               offsets: refined, sourceWidth: width, sourceHeight: height) else {
            throw LoomError.saveFailed
        }
        return StitchRunResult(record: rec, plan: plan, count: keptIdx.count, autoOK: autoOK)
    }

    static func outputScale(width: Int, quality: LoomQuality) -> CGFloat {
        if let mw = quality.maxWidth, CGFloat(width) > mw {
            return mw / CGFloat(width)
        }
        return 1
    }

    /// 使用指定图片（手动拼接）重新合成并入库。
    static func rebuild(images: [CGImage], top: Int, bottom: Int, offsets: [Int], format: LoomImageFormat, quality: LoomQuality, assetIDs: [String]) throws -> ResultRecord {
        guard let first = images.first, images.count >= 1 else { throw LoomError.tooFew }
        let width = first.width
        let height = first.height
        let C = height - top - bottom
        guard C > 20 else { throw LoomError.noContent }
        let scale = outputScale(width: width, quality: quality)
        let outW = max(1, Int((CGFloat(width) * scale).rounded()))
        let full = try compose(images: images, top: top, bottom: bottom, offsets: offsets, scale: scale, outputWidth: outW)
        guard let data = encode(full, format: format) else { throw LoomError.encodeFailed }
        guard let rec = LoomStore.createRecord(cgImage: full, data: data, format: format, count: images.count,
                                               assetIDs: assetIDs, top: top, bottom: bottom,
                                               offsets: offsets, sourceWidth: width, sourceHeight: height) else {
            throw LoomError.saveFailed
        }
        return rec
    }
}
