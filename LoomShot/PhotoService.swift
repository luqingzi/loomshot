import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers

enum PhotoService {

    static func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    @discardableResult
    static func requestAccess() async -> PHAuthorizationStatus {
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if s == .authorized || s == .limited { return s }
        if s == .denied || s == .restricted { return s }
        return await withCheckedContinuation { cont in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                cont.resume(returning: status)
            }
        }
    }

    /// 取相册里的截图（按创建时间正序）。`since` 为 nil 时返回最近的截图。
    static func screenshots(since: Date? = nil, maxFetch: Int = 1000) -> [PHAsset] {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.fetchLimit = maxFetch
        let all = PHAsset.fetchAssets(with: .image, options: opts)
        var out: [PHAsset] = []
        all.enumerateObjects { asset, _, _ in
            guard asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            if let since = since, let d = asset.creationDate, d <= since { return }
            out.append(asset)
        }
        out.sort { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        return out
    }

    static func loadCGImage(asset: PHAsset) -> CGImage? {
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .highQualityFormat
        opts.isNetworkAccessAllowed = true
        opts.isSynchronous = true
        opts.version = .current
        var result: CGImage?
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, _, _, _ in
            if let data = data {
                result = StitchEngine.imageFrom(data: data)
            }
        }
        if result == nil {
            // 兜底：用 requestImage 拿一张大图
            let opts2 = PHImageRequestOptions()
            opts2.deliveryMode = .highQualityFormat
            opts2.isNetworkAccessAllowed = true
            opts2.isSynchronous = true
            opts2.resizeMode = .exact
            var ui: UIImage?
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: asset.pixelWidth, height: asset.pixelHeight),
                                                  contentMode: .default, options: opts2) { image, _ in
                ui = image
            }
            result = ui?.cgImage
        }
        return result
    }

    /// 以原始文件数据写入相册（保留 PNG/JPEG 质量）。
    static func saveImageData(_ data: Data, format: LoomImageFormat) async -> Bool {
        await withCheckedContinuation { cont in
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                let opts = PHAssetResourceCreationOptions()
                opts.uniformTypeIdentifier = (format == .png ? UTType.png.identifier : UTType.jpeg.identifier)
                req.addResource(with: .photo, data: data, options: opts)
            }, completionHandler: { success, _ in
                cont.resume(returning: success)
            })
        }
    }

    /// 重新读取某条结果文件并存入相册（从历史记录里点“保存”）。
    static func saveFile(_ url: URL, format: LoomImageFormat) async -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        return await saveImageData(data, format: format)
    }

    @discardableResult
    static func delete(assets: [PHAsset]) async -> Bool {
        guard !assets.isEmpty else { return true }
        return await withCheckedContinuation { cont in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }, completionHandler: { ok, _ in
                cont.resume(returning: ok)
            })
        }
    }

    /// 按 localIdentifier 有序取回资产（丢失的自动跳过）。
    static func assets(ids: [String]) -> [PHAsset] {
        guard !ids.isEmpty else { return [] }
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var map: [String: PHAsset] = [:]
        fetched.enumerateObjects { a, _, _ in map[a.localIdentifier] = a }
        return ids.compactMap { map[$0] }
    }

    static func dates(ids: [String]) -> [Date] {
        assets(ids: ids).compactMap { $0.creationDate }
    }

    // MARK: - 「LoomShot 原图」相册（交给快捷指令的「删除照片」动作清理原截图）

    static let pendingAlbumTitle = "LoomShot 原图"

    /// 取（必要时创建）存放待删除原截图的相册。
    static func pendingAlbum() async -> PHAssetCollection? {
        let fetch = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var found: PHAssetCollection?
        fetch.enumerateObjects { c, _, _ in
            if c.localizedTitle == pendingAlbumTitle { found = c }
        }
        if let f = found { return f }

        var placeholderID: String?
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: pendingAlbumTitle)
                placeholderID = req.placeholderForCreatedAssetCollection.localIdentifier
            }, completionHandler: { _, _ in cont.resume() })
        }
        if let pid = placeholderID {
            return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [pid], options: nil).firstObject
        }
        return nil
    }

    /// 把原截图放进「LoomShot 原图」相册，由快捷指令的「删除照片」动作删除（配合系统「允许删除时无须确认」即可静默删除）。
    static func addToPendingAlbum(_ assets: [PHAsset]) async {
        guard !assets.isEmpty, let album = await pendingAlbum() else { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            PHPhotoLibrary.shared().performChanges({
                if let req = PHAssetCollectionChangeRequest(for: album) {
                    req.addAssets(assets as NSArray)
                }
            }, completionHandler: { _, _ in cont.resume() })
        }
    }

    @discardableResult
    static func delete(ids: [String]) async -> Bool {
        guard !ids.isEmpty else { return true }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var list: [PHAsset] = []
        assets.enumerateObjects { a, _, _ in list.append(a) }
        return await delete(assets: list)
    }
}

enum ClipboardService {
    static func copyImageData(_ data: Data, format: LoomImageFormat) {
        let uti = (format == .png ? UTType.png.identifier : UTType.jpeg.identifier)
        UIPasteboard.general.setData(data, forPasteboardType: uti)
    }

    static func copyFile(_ url: URL, format: LoomImageFormat) {
        guard let data = try? Data(contentsOf: url) else { return }
        copyImageData(data, format: format)
    }
}
