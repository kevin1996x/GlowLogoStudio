import Foundation
import LogoLightCore

@MainActor
enum StudioL10n {
    static let preferenceKey = "LogoStudioUILanguage"
    // Read once per launch. The language menu persists the user's choice for the next launch.
    static let language: StudioLanguage = {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["LOGOSTUDIO_LANGUAGE_OVERRIDE"] {
            return StudioLanguage.resolve(override)
        }
        #endif
        return StudioLanguage.resolve(UserDefaults.standard.string(forKey: preferenceKey))
    }()
    static func t(_ zh: String, _ en: String) -> String { language.text(zh, en) }
    static func effect(_ effect: LogoEffect) -> String { language.effectTitle(effect) }
    static func agent(_ state: StudioAgentState) -> String { language.agentTitle(state) }
    static func status(_ state: PanelState) -> String { language.statusTitle(state) }
    static func message(_ state: PanelState) -> String {
        guard state.message != nil else { return "" }
        return t("需要配备 PROLED XDR 显示屏的 MacBook Pro。", "Needs a MacBook Pro with PROLED XDR Display")
    }
    static func error(_ error: Error) -> String {
        if language == .english { return error.localizedDescription }
        if let e = error as? LogoLightError {
            switch e {
            case .cancelled: return "操作已取消。"
            case let .commandFailed(code, message):
                if message.contains("Direct logo control is unavailable") || message.contains("Administrator commands are disabled") {
                    return "无法直接控制 Logo 灯光。为保护系统，GlowLogoStudio 不执行管理员命令。"
                }
                return "操作失败（错误代码 \(code)）。" + (message.isEmpty ? "" : "\n" + message)
            case .unsupportedMac: return "此 Mac 不支持发光 Logo，需要配备 PROLED XDR 显示屏的 MacBook Pro。"
            case let .notApplied(expected):
                return expected == .on ? "设置已保存，但 Logo 未成功点亮。" : "设置已保存，但 Logo 未成功关闭。"
            case .unsupportedUserName: return "当前用户不支持此操作。"
            case .passwordlessRuleNotHonored: return "系统未接受免密码规则。"
            }
        }
        if let e = error as? StudioMicrophoneError {
            switch e {
            case .permission: return "麦克风权限未开启。请在系统设置 → 隐私与安全性 → 麦克风中允许 GlowLogoStudio 后重试。"
            case .unavailable: return "无法打开麦克风，请检查当前音频输入设备。"
            }
        }
        if let e = error as? SoundError {
            switch e {
            case .unsupportedSystem: return "声音联动需要 macOS 14.2 或更高版本。"
            case let .cannotListen(status): return "无法获取系统播放的声音（Core Audio 错误 \(status)）。请在系统设置中检查音频录制权限。"
            }
        }
        return "操作失败，请检查系统设置或重试。\n" + error.localizedDescription
    }
}
