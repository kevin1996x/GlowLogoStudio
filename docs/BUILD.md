# 构建、测试与发布前检查

当前版本与构建号以项目根目录的 `VERSION` 和 `BUILD_NUMBER` 为准。在项目根目录执行以下命令。

## macOS 工具链

- 主应用部署目标 macOS 14.0；当前源码构建需要 macOS 26+ SDK 与 Swift 6。
- 菜单栏版可使用最新适配的 Xcode 或 Command Line Tools。
- 控制中心版需要完整 Xcode 26+（含 App Intents metadata processor 和 asset catalog 工具）；当前扩展构建脚本针对 arm64。
- 可选 AI 桥接需要 Python 3.8+。
- 实际硬件验证取决于 Mac 是否具有可控制的实体发光 Logo 及当前系统私有接口。

检查环境：

~~~sh
sw_vers
xcrun --sdk macosx --show-sdk-version
xcrun swift --version
python3 --version
make help
~~~

控制中心默认使用完整 Xcode 的工具链；如果 Xcode 安装位置不同，使用 STUDIO_XCODE_DIR 指向该版本的 Contents/Developer 目录，而不是改变系统全局开发工具设置。

## 构建与启动

~~~sh
make app
open build/GlowLogoStudio-MenuBar.app
~~~

或构建包含三项快捷控件的版本：

~~~sh
make controls
open build/GlowLogoStudio.app
~~~

两个构建变体及旧开发版具有相同的默认 bundle ID（为兼容偏好和旧控件保留），不宜同时运行；升级时先退出旧版，将旧应用备份移出「应用程序」后再打开新版本；优先退出原有 Logo 控制应用，再打开一个版本。菜单栏版默认 Debug，控制中心版使用 Release。构建脚本不会自动替换已有应用、安装到 /Applications、开启登录时启动或安装 Hook。相同输出路径已经存在时会停止，以避免覆盖；可以通过 Finder 保留备份或使用新的输出路径：

~~~sh
STUDIO_APP_PATH="build/GlowLogoStudio-dev.app" make app
~~~

支持的环境变量：

| 名称 | 用途 |
| --- | --- |
| VERSION | 应用版本，默认取 VERSION 文件 |
| BUILD_NUMBER | 构建号，默认取 BUILD_NUMBER 文件 |
| BUNDLE_ID | 宿主应用标识，默认 local.logostudio.LogoStudio |
| SIGN_IDENTITY | 签名身份，默认 -（ad-hoc） |
| STUDIO_APP_PATH | 自定义输出 .app 路径 |
| STUDIO_CONFIGURATION | 菜单栏版构建配置，debug 或 release |
| STUDIO_XCODE_DIR | 控制中心版完整 Xcode 的 Contents/Developer 路径 |
| STUDIO_GITHUB_REPOSITORY | 官方 GitHub OWNER/REPO（默认空，不联网） |
| STUDIO_ADHOC_SIGNED_UPDATES | 显式开启完整 controls 免费 EdDSA 更新，默认 0；不等同公证 |
| STUDIO_SPARKLE_ARCHIVE / STUDIO_UPDATE_FEED_URL / STUDIO_UPDATE_PUBLIC_KEY | 正式签名更新的可选构建配置，须同时提供，见 [更新发布指南](UPDATES.md) |

官方发行构建使用原有稳定 bundle ID 兼容偏好及 Control Center；签名更新构建另需固定 SDK、正式签名公钥与更新源，详见 [更新发布指南](UPDATES.md)。衍生项目应使用独立标识并避免覆盖本项目。Release 构建在签名前映射编译路径并清理调试路径；发布前检查二进制不含个人路径及凭据。

## 实机回归检查

- 模式卡片、六档速度、鼠标提示、临时暂停自定义时长、AI/声音速度接管与手动恢复。
- AI、跟随电量、充电呼吸、夜间/电池/锁屏/低电量省电限制及解锁恢复，不能强制点亮已关闭的 Logo。
- 摩尔斯实时 LED 与预览的短闪、长闪、间歇、循环、暂停/恢复、停止；关闭预览窗口不影响实际播放。
- 控制中心三个控件：开关、七种手动模式与 AI 循环、10/25/50/75/100% 与电量亮度循环；旧 AI 独立控件可以手动移除。
- 关于窗口反复打开、关闭及切换桌面，菜单图标隐藏/恢复与语言切换；声音权限、真实输入与麦克风授权。
- 合盖发光只在安全桌面环境测试，不要把仍然唤醒的 Mac 合盖放进包内。

## 验证

~~~sh
make test-portable  # Linux / macOS
make test           # macOS
~~~

Swift 测试运行器也可单独执行：

~~~sh
xcrun swift run LogoLightTests
~~~

本地包签名验证：

~~~sh
codesign --verify --strict --deep build/GlowLogoStudio-MenuBar.app
codesign --verify --strict --deep build/GlowLogoStudio.app
~~~

只读硬件诊断示例（根据已经构建的应用选择路径）：

~~~sh
build/GlowLogoStudio.app/Contents/MacOS/LogoLight --studio-diagnose
~~~

若不支持硬件或无法读取私有接口，不应尝试关闭 SIP、Gatekeeper 或强行提权。诊断正常不等同于全部灯效、权限及系统状态均已实测。

参见 [验证记录](VALIDATION.md) 中相应版本的原生构建记录。云端、模拟硬件及离屏窗口不能替代真实 LED、音频及控制中心交互测试。

## 菜单栏图标恢复

「更多设置 → 隐藏菜单栏图标」只隐藏图标，后台应用仍运行。重新打开正在运行的 GlowLogoStudio，预期通过系统 reopen 事件恢复。如果尚未运行，先启动应用、再打开一次。开发源码尚需验证目标系统的 Finder / Spotlight 实际行为；先验证恢复路径再考虑长时间隐藏。

## 更新、退出与卸载

若回退较旧的 0.5.0，先将 AI 状态中选用的新灯效换回旧版支持的模式并保存，防止旧版无法识别新枚举。使用同一个应用标识更新前，应先退出正在运行的 Logo 控制应用、保留旧版本供回退，然后选择新构建产物。不要让两个相同标识的开发版本同时运行。如果不再使用，先关闭应用内「登录时启动」，按需移除已添加的控制中心控件，正常退出应用，再从 Finder 删除相应 .app。AI Hook 是单独手动配置的，卸载应用不会自动移除，参考 [AI 联动指南](AI-HOOKS.md)。

## 开源发布前检查表

当前是源码整理开发稿，本地 ad-hoc 签名不是 Developer ID 签名或 Apple 公证。以下事项应在创建正式公开安装包前完成：

- [ ] 重新在受支持 Mac 上执行完整测试、菜单栏版和控制中心版构建，核对版本号、签名、权限。
- [ ] 实测开关、亮度、灯效、充电/跟随电量、AI 多会话、预览保存/取消，以及退出和重启后的配置。
- [ ] 用真实系统音频与麦克风验证声音联动、权限拒绝及取消；验证低电量、锁屏暂停、解锁恢复，确保不破坏手动关闭状态。
- [ ] 单独实测控制中心的开关、灯光模式（含 AI）、亮度档位及应用未启动时行为，与旧开关兼容；检查中英文及状态同步。
- [ ] 确认实际硬件/OS 范围，编成明确的实测兼容表，不能把部署目标当作硬件验证。
- [ ] 为项目选择独立图标，尤其是原版图标与品牌的区分；保留 MIT 许可、原作者署名与固定基线链接。
- [ ] 清查源码中的真实 Hook 配置、凭据、代码签名私钥、个人路径、会话信号、缓存、编译产物和本地历史，确认未随仓库提交。
- [ ] 确定公开项目的维护者、问题报告方式及版本策略；如提供直接下载的正式安装包，应进行有效 Developer ID 签名、Apple 公证及安装验证。
- [ ] 仅在正式发布准备完成后增加经过验证的下载链接、安装说明或分发渠道。

参见 [安全说明](../SECURITY.md)、[来源声明](../NOTICE.md) 与 [MIT 许可证](../LICENSE)。

## 后续 GitHub 开源流程（可选）

安装包发布与公开源码仓库是两项不同的工作；先完成源码、版权和实机验证，再决定是否公开。为了保留上游提交历史，推荐在维护者自己的 GitHub 账户上 Fork [LogoLight](https://github.com/Ark0N/LogoLight)，基于固定基线建立 GlowLogoStudio 的分支，并将本整理稿中的源码、构建脚本与文档有选择地合并进去。清楚地区分上游网站、旧安装脚本和仅属于 LogoLight 的发布说明；无需把这些内容当作 GlowLogoStudio 发行物。也可以创建独立仓库并保留完整 MIT LICENSE、NOTICE 和固定上游提交链接。

在实际发布前，检查 `git status`、`git diff --check` 和待提交文件清单。不要把本机的 `.git` 配置、Hook、用户数据、构建目录或签名材料作为源文件上传；明确核对远程仓库是维护者拥有并准备公开的目标，避免误推上游。此源码压缩包不含 `.git` 历史，也不创建 GitHub 仓库。
