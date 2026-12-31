import Foundation

/// App language, independent from the Mac's system language. No lighting behavior changes.
public enum StudioLanguage: String, Codable, Sendable, CaseIterable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    public static func resolve(_ stored: String?) -> Self {
        stored.flatMap(Self.init(rawValue:)) ?? .simplifiedChinese
    }

    public func text(_ chinese: String, _ english: String) -> String {
        self == .simplifiedChinese ? chinese : english
    }

    public func effectTitle(_ effect: LogoEffect) -> String {
        switch effect {
        case .none: text("常亮", "Steady")
        case .breathe: text("呼吸", "Breathe")
        case .pulse: text("脉冲", "Pulse")
        case .heartbeat: text("心跳", "Heartbeat")
        case .sound: text("声音联动", "Sound")
        case .doubleFlash: text("双闪", "Double Flash")
        case .lighthouse: text("灯塔", "Lighthouse")
        case .candle: text("烛光", "Candle")
        }
    }

    /// Concise hover help follows the actual mode behavior, independent of the selected speed.
    public func effectDescription(_ effect: LogoEffect) -> String {
        switch effect {
        case .none: text("保持设定亮度，不闪烁。", "Holds the chosen brightness without flashing.")
        case .breathe: text("缓慢、柔和地渐亮渐暗，像呼吸。", "Slow, soft fade in and out like breathing.")
        case .pulse: text("比呼吸更快地渐亮渐暗，持续循环。", "Fades in and out faster than breathing.")
        case .heartbeat: text("连续两次快速跳动，短暂停顿后重复。", "Two rapid beats, a short rest, then repeats.")
        case .doubleFlash: text("两次均匀短闪，然后长时间熄灭。", "Two even flashes followed by a long dark rest.")
        case .lighthouse: text("缓慢扫亮一次，再熄灭较长时间。", "One slow sweep of light, then a long dark rest.")
        case .candle: text("在低亮度间不规则柔和波动，像烛火。", "Gentle irregular flicker at low brightness.")
        case .sound: text("随系统声音或麦克风音量、低频节拍变化。", "Reacts to audio or microphone volume or bass beats.")
        }
    }

    /// Two compact lines for the AI tile; report the configured effects, not stale defaults.
    public func agentModeDescription(_ settings: StudioAgentSettings = .init()) -> String {
        func name(_ state: StudioAgentState) -> String {
            let appearance = settings.appearance(state)
            return (appearance.suppressLighting ? StudioAgentLight.off : appearance.light).title(self)
        }
        let seconds = Int(settings.completionDuration)
        return text(
            "空闲：\(name(.idle))  ·  工作中：\(name(.working))\n等待确认：\(name(.waiting))  ·  完成：\(name(.done))（\(seconds)秒）",
            "Idle: \(name(.idle)) · Work: \(name(.working))\nWait: \(name(.waiting)) · Done: \(name(.done)) (\(seconds)s)"
        )
    }

    /// Full guidance remains available through the native tooltip and accessibility help.
    public func agentModeDetails(_ settings: StudioAgentSettings = .init()) -> String {
        agentModeDescription(settings) + "\n" + text(
            "多任务优先级：等待确认 > 工作中 > 任务完成。手动关灯与智能省电优先。",
            "Priority: approval > working > completed. Manual off and smart power take precedence."
        )
    }

    public var agentBrightnessHint: String {
        text("亮度由 AI 联动控制，切换其他灯光模式后可调整。",
             "AI controls brightness. Switch to another lighting mode to adjust it.")
    }
    public func brightnessHint(followsBattery: Bool, agentLocked: Bool) -> String {
        if agentLocked { return agentBrightnessHint }
        return followsBattery
            ? text("亮度随当前电量变化，取消后恢复手动亮度。", "Brightness follows charge. Uncheck to restore manual brightness.")
            : text("启用后，灯光亮度随当前电量变化。", "Enable to match brightness to current battery level.")
    }

    public var agentSpeedHint: String {
        text("速度由 AI 联动设置控制，切换其他灯光模式后可调整。",
             "AI settings control speed. Switch lighting modes to edit.")
    }
    public var agentSpeedSubtitle: String {
        text("切换其他灯光模式后可调整", "Switch lighting modes to edit")
    }
    public var soundSpeedHint: String {
        text("声音联动由音频信号驱动，无需设置动画速度。",
             "Sound response follows audio and does not use a manual animation speed.")
    }
    public var soundSpeedSubtitle: String {
        text("声音联动无需动画速度", "Sound response does not use speed")
    }
    public func animationSpeedTitle(_ speed: Double, controlledByAI: Bool, soundMode: Bool = false) -> String {
        if controlledByAI { return text("动画速度 · AI 联动控制", "Animation speed · AI managed") }
        if soundMode { return text("动画速度 · 不适用", "Animation speed · Not applicable") }
        return text("动画速度 · ", "Animation speed · ") + String(format: "%g×", speed)
    }
    public func animationSpeedHint(controlledByAI: Bool, soundMode: Bool) -> String? {
        controlledByAI ? agentSpeedHint : soundMode ? soundSpeedHint : nil
    }
    public func animationSpeedSubtitle(controlledByAI: Bool, soundMode: Bool) -> String? {
        controlledByAI ? agentSpeedSubtitle : soundMode ? soundSpeedSubtitle : nil
    }

    /// The active decision is the actual policy winner, never just a configured but inactive setting.
    /// If AI or battery-follow remains selected, tell the user why ending power control alone may not unlock.
    public func powerBrightnessHint(_ decision: StudioPowerDecision, agentLocked: Bool, followsBattery: Bool) -> String {
        let cap = Int((decision.brightnessCeiling * 100).rounded())
        let reason: String
        let action: String
        switch decision.reason {
        case .batteryCap:
            reason = text("电池供电限亮 · 上限 \(cap)%", "Battery cap · max \(cap)%")
            action = text("接电或在更多设置 → 智能省电调整。", "Plug in or edit More settings → Smart power.")
        case .quietHours:
            reason = text("夜间限亮 · 上限 \(cap)%", "Quiet hours · max \(cap)%")
            action = text("更多设置 → 智能省电，调整时段或上限。", "Edit quiet hours in More settings → Smart power.")
        case .lowBattery:
            reason = text("低电量熄灯 · 0%", "Low battery · 0%")
            action = text("接电或在智能省电中调整电量阈值。", "Plug in or edit the Smart power battery threshold.")
        case .locked:
            reason = text("锁屏暂停 · 0%", "Screen locked · 0%")
            action = text("解锁或在智能省电中修改锁屏暂停。", "Unlock or edit lock pause in Smart power.")
        case .timedPause:
            reason = text("临时暂停 · 0%", "Timed pause · 0%")
            action = text("临时暂停灯光 → 立即恢复，或等待到期。", "Pause lighting → Resume now, or wait.")
        case .normal:
            reason = text("智能省电 · 上限 \(decision.suppressLighting ? 0 : cap)%", "Smart power · max \(decision.suppressLighting ? 0 : cap)%")
            action = text("更多设置 → 智能省电，调整限制。", "Edit More settings → Smart power.")
        }
        let remaining: String
        if agentLocked && followsBattery { remaining = text("退出 AI 并取消跟随电量后可手动调节。", "Exit AI and uncheck battery follow to edit.") }
        else if agentLocked { remaining = text("还需切换其他模式，解除 AI 亮度控制。", "Switch modes to release AI brightness control.") }
        else if followsBattery { remaining = text("解除限制后取消跟随电量可手动调节。", "After release, uncheck battery follow to edit.") }
        else { remaining = "" }
        return [reason, action, remaining].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    public var chargingPausedHint: String {
        text("AI 联动期间暂停充电呼吸，退出后恢复。",
             "Charging breathing is paused in AI mode and resumes on exit.")
    }
    public var chargingBreathingHint: String {
        text("充电时自动使用呼吸灯效，停止充电后恢复所选灯效。",
             "Breathe while charging, then restore the selected lighting mode.")
    }

    public var morseModeDescription: String {
        text("用短闪和长闪发送文字，可单次播放或循环。", "Sends text with short and long flashes, once or on repeat.")
    }

    public func agentTitle(_ state: StudioAgentState) -> String {
        switch state {
        case .idle: text("空闲", "Idle")
        case .working: text("工作中", "Working")
        case .waiting: text("等待确认", "Needs approval")
        case .done: text("任务完成", "Completed")
        }
    }

    /// Human-readable legend, derived from the same state-to-effect mapping as the animator.
    public func agentEffectTitle(_ state: StudioAgentState) -> String {
        "\(agentTitle(state)) · \(effectTitle(state.effect))"
    }

    public var agentEffectGuide: String {
        let rows: [String] = StudioAgentState.allCases.map { state in
            let detail: String
            switch state {
            case .idle: detail = text("没有活跃的 AI 任务，或任务已中断。", "No active AI task, or the task was interrupted.")
            case .working: detail = text("AI 正在思考、生成回复、修改代码或执行工具。", "AI is thinking, responding, editing code or running tools.")
            case .waiting: detail = text("AI 请求操作权限，等待你确认。", "AI is requesting permission and waiting for your approval.")
            case .done: detail = text("AI 本轮响应结束，心跳持续约 10 秒后恢复常亮。", "The current AI turn ended. Heartbeat lasts about 10 seconds, then returns to steady.")
            }
            return agentEffectTitle(state) + "\n" + detail
        }
        let note = text("多个会话同时运行时：等待确认 > 工作中 > 任务完成。灯光关闭时不会自动点亮。", "With multiple sessions: approval > working > completed. A switched-off logo stays off.")
        return (rows + [note]).joined(separator: "\n\n")
    }

    public func statusTitle(_ state: PanelState) -> String {
        switch state.symbolDescription {
        case "No illuminated logo on this Mac": text("此 Mac 不支持发光 Logo", "No illuminated logo on this Mac")
        case "Logo illumination off": text("Logo 灯光已关闭", "Logo illumination off")
        case "Logo illumination on": text("Logo 灯光已开启", "Logo illumination on")
        default: text("Logo 灯光状态未知", "Logo illumination unknown")
        }
    }
}
