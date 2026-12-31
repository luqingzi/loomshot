import SwiftUI
import CoreGraphics
import Photos

struct SeamHandle: View {
    var active: Bool

    var body: some View {
        HStack(spacing: 1) {
            Image(systemName: "arrow.up")
            Image(systemName: "arrow.down")
        }
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(.black)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color(red: 1.0, green: 0.84, blue: 0.04)))
        .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
        .scaleEffect(active ? 1.1 : 1)
        .animation(.easeOut(duration: 0.12), value: active)
    }
}

struct EditorView: View {
    let session: EditSession
    @EnvironmentObject var model: LoomModel
    @Environment(\.dismiss) private var dismiss

    @State private var offsets: [Int] = []
    @State private var previewImages: [CGImage] = []
    @State private var previewImage: CGImage?
    @State private var dragBase: Int?
    @State private var activeSeam: Int?
    @State private var saving = false
    @State private var ready = false

    private let previewW = 320

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                previewArea
                hintBar
            }
            .background(Color(uiColor: .secondarySystemBackground))
            .navigationTitle("手动拼接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("放弃") { dismiss() }
                        .foregroundStyle(.red)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(saving || !ready)
                }
            }
        }
        .onAppear { setup() }
    }

    private var previewArea: some View {
        GeometryReader { geo in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    if let img = previewImage {
                        let shownH = CGFloat(img.height) * geo.size.width / CGFloat(max(img.width, 1))
                        Image(decorative: img, scale: 1, orientation: .up)
                            .resizable()
                            .frame(width: geo.size.width, height: shownH)
                        ForEach(Array(0..<max(0, offsets.count)), id: \.self) { i in
                            let needSwipe = session.offsets.count > i && session.offsets[i] < 0
                            SeamHandle(active: activeSeam == i)
                                .overlay(alignment: .topTrailing) {
                                    if needSwipe {
                                        Circle().fill(Color.orange).frame(width: 8, height: 8).offset(x: 2, y: -2)
                                    }
                                }
                                .position(x: geo.size.width / 2,
                                          y: seamY(i) * geo.size.width / CGFloat(previewW))
                                .gesture(dragGesture(i: i, geo: geo))
                        }
                    } else {
                        ProgressView().frame(width: geo.size.width, height: 200)
                    }
                }
                .padding(.bottom, 100)
            }
        }
    }

    private var hintBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.draw")
                .foregroundStyle(.orange)
            Text("点黄色按钮，然后拖动对齐")
            Spacer()
            if session.offsets.contains(where: { $0 < 0 }) {
                Text("有未自动对齐处").font(.caption).foregroundStyle(.orange)
            }
        }
        .font(.footnote)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - 几何

    private func seamY(_ i: Int) -> CGFloat {
        let pScale = CGFloat(previewW) / CGFloat(max(session.sourceWidth, 1))
        let C = max(1, session.sourceHeight - session.top - session.bottom)
        var y: CGFloat = 0
        for j in 0...max(0, i) {
            let d = j < offsets.count ? offsets[j] : -1
            let v = d <= 0 ? C : max(1, min(d, C))
            y += CGFloat(v) * pScale
        }
        return y
    }

    private func dragGesture(i: Int, geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if dragBase == nil {
                    dragBase = offsets[i]
                    activeSeam = i
                }
                let factor = CGFloat(session.sourceWidth) / max(geo.size.width, 1)
                let deltaSrc = Int((v.translation.height * factor).rounded())
                let base = dragBase ?? offsets[i]
                let C = max(1, session.sourceHeight - session.top - session.bottom)
                let minV = max(40, C / 20)
                let nv = max(minV, min(C, base + deltaSrc))
                if i < offsets.count, nv != offsets[i] {
                    offsets[i] = nv
                    rebuildPreview()
                }
            }
            .onEnded { _ in
                dragBase = nil
                activeSeam = nil
            }
    }

    // MARK: - 预览

    private func setup() {
        guard !ready else { return }
        previewImages = session.images.compactMap { StitchEngine.thumbnail(from: $0, maxWidth: previewW, maxHeight: 6000) }
        guard previewImages.count == session.images.count, previewImages.count >= 1 else { return }
        let C = max(1, session.sourceHeight - session.top - session.bottom)
        var offs: [Int] = []
        for i in 0..<max(0, session.images.count - 1) {
            let d = i < session.offsets.count ? session.offsets[i] : -1
            offs.append(d <= 0 ? C : max(40, min(d, C)))
        }
        offsets = offs
        ready = true
        rebuildPreview()
    }

    private func rebuildPreview() {
        guard let first = previewImages.first else { return }
        let pScale = CGFloat(previewW) / CGFloat(max(session.sourceWidth, 1))
        let topP = Int((CGFloat(session.top) * pScale).rounded())
        let botP = Int((CGFloat(session.bottom) * pScale).rounded())
        let offs = offsets.map { Int((CGFloat($0) * pScale).rounded()) }
        previewImage = try? StitchEngine.compose(images: previewImages, top: topP, bottom: botP,
                                                 offsets: offs, scale: 1, outputWidth: first.width)
    }

    // MARK: - 保存

    private func save() {
        guard !saving else { return }
        saving = true
        let imgs = session.images
        let ids = session.ids
        let top = session.top
        let bottom = session.bottom
        let offs = offsets
        let fmt = Pref.format
        let q = Pref.quality
        let fromDraft = session.fromDraft

        Task {
            do {
                let rec = try await Task.detached(priority: .userInitiated) {
                    try StitchEngine.rebuild(images: imgs, top: top, bottom: bottom, offsets: offs,
                                             format: fmt, quality: q, assetIDs: ids)
                }.value
                let data = (try? Data(contentsOf: LoomStore.imageURL(rec))) ?? Data()
                if Pref.savePhotos {
                    _ = await PhotoService.saveImageData(data, format: fmt)
                }
                if Pref.copyClipboard {
                    ClipboardService.copyImageData(data, format: fmt)
                }
                if Pref.deleteAfterManual, !ids.isEmpty {
                    await PhotoService.delete(ids: ids)
                }
                if !ids.isEmpty {
                    let dates = PhotoService.dates(ids: ids)
                    if let last = dates.max() {
                        Pref.cutoff = max(Pref.cutoff, last.addingTimeInterval(0.001))
                    }
                }
                if fromDraft { LoomStore.clearDraft() }
                Pref.lastStatus = "长图已保存到相册并复制到剪贴板（手动拼接）。"
                model.reload()
                model.showToast("长图已保存。")
                saving = false
                dismiss()
            } catch {
                saving = false
                model.showToast("保存失败：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
            }
        }
    }
}
