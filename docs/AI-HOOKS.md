# AI 联动：支持情况、配置和扩展 / AI integrations

GlowLogoStudio 通过 AI 工具在本机执行的 Hook，接收活动状态，驱动 Logo 灯效。它不是 AI 客户端，不发送模型请求，不需要 API key，也不需要额外订阅 GlowLogoStudio 服务。

## 0. 工具兼容性 / Compatibility (2026-12-31)

当前软件直接识别 Codex 和 Claude Code 的本地 Hook 输入（`session_id`、`hook_event_name`）；以下是按实际脚本和厂商文档核对的结果，不等于所有工具已实机联调。

| 工具 | 当前支持情况 | 参考 |
| --- | --- | --- |
| Codex（本地 Hook 运行环境） | 已适配四状态，需配置并信任 Hook。 | [官方 Hook 指南](https://learn.chatgpt.com/docs/hooks) |
| Claude Code（CLI） | 已适配四状态，需按使用环境合并 Hook；Claude 网页/普通桌面聊天不等同于 Claude Code。 | [官方 Hooks](https://code.claude.com/docs/en/hooks) |
| DeepSeek Harness | 官方实验桥可复用 Claude Code 或 Codex 的部分命令 Hook，理论支持工作/完成；权限等待与会话退出不在该桥当前事件清单，完整联动需另做适配和实测。 | [Claude Code bridge](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/experimental/hooks-claude-code/README.md)、[Codex bridge](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/experimental/hooks-codex/README.md) |
| WorkBuddy 办公桌面客户端 | 官方有 Hook 插件机制，但未确认个人桌面版具备相同事件协议；当前不承诺直接联动。 | [官方插件说明](https://www.workbuddy.cn/docs/workbuddy/Plugins) |
| CodeBuddy CLI / WorkBuddy Code IDE | CLI 官方事件含四状态且与 Claude Code 类似；企业 IDE 事件子集不包含权限等待。均须适配/配置及验证。 | [CLI Hooks](https://www.workbuddy.cn/docs/cli/hooks)、[腾讯云 IDE Hooks](https://cloud.tencent.com/document/product/1831/134517) |
| Gemini CLI | 官方提供 BeforeAgent、BeforeTool、AfterTool、AfterAgent、Notification、SessionEnd 等 Hook；事件名称与当前脚本不同，需 Gemini 专用适配器。Gemini 网页聊天不等同于 CLI。 | [Gemini CLI Hooks](https://geminicli.com/docs/hooks/reference/) |

English summary: Codex and Claude Code are the two built-in adapters. DeepSeek Harness's experimental compatibility bridges may enable working/done events only; full support needs a native integration. CodeBuddy CLI offers compatible lifecycle events; WorkBuddy desktop hook protocol is not verified, and Enterprise IDE has a smaller event set. Gemini CLI provides hooks but requires a dedicated adapter. Ordinary web chats, remote agents and cloud tasks do not directly produce local events. No third-party client has been configured or installed during this review.

计划扩展时，建议每个工具拥有独立状态来源，映射为 idle/working/waiting/done，并通过 `agent_signal.py --emit` 或专属 Hook 适配器本地发送。不得自动批准用户权限、读取会话日志、保存提示词、上传状态或将 CLI 的支持推断为同厂商所有客户端都支持。当前源代码无需改动 Swift 灯效模块即可扩展，但尚未实现这些新适配器。

## 1. 配置 Hook

确认 GlowLogoStudio 已构建、启动，并在菜单中进入 AI 联动模式。将源码放在长期保留的位置，因为配置中包含桥接脚本的绝对路径。

进入源码根目录，按使用的工具执行相应命令：

~~~sh
python3 integrations/agent_signal.py --config codex
python3 integrations/agent_signal.py --config claude
~~~

以上命令仅输出 JSON 模板，不会修改任何配置。使用现有工具设置中对应的 Hook 配置，**合并**模板中的 hooks 字段和已有配置，不要替换整个文件，也不要删除现有 Hook。

- Codex：通常使用 <code>~/.codex/hooks.json</code>，配置后依客户端提示查看并信任所需 Hook；参考 [Codex Hook 文档](https://learn.chatgpt.com/docs/hooks)。不同版本和执行环境的支持情况可能不同。
- Claude Code：通常合并到 <code>~/.claude/settings.json</code>，也可按需求使用项目级配置；参考 [Claude Code Hook 文档](https://code.claude.com/docs/en/hooks)。

如果已设置某种 Hook 事件，在该事件已有列表中增加 GlowLogoStudio 的命令项。不要修改原有权限模式或信任配置来绕过确认。模板以 <code>/usr/bin/python3</code> 调用桥接脚本，使用前确认该解释器可用。源码移动后需重新生成和合并路径。

## 2. 状态对应

| 状态 | Codex 事件 | Claude Code 事件 | 默认效果 |
| --- | --- | --- | --- |
| 空闲 idle | Interrupt、SessionEnd | SessionEnd | 常亮 |
| 工作 working | UserPromptSubmit、PreModelRequest、PreToolUse、PostToolUse | UserPromptSubmit、PreToolUse、PostToolUse | 呼吸 |
| 等待 waiting | PermissionRequest | PermissionRequest | 脉冲 |
| 完成 done | Stop | Stop | 心跳 |

等待优先于工作，工作优先于完成。工作状态 30 分钟未更新、等待状态 15 分钟未更新后自动失效；完成效果默认保留 10 秒，可调为 3–60 秒；空闲不计为活动信号。不同会话分别写入，其他会话仍工作时，一个会话结束不会整体进入空闲。

完成提示只表示当前一轮结束。Hook 不能推断整个项目是否真正完成，也不承诺准确感知所有客户端的每一种状态。只有 AI 工具在同一台 Mac、同一用户账户的本地执行环境触发 Hook 才能直接联动；云任务、远端 SSH/容器不自动转发到本机。

## 3. 调试与预览

不用启动 AI 工具，也可以在应用 AI 模式下手动模拟：

~~~sh
python3 integrations/agent_signal.py --emit working --session demo
python3 integrations/agent_signal.py --emit waiting --session demo
python3 integrations/agent_signal.py --emit done --session demo
python3 integrations/agent_signal.py --emit idle --session demo
~~~

其他会话处于更高优先级时，可能看不到当前测试效果。测试完成后发送 idle。

AI 设置允许分别选择空闲、工作、等待、完成的灯效、主亮度百分比（0–100%，每 5% 一档）或按当前电量约束亮度、动画速度（0.5–2 倍），并设置完成提示时长。预览不要求真实 Hook 事件，软件内可见；实际灯光预览还取决于硬件、开关、节能限制和控制权。使用预览不会自动保存未提交的设置。

## 4. 数据与隐私

桥接脚本只提取事件和会话标识，按会话标识哈希生成 JSON 文件名，在 <code>~/Library/Application Support/LogoStudio/agent-events/</code> 本地目录原子写入状态和 Unix 时间戳。此目录刻意沿用旧开发名，确保已配置的 Hook 不因品牌更名中断。不会保存完整输入、提示词、聊天、代码或权限请求正文，不会将状态上传到网络，也不会替用户授权/拒绝。

目录以当前用户权限建立；应用先筛选 SHA-256 格式文件名、大小小于 4 KiB 的普通非符号链接文件，再按修改时间读取最近有效信号（最多检查 512、保留 256 条）。未来时间及无效信号忽略；过期信号不参与灯效。诊断显示有效/过期/忽略和扫描上限，不自动删除文件。菜单轮询及诊断在串行后台队列读取，不阻塞主界面。更新至本版桥接脚本后，写入事件时最多每小时尝试清理一次七天以上、格式有效且由当前用户拥有的过期信号；不删除其他文件、链接或活跃信号，清理失败不影响本次事件。旧 Hook 路径指向旧脚本时仍不会自动清理，请按需替换脚本或更新配置路径。使用完毕后可从 AI 客户端配置中移除自己添加的 Hook，退出 GlowLogoStudio，再按需要在 Finder 中删除该状态目录；不要删除其他软件配置或整个父目录。

## 5. 无反馈时检查

1. GlowLogoStudio 是否已经启动且切换到 AI 模式；Logo 灯是否开启。
2. 当前 AI 工具是否支持 Hook 并已按其客户端要求启用/信任；是否在本机运行。
3. 桥接脚本路径是否仍正确，Python 是否可用。
4. 手动发送 working 信号是否有预期动画；查看状态目录是否生成 JSON 文件。
5. 检查当前设置是否关闭对应灯效、亮度为 0%、触发锁屏/夜间/低电量限制，或硬件控制权已交给其他软件。

无需关闭 SIP、Gatekeeper 或绕过麦克风等系统权限。
