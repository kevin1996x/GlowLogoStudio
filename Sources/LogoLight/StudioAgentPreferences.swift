import AppKit
import LogoLightCore

@MainActor
enum StudioAgentPreferences {
    static let settingsKey = "StudioAgentSettingsV1"
    static let enabledKey = "StudioAgentEnabled"
    private static var active: StudioAgentSettingsDialog?
    static func load() -> StudioAgentSettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let value = try? JSONDecoder().decode(StudioAgentSettings.self, from: data)
        else { return StudioAgentSettings() }
        return value
    }
    static func save(_ settings: StudioAgentSettings) {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: settingsKey) }
    }

    /// Use a modeless native window so AppKit's main run loop and hardware animation
    /// keep running while the user experiments with unsaved settings.
    static func show(_ initial: StudioAgentSettings,
                     base: @escaping @MainActor () -> Double = { 1 },
                     onPreview: @escaping @MainActor (StudioAgentAppearance) -> Bool = { _ in false },
                     onStop: @escaping @MainActor () -> Void = {},
                     onFinish: @escaping @MainActor (StudioAgentSettings?) -> Void = { _ in }) {
        if let active { active.bringForward(); return }
        let dialog = StudioAgentSettingsDialog(initial: initial, base: base, onPreview: onPreview, onStop: onStop,
            onFinish: { settings in
                active = nil
                onFinish(settings)
            })
        active = dialog
        if !dialog.present() { active = nil }
    }
    static func close() { active?.finish(nil) }
    #if DEBUG
    static func renderPreview(to folder: String) {
        let dialog = StudioAgentSettingsDialog(initial: StudioAgentSettings(), base: { 0.75 },
                                               onPreview: { _ in false }, onStop: {}, onFinish: { _ in })
        dialog.renderPreview(to: URL(fileURLWithPath: folder).appendingPathComponent("ai-settings.png"))
    }
    static func smokeTest() {
        var played: StudioAgentAppearance?
        var stops = 0
        var delivered: StudioAgentSettings?
        let dialog = StudioAgentSettingsDialog(initial: StudioAgentSettings(), base: { 0.75 },
            onPreview: { played = $0; return true }, onStop: { stops += 1 },
            onFinish: { delivered = $0 })
        dialog.smokeTest()
        precondition(played?.followsBattery == true && played?.light == .breathe, "Preview must use unsaved row options")
        precondition(stops == 2, "Automatic timeout and Save must each stop preview")
        precondition(delivered?.appearance(.working).followsBattery == true, "Save must read current choice")
        var cancelled = false
        let cancel = StudioAgentSettingsDialog(initial: StudioAgentSettings(), base: { 1 },
            onPreview: { _ in false }, onStop: {}, onFinish: { cancelled = $0 == nil })
        cancel.smokeCancel()
        precondition(cancelled, "Cancel must not save")
        print("AI settings UI smoke: preview callback, timeout, Save, Cancel OK")
    }
    #endif
}

@MainActor
private final class StudioAgentSettingsDialog: NSObject, NSWindowDelegate {
    private struct Row {
        let state: StudioAgentState
        let light: NSPopUpButton
        let brightness: NSPopUpButton
        let speed: NSPopUpButton
        let preview: NSButton
    }
    private static let brightnessSteps = Array(stride(from: 0, through: 100, by: 5))
    private static let speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
    private static let durations = [3, 5, 10, 15, 20, 30, 45, 60]
    private let alert = NSAlert()
    private let seconds = NSPopUpButton()
    private let previewImage = NSImageView()
    private let previewText = NSTextField(wrappingLabelWithString: "")
    private let stopButton = NSButton(title: StudioL10n.t("停止", "Stop"), target: nil, action: nil)
    private let base: @MainActor () -> Double
    private let onPreview: @MainActor (StudioAgentAppearance) -> Bool
    private let onStop: @MainActor () -> Void
    private let onFinish: @MainActor (StudioAgentSettings?) -> Void
    private var rows: [Row] = []
    private var timer: Timer?
    private var previewStart: TimeInterval = 0
    private var previewCharge: Double?
    private var previewAppearance: StudioAgentAppearance?
    private var closed = false

    init(initial: StudioAgentSettings, base: @escaping @MainActor () -> Double,
         onPreview: @escaping @MainActor (StudioAgentAppearance) -> Bool,
         onStop: @escaping @MainActor () -> Void, onFinish: @escaping @MainActor (StudioAgentSettings?) -> Void) {
        self.base = base; self.onPreview = onPreview; self.onStop = onStop; self.onFinish = onFinish
        super.init()
        build(initial)
    }

    private func build(_ initial: StudioAgentSettings) {
        alert.messageText = StudioL10n.t("AI 联动设置", "AI agent settings")
        alert.informativeText = StudioL10n.t("亮度百分比基于主亮度；跟随电量会把亮度限制在当前电量。自定义亮度后启用 AI 联动时，主亮度暂时锁定；切换其他灯光模式后可调整。点击任意一行预览，未保存的设置不会生效。", "Percentages scale main brightness; Battery caps it at the current charge. Customized brightness locks the main controls while AI mode is active. Switch to another mode to adjust. Preview any row before saving.")
        let grid = NSGridView(views: [])
        grid.columnSpacing = 10
        grid.rowSpacing = 9
        grid.xPlacement = .leading
        grid.yPlacement = .center
        func label(_ zh: String, _ en: String) -> NSTextField { NSTextField(labelWithString: StudioL10n.t(zh, en)) }
        grid.addRow(with: [label("状态","State"), label("灯效","Effect"), label("亮度","Brightness"), label("速度 ×","Speed ×"), label("预览","Preview")])
        for state in StudioAgentState.allCases {
            let appearance = initial.appearance(state)
            let light = NSPopUpButton()
            light.addItems(withTitles: StudioAgentLight.allCases.map { $0.title(StudioL10n.language) })
            light.selectItem(at: StudioAgentLight.allCases.firstIndex(of: appearance.light) ?? 0)
            light.setAccessibilityLabel(StudioL10n.agent(state) + " · " + StudioL10n.t("灯效","Effect"))
            let brightness = NSPopUpButton()
            brightness.addItems(withTitles: [StudioL10n.t("跟随电量","Battery level")] + Self.brightnessSteps.map { "\($0)%" })
            let index = Self.brightnessSteps.indices.min { abs(Double(Self.brightnessSteps[$0]) / 100 - appearance.brightness) < abs(Double(Self.brightnessSteps[$1]) / 100 - appearance.brightness) } ?? 20
            brightness.selectItem(at: appearance.followsBattery ? 0 : index + 1)
            brightness.setAccessibilityLabel(StudioL10n.agent(state) + " · " + StudioL10n.t("亮度","Brightness"))
            brightness.widthAnchor.constraint(greaterThanOrEqualToConstant: 104).isActive = true
            let speed = NSPopUpButton()
            speed.addItems(withTitles: Self.speeds.map { String($0) })
            let speedIndex = Self.speeds.indices.min { abs(Self.speeds[$0] - appearance.speed) < abs(Self.speeds[$1] - appearance.speed) } ?? 2
            speed.selectItem(at: speedIndex)
            speed.setAccessibilityLabel(StudioL10n.agent(state) + " · " + StudioL10n.t("速度","Speed"))
            let button = NSButton(title: StudioL10n.t("预览","Preview"), target: self, action: #selector(previewRow(_:)))
            button.tag = rows.count
            button.setAccessibilityLabel(StudioL10n.t("预览","Preview") + " " + StudioL10n.agent(state))
            grid.addRow(with: [NSTextField(labelWithString: StudioL10n.agent(state)), light, brightness, speed, button])
            rows.append(Row(state: state, light: light, brightness: brightness, speed: speed, preview: button))
        }
        seconds.addItems(withTitles: Self.durations.map { String($0) })
        let durationIndex = Self.durations.indices.min { abs(Double(Self.durations[$0]) - initial.completionDuration) < abs(Double(Self.durations[$1]) - initial.completionDuration) } ?? 2
        seconds.selectItem(at: durationIndex)
        grid.addRow(with: [label("完成提示（秒）","Completion (s)"), seconds, NSGridCell.emptyContentView, NSGridCell.emptyContentView, NSGridCell.emptyContentView])

        let tile = NSView()
        tile.wantsLayer = true
        tile.layer?.backgroundColor = NSColor(white: 0.1, alpha: 1).cgColor
        tile.layer?.cornerRadius = 10
        tile.widthAnchor.constraint(equalToConstant: 66).isActive = true
        tile.heightAnchor.constraint(equalToConstant: 48).isActive = true
        previewImage.image = NSImage(systemSymbolName: LogoPreview.indicatorSymbol, accessibilityDescription: StudioL10n.t("灯效预览", "Lighting preview"))
            ?? NSImage(systemSymbolName: "lightbulb.fill", accessibilityDescription: StudioL10n.t("灯效预览", "Lighting preview"))
        previewImage.symbolConfiguration = .init(pointSize: 28, weight: .medium)
        previewImage.contentTintColor = .white
        previewImage.alphaValue = 0.14
        tile.addSubview(previewImage)
        previewImage.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([previewImage.centerXAnchor.constraint(equalTo: tile.centerXAnchor), previewImage.centerYAnchor.constraint(equalTo: tile.centerYAnchor)])
        previewText.stringValue = StudioL10n.t("点击「预览」查看灯效；关灯时仅屏幕预览。", "Preview a row; if the logo is off, only the screen previews.")
        previewText.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        previewText.textColor = .secondaryLabelColor
        previewText.preferredMaxLayoutWidth = 310
        stopButton.target = self
        stopButton.action = #selector(stopTapped)
        stopButton.isEnabled = false
        let bar = NSStackView(views: [tile, previewText, stopButton])
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.spacing = 10
        let content = NSStackView(views: [grid, bar])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 14
        let size = content.fittingSize
        content.frame = NSRect(x: 0, y: 0, width: max(530, size.width), height: size.height)
        alert.accessoryView = content
        let save = alert.addButton(withTitle: StudioL10n.t("保存", "Save"))
        save.target = self; save.action = #selector(saveTapped)
        let cancel = alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
        cancel.target = self; cancel.action = #selector(cancelTapped)
        cancel.keyEquivalent = "\u{1b}"
        let reset = alert.addButton(withTitle: StudioL10n.t("恢复默认", "Reset defaults"))
        reset.target = self; reset.action = #selector(resetTapped)
    }

    func present() -> Bool {
        #if DEBUG
        if StudioSettingsPreview.capture(alert, name: "ai-settings") { return false }
        #endif
        alert.layout()
        let window = alert.window
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        bringForward()
        return true
    }
    func bringForward() {
        NSApp.activate()
        alert.window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) { finish(nil) }

    private func selected(_ row: Row) -> StudioAgentAppearance {
        let brightnessIndex = row.brightness.indexOfSelectedItem
        let battery = brightnessIndex <= 0
        let brightness = battery ? 1 : Double(Self.brightnessSteps[brightnessIndex - 1]) / 100
        return StudioAgentAppearance(light: StudioAgentLight.allCases[max(0, row.light.indexOfSelectedItem)],
                 brightness: brightness, speed: Self.speeds[max(0, row.speed.indexOfSelectedItem)], followsBattery: battery)
    }
    @objc private func previewRow(_ sender: NSButton) {
        guard rows.indices.contains(sender.tag) else { return }
        stopPreview()
        let row = rows[sender.tag]
        let appearance = selected(row)
        previewAppearance = appearance
        previewCharge = Battery.charge()
        previewStart = ProcessInfo.processInfo.systemUptime
        let physical = onPreview(appearance)
        let batteryInfo = appearance.followsBattery ? previewCharge.map { " · \(Int(($0 * 100).rounded()))%" } ?? "" : ""
        let name = StudioL10n.agent(row.state)
        previewText.stringValue = (physical ? StudioL10n.t("灯光与屏幕预览：", "Logo and screen: ") : StudioL10n.t("仅屏幕预览：", "Screen only: ")) + name + batteryInfo
        stopButton.isEnabled = true
        tick()
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func tick() {
        guard let appearance = previewAppearance else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - previewStart
        if elapsed >= appearance.previewDuration { stopPreview(); return }
        previewImage.alphaValue = 0.04 + 0.96 * appearance.previewGlow(elapsed: elapsed, base: base(), batteryCharge: previewCharge)
    }
    @objc private func stopTapped() { stopPreview() }
    private func stopPreview() {
        timer?.invalidate()
        timer = nil
        if previewAppearance != nil { onStop() }
        previewAppearance = nil
        previewImage.alphaValue = 0.14
        previewText.stringValue = StudioL10n.t("点击「预览」查看灯效；关灯时仅屏幕预览。", "Preview a row; if the logo is off, only the screen previews.")
        stopButton.isEnabled = false
    }
    @objc private func saveTapped() {
        var settings = StudioAgentSettings(completionSeconds: Double(Self.durations[max(0, seconds.indexOfSelectedItem)]))
        for row in rows { settings.setAppearance(selected(row), for: row.state) }
        finish(settings)
    }
    @objc private func cancelTapped() { finish(nil) }
    @objc private func resetTapped() { finish(StudioAgentSettings()) }
    func finish(_ settings: StudioAgentSettings?) {
        guard !closed else { return }
        closed = true
        stopPreview()
        alert.window.delegate = nil
        alert.window.orderOut(nil)
        onFinish(settings)
    }
    #if DEBUG
    private func activate(_ button: NSButton) {
        precondition(button.target === self && button.action != nil)
        precondition(NSApp.sendAction(button.action!, to: button.target, from: button))
    }
    func smokeTest() {
        alert.layout()
        precondition(LogoPreview.indicatorSymbol == "apple.logo" && previewImage.image != nil)
        let row = rows.first { $0.state == .working }!
        precondition(row.brightness.numberOfItems == 22)
        row.brightness.selectItem(at: 0)
        activate(row.preview)
        precondition(timer != nil && previewAppearance?.followsBattery == true)
        previewStart -= 20
        tick()
        precondition(timer == nil && previewAppearance == nil)
        activate(row.preview)
        activate(alert.buttons[0])
        precondition(timer == nil && previewAppearance == nil && closed)
    }
    func renderPreview(to url: URL) {
        alert.layout()
        alert.window.appearance = NSAppearance(named: .darkAqua)
        previewImage.alphaValue = 1
        guard let content = alert.window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        guard let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return }
        content.cacheDisplay(in: content.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
    func smokeCancel() {
        alert.layout()
        activate(rows[0].preview)
        activate(alert.buttons[1])
        precondition(closed && timer == nil)
    }
    #endif
}
