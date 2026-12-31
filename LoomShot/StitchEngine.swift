import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct ShotProvider {
    let id: String
    let load: () -> CGImage?
}

/// 一张截图的全分辨率「行签名」：每行 12 个灰度桶 + 一个行哈希。
/// 用它做最长连续匹配段搜索，比缩略图模板匹配稳得多：
/// 不再依赖「固定的顶栏/底栏」假设，也能扛住大位移与重复内容。
struct FrameSig {
    let width: Int
    let height: Int
    let buckets: Int
    let sig: [UInt8]      // height * buckets
    let hashes: [UInt64]  // height
    /// 下采样灰度（给 ORB 特征匹配用），grayW * grayH 字节
    let grayW: Int
    let grayH: Int
    let gray: [UInt8]
}

/// 相邻两张截图的对齐结果。
struct FrameAlignment {
    /// 下一张比上一张多露出的新内容行数（也就是滚动的像素数）。
    let offset: Int
    /// 对齐段在「下一张」坐标里的起止行（不含末尾）。
    let contentTop: Int
    let contentBottom: Int
    let run: Int
    let score: Double
}

struct StitchRunResult {
    let record: ResultRecord?
    let plan: StitchPlan?
    let count: Int
    /// 建议把 cutoff 推进到这批里的第几张（前缀消费数）。
    let consumed: Int
    let leftover: Int
    let message: String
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

    // MARK: - 参数

    static let signatureBuckets = 16
    /// 比这更小的位移只可能是重复截图，不当成滚动。
    static let minimumOffset = 40
    /// 有效对齐段至少要有这么长（比例 + 下限）。
    static let minimumRunFraction = 0.02
    /// 行匹配：每个桶的平均灰度差上限（比逐桶硬阈值宽容，抗 JPEG 噪声）。
    static let rowMeanTolerance = 4.0
    /// 允许连续不匹配的行数（跨过文字笔画的间隙）。
    static let maxGapRows = 2
    /// 对齐段里量化行签名的种类下限 / 平均对比度下限（排除空白 / 纯色区）。
    static let minimumDistinctRows = 12
    static let minimumContrast = 10.0
    /// 对齐段的平均灰度桶差异上限。
    static let maximumMeanDiff = 3.0
    /// 小位移下匹配行占比超过这个比例就当成「重复截图」。
    static let duplicateRunFraction = 0.15
    static let frozenRowSimilarity = 0.80
    static let sustainedChangeRows = 24
    static let maxBandFraction = 0.35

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

    // MARK: - 行签名

    /// 全分辨率灰度绘制 → 每行 12 个桶的平均灰度 + FNV-1a 行哈希。
    static func makeSig(_ cg: CGImage) -> FrameSig? {
        let w = cg.width
        let h = cg.height
        guard w > 0, h > 0 else { return nil }
        var gray = [UInt8](repeating: 0, count: w * h)
        let ok: Bool = gray.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        let b = signatureBuckets
        var sig = [UInt8](repeating: 0, count: h * b)
        var hashes = [UInt64](repeating: 0, count: h)
        gray.withUnsafeBufferPointer { p in
            for row in 0..<h {
                let base = row * w
                for k in 0..<b {
                    let x0 = k * w / b
                    let x1 = max(x0 + 1, (k + 1) * w / b)
                    var sum = 0
                    var n = 0
                    var x = x0
                    while x < x1 {
                        sum += Int(p[base + x])
                        n += 1
                        x += 1
                    }
                    sig[row * b + k] = UInt8(clamping: sum / max(n, 1))
                }
                var hv: UInt64 = 0xcbf29ce484222325
                var x = 0
                while x < w {
                    hv ^= UInt64(p[base + x])
                    hv = hv &* 0x100000001b3
                    x += 4
                }
                hashes[row] = hv
            }
        }
        // ORB 用的下采样灰度图（宽最多 400）
        let gw = min(w, 400)
        let gh = max(1, Int((Double(h) * Double(gw) / Double(w)).rounded()))
        var small = [UInt8](repeating: 0, count: gw * gh)
        let okSmall: Bool = small.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: gw, height: gh,
                                      bitsPerComponent: 8, bytesPerRow: gw,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: gw, height: gh))
            return true
        }
        guard okSmall else { return nil }
        return FrameSig(width: w, height: h, buckets: b, sig: sig, hashes: hashes,
                        grayW: gw, grayH: gh, gray: small)
    }

    // MARK: - 对齐（最长连续匹配段）

    private struct RunStats {
        let distinct: Int
        let contrast: Double
    }

    /// 一行是否匹配：各桶灰度差绝对值的「平均值」不超过 rowMeanTolerance。
    @inline(__always)
    private static func rowMatches(_ rs: [UInt8], _ aBase: Int, _ ns: [UInt8], _ cBase: Int, _ b: Int) -> Bool {
        var sum = 0
        var k = 0
        while k < b {
            let d = Int(rs[aBase + k]) - Int(ns[cBase + k])
            sum += d < 0 ? -d : d
            k += 1
        }
        return Double(sum) <= rowMeanTolerance * Double(b)
    }

    /// 一次扫描里最长的一段「允许少量断点」的连续匹配。
    @inline(__always)
    private static func longestRun(n: Int, matches: (Int) -> Bool) -> (run: Int, start: Int, end: Int) {
        var start = 0
        var bad = 0
        var best = 0
        var bestStart = 0
        var bestEnd = 0
        var i = 0
        while i < n {
            if matches(i) {
                bad = 0
            } else {
                bad += 1
                if bad > maxGapRows { start = i + 1 }
            }
            let len = i - start + 1
            if len > best { best = len; bestStart = start; bestEnd = i + 1 }
            i += 1
        }
        return (best, bestStart, bestEnd)
    }

    /// 对齐段的区分度：不同行签名数 + 平均对比度，用来排除空白 / 纯色区。
    private static func runStats(sig: FrameSig, start: Int, end: Int) -> RunStats? {
        let b = sig.buckets
        guard start < end, end <= sig.height else { return nil }
        var seen = Set<UInt64>()
        var contrastSum = 0.0
        var count = 0
        let step = max(1, (end - start) / 48)
        var i = start
        while i < end {
            let base = i * b
            var key: UInt64 = 0
            var lo = 255
            var hi = 0
            var k = 0
            while k < b {
                let v = Int(sig.sig[base + k])
                if v < lo { lo = v }
                if v > hi { hi = v }
                key = (key << 4) | UInt64(min(15, v >> 4))
                k += 1
            }
            seen.insert(key)
            contrastSum += Double(hi - lo)
            count += 1
            i += step
        }
        return RunStats(distinct: seen.count, contrast: count > 0 ? contrastSum / Double(count) : 0)
    }

    /// 用 ORB 特征匹配（OpenCV）估计 next 相对 reference 的竖直位移（全分辨率像素）。
    private static func orbHint(reference: FrameSig, next: FrameSig) -> Int? {
        guard reference.grayW == next.grayW, reference.grayH == next.grayH,
              reference.grayW > 16, reference.grayH > 16 else { return nil }
        let a = Data(reference.gray)
        let b = Data(next.gray)
        guard let r = LoomOrbEstimateShift(a, b, Int32(reference.grayW), Int32(reference.grayH)),
              r.inliers >= 10 else { return nil }
        let scale = Double(next.height) / Double(next.grayH)
        return Int((Double(r.shift) * scale).rounded())
    }

    /// 校验候选位移：段够长、不是空白区、灰度桶平均差不超过阈值，返回最好的一个。
    private static func validated(_ candidates: [(offset: Int, run: Int, start: Int, end: Int)],
                                  reference: FrameSig, next: FrameSig) -> FrameAlignment? {
        guard !candidates.isEmpty else { return nil }
        let b = next.buckets
        let rs = reference.sig
        let ns = next.sig
        var list = candidates
        list.sort { $0.run > $1.run }
        for c in list.prefix(64) {
            guard let stats = runStats(sig: next, start: c.start, end: c.end),
                  stats.distinct >= minimumDistinctRows,
                  stats.contrast >= minimumContrast else { continue }

            var sum = 0
            var n = 0
            var r = c.start
            while r < c.end {
                let aBase = (r + c.offset) * b
                let cBase = r * b
                var k = 0
                while k < b {
                    let d = Int(rs[aBase + k]) - Int(ns[cBase + k])
                    sum += d < 0 ? -d : d
                    k += 1
                }
                n += b
                r += 1
            }
            let mean = n > 0 ? Double(sum) / Double(n) : Double.infinity
            guard mean <= maximumMeanDiff else { continue }
            return FrameAlignment(offset: c.offset, contentTop: c.start, contentBottom: c.end,
                                  run: c.run, score: 1 - mean / 255)
        }
        return nil
    }

    /// `offset` 的含义：`next[i]` 显示的是 `reference[i + offset]` 的内容。
    /// 先让 ORB 特征匹配给出位移提示，再在提示附近用行签名做像素级验证；没有提示时退回全局扫描。
    static func align(reference: FrameSig, next: FrameSig) -> FrameAlignment? {
        let H = next.height
        guard reference.height == H, reference.width == next.width,
              reference.buckets == next.buckets else { return nil }
        let b = next.buckets
        let minRun = max(60, Int(Double(H) * minimumRunFraction))
        guard H - minimumOffset >= minRun else { return nil }
        let rs = reference.sig
        let ns = next.sig

        if let hint = orbHint(reference: reference, next: next) {
            let radius = max(24, Int(Double(H) * 0.02))
            let lo = max(minimumOffset, hint - radius)
            let hi = min(H - minRun, hint + radius)
            if lo <= hi {
                var cands: [(offset: Int, run: Int, start: Int, end: Int)] = []
                var offset = lo
                while offset <= hi {
                    let n = H - offset
                    let r = longestRun(n: n) { i in
                        rowMatches(rs, (i + offset) * b, ns, i * b, b)
                    }
                    if r.run >= minRun {
                        cands.append((offset: offset, run: r.run, start: r.start, end: r.end))
                    }
                    offset += 1
                }
                if let a = validated(cands, reference: reference, next: next) { return a }
            }
        }

        // 全局扫描（ORB 没给提示、或提示附近没通过验证）
        var candidates: [(offset: Int, run: Int, start: Int, end: Int)] = []
        var longestSeen = 0
        var offset = minimumOffset
        while offset + minRun <= H {
            if H - offset <= longestSeen { break }
            let n = H - offset
            let r = longestRun(n: n) { i in
                rowMatches(rs, (i + offset) * b, ns, i * b, b)
            }
            if r.run >= minRun {
                candidates.append((offset: offset, run: r.run, start: r.start, end: r.end))
                if r.run > longestSeen { longestSeen = r.run }
            }
            offset += 1
        }
        return validated(candidates, reference: reference, next: next)
    }

    /// 小位移（0..<minimumOffset）里有大段相同 → 这张是重复截图。
    static func isDuplicate(reference: FrameSig, next: FrameSig) -> Bool {
        let H = next.height
        guard reference.height == H, reference.width == next.width,
              reference.buckets == next.buckets else { return false }
        let b = next.buckets
        let threshold = max(90, Int(Double(H) * duplicateRunFraction))
        guard H - minimumOffset >= threshold else { return false }
        let rs = reference.sig
        let ns = next.sig
        var off = 0
        while off < minimumOffset && off < H {
            let n = H - off
            var start = 0
            var bad = 0
            var best = 0
            var i = 0
            while i < n {
                if rowMatches(rs, (i + off) * b, ns, i * b, b) {
                    bad = 0
                } else {
                    bad += 1
                    if bad > maxGapRows { start = i + 1 }
                }
                let len = i - start + 1
                if len > best {
                    best = len
                    if best >= threshold { return true }
                }
                i += 1
            }
            off += 1
        }
        return false
    }

    // MARK: - 冻结区（状态栏 / 导航栏 / 底栏）

    /// 原地扫描：从头 / 尾开始，连续在每一张里都几乎不变的行。
    static func frozenBands(sigs: [FrameSig]) -> (top: Int, bottom: Int) {
        guard let ref = sigs.first, sigs.count >= 2 else { return (0, 0) }
        let H = ref.height
        let b = ref.buckets
        let limit = Int(Double(H) * maxBandFraction)
        let others = Array(sigs.dropFirst())
        guard others.allSatisfy({ $0.height == H && $0.width == ref.width && $0.buckets == b }) else {
            return (0, 0)
        }
        let rs = ref.sig

        func frozen(_ row: Int) -> Bool {
            let base = row * b
            for s in others {
                let os = s.sig
                var same = 0
                var k = 0
                while k < b {
                    let d = Int(rs[base + k]) - Int(os[base + k])
                    if d <= 6 && d >= -6 { same += 1 }
                    k += 1
                }
                if Double(same) / Double(b) < frozenRowSimilarity { return false }
            }
            return true
        }

        func bandLength(rowAt: (Int) -> Int) -> Int {
            var lastFrozen = -1
            var changed = 0
            var idx = 0
            while idx < limit {
                if frozen(rowAt(idx)) {
                    lastFrozen = idx
                    changed = 0
                } else {
                    changed += 1
                    if changed >= sustainedChangeRows { break }
                }
                idx += 1
            }
            return lastFrozen + 1
        }

        let top = bandLength(rowAt: { $0 })
        let bottom = bandLength(rowAt: { H - 1 - $0 })
        guard top + bottom < H else { return (0, 0) }
        return (top, bottom)
    }

    /// 由运动反推 + 原地冻结，两者取较小值（各自失败方向相反）。
    static func stickyBands(sigs: [FrameSig], aligns: [FrameAlignment?],
                            start: Int, end: Int) -> (top: Int, bottom: Int) {
        guard start < sigs.count else { return (0, 0) }
        let clampedEnd = min(end, sigs.count - 1)
        let group = Array(sigs[start...max(start, clampedEnd)])
        let frozen = frozenBands(sigs: group)
        let height = sigs[start].height
        var motionTop = Int.max
        var motionBottom = Int.max
        if clampedEnd > start {
            for k in start..<clampedEnd {
                guard let a = aligns[k] else { continue }
                // 只有「匹配段在重叠窗口内自然结束」的对才可信。若匹配段贴着重叠窗口末尾，
                // 说明重叠区本身就到头了：contentTop 只是重叠开始处，不是顶栏边界。
                let overlap = height - a.offset
                guard a.contentBottom < overlap else { continue }
                motionTop = min(motionTop, a.contentTop)
                motionBottom = min(motionBottom, max(0, overlap - a.contentBottom))
            }
        }
        // 原地冻结失败（返回 0）时不能用 min 压掉运动估计——动态顶栏（毛玻璃 / 轮播搜索词）
        // 会让相似度永远达不到阈值。0 当作「没有数据」处理。
        let top: Int
        if motionTop == Int.max {
            top = frozen.top
        } else if frozen.top > 0 {
            top = min(frozen.top, motionTop)
        } else {
            top = motionTop
        }
        let bottom: Int
        if motionBottom == Int.max {
            bottom = frozen.bottom
        } else if frozen.bottom > 0 {
            bottom = min(frozen.bottom, motionBottom)
        } else {
            bottom = motionBottom
        }
        return (max(0, top), max(0, bottom))
    }

    // MARK: - 合成

    /// 合成。`images` 依次对应对齐结果；offsets 长度 = images.count - 1（-1 视为无重叠，整段保留）。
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

    /// 对一组截图执行：行签名 → 最长连续对齐 → 合成 → 编码 → 入库。`providers` 按时间正序。
    static func run(providers: [ShotProvider], format: LoomImageFormat, quality: LoomQuality,
                    maxCount: Int = 60, onProgress: ((Int, Int) -> Void)? = nil) throws -> StitchRunResult {
        guard providers.count >= 2 else { throw LoomError.tooFew }
        let chosen = Array(providers.suffix(maxCount))
        let totalSteps = max(1, chosen.count * 2)

        // Pass 1：全分辨率行签名
        var sigs: [FrameSig] = []
        var frameIdx: [Int] = []
        var width = 0
        var height = 0
        for (k, p) in chosen.enumerated() {
            onProgress?(k + 1, totalSteps)
            guard let cg = p.load(), let s = makeSig(cg) else { continue }
            if width == 0 {
                width = cg.width
                height = cg.height
            } else if cg.width != width || cg.height != height {
                throw LoomError.sizeMismatch
            }
            sigs.append(s)
            frameIdx.append(k)
        }
        guard sigs.count >= 2 else { throw LoomError.tooFew }

        // 相邻对齐 / 重复判定
        var aligns: [FrameAlignment?] = []
        var dups: [Bool] = []
        for i in 0..<(sigs.count - 1) {
            if let a = align(reference: sigs[i], next: sigs[i + 1]) {
                aligns.append(a)
                dups.append(false)
            } else {
                aligns.append(nil)
                dups.append(isDuplicate(reference: sigs[i], next: sigs[i + 1]))
            }
        }

        // 切分连续对齐的组
        var runs: [(start: Int, end: Int)] = []
        var i = 0
        while i < sigs.count {
            var j = i
            while j < sigs.count - 1 && (aligns[j] != nil || dups[j]) { j += 1 }
            runs.append((start: i, end: j))
            i = j + 1
        }

        // 选最长、且含真实滚动的组（同长取靠后的）
        var group: (start: Int, end: Int)? = nil
        for r in runs {
            guard r.end > r.start else { continue }
            var hasAlign = false
            for k in r.start..<r.end where aligns[k] != nil { hasAlign = true; break }
            guard hasAlign else { continue }
            if let cur = group {
                if (r.end - r.start) >= (cur.end - cur.start) { group = r }
            } else {
                group = r
            }
        }

        guard let g = group else {
            let msg = "这批截图没有可拼接的重叠内容，已跳过。"
            return StitchRunResult(record: nil, plan: nil, count: 0,
                                   consumed: chosen.count, leftover: 0, message: msg)
        }

        // 冻结区（顶栏 / 底栏）。位移即使大于内容区高度也不截断组：合成时按 C 截到内容区，
        // 少掉的几十行正好被两张图的固定栏遮住（实测 1320×2868 截图：位移 2114、C 2067）。
        let bands = stickyBands(sigs: sigs, aligns: aligns, start: g.start, end: g.end)
        let top = bands.top
        let bottom = bands.bottom
        let C = height - top - bottom
        guard g.end > g.start, C > 20 else {
            let msg = "这批截图没有可拼接的重叠内容，已跳过。"
            return StitchRunResult(record: nil, plan: nil, count: 0,
                                   consumed: frameIdx[min(g.end, sigs.count - 1)] + 1,
                                   leftover: 0, message: msg)
        }

        // 组内去重并生成位移
        var keptSig: [Int] = [g.start]
        var offsets: [Int] = []
        var k = g.start + 1
        while k <= g.end {
            if dups[k - 1] {
                k += 1
                continue
            }
            if let a = aligns[k - 1] {
                offsets.append(max(1, min(a.offset, C)))
                keptSig.append(k)
            }
            k += 1
        }
        guard keptSig.count >= 2 else {
            let msg = "这批截图没有可拼接的重叠内容，已跳过。"
            return StitchRunResult(record: nil, plan: nil, count: 0,
                                   consumed: frameIdx[g.end] + 1, leftover: 0, message: msg)
        }

        // Pass 2：加载参与合成的图 → 合成 → 编码 → 入库
        let scale = outputScale(width: width, quality: quality)
        let outW = max(1, Int((CGFloat(width) * scale).rounded()))
        var images: [CGImage] = []
        for (n, si) in keptSig.enumerated() {
            onProgress?(min(totalSteps, chosen.count + n + 1), totalSteps)
            guard let cg = chosen[frameIdx[si]].load() else { throw LoomError.noContent }
            images.append(cg)
        }

        let full = try compose(images: images, top: top, bottom: bottom, offsets: offsets, scale: scale, outputWidth: outW)
        guard let data = encode(full, format: format) else { throw LoomError.encodeFailed }

        let keptIdx = keptSig.map { frameIdx[$0] }
        let plan = StitchPlan(top: top, bottom: bottom, kept: keptIdx, offsets: offsets)
        let keptIDs = keptSig.map { chosen[frameIdx[$0]].id }
        guard let rec = LoomStore.createRecord(cgImage: full, data: data, format: format, count: keptSig.count,
                                               assetIDs: keptIDs, top: top, bottom: bottom,
                                               offsets: offsets, sourceWidth: width, sourceHeight: height) else {
            throw LoomError.saveFailed
        }
        let consumed = frameIdx[min(g.end, sigs.count - 1)] + 1
        let leftover = max(0, chosen.count - consumed)
        var msg = "已拼接 \(keptSig.count) 张截图。"
        if leftover > 0 { msg += "另有 \(leftover) 张没有重叠，留待下次。" }
        return StitchRunResult(record: rec, plan: plan, count: keptSig.count,
                               consumed: consumed, leftover: leftover, message: msg)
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
