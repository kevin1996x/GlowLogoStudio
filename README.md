# GlowLogoStudio

<img src="docs/previews/app-icon.png" width="96" alt="GlowLogoStudio 发光 L 应用图标">

**让 MacBook 背面的发光 Logo 成为一盏懂你工作状态的灯。**

简体中文 · [English](README.en.md)

GlowLogoStudio 是一款面向具有实体发光 Apple Logo 的 MacBook Pro 的本地 macOS 菜单栏工具。在控制亮度和灯效之外，你可以让 Logo 随 AI 编程任务、电量、充电状态和声音变化。

> **v1.0.1 · 正式版**　集成 Sparkle 签名自动安装；采用 ad-hoc 签名，未经 Apple 公证。

<img src="docs/previews/menu-controls-dark.png" width="320" alt="GlowLogoStudio 灯效及设置菜单（节选）">

<sub>v1.0.0 灯效模式及设置菜单的离屏渲染节选，省略顶部硬件 Logo 预览，并非实机灯光照片。</sub>

## 功能一览

| 功能 | 使用场景 |
| :--- | :--- |
| 灯光控制 | 开关、亮度、电量亮度、充电呼吸；常亮、呼吸、脉冲、心跳、双闪、灯塔、烛光、摩尔斯电码 |
| AI 状态灯 | 本地 Codex、Claude Code Hooks；四种状态分别配置灯效、亮度、速度，支持预览和多会话优先级 |
| 智能省电 | 夜间限亮、电池供电亮度上限、低电量熄灯、锁屏暂停，均可独立开启 |
| 声音响应 | 系统音频或麦克风；音量、低频起音检测（约 30–180 Hz），可调灵敏度 |
| 控制中心 | Logo 开关、灯光模式循环（含 AI 联动）、亮度循环 |
| 版本管理 | 检查更新、每日自动检查、可选签名自动安装、关于；默认不联网 |
| 临时暂停 | 10/30/60/120 分钟或自定义 1–1440 分钟熄灯，到期或手动恢复，保留主开关与当前模式 |
| 个性化 | 可隐藏菜单栏图标、紧凑菜单、简体中文默认 / English 可选（重启生效）、登录时启动、满足条件时合盖发光 |

本项目基于 [Ark0N/LogoLight](https://github.com/Ark0N/LogoLight)。底层硬件接口、基础灯效和部分功能继承自上游，四状态 AI 联动、智能省电、扩展声音模式、紧凑双语界面及额外控制中心控件是 GlowLogoStudio 的主要扩展。详见 [与 LogoLight 的对比](docs/COMPARISON.md)。

[下载 v1.0.1](https://github.com/kevin1996x/GlowLogoStudio/releases/tag/v1.0.1) · [版本变更](CHANGELOG.md)。

## 快速开始

### 1. 检查兼容性

| 项目 | 要求 |
| :--- | :--- |
| 硬件 | 配备可控制的实体发光 Logo / PROLED XDR 显示屏的 MacBook Pro；并非所有 MacBook 都支持 |
| 主应用 | macOS 14+（代码部署目标）；已验证的开发环境为 Apple silicon、macOS 27.3.1；当前完整发行包为 ARM64 |
| 声音联动 | macOS 14.2+，需要对应的系统录音 / 系统音频权限 |
| 控制中心 | macOS 26+，构建扩展需完整 Xcode 26+ |
| 工具链 | Swift 6、含 macOS 26+ SDK 的 Xcode 或 Command Line Tools；可选 AI 桥接需 Python 3.8+ |

本应用通过非公开 CoreBrightness 接口访问 LED。macOS 更新可能影响兼容性；部署目标不等同于设备实测覆盖。请勿为了控制 Logo 而关闭 SIP、绕过 Gatekeeper 或强行提权。

### 2. 安装应用（推荐完整版本）

| Release 附件 | 内容 |
| :--- | :--- |
| [`GlowLogoStudio-1.0.1.zip`](https://github.com/kevin1996x/GlowLogoStudio/releases/download/v1.0.1/GlowLogoStudio-1.0.1.zip) | 完整应用，含 macOS 控制中心扩展 |
| [`GlowLogoStudio-1.0.1-source.zip`](https://github.com/kevin1996x/GlowLogoStudio/releases/download/v1.0.1/GlowLogoStudio-1.0.1-source.zip) | 源码、构建脚本和开发文档；供审阅与二次开发 |

从本项目的 [GitHub Releases](https://github.com/kevin1996x/GlowLogoStudio/releases) 下载完整版 ZIP，解压并将 `GlowLogoStudio.app`拖入「应用程序」。先退出其他 Logo 控制应用，再打开 GlowLogoStudio。

**首次启动：** 此版本尚未经过 Apple 公证。若出现无法验证开发者或未公证提示，仅在确认下载来源可信、文件 SHA-256 与 Release 附带的校验文件一致且理解风险后，参照 [Apple 官方说明](https://support.apple.com/zh-cn/102445)，尝试打开应用后进入「系统设置 → 隐私与安全性 → 仍要打开」，按提示确认单个应用的例外。若系统报告恶意软件、文件损坏或设备管理禁止安装，请停止并核实，不要关闭 Gatekeeper、SIP 或删除隔离属性。不愿接受风险可选择审阅源码后本地构建。

**更新与卸载：** 更新前退出旧版，并将其备份到「应用程序」以外。品牌更名保留原 Bundle ID、设置键及 AI 状态目录，旧 Hook 在其脚本路径仍有效时可继续使用。不要同时运行新旧版。卸载时先关闭登录启动、退出应用，按需移除控制中心控件，再删除 App；已配置的 AI Hook 需另行移除。

### 3. 从源码构建

在 Mac 的源码根目录执行：

```sh
make app
open build/GlowLogoStudio-MenuBar.app
```

如需完整的三个控制中心控件（推荐），执行：

```sh
make controls
open build/GlowLogoStudio.app
```

两者默认采用本地 ad-hoc 签名，不会自动安装或覆盖旧版。请先退出其他 Logo 控制软件，只运行其中一个版本。完整工具链、签名验证、升级和问题排查见 [构建指南](docs/BUILD.md)。

### 4. 使用菜单栏

点击 GlowLogoStudio 图标打开菜单；按住 Option 点击可快速开关 Logo。菜单中调节主亮度、选择灯效或进入 AI 模式。主亮度滑块的 0% 是最暗档，不等同于手动关闭；AI 状态设为 0% 则会临时熄灯。首页提供所有灯效，主菜单直接提供动画速度、声音联动设置及临时暂停；电量跟随与充电呼吸在首页并列，更多设置集中省电、合盖、应用和版本管理选项。

- **临时暂停灯光**：主菜单中选 10、30、60、120 分钟，或输入 1–1440 分钟的整数自定义时长。到期或选「立即恢复」会重新评估当前设置；暂停只在本次应用运行期间有效，退出应用后清除。睡眠时间计入暂停期限。控制中心开关显示逻辑开关而非临时发光状态。
- **隐藏图标**：在更多设置 → 隐藏菜单栏图标中确认；隐藏不等于退出应用。后台启动保留隐藏状态。再次打开已经运行的 GlowLogoStudio 可恢复；如果尚未运行，则先启动、再打开一次。该恢复入口需要在目标 Mac 上验证。

更多设置中，自动更新、开机启动、隐藏菜单栏图标按照真实已保存设置显示对勾；尚待系统批准的开机启动显示横线提示。取消或恢复图标后，相应对勾消失。

## 灯光模式

| 模式 | 视觉效果 |
| :--- | :--- |
| 常亮 | 稳定亮度 |
| 呼吸 | 平滑渐亮、渐暗 |
| 脉冲 | 短促亮起后逐渐减弱 |
| 心跳 | 一组双拍后停顿 |
| 双闪 | 两次短闪后较长间隔 |
| 灯塔 | 周期性明亮闪光 |
| 烛光 | 不规则、柔和的亮度起伏 |
| AI 联动 | 依据本地 AI 事件及状态映射 |
| 声音联动 | 随音量或低频起音变化 |
| 摩尔斯电码 | 根据输入内容播放点划、停顿，实时预览 |

鼠标移到模式上可查看说明。手动动画有六档速度；AI 状态使用各自配置，声音联动不适用统一速度。

## 本地 AI 联动

| 工具 | 当前兼容性 |
| :--- | :--- |
| Codex、Claude Code | 已提供本地 Hook 适配，支持四状态，需配置 |
| DeepSeek Harness | 官方实验兼容桥可部分接入工作/完成，需配置验证 |
| WorkBuddy / CodeBuddy | CodeBuddy CLI 事件可适配；WorkBuddy 办公桌面版待验证 |
| Gemini CLI | 有官方 Hook 事件，需新增适配器；网页聊天不直接支持 |

详细事件、限制及官方来源见 [AI 联动兼容性指南](docs/AI-HOOKS.md)。

启用菜单中的 AI 联动。默认灯效及状态如下：

| 状态 | 默认灯效 |
| :--- | :--- |
| 空闲、任务中断 | 常亮 |
| 工作中 | 呼吸 |
| 等待权限确认 | 脉冲 |
| 本轮响应结束 | 心跳，约 10 秒 |

在 AI 设置中，每种状态可选择灯效（含熄灯）、0–100% 亮度（每 5% 一档）或按电量限制，0.5–2 倍动画速度。完成提示时长可设置为 3–60 秒。预览不自动保存，手动关闭 Logo 时不会强行点亮。

多会话优先级：等待确认 > 工作 > 完成 > 空闲。完成指一轮响应结束，不代表整个项目交付。AI 模式暂时停用充电呼吸，首页复选框置灰但仍显示保存的充电偏好；退出 AI 后恢复。

生成 Hook 配置模板后，按 [AI 联动指南](docs/AI-HOOKS.md) 审查并手动合并至本地工具的已有配置；不会自动安装或信任 Hook。

```sh
python3 integrations/agent_signal.py --config codex
python3 integrations/agent_signal.py --config claude
```

无需启动 AI 客户端即可测试灯效，指南中另有手动模拟指令及排查流程。远程机器或云环境中的 Hook 不会自动传送至本地 Mac。

## 控制中心快捷控件

使用控制中心构建版本，在 macOS 控制中心选择「编辑控件」，搜索 GlowLogoStudio 后按需添加：

| 控件 | 行为 |
| :--- | :--- |
| Logo 开关 | 打开 / 关闭灯光 |
| 灯光模式 | 常亮 → 呼吸 → 脉冲 → 心跳 → 双闪 → 灯塔 → 烛光 → AI 联动循环 |
| 亮度 | 10% → 25% → 50% → 75% → 100% → 当前电量循环 |

固定亮度档会关闭全局电量亮度；AI 自定义亮度接管时禁止主亮度修改；切换手动灯效会离开 AI 模式，不会启动麦克风。亮度与灯效调整不会打开手动关闭的 Logo；AI、电量与省电规则仍会限制实际亮度。

## 隐私与安全

- 上次摩尔斯电码输入及应用偏好保存在本地；不要输入不希望保留的敏感文字。
- AI 桥接只在本地保存状态和时间戳，以会话标识散列作为文件名，不保存聊天、提示词或代码，不发送网络请求。
- 声音联动只在使用时于内存分析音量和低频起音，不录制文件或上传音频；麦克风需单独授权。
- 智能省电是临时限制，保留保存的亮度和手动开关状态。合盖发光可能阻止睡眠并增加耗电、发热；不要将仍然唤醒的 Mac 放进包里。
- 更新检查仅在配置 GlowLogoStudio 仓库且手动检查或启用自动检查时访问 GitHub 发布元数据；不会上传灯效、音频或 AI 信号。正式 Sparkle 更新须验证签名。
- 主应用入口禁用上游管理员命令及免密 sudoers 后备路径，硬件不兼容时不自动提权。

详见 [安全说明](SECURITY.md)。

## 更新机制

「更多设置 → 检查更新 / 自动更新 / 关于」。从 GitHub Release 下载的 v1.0.0 完整版配置本项目的官方仓库，可手动检查稳定版本或选择每日自动检查提醒，再自行前往 Release 下载更新。不自动下载或安装；源码默认构建不配置仓库，不执行网络更新检查，也不会查询上游 LogoLight 版本。1.0.1 完整发行包集成 Sparkle 2.11.2：更多设置 → 自动更新，可独立开启每日检查及自动下载安装通过 EdDSA 验签的正式版本，通常退出后安装，必要时重启。两项默认关闭，旧版检查偏好保留但不授予自动安装权限。签名更新源上线后可在线检查、验证并安装后续更高版本。未公证版本可能需要 macOS 安全确认。详见 [更新发布指南](docs/UPDATES.md)。

## 常见问题

- **灯光无法开启？** 确认具备实体发光 Logo、私有硬件接口可用，且其他 Logo 软件已退出。主应用部署目标不是实测兼容保证。
- **亮度滑块置灰？** 跟随电量、AI 自定义亮度或正在生效的省电/暂停规则接管时，首页显示有效亮度。切换模式或解除相应规则后恢复手动设置。
- **AI 灯光没变化？** 确认 AI 模式、Hook 信任配置、当前亮度与电源策略；参考上述联动指南。云端 Hook 不会自动传到本机。
- **声音联动没反应？** 检查所选音频来源和系统权限；无需为此关闭系统安全设置。
- **控制中心找不到控件？** 确认使用完整版且系统为 macOS 26+。旧 AI 专用控件可手动移除，AI 已合并至模式切换。
- **菜单栏图标消失？** 可能启用了隐藏。重新打开运行中的应用以恢复；仍需目标机验证。
- **为何没有自动下载更新？** 确认自动下载安装已开启且正式签名更新源已上线并提供更高版本；公开 1.0.0 仍需手动升级。
- **合盖后灯不亮？** 合盖行为受电源、系统睡眠和私有接口约束。不要用关闭系统安全或强行保持唤醒的方式修复。

## 测试和开发

```sh
make test-portable  # Linux / macOS：Python Hook 与静态构建文件检查
make test           # macOS：上面的检查 + Swift 测试
```

v1.0.1 原生验证：383 项 Swift、8 项 Python 测试全部通过，双语界面烟雾测试通过。详见 [验证记录](docs/VALIDATION.md) 与 [发布前代码和安全复查](docs/RELEASE-REVIEW.md)。

实际 LED、菜单栏恢复、音频与控制中心交互仍需实机验证。详见 [验证记录](docs/VALIDATION.md)。

开发资料：[架构](docs/ARCHITECTURE.md) · [构建与发布检查](docs/BUILD.md) · [后续路线图](docs/ROADMAP.md) · [功能对比](docs/COMPARISON.md)

请勿将个人 Hook 配置、会话状态、签名凭据、构建产物或私人路径提交到公共仓库。

### 二次开发与贡献

- `Sources/LogoLightCore/`：硬件、灯效、安全读取、IPC 与电源逻辑。
- `Sources/LogoLight/`：AppKit 菜单、设置、实时预览与版本管理。
- `Sources/LogoLightTests/`：可替换硬件/音频的 Swift 回归测试。
- `Controls/`：WidgetKit 与 App Intents 控制中心扩展。
- `integrations/`、`scripts/`：本地 Hook、构建与测试；`Resources/` 为图标和本地化。
- 新特性先增加回归测试，运行 `make test` 并在目标设备验证；保持双语文档一致，保留 MIT 许可及上游署名。分叉项目应选独立 Bundle ID、发布源及品牌，不能沿用未经许可的签名密钥。

## 致谢与许可证

GlowLogoStudio 是独立衍生项目，基于 [Ark0N/LogoLight](https://github.com/Ark0N/LogoLight) 的 MIT 许可源码，固定基线为 [5572bd8](https://github.com/Ark0N/LogoLight/tree/5572bd8c88ab1a380ed026c198a3ca1270f2e40c)（上游版本 1.4.1）。保留原始硬件控制、灯效及框架，感谢原作者和贡献者。

本项目并非从零实现，也不包含付费 Backglow 代码；不隶属于 Apple、Backglow 等第三方产品。采用独立设计的发光 L 图标，保留上游版权及许可声明。

MIT License · [原始许可证](LICENSE)（Copyright © 2026 Ark0N）· [来源声明](NOTICE.md)

**名称与商标：** GlowLogoStudio 为独立项目名称；公开网络初查未发现完全同名软件，不代表已完成商标注册或法律清查。Apple、Mac、MacBook Pro 为 Apple Inc. 商标，仅用于说明兼容设备。项目使用独立 L 应用图标；首页、摩尔斯和 AI 的实时预览仅用系统苹果图符示意实机灯光，不作为品牌标志，也非 Apple 官方产品。此说明不代表取得图符许可或完成商标法律清查。见 [来源与许可声明](NOTICE.md) 和 [发布检查](docs/RELEASE-REVIEW.md)。
