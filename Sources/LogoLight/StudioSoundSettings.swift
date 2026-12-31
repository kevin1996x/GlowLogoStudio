import AppKit
import AVFoundation
import LogoLightCore

@MainActor
enum StudioSoundSettings {
    static func show(onSaved: @escaping @MainActor @Sendable () -> Void) {
        let current = StudioSoundConfiguration.load()
        let alert = NSAlert()
        alert.messageText = StudioL10n.t("声音联动设置", "Sound settings")
        alert.informativeText = StudioL10n.t(
            "声音只在声音联动开启时分析，不录制、不保留、不上传音频。麦克风输入需要单独授权。节拍模式识别低频鼓点的起音。",
            "Audio is analyzed only while Sound is active. Nothing is recorded, stored, or uploaded. Microphone input needs separate permission. Beat mode detects bass onsets."
        )
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 325, height: 110))
        func popup(_ label: String, _ titles: [String], _ index: Int, _ y: CGFloat) -> NSPopUpButton {
            let text = NSTextField(labelWithString: label)
            text.frame = NSRect(x: 0, y: y + 3, width: 106, height: 20)
            accessory.addSubview(text)
            let button = NSPopUpButton(frame: NSRect(x: 110, y: y, width: 214, height: 26), pullsDown: false)
            button.addItems(withTitles: titles)
            button.selectItem(at: index)
            button.setAccessibilityLabel(label)
            accessory.addSubview(button)
            return button
        }
        let input = popup(StudioL10n.t("声音来源", "Audio input"), [
            StudioL10n.t("系统播放声音", "System audio"),
            StudioL10n.t("麦克风", "Microphone")
        ], current.input == .microphone ? 1 : 0, 78)
        let mode = popup(StudioL10n.t("联动方式", "Mode"), [
            StudioL10n.t("音量", "Volume"),
            StudioL10n.t("低频鼓点 / 节拍", "Bass / Beat")
        ], current.mode == .beat ? 1 : 0, 43)
        let values = StudioSoundConfiguration.allowedSensitivities
        let sensitivity = popup(StudioL10n.t("灵敏度", "Sensitivity"),
                                values.map { "\(Int($0 * 100))%" },
                                values.enumerated().min(by: { abs($0.element-current.sensitivity) < abs($1.element-current.sensitivity) })?.offset ?? 2,
                                8)
        alert.accessoryView = accessory
        alert.addButton(withTitle: StudioL10n.t("保存", "Save"))
        alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
        #if DEBUG
        if StudioSettingsPreview.capture(alert, name: "sound-settings") { return }
        #endif
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let choice = StudioSoundConfiguration(
            mode: mode.indexOfSelectedItem == 1 ? .beat : .volume,
            input: input.indexOfSelectedItem == 1 ? .microphone : .system,
            sensitivity: values[max(0, sensitivity.indexOfSelectedItem)]
        )
        let save: @MainActor @Sendable () -> Void = { choice.save(); onSaved() }
        guard choice.input == .microphone else { save(); return }
        // The user's Save click is the only place this feature requests microphone authorization.
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: save()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                Task { @MainActor in
                    if granted { save() } else { showPermissionHelp() }
                }
            }
        default: showPermissionHelp()
        }
    }

    private static func showPermissionHelp() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = StudioL10n.t("麦克风权限未开启", "Microphone permission is off")
        alert.informativeText = StudioL10n.t("原来的声音设置保持不变。请在系统设置 → 隐私与安全性 → 麦克风中允许 GlowLogoStudio 后重试。",
                                             "Your previous sound settings are unchanged. Allow GlowLogoStudio in System Settings > Privacy & Security > Microphone, then try again.")
        alert.addButton(withTitle: StudioL10n.t("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }
}
