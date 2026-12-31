import AppKit
import CoreGraphics
import LogoLightCore

/// Observes only battery, wall-clock time, and the session's lock/active flag. No recording or network access.
@MainActor
final class StudioPowerMonitor {
    private static let preferenceKey = "LogoStudioPowerSettings"
    private let onDecision: @MainActor (StudioPowerDecision) -> Void
    private var settings: StudioPowerSettings
    private(set) var decision: StudioPowerDecision = .normal
    private var timer: Timer?
    private var pauseTimer: Timer?
    private var timedPause = StudioTimedPause()

    var pauseRemainingMinutes: Int? { timedPause.remainingMinutes(at: Date()) }

    func pause(minutes: Int) {
        guard timedPause.start(minutes: minutes, now: Date()) else { return }
        pauseTimer?.invalidate()
        let timer = Timer(timeInterval: Double(minutes) * 60, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        pauseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        refresh()
    }

    func resume() {
        timedPause.cancel()
        pauseTimer?.invalidate()
        pauseTimer = nil
        refresh()
    }
    private var lockObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var screenLocked = false
    private var sessionInactive = false
    private var batteryObserver: BatteryObserver?
    private var showingSettings = false

    init(onDecision: @escaping @MainActor (StudioPowerDecision) -> Void) {
        self.onDecision = onDecision
        if let data = UserDefaults.standard.data(forKey: Self.preferenceKey),
           let stored = try? JSONDecoder().decode(StudioPowerSettings.self, from: data) {
            settings = stored.normalized
        } else {
            settings = StudioPowerSettings()
        }
    }

    func start() {
        guard timer == nil else { return }
        updateSessionFlags()
        let distributed = DistributedNotificationCenter.default()
        lockObservers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"),
                                                     object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screenLocked = true
                self?.refresh()
            }
        })
        lockObservers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"),
                                                     object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screenLocked = false
                self?.sessionInactive = false
                self?.refresh()
            }
        })
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification,
                                                        object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sessionInactive = true
                self?.refresh()
            }
        })
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification,
                                                        object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sessionInactive = false
                self?.updateSessionFlags()
                self?.refresh()
            }
        })
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateSessionFlags()
                    self?.refresh()
                }
            })
        }
        batteryObserver = BatteryObserver { [weak self] in self?.refresh() }
        // Also handles time-zone changes, app nap and missed power notifications, without keeping the Mac awake.
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateSessionFlags()
                self?.refresh()
            }
        }
        timer.tolerance = 3
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pauseTimer?.invalidate()
        pauseTimer = nil
        timedPause.cancel()
        batteryObserver = nil
        let distributed = DistributedNotificationCenter.default()
        for token in lockObservers { distributed.removeObserver(token) }
        lockObservers.removeAll()
        for token in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        workspaceObservers.removeAll()
    }

    /// Session copy is a public API; the lock flag may be absent on some releases. In that case retain
    /// the notification-derived state instead. Do not read identifiers, user names or other session data.
    private func updateSessionFlags() {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return }
        if let locked = session["CGSSessionScreenIsLocked"] as? Bool { screenLocked = locked }
        if let active = session["kCGSSessionOnConsoleKey"] as? Bool { sessionInactive = !active }
    }

    /// Resolve before the controller restores an effect; no observer callback during initialization.
    func initialDecision() -> StudioPowerDecision {
        updateSessionFlags()
        refresh(notify: false)
        return decision
    }

    func refresh(notify: Bool = true) {
        let now = Date()
        let paused = timedPause.refresh(at: now)
        if !paused { pauseTimer?.invalidate(); pauseTimer = nil }
        let time = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: now)
        let next = StudioPowerPolicy.evaluate(
            settings: settings,
            minuteOfDay: (time.hour ?? 0) * 60 + (time.minute ?? 0),
            batteryCharge: Battery.charge(),
            isPluggedIn: Battery.powerState()?.isPluggedIn,
            screenLocked: screenLocked || sessionInactive,
            temporarilyPaused: paused
        )
        if next != decision {
            decision = next
            if notify { onDecision(next) }
        }
    }

    static func reasonTitle(_ reason: StudioPowerReason) -> String {
        switch reason {
        case .normal: StudioL10n.t("正常", "Normal")
        case .quietHours: StudioL10n.t("夜间限亮", "Quiet hours")
        case .lowBattery: StudioL10n.t("低电量熄灯", "Low battery")
        case .locked: StudioL10n.t("锁屏暂停", "Locked")
        case .batteryCap: StudioL10n.t("电池供电限亮", "Battery cap")
        case .timedPause: StudioL10n.t("临时暂停", "Timed pause")
        }
    }

    /// Native preference dialog. Changes are saved only when the explicit Save button is chosen.
    func showSettings() {
        guard !showingSettings else { return }
        showingSettings = true
        defer { showingSettings = false }
        refresh()
        let night = NSButton(checkboxWithTitle: StudioL10n.t("夜间自动降低亮度", "Dim automatically at night"), target: nil, action: nil)
        night.state = settings.nightEnabled ? .on : .off
        let start = timePopup(settings.nightStartMinute)
        let end = timePopup(settings.nightEndMinute)
        let brightness = percentPopup(values: [5, 10, 15, 20, 25, 30, 40, 50, 60, 75, 100], selected: settings.nightBrightnessCeiling)
        let batteryCap = NSButton(checkboxWithTitle: StudioL10n.t("电池供电时限制亮度", "Limit brightness on battery"), target: nil, action: nil)
        batteryCap.state = settings.batteryCapEnabled ? .on : .off
        let cap = percentPopup(values: [5, 10, 15, 20, 25, 30, 40, 50, 60, 75, 100], selected: settings.batteryBrightnessCeiling)
        let low = NSButton(checkboxWithTitle: StudioL10n.t("仅在电池供电且低电量时熄灯", "Darken when unplugged and battery is low"), target: nil, action: nil)
        low.state = settings.lowBatteryEnabled ? .on : .off
        let threshold = percentPopup(values: [5, 10, 15, 20, 25, 30, 40, 50], selected: settings.lowBatteryThreshold)
        let lock = NSButton(checkboxWithTitle: StudioL10n.t("锁屏时熄灯并暂停动画", "Darken and pause effects when locked"), target: nil, action: nil)
        lock.state = settings.pauseWhenLocked ? .on : .off

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.addArrangedSubview(night)
        stack.addArrangedSubview(row(StudioL10n.t("开始时间", "Start time"), start))
        stack.addArrangedSubview(row(StudioL10n.t("结束时间", "End time"), end))
        stack.addArrangedSubview(row(StudioL10n.t("亮度上限", "Brightness cap"), brightness))
        stack.addArrangedSubview(batteryCap)
        stack.addArrangedSubview(row(StudioL10n.t("电池亮度上限", "Battery cap"), cap))
        stack.addArrangedSubview(low)
        stack.addArrangedSubview(row(StudioL10n.t("电量阈值", "Battery threshold"), threshold))
        stack.addArrangedSubview(lock)
        let status = NSTextField(wrappingLabelWithString: StudioL10n.t("当前状态：", "Current status: ") + Self.reasonTitle(decision.reason))
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        stack.addArrangedSubview(status)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: max(330, stack.fittingSize.width), height: stack.fittingSize.height + 8))
        content.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -4)
        ])

        let alert = NSAlert()
        alert.messageText = StudioL10n.t("智能省电", "Smart power saving")
        alert.informativeText = StudioL10n.t(
            "这些设置只限制实际发光，不改变原来的灯效、亮度或开关设置。夜间开始与结束时间相同时不会限亮。休眠时系统本身会暂停灯效。",
            "These options limit emitted light without changing the chosen effect, brightness or switch. Equal quiet-hour start/end times disable quiet hours. Sleep already pauses effects."
        )
        alert.accessoryView = content
        alert.addButton(withTitle: StudioL10n.t("保存", "Save"))
        alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
        #if DEBUG
        if StudioSettingsPreview.capture(alert, name: "power-settings") { return }
        #endif
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        var next = settings
        next.nightEnabled = night.state == .on
        next.nightStartMinute = start.selectedTag()
        next.nightEndMinute = end.selectedTag()
        next.nightBrightnessCeiling = Double(brightness.selectedTag()) / 100
        next.batteryCapEnabled = batteryCap.state == .on
        next.batteryBrightnessCeiling = Double(cap.selectedTag()) / 100
        next.lowBatteryEnabled = low.state == .on
        next.lowBatteryThreshold = Double(threshold.selectedTag()) / 100
        next.pauseWhenLocked = lock.state == .on
        settings = next.normalized
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.preferenceKey)
        }
        refresh()
    }

    private func row(_ title: String, _ control: NSPopUpButton) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 110).isActive = true
        control.setAccessibilityLabel(title)
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    private func timePopup(_ selected: Int) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        let times = Set(stride(from: 0, to: 1440, by: 30)).union([selected]).sorted()
        for minute in times {
            popup.addItem(withTitle: String(format: "%02d:%02d", minute / 60, minute % 60))
            popup.lastItem?.tag = minute
        }
        popup.selectItem(withTag: selected)
        return popup
    }

    private func percentPopup(values: [Int], selected: Double) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        let percent = Int((selected * 100).rounded())
        for value in Set(values).union([percent]).sorted() {
            popup.addItem(withTitle: "\(value)%")
            popup.lastItem?.tag = value
        }
        popup.selectItem(withTag: percent)
        return popup
    }
}
