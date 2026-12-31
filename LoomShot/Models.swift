import Foundation
import CoreGraphics

/// 一条已生成的长截图记录。
struct ResultRecord: Codable, Identifiable, Hashable {
    var id: UUID
    var createdAt: Date
    var width: Int
    var height: Int
    var imageFile: String
    var previewFile: String?
    var count: Int
    var assetIDs: [String]
    var top: Int
    var bottom: Int
    /// 每张后续截图相对前一张的滚动距离（像素），-1 表示未能自动确定。
    var offsets: [Int]
    var sourceWidth: Int
    var sourceHeight: Int
    var format: String
}

/// 自动拼接失败时留给用户手动拼接的草稿。
struct DraftRecord: Codable, Identifiable, Hashable {
    var id: UUID
    var createdAt: Date
    var assetIDs: [String]
    var top: Int
    var bottom: Int
    var offsets: [Int]
    var sourceWidth: Int
    var sourceHeight: Int
    var note: String
}

/// 拼接方案：top/bottom 是每张截图要裁掉的固定界面条高度，offsets 是压缩后的滚动距离。
struct StitchPlan {
    var top: Int
    var bottom: Int
    var kept: [Int]
    var offsets: [Int]
}

enum LoomStore {
    static var rootDir: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("LoomShot", isDirectory: true)
    }

    static var recordsURL: URL { rootDir.appendingPathComponent("records.json") }
    static var draftURL: URL { rootDir.appendingPathComponent("draft.json") }

    static func ensure() {
        if !FileManager.default.fileExists(atPath: rootDir.path) {
            try? FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        }
    }

    static func loadRecords() -> [ResultRecord] {
        guard let data = try? Data(contentsOf: recordsURL) else { return [] }
        return (try? JSONDecoder().decode([ResultRecord].self, from: data)) ?? []
    }

    static func saveRecords(_ recs: [ResultRecord]) {
        ensure()
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        if let data = try? enc.encode(recs) {
            try? data.write(to: recordsURL, options: .atomic)
        }
    }

    static func loadDraft() -> DraftRecord? {
        guard let data = try? Data(contentsOf: draftURL) else { return nil }
        return try? JSONDecoder().decode(DraftRecord.self, from: data)
    }

    static func saveDraft(_ d: DraftRecord) {
        ensure()
        if let data = try? JSONEncoder().encode(d) {
            try? data.write(to: draftURL, options: .atomic)
        }
    }

    static func clearDraft() {
        try? FileManager.default.removeItem(at: draftURL)
    }

    static func imageURL(_ r: ResultRecord) -> URL {
        rootDir.appendingPathComponent(r.imageFile)
    }

    static func previewURL(_ r: ResultRecord) -> URL? {
        r.previewFile.map { rootDir.appendingPathComponent($0) }
    }

    static func exportName(_ r: ResultRecord) -> String {
        let ext = r.format.isEmpty ? "png" : r.format
        return "LoomShot-\(r.width)x\(r.height)-\(Int(r.createdAt.timeIntervalSince1970)).\(ext)"
    }

    /// 复制到临时目录并返回带友好文件名的 URL（用于分享）。
    static func exportURL(_ r: ResultRecord) -> URL? {
        guard let data = try? Data(contentsOf: imageURL(r)) else { return nil }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(exportName(r))
        try? FileManager.default.removeItem(at: tmp)
        do {
            try data.write(to: tmp)
            return tmp
        } catch {
            return nil
        }
    }

    static func deleteFiles(_ r: ResultRecord) {
        try? FileManager.default.removeItem(at: imageURL(r))
        if let p = previewURL(r) { try? FileManager.default.removeItem(at: p) }
    }

    @discardableResult
    static func createRecord(cgImage: CGImage, data: Data, format: LoomImageFormat, count: Int, assetIDs: [String], top: Int, bottom: Int, offsets: [Int], sourceWidth: Int, sourceHeight: Int) -> ResultRecord? {
        ensure()
        let id = UUID()
        let ext = format.fileExtension
        let fileName = "long-\(id.uuidString).\(ext)"
        do {
            try data.write(to: rootDir.appendingPathComponent(fileName), options: .atomic)
        } catch {
            return nil
        }

        var previewFile: String? = nil
        if let thumb = StitchEngine.thumbnail(from: cgImage, maxWidth: 400, maxHeight: 1200),
           let tdata = StitchEngine.encode(thumb, format: .jpeg) {
            let pf = "thumb-\(id.uuidString).jpg"
            do {
                try tdata.write(to: rootDir.appendingPathComponent(pf), options: .atomic)
                previewFile = pf
            } catch { }
        }

        let rec = ResultRecord(id: id, createdAt: Date(), width: cgImage.width, height: cgImage.height,
                               imageFile: fileName, previewFile: previewFile, count: count,
                               assetIDs: assetIDs, top: top, bottom: bottom, offsets: offsets,
                               sourceWidth: sourceWidth, sourceHeight: sourceHeight, format: ext)

        var all = loadRecords()
        all.append(rec)
        if all.count > 80 {
            let removed = all.prefix(all.count - 80)
            for r in removed { deleteFiles(r) }
            all = Array(all.suffix(80))
        }
        saveRecords(all)
        return rec
    }
}
