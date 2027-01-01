import AppKit
import LogoLightCore
import os
import WidgetKit

/// The menu bar icon and its menu, which starts with the control panel.
///
/// Click to open the menu; Option-click to toggle the logo straight away.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let controller: LogoController
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()

    private let panel = ControlPanel(finish: MacFinish.current() ?? .spaceBlack)
    private let panelItem = NSMenuItem()
    private let passwordlessItem = NSMenuItem()
    private let lidClosedItem = NSMenuItem()
    private var lidObserver: LidObserver?
    private let sleepBlocker = LidSleepBlocker()
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "LogoLight", category: "lid")
    private let launchAtLoginItem = NSMenuItem()
    private let hideIconItem = NSMenuItem()
    private let autoUpdatesItem = NSMenuItem()
    private let agentsItem = NSMenuItem()
    private let powerItem = NSMenuItem()
    private lazy var updater = StudioUpdateController { [weak self] action in self?.whenMenuClosed(action) }
    private let animationSpeedItem = NSMenuItem()
    private var manualSpeedItems: [Double: NSMenuItem] = [:]
    private static let manualSpeedKey = "LogoStudioManualAnimationSpeed"
    private var manualSpeed = StudioManualSpeed.resolve(UserDefaults.standard.object(forKey: StatusItemController.manualSpeedKey) as? Double)
    private let pauseItem = NSMenuItem()
    private let resumeItem = NSMenuItem()
    private var morseDialog: StudioMorseDialog?
    private var agentTimer: Timer?
    private var agentReadInFlight = false
    private var agentReadGeneration = UUID()
    private var agentDiagnosticPending = false
    private var agentState: StudioAgentState?
    private var preAgentEffect: LogoEffect?
    private var preAgentCharging = false
    private var agentSettings = StudioAgentPreferences.load()
    private var agentPreviewAppearance: StudioAgentAppearance?
    private var studioPowerDecision = StudioPowerDecision.normal
    private lazy var powerMonitor = StudioPowerMonitor { [weak self] decision in
        guard let self else { return }
        self.studioPowerDecision = decision
        self.applyStudioLighting()
        self.refresh()
    }

    private var status = LogoStatus.unsupported
    /// Waiting for a password or `sudo` (the fallback path), or for the menu to close before a
    /// password dialog.
    private var isBusy = false
    /// The setting the switch asked for, while it's being applied. The panel and the icon show it
    /// straight away, rather than the setting, which only changes after the fade.
    private var requestedSetting: LogoIllumination?
    /// A flip made while a direct switch is being applied: the latest one, applied next.
    private var queuedSetting: LogoIllumination?
    private var switchTask: Task<Void, Never>?
    private var isMenuOpen = false
    /// What's waiting for the menu to close (see `whenMenuClosed(_:)`).
    private var afterMenuCloses: [@MainActor () -> Void] = []
    /// Picks up changes made elsewhere, e.g. from Terminal: every 10 s, or every second while the
    /// menu is open.
    private var refreshTimer: Timer?
    /// Redraws the live view at the display's frame rate while the menu is open.
    private var glowLink: CADisplayLink?
    /// Launch at Login and the sudoers rule, read when the menu opens and after they're changed,
    /// rather than on every refresh.
    private var isLaunchAtLoginEnabled = false
    private var launchAtLoginApprovalPending = false
    private var isPasswordlessEnabled = false
    /// The menu bar icon's symbol and description, so it's only replaced when they change.
    private var iconSymbol: (name: String, description: String)?
    private var observers: [NSObjectProtocol] = []
    /// Reads whether the built-in display is awake, for screen changes.
    private let displayReader = LogoStatusReader()
    /// Whether the built-in display was awake at the last screen change (`nil` if unknown).
    private var wasBuiltInDisplayAwake: Bool?
    /// Answers the Control Center control (only in the app bundle, which has the control).
    private var controlServer: ControlLinkServer?
    /// What the control was last told to show, so it's only reloaded when that changes.
    private var controlState: ControlLink.State?
    /// Tells the controller when the battery may have changed, for the battery indicator.
    private var batteryObserver: BatteryObserver?
    /// Lends the logo to Codeman while it blinks it, and takes it back after (see `CodemanLoan`).
    private let loanWatcher: LoanWatcher
    /// Keeps the logo's brightness off the display's, should corebrightnessd lose the mapping that does
    /// it (see `LogoController.keepBrightnessUntied()`).
    private var mappingTimer: Timer?

    private static let hiddenMenuBarDefaultsKey = "LogoStudioHideMenuBarIcon"
    private static let effectDefaultsKey = "Effect"
    private static let brightnessDefaultsKey = "Brightness"
    private static let followsBatteryDefaultsKey = "FollowsBattery"
    /// The Charging switch: on, the logo breathes while the battery charges.
    private static let breathesWhileChargingDefaultsKey = "BreathesWhileCharging"
    /// The Morse message typed last, put back in the field at launch.
    private static let morseTextDefaultsKey = "MorseText"
    /// The Morse loop switch: on, a message repeats until it's stopped.
    private static let morseLoopsDefaultsKey = "MorseLoops"
    private var morseLoops = UserDefaults.standard.bool(forKey: StatusItemController.morseLoopsDefaultsKey)
    /// Set when the user unchecks Disable Password, so the rule isn't installed again with the next password.
    private static let keepsPasswordDefaultsKey = "KeepsPassword"
    private static let lightsWithLidClosedDefaultsKey = "LightsWithLidClosed"

    init(controller: LogoController) {
        self.controller = controller
        loanWatcher = LoanWatcher(controller: controller)
        super.init()
        buildMenu()

        // Bring back the brightness and effect chosen last time. This also takes over from anything a
        // previous run left behind (e.g. a crash mid-effect), without relighting to full first.
        let defaults = UserDefaults.standard
        let brightness = defaults.object(forKey: Self.brightnessDefaultsKey) != nil
            ? defaults.double(forKey: Self.brightnessDefaultsKey) : nil
        let effect = defaults.string(forKey: Self.effectDefaultsKey).flatMap(LogoEffect.init(rawValue:)) ?? .none
        let restoreAgent = defaults.bool(forKey: StudioAgentPreferences.enabledKey)
        let charging = defaults.bool(forKey: Self.breathesWhileChargingDefaultsKey)
        // Codeman may be blinking the logo already: then it's left to Codeman until it's done.
        loanWatcher.check()
        studioPowerDecision = powerMonitor.initialDecision()
        let initialLighting = StudioAgentAppearance(light: .steady, speed: manualSpeed)
            .lightingOverride(batteryCharge: nil, power: studioPowerDecision)
        controller.start(brightness: brightness, effect: restoreAgent ? .none : effect,
                         followsBattery: defaults.bool(forKey: Self.followsBatteryDefaultsKey),
                         lightsWithLidClosed: defaults.bool(forKey: Self.lightsWithLidClosedDefaultsKey),
                         breathesWhileCharging: !restoreAgent && charging, initialLighting: initialLighting)
        // Without direct control, the first password also turns on Disable Password, unless the user
        // has turned it off before.
        controller.autoEnablesPasswordless = false
        controller.willPromptForPassword = { [weak self] in await self?.closeMenuForPasswordDialog() }
        observeDisplay()
        lidObserver = LidObserver { [weak self] causesSleep in self?.lidDidChange(causesSleep: causesSleep) }
        sleepBlocker.startKeeping()
        // About once a minute, and when the Mac is plugged in or unplugged. The controller only reads the
        // battery while it's followed, or while the logo breathes when it charges, and only changes the
        // logo when the percentage, or whether it's charging, has changed; the panel's slider then shows
        // the new charge.
        batteryObserver = BatteryObserver { [weak self] in
            self?.controller.batteryDidChange()
            self?.powerMonitor.refresh()
            self?.applyStudioLighting()
            self?.updateMenu()
        }

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            // On the press, like the other menu bar items, not when the button comes back up.
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }

        readMenuSettings()
        refresh()
        if restoreAgent { enterAgentMode(previousEffect: effect, previousCharging: charging) }
        else { applyStudioLighting() }
        powerMonitor.start()
        updater.start()
        scheduleRefresh(every: 10)
        loanWatcher.onChange = { [weak self] in self?.refresh() }
        loanWatcher.start()
        // One key read from corebrightnessd every 10 s.
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller.keepBrightnessUntied() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        mappingTimer = timer

        // (A debug build run from .build has no bundle ID, and no control.)
        if let bundleID = Bundle.main.bundleIdentifier {
            controlServer = ControlLinkServer(appBundleID: bundleID) { [weak self] request in
                self?.handleControl(request) ?? ControlLink.State(isOn: false, isAvailable: false)
            }
            // A control placed while the app wasn't running shows its last value until it's reloaded.
            updateControl(panelState)
        }
        // A hidden icon remains hidden on background launches (e.g. Control Center).
        statusItem.isVisible = !defaults.bool(forKey: Self.hiddenMenuBarDefaultsKey)
    }

    // MARK: - Menu

    private func buildMenu() {
        menu.delegate = self
        menu.autoenablesItems = false

        panelItem.view = panel
        panel.onLogoSwitched = { [weak self] isOn in self?.setLogo(isOn ? .on : .off) }
        panel.onBrightnessChanged = { [weak self] in self?.setBrightness($0) }
        panel.onBatteryBrightnessChanged = { [weak self] follows in
            guard let self, self.panelState.canChooseBrightnessSource else { return }
            self.setFollowsBattery(follows)
        }
        panel.onChargingBreathingChanged = { [weak self] enabled in
            guard let self, self.panelState.canChangeCharging, self.agentTimer == nil else { return }
            self.leaveAgentMode()
            self.setBreathesWhileCharging(enabled)
        }
        panel.onEffectChosen = { [weak self] in self?.chooseEffect($0) }
        panel.onAgentToggled = { [weak self] in self?.toggleAgentMode() }
        panel.onMorseRequested = { [weak self] in self?.showMorseDialog() }
        // So the play button turns back from stop as soon as a message sent once is done.
        controller.onMorseEnded = { [weak self] in self?.refresh() }
        controller.onRiseFromDark = { [weak self] in self?.showNewFrame() }
        controller.onSoundFailed = { [weak self] in self?.soundFailed($0) }

        // Checked when the sudoers rule is installed. Without direct control, the first password
        // installs it, so it's only needed once.
        passwordlessItem.title = StudioL10n.t("免密码", "Disable Password")
        passwordlessItem.target = self
        passwordlessItem.action = #selector(togglePasswordless)
        passwordlessItem.toolTip = StudioL10n.t("无需输入密码即可开关 Logo。", "Turn the logo on and off without entering your password.")

        // The widest item: `NSMenu` measures the menu 160 points wide with it, inside the panel's 170.
        // The second line says what it needs: the Mac on power (the app then keeps it awake when the
        // lid closes) or an external display. Otherwise closing the lid sleeps the Mac, and the logo
        // goes dark with it, which looked as if the option didn't work.
        lidClosedItem.title = StudioL10n.t("合盖时保持发光", "Lit with Lid Closed")
        if #available(macOS 14.4, *) { lidClosedItem.subtitle = StudioL10n.t("仅接电或外接显示器", "On power or a display") }
        lidClosedItem.target = self
        lidClosedItem.action = #selector(toggleLightsWithLidClosed)
        lidClosedItem.toolTip = StudioL10n.t("接电或外接显示器时合盖后保持 Logo 发光，Mac 可能保持唤醒。请勿将唤醒的 Mac 放进包中。", "Keep the logo lit with the lid closed, on power or with an external display. The Mac may stay awake.")

        launchAtLoginItem.title = StudioL10n.t("开机启动", "Launch at Login")
        launchAtLoginItem.target = self
        launchAtLoginItem.action = #selector(toggleLaunchAtLogin)

        agentsItem.title = StudioL10n.t("AI 任务状态", "AI agent status")
        agentsItem.target = self
        agentsItem.action = #selector(toggleAgentMode)
        agentsItem.toolTip = StudioL10n.t("本地 Codex / Claude Code hooks：工作中呼吸，等待确认脉冲，完成短暂心跳。配置见 docs/AI-HOOKS.md。", "Local Codex / Claude Code hooks: breathe while working, pulse for approval, heartbeat on completion. See docs/AI-HOOKS.md.")
        let agentSettingsItem = NSMenuItem(title: StudioL10n.t("自定义 AI 灯效", "Customize AI lighting"), action: #selector(showAgentSettings), keyEquivalent: "")
        agentSettingsItem.target = self
        agentSettingsItem.isEnabled = true
        let agentDiagnosticItem = NSMenuItem(title: StudioL10n.t("AI 联动检测", "AI connection check"), action: #selector(showAgentDiagnostic), keyEquivalent: "")
        agentDiagnosticItem.target = self
        agentDiagnosticItem.isEnabled = true
        powerItem.title = StudioL10n.t("智能省电", "Smart power")
        powerItem.action = #selector(showPowerSettings)
        powerItem.target = self
        powerItem.isEnabled = true
        pauseItem.title = StudioL10n.t("临时暂停灯光", "Pause lighting")
        let pauseMenu = NSMenu()
        pauseMenu.autoenablesItems = false
        for minutes in StudioTimedPause.durations {
            let item = NSMenuItem(title: StudioL10n.t("\(minutes) 分钟", "\(minutes) minutes"),
                                  action: #selector(pauseLighting(_:)), keyEquivalent: "")
            item.tag = minutes
            item.target = self
            item.isEnabled = true
            pauseMenu.addItem(item)
        }
        let customPauseItem = NSMenuItem(title: StudioL10n.t("自定义时长", "Custom duration"),
                                         action: #selector(showCustomPause), keyEquivalent: "")
        customPauseItem.target = self
        customPauseItem.isEnabled = true
        pauseMenu.addItem(customPauseItem)
        pauseMenu.addItem(.separator())
        resumeItem.title = StudioL10n.t("立即恢复", "Resume now")
        resumeItem.target = self
        resumeItem.action = #selector(resumeLighting)
        resumeItem.isEnabled = false
        pauseMenu.addItem(resumeItem)
        pauseItem.submenu = pauseMenu
        let soundItem = NSMenuItem(title: StudioL10n.t("声音联动设置", "Sound settings"), action: #selector(showSoundSettings), keyEquivalent: "")
        soundItem.target = self
        soundItem.isEnabled = true
        let languageItem = NSMenuItem(title: StudioL10n.t("界面语言", "Language"), action: nil, keyEquivalent: "")
        let languages = NSMenu()
        languages.autoenablesItems = false
        for (choice, name) in [(StudioLanguage.simplifiedChinese, "简体中文"), (.english, "English")] {
            let item = NSMenuItem(title: name, action: #selector(changeLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.rawValue
            item.state = StudioL10n.language == choice ? .on : .off
            item.isEnabled = true
            languages.addItem(item)
        }
        hideIconItem.title = StudioL10n.t("隐藏菜单栏图标", "Hide menu bar icon")
        hideIconItem.action = #selector(hideMenuBarIcon)
        hideIconItem.target = self
        hideIconItem.isEnabled = true
        languageItem.submenu = languages
        languageItem.isEnabled = true
        // No ⌘Q: its shortcut column would make the whole menu wider than the panel.
        let quitItem = NSMenuItem(title: StudioL10n.t("退出 GlowLogoStudio", "Quit GlowLogoStudio"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")

        // Keep quick actions in the control center; group infrequent configuration.
        let aiOptions = NSMenuItem(title: StudioL10n.t("AI 联动设置", "AI settings"), action: nil, keyEquivalent: "")
        let aiMenu = NSMenu()
        aiMenu.autoenablesItems = false
        aiMenu.items = [agentsItem, agentSettingsItem, agentDiagnosticItem]
        aiOptions.submenu = aiMenu
        aiOptions.isEnabled = true

        let moreOptions = NSMenuItem(title: StudioL10n.t("更多设置", "More settings"), action: nil, keyEquivalent: "")
        // Power/lid behavior, application preferences, then release management.
        let checkUpdatesItem = NSMenuItem(title: StudioUpdateController.menuTitles[0], action: #selector(checkUpdates), keyEquivalent: "")
        autoUpdatesItem.title = StudioUpdateController.menuTitles[1]
        autoUpdatesItem.action = #selector(automaticUpdates)
        let aboutItem = NSMenuItem(title: StudioUpdateController.menuTitles[2], action: #selector(showAbout), keyEquivalent: "")
        for item in [checkUpdatesItem, autoUpdatesItem, aboutItem] { item.target = self; item.isEnabled = true }
        moreOptions.submenu = Self.makeMoreMenu(power: powerItem, lid: lidClosedItem,
            language: languageItem, startup: launchAtLoginItem, hide: hideIconItem,
            check: checkUpdatesItem, automatic: autoUpdatesItem, about: aboutItem)
        moreOptions.isEnabled = true
        animationSpeedItem.title = StudioL10n.t("动画速度", "Animation speed")
        let speedMenu = NSMenu()
        speedMenu.autoenablesItems = false
        for speed in StudioManualSpeed.presets {
            let item = NSMenuItem(title: StudioManualSpeed.title(speed), action: #selector(changeManualSpeed(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSNumber(value: speed)
            manualSpeedItems[speed] = item
            speedMenu.addItem(item)
        }
        animationSpeedItem.submenu = speedMenu
        animationSpeedItem.isEnabled = true
        menu.items = [panelItem, .separator(), animationSpeedItem, pauseItem,
                      aiOptions, soundItem, moreOptions, .separator(), quitItem]
    }

    private static func makeMoreMenu(power: NSMenuItem, lid: NSMenuItem, language: NSMenuItem,
                                     startup: NSMenuItem, hide: NSMenuItem, check: NSMenuItem,
                                     automatic: NSMenuItem, about: NSMenuItem) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.items = [power, lid, .separator(), language, startup, hide, .separator(), check, automatic, about]
        return menu
    }

    /// Native menu check marks reflect the real saved or approved settings,
    /// not the last clicked action. A login item awaiting approval is not enabled.
    private static func updatePreferenceIndicators(startup: NSMenuItem, hide: NSMenuItem, automatic: NSMenuItem,
                                                   startupEnabled: Bool, startupPending: Bool, hidden: Bool, automaticEnabled: Bool) {
        startup.state = startupEnabled ? .on : startupPending ? .mixed : .off
        startup.toolTip = startupPending && !startupEnabled
            ? StudioL10n.t("等待系统授权，实际尚未启用开机启动。", "Waiting for system approval; launch at login is not enabled yet.")
            : StudioL10n.t("登录 macOS 后自动打开软件。", "Open the app automatically after signing in to macOS.")
        hide.state = hidden ? .on : .off
        hide.toolTip = StudioL10n.t("图标隐藏后，重新打开软件可恢复显示。", "Reopen the app to restore a hidden menu bar icon.")
        automatic.state = automaticEnabled ? .on : .off
        automatic.toolTip = StudioL10n.t("选中表示已启用自动检查。", "A check mark indicates automatic update checking is enabled.")
    }

    private func updatePreferenceIndicators() {
        Self.updatePreferenceIndicators(startup: launchAtLoginItem, hide: hideIconItem, automatic: autoUpdatesItem,
                                        startupEnabled: isLaunchAtLoginEnabled, startupPending: launchAtLoginApprovalPending,
                                        hidden: UserDefaults.standard.bool(forKey: Self.hiddenMenuBarDefaultsKey),
                                        automaticEnabled: updater.automaticChecksPreference)
    }

    #if DEBUG
    static func smokeMoreMenu() {
        func item(_ title: String) -> NSMenuItem { NSMenuItem(title: title, action: nil, keyEquivalent: "") }
        let menu = makeMoreMenu(power: item("power"), lid: item("lid"), language: item("language"),
            startup: item("startup"), hide: item("hide"), check: item("check"),
            automatic: item("automatic"), about: item("about"))
        precondition(menu.items.map { $0.isSeparatorItem ? "|" : $0.title } ==
                     ["power", "lid", "|", "language", "startup", "hide", "|", "check", "automatic", "about"])
        let startup = menu.items[4], hide = menu.items[5], automatic = menu.items[8]
        // Exhaust the eight on/off combinations; check native AppKit menu states.
        for flags in 0..<8 {
            let launch = flags & 1 != 0, hidden = flags & 2 != 0, updates = flags & 4 != 0
            updatePreferenceIndicators(startup: startup, hide: hide, automatic: automatic,
                                       startupEnabled: launch, startupPending: false, hidden: hidden, automaticEnabled: updates)
            precondition(startup.state == (launch ? .on : .off))
            precondition(hide.state == (hidden ? .on : .off))
            precondition(automatic.state == (updates ? .on : .off))
        }
        updatePreferenceIndicators(startup: startup, hide: hide, automatic: automatic,
                                   startupEnabled: false, startupPending: true, hidden: false, automaticEnabled: false)
        precondition(startup.state == .mixed && hide.state == .off && automatic.state == .off)
        print("More settings: all eight preference combinations, unchecked restoration and pending login approval verified from actual menu items.")
        var fired = false
        afterMenuTracking { fired = true }
        precondition(!fired, "Presentation must not execute synchronously after a menu selection")
        _ = RunLoop.current.run(mode: .eventTracking, before: Date().addingTimeInterval(0.02))
        precondition(!fired, "Presentation must not run in event-tracking mode")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        precondition(fired, "Presentation must run once in the normal run loop")
        print("More settings: eight non-duplicated items; presentation waits until normal run-loop mode OK")
    }
    #endif

    @objc private func checkUpdates() {
        whenMenuClosed { [weak self] in self?.updater.check(manual: true) }
    }

    @objc private func automaticUpdates() {
        whenMenuClosed { [weak self] in
            guard let self else { return }
            self.updater.settings()
            self.updatePreferenceIndicators()
        }
    }

    @objc private func showAbout() {
        whenMenuClosed { [weak self] in self?.updater.about() }
    }

    /// Called only by the explicit reopen event, not a background control request.
    @discardableResult
    func restoreMenuBarIconIfHidden() -> Bool {
        guard UserDefaults.standard.bool(forKey: Self.hiddenMenuBarDefaultsKey) else { return false }
        UserDefaults.standard.set(false, forKey: Self.hiddenMenuBarDefaultsKey)
        statusItem.isVisible = true
        iconSymbol = nil
        refresh()
        return true
    }

    @objc private func hideMenuBarIcon() {
        whenMenuClosed { [weak self] in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = StudioL10n.t("隐藏 GlowLogoStudio 菜单栏图标？", "Hide the GlowLogoStudio menu bar icon?")
            alert.informativeText = StudioL10n.t(
                "灯光、AI 联动及控制中心仍会运行。图标隐藏后，在应用程序文件夹或聚焦搜索再次打开正在运行的 GlowLogoStudio，即可恢复显示。若应用尚未运行，先启动，再打开一次。",
                "Lighting, AI mode and Control Center keep working. To restore the icon, open the running GlowLogoStudio again from Applications or Spotlight. If the app was not running, start it first, then open it once more."
            )
            alert.addButton(withTitle: StudioL10n.t("隐藏图标", "Hide icon"))
            alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            UserDefaults.standard.set(true, forKey: Self.hiddenMenuBarDefaultsKey)
            self.updatePreferenceIndicators()
            self.statusItem.isVisible = false
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
            toggleLogo()
        } else {
            openMenu()
        }
    }

    func openMenu() {
        // Attach the menu only while it's open, so Option-click can bypass it.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        readMenuSettings()
        powerMonitor.refresh()
        refresh()
        scheduleRefresh(every: 1)

        // The live view reads the real logo on every frame, in step with the display, so it's only
        // drawn while it's visible. (`.common` includes the menu's event-tracking mode.)
        panel.showGlow(controller.liveGlow)
        let link = panel.displayLink(target: self, selector: #selector(showLiveGlow))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        link.add(to: .main, forMode: .common)
        glowLink = link
    }

    @objc private func showLiveGlow(_ link: CADisplayLink) {
        panel.showGlow(controller.liveGlow)
        panel.updateHoverFromMouseLocation()
    }

    func menuDidClose(_ menu: NSMenu) {
        panel.resetModeHint()
        scheduleRefresh(every: 10)
        // The link keeps its target alive until it's invalidated.
        glowLink?.invalidate()
        glowLink = nil
        statusItem.menu = nil

        isMenuOpen = false
        let actions = afterMenuCloses
        afterMenuCloses = []
        // On the next turn, once the menu's tracking has ended.
        if !actions.isEmpty {
            Self.afterMenuTracking { actions.forEach { $0() } }
        }
    }

    /// Runs `action` once the menu is closed, closing it first if it's open. The password dialog
    /// blocks the app until it's answered, and an alert can't be used inside an open menu, so either
    /// would otherwise sit over a frozen menu.
    private func whenMenuClosed(_ action: @escaping @MainActor () -> Void) {
        // AppKit can send the menu item's action after menuDidClose, but before
        // its tracking loop has fully unwound. Never present a window/alert
        // synchronously in that interval.
        guard isMenuOpen else { Self.afterMenuTracking(action); return }
        afterMenuCloses.append(action)
        menu.cancelTracking()
    }

    private static func afterMenuTracking(_ action: @escaping @MainActor () -> Void) {
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated { action() }
        }
    }

    /// Just before a password dialog: closes the menu if it's open, and returns once it has. The
    /// controller calls it (`willPromptForPassword`) only when the dialog will really be shown.
    private func closeMenuForPasswordDialog() async {
        guard isMenuOpen else { return }
        // Meanwhile the switch looks disabled, as on the fallback path. A direct switch that has
        // fallen back to the dialog isn't busy otherwise.
        let marksBusy = !isBusy
        if marksBusy {
            isBusy = true
            updateMenu()
        }
        // Again if it was opened in the moment before this resumed.
        while isMenuOpen {
            await withCheckedContinuation { continuation in whenMenuClosed { continuation.resume() } }
        }
        if marksBusy {
            isBusy = false
            updateMenu()
        }
    }

    // MARK: - State

    private func refresh() {
        status = controller.pollExternalSwitch()
        updateMenu()
    }

    /// Runs `refresh()` every `interval` seconds, replacing the previous timer. It runs in the menu's
    /// event-tracking mode too.
    private func scheduleRefresh(every interval: TimeInterval) {
        refreshTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func readMenuSettings() {
        isLaunchAtLoginEnabled = LaunchAtLogin.isEnabled
        launchAtLoginApprovalPending = LaunchAtLogin.requiresApproval
        isPasswordlessEnabled = controller.isPasswordlessEnabled
    }

    private var agentBrightnessLocked: Bool { agentTimer != nil && agentSettings.controlsBrightness }

    private var panelState: PanelState {
        // Show the currently configured AI peak, not the fluctuating LED animation or the hidden
        // saved manual slider. Brightness composition itself stays in the existing lighting engine.
        let locked = agentBrightnessLocked
        let appearance = agentPreviewAppearance ?? agentSettings.appearance(agentState ?? .idle)
        let brightness = locked
            ? appearance.lightingOverride(batteryCharge: appearance.followsBattery ? Battery.charge() : nil,
                                          power: .normal).brightness(controller.brightness)
            : controller.brightness
        return PanelState(status: status, requested: requestedSetting, canControlDirectly: controller.canControlDirectly,
                   canFollowSound: controller.canFollowSound, effect: controller.effect, brightness: brightness,
                   followsBattery: controller.followsBattery,
                   breathesWhileCharging: agentTimer == nil ? controller.breathesWhileCharging : preAgentCharging,
                   isBusy: isBusy, morse: controller.morse, morseLoops: morseLoops,
                   agentBrightnessLocked: locked, agentModeActive: agentTimer != nil, powerDecision: studioPowerDecision,
                   animationSpeed: agentTimer == nil ? manualSpeed : appearance.normalized.speed)
    }

    /// Brings the icon, the panel and the menu items up to date with the last status and the choices.
    private func updateMenu() {
        let state = panelState
        updateIcon(state)
        panel.update(state)
        let remaining = powerMonitor.pauseRemainingMinutes
        pauseItem.title = remaining.map { StudioL10n.t("临时暂停 · 剩余 \($0) 分钟", "Paused · \($0) min left") }
            ?? StudioL10n.t("临时暂停灯光", "Pause lighting")
        pauseItem.isEnabled = state.showsAdjustments && (!controller.isLent || remaining != nil)
        resumeItem.isEnabled = remaining != nil
        panel.updatePowerHint(studioPowerDecision.reason == .normal ? nil : StudioPowerMonitor.reasonTitle(studioPowerDecision.reason),
                              suppressed: studioPowerDecision.suppressLighting)
        let aiModeTitle: String
        if studioPowerDecision.suppressLighting { aiModeTitle = StudioPowerMonitor.reasonTitle(studioPowerDecision.reason) }
        else if agentState == .waiting { aiModeTitle = StudioL10n.t("等待确认", "Approval") }
        else { aiModeTitle = StudioL10n.agent(agentState ?? .idle) }
        panel.updateAgentStatus(enabled: agentTimer != nil, subtitle: aiModeTitle,
                                canToggle: state.isSupported && controller.canControlDirectly,
                                settings: agentSettings)
        agentsItem.toolTip = StudioL10n.language.agentModeDetails(agentSettings)
        morseDialog?.update(state, powerSuppressed: studioPowerDecision.suppressLighting)

        // Only needed when the logo can't be controlled directly; kept visible if a rule is
        // already installed, so it can be removed.
        passwordlessItem.isHidden = true
        passwordlessItem.state = isPasswordlessEnabled ? .on : .off
        passwordlessItem.isEnabled = status.isSupported && !isBusy
        // Only with direct control: the logo is told about the lid through corebrightnessd.
        lidClosedItem.isHidden = !status.isSupported || !controller.canLightWithLidClosed
        lidClosedItem.state = controller.lightsWithLidClosed ? .on : .off
        updateSleepBlocker()
        updatePreferenceIndicators()
        agentsItem.isEnabled = status.isSupported && controller.canControlDirectly
        agentsItem.state = agentTimer == nil ? .off : .on
        agentsItem.title = agentTimer == nil ? StudioL10n.t("AI 任务状态", "AI agent status") : "AI: \(StudioL10n.agent(agentState ?? .idle))"
        if #available(macOS 14.4, *) {
            let appearance = agentSettings.appearance(agentState ?? .idle)
            let batterySuffix = appearance.followsBattery ? StudioL10n.t(" · 电量", " · Battery") : ""
            let effectTitle = appearance.suppressLighting ? StudioAgentLight.off.title(StudioL10n.language) : appearance.light.title(StudioL10n.language)
            agentsItem.subtitle = agentTimer == nil ? nil : (studioPowerDecision.suppressLighting ? StudioPowerMonitor.reasonTitle(studioPowerDecision.reason) : effectTitle + batterySuffix)
            powerItem.subtitle = studioPowerDecision.reason == .normal ? nil : StudioPowerMonitor.reasonTitle(studioPowerDecision.reason)
        }
        Self.updateAnimationSpeedMenu(animationSpeedItem, choices: manualSpeedItems, state: state, manualSpeed: manualSpeed)
        updateControl(state)
    }

    private static func updateAnimationSpeedMenu(_ item: NSMenuItem, choices: [Double: NSMenuItem], state: PanelState, manualSpeed: Double) {
        item.isEnabled = state.canChangeAnimationSpeed
        let soundMode = state.effect == .sound
        item.title = StudioL10n.language.animationSpeedTitle(state.animationSpeed, controlledByAI: state.agentModeActive, soundMode: soundMode)
        item.toolTip = StudioL10n.language.animationSpeedHint(controlledByAI: state.agentModeActive, soundMode: soundMode)
        if #available(macOS 14.4, *) {
            item.subtitle = StudioL10n.language.animationSpeedSubtitle(controlledByAI: state.agentModeActive, soundMode: soundMode)
        }
        for (speed, choice) in choices {
            choice.state = state.usesManualAnimationSpeed && speed == manualSpeed ? .on : .off
            choice.isEnabled = state.canChangeAnimationSpeed
        }
    }
    #if DEBUG
    static func smokeSpeedMenu(state initial: PanelState) {
        var state = initial
        let item = NSMenuItem()
        let choices = Dictionary(uniqueKeysWithValues: StudioManualSpeed.presets.map { ($0, NSMenuItem()) })
        state.animationSpeed = 0.75
        updateAnimationSpeedMenu(item, choices: choices, state: state, manualSpeed: 0.75)
        precondition(item.isEnabled && choices[0.75]?.state == .on)
        state.agentModeActive = true
        state.animationSpeed = 1.5
        updateAnimationSpeedMenu(item, choices: choices, state: state, manualSpeed: 0.75)
        precondition(!item.isEnabled && choices.values.allSatisfy { !$0.isEnabled && $0.state == .off } &&
                     item.title == StudioL10n.language.animationSpeedTitle(1.5, controlledByAI: true) &&
                     !item.title.contains("×") && item.toolTip == StudioL10n.language.agentSpeedHint)
        let aiTitle = item.title
        state.animationSpeed = 0.75
        updateAnimationSpeedMenu(item, choices: choices, state: state, manualSpeed: 0.75)
        precondition(item.title == aiTitle, "AI title must not jump between state-specific speeds")
        state.agentModeActive = false
        state.effect = .sound
        updateAnimationSpeedMenu(item, choices: choices, state: state, manualSpeed: 0.75)
        precondition(!item.isEnabled && !item.title.contains("×") && item.toolTip == StudioL10n.language.soundSpeedHint &&
                     choices.values.allSatisfy { !$0.isEnabled && $0.state == .off })
        if #available(macOS 14.4, *) { precondition(item.subtitle == StudioL10n.language.soundSpeedSubtitle) }
        state.effect = .breathe
        state.animationSpeed = 0.75
        updateAnimationSpeedMenu(item, choices: choices, state: state, manualSpeed: 0.75)
        precondition(item.isEnabled && item.toolTip == nil && item.title.contains("0.75×") &&
                     choices[0.75]?.state == .on)
        print("Animation speed: no AI/sound multiplier, disabled actions, guidance and manual restoration OK")
    }
    #endif

    private func controlState(_ state: PanelState, accepted: Bool = true) -> ControlLink.State {
        let mode: ControlLink.Mode
        if agentTimer != nil { mode = .agent }
        else if state.isSendingMorse { mode = .morse }
        else {
            mode = switch state.effect {
            case .none: .steady
            case .breathe: .breathe
            case .pulse: .pulse
            case .heartbeat: .heartbeat
            case .sound: .sound
            case .doubleFlash: .doubleFlash
            case .lighthouse: .lighthouse
            case .candle: .candle
            }
        }
        let details = ControlLink.Details(agentEnabled: agentTimer != nil,
            brightness: Int((state.displayBrightness * 100).rounded()), mode: mode,
            followsBattery: state.followsBattery, canAdjust: state.isSupported && controller.canControlDirectly && !state.isBusy,
            accepted: accepted, agentBrightnessLocked: state.agentBrightnessLocked, powerBrightnessLocked: state.powerBrightnessLocked)
        return ControlLink.State(isOn: state.isOn, isAvailable: state.isSupported, details: details)
    }

    /// Has the Control Center control show what the switch shows, when that changes. (It asks over
    /// `ControlLink` when it's reloaded.)
    private func updateControl(_ state: PanelState) {
        let control = controlState(state)
        guard controlServer != nil, control != controlState else { return }
        controlState = control
        if #available(macOS 26, *) {
            // Each added control has a distinct kind; refresh the three together when
            // state changes from either the menu or Control Center.
            for kind in ControlLink.allKinds { ControlCenter.shared.reloadControls(ofKind: kind) }
        }
    }

    /// A request from the Control Center control, handled as the menu's switch would, and answered
    /// as soon as the change has started.
    private func handleControl(_ request: ControlLink.Request) -> ControlLink.State {
        powerMonitor.refresh()
        refresh()
        switch request {
        case .state, .details, .detailsExpanded, .detailsBrightness, .detailsPower:
            return controlState(panelState)
        case .turnOn, .turnOff:
            // Preserve the already-installed main on/off switch and its protocol.
            let turnsOn = request == .turnOn
            if status.isSupported, panelState.isOn != turnsOn { setLogo(turnsOn ? .on : .off) }
        case .agentOn, .agentOff, .agentOnExpanded, .agentOffExpanded:
            guard status.isSupported, controller.canControlDirectly, !isBusy else { return controlState(panelState, accepted: false) }
            let enabled = request == .agentOn || request == .agentOnExpanded
            if (agentTimer != nil) != enabled { toggleAgentMode() }
        case .nextBrightness, .nextBrightnessExpanded, .nextBrightnessMode, .nextBrightnessPower:
            guard status.isSupported, controller.canControlDirectly, !isBusy,
                  !agentBrightnessLocked, !studioPowerDecision.managesBrightness else { return controlState(panelState, accepted: false) }
            let percentage = Int((controller.brightness * 100).rounded())
            let next: ControlLink.BrightnessMode = (request == .nextBrightnessMode || request == .nextBrightnessPower)
                ? ControlLink.nextBrightnessMode(after: percentage, followsBattery: controller.followsBattery)
                : .fixed(ControlLink.nextBrightness(after: percentage))
            switch next {
            case .battery:
                setFollowsBattery(true)
            case .fixed(let level):
                // Store the fixed choice while still following the battery, then switch sources,
                // avoiding a momentary restore to a stale saved slider value.
                setBrightness(Double(level) / 100)
                if controller.followsBattery { setFollowsBattery(false) }
            }
            refresh()
        case .nextEffect, .nextEffectExpanded, .nextMode:
            guard status.isSupported, controller.canControlDirectly, !isBusy else { return controlState(panelState, accepted: false) }
            let current = controlState(panelState).details?.mode ?? .steady
            let next = request == .nextMode ? current.consolidatedNext : (request.usesExpandedModes ? current.next : current.legacyNext)
            if next == .agent {
                if agentTimer == nil { enterAgentMode() }
                refresh()
                return controlState(panelState)
            }
            let effect: LogoEffect = switch next {
            case .steady, .agent, .morse, .sound: .none
            case .breathe: .breathe
            case .pulse: .pulse
            case .heartbeat: .heartbeat
            case .doubleFlash: .doubleFlash
            case .lighthouse: .lighthouse
            case .candle: .candle
            }
            chooseEffect(effect)
        }
        return controlState(panelState)
    }

    private func updateIcon(_ state: PanelState) {
        guard let button = statusItem.button,
              iconSymbol?.name != state.symbolName || iconSymbol?.description != state.symbolDescription
        else { return }
        iconSymbol = (state.symbolName, state.symbolDescription)
        let image = NSImage(systemSymbolName: state.symbolName, accessibilityDescription: state.symbolDescription)
        image?.isTemplate = true
        button.image = image
        button.appearsDisabled = !state.isSupported
        button.toolTip = "GlowLogoStudio: \(StudioL10n.status(state))\n" + StudioL10n.t("按住 Option 键点按以切换", "Option-click to toggle")
    }

    // MARK: - Local agent signal mode

    @objc private func toggleAgentMode() {
        stopAgentPreview()
        if agentTimer != nil { leaveAgentMode(); return }
        enterAgentMode()
    }

    private func enterAgentMode(previousEffect: LogoEffect? = nil, previousCharging: Bool? = nil) {
        guard agentTimer == nil, status.isSupported, controller.canControlDirectly else { return }
        UserDefaults.standard.set(true, forKey: StudioAgentPreferences.enabledKey)
        preAgentEffect = previousEffect ?? controller.effect
        preAgentCharging = previousCharging ?? controller.breathesWhileCharging
        controller.setBreathesWhileCharging(false)
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateAgentMode() }
        }
        timer.tolerance = 0.3
        agentReadGeneration = UUID()
        agentTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        updateAgentMode(force: true)
    }

    private func leaveAgentMode(replacingEffect: LogoEffect? = nil) {
        // When explicitly choosing a new manual effect, don't briefly restore a
        // previously selected sound source just to immediately stop it again.
        if replacingEffect != nil { agentPreviewAppearance = nil }
        else { stopAgentPreview() }
        guard let timer = agentTimer else {
            if let replacingEffect { applyStudioLighting(effect: replacingEffect) }
            return
        }
        timer.invalidate()
        agentTimer = nil
        agentReadGeneration = UUID()
        agentState = nil
        UserDefaults.standard.set(false, forKey: StudioAgentPreferences.enabledKey)
        applyStudioLighting(effect: replacingEffect ?? preAgentEffect ?? LogoEffect.none)
        controller.setBreathesWhileCharging(preAgentCharging)
        preAgentEffect = nil
        refresh()
    }

    private static var agentSignalDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LogoStudio/agent-events", isDirectory: true)
    }

    private func updateAgentMode(force: Bool = false) {
        guard agentTimer != nil else { return }
        // Configuration and preview changes take effect immediately using the last
        // known state; the next background scan can update it.
        if force {
            let state = agentState ?? .idle
            agentState = state
            applyStudioLighting(effect: agentSettings.appearance(state).light.effect)
            refresh()
        }
        // A slow disk scan is never queued repeatedly by the 1.5-second timer.
        guard !agentReadInFlight else { return }
        agentReadInFlight = true
        let generation = agentReadGeneration
        let directory = Self.agentSignalDirectory
        Task { [weak self] in
            let snapshot = await StudioAgentSignalReader.readAsync(directory: directory)
            guard let self else { return }
            self.agentReadInFlight = false
            guard self.agentTimer != nil else { return }
            // A scan started before leaving/reentering AI mode cannot restore
            // the old mode's effect or interrupt a manual effect.
            guard self.agentReadGeneration == generation else {
                self.updateAgentMode()
                return
            }
            let state = StudioAgentSignal.resolve(snapshot.signals, now: Date().timeIntervalSince1970,
                                                  completionDuration: self.agentSettings.completionDuration)
            if state != self.agentState {
                self.agentState = state
                self.applyStudioLighting(effect: self.agentSettings.appearance(state).light.effect)
                self.refresh()
            }
        }
    }

    private func applyStudioLighting(effect: LogoEffect? = nil) {
        let appearance = agentPreviewAppearance ?? (agentTimer == nil ? StudioAgentAppearance(light: .steady, speed: manualSpeed) : agentSettings.appearance(agentState ?? .idle))
        let settings = appearance.lightingOverride(batteryCharge: appearance.followsBattery ? Battery.charge() : nil,
                                                   power: studioPowerDecision, preview: agentPreviewAppearance != nil)
        controller.setStudioLighting(settings, effect: effect)
    }

    private func startAgentPreview(_ appearance: StudioAgentAppearance) -> Bool {
        // Preview never changes the logical on/off state or requests permission.
        guard controller.canControlDirectly, controller.status().setting == .on,
              !controller.isSwitching, !controller.isLent, !studioPowerDecision.suppressLighting else {
            stopAgentPreview()
            return false
        }
        agentPreviewAppearance = appearance
        applyStudioLighting()
        refresh()
        return true
    }

    private func stopAgentPreview() {
        guard agentPreviewAppearance != nil else { return }
        agentPreviewAppearance = nil
        if agentTimer != nil { updateAgentMode(force: true) }
        else { applyStudioLighting(); refresh() }
    }

    @objc private func showAgentSettings() {
        whenMenuClosed { [weak self] in
            guard let self else { return }
            StudioAgentPreferences.show(self.agentSettings,
                base: { [weak self] in self?.controller.brightness ?? 1 },
                onPreview: { [weak self] appearance in self?.startAgentPreview(appearance) ?? false },
                onStop: { [weak self] in self?.stopAgentPreview() },
                onFinish: { [weak self] settings in
                    guard let self, let settings else { return }
                    self.agentSettings = settings
                    StudioAgentPreferences.save(settings)
                    if self.agentTimer != nil { self.updateAgentMode(force: true) }
                    self.refresh()
                })
        }
    }

    @objc private func showAgentDiagnostic() {
        whenMenuClosed { [weak self] in
            guard let self, !self.agentDiagnosticPending else { return }
            self.agentDiagnosticPending = true
            let directory = Self.agentSignalDirectory
            Task { [weak self] in
                let snapshot = await StudioAgentSignalReader.readAsync(directory: directory)
                guard let self else { return }
                defer { self.agentDiagnosticPending = false }
                self.presentAgentDiagnostic(snapshot)
            }
        }
    }

    private func presentAgentDiagnostic(_ snapshot: StudioAgentSignalSnapshot) {
        let now = Date().timeIntervalSince1970
        let health = snapshot.health(now: now, completionDuration: self.agentSettings.completionDuration)
        let alert = NSAlert()
        alert.messageText = StudioL10n.t("AI 联动检测", "AI connection check")
        let enabled = self.agentTimer != nil ? StudioL10n.t("已开启", "On") : StudioL10n.t("未开启", "Off")
        let lastTime = health.lastSeen.map { DateFormatter.localizedString(from: Date(timeIntervalSince1970: $0), dateStyle: .short, timeStyle: .medium) } ?? StudioL10n.t("尚未收到", "No signal received")
        let state = StudioAgentSignal.resolve(snapshot.signals, now: now, completionDuration: self.agentSettings.completionDuration)
        let connection = !snapshot.directoryAvailable
            ? StudioL10n.t("信号目录未就绪或不可读", "Signal directory missing or unreadable")
            : health.lastSeen == nil ? StudioL10n.t("未收到有效信号", "No valid signal") : StudioL10n.t("已收到本地信号", "Local signal received")
        let truncated = snapshot.truncated ? StudioL10n.t("（本次读取已达上限）", " (scan limit reached)") : ""
        alert.informativeText = StudioL10n.t(
            "联动开关：\(enabled)\n连接：\(connection)\n最近信号：\(lastTime)\n当前状态：\(StudioL10n.agent(state))\n工作中：\(health.workingCount) · 等待：\(health.waitingCount) · 完成：\(health.doneCount)\n已过期：\(health.expiredCount) · 已忽略：\(health.invalidCount)\(truncated)",
            "Mode: \(enabled)\nConnection: \(connection)\nLast signal: \(lastTime)\nCurrent state: \(StudioL10n.agent(state))\nWorking: \(health.workingCount) · Waiting: \(health.waitingCount) · Done: \(health.doneCount)\nExpired: \(health.expiredCount) · Ignored: \(health.invalidCount)\(truncated)"
        ) + "\n\n" + StudioL10n.t("请发起新的本地 AI 任务，查看最近信号是否更新。已过期信号不驱动灯光；检测只读取状态，不删除文件、不修改 Hook。", "Start a new local AI task and check whether the latest signal updates. Expired signals do not drive the light; diagnostics never delete files or alter hooks.")
        alert.addButton(withTitle: StudioL10n.t("好", "OK"))
        NSApp.activate()
        alert.runModal()
    }

    @objc private func pauseLighting(_ sender: NSMenuItem) {
        pauseLighting(minutes: sender.tag)
    }

    private func pauseLighting(minutes: Int) {
        guard panelState.showsAdjustments, !controller.isLent,
              StudioTimedPause.allowedMinutes.contains(minutes) else { return }
        stopAgentPreview()
        powerMonitor.pause(minutes: minutes)
        refresh()
    }

    @objc private func showCustomPause() {
        whenMenuClosed { [weak self] in
            guard let self, self.panelState.showsAdjustments, !self.controller.isLent else { return }
            let alert = NSAlert()
            alert.messageText = StudioL10n.t("自定义暂停时长", "Custom pause duration")
            alert.informativeText = StudioL10n.t("请输入 1–1440 分钟（最多 24 小时）。到期自动恢复，不改变灯光开关。", "Enter 1–1440 minutes (up to 24 hours). Lighting resumes automatically without changing the switch.")
            let field = NSTextField(string: String(self.powerMonitor.pauseRemainingMinutes ?? 30))
            field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
            field.placeholderString = StudioL10n.t("分钟", "Minutes")
            field.setAccessibilityLabel(StudioL10n.t("暂停分钟数", "Pause minutes"))
            alert.accessoryView = field
            alert.addButton(withTitle: StudioL10n.t("开始暂停", "Pause"))
            alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
            NSApp.activate()
            while true {
                alert.window.initialFirstResponder = field
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                if let minutes = StudioTimedPause.parseMinutes(field.stringValue) {
                    self.pauseLighting(minutes: minutes)
                    return
                }
                alert.informativeText = StudioL10n.t("请输入 1–1440 之间的整数分钟数。", "Enter a whole number from 1 to 1440.")
            }
        }
    }

    @objc private func resumeLighting() {
        powerMonitor.resume()
        refresh()
    }

    @objc private func showPowerSettings() {
        whenMenuClosed { [weak self] in self?.powerMonitor.showSettings() }
    }

    @objc private func showSoundSettings() {
        whenMenuClosed { [weak self] in
            StudioSoundSettings.show { [weak self] in
                guard let self else { return }
                if self.controller.effect == .sound { self.controller.setEffect(.sound) }
                self.refresh()
            }
        }
    }

    // MARK: - Actions

    /// Option-click: flips what the switch shows.
    private func toggleLogo() {
        setLogo((requestedSetting ?? controller.status().setting ?? .on).toggled)
    }

    /// Turns the logo on or off. The switch shows it at once, and the rest of the panel follows.
    ///
    /// With direct control the switch stays usable while the logo fades. A flip made meanwhile is
    /// applied when the fade is done (only the latest, and only if it differs from what was just
    /// applied). Without direct control a password may be needed, and the switch is disabled until
    /// that's done. The menu closes only if the password dialog is shown: with the sudoers rule, it
    /// stays open.
    private func setLogo(_ target: LogoIllumination) {
        stopAgentPreview()
        guard controller.canControlDirectly else {
            guard !isBusy else { return }
            requestedSetting = target
            perform { [controller] in try await controller.set(target) }
            return
        }
        requestedSetting = target
        refresh()
        guard switchTask == nil else {
            queuedSetting = target
            return
        }
        switchTask = Task { [weak self] in await self?.switchDirectly(to: target) }
    }

    private func switchDirectly(to target: LogoIllumination) async {
        var next: LogoIllumination? = target
        while let target = next {
            do {
                try await controller.set(target)
            } catch LogoLightError.cancelled {
                // The user closed the password dialog (corebrightnessd didn't take the change).
            } catch {
                report(error, title: StudioL10n.t("GlowLogoStudio 无法完成更改", "GlowLogoStudio couldn't make the change"))
            }
            next = queuedSetting == target ? nil : queuedSetting
            queuedSetting = nil
        }
        switchTask = nil
        requestedSetting = nil
        refresh()
    }

    private func setBrightness(_ brightness: Double) {
        guard !agentBrightnessLocked, !studioPowerDecision.managesBrightness else { return }
        controller.setBrightness(brightness)
        UserDefaults.standard.set(brightness, forKey: Self.brightnessDefaultsKey)
    }

    @objc private func showMorseDialog() {
        whenMenuClosed { [weak self] in
            guard let self else { return }
            if let dialog = self.morseDialog { dialog.bringForward(); return }
            let dialog = StudioMorseDialog(text: UserDefaults.standard.string(forKey: Self.morseTextDefaultsKey) ?? "SOS",
                state: self.panelState,
                onPlay: { [weak self] text in
                    guard let self, !self.studioPowerDecision.suppressLighting else { return }
                    self.leaveAgentMode()
                    self.playMorse(text)
                },
                onStop: { [weak self] in self?.stopMorse() },
                onLoop: { [weak self] loops in self?.setMorseLoops(loops) },
                readPreview: { [weak self] in self?.controller.morsePreviewSample ?? .idle },
                onText: { UserDefaults.standard.set($0, forKey: Self.morseTextDefaultsKey) },
                onClose: { [weak self] in self?.morseDialog = nil })
            self.morseDialog = dialog
            dialog.update(self.panelState, powerSuppressed: self.studioPowerDecision.suppressLighting)
            dialog.show()
        }
    }

    private func setFollowsBattery(_ follows: Bool) {
        guard !agentBrightnessLocked, !studioPowerDecision.managesBrightness else { return }
        controller.setFollowsBattery(follows)
        UserDefaults.standard.set(follows, forKey: Self.followsBatteryDefaultsKey)
        // The slider now shows the charge, or the chosen brightness again.
        updateMenu()
    }

    private func setBreathesWhileCharging(_ breathes: Bool) {
        controller.setBreathesWhileCharging(breathes)
        UserDefaults.standard.set(breathes, forKey: Self.breathesWhileChargingDefaultsKey)
        updateMenu()
    }

    @objc private func changeManualSpeed(_ sender: NSMenuItem) {
        guard panelState.canChangeAnimationSpeed, let number = sender.representedObject as? NSNumber else { return }
        manualSpeed = StudioManualSpeed.resolve(number.doubleValue)
        UserDefaults.standard.set(manualSpeed, forKey: Self.manualSpeedKey)
        // An AI-state or its preview has its own speed and is not modified.
        applyStudioLighting()
        refresh()
    }

    private func chooseEffect(_ effect: LogoEffect) {
        leaveAgentMode(replacingEffect: effect)
        controller.setEffect(effect)
        UserDefaults.standard.set(effect.rawValue, forKey: Self.effectDefaultsKey)
        refresh()
    }

    private func playMorse(_ text: String) {
        controller.playMorse(text, loops: morseLoops)
        refresh()
    }

    /// The loop switch, which also switches a message being sent, without restarting it.
    private func setMorseLoops(_ loops: Bool) {
        morseLoops = loops
        UserDefaults.standard.set(loops, forKey: Self.morseLoopsDefaultsKey)
        controller.setMorseLoops(loops)
        refresh()
    }

    private func stopMorse() {
        controller.stopMorse()
        refresh()
    }

    /// The Sound effect couldn't start: the controller has dropped it, so the switch goes off and that's
    /// saved. Without permission to hear the sound, the alert can open the right System Settings pane.
    private func soundFailed(_ error: Error) {
        UserDefaults.standard.set(LogoEffect.none.rawValue, forKey: Self.effectDefaultsKey)
        refresh()
        whenMenuClosed { [weak self] in
            guard let self else { return }
            guard case .cannotListen = error as? SoundError else {
                return show(error, title: StudioL10n.t("无法开启声音联动", "GlowLogoStudio can't follow the sound"))
            }
            NSApp.activate()
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = StudioL10n.t("无法获取系统播放的声音", "GlowLogoStudio can't hear the sound")
            alert.informativeText = StudioL10n.t("请前往系统设置 → 隐私与安全性 → 屏幕与系统音频录制，允许 GlowLogoStudio 录制系统音频，然后重新打开声音联动。不会保存音频。", "Allow GlowLogoStudio under System Audio Recording Only in System Settings > Privacy & Security > Screen & System Audio Recording, then turn Sound on again. Nothing is recorded.")
            alert.addButton(withTitle: StudioL10n.t("打开系统设置", "Open System Settings"))
            alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Has the display show a new frame, for corebrightnessd's display-ready gate: a rise from dark
    /// waits for one, up to 0.5 s with nothing changing on screen, which ran Morse code's letters
    /// together. The menu bar icon's opacity goes between 1 and 0.99, which can't be seen.
    private func showNewFrame() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LOGOLIGHT_NO_FRAME_NUDGE"] != nil { return }
        #endif
        guard let button = statusItem.button else { return }
        button.alphaValue = button.alphaValue < 1 ? 1 : 0.99
    }

    /// Returns the logo to normal before the app quits.
    func prepareToQuit() {
        StudioAgentPreferences.close()
        morseDialog?.close()
        agentTimer?.invalidate()
        agentTimer = nil
        agentReadGeneration = UUID()
        powerMonitor.stop()
        updater.stop()
        sleepBlocker.set(false)
        controller.restoreNormalLighting()
    }

    /// Effects pause while the display or the Mac sleeps, or the built-in display goes away (the lid
    /// closed with an external display), and resume when it's back. The lid closing is handled as a
    /// sleep, then as a wake a moment later, once corebrightnessd has dealt with the lid: the logo is
    /// then lit again (Lit with Lid Closed) or left dark, also when it was held at a level, which the
    /// daemon alone leaves lit.
    private func observeDisplay() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.displayDidSleep()
                    Self.log.info("\(name.rawValue, privacy: .public)")
                    // The screens are said to sleep when the lid closes, too. Kept awake with the lid
                    // closed and no other display, the logo is lit again a moment later.
                    if name == NSWorkspace.screensDidSleepNotification, self.lightsLogoBehindClosedLid {
                        self.scheduleWake()
                    }
                }
            })
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // powerd turns lid sleep back on after a wake (see `LidSleepBlocker`).
                    self?.sleepBlocker.renew()
                    self?.scheduleWake()
                }
            })
        }
        wasBuiltInDisplayAwake = displayReader.isDisplayAwake()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensDidChange() }
        })
    }

    /// A display was added, removed or changed. Only the built-in display going or coming back counts,
    /// so connecting an external display doesn't restart an effect. `wasBuiltInDisplayAwake` is what
    /// was handled last, by this or by a sleep or wake.
    private func screensDidChange() {
        // An external display coming or going changes what powerd does about lid sleep.
        updateSleepBlocker()
        guard let isAwake = displayReader.isDisplayAwake() else { return }
        defer { wasBuiltInDisplayAwake = isAwake }
        guard let wasAwake = wasBuiltInDisplayAwake, wasAwake != isAwake else { return }
        if !isAwake {
            displayDidSleep()
            scheduleWake()
        } else if controller.animator?.isPlaying != true {
            // (An effect still playing means nothing was paused: handling a wake would restart it.)
            scheduleWake()
        }
    }

    /// The lid closed or opened (or the Mac was plugged in or unplugged, which the kernel reports the
    /// same way). Without an external display nothing else says so: the app keeps the Mac awake
    /// (`updateSleepBlocker()`), and the built-in display stays online. It's handled as the built-in
    /// display going away or coming back.
    ///
    /// `causesSleep` is what the kernel made of lid sleep just then. If it was on while the app keeps
    /// the Mac awake, something turned it back on since the app last turned it off: with the lid
    /// closing, the Mac is going to sleep. The log says so (issue #11).
    private func lidDidChange(causesSleep: Bool) {
        let isClosed = displayReader.isLidClosed() == true
        if sleepBlocker.isHolding, causesSleep {
            Self.log.notice("lid \(isClosed ? "closed" : "open", privacy: .public): lid sleep was back on while keeping awake\(isClosed ? ", the Mac sleeps" : "", privacy: .public)")
        } else {
            Self.log.info("lid \(isClosed ? "closed" : "open", privacy: .public), keeping awake: \(self.sleepBlocker.isHolding)")
        }
        screensDidChange()
    }

    /// Whether the lid is closed with no other display, the Mac is kept awake for it, and the logo
    /// is to be lit.
    private var lightsLogoBehindClosedLid: Bool {
        sleepBlocker.isHolding && displayReader.isLidClosed() == true && displayReader.hasExternalDisplay() == false
    }

    /// Keeps the Mac awake when the lid closes, while Lit with Lid Closed is on, the logo is on and
    /// the Mac is on power: without an external display a closed lid puts it to sleep, and the logo
    /// goes dark with it. On battery it's left to sleep. Unplugged with the lid closed, lid sleep comes back
    /// on, and the Mac sleeps. Called on every menu update, which also turns lid sleep off again if
    /// something has turned it on meanwhile.
    private func updateSleepBlocker() {
        sleepBlocker.set(controller.lightsWithLidClosed && controller.canLightWithLidClosed
            && !studioPowerDecision.suppressLighting && status.setting == .on && Battery.powerState()?.isPluggedIn == true)
    }

    /// The display or the Mac went to sleep.
    private func displayDidSleep() {
        controller.displayDidSleep()
        wasBuiltInDisplayAwake = false
    }

    /// Handles a wake once, a second after the last notification of it: a system wake posts more than
    /// one, and corebrightnessd relights the logo for the display itself first.
    private func scheduleWake() {
        controller.scheduleWake(after: 1) { [weak self] in
            guard let self else { return }
            wasBuiltInDisplayAwake = displayReader.isDisplayAwake()
            powerMonitor.refresh()
            applyStudioLighting()
            refresh()
        }
    }

    /// Unchecking removes the rule and remembers that, so the next password doesn't install it again.
    /// Checking it installs the rule; the password dialog's prompt says what it's for.
    @objc private func togglePasswordless() {
        let enable = !controller.isPasswordlessEnabled
        perform { [weak self, controller] in
            // Both always show the dialog. (Choosing the item has closed the menu already.)
            await self?.closeMenuForPasswordDialog()
            if enable {
                try await controller.enablePasswordless()
            } else {
                try controller.disablePasswordless()
            }
            // The controller has turned installing with the first password on or off. Saved only
            // now: a cancelled or failed dialog has thrown, and the earlier choice stands.
            UserDefaults.standard.set(!enable, forKey: Self.keepsPasswordDefaultsKey)
        }
    }

    @objc private func toggleLightsWithLidClosed() {
        let lights = !controller.lightsWithLidClosed
        controller.setLightsWithLidClosed(lights)
        UserDefaults.standard.set(lights, forKey: Self.lightsWithLidClosedDefaultsKey)
        updateMenu()
    }

    @objc private func changeLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let choice = StudioLanguage(rawValue: raw) else { return }
        // Choosing current language also cancels a pending different-language selection.
        UserDefaults.standard.set(choice.rawValue, forKey: StudioL10n.preferenceKey)
        for item in sender.menu?.items ?? [] { item.state = item.representedObject as? String == raw ? .on : .off }
        guard choice != StudioL10n.language else { return }
        whenMenuClosed {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = StudioL10n.t("界面语言已保存", "Language preference saved")
            alert.informativeText = StudioL10n.t("退出并重新打开 GlowLogoStudio 后生效；灯效和亮度设置不变。", "Quit and reopen GlowLogoStudio to apply it. Lighting preferences are unchanged.")
            alert.addButton(withTitle: StudioL10n.t("好", "OK"))
            alert.runModal()
        }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            try LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)
        } catch {
            report(error, title: StudioL10n.t("无法更改开机启动设置", "Couldn't change Launch at Login"))
        }
        isLaunchAtLoginEnabled = LaunchAtLogin.isEnabled
        launchAtLoginApprovalPending = LaunchAtLogin.requiresApproval
        updateMenu()
    }

    /// Runs a privileged operation, which may ask for a password, then refreshes and reports any
    /// error. It starts at once, with the switch disabled: the menu is closed just before a password
    /// dialog (`closeMenuForPasswordDialog()`), so `sudo` alone leaves it open.
    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        updateMenu()
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                isBusy = false
                if switchTask == nil { requestedSetting = nil }
                // The rule may have been added or removed.
                isPasswordlessEnabled = controller.isPasswordlessEnabled
                refresh()
            }
            do {
                try await operation()
            } catch LogoLightError.cancelled {
                // The user closed the password dialog.
            } catch {
                report(error, title: StudioL10n.t("GlowLogoStudio 无法完成更改", "GlowLogoStudio couldn't make the change"))
            }
        }
    }

    /// Shows an error once the menu has closed.
    private func report(_ error: Error, title: String) {
        whenMenuClosed { [weak self] in self?.show(error, title: title) }
    }

    private func show(_ error: Error, title: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = StudioL10n.error(error)
        alert.addButton(withTitle: StudioL10n.t("好", "OK"))
        alert.runModal()
    }
}
