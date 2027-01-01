# Changelog / 版本变更

## 1.0.2 (build 29) — 安全与稳定性 / Security and stability

- 签名发布脚本采用不可被 Python 优化模式移除的显式验证；校验元数据、SDK 摘要、密钥和签名，并增加回归测试。 / Enforce release-signing validation even under optimized Python, with regression tests.
- AI 信号读取在串行后台队列运行，避免阻塞菜单及过时读取覆盖当前模式；更新后的 Hook 谨慎清理七天以上有效过期信号。 / Move AI signal scans off the UI thread, reject stale mode results, and prune valid expired bridge signals older than seven days in the updated hook.
- 精简中英文 README，使用完整首页截图，统一签名更新说明。 / Shorten bilingual README files, include full home previews, and clarify signed-update behavior.

## 1.0.1 (build 28) — 签名自动更新 / Signed automatic updates

- 自动更新、开机启动、隐藏菜单栏图标显示实际选中状态对勾；待系统授权的开机启动显示待确认状态。 / Native preference state indicators.
- 正式应用内部名称不含版本号，ZIP 仍以版本号区分；仓库配置准备同步新 GitHub 用户名。 / Unversioned app bundle name, versioned archive, canonical repo for subsequent releases.
- 集成 Sparkle 2.11.2 EdDSA 签名自动下载与安装（默认关闭），旧检查偏好迁移。 / Opt-in signed automatic installation.

## 1.0.0 (build 26) — First GitHub release / 首次公开发布

- 首次发布完整 ARM64 macOS 应用及源码，配备三项控制中心控件、十种模式、四状态 AI 联动和智能省电。 / First public full ARM64 application and source release.
- 完善双语 README、安装说明、MIT 上游署名、架构与安全材料。 / Bilingual docs, attribution and security guidance.
- 发行构建匿名化编译路径、清除调试符号后签名；仅配置官方 GitHub 手动或可选每日检查，不自动安装更新。 / Release symbols stripped, pinned opt-in GitHub release checks.
- 当前为 ad-hoc 签名，未完成 Developer ID 公证，不含 Sparkle 自动安装。 / Ad-hoc signed, not notarized, no bundled automated installer.

## 0.9.0 (build 25) — About window and hardware previews / 关于与灯效预览

- 关于窗口改为普通、失焦不隐藏的窗口；菜单动作退出追踪循环后展示，定位当前使用的显示器/桌面，重复开启与关闭可复用。 / Use a normal, persistent About window; present after menu tracking and reopen reliably.
- 恢复首页、摩尔斯和 AI 的原始苹果 Logo 灯光示意；产品名称和独立 L 应用图标不变。 / Restore the original hardware-light previews, retaining independent branding.

## 0.9.0 (build 24) — GlowLogoStudio branding / 正式项目名称

- 首页、关于、Control Center、本地化、软件包及双语文档统一为 GlowLogoStudio；使用独立 L 图标和中性发光预览。 / Unified product identity, neutral light preview.
- 保留私有测试版 Bundle ID、设置键及本地 Hook 数据目录，确保旧配置继续兼容。 / Preserve legacy settings and existing hook compatibility.
- 文档标注第三方 AI 工具的实际适配边界。 / Document third-party AI compatibility.

## 0.9.0 (build 23) — Release candidate / 发布候选版

- 首页与关于统一旧开发版名称；完整应用与源码分开打包。 / Consistent menu and About branding, separate app and source archives.
- 重写中英文 README，补全安装、使用、二次开发、许可、隐私和发布边界。 / Bilingual documentation for installation, usage, development, licensing and privacy.
- 本地信号和兼容标记采用有界、非阻塞、拒绝符号链接的读取；启动前应用省电规则；更新检查拒绝重定向和超大响应。 / Harden local signals, power-policy startup and update checks.
- 可选签名自动更新固定审核的 Sparkle SDK 归档及签名校验策略；当前私用包未配置签名更新或公开发布。 / Pin the optional updater SDK and enforce signed-feed verification; private build only.

## 0.8.7 (build 22) — redesigned icon and About / 新图标与关于

- 新发光 L 图标、居中 About 面板；按当时开发版要求显示名称、版本号和兼容设备说明。
- 不显示构建号和版本类型，保留原许可、署名、仓库状态及后续更新机制。

## 0.8.6 (build 21) — simplified Morse preview and package name / 精简摩尔斯预览、统一包名

- 保留实时闪灯和发送内容，移除预览状态、当前亮度数值。
- 完整版使用标准应用与 ZIP 名称，不再附加 ControlCenter；可选菜单栏版使用 MenuBar 后缀。

## 0.8.5 (build 20) — Morse synchronized preview / 摩尔斯电码实时同步预览

- 新增实际 LED 同步 Logo 预览、状态、亮度及正在发送的信息。
- 暂停/恢复、循环、停止、结束和关闭窗口同步处理；不启动第二个灯效播放器，不更改原有摩尔斯时序。

## 0.8.4 (build 19) — animation speed display / 动画速度提示

- AI 联动首页不显示单一倍率，统一为 AI 联动控制；保持手动速度置灰。
- 声音联动速度不适用，禁用并显示原因；返回其他模式恢复保存的手动倍率。

## 0.8.3 (build 18) — managed brightness and speed / 亮度与速度接管

- AI 联动时显示状态动画速度，禁用手动速度菜单并提示恢复方法。
- 智能省电生效时以实际合成峰值显示亮度并锁定亮度/跟随电量；五类规则分别说明原因与调整路径，解除后恢复其他控制权。
- Control Center 同步省电限制并拒绝绕过；新协议兼容旧请求。

## 0.8.2 (build 17) — settings organization / 首页与更多设置

- 首页电量跟随、充电呼吸并排；AI 联动时充电呼吸暂停，显示保存的选中状态并禁用修改。
- 更多设置移除两项重复入口，按灯光与电源、应用偏好、版本管理三组整理。
- 保留全部灯效、控制中心及签名更新机制。

## 0.8.1 (build 16) — brightness ownership / 亮度交互

- 首页增加跟随当前电量的复选框和提示，与更多设置和控制中心同步。
- 控制中心新增电量档位，保留以前的请求和 wire 格式；新版单独协商 AI 亮度锁定。
- AI 自定义亮度接管时禁用主亮度修改并显示 AI 提示，切换其他模式恢复；默认无覆盖状态保持原行为。

## 0.8.0 (build 15) — Control Center and release updates / 控制中心与版本管理

- 控制中心精简为三项，AI 模式并入灯光模式循环；旧 IPC 请求兼容，新请求单独编号。
- 更多设置新增检查更新、自动更新、关于；测试版待配置 GitHub，自动检查默认关闭。
- Optional signed Sparkle 2 release integration (separate feed per edition); no automatic install for unconfigured local builds. Stable GitHub Release comparison, opt-in daily checks, and About metadata.

## 0.7.3 (build 14) — simplified settings / 设置简化

- 设置菜单标题移除省略号；AI 灯效说明并入首页 AI 联动悬停，实时反映实际四状态配置及完成时长。
- Full priority guide retained in native tooltip and accessibility help. No lighting behavior changed.

## 0.7.2 (build 13) — hover guidance / 灯效悬停说明

- AI 联动、声音、摩尔斯电码依次排列在首页末尾。
- 每张卡片悬停提示灯光行为，中英文；仅显示说明，不改变灯效。
- AI options renamed AI settings; all existing functionality retained.

## 0.7.1 (build 12) — layout / 布局微调

- AI 联动位于声音联动正下方；临时暂停、AI 联动选项放在声音联动设置上方。
- UI geometry assertion for both languages; no effects or settings behavior changes.

## 0.7.0 (build 11) — home menu / 首页交互优化

- All manual effects, AI and Morse share a two-column, five-row illustrated home grid; Morse opens its existing editor.
- Direct access to animation speed, sound configuration and timed pause. More settings groups power and app preferences.
- Custom pause accepts 1–1440 integer minutes; cancellation and invalid input preserve the previous deadline. Existing presets and resume remain available.
- 新增自定义暂停边界和输入解析测试、首页卡片自动化点击与图标检查；不改变现有灯效、AI 优先级或控制中心协议。

## 0.6.0 (build 10) — source preview / 源码预览

- Three additional cyclic lighting modes: Double Flash (two even flashes + long rest), Lighthouse (slow sweep + long dark interval), Candle (gentle non-uniform partial brightness). No color capability is implied.
- Manual animation speed with six persisted presets (0.5×–2×); AI speed stays independent; steady, sound and Morse timing unchanged. Changing speed does not switch the physical logo on or restart sound/Morse solely for speed.
- Keep the original compact grid; place the new effects/speed in a submenu. All three are also available in the existing per-state AI configuration/preview.
- Control Center effect cycle expanded to seven manual modes; old identifiers and mode codes retained. New request variants return extended mode values; legacy requests keep the original response and cycle. When an older extension sees a new mode, it represents it as steady until the extension is updated.
- 新增 Swift 测试覆盖灯效区别、烛光局部亮度、速度与 AI 配置、翻译、IPC 兼容；Linux 可移植检查已通过，原生编译/实机验证仍待完成。

## 0.5.0 (build 9) — source preview / 源码预览

### Added / 新增
- Timed pause: 10, 30, 60, or 120 minutes, with remaining time and immediate resume. 临时熄灯保留逻辑开关，恢复时重新计算限制。
- Optional battery-power brightness cap; combined with quiet hours by the stricter limit. 电池供电上限可单独设置，默认关闭。
- Hide the actual app menu bar icon from More settings, keeping the app running. Reopen recovery via Finder/Spotlight. 菜单栏图标可隐藏，后台持续工作，待实机验证恢复入口。
- AI signal health summary, ignored/expired/active counts and bounded compatible-file reads. 增强 AI 连接检测。

### Changed / Fixed
- Do not disable lid sleep if the cleanup guard could not start.
- Synchronize confirmed external daemon on/off changes during status polling; stop/restart current animation accordingly.
- Show the stored charging-breathing preference as suspended while AI mode is enabled.
- Block starting a new Morse transmission during power suppression and show paused state for existing messages.
- Correct the AI guide path; retain existing bundle identifiers, four control kinds, logical switch semantics and previous preferences.
- 新增 Swift 回归案例覆盖定时暂停、供电限亮、旧版配置迁移、AI 文件过滤/统计、外部开关、Morse 抑制及合盖守护失败。

### Verification
8 portable Python tests and static packaging checks passed in Linux; Swift, AppKit, real LED, audio permissions and WidgetKit verification pending on Mac. Source preview only, not a binary release.

## 0.4.0 (build 8)
- Four Control Center controls: logical switch, AI toggle, brightness cycle, effect cycle.
- Compact bilingual menu, live preview, customizable four-state AI lighting, opt-in quiet hours/low battery/locked power policies, volume and bass-onset modes.
- Historical Mac build: 340 Swift + 3 Python tests passed. Clean-source portable checks: 8 Python tests passed. See the historical section in the validation record.
