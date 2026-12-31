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

                    Toggle("需要手动拼接时通知", isOn: $manualNotify)

                    NavigationLink {
                        AutomationGuideView()
                    } label: {
                        Text("配置截图自动化")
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
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("让截图自动变成一张长图")
                    .font(.title3).fontWeight(.semibold)

                step(1, "打开「快捷指令」App，点右上角 + 新建一条快捷指令。")
                step(2, "点「添加操作」，搜索并添加「获取长截图」（图标是叠起来的方块，来自 LoomShot）。")
                step(3, "改个好记的名字（比如「拼长图」），点「完成」。")
                step(4, "切到「自动化」标签，点右上角 + 新建自动化。")
                step(5, "选触发方式：有「截屏时」就用它；没有的话，用「打开照片」或「App 打开时」都可以。")
                step(6, "选择「立即运行」并关闭「运行前询问」，动作里选刚才的「拼长图」。")

                Divider()

                Text("之后正常连续截 2 张以上截图，LoomShot 会自动把它们拼成一张长图，存进相册、复制到剪贴板，并且可以在灵动岛和锁屏看到进度。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button {
                    if let url = URL(string: "shortcuts://"), UIApplication.shared.canOpenURL(url) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("打开快捷指令", systemImage: "arrow.up.forward.app")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Text("提示：如果自动化没有触发，检查「快捷指令」→「自动化」里那条自动化是否开启，以及 LoomShot 的相册权限是否为「完全访问」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .navigationTitle("配置截图自动化")
        .navigationBarTitleDisplayMode(.inline)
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
