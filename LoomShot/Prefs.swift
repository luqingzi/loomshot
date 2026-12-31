import Foundation
import CoreGraphics

enum LoomImageFormat: String, CaseIterable, Identifiable {
    case png
    case jpeg

    var id: String { rawValue }
    var label: String { self == .png ? "PNG" : "JPEG" }
    var fileExtension: String { self == .png ? "png" : "jpg" }
}

enum LoomQuality: String, CaseIterable, Identifiable {
    case standard
    case high
    case original

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: return "标准"
        case .high: return "高清"
        case .original: return "原图"
        }
    }

    /// 输出图片的最大宽度（点/像素）。nil 表示原始像素。
    var maxWidth: CGFloat? {
        switch self {
        case .standard: return 720
        case .high: return 1080
        case .original: return nil
        }
    }
}

enum PrefKey {
    static let format = "pref.format"
    static let quality = "pref.quality"
    static let savePhotos = "pref.savePhotos"
    static let copyClipboard = "pref.copyClipboard"
    static let deleteOriginals = "pref.deleteOriginals"
    static let deleteAfterManual = "pref.deleteAfterManual"
    static let waitSeconds = "pref.waitSeconds"
    static let manualNotify = "pref.manualNotify"
    static let autoStitchOnOpen = "pref.autoStitchOnOpen"
    static let lastCutoff = "state.lastCutoff"
    static let lastStatus = "state.lastStatus"
    static let forceRunOnce = "state.forceRunOnce"
}

/// 在 App 与 App Intent 之间共享的偏好设置读取器。
enum Pref {
    static var d: UserDefaults { UserDefaults.standard }

    static var format: LoomImageFormat {
        get { LoomImageFormat(rawValue: d.string(forKey: PrefKey.format) ?? "") ?? .png }
        set { d.set(newValue.rawValue, forKey: PrefKey.format) }
    }

    static var quality: LoomQuality {
        get { LoomQuality(rawValue: d.string(forKey: PrefKey.quality) ?? "") ?? .original }
        set { d.set(newValue.rawValue, forKey: PrefKey.quality) }
    }

    static var savePhotos: Bool {
        get { d.object(forKey: PrefKey.savePhotos) == nil ? true : d.bool(forKey: PrefKey.savePhotos) }
        set { d.set(newValue, forKey: PrefKey.savePhotos) }
    }

    static var copyClipboard: Bool {
        get { d.object(forKey: PrefKey.copyClipboard) == nil ? true : d.bool(forKey: PrefKey.copyClipboard) }
        set { d.set(newValue, forKey: PrefKey.copyClipboard) }
    }

    static var deleteOriginals: Bool {
        get { d.object(forKey: PrefKey.deleteOriginals) == nil ? false : d.bool(forKey: PrefKey.deleteOriginals) }
        set { d.set(newValue, forKey: PrefKey.deleteOriginals) }
    }

    static var deleteAfterManual: Bool {
        get { d.bool(forKey: PrefKey.deleteAfterManual) }
        set { d.set(newValue, forKey: PrefKey.deleteAfterManual) }
    }

    /// 连拍等待时间（秒），0–5，支持半秒步进（0、0.5 … 5）。
    static var waitSeconds: Double {
        get { d.object(forKey: PrefKey.waitSeconds) == nil ? 0 : d.double(forKey: PrefKey.waitSeconds) }
        set { d.set(newValue, forKey: PrefKey.waitSeconds) }
    }

    static var manualNotify: Bool {
        get { d.object(forKey: PrefKey.manualNotify) == nil ? true : d.bool(forKey: PrefKey.manualNotify) }
        set { d.set(newValue, forKey: PrefKey.manualNotify) }
    }

    /// 打开 App（或从桌面/锁屏/控制中心一键入口进来）时，自动把新截图拼成长图。
    static var autoStitchOnOpen: Bool {
        get { d.object(forKey: PrefKey.autoStitchOnOpen) == nil ? true : d.bool(forKey: PrefKey.autoStitchOnOpen) }
        set { d.set(newValue, forKey: PrefKey.autoStitchOnOpen) }
    }

    /// 由「一键长截图」入口留下的标记：进入前台后立刻拼接一次。
    static var forceRunOnce: Bool {
        get { d.bool(forKey: PrefKey.forceRunOnce) }
        set { d.set(newValue, forKey: PrefKey.forceRunOnce) }
    }

    static func consumeForceRun() -> Bool {
        let v = forceRunOnce
        if v { forceRunOnce = false }
        return v
    }

    /// 截至上次成功处理为止、最新的那条截图的创建时间；早于它的截图不会再次被处理。
    static var cutoff: Date {
        get {
            if let t = d.object(forKey: PrefKey.lastCutoff) as? Double {
                return Date(timeIntervalSince1970: t)
            }
            // 首次运行：把“现在”作为起点，避免把历史截图全拼进去。
            let now = Date()
            d.set(now.timeIntervalSince1970, forKey: PrefKey.lastCutoff)
            return now
        }
        set { d.set(newValue.timeIntervalSince1970, forKey: PrefKey.lastCutoff) }
    }

    static var lastStatus: String {
        get { d.string(forKey: PrefKey.lastStatus) ?? "" }
        set { d.set(newValue, forKey: PrefKey.lastStatus) }
    }
}
