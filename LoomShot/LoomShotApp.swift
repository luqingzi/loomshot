import SwiftUI
import Photos
import CoreGraphics

/// 手动拼接编辑器的一次会话（原图 + 自动分析结果）。
struct EditSession: Identifiable {
    let id = UUID()
    var images: [CGImage]
    var ids: [String]
    var top: Int
    var bottom: Int
    var offsets: [Int]
    var sourceWidth: Int
    var sourceHeight: Int
    var fromDraft: Bool
}

@MainActor
final class LoomModel: ObservableObject {

    @Published var records: [ResultRecord] = []
    @Published var draft: DraftRecord? = nil
    @Published var busy = false
    @Published var toast: String? = nil
    @Published var editSession: EditSession? = nil
    @Published var showSettings = false
    @Published var status: String = Pref.lastStatus
    @Published var progressText: String? = nil
    @Published var pendingCount: Int = 0
    @Published var photoReady: Bool = false

    private var toastTask: Task<Void, Never>?

    init() {
        // v1.3.3 安全修复：旧版快捷指令的相册筛选条件失效曾误删整个相册，
        // 升级后强制关闭所有「删除原图」开关，需用户手动重新打开。
        if !UserDefaults.standard.bool(forKey: "migration.v133.disableDelete") {
            UserDefaults.standard.set(false, forKey: PrefKey.deleteOriginals)
            UserDefaults.standard.set(false, forKey: PrefKey.deleteAfterManual)
            UserDefaults.standard.set(true, forKey: "migration.v133.disableDelete")
        }
        reload()
    }

    func reload() {
        records = LoomStore.loadRecords().sorted { $0.createdAt > $1.createdAt }
        draft = LoomStore.loadDraft()
        status = Pref.lastStatus
        refreshPending()
    }

    /// 统计“上次处理之后新拍的截图”张数，用于首页一键按钮的提示文字。
    func refreshPending() {
        let st = PhotoService.authorizationStatus()
        let ok = (st == .authorized || st == .limited)
        photoReady = ok
        pendingCount = ok ? PhotoService.screenshots(since: Pref.cutoff).count : 0
    }

    /// App 进入前台：有 2 张以上新截图（或来自一键入口）就直接开始拼接。
    func appBecameActive() {
        refreshPending()
        let force = Pref.consumeForceRun()
        guard !busy else { return }
        if force || (Pref.autoStitchOnOpen && pendingCount >= 2) {
            runAuto()
        }
    }

    /// 桌面小组件 / 锁屏 / 控制中心 / 操作按钮 打开 App：直接跑一次。
    func runFromEntry() {
        Pref.forceRunOnce = false
        guard !busy else { return }
        refreshPending()
        runAuto()
    }

    func showToast(_ s: String) {
        toast = s
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if Task.isCancelled { return }
            self?.toast = nil
        }
    }

    func runAuto() {
        guard !busy else { return }
        busy = true
        progressText = "正在读取截图…"
        Task {
            let out = await StitchRunner.runAuto()
            reload()
            progressText = nil
            busy = false
            showToast(out.message)
            if out.needManual {
                await openDraft()
            }
        }
    }

    func openDraft() async {
        guard let d = draft else { return }
        await presentEditor(ids: d.assetIDs, top: d.top, bottom: d.bottom, offsets: d.offsets,
                            sourceWidth: d.sourceWidth, sourceHeight: d.sourceHeight, fromDraft: true)
    }

    func edit(record r: ResultRecord) async {
        await presentEditor(ids: r.assetIDs, top: r.top, bottom: r.bottom, offsets: r.offsets,
                            sourceWidth: r.sourceWidth, sourceHeight: r.sourceHeight, fromDraft: false)
    }

    func presentEditor(ids: [String], top: Int, bottom: Int, offsets: [Int],
                       sourceWidth: Int, sourceHeight: Int, fromDraft: Bool) async {
        let assets = PhotoService.assets(ids: ids)
        guard assets.count >= 2, assets.count == ids.count else {
            showToast("原截图已不在相册里，无法打开手动拼接。")
            return
        }
        var images: [CGImage] = []
        for a in assets {
            guard let img = PhotoService.loadCGImage(asset: a) else {
                showToast("读取原截图失败，无法打开手动拼接。")
                return
            }
            images.append(img)
        }
        editSession = EditSession(images: images, ids: ids, top: top, bottom: bottom, offsets: offsets,
                                  sourceWidth: sourceWidth, sourceHeight: sourceHeight, fromDraft: fromDraft)
    }

    /// 相册选图后：自动分析，然后打开手动拼接编辑器微调。
    func openEditorFromPicked(images: [CGImage], ids: [String]) {
        guard images.count >= 2 else {
            showToast("至少选择 2 张截图。")
            return
        }
        let w = images[0].width
        let h = images[0].height
        guard images.allSatisfy({ $0.width == w && $0.height == h }) else {
            showToast("所选截图尺寸不一致，无法拼接。")
            return
        }
        guard let res = StitchRunner.analyze(images: images, ids: ids) else {
            showToast("这些截图无法分析，请换几张连续的截图试试。")
            return
        }
        let keptImages = res.plan.kept.map { images[$0] }
        let keptIDs = ids.isEmpty ? [] : res.plan.kept.map { ids[$0] }
        editSession = EditSession(images: keptImages, ids: keptIDs, top: res.plan.top, bottom: res.plan.bottom,
                                  offsets: res.plan.offsets, sourceWidth: w, sourceHeight: h, fromDraft: false)
    }

    func deleteRecord(_ r: ResultRecord) {
        var all = LoomStore.loadRecords()
        all.removeAll { $0.id == r.id }
        LoomStore.saveRecords(all)
        LoomStore.deleteFiles(r)
        reload()
    }
}

@main
struct LoomShotApp: App {
    @StateObject private var model = LoomModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(model)
                .onOpenURL { url in
                    guard url.scheme == "loomshot" else { return }
                    Task { @MainActor in
                        if url.host == "run" {
                            model.runFromEntry()
                        } else if model.draft != nil {
                            await model.openDraft()
                        }
                    }
                }
        }
    }
}
