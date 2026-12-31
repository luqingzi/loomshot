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
    @AppStorage(PrefKey.waitSeconds) private var waitSeconds: Int = 3
    @AppStorage(PrefKey.manualNotify) private var manualNotify: Bool = true
    @AppStorage(PrefKey.autoStitchOnOpen) private var autoStitchOnOpen: Bool = true

    var body: some View {
        NavigationStack {
            Form {
                Section("处理") {
                    Text(model.status.isEmpty ? "还没有处理记录。" : model.status)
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

                    Toggle("保存最新长截图到相册", isOn: $savePhotos)
                    Toggle("复制最新长截图到剪贴板", isOn: $copyClipboard)
                    Toggle("成功输出后删除原始截图", isOn: $deleteOriginals)
                    Toggle("手动拼接并保存后删除原图", isOn: $deleteAfterManual)
                } header: {
                    Text("输出")
                } footer: {
                    Text("PNG 无损保存；JPEG 使用 90% 编码质量，文件通常更小。原图清晰度配合 PNG 可避免有损编码。\n标准降低分辨率以节省内存；高清保留更多细节；原图按原始像素输出，超长图会占用较多内存。")
                }

                Section {
                    HStack {
                        Text("快捷指令状态")
                        Spacer()
                        Text("动作可用")
                            .foregroundStyle(.secondary)
                    }
                    Picker("连拍等待时间（秒）", selection: $waitSeconds) {
                        ForEach(1...10, id: \.self) { s in
                            Text("\(s)").tag(s)
                        }
                    }
                    .pickerStyle(.menu)

                    Toggle("打开 App 时自动拼接新截图", isOn: $autoStitchOnOpen)
                    Toggle("需要手动拼接时通知", isOn: $manualNotify)

                    NavigationLink {
                        AutomationGuideView()
                    } label: {
                        Text("一键入口与自动化")
                            .foregroundStyle(.blue)
                    }
                } header: {
                    Text("自动化")
                } footer: {
                    Text("连拍等待时间：每次触发后先等几秒，让紧接着的截图进入同一批，再开始拼接。")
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
        }
    }
}

struct AutomationGuideView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("最省事的用法：点一次，装好「截屏时」自动化")
                    .font(.title3).fontWeight(.semibold)

                group("① 一键添加（推荐）") {
                    step(1, "点下面的「一键添加快捷指令」，系统弹出卡片后点「添加快捷指令」。")
                    step(2, "打开「快捷指令」→ 底部「自动化」，会看到多出一条「截屏时」自动化：点进去打开开关，运行方式选「立即运行」，把「运行前询问」和「运行时通知」都关掉，点完成。")
                    step(3, "以后连续截 2 张以上，什么都不用按：自动拼成长图 → 存相册 + 进剪贴板，灵动岛和锁屏都有进度。")
                }

                Button {
                    if let u = LoomShortcutLink.importURL {
                        openURL(u)
                    }
                } label: {
                    Label("一键添加快捷指令（自带截屏自动化）", systemImage: "bolt.badge.clock.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Text("说明：快捷指令里的自动化导入后默认是关着的，「快捷指令 → 自动化」里把它打开就好。如果点了没弹卡片，用下面「手动加一次」作为备选。")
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

                Divider()

                Text("另外，只要打开 LoomShot（或从任何一键入口打开），发现 2 张以上新截图就会自动开始拼接，不用再按任何按钮。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button {
                    open("shortcuts://create-shortcut")
                } label: {
                    Label("新建快捷指令", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)

                Button {
                    open("shortcuts://")
                } label: {
                    Label("打开快捷指令", systemImage: "arrow.up.forward.app")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)

                Text("提示：如果自动化没有触发，检查「快捷指令」→「自动化」里那条自动化是否打开，以及 LoomShot 的相册权限是否为「完全访问」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .navigationTitle("一键入口与自动化")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func open(_ s: String) {
        if let url = URL(string: s) {
            openURL(url)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline).fontWeight(.semibold)
                .foregroundStyle(.orange)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.caption).fontWeight(.bold)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.orange.opacity(0.18)))
                .foregroundStyle(.orange)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
