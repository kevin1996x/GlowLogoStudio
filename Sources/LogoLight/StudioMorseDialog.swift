import AppKit
import LogoLightCore

/// Separate, modeless Morse editor; the main menu no longer spends a full row
/// on infrequently used text-entry controls.
@MainActor
final class StudioMorseDialog: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private let alert = NSAlert()
    private let field = NSTextField()
    private let notation = NSTextField(wrappingLabelWithString: "")
    private let livePreview = LogoPreview(finish: MacFinish.current() ?? .spaceBlack)
    private let previewTitle = NSTextField(labelWithString: StudioL10n.t("实时同步预览", "Live synchronized preview"))
    private let previewMessage = NSTextField(wrappingLabelWithString: "")
    private let previewLabels = NSStackView()
    private var previewLink: CADisplayLink?
    private var lastPreview: MorsePreviewSample?
    private let readPreview: @MainActor () -> MorsePreviewSample
    private var shown = false
    private let loop = NSButton(checkboxWithTitle: StudioL10n.t("循环播放", "Repeat"), target: nil, action: nil)
    private let play = NSButton(title: StudioL10n.t("播放", "Play"), target: nil, action: nil)
    private let onPlay: @MainActor (String) -> Void
    private let onStop: @MainActor () -> Void
    private let onLoop: @MainActor (Bool) -> Void
    private let onText: @MainActor (String) -> Void
    private let onClose: @MainActor () -> Void
    private var state: PanelState
    private var powerSuppressed = false
    private var closed = false

    init(text: String, state: PanelState, onPlay: @escaping @MainActor (String) -> Void,
         onStop: @escaping @MainActor () -> Void, onLoop: @escaping @MainActor (Bool) -> Void,
         readPreview: @escaping @MainActor () -> MorsePreviewSample = { .idle }, onText: @escaping @MainActor (String) -> Void, onClose: @escaping @MainActor () -> Void) {
        self.state = state
        self.readPreview = readPreview
        self.onPlay = onPlay; self.onStop = onStop; self.onLoop = onLoop; self.onText = onText; self.onClose = onClose
        super.init()
        alert.messageText = StudioL10n.t("摩尔斯电码", "Morse code")
        alert.informativeText = StudioL10n.t("输入英文字母、数字或标点，Logo 会以点和划的节奏闪烁。", "Enter letters, numbers or punctuation and the logo flashes dots and dashes.")
        field.stringValue = String(text.prefix(MorseCode.maxLength))
        field.placeholderString = StudioL10n.t("输入消息", "Message")
        field.delegate = self
        field.target = self
        field.action = #selector(returnPressed)
        field.setAccessibilityLabel(StudioL10n.t("摩尔斯电码消息", "Morse message"))
        field.widthAnchor.constraint(equalToConstant: 300).isActive = true
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        notation.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        notation.textColor = .secondaryLabelColor
        notation.maximumNumberOfLines = 2
        notation.preferredMaxLayoutWidth = 300
        loop.target = self; loop.action = #selector(loopPressed)
        play.target = self; play.action = #selector(playPressed)
        play.bezelStyle = .rounded
        let row = NSStackView(views: [loop, play]); row.orientation = .horizontal; row.distribution = .equalSpacing
        row.widthAnchor.constraint(equalToConstant: 300).isActive = true
        previewTitle.font = .systemFont(ofSize: 12, weight: .semibold)
        previewMessage.font = .systemFont(ofSize: 11)
        previewMessage.textColor = .secondaryLabelColor
        previewMessage.maximumNumberOfLines = 2
        previewMessage.preferredMaxLayoutWidth = 164
        livePreview.widthAnchor.constraint(equalToConstant: 126).isActive = true
        previewLabels.addArrangedSubview(previewTitle)
        previewLabels.addArrangedSubview(previewMessage)
        previewLabels.orientation = .vertical
        previewLabels.alignment = .leading
        previewLabels.spacing = 4
        previewLabels.widthAnchor.constraint(equalToConstant: 164).isActive = true
        let previewRow = NSStackView(views: [livePreview, previewLabels])
        previewRow.orientation = .horizontal
        previewRow.alignment = .centerY
        previewRow.spacing = 10
        previewRow.widthAnchor.constraint(equalToConstant: 300).isActive = true
        previewRow.heightAnchor.constraint(greaterThanOrEqualToConstant: 86).isActive = true
        livePreview.setAccessibilityLabel(StudioL10n.t("摩尔斯电码实时闪灯预览", "Live Morse light preview"))
        let stack = NSStackView(views: [field, notation, previewRow, row]); stack.orientation = .vertical
        stack.alignment = .leading; stack.spacing = 10
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        alert.accessoryView = stack
        let close = alert.addButton(withTitle: StudioL10n.t("关闭", "Close"))
        close.target = self; close.action = #selector(closePressed); close.keyEquivalent = "\u{1b}"
        update(state)
    }

    func show() {
        alert.layout()
        let window = alert.window
        window.delegate = self; window.isReleasedWhenClosed = false
        window.center()
        bringForward()
        window.makeFirstResponder(field)
    }
    func bringForward() {
        guard !closed else { return }
        NSApp.activate(); alert.window.makeKeyAndOrderFront(nil)
        shown = true
        updatePreview()
        updatePreviewLink()
    }

    /// Draw from the same hardware fade level as the menu bar live view. No second Morse animator
    /// or elapsed-time reconstruction, so even the initial word gap, delayed rise and repeat sync.
    private func updatePreview() {
        let sample = state.isSendingMorse ? readPreview() : .idle
        guard sample != lastPreview else { return }
        let oldMessage = lastPreview?.message
        let initial = lastPreview == nil
        lastPreview = sample
        livePreview.show(glow: sample.glow)
        guard initial || oldMessage != sample.message else { return }
        if let message = sample.message {
            let prefix = StudioL10n.t("发送：", "Sending: ")
            previewMessage.stringValue = prefix + String(message.text.prefix(45)) + (message.text.count > 45 ? "…" : "")
            previewMessage.toolTip = prefix + message.text
        } else {
            previewMessage.stringValue = ""
            previewMessage.toolTip = nil
        }
    }

    private func updatePreviewLink() {
        guard shown, !closed, alert.window.isVisible, state.isSendingMorse, state.isOn, !powerSuppressed else {
            stopPreviewLink()
            return
        }
        guard previewLink == nil else { return }
        let link = livePreview.displayLink(target: self, selector: #selector(previewFrame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        previewLink = link
    }

    private func stopPreviewLink() {
        previewLink?.invalidate()
        previewLink = nil
    }

    @objc private func previewFrame(_ link: CADisplayLink) {
        guard shown, !closed, alert.window.isVisible, state.isSendingMorse else { stopPreviewLink(); return }
        updatePreview()
    }
    func update(_ state: PanelState, powerSuppressed: Bool? = nil) {
        self.state = state
        if let powerSuppressed { self.powerSuppressed = powerSuppressed }
        field.isEnabled = state.canAdjust
        loop.isEnabled = state.canAdjust
        loop.state = state.morseLoops ? .on : .off
        play.title = state.isSendingMorse ? StudioL10n.t("停止", "Stop") : StudioL10n.t("播放", "Play")
        let code = MorseCode.notation(field.stringValue)
        notation.stringValue = code.isEmpty ? StudioL10n.t("支持字母、数字及标点", "Letters, digits and punctuation") : code
        play.isEnabled = state.canAdjust && (state.isSendingMorse || (!self.powerSuppressed && MorseCode.canSend(field.stringValue)))
        if self.powerSuppressed {
            notation.stringValue = StudioL10n.t("灯光已暂停；恢复后才可开始新消息。", "Lighting paused; resume before starting a new message.")
        }
        updatePreview()
        updatePreviewLink()
    }
    func controlTextDidChange(_ notification: Notification) {
        if field.stringValue.count > MorseCode.maxLength { field.stringValue = String(field.stringValue.prefix(MorseCode.maxLength)) }
        onText(field.stringValue)
        update(state)
    }
    @objc private func loopPressed() { onLoop(loop.state == .on) }
    @objc private func playPressed() {
        guard play.isEnabled else { return }
        if state.isSendingMorse { onStop() } else { onText(field.stringValue); onPlay(field.stringValue) }
    }
    @objc private func returnPressed() { if !state.isSendingMorse { playPressed() } }
    @objc private func closePressed() { close() }
    func windowWillClose(_ notification: Notification) { close() }
    #if DEBUG
    static func smokeTest(state: PanelState) {
        var played = ""
        var stopped = false
        var repeated = false
        var saved = ""
        var closed = false
        final class PreviewSource {
            var sample: MorsePreviewSample = .idle
            var reads = 0
        }
        let source = PreviewSource()
        let dialog = StudioMorseDialog(text: "SOS", state: state,
            onPlay: { played = $0 }, onStop: { stopped = true }, onLoop: { repeated = $0 },
            readPreview: { source.reads += 1; return source.sample },
            onText: { saved = $0 }, onClose: { closed = true })
        dialog.alert.layout()
        precondition(dialog.lastPreview == .idle && source.reads == 0 && dialog.livePreview.shownGlow == 0)
        precondition(dialog.previewLabels.arrangedSubviews.count == 2 &&
                     dialog.previewLabels.arrangedSubviews[0] === dialog.previewTitle &&
                     dialog.previewLabels.arrangedSubviews[1] === dialog.previewMessage,
                     "Preview contains only title and sent-message label")
        precondition(dialog.previewMessage.stringValue.isEmpty)
        dialog.field.stringValue = "HELLO"
        dialog.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        dialog.loop.state = .on
        precondition(NSApp.sendAction(dialog.loop.action!, to: dialog.loop.target, from: dialog.loop))
        precondition(NSApp.sendAction(dialog.play.action!, to: dialog.play.target, from: dialog.play))
        precondition(played == "HELLO" && saved == "HELLO" && repeated)
        var playing = state
        playing.morse = MorseMessage(text: "HELLO", loops: true)
        source.sample = .init(phase: .playing, glow: 0.8, message: playing.morse)
        dialog.update(playing)
        precondition(dialog.livePreview.shownGlow == 0.8)
        precondition(dialog.previewMessage.stringValue.contains("HELLO"))
        // Draft text can change without confusing the preview of the message actually being sent.
        dialog.field.stringValue = "NEXT"
        dialog.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        precondition(dialog.previewMessage.stringValue.contains("HELLO"))
        source.sample = .init(phase: .playing, glow: 0, message: playing.morse)
        dialog.updatePreview()
        precondition(dialog.livePreview.shownGlow == 0 && dialog.previewMessage.stringValue.contains("HELLO"))
        source.sample = .init(phase: .paused, message: playing.morse)
        dialog.update(playing, powerSuppressed: true)
        precondition(dialog.lastPreview?.phase == .paused && dialog.livePreview.shownGlow == 0 && dialog.previewLink == nil)
        source.sample = .init(phase: .playing, glow: 0.65, message: playing.morse)
        dialog.update(playing, powerSuppressed: false)
        precondition(dialog.livePreview.shownGlow == 0.65)
        precondition(NSApp.sendAction(dialog.play.action!, to: dialog.play.target, from: dialog.play))
        precondition(stopped)
        let readsBeforeIdle = source.reads
        dialog.update(state)
        precondition(dialog.lastPreview == .idle && dialog.livePreview.shownGlow == 0 && source.reads == readsBeforeIdle && dialog.previewMessage.stringValue.isEmpty)
        precondition(NSApp.sendAction(dialog.alert.buttons[0].action!, to: dialog.alert.buttons[0].target, from: dialog.alert.buttons[0]))
        precondition(closed && dialog.previewLink == nil)
        print("Morse editor: synchronized light, actual message, no playback/brightness labels, pause and close OK")
    }
    static func renderPreview(to folder: String) {
        let status = LogoStatus(isSupported: true, setting: .on, source: .daemon, isLit: true, outputLevel: 0.5)
        let idle = PanelState(status: status, canControlDirectly: true, effect: .none, brightness: 0.7)
        var playing = idle
        playing.morse = MorseMessage(text: "SOS", loops: true)
        for (name, state, sample) in [
            ("idle", idle, MorsePreviewSample.idle),
            ("playing", playing, MorsePreviewSample(phase: .playing, glow: 1, message: playing.morse)),
            ("paused", playing, MorsePreviewSample(phase: .paused, message: playing.morse))
        ] {
            let dialog = StudioMorseDialog(text: "SOS", state: state, onPlay: { _ in }, onStop: {}, onLoop: { _ in },
                readPreview: { sample }, onText: { _ in }, onClose: {})
            dialog.update(state, powerSuppressed: sample.phase == .paused)
            dialog.alert.window.appearance = NSAppearance(named: .darkAqua)
            dialog.alert.layout()
            guard let content = dialog.alert.window.contentView else { continue }
            content.layoutSubtreeIfNeeded()
            guard let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { continue }
            content.cacheDisplay(in: content.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("morse-\(name).png"))
            dialog.close()
        }
    }
    #endif

    func close() {
        guard !closed else { return }
        closed = true
        shown = false
        stopPreviewLink()
        alert.window.delegate = nil
        alert.window.orderOut(nil)
        onClose()
    }
}
