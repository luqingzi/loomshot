import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var model: LoomModel
    @Environment(\.dismiss) private var dismiss

    @AppStorage(PrefKey.format) private var formatRaw: String = LoomImageFormat.png.rawValue
    @AppStorage(PrefKey.quality) private var qualityRaw: String = LoomQuality.original.rawValue
    @AppStorage(PrefKey.savePhotos) private var savePhotos: Bool = true
    @AppStorage(PrefKey.copyClipboard) private var copyClipboard: Bool = true
    @AppStorage(PrefKey.deleteOriginals) private var deleteOriginals: Bool = true
    @AppStorage(PrefKey.deleteAfterManual) private var deleteAfterManual: Bool = false
    @AppStorage(PrefKey.waitSeconds) private var waitSeconds: Double = 0
    @AppStorage(PrefKey.manualNotify) private var manualNotify: Bool = true
    @AppStorage(PrefKey.autoStitchOnOpen) private var autoStitchOnOpen: Bool = true

    @State private var showWizard = false

    private let waitOptions: [Double] = [0, 0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4, 4.5, 5]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showWizard = true
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "bolt.badge.clock.fill")
                                .font(.title3)
                                .foregroundStyle(.orange)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("开启截图自动拼接")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("连按截屏后，将自动拼成长图，无需打开 LoomShot")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                Text("立即配置 →")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.orange)
                                    .padding(.top, 2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }

                Section("处理") {
                    Text(model.status.isEmpty ? "无新截图" : model.status)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Picker("图片格式", selection: $formatRaw) {
                        ForEach(LoomImageFormat.allCases) { f in
                            Text(f.label).tag(f.rawValue)
                        }
                    }
                    .pickerStyle(.menu)

                    Picker("输出清晰度", selection: $qualityRaw) {
                        ForEach(LoomQuality.allCases) { q in
                            Text(q.label).tag(q.rawValue)
                        }
                    }
                    .pickerStyle(.menu)

                    Toggle("保存至相册", isOn: $savePhotos)
                    Toggle("复制到剪贴板", isOn: $copyClipboard)
                    Toggle("自动拼接后删除原图", isOn: $deleteOriginals)
                    Toggle("手动保存后删除原图", isOn: $deleteAfterManual)
                } header: {
                    Text("输出")
                } footer: {
                    Text("PNG 无损保存；JPEG 使用 90% 编码质量，文件通常更小。原图清晰度配合 PNG 可避免有损编码。\n标准降低分辨率以节省内存；高清保留更多细节；原图按原始像素输出，超长图会占用较多内存。")
                }

                Section {
                    Toggle("快捷指令自动拼接", isOn: $autoStitchOnOpen)

                    Picker("连拍等待时间（秒）", selection: $waitSeconds) {
                        ForEach(waitOptions, id: \.self) { s in
                            Text(s == s.rounded() ? "\(Int(s))" : String(format: "%.1f", s)).tag(s)
                        }
                    }
                    .pickerStyle(.menu)

                    Toggle("需要手动拼接时通知", isOn: $manualNotify)

                    Button {
                        showWizard = true
                    } label: {
                        Text("配置截图自动化")
                            .foregroundStyle(.blue)
                    }
                } header: {
                    Text("自动化")
                } footer: {
                    Text("连拍等待时间：每次触发后先等一会儿，让紧接着的截图进入同一批，再开始拼接。\n打开「快捷指令自动拼接」后，从快捷指令、小组件或 Siri 触发时会自动拼接新截图。")
                }

                Section("更多") {
                    NavigationLink {
                        AutomationGuideView()
                    } label: {
                        Text("自动化的其它用法")
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .fullScreenCover(isPresented: $showWizard) {
                AutoSetupWizard()
            }
        }
    }
}

struct AutomationGuideView: View {
    @Environment(\.openURL) private var openURL
    @State private var showWizard = false
    @StateObject private var importer = ShortcutImportModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("最省事的用法：点一次，装好「截屏时」自动化")
                    .font(.title3).fontWeight(.semibold)

                Button {
                    showWizard = true
                } label: {
                    Label("一步步配置截图自动化", systemImage: "bolt.badge.clock.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                group("① 一键添加（推荐）") {
                    step(1, "点上面的「一步步配置截图自动化」，跟着 5 步向导走完：下载快捷指令 → 打开快捷指令 → 打开「已启用」 → 允许删除时无须确认。")
                    step(2, "快捷指令自带「截屏时」触发器，导入后在快捷指令里把「已启用」打开即可。")
                    step(3, "以后连续截 2 张以上，什么都不用按：自动拼成长图 → 存相册 + 进剪贴板，灵动岛和锁屏都有进度。")
                }

                Button {
                    importer.begin { u in
                        openURL(u)
                    }
                } label: {
                    HStack(spacing: 8) {
                        if importer.busy { ProgressView().tint(.white) }
                        Label(importer.busy ? "正在获取快捷指令…" : "一键添加快捷指令（自带截屏自动化）", systemImage: "square.and.arrow.down")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(importer.busy)

                Text("说明：自动挑能连上的线路（jsDelivr → GitHub 代理 → raw）；都连不上会让你改成本地导入。导入后去「设置 → App → 快捷指令 → 进阶」把「允许删除时无须确认」打开。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                group("② 不用配置的一键入口") {
                    step(1, "桌面小组件：长按桌面空白处 → 左上角「编辑」→「添加小组件」→ 搜 LoomShot → 选「一键长截图」。")
                    step(2, "锁屏 / 控制中心：右上角下拉控制中心 → 长按空白 →「添加控制」→ 选「LoomShot 一键长截图」；也能绑到操作按钮。")
                    step(3, "连续截几张图后，点一下它，App 会打开并立刻拼好长图。")
                }

                group("③ 说一声就行") {
                    step(1, "对 Siri 说：「嘿 Siri，用 LoomShot 获取长截图」。")
                    step(2, "或 Spotlight 搜「获取长截图」→ 点运行。")
                }

                group("④ 手动加一次（备选）") {
                    step(1, "点「新建快捷指令」→ 搜索「获取长截图」→ 加进去 → 完成。")
                    step(2, "「快捷指令」→「自动化」→ 右上角 + → 选「截屏时」（没有就选「打开照片」/「App 打开时」）→ 立即运行 → 关掉「运行前询问」。")
                    step(3, "动作选刚做的那条快捷指令。")
                }
            }
            .padding(18)
        }
        .navigationTitle("自动化的其它用法")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showWizard) {
            AutoSetupWizard()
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

    @ViewBuilder
    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n).")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
    }
}
