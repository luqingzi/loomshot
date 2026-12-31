# LoomShot 复刻（无会员）

把连续截取的 iPhone 截图自动拼成一张长图。功能对齐 App Store 上的 LoomShot（id6842757662），去掉了会员/付费机制，全部功能默认可用。

## 功能对照

| LoomShot | 本复刻 |
| --- | --- |
| 自动识别连续截图的重叠并拼接 | ✓ `StitchEngine`：固定界面条检测（状态栏/导航栏/底部指示条）+ 灰度缩略图模板匹配 + 全分辨率像素级精修 |
| 快捷指令动作「获取长截图」 | ✓ `GetLongScreenshotIntent`（App Intents，可在快捷指令里搜索到，支持 Siri 短语） |
| 截图自动化（截屏时 / 打开照片时触发） | ✓ 自动化引导页 + 快捷指令自动化；连拍等待时间 1–10 秒 |
| 手动微调每条接缝 | ✓ `EditorView`：黄色手柄点一下拖动对齐，实时预览，保存后入库 |
| 图片格式 PNG / JPEG（90%） | ✓ 设置里切换 |
| 输出清晰度 标准 / 高清 / 原图 | ✓ 720 / 1080 / 原始像素 |
| 保存最新长截图到相册 | ✓ |
| 复制最新长截图到剪贴板 | ✓ |
| 成功输出后删除原始截图 | ✓ |
| 手动拼接并保存后删除原图 | ✓ |
| 需要手动拼接时通知 | ✓ 本地通知 + 草稿卡片 |
| 灵动岛 / 锁屏实时活动 | ✓ Widget 扩展：进度、完成/失败状态，点击回到 App |
| 历史 / 草稿管理 | ✓ 结果列表、详情、重新微调、分享、删除 |
| 从相册选图手动拼接 | ✓ 多选最多 40 张，自动分析后进入编辑器 |

## 一键用法（最省事）

- **一键装好自动化**：App 首页或「设置 → 一键入口与自动化」里点「一键添加快捷指令」——导入的是**已签名、且自带「截屏时」自动化触发器**的快捷指令（`shortcuts/LoomShot-Auto.shortcut`，源文件 `shortcuts/make_shortcut.py`）。导入后在「快捷指令 → 自动化」把新出现的那条打开、关掉「运行前询问 / 运行时通知」即可。

- **桌面 / 锁屏小组件**：长按桌面 → 添加小组件 → 搜 LoomShot → 「一键长截图」。点一下 → 打开 App → 立刻拼好新截图。锁屏与控制中心同样可选「LoomShot 一键长截图」控件（可绑操作按钮）。
- **打开即拼**：连续截 2 张以上后打开 LoomShot，自动检测到新截图就直接开始拼接（设置里可关）。
- **Siri / Spotlight**：说「嘿 Siri，用 LoomShot 获取长截图」，或 Spotlight 搜「获取长截图」点运行，无需配置。
- **全自动**：快捷指令 → 自动化 → 触发「截屏时」（或「打开照片」「App 打开时」）→ 动作「获取长截图」，之后截完自动出长图。

## 安装

1. 下载 Actions 产出的 `LoomShot-unsigned.ipa`。
2. 用自己的签名证书签名（轻松签 / 爱思 / Sideloadly / TrollStore 等）后安装。
3. 首次打开允许「照片」完全访问，自动化需要读截图 + 写长图 + 删除原图。

## 配置截图自动化

1. 快捷指令 App → 新建快捷指令 → 添加操作「获取长截图」（LoomShot 提供）。
2. 自动化 → 新建 → 触发方式选「截屏时」（没有就选「打开照片」或「App 打开时」）→ 立即运行 → 选刚才的快捷指令。
3. 之后连续截 2 张以上，就会自动拼成长图，并存相册 / 复制剪贴板。

## 结构

- `LoomShot/StitchEngine.swift` — 拼接算法（固定条检测、模板匹配、精修、合成、编码）
- `LoomShot/StitchRunner.swift` — 自动流程调度（照片权限、批次、输出、草稿）
- `LoomShot/Intent/` — App Intents（`Intents.swift`）
- `LoomShot/EditorView.swift` — 手动拼接编辑器
- `LoomShot/HomeView.swift` / `SettingsView.swift` — 主页、历史、设置
- `Shared/LoomActivityAttributes.swift` + `LoomShotWidget/` — 灵动岛 / 锁屏实时活动、一键长截图小组件（桌面/锁屏）、控制中心控件
- `Shared/QuickActions.swift` — 「一键长截图」App Intent（小组件/控制中心/操作按钮共用）
- `.github/workflows/build.yml` — GitHub Actions 无签名构建，产出 `LoomShot-unsigned.ipa`
