# 架构与模块地图

GlowLogoStudio 为 macOS 原生 Swift / AppKit 菜单栏应用，Control Center 界面由 WidgetKit + App Intents 扩展实现。Swift Package 中仍沿用部分 LogoLight 命名，这是刻意保持源码来源与内部结构可追溯，并非应用对外显示名称。

## 模块关系

~~~text
本地 Codex / Claude Code
  └─ command hook → integrations/agent_signal.py
                    └─ 用户本地状态 JSON
                            ↓
菜单栏 AppKit ⇄ StatusItemController ← AI 状态读取器
                      ↑         ↑          ↑
Control Center  ─ ControlLink   电池/电源   系统音频/麦克风
                      ↓
         状态映射、灯效、临时亮度限制
                      ↓
      LogoController / LightEmitter / CoreBrightness
                      ↓
              支持的实体背部 Logo
~~~

Control Center 扩展只提交操作给运行于用户账户中的主应用，不直接操作私有硬件接口。主应用是灯效及设置的协调者。

## 文件导航

| 路径 | 职责 |
| --- | --- |
| Sources/LogoLight/main.swift | 运行入口、诊断选项 |
| Sources/LogoLight/AppDelegate.swift | 应用生命周期、核心控制器与菜单栏初始化 |
| Sources/LogoLightCore/StudioUpdate.swift | 官方仓库地址、稳定版本比较、更新结果与检查周期 |
| Sources/LogoLight/StudioUpdateController.swift | 更新设置、关于对话框、可选 Sparkle 签名更新 |
| Sources/LogoLight/StatusItemController.swift | 主界面、选项状态、信号/灯效协调、控制中心消息 |
| Sources/LogoLight/ControlPanel.swift | 紧凑菜单布局及交互 |
| Sources/LogoLight/Studio*Settings.swift、StudioAgentPreferences.swift、StudioMorseDialog.swift | 声音、节能、AI、摩尔斯电码设定和辅助对话框 |
| Sources/LogoLight/StudioSettingsPreview.swift | AI 设置预览 |
| Sources/LogoLight/StudioL10n.swift | 应用本地化 |
| Sources/LogoLightCore/LogoController.swift、LightEmitter.swift、LogoEffect.swift、LogoStatusReader.swift | 原版核心硬件访问与灯效，以及 GlowLogoStudio 扩展 |
| Sources/LogoLightCore/StudioAgentSettings.swift、StudioAgentSignal.swift、StudioAgentSignalReader.swift | AI 配置、状态解析、多会话优先级、有效文件筛选、健康统计 |
| Sources/LogoLightCore/StudioManualSpeed.swift | 手动动画六档速度与默认值 |
| Sources/LogoLightCore/StudioPowerPolicy.swift、StudioTimedPause.swift | 夜间限亮、电池供电上限、低电量、锁屏限制、会话内定时暂停 |
| Sources/LogoLightCore/SystemAudioLevel.swift、StudioMicrophoneLevel.swift、StudioSoundConfiguration.swift | 系统音频/麦克风采集及灯效分析 |
| Sources/LogoLightCore/StudioNoPrivileges.swift | 禁止本应用自动使用管理员后备路径的实现 |
| Sources/LogoLightCore/ControlLink.swift、Controls/BacklightControl.swift | IPC 协议、WidgetKit / App Intents 控件 |
| Sources/LogoLightTests/ | Swift 独立测试运行器及测试案例 |
| integrations/ | 本地 AI Hook 及 Python 测试 |
| Resources/、Controls/ | 应用与扩展元数据、本地化、图标 |
| scripts/、Makefile、VERSION、BUILD_NUMBER | 构建、打包、版本与可移植检查 |

## 状态设计

主开关与主亮度是用户长期偏好。灯效选择、充电呼吸、跟随电量、AI 状态及节能策略影响灯光当前呈现。临时亮度限制不应覆盖长期保存的主亮度，手动关闭的灯不应被事件自动点亮。锁屏、低电量和临时暂停可抑制实际输出，重叠限亮取更严格的上限。菜单栏图标可见性独立于运行和硬件逻辑。

AI 模式保存先前手动状态，按会话有效信号计算状态，再选择各状态对应的效果；退出 AI 模式可恢复先前灯效或由新选择覆盖。用户手动切换常用灯效不会自动开启麦克风。相关设置集中在本地偏好与窗口交互中。

## 扩展与测试建议

- 新灯效应复用原版的输出与动画边界，避免多个独立定时器同时争用 Logo 硬件。
- 新 Hook 事件应先定义明确的进入/退出状态及超时，不接收不必要的输入字段。
- 新节能策略应保持用户手动关闭状态，并能在条件解除时恢复；考虑与电池、AI 和已有控制权交接机制共存。
- IPC 原有双字节开关与旧扩展状态协议保留；0.6.0 使用扩展请求携带新灯效编码。测试旧请求、新请求、非法数据及主应用不运行情形。
- 使用现有 Swift 测试运行器而非假定所有测试都由 XCTest 或 swift test 承载；另以 Python 单元测试验证桥接。实机验证不能由 Linux 检查替代。
- 开发排查时优先使用只读诊断和模拟模式；实际灯光控制依赖 macOS 私有接口。原版底层逆向研究可参考 [固定基线的 CoreBrightness 文档](https://github.com/Ark0N/LogoLight/blob/5572bd8c88ab1a380ed026c198a3ca1270f2e40c/docs/corebrightnessd.md)，不需为本项目运行而尝试任何提权步骤。

详见 [构建指南](BUILD.md)、[AI 联动指南](AI-HOOKS.md)、[验证记录](VALIDATION.md) 及 [安全说明](../SECURITY.md)。
