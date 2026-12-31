import AppKit
import LogoLightCore

/// Compact control-center menu: one live header, one slider and two columns of all modes.
@MainActor
final class ControlPanel: NSView {
    var onLogoSwitched: ((Bool) -> Void)?
    var onBrightnessChanged: ((Double) -> Void)?
    var onBatteryBrightnessChanged: ((Bool) -> Void)?
    var onChargingBreathingChanged: ((Bool) -> Void)?
    var onEffectChosen: ((LogoEffect) -> Void)?
    var onAgentToggled: (() -> Void)?
    var onMorseRequested: (() -> Void)?

    private static let width: CGFloat = 296
    private static let inset: CGFloat = 9
    private static let spacing: CGFloat = 7
    private static let cardWidth = width - 2 * inset
    // Retained for the original artwork helpers used by the renderer.
    fileprivate static let textColumn: CGFloat = 40
    fileprivate static let tileSize: CGFloat = 24

    private let stack = NSStackView()
    private let preview: LogoPreview
    private let logoLabel = NSTextField(labelWithString: "GlowLogoStudio")
    private let statusLabel = NSTextField(labelWithString: "")
    private let logoSwitch = LogoSwitch()
    private let brightnessCard = Card()
    private let brightnessRow = NSView()
    private let brightnessIcon = NSImageView()
    private let brightnessSlider = LogoSlider()
    private let brightnessValue = NSTextField(labelWithString: "100%")
    private let batteryBrightness = NSButton(checkboxWithTitle: StudioL10n.t("跟随当前电量", "Follow battery"), target: nil, action: nil)
    private let chargingBreathing = NSButton(checkboxWithTitle: StudioL10n.t("充电时呼吸", "Breathe on charge"), target: nil, action: nil)
    private let brightnessHint = NSTextField(wrappingLabelWithString: "")
    private var batteryRowHeight: NSLayoutConstraint?
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let effectsHeader = NSTextField(labelWithString: StudioL10n.t("灯光模式", "LIGHTING MODES"))
    private let modes = NSStackView()
    private let modeHintLabel = NSTextField(wrappingLabelWithString: StudioL10n.t("将鼠标移到灯效上查看效果说明。", "Hover over a mode to see its effect."))
    private weak var hoveredTile: ModeTile?
    private var lastHoverPoint: NSPoint?
    private let agentTile = ModeTile(title: StudioL10n.t("AI 联动", "AI agent"), symbol: "sparkles", tint: .systemBlue)
    private let morseTile = ModeTile(title: StudioL10n.t("摩尔斯电码", "Morse code"), symbol: "ellipsis.rectangle", tint: .systemGray)
    private var effectTiles: [(LogoEffect, ModeTile)] = []
    private var state: PanelState?
    private var agentEnabled = false
    private var agentSubtitle = ""
    private var agentCanToggle = false
    private var agentSettings = StudioAgentSettings()
    private var powerHint: String?
    private var powerSuppressed = false

    init(finish: MacFinish = .spaceBlack) {
        preview = LogoPreview(finish: finish, compact: true)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        build()
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { true }

    func showGlow(_ glow: Double) { preview.show(glow: glow) }

    func update(_ state: PanelState) {
        guard state != self.state else { return }
        self.state = state
        let animated = window?.isVisible == true
        logoSwitch.setOn(state.isOn, animated: animated)
        logoSwitch.isEnabled = state.canSwitch
        refreshHeader()
        logoLabel.textColor = state.isSupported ? .labelColor : .tertiaryLabelColor
        brightnessCard.isHidden = !state.showsAdjustments
        effectsHeader.isHidden = !state.showsAdjustments
        modes.isHidden = !state.showsAdjustments
        modeHintLabel.isHidden = !state.showsAdjustments
        messageLabel.stringValue = StudioL10n.message(state)
        messageLabel.isHidden = state.message == nil
        if !brightnessSlider.isTracking || !state.canChangeBrightness {
            brightnessSlider.value = state.displayBrightness
            showBrightness(state.displayBrightness)
        }
        brightnessSlider.isEnabled = state.canChangeBrightness
        brightnessRow.alphaValue = state.canChangeBrightness ? 1 : 0.45
        brightnessIcon.image = Self.symbol(state.brightnessOwned ? "lock.fill" : (state.followsBattery ? "battery.75percent" : "sun.max.fill"), size: 15)
        batteryBrightness.state = state.followsBattery ? .on : .off
        batteryBrightness.isEnabled = state.canChooseBrightnessSource
        let hint = state.powerBrightnessLocked
            ? StudioL10n.language.powerBrightnessHint(state.powerDecision, agentLocked: state.agentBrightnessLocked, followsBattery: state.followsBattery)
            : StudioL10n.language.brightnessHint(followsBattery: state.followsBattery, agentLocked: state.agentBrightnessLocked)
        batteryRowHeight?.constant = state.powerBrightnessLocked ? 67 : 49
        chargingBreathing.state = state.breathesWhileCharging ? .on : .off
        chargingBreathing.isEnabled = state.canChangeCharging
        let chargingHint = state.agentModeActive || state.agentBrightnessLocked
            ? StudioL10n.language.chargingPausedHint : StudioL10n.language.chargingBreathingHint
        chargingBreathing.toolTip = chargingHint
        chargingBreathing.setAccessibilityHelp(chargingHint)
        // Active power policy wins; AI and battery ownership remain visible in the guidance.
        brightnessHint.stringValue = state.brightnessOwned ? hint
            : state.agentModeActive ? StudioL10n.language.chargingPausedHint
            : state.breathesWhileCharging && !state.followsBattery ? StudioL10n.language.chargingBreathingHint : hint
        brightnessRow.toolTip = hint
        brightnessSlider.toolTip = hint
        brightnessSlider.setAccessibilityHelp(hint)
        brightnessValue.toolTip = hint
        batteryBrightness.toolTip = hint
        batteryBrightness.setAccessibilityHelp(hint)
        if let sound = effectTiles.first(where: { $0.0 == .sound })?.1 {
            // Keep the grid symmetric, showing an unavailable sound tile as disabled.
            sound.isHidden = false
        }
        updateTiles()
        resizeToFit()
    }

    func updateAgentStatus(enabled: Bool, subtitle: String, canToggle: Bool, settings: StudioAgentSettings = .init()) {
        guard enabled != agentEnabled || subtitle != agentSubtitle || canToggle != agentCanToggle || settings != agentSettings else { return }
        agentEnabled = enabled
        agentSubtitle = subtitle
        agentCanToggle = canToggle
        agentSettings = settings
        updateTiles()
    }

    func updatePowerHint(_ hint: String?, suppressed: Bool = false) {
        guard hint != powerHint || suppressed != powerSuppressed else { return }
        powerHint = hint
        powerSuppressed = suppressed
        refreshHeader()
        updateTiles()
    }
    private func refreshHeader() {
        guard let state else { return }
        if !state.isSupported { statusLabel.stringValue = StudioL10n.t("不支持", "Unsupported") }
        else if !state.isOn { statusLabel.stringValue = StudioL10n.t("灯光已关闭", "Light off") }
        else if let powerHint { statusLabel.stringValue = powerHint }
        else if state.isSendingMorse { statusLabel.stringValue = StudioL10n.t("电码播放中", "Morse playing") }
        else { statusLabel.stringValue = StudioL10n.t("灯光已开启", "Light on") }
    }

    private func updateTiles() {
        guard let state else { return }
        for (effect, tile) in effectTiles {
            let available = effect != .sound || state.showsSound
            tile.isSelected = !agentEnabled && !state.isSendingMorse && state.effect == effect
            tile.isEnabled = state.canAdjust && available
            tile.toolTip = StudioL10n.effect(effect) + " · " +
                (available ? StudioL10n.language.effectDescription(effect) : StudioL10n.t("此 Mac 不支持声音联动。", "Sound unavailable on this Mac."))
            tile.setAccessibilityHelp(tile.toolTip)
        }
        morseTile.isSelected = state.isSendingMorse
        // As with the previous menu item, the dialog can be opened while the light is off;
        // its play button remains disabled until the light and power policy permit it.
        morseTile.isEnabled = state.showsAdjustments
        morseTile.subtitle = state.isSendingMorse ? (powerSuppressed ? StudioL10n.t("已暂停", "Paused") : StudioL10n.t("播放中", "Playing")) : ""
        morseTile.toolTip = StudioL10n.t("摩尔斯电码", "Morse code") + " · " + StudioL10n.language.morseModeDescription
        morseTile.setAccessibilityHelp(morseTile.toolTip)
        agentTile.isSelected = agentEnabled
        agentTile.isEnabled = agentCanToggle
        agentTile.subtitle = agentEnabled ? agentSubtitle : StudioL10n.t("未启用", "Off")
        agentTile.toolTip = StudioL10n.language.agentModeDetails(agentSettings)
        agentTile.setAccessibilityHelp(agentTile.toolTip)
        refreshModeHint()
    }

    // NSMenu tracking may consume mouse-entered and mouse-moved events from custom views.
    // Read the pointer only while the menu is visible, using its existing display link.
    func updateHoverFromMouseLocation() {
        guard let window, window.isVisible else { return }
        updateHover(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    func resetModeHint() {
        lastHoverPoint = nil
        hoveredTile = nil
        refreshModeHint()
    }

    private func updateHover(at point: NSPoint) {
        guard point != lastHoverPoint else { return }
        lastHoverPoint = point
        let tiles = effectTiles.map { $0.1 } + [agentTile, morseTile]
        hoveredTile = modes.isHidden ? nil : tiles.first { tile in
            tile.convert(tile.bounds, to: self).contains(point)
        }
        refreshModeHint()
    }

    private func refreshModeHint() {
        let hint = hoveredTile === agentTile
            ? StudioL10n.language.agentModeDescription(agentSettings)
            : (hoveredTile?.toolTip ?? StudioL10n.t("将鼠标移到灯效上查看效果说明。", "Hover over a mode to see its effect."))
        if modeHintLabel.stringValue != hint { modeHintLabel.stringValue = hint }
    }

    private func build() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        stack.edgeInsets = NSEdgeInsets(top: 9, left: Self.inset, bottom: 7, right: Self.inset)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.widthAnchor.constraint(equalToConstant: Self.width)
        ])

        // A mini live MacBook preview in the header; no separate oversized image.
        let header = NSView()
        logoLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        statusLabel.font = .systemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = .secondaryLabelColor
        let labels = NSStackView(views: [logoLabel, statusLabel])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 3
        logoSwitch.target = self
        logoSwitch.action = #selector(logoSwitchChanged)
        logoSwitch.setAccessibilityLabel(StudioL10n.t("Apple 标志灯光", "Apple logo backlight"))
        for view in [preview, labels, logoSwitch] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(view)
        }
        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: 66),
            preview.widthAnchor.constraint(equalToConstant: 80),
            preview.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 7),
            preview.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            labels.leadingAnchor.constraint(equalTo: preview.trailingAnchor, constant: 9),
            labels.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            labels.trailingAnchor.constraint(lessThanOrEqualTo: logoSwitch.leadingAnchor, constant: -5),
            logoSwitch.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),
            logoSwitch.centerYAnchor.constraint(equalTo: header.centerYAnchor)
        ])
        let headerCard = Card()
        headerCard.add([header])
        addFullWidth(headerCard)

        brightnessIcon.image = Self.symbol("sun.max.fill", size: 15)
        brightnessIcon.contentTintColor = .secondaryLabelColor
        brightnessValue.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        brightnessValue.alignment = .right
        brightnessValue.textColor = .secondaryLabelColor
        brightnessSlider.setAccessibilityLabel(StudioL10n.t("主亮度", "Main brightness"))
        brightnessSlider.onChange = { [weak self] value in
            self?.showBrightness(value)
            self?.onBrightnessChanged?(value)
        }
        for view in [brightnessIcon, brightnessSlider, brightnessValue] { view.translatesAutoresizingMaskIntoConstraints = false; brightnessRow.addSubview(view) }
        NSLayoutConstraint.activate([
            brightnessRow.heightAnchor.constraint(equalToConstant: 39),
            brightnessIcon.leadingAnchor.constraint(equalTo: brightnessRow.leadingAnchor, constant: 12),
            brightnessIcon.centerYAnchor.constraint(equalTo: brightnessRow.centerYAnchor),
            brightnessSlider.leadingAnchor.constraint(equalTo: brightnessIcon.trailingAnchor, constant: 9),
            brightnessSlider.centerYAnchor.constraint(equalTo: brightnessRow.centerYAnchor),
            brightnessSlider.trailingAnchor.constraint(equalTo: brightnessValue.leadingAnchor, constant: -8),
            brightnessValue.widthAnchor.constraint(equalToConstant: 34),
            brightnessValue.trailingAnchor.constraint(equalTo: brightnessRow.trailingAnchor, constant: -11),
            brightnessValue.centerYAnchor.constraint(equalTo: brightnessRow.centerYAnchor)
        ])
        let batteryRow = NSView()
        batteryBrightness.font = .systemFont(ofSize: 11, weight: .medium)
        batteryBrightness.target = self
        batteryBrightness.action = #selector(batteryBrightnessChanged)
        chargingBreathing.font = .systemFont(ofSize: 11, weight: .medium)
        chargingBreathing.target = self
        chargingBreathing.action = #selector(chargingBreathingChanged)
        brightnessHint.font = .systemFont(ofSize: 10)
        brightnessHint.textColor = .secondaryLabelColor
        brightnessHint.maximumNumberOfLines = 3
        brightnessHint.preferredMaxLayoutWidth = Self.cardWidth - 24
        for view in [batteryBrightness, chargingBreathing, brightnessHint] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            batteryRow.addSubview(view)
        }
        let rowHeight = batteryRow.heightAnchor.constraint(equalToConstant: 49)
        batteryRowHeight = rowHeight
        NSLayoutConstraint.activate([
            rowHeight,
            batteryRow.widthAnchor.constraint(equalToConstant: Self.cardWidth),
            batteryBrightness.leadingAnchor.constraint(equalTo: batteryRow.leadingAnchor, constant: 12),
            batteryBrightness.topAnchor.constraint(equalTo: batteryRow.topAnchor),
            batteryBrightness.trailingAnchor.constraint(lessThanOrEqualTo: chargingBreathing.leadingAnchor, constant: -6),
            chargingBreathing.leadingAnchor.constraint(equalTo: batteryRow.centerXAnchor, constant: 4),
            chargingBreathing.topAnchor.constraint(equalTo: batteryRow.topAnchor),
            chargingBreathing.trailingAnchor.constraint(lessThanOrEqualTo: batteryRow.trailingAnchor, constant: -12),
            brightnessHint.leadingAnchor.constraint(equalTo: batteryRow.leadingAnchor, constant: 12),
            brightnessHint.trailingAnchor.constraint(equalTo: batteryRow.trailingAnchor, constant: -12),
            brightnessHint.topAnchor.constraint(equalTo: batteryBrightness.bottomAnchor, constant: 1),
            brightnessHint.bottomAnchor.constraint(lessThanOrEqualTo: batteryRow.bottomAnchor, constant: -4)
        ])
        brightnessCard.add([brightnessRow, batteryRow])
        addFullWidth(brightnessCard)

        messageLabel.font = .systemFont(ofSize: 11)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.maximumNumberOfLines = 0
        messageLabel.preferredMaxLayoutWidth = Self.cardWidth
        addFullWidth(messageLabel)
        effectsHeader.font = .systemFont(ofSize: 11, weight: .medium)
        effectsHeader.textColor = .secondaryLabelColor
        addFullWidth(effectsHeader)

        // Steady is an explicit mode now, rather than requiring a second click to disable an effect.
        let specs: [(LogoEffect, String, NSColor)] = [
            (.none, "lightbulb.fill", .systemOrange),
            (.breathe, "wind", .systemTeal),
            (.pulse, "waveform", .systemIndigo),
            (.heartbeat, "heart.fill", .systemPink),
            (.doubleFlash, "bolt.horizontal.fill", .systemYellow),
            (.lighthouse, "light.beacon.max.fill", .systemCyan),
            (.candle, "flame.fill", .systemOrange),
            (.sound, "music.note", .systemPurple)
        ]
        for (effect, symbol, tint) in specs {
            let tile = ModeTile(title: StudioL10n.effect(effect), symbol: symbol, tint: tint)
            tile.target = self
            tile.action = #selector(effectPressed(_:))
            tile.setAccessibilityLabel(StudioL10n.effect(effect))
            effectTiles.append((effect, tile))
        }
        agentTile.target = self
        agentTile.action = #selector(agentPressed)
        agentTile.setAccessibilityLabel(StudioL10n.t("AI 任务状态", "AI agent status"))
        morseTile.target = self
        morseTile.action = #selector(morsePressed)
        morseTile.setAccessibilityLabel(StudioL10n.t("摩尔斯电码", "Morse code"))
        modes.orientation = .vertical
        modes.alignment = .width
        modes.spacing = 5
        let pairs = [(effectTiles[0].1, effectTiles[1].1), (effectTiles[2].1, effectTiles[3].1),
                     (effectTiles[4].1, effectTiles[5].1), (effectTiles[6].1, agentTile),
                     (effectTiles[7].1, morseTile)]
        for (a, b) in pairs {
            let row = NSStackView(views: [a, b])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.distribution = .fillEqually
            row.spacing = 5
            a.heightAnchor.constraint(equalToConstant: 40).isActive = true
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            // NSStackView otherwise keeps the intrinsic 118pt tiles right-aligned.
            // Fill the same card width as the header and slider with equal-width columns.
            let tileWidth = (Self.cardWidth - row.spacing) / 2
            a.widthAnchor.constraint(equalToConstant: tileWidth).isActive = true
            b.widthAnchor.constraint(equalToConstant: tileWidth).isActive = true
            modes.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: Self.cardWidth).isActive = true
        }
        addFullWidth(modes)
        modeHintLabel.font = .systemFont(ofSize: 11)
        modeHintLabel.textColor = .secondaryLabelColor
        modeHintLabel.maximumNumberOfLines = 2
        modeHintLabel.preferredMaxLayoutWidth = Self.cardWidth
        modeHintLabel.heightAnchor.constraint(equalToConstant: 30).isActive = true
        addFullWidth(modeHintLabel)
    }

    private func addFullWidth(_ view: NSView) {
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalToConstant: Self.cardWidth).isActive = true
    }
    private func resizeToFit() {
        layoutSubtreeIfNeeded()
        let height = stack.fittingSize.height
        if abs(frame.height - height) > 0.5 { setFrameSize(NSSize(width: Self.width, height: height)) }
    }
    private func showBrightness(_ value: Double) {
        brightnessValue.stringValue = "\(Int((min(max(0, value), 1) * 100).rounded()))%"
    }
    @objc private func batteryBrightnessChanged() {
        guard state?.canChooseBrightnessSource == true else { return }
        onBatteryBrightnessChanged?(batteryBrightness.state == .on)
    }
    @objc private func chargingBreathingChanged() {
        guard state?.canChangeCharging == true else { return }
        onChargingBreathingChanged?(chargingBreathing.state == .on)
    }
    @objc private func logoSwitchChanged() { onLogoSwitched?(logoSwitch.isOn) }
    @objc private func agentPressed() { onAgentToggled?() }
    @objc private func morsePressed() { onMorseRequested?() }
    @objc private func effectPressed(_ sender: ModeTile) {
        guard let effect = effectTiles.first(where: { $0.1 === sender })?.0 else { return }
        onEffectChosen?(effect)
    }
    fileprivate static func symbol(_ name: String, size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
    }

    #if DEBUG
    // The documentation renderer can show the exact text a hover would display.
    func previewAgentHover() {
        layoutSubtreeIfNeeded()
        let rect = agentTile.convert(agentTile.bounds, to: self)
        updateHover(at: NSPoint(x: rect.midX, y: rect.midY))
    }

    func previewHover(_ effect: LogoEffect) {
        guard let tile = effectTiles.first(where: { $0.0 == effect })?.1 else { return }
        layoutSubtreeIfNeeded()
        let rect = tile.convert(tile.bounds, to: self)
        updateHover(at: NSPoint(x: rect.midX, y: rect.midY))
    }

    /// Drive the actual custom control targets, independent of hardware.
    func smokeTest() {
        precondition(logoLabel.stringValue == "GlowLogoStudio")
        precondition(LogoPreview.indicatorSymbol == "apple.logo" &&
                     NSImage(systemSymbolName: LogoPreview.indicatorSymbol, accessibilityDescription: nil) != nil)
        precondition(logoLabel.intrinsicContentSize.width <= Self.cardWidth)
        var selected: LogoEffect?
        var toggles = 0
        var morseRequests = 0
        onEffectChosen = { selected = $0 }
        onAgentToggled = { toggles += 1 }
        onMorseRequested = { morseRequests += 1 }
        var batteryRequests: [Bool] = []
        var sliderRequests = 0
        var chargingRequests: [Bool] = []
        onChargingBreathingChanged = { chargingRequests.append($0) }
        onBatteryBrightnessChanged = { batteryRequests.append($0) }
        onBrightnessChanged = { _ in sliderRequests += 1 }
        var brightnessState = state!
        let powerCases: [StudioPowerDecision] = [
            .init(brightnessCeiling: 0.4, reason: .batteryCap),
            .init(brightnessCeiling: 0.25, reason: .quietHours),
            .init(brightnessCeiling: 0, suppressLighting: true, reason: .lowBattery),
            .init(brightnessCeiling: 0, suppressLighting: true, reason: .locked),
            .init(brightnessCeiling: 0, suppressLighting: true, reason: .timedPause)
        ]
        for decision in powerCases {
            brightnessState.powerDecision = decision
            update(brightnessState)
            precondition(!brightnessSlider.isEnabled && !batteryBrightness.isEnabled)
            precondition(brightnessSlider.value == brightnessState.displayBrightness)
            precondition(brightnessHint.stringValue == StudioL10n.language.powerBrightnessHint(decision, agentLocked: false, followsBattery: false))
            precondition(!brightnessSlider.accessibilityPerformIncrement())
            batteryBrightness.performClick(nil)
            precondition(batteryRequests.isEmpty && sliderRequests == 0)
        }
        brightnessState.agentModeActive = true
        brightnessState.agentBrightnessLocked = true
        brightnessState.followsBattery = true
        update(brightnessState)
        precondition(brightnessHint.stringValue == StudioL10n.language.powerBrightnessHint(brightnessState.powerDecision, agentLocked: true, followsBattery: true))
        brightnessState.powerDecision = .normal
        update(brightnessState)
        precondition(!brightnessSlider.isEnabled && brightnessHint.stringValue == StudioL10n.language.agentBrightnessHint)
        brightnessState.agentModeActive = false
        brightnessState.agentBrightnessLocked = false
        brightnessState.followsBattery = false
        update(brightnessState)
        precondition(brightnessSlider.isEnabled && batteryBrightness.isEnabled && brightnessSlider.value == brightnessState.brightness)
        print("Smart power: all five active reasons, limits, ownership, blocked input and restoration OK")
        precondition(brightnessSlider.isEnabled && batteryBrightness.isEnabled && chargingBreathing.isEnabled)
        chargingBreathing.performClick(nil)
        precondition(chargingRequests == [true])
        brightnessState.breathesWhileCharging = true
        update(brightnessState)
        precondition(chargingBreathing.state == .on)
        brightnessState.agentModeActive = true
        update(brightnessState)
        precondition(!chargingBreathing.isEnabled && chargingBreathing.state == .on && brightnessSlider.isEnabled)
        precondition(brightnessHint.stringValue == StudioL10n.language.chargingPausedHint)
        chargingBreathing.performClick(nil)
        precondition(chargingRequests == [true])
        brightnessState.agentModeActive = false
        update(brightnessState)
        precondition(chargingBreathing.isEnabled && chargingBreathing.state == .on)
        chargingBreathing.performClick(nil)
        precondition(chargingRequests == [true, false])
        brightnessState.breathesWhileCharging = false
        update(brightnessState)
        batteryBrightness.performClick(nil)
        precondition(batteryRequests == [true])
        brightnessState.followsBattery = true
        update(brightnessState)
        precondition(batteryBrightness.state == .on && !brightnessSlider.isEnabled && chargingBreathing.isEnabled)
        precondition(!brightnessSlider.accessibilityPerformIncrement() && sliderRequests == 0)
        batteryBrightness.performClick(nil)
        precondition(batteryRequests == [true, false])
        brightnessState.agentBrightnessLocked = true
        brightnessState.agentModeActive = true
        update(brightnessState)
        precondition(!batteryBrightness.isEnabled && !brightnessSlider.isEnabled && !chargingBreathing.isEnabled)
        precondition(brightnessHint.stringValue == StudioL10n.language.agentBrightnessHint)
        batteryBrightness.performClick(nil)
        precondition(batteryRequests == [true, false])
        brightnessState.agentBrightnessLocked = false
        brightnessState.agentModeActive = false
        brightnessState.followsBattery = false
        update(brightnessState)
        precondition(brightnessSlider.isEnabled && batteryBrightness.isEnabled && brightnessSlider.accessibilityPerformIncrement())
        precondition(sliderRequests == 1)
        layoutSubtreeIfNeeded()
        precondition(abs(batteryBrightness.convert(batteryBrightness.bounds, to: self).minX - (Self.inset + 12)) < 1,
                     "Battery option must align to the brightness card's leading inset")
        let batteryFrame = batteryBrightness.convert(batteryBrightness.bounds, to: self)
        let chargingFrame = chargingBreathing.convert(chargingBreathing.bounds, to: self)
        precondition(batteryFrame.maxX + 5 <= chargingFrame.minX && abs(batteryFrame.minY - chargingFrame.minY) < 1 &&
                     chargingFrame.maxX <= Self.width - Self.inset - 11,
                     "Battery and charging options must be adjacent, aligned and unclipped")
        precondition(batteryBrightness.intrinsicContentSize.width <= batteryFrame.width + 1 &&
                     chargingBreathing.intrinsicContentSize.width <= chargingFrame.width + 1,
                     "Both localized checkbox labels must fit")
        print("Brightness source, charging choice, independent controls, AI suspension/restoration and alignment OK")
        precondition(Set(effectTiles.map { $0.0 }) == Set(LogoEffect.allCases))
        for (effect, tile) in effectTiles {
            precondition(tile.hasIcon)
            precondition(tile.accessibilityPerformPress()); precondition(selected == effect)
            var next = state!
            next.effect = effect
            update(next)
            precondition(tile.isSelected)
        }
        precondition(morseTile.hasIcon && agentTile.hasIcon)
        precondition(agentTile.accessibilityPerformPress() && toggles == 1)
        precondition(morseTile.accessibilityPerformPress() && morseRequests == 1)
        var next = state!
        next.morse = MorseMessage(text: "SOS", loops: true)
        update(next)
        precondition(morseTile.isSelected && effectTiles.allSatisfy { !$0.1.isSelected })
        next.morse = nil
        next.isOn = false
        update(next)
        precondition(!batteryBrightness.isEnabled && !chargingBreathing.isEnabled)
        precondition(effectTiles.allSatisfy { !$0.1.isEnabled } && morseTile.isEnabled)
        next.isOn = true; next.showsSound = false
        update(next)
        precondition(effectTiles.first { $0.0 == .sound }?.1.isEnabled == false)
        layoutSubtreeIfNeeded()
        let rects = (effectTiles.map { $0.1 } + [agentTile, morseTile]).map { $0.convert($0.bounds, to: self) }
        precondition(rects.allSatisfy { abs($0.width - (Self.cardWidth-5)/2) < 1 }, "Tiles should fill both columns")
        precondition(abs(rects.map(\.minX).min()! - Self.inset) < 1 &&
                     abs(rects.map(\.maxX).max()! - (Self.width-Self.inset)) < 1,
                     "Grid should align with header and slider")
        let sound = effectTiles.first { $0.0 == .sound }!.1
        let soundRect = sound.convert(sound.bounds, to: self)
        let agentRect = agentTile.convert(agentTile.bounds, to: self)
        let morseRect = morseTile.convert(morseTile.bounds, to: self)
        precondition(agentRect.minY < soundRect.minY &&
                     abs(morseRect.minY - soundRect.minY) < 1 && morseRect.minX > soundRect.minX,
                     "Row-major order must be AI, Sound, Morse")
        next.showsSound = true
        update(next)
        let beforeHover = state
        for tile in effectTiles.map({ $0.1 }) + [agentTile, morseTile] {
            let rect = tile.convert(tile.bounds, to: self)
            updateHover(at: NSPoint(x: rect.midX, y: rect.midY))
            let expected = tile === agentTile ? StudioL10n.language.agentModeDescription(agentSettings) : tile.toolTip
            precondition(modeHintLabel.stringValue == expected && !modeHintLabel.stringValue.isEmpty)
        }
        var custom = StudioAgentSettings(completionSeconds: 25)
        custom.setAppearance(.init(light: .candle), for: .working)
        custom.setAppearance(.init(light: .off), for: .done)
        updateAgentStatus(enabled: false, subtitle: "", canToggle: true, settings: custom)
        previewAgentHover()
        precondition(modeHintLabel.stringValue == StudioL10n.language.agentModeDescription(custom))
        precondition(modeHintLabel.stringValue.contains("25"))
        precondition(agentTile.toolTip == StudioL10n.language.agentModeDetails(custom))
        precondition(state == beforeHover && morseRequests == 1 && toggles == 1, "Hover must not select or play a mode")
        resetModeHint()
        precondition(modeHintLabel.stringValue == StudioL10n.t("将鼠标移到灯效上查看效果说明。", "Hover over a mode to see its effect."))
        precondition(frame.height < 470, "Main controls should be compact")
        print("Home tiles: eight effects, Morse and AI actions, all hover descriptions and order verified; panel \(frame.width)x\(frame.height)")
    }
    #endif
}

/// A compact two-column choice. Drawn natively so selected/disabled styling and
/// the icon remain visible even before AppKit's menu window becomes key.
@MainActor
private final class ModeTile: NSControl {
    private let title: String
    private let symbol: String
    private let tint: NSColor
    private var pressed = false { didSet { needsDisplay = true } }
    var subtitle = "" { didSet { if subtitle != oldValue { needsDisplay = true } } }
    var isSelected = false {
        didSet {
            if isSelected != oldValue {
                needsDisplay = true
                NSAccessibility.post(element: self, notification: .valueChanged)
            }
        }
    }
    override var isEnabled: Bool { didSet { needsDisplay = true } }
    init(title: String, symbol: String, tint: NSColor) {
        self.title = title; self.symbol = symbol; self.tint = tint
        super.init(frame: .zero)
        setAccessibilityLabel(title)
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    var hasIcon: Bool { NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil }
    override var intrinsicContentSize: NSSize { NSSize(width: 118, height: 40) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let background = isSelected
            ? NSColor.controlAccentColor.withAlphaComponent(dark ? 0.25 : 0.16)
            : NSColor(white: 1, alpha: dark ? 0.075 : 0.76)
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        background.setFill(); shape.fill()
        if isSelected {
            NSColor.controlAccentColor.withAlphaComponent(0.68).setStroke()
            shape.lineWidth = 1; shape.stroke()
        }
        if pressed {
            NSColor.labelColor.withAlphaComponent(0.07).setFill(); shape.fill()
        }
        let opacity: CGFloat = isEnabled ? 1 : 0.4
        let ink = NSColor.labelColor.withAlphaComponent(opacity)
        let glyphColor = (isSelected ? NSColor.controlAccentColor : tint).withAlphaComponent(opacity)
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold).applying(.init(paletteColors: [glyphColor]))) {
            image.draw(in: NSRect(x: 10, y: (bounds.height - image.size.height) / 2, width: image.size.width, height: image.size.height), from: .zero, operation: .sourceOver, fraction: 1)
        }
        let textX: CGFloat = 33
        let textWidth = max(1, bounds.width - textX - (isSelected ? 19 : 6))
        let font = NSFont.systemFont(ofSize: 12, weight: isSelected ? .semibold : .medium)
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .paragraphStyle: style]
        let textHeight: CGFloat = 15
        let y = subtitle.isEmpty ? (bounds.height - textHeight) / 2 : bounds.height / 2
        (title as NSString).draw(in: NSRect(x: textX, y: y, width: textWidth, height: textHeight), withAttributes: attrs)
        if !subtitle.isEmpty {
            (subtitle as NSString).draw(in: NSRect(x: textX, y: y - 13, width: textWidth, height: 13),
                withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor.withAlphaComponent(opacity), .paragraphStyle: style])
        }
        if isSelected, let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .bold).applying(.init(paletteColors: [NSColor.controlAccentColor.withAlphaComponent(opacity)]))) {
            check.draw(in: NSRect(x: bounds.width - 15, y: (bounds.height - check.size.height) / 2, width: check.size.width, height: check.size.height), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
    override func mouseDown(with event: NSEvent) { if isEnabled { pressed = true } }
    override func mouseDragged(with event: NSEvent) { if isEnabled { pressed = bounds.contains(convert(event.locationInWindow, from: nil)) } }
    override func mouseUp(with event: NSEvent) {
        let activate = isEnabled && pressed; pressed = false
        if activate { sendAction(action, to: target) }
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityValue() -> Any? {
        (isSelected ? StudioL10n.t("已选择", "Selected") : StudioL10n.t("未选择", "Not selected")) + (subtitle.isEmpty ? "" : " " + subtitle)
    }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        sendAction(action, to: target)
        return true
    }
}

/// A round button with an SF Symbol, drawn by the app like `LogoSwitch` (so it has its colours from the
/// menu's first frame). While active it's filled with the accent colour and shows `activeSymbol`.
final class SymbolButton: NSControl {
    static let diameter: CGFloat = 24
    private let symbol: String
    private let activeSymbol: String
    private var isPressed = false { didSet { needsDisplay = true } }

    /// What VoiceOver says while it's active, and while it isn't.
    var activeDescription = StudioL10n.t("播放中", "Playing")
    var inactiveDescription: String?

    /// Whether this button's action is under way (pressing it again stops it), or, for a switch,
    /// whether it's on.
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            needsDisplay = true
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }

    override var isEnabled: Bool { didSet { needsDisplay = true } }

    init(symbol: String, activeSymbol: String) {
        self.symbol = symbol
        self.activeSymbol = activeSymbol
        super.init(frame: NSRect(x: 0, y: 0, width: Self.diameter, height: Self.diameter))
        for orientation in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            setContentHuggingPriority(.required, for: orientation)
            setContentCompressionResistancePriority(.required, for: orientation)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.diameter, height: Self.diameter) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        let tint: NSColor
        if isActive {
            NSColor.controlAccentColor.withAlphaComponent(isPressed ? 0.75 : 1).setFill()
            tint = .white
        } else {
            NSColor.labelColor.withAlphaComponent(isPressed ? 0.2 : 0.1).setFill()
            tint = .labelColor
        }
        circle.fill()
        guard let image = NSImage(systemSymbolName: isActive ? activeSymbol : symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [tint])))
        else { return }
        let size = image.size
        let rect = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                          width: size.width, height: size.height)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.35)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled else { return }
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled, isPressed else { return }
        isPressed = false
        sendAction(action, to: target)
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityValue() -> Any? { isActive ? activeDescription : inactiveDescription }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        sendAction(action, to: target)
        return true
    }
}

/// A live view of the logo: the back of the MacBook Pro in its own finish (space black or silver) and
/// in the lid's real proportions, with the logo glowing on it.
final class LogoPreview: NSView {
    // This symbol is a live depiction of the actual hardware light, not the app's brand.
    static let indicatorSymbol = "apple.logo"
    private static let lidSize = NSSize(width: 116, height: 82)
    private static let logoSize = NSSize(width: 26, height: 26)
    private let displayLidSize: NSSize
    private let displayLogoSize: NSSize
    private let top: NSColor
    private let bottom: NSColor
    private let edge: NSColor
    private let markColor: NSColor
    private let markOpacity: CGFloat
    private let symbol: NSImage?
    private(set) var shownGlow = 0.0
    private var onlyLight = false
    private var withShadow = true

    init(finish: MacFinish, compact: Bool = false) {
        displayLidSize = compact ? NSSize(width: 76, height: 54) : Self.lidSize
        displayLogoSize = compact ? NSSize(width: 19, height: 19) : Self.logoSize
        switch finish {
        case .spaceBlack:
            top = NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1)
            bottom = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
            edge = NSColor(white: 1, alpha: 0.14); markColor = .white; markOpacity = 0.10
        case .silver:
            top = NSColor(srgbRed: 0.86, green: 0.865, blue: 0.87, alpha: 1)
            bottom = NSColor(srgbRed: 0.72, green: 0.725, blue: 0.735, alpha: 1)
            edge = NSColor(white: 0, alpha: 0.16); markColor = .black; markOpacity = 0.15
        }
        symbol = NSImage(systemSymbolName: Self.indicatorSymbol, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "lightbulb.fill", accessibilityDescription: nil)
        super.init(frame: .zero)
        wantsLayer = true
        heightAnchor.constraint(equalToConstant: displayLidSize.height).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(StudioL10n.t("Apple 标志灯光实时预览", "Live view of the Apple logo"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { true }

    /// The mini preview is redrawn only when the live glow changes. Rendering
    /// the symbol as part of the view (rather than assigning an NSImage into
    /// layer contents) also works consistently in non-key menu windows.
    override func draw(_ dirtyRect: NSRect) {
        let lidRect = NSRect(x: (bounds.width - displayLidSize.width) / 2, y: 0,
                             width: displayLidSize.width, height: displayLidSize.height)
        let logoRect = NSRect(x: lidRect.midX - displayLogoSize.width / 2, y: lidRect.midY - displayLogoSize.height / 2,
                              width: displayLogoSize.width, height: displayLogoSize.height)
        if !onlyLight {
            let path = NSBezierPath(roundedRect: lidRect.insetBy(dx: 0.25, dy: 0.25), xRadius: 7, yRadius: 7)
            NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: -90)
            edge.setStroke(); path.lineWidth = 0.5; path.stroke()
        }
        func drawSymbol(_ color: NSColor, fraction: CGFloat) {
            guard let image = symbol?.withSymbolConfiguration(.init(pointSize: displayLogoSize.height, weight: .regular)
                    .applying(.init(paletteColors: [color]))) else { return }
            let ratio = min(logoRect.width / image.size.width, logoRect.height / image.size.height)
            let width = image.size.width * ratio, height = image.size.height * ratio
            let rect = NSRect(x: logoRect.midX - width / 2, y: logoRect.midY - height / 2, width: width, height: height)
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: nil)
        }
        if !onlyLight { drawSymbol(markColor, fraction: markOpacity) }
        guard shownGlow > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        if withShadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.white.withAlphaComponent(shownGlow)
            shadow.shadowOffset = .zero
            shadow.shadowBlurRadius = 7
            shadow.set()
        }
        drawSymbol(.white, fraction: shownGlow)
        NSGraphicsContext.restoreGraphicsState()
    }

    func show(glow: Double) {
        let value = min(max(glow, 0), 1)
        guard abs(value - shownGlow) >= 0.002 else { return }
        shownGlow = value
        needsDisplay = true
    }
}

/// A rounded, slightly raised group of rows, like a section in iOS Settings.
private final class Card: NSView {
    /// The rows, without the card's background (e.g. to fade them).
    let rows = NSStackView()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        rows.orientation = .vertical
        rows.alignment = .width
        rows.spacing = 0
        rows.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rows)
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: topAnchor),
            rows.bottomAnchor.constraint(equalTo: bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func add(_ views: [NSView]) {
        views.forEach(rows.addArrangedSubview)
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = NSColor(white: 1, alpha: isDark ? 0.08 : 0.75).cgColor
    }
}

/// A hairline between rows that starts under the row's text, as in iOS Settings.
private final class Separator: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        let thickness = 1 / (window?.backingScaleFactor ?? 2)
        let start = ControlPanel.textColumn
        NSRect(x: start, y: 0, width: max(0, bounds.width - start), height: thickness).fill()
    }
}

/// A white symbol on a coloured rounded square, like the icons in iOS Settings.
private final class IconTile: NSView {
    private let color: NSColor
    var isDimmed = false { didSet { alphaValue = isDimmed ? 0.35 : 1 } }

    init(symbol: String, color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        let image = NSImageView(image: ControlPanel.symbol(symbol, size: 12) ?? NSImage())
        image.contentTintColor = .white
        image.translatesAutoresizingMaskIntoConstraints = false
        addSubview(image)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: ControlPanel.tileSize),
            heightAnchor.constraint(equalToConstant: ControlPanel.tileSize),
            image.centerXAnchor.constraint(equalTo: centerXAnchor),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = color.cgColor
    }
}

/// An iOS-style slider: a thin rounded track, filled up to a round white knob.
final class LogoSlider: NSView {
    /// 0…1.
    var value = 1.0 { didSet { needsDisplay = true } }
    /// Whether it takes input. It looks the same either way: the panel greys out its whole row.
    var isEnabled = true
    var onChange: ((Double) -> Void)?
    private(set) var isTracking = false

    static let knobDiameter: CGFloat = 22
    private let trackHeight: CGFloat = 4

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 28) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let radius = Self.knobDiameter / 2
        let track = NSRect(x: radius, y: bounds.midY - trackHeight / 2,
                           width: max(0, bounds.width - Self.knobDiameter), height: trackHeight)
        let knobX = track.minX + CGFloat(value) * track.width

        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: track, xRadius: trackHeight / 2, yRadius: trackHeight / 2).fill()

        var filled = track
        filled.size.width = knobX - track.minX
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: filled, xRadius: trackHeight / 2, yRadius: trackHeight / 2).fill()

        let knob = NSRect(x: knobX - radius, y: bounds.midY - radius, width: Self.knobDiameter, height: Self.knobDiameter)
            .insetBy(dx: 1, dy: 1)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 2.5
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: knob).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.06).setStroke()
        NSBezierPath(ovalIn: knob.insetBy(dx: 0.25, dy: 0.25)).stroke()
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isTracking = true
        track(event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, isTracking else { return }
        track(event)
    }

    override func mouseUp(with event: NSEvent) {
        isTracking = false
    }

    private func track(_ event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        let usable = max(1, bounds.width - Self.knobDiameter)
        setValueFromUser(Double((x - Self.knobDiameter / 2) / usable))
    }

    private func setValueFromUser(_ newValue: Double) {
        let clamped = min(max(newValue, 0), 1)
        guard clamped != value else { return }
        value = clamped
        onChange?(clamped)
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityValue() -> Any? { NSNumber(value: value) }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityPerformIncrement() -> Bool { step(by: 0.1) }
    override func accessibilityPerformDecrement() -> Bool { step(by: -0.1) }

    private func step(by delta: Double) -> Bool {
        guard isEnabled else { return false }
        setValueFromUser(value + delta)
        return true
    }
}

#if DEBUG
/// Draws the panel in each state to a PNG, for checking how it looks.
///
/// Optional settings, for pictures of the app (e.g. the website's). Without them the output is as before:
/// - `LOGOLIGHT_RENDER_SCALE`: pixels per point, 2 by default, up to 16 (e.g. 4 for a larger, crisp picture,
///   or 14 for a live view about 800 points wide on a Retina screen). With a scale given, layer images and
///   shadows are drawn as a screen at that scale draws them: the logo sharp, and its glow as wide as in the
///   menu. (Without one, the logo is drawn at the screen's scale and its glow in pixels, as before.)
/// - `LOGOLIGHT_RENDER_TRANSPARENT`: leaves the background clear instead of a menu-like grey, so the
///   picture can be placed on any backdrop (the cards are translucent, as in the real menu).
/// - `LOGOLIGHT_RENDER_GLOW`, `LOGOLIGHT_RENDER_BRIGHTNESS`, `LOGOLIGHT_RENDER_EFFECT`: the live view's
///   glow (0.75), the slider (0.6, also the charge in `battery-*.png`) and the effect that's on
///   (`heartbeat`) in the panels.
/// - `LOGOLIGHT_RENDER_GLOWS`: glow levels, e.g. `0,0.5,1`, to also draw the live view alone at each
///   level, in both finishes (`live-black-50.png`, `live-silver-50.png`). It also prints where the lid is
///   in each panel, to place those pictures over it.
/// - `LOGOLIGHT_RENDER_LIGHT`: also draws the logo's light alone, fully lit, lid-sized on clear: with its glow
///   (`live-light.png`) and without it (`live-light-shape.png`). Over `live-black-0.png`, the first at opacity g
///   with the second on top, both in a group at opacity g, give the live view at glow g, as `show(glow:)` draws
///   it (the glow's own opacity is g as well, so it shows at g²). The light is the same in both finishes.
/// - `LOGOLIGHT_RENDER_ICON`: also draws the menu bar icon while the logo is on (`icon-on.png`, black
///   on clear, as the template the menu bar tints).
/// - `LOGOLIGHT_RENDER_MENU`: also draws the whole menu with the logo on (`menu-dark.png`, `menu-light.png`):
///   the panel and, under it, the menu's own items (Disable Password and Launch at Login checked, Lit with Lid
///   Closed with its second line, Quit LogoLight), in the menu's rounded shape on clear. An `NSMenu` can't be
///   drawn offscreen, so the items are drawn here to look like its (`MenuPicture`).
@MainActor
enum PanelRenderer {
    private struct Options {
        var scale = 2
        /// Without a scale given, the window draws at the screen's, as it always has.
        var scaleIsSet = false
        var transparent = false
        var glow = 0.75
        var brightness = 0.6
        var effect = LogoEffect.heartbeat
        var glows: [Double] = []
        var light = false
        var icon = false
        var menu = false

        init(_ environment: [String: String]) {
            if let scale = environment["LOGOLIGHT_RENDER_SCALE"].flatMap(Int.init), (1...16).contains(scale) {
                self.scale = scale
                scaleIsSet = true
            }
            transparent = environment["LOGOLIGHT_RENDER_TRANSPARENT"] != nil
            if let glow = environment["LOGOLIGHT_RENDER_GLOW"].flatMap(Double.init) { self.glow = min(max(glow, 0), 1) }
            if let brightness = environment["LOGOLIGHT_RENDER_BRIGHTNESS"].flatMap(Double.init) {
                self.brightness = min(max(brightness, 0), 1)
            }
            if let effect = environment["LOGOLIGHT_RENDER_EFFECT"].flatMap(LogoEffect.init(rawValue:)) { self.effect = effect }
            glows = (environment["LOGOLIGHT_RENDER_GLOWS"] ?? "").split(separator: ",")
                .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }.map { min(max($0, 0), 1) }
            light = environment["LOGOLIGHT_RENDER_LIGHT"] != nil
            icon = environment["LOGOLIGHT_RENDER_ICON"] != nil
            menu = environment["LOGOLIGHT_RENDER_MENU"] != nil
        }
    }

    /// Drawing assumes top-down layers, as in the panel.
    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// A window that draws its views at any scale, not just the screen's, so text and symbols stay sharp.
    private final class RenderWindow: NSWindow {
        var scale: CGFloat?
        override var backingScaleFactor: CGFloat { scale ?? super.backingScaleFactor }
    }

    static func render(to folder: String) {
        let options = Options(ProcessInfo.processInfo.environment)
        func state(_ setting: LogoIllumination, isSupported: Bool = true, canControlDirectly: Bool = true,
                   canFollowSound: Bool = true, followsBattery: Bool = false,
                   breathesWhileCharging: Bool = false) -> PanelState {
            let status = LogoStatus(isSupported: isSupported, setting: isSupported ? setting : nil, source: .daemon,
                                    isLit: setting == .on, outputLevel: 0.2)
            return PanelState(status: status, canControlDirectly: canControlDirectly, canFollowSound: canFollowSound,
                              effect: options.effect, brightness: options.brightness, followsBattery: followsBattery,
                              breathesWhileCharging: breathesWhileCharging)
        }
        let on = state(.on)
        var looping = on
        looping.morse = MorseMessage(text: "SOS", loops: true)
        looping.morseLoops = true
        let states = [("on", on), ("morse", looping), ("off", state(.off)), ("battery", state(.on, followsBattery: true)),
                      ("nosound", state(.on, canFollowSound: false)),
                      ("charging", state(.on, breathesWhileCharging: true)),
                      ("fallback", state(.on, canControlDirectly: false)), ("unsupported", state(.off, isSupported: false))]
        for (name, state) in states {
            for (suffix, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                write(state, appearance: appearance, options: options, to: "\(folder)/\(name)-\(suffix).png")
            }
        }
        for (suffix, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            write(on, finish: .silver, appearance: appearance, options: options, to: "\(folder)/on-silver-\(suffix).png")
        }
        if options.menu {
            for (suffix, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                let panel = ControlPanel(finish: .spaceBlack)
                panel.update(on)
                panel.updateAgentStatus(enabled: false, subtitle: "", canToggle: true)
                panel.showGlow(options.glow)
                if ProcessInfo.processInfo.environment["LOGOSTUDIO_RENDER_HOVER_EFFECT"] == "agent" {
                    panel.previewAgentHover()
                } else if let hover = ProcessInfo.processInfo.environment["LOGOSTUDIO_RENDER_HOVER_EFFECT"].flatMap(LogoEffect.init(rawValue:)) {
                    panel.previewHover(hover)
                }
                draw(MenuPicture(panel: panel, isDark: appearance == .darkAqua, state: on), appearance: appearance, options: options,
                     background: nil, to: "\(folder)/menu-\(suffix).png")
                let agentPanel = ControlPanel(finish: .spaceBlack)
                var aiBrightness = on
                aiBrightness.agentBrightnessLocked = true
                aiBrightness.agentModeActive = true
                aiBrightness.breathesWhileCharging = true
                aiBrightness.brightness = 0.35
                aiBrightness.animationSpeed = 1.5
                agentPanel.update(aiBrightness)
                agentPanel.updateAgentStatus(enabled: true, subtitle: StudioL10n.t("工作中", "Working"), canToggle: true)
                agentPanel.showGlow(options.glow)
                draw(MenuPicture(panel: agentPanel, isDark: appearance == .darkAqua, state: aiBrightness), appearance: appearance, options: options,
                     background: nil, to: "\(folder)/menu-ai-\(suffix).png")
                var sound = on
                sound.effect = .sound
                sound.animationSpeed = 0.75
                let soundPanel = ControlPanel(finish: .spaceBlack)
                soundPanel.update(sound)
                soundPanel.updateAgentStatus(enabled: false, subtitle: "", canToggle: true)
                soundPanel.showGlow(options.glow)
                draw(MenuPicture(panel: soundPanel, isDark: appearance == .darkAqua, state: sound),
                     appearance: appearance, options: options, background: nil, to: "\(folder)/menu-sound-\(suffix).png")
                var limited = on
                limited.powerDecision = .init(brightnessCeiling: 0.4, reason: .batteryCap)
                let powerPanel = ControlPanel(finish: .spaceBlack)
                powerPanel.update(limited)
                powerPanel.updatePowerHint(StudioL10n.t("电池供电限亮", "Battery cap"))
                draw(MenuPicture(panel: powerPanel, isDark: appearance == .darkAqua, state: limited),
                     appearance: appearance, options: options, background: nil, to: "\(folder)/menu-power-\(suffix).png")
                var combined = aiBrightness
                combined.powerDecision = .init(brightnessCeiling: 0, suppressLighting: true, reason: .lowBattery)
                combined.followsBattery = true
                let combinedPanel = ControlPanel(finish: .spaceBlack)
                combinedPanel.update(combined)
                combinedPanel.updateAgentStatus(enabled: true, subtitle: StudioL10n.t("低电量熄灯", "Low battery"), canToggle: true)
                combinedPanel.updatePowerHint(StudioL10n.t("低电量熄灯", "Low battery"), suppressed: true)
                draw(MenuPicture(panel: combinedPanel, isDark: appearance == .darkAqua, state: combined),
                     appearance: appearance, options: options, background: nil, to: "\(folder)/menu-power-ai-\(suffix).png")
            }
        }
        for glow in options.glows {
            for (name, finish) in [("black", MacFinish.spaceBlack), ("silver", .silver)] {
                let preview = LogoPreview(finish: finish)
                preview.frame = NSRect(origin: .zero, size: LogoPreview.renderedLidSize)
                preview.show(glow: glow)
                draw(preview, options: options, background: nil,
                     to: "\(folder)/live-\(name)-\(Int((glow * 100).rounded())).png")
            }
        }
        if options.light {
            for (name, withGlow) in [("live-light", true), ("live-light-shape", false)] {
                let preview = LogoPreview(finish: .spaceBlack)
                preview.frame = NSRect(origin: .zero, size: LogoPreview.renderedLidSize)
                preview.showLightAlone(withGlow: withGlow)
                draw(preview, options: options, background: nil, to: "\(folder)/\(name).png")
            }
        }
        if options.icon, let symbol = NSImage(systemSymbolName: on.symbolName, accessibilityDescription: nil) {
            // The status item's button draws its template image at its own size, in the menu bar's text colour.
            let icon = NSImageView(image: symbol)
            icon.contentTintColor = .black
            icon.frame = NSRect(origin: .zero, size: symbol.size)
            let container = FlippedView(frame: icon.frame)
            container.addSubview(icon)
            draw(container, options: options, background: nil, to: "\(folder)/icon-on.png")
        }
    }

    private static func write(_ state: PanelState, finish: MacFinish = .spaceBlack, appearance: NSAppearance.Name,
                              options: Options, to path: String) {
        let panel = ControlPanel(finish: finish)
        panel.update(state)
        panel.showGlow(state.isOn ? options.glow : 0)
        let background = appearance == .darkAqua ? NSColor(white: 0.2, alpha: 1) : NSColor(white: 0.9, alpha: 1)
        draw(panel, appearance: appearance, options: options, background: options.transparent ? nil : background,
             to: path)
    }

    /// Draws `view` into a PNG at the options' scale, on `background`, or on clear without one.
    private static func draw(_ view: NSView, appearance: NSAppearance.Name = .darkAqua, options: Options,
                             background: NSColor?, to path: String) {
        let window = RenderWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        if options.scaleIsSet { window.scale = CGFloat(options.scale) }
        window.appearance = NSAppearance(named: appearance)
        window.backgroundColor = background ?? .clear
        window.isOpaque = background != nil
        window.contentView = view
        window.setContentSize(view.frame.size)
        window.displayIfNeeded()
        if view is ControlPanel || view is MenuPicture {
            reportTruncatedLabels(in: view, path: path)
            if !options.glows.isEmpty { reportLid(in: view, path: path) }
        }

        guard let layer = view.layer ?? window.contentView?.layer else { return }
        let scale = options.scale
        if options.scaleIsSet { drawAsScreen(layer, scale: CGFloat(scale)) }
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                                         pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return }
        let cg = context.cgContext
        if let background {
            cg.setFillColor(background.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
        } else {
            cg.clear(CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
        }
        // The view's layers are top-down, the bitmap's context bottom-up.
        cg.translateBy(x: 0, y: CGFloat(rep.pixelsHigh))
        cg.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        layer.render(in: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// `render(in:)` draws an image set as a layer's contents (the live view's logo) as it would for the screen, and
    /// shadows in the bitmap's pixels whatever its scale. A screen at `scale` draws images at that scale and shadows
    /// in points, so this sets each layer up to match.
    private static func drawAsScreen(_ layer: CALayer, scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        func prepare(_ layer: CALayer) {
            layer.contentsScale = scale
            if let image = layer.contents as? NSImage {
                // Made into a bitmap at this scale; left as it is, it would be one made for the screen.
                layer.contents = image.layerContents(forContentsScale: scale)
            }
            layer.shadowRadius *= scale
            layer.shadowOffset = CGSize(width: layer.shadowOffset.width * scale, height: layer.shadowOffset.height * scale)
            layer.sublayers?.forEach(prepare)
        }
        prepare(layer)
        CATransaction.commit()
    }

    /// Prints the live view's lid frame in the picture (the panel, or the whole menu), in points, and the
    /// picture's size.
    private static func reportLid(in picture: NSView, path: String) {
        func previews(in view: NSView) -> [LogoPreview] {
            view.subviews.flatMap { ($0 as? LogoPreview).map { [$0] } ?? previews(in: $0) }
        }
        guard let preview = previews(in: picture).first, !preview.isHiddenOrHasHiddenAncestor else { return }
        let lid = picture.convert(preview.renderedLidFrame, from: preview)
        print("\(path): lid at x \(lid.minX), y \(lid.minY), \(lid.width) × \(lid.height) in a panel "
              + "\(picture.bounds.width) × \(picture.bounds.height) pt")
    }

    /// The menu as it opens below the menu bar icon: the panel, then the menu's own items laid out as `NSMenu`
    /// lays them out (5 points above and below, items 22 high or 34 with a second line, the text 24 in and a
    /// check at 9, separators 11 high with their line 10 in), in the menu's rounded shape, on clear. Drawn here
    /// because an `NSMenu` can't be drawn offscreen.
    private final class MenuPicture: NSView {
        override var isFlipped: Bool { true }
        private static let padding: CGFloat = 5
        private static let cornerRadius: CGFloat = 12
        private let isDark: Bool

        init(panel: ControlPanel, isDark: Bool, state: PanelState) {
            self.isDark = isDark
            super.init(frame: NSRect(x: 0, y: 0, width: panel.bounds.width, height: panel.bounds.height))
            wantsLayer = true
            panel.setFrameOrigin(NSPoint(x: 0, y: Self.padding))
            addSubview(panel)
            var y = panel.frame.maxY
            y = addSeparator(at: y)
            let soundMode = state.effect == .sound
            y = addItem(StudioL10n.language.animationSpeedTitle(state.animationSpeed, controlledByAI: state.agentModeActive, soundMode: soundMode),
                        subtitle: StudioL10n.language.animationSpeedSubtitle(controlledByAI: state.agentModeActive, soundMode: soundMode),
                        submenu: true, enabled: state.canChangeAnimationSpeed, at: y)
            y = addItem(StudioL10n.t("临时暂停灯光", "Pause lighting"), submenu: true, at: y)
            y = addItem(StudioL10n.t("AI 联动设置", "AI settings"), submenu: true, at: y)
            y = addItem(StudioL10n.t("声音联动设置", "Sound settings"), at: y)
            y = addItem(StudioL10n.t("更多设置", "More settings"), submenu: true, at: y)
            y = addSeparator(at: y)
            y = addItem(StudioL10n.t("退出 GlowLogoStudio", "Quit GlowLogoStudio"), at: y)
            setFrameSize(NSSize(width: panel.bounds.width, height: y + Self.padding))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        private func addSeparator(at y: CGFloat) -> CGFloat {
            let line = NSBox(frame: NSRect(x: 10, y: y + 5, width: bounds.width - 20, height: 1))
            line.boxType = .separator
            addSubview(line)
            return y + 11
        }

        private func addItem(_ title: String, subtitle: String? = nil, checked: Bool = false, submenu: Bool = false, enabled: Bool = true, at y: CGFloat) -> CGFloat {
            let height: CGFloat = subtitle == nil ? 22 : 34
            let label = NSTextField(labelWithString: title)
            label.font = .menuFont(ofSize: 13)
            label.textColor = enabled ? .labelColor : .disabledControlTextColor
            label.sizeToFit()
            if let subtitle {
                let second = NSTextField(labelWithString: subtitle)
                second.font = .menuFont(ofSize: 11)
                second.textColor = enabled ? .secondaryLabelColor : .disabledControlTextColor
                second.sizeToFit()
                let both = label.frame.height + second.frame.height - 1
                label.setFrameOrigin(NSPoint(x: 24, y: y + (height - both) / 2))
                second.setFrameOrigin(NSPoint(x: 24, y: label.frame.maxY - 1))
                addSubview(second)
            } else {
                label.setFrameOrigin(NSPoint(x: 24, y: y + (height - label.frame.height) / 2))
            }
            addSubview(label)
            if checked, let symbol = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .bold)) {
                let check = NSImageView(image: symbol)
                check.contentTintColor = .labelColor
                check.sizeToFit()
                check.setFrameOrigin(NSPoint(x: 9 + (11 - check.frame.width) / 2, y: y + (height - check.frame.height) / 2))
                addSubview(check)
            }
            if submenu, let symbol = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold)) {
                let arrow = NSImageView(image: symbol)
                arrow.contentTintColor = .secondaryLabelColor
                arrow.sizeToFit()
                arrow.setFrameOrigin(NSPoint(x: bounds.width - 17, y: y + (height - arrow.frame.height) / 2))
                addSubview(arrow)
            }
            return y + height
        }

        override func draw(_ dirtyRect: NSRect) {
            let fill = isDark ? NSColor(srgbRed: 40 / 255, green: 40 / 255, blue: 43 / 255, alpha: 1)
                : NSColor(srgbRed: 242 / 255, green: 242 / 255, blue: 245 / 255, alpha: 1)
            let edge = isDark ? NSColor(white: 1, alpha: 0.16) : NSColor(white: 0, alpha: 0.14)
            fill.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius).fill()
            let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25),
                                     xRadius: Self.cornerRadius - 0.25, yRadius: Self.cornerRadius - 0.25)
            inner.lineWidth = 0.5
            edge.setStroke()
            inner.stroke()
        }
    }

    /// Says which visible one-line labels are narrower than their text, so a narrower panel can be checked.
    private static func reportTruncatedLabels(in view: NSView, path: String) {
        for subview in view.subviews where !subview.isHiddenOrHasHiddenAncestor {
            // Both widths are without the label's own padding (its alignment rect).
            if let label = subview as? NSTextField, label.cell?.wraps == false {
                let width = label.alignmentRect(forFrame: label.frame).width
                if width < label.intrinsicContentSize.width - 0.5 {
                    print("\(path): \"\(label.stringValue)\" is truncated (\(width) of \(label.intrinsicContentSize.width) pt)")
                }
            } else if let label = subview as? NSTextField {
                // A wrapping label cut to fewer lines than it needs drops its last words silently.
                let rect = label.alignmentRect(forFrame: label.frame)
                let needed = label.attributedStringValue.boundingRect(
                    with: NSSize(width: rect.width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]
                ).height.rounded(.up)
                if rect.height < needed - 0.5 {
                    print("\(path): \"\(label.stringValue)\" is cut (\(rect.height) of \(needed) pt high)")
                }
            }
            reportTruncatedLabels(in: subview, path: path)
        }
    }
}

private extension LogoPreview {
    /// The live view's size without the panel around it: just the lid.
    static var renderedLidSize: NSSize { lidSize }

    /// Where the lid is drawn in the view (centred at the top, as `layout()` places it).
    var renderedLidFrame: NSRect {
        NSRect(x: (bounds.width - displayLidSize.width) / 2, y: 0, width: displayLidSize.width, height: displayLidSize.height)
    }

    /// Leaves only the logo's light, fully lit, with or without its glow: no lid and no unlit mark.
    func showLightAlone(withGlow: Bool) {
        onlyLight = true
        withShadow = withGlow
        shownGlow = 1
        needsDisplay = true
    }
}
#endif
