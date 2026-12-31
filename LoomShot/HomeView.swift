import SwiftUI
import PhotosUI
import Photos
import UIKit
import CoreGraphics

struct HomeView: View {
    @EnvironmentObject var model: LoomModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var pickerItems: [PhotosPickerItem] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroCard
                    oneTapAutoCard
                    statusCard
                    manualCard
                    if let d = model.draft {
                        draftCard(d)
                    }
                    if let r = model.records.first {
                        LatestResultCard(record: r)
                    }
                    NavigationLink {
                        HistoryView()
                    } label: {
                        HStack {
                            Label("历史记录", systemImage: "clock.arrow.circlepath")
                            Spacer()
                            Text("\(model.records.count)")
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(16)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("LoomShot")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .sheet(isPresented: $model.showSettings) {
                SettingsView()
                    .environmentObject(model)
            }
            .fullScreenCover(item: $model.editSession) { s in
                EditorView(session: s)
                    .environmentObject(model)
            }
            .overlay(alignment: .bottom) {
                if let t = model.toast {
                    Text(t)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.black.opacity(0.06), lineWidth: 1))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 16)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.toast)
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            let picked = items
            pickerItems = []
            Task { await loadPicked(picked) }
        }
        .onAppear { model.reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.appBecameActive() }
        }
    }

    // MARK: - 一键生成

    private var heroCard: some View {
        Button {
            model.runAuto()
        } label: {
            VStack(spacing: 6) {
                if model.busy {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.15)
                } else {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 30, weight: .semibold))
                }
                Text(model.busy ? "正在拼长图…" : "一键生成长截图")
                    .font(.title3.weight(.bold))
                Text(heroHint)
                    .font(.footnote)
                    .opacity(0.92)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .padding(.horizontal, 16)
            .foregroundStyle(.white)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(colors: [Color.orange, Color(red: 0.93, green: 0.40, blue: 0.12)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(model.busy)
        .accessibilityLabel("一键生成长截图")
    }

    private var heroHint: String {
        if model.busy { return model.progressText ?? "请稍候" }
        if !model.photoReady { return "首次使用会请求相册权限" }
        if model.pendingCount >= 2 { return "发现 \(model.pendingCount) 张新截图，点一下直接拼" }
        if model.pendingCount == 1 { return "只有 1 张新截图，再截一张就能拼" }
        return "先连续截 2 张以上，再回这里点一下"
    }

    private var oneTapAutoCard: some View {
        Button {
            if let u = LoomShortcutLink.importURL {
                UIApplication.shared.open(u)
            } else {
                model.showToast("无法打开快捷指令导入链接。")
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "bolt.badge.clock.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("一键装好「截屏时」自动化")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("导入后到「快捷指令 → 自动化」打开开关即可")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("一键装好截屏时自动化")
    }

    private var manualCard: some View {
        PhotosPicker(selection: $pickerItems, maxSelectionCount: 40, matching: .images, photoLibrary: .shared()) {
            Label("选择截图并手动拼接", systemImage: "photo.on.rectangle.angled")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.bordered)
    }

    // MARK: - 卡片

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "square.stack.3d.up.fill")
                    .foregroundStyle(.orange)
                Text("截图拼接")
                    .font(.headline)
                Spacer()
                if model.busy {
                    ProgressView()
                }
            }
            Text(model.status.isEmpty ? "等待截图。设置好快捷指令自动化后，截图就会自动变成一张长图。" : model.status)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func draftCard(_ d: DraftRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "hand.draw")
                    .foregroundStyle(.orange)
                Text("待手动拼接")
                    .font(.headline)
                Spacer()
                Text(d.createdAt, style: .time)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(d.note)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                Task { await model.openDraft() }
            } label: {
                Label("继续手动拼接", systemImage: "arrow.up.and.down")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 选图

    private func loadPicked(_ items: [PhotosPickerItem]) async {
        var images: [CGImage] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let img = StitchEngine.imageFrom(data: data) else { continue }
            images.append(img)
        }
        guard !images.isEmpty else {
            model.showToast("无法读取所选图片。")
            return
        }
        model.openEditorFromPicked(images: images, ids: [])
    }
}

// MARK: - 缩略图

struct ResultThumb: View {
    let record: ResultRecord
    var maxHeight: CGFloat = 240

    var body: some View {
        Group {
            if let p = LoomStore.previewURL(record), let ui = UIImage(contentsOfFile: p.path) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFit()
            } else if let ui = UIImage(contentsOfFile: LoomStore.imageURL(record).path) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(uiColor: .tertiarySystemFill))
                    .overlay {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: maxHeight)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 操作栏

struct ResultActions: View {
    let record: ResultRecord
    @EnvironmentObject var model: LoomModel
    @State private var shareURL: URL?
    @State private var saving = false

    var body: some View {
        HStack(spacing: 8) {
            if let shareURL {
                ShareLink(item: shareURL) {
                    actionLabel("分享", "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
            }
            Button {
                Task {
                    guard !saving else { return }
                    saving = true
                    let fmt = LoomImageFormat(rawValue: record.format) ?? .png
                    let ok = await PhotoService.saveFile(LoomStore.imageURL(record), format: fmt)
                    saving = false
                    model.showToast(ok ? "已保存到相册。" : "保存到相册失败。")
                }
            } label: {
                actionLabel("存相册", "square.and.arrow.down")
            }
            .buttonStyle(.bordered)

            Button {
                let fmt = LoomImageFormat(rawValue: record.format) ?? .png
                ClipboardService.copyFile(LoomStore.imageURL(record), format: fmt)
                model.showToast("已复制到剪贴板。")
            } label: {
                actionLabel("复制", "doc.on.doc")
            }
            .buttonStyle(.bordered)
        }
        .font(.subheadline)
        .task(id: record.id) {
            shareURL = LoomStore.exportURL(record)
        }
    }

    private func actionLabel(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
    }
}

// MARK: - 最新长图卡片

struct LatestResultCard: View {
    let record: ResultRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Text("最新长图")
                    .font(.headline)
                Spacer()
                Text("\(record.width) × \(record.height)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            NavigationLink {
                ResultDetailView(record: record)
            } label: {
                ResultThumb(record: record, maxHeight: 320)
            }
            .buttonStyle(.plain)
            Text("\(record.count) 张截图 · \(record.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
            ResultActions(record: record)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - 历史记录

struct HistoryView: View {
    @EnvironmentObject var model: LoomModel

    var body: some View {
        List {
            ForEach(model.records) { r in
                NavigationLink {
                    ResultDetailView(record: r)
                } label: {
                    HStack(spacing: 12) {
                        ResultThumb(record: r, maxHeight: 96)
                            .frame(width: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(r.width) × \(r.height)")
                                .font(.subheadline).fontWeight(.medium).monospacedDigit()
                            Text("\(r.count) 张截图 · \(r.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { idx in
                let recs = model.records
                for i in idx where i < recs.count {
                    model.deleteRecord(recs[i])
                }
            }
        }
        .navigationTitle("历史记录")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.records.isEmpty {
                ContentUnavailableView("还没有长图", systemImage: "photo.stack",
                                       description: Text("拼接成功的长图会出现在这里。"))
            }
        }
    }
}

// MARK: - 长图详情

struct ResultDetailView: View {
    let record: ResultRecord
    @EnvironmentObject var model: LoomModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                imageView
                Text("\(record.width) × \(record.height) · \(record.count) 张截图 · \(record.format.uppercased())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ResultActions(record: record)

                if record.assetIDs.count >= 2 {
                    Button {
                        Task { await model.edit(record: record) }
                    } label: {
                        Label("手动微调接缝", systemImage: "arrow.up.and.down")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                }

                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Label("删除这条长图", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
        }
        .navigationTitle("长图")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("删除后无法恢复，确定删除吗？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                model.deleteRecord(record)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var imageView: some View {
        if let ui = UIImage(contentsOfFile: LoomStore.imageURL(record).path) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(uiColor: .tertiarySystemFill))
                .frame(height: 200)
                .overlay {
                    Text("图片文件已丢失").font(.footnote).foregroundStyle(.secondary)
                }
        }
    }
}
