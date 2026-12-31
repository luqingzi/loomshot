import SwiftUI
import UIKit

/// 「配置截图自动化」5 步向导（对齐原版 LoomShot 的引导流程）。
struct AutoSetupWizard: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var page = 0
    @State private var pendingAdvance = false
    @StateObject private var importer = ShortcutImportModel()

    private let stepCount = 5

    private let titles = [
        "下载快捷指令",
        "打开快捷指令",
        "开启截屏自动化",
        "允许删除时无须确认",
        "完成",
    ]

    private let descriptions = [
        "点下面的「下载快捷指令」，系统弹出导入卡片后点「添加快捷指令」。这条快捷指令自带「截屏时」自动化。",
        "打开「快捷指令」，找到刚添加的「LoomShot 一键长截图」。",
        "把「已启用」打开。之后每次截屏它都会自己运行，不需要打开 LoomShot。",
        "去 设置 → App → 快捷指令 → 进阶，打开「允许删除时无须确认」，拼接成功后原截图会自动清理。",
        "配置完成！现在连按截屏，长图会自动出现在相册并复制到剪贴板。",
    ]

    private let actionTitles = [
        "下载快捷指令",
        "打开快捷指令",
        "下一步",
        "打开系统设置",
        "完成",
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            progressRow
            TabView(selection: $page) {
                pageCard(0) { ImportDemoView() }.tag(0)
                pageCard(1) { ShortcutListDemoView() }.tag(1)
                pageCard(2) { EnabledToggleDemoView() }.tag(2)
                pageCard(3) { DeleteToggleDemoView() }.tag(3)
                pageCard(4) { DoneDemoView() }.tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut(duration: 0.2), value: page)
            hint
            actionButton
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && pendingAdvance {
                pendingAdvance = false
                if page < stepCount - 1 {
                    withAnimation { page += 1 }
                }
            }
        }
        .confirmationDialog("在线地址连不上", isPresented: $importer.fallbackPrompt, titleVisibility: .visible) {
            Button("本地导入（存到「文件」）") { importer.useLocalFile() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("GitHub 的线路在国内可能打不开。改成本地导入：把快捷指令存到「文件」，在文件 App 里点它一下就会弹出「添加快捷指令」。")
        }
        .fileExporter(isPresented: $importer.exporterPresented, document: importer.exportDoc, contentType: shortcutUTType, defaultFilename: "LoomShot 一键长截图") { result in
            importer.exportFinished(result)
        }
        .alert(importer.infoTitle ?? "", isPresented: infoBinding) {
            Button("好") { importer.infoTitle = nil }
        } message: {
            Text(importer.infoMessage ?? "")
        }
    }

    private var infoBinding: Binding<Bool> {
        Binding(get: { importer.infoTitle != nil },
                set: { if !$0 { importer.infoTitle = nil } })
    }

    // MARK: - 顶部

    private var header: some View {
        ZStack {
            Text(page < 3 ? "配置截图自动化" : "检查快捷指令删除设置")
                .font(.headline)
            HStack {
                Spacer()
                Button("稍后") { dismiss() }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color(.secondarySystemGroupedBackground)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private var progressRow: some View {
        HStack {
            Text("\(page + 1)/\(stepCount)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
                .monospacedDigit()
            Spacer()
            HStack(spacing: 4) {
                ForEach(0..<stepCount, id: \.self) { i in
                    Capsule()
                        .fill(i <= page ? Color.orange : Color(.tertiarySystemFill))
                        .frame(width: 20, height: 4)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func pageCard<Content: View>(_ index: Int, @ViewBuilder demo: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(titles[index])
                    .font(.system(size: 30, weight: .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)

                demo()
                    .frame(maxWidth: .infinity)
                    .padding(18)
                    .background(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground))
                    )

                Text(descriptions[index])
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 8)
        }
    }

    private var hint: some View {
        Text("← 左右滑动，切换上一步或下一步 →")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .padding(.horizontal, 20)
            .padding(.top, 4)
    }

    private var actionButton: some View {
        Button {
            handleAction()
        } label: {
            HStack(spacing: 8) {
                if importer.busy {
                    ProgressView().tint(.white)
                }
                Text(importer.busy ? "正在获取快捷指令…" : actionTitles[page])
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)
        .disabled(importer.busy)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    // MARK: - 动作

    private func handleAction() {
        switch page {
        case 0:
            importer.begin { u in
                pendingAdvance = true
                openURL(u)
            }
        case 1:
            pendingAdvance = true
            if let u = URL(string: "shortcuts://") { openURL(u) }
        case 2:
            withAnimation { page = 3 }
        case 3:
            pendingAdvance = true
            if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) }
        default:
            dismiss()
        }
    }
}

// MARK: - 示意图

private struct ImportDemoView: View {
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.orange.opacity(0.9))
                    .frame(width: 46, height: 46)
                    .overlay(
                        Image(systemName: "photo.on.rectangle.angled")
                            .foregroundStyle(.white)
                            .font(.title3)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("LoomShot 一键长截图")
                        .font(.subheadline.weight(.semibold))
                    Text("截屏时自动拼接")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Text("添加快捷指令")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .background(Capsule().fill(Color.blue))
        }
    }
}

private struct ShortcutListDemoView: View {
    var body: some View {
        VStack(spacing: 12) {
            tile("LoomShot 一键长截图", symbol: "photo.on.rectangle.angled", color: .orange, highlighted: true)
            HStack(spacing: 12) {
                tile("打开分析与改进", symbol: "safari", color: .blue, highlighted: false)
                tile("扫一扫", symbol: "qrcode.viewfinder", color: .green, highlighted: false)
            }
        }
    }

    private func tile(_ title: String, symbol: String, color: Color, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(color.opacity(highlighted ? 0.95 : 0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.orange, lineWidth: highlighted ? 3 : 0)
        )
    }
}

private struct EnabledToggleDemoView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "viewfinder")
                    .foregroundStyle(.orange)
                Text("我将屏幕截图储存至「照片」时")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Divider()
            HStack {
                Text("已启用")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                MockToggle(on: true)
            }
        }
    }
}

private struct DeleteToggleDemoView: View {
    var body: some View {
        VStack(spacing: 0) {
            row("允许执行工序指令", on: false)
            Divider()
            row("允许删除时无须确认", on: true)
            Divider()
            row("允许删除大量资料", on: false)
        }
    }

    private func row(_ title: String, on: Bool) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 6)
            MockToggle(on: on)
        }
        .padding(.vertical, 10)
    }
}

private struct DoneDemoView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.orange)
            Text("准备就绪")
                .font(.headline)
            Text("连按截屏，长图自动生成")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }
}

private struct MockToggle: View {
    let on: Bool

    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule()
                .fill(on ? Color.green : Color(.systemFill))
                .frame(width: 52, height: 32)
            Circle()
                .fill(.white)
                .frame(width: 28, height: 28)
                .padding(.horizontal, 2)
        }
    }
}
