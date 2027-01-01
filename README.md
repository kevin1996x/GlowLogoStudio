# GlowLogoStudio

<img src="docs/previews/app-icon.png" width="96" alt="GlowLogoStudio 发光 L 应用图标">

**让 MacBook 背面的发光 Logo 成为一盏懂你工作状态的灯。**

简体中文 · [English](README.en.md)

GlowLogoStudio 是一款独立开源的原生 macOS 菜单栏工具，为兼容的实体发光 Logo MacBook Pro 提供灯效、AI 状态、声音和电源联动。

[下载最新版](https://github.com/kevin1996x/GlowLogoStudio/releases/latest) · [版本记录](CHANGELOG.md) · [赞助开发者](#support)

<img src="docs/previews/menu-dark.png" width="320" alt="GlowLogoStudio 完整中文首页：硬件 Logo 预览、亮度、灯效和设置菜单">

<sub>应用完整首页的 AppKit 离屏渲染，顶部为软件内的灯光预览，并非实机灯光照片。</sub>

## 主要功能

- **十种模式**：常亮、呼吸、脉冲、心跳、双闪、灯塔、烛光、AI 联动、声音联动、摩尔斯电码；主亮度、动画速度及实时预览。
- **AI 状态灯**：本地 Codex 与 Claude Code 的四状态灯效可独立配置，支持多会话优先级、亮度和速度调节。
- **智能省电**：跟随电量、充电呼吸、电池供电限亮、夜间限亮、低电量熄灯、锁屏暂停；支持临时暂停 1–1440 分钟，到期或手动恢复。
- **声音联动**：系统音频或麦克风，音量或低频起音检测、可调灵敏度。
- **快捷控制**：三个控制中心控件（开关、灯光模式、亮度）；登录启动、隐藏菜单栏图标、简体中文和 English。

本项目基于 [Ark0N/LogoLight](https://github.com/Ark0N/LogoLight)，保留上游硬件接口和基础灯效，扩展了 AI、声音、省电、双语界面及控制中心功能。见 [功能对比](docs/COMPARISON.md)。

## 兼容性

| 项目 | 要求 |
| --- | --- |
| 硬件 | 具备可控实体发光 Logo 的 MacBook Pro；并非所有 MacBook 均支持 |
| 主应用 | macOS 14+（代码部署目标）；当前完整发行包为 ARM64，开发验证环境为 Apple silicon、macOS 27.3.1 |
| 声音联动 | macOS 14.2+，需相应音频权限 |
| 控制中心 | macOS 26+，构建扩展需要完整 Xcode 26+ |

本应用使用非公开 CoreBrightness 接口，系统更新可能影响兼容性。部署目标不代表所有设备已实测；不要为控制灯光而关闭 SIP、Gatekeeper 或强行提权。

## 安装与使用

1. 在 [GitHub Releases](https://github.com/kevin1996x/GlowLogoStudio/releases/latest) 下载完整版应用 ZIP；源码归档供审阅和二次开发。核对 Release 提供的 SHA-256 校验值。
2. 解压，将 `GlowLogoStudio.app` 拖入「应用程序」。先退出其他 Logo 控制软件，再启动应用。
3. 点击菜单栏图标选择灯效、调整亮度和速度；Option 点击可快速切换 Logo 开关。控制中心版可在 macOS 的「编辑控件」中搜索 GlowLogoStudio，添加开关、灯光模式或亮度控件。

**安全提醒：** 当前发行包采用 ad-hoc 签名，未经 Apple 公证。若出现无法验证开发者提示，仅在确认来源可信、校验一致并理解风险后，参照 [Apple 官方说明](https://support.apple.com/zh-cn/102445)，尝试打开应用后进入「系统设置 → 隐私与安全性 → 仍要打开」，逐个应用确认。遇恶意软件、文件损坏或设备管理限制，应停止核实；不要删除隔离属性或关闭系统保护。不愿承担风险可审阅源码后本地构建。

主亮度 0% 为最暗档；手动关闭 Logo 才关闭逻辑开关，AI 状态 0% 则临时熄灯。AI、跟随电量或省电规则接管时可能禁用主亮度。临时暂停仅本次运行有效，睡眠时间计入期限。隐藏菜单栏图标后可尝试再次打开运行中的应用恢复图标；仍需目标机验证。升级前退出旧版并备份，不同时运行多个版本；卸载时关闭登录启动、移除控件、退出后删除应用，手动配置的 Hook 需另行移除。

## AI 联动

直接支持本地 **Codex、Claude Code** 的 Hook，默认灯效如下：

| 状态 | 默认灯效 |
| --- | --- |
| 空闲 / 中断 | 常亮 |
| 工作中 | 呼吸 |
| 等待权限确认 | 脉冲 |
| 本轮响应结束 | 心跳（10 秒，可调） |

保留源码中的 Hook 脚本，进入源码目录生成模板，审阅后**合并**至已有客户端配置，并按客户端要求信任：

```sh
python3 integrations/agent_signal.py --config codex
python3 integrations/agent_signal.py --config claude
```

等待确认优先于工作、完成和空闲；完成仅表示本轮响应结束。手动关闭灯光不会被 Hook 强行打开。DeepSeek Harness 实验兼容桥仅可能支持部分事件；CodeBuddy CLI 需要适配，WorkBuddy 桌面版未验证，Gemini CLI 还需专用适配。网页聊天、远程机及云端任务不会自动转发本地事件。见 [AI 联动指南](docs/AI-HOOKS.md)。

## 更新与隐私

- 完整发行包的 Sparkle 签名更新可在「更多设置 → 自动更新」独立开启每日检查和自动下载安装；默认均关闭。仅接受经过 EdDSA 验签的官方更新源和归档，通常退出时安装，必要时重启；未公证版本可能仍需 macOS 确认。已有检查权限不等于安装权限。默认源码构建不配置更新源、不自动联网。详见 [更新发布指南](docs/UPDATES.md)。
- AI 桥接仅本地保存散列会话标识对应的状态和时间戳，不保存聊天、提示词、代码或发送网络请求，不替你授权。声音仅在内存分析，不录制、不上传，麦克风需单独授权。偏好和上次摩尔斯电码消息保存在本地。
- 不自动执行管理员命令。合盖发光可能增加耗电和发热；不要将仍唤醒的 Mac 放入包内。具体权限、限制见 [安全说明](SECURITY.md)。

## 从源码构建与贡献

Swift 6、macOS 26+ SDK；AI Hook 需 Python 3.8+。在源码根目录执行：

```sh
make app          # build/GlowLogoStudio-MenuBar.app
make controls     # build/GlowLogoStudio.app（完整 Xcode）
make test         # macOS：Swift 和 Python 测试
make test-portable # Linux / macOS：Python 与静态检查
```

两种构建默认本地 ad-hoc 签名，不自动安装或覆盖旧版。源码结构：`Sources/LogoLightCore/`（硬件与逻辑）、`Sources/LogoLight/`（AppKit）、`Sources/LogoLightTests/`（测试）、`Controls/`（WidgetKit）、`integrations/`（Hook）、`scripts/`（构建工具）。

欢迎反馈问题、提交 PR。请新增回归测试，在目标硬件验证，保持双语文档一致，不提交个人 Hook、会话数据、构建产物或签名凭据。分叉项目应使用独立 Bundle ID、发布源、品牌及签名密钥。

[构建指南](docs/BUILD.md) · [架构](docs/ARCHITECTURE.md) · [验证记录](docs/VALIDATION.md) · [发布安全复查](docs/RELEASE-REVIEW.md) · [路线图](docs/ROADMAP.md)

## 赞助开发者 <a id="support"></a>

项目免费开源。如果它对你有帮助，欢迎[在爱发电自选金额赞助](https://afdian.com/a/kevin1996)，支持后续开发维护。赞助纯属自愿，不解锁或限制任何功能；认证及支付可用性以平台页面为准。Star、Issue、PR 和分享同样是支持。

## 致谢与许可

本项目基于 [Ark0N/LogoLight](https://github.com/Ark0N/LogoLight) 的 MIT 许可源码，固定基线 [5572bd8](https://github.com/Ark0N/LogoLight/tree/5572bd8c88ab1a380ed026c198a3ca1270f2e40c)。感谢原作者及贡献者；不包含付费 Backglow 代码。

MIT · [原始许可证](LICENSE)（Copyright © 2026 Ark0N）· [来源声明](NOTICE.md)

GlowLogoStudio 使用独立 L 图标；首页、AI 与摩尔斯预览中的系统苹果图符仅示意实体灯光，不作为品牌。Apple、Mac、MacBook Pro 是 Apple Inc. 商标，仅说明兼容性；项目非 Apple 官方或关联产品，此声明不代表取得图符许可或完成商标法律清查。
