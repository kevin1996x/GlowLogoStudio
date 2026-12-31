import AppKit
import LogoLightCore
#if STUDIO_SIGNED_UPDATER
import Sparkle
#endif

/// An unconfigured development build never contacts upstream or installs anything.
/// In a configured GitHub build, daily checks are opt-in and only notify about stable releases.
@MainActor
final class StudioUpdateController {
    private static let enabledKey = "LogoStudioAutomaticUpdateChecks"
    private static let migrationKey = "LogoStudioSparklePreferencesMigrated"
    private static let lastKey = "LogoStudioLastUpdateCheck"
    private static let notifiedKey = "LogoStudioNotifiedUpdate"
    private let defaults: UserDefaults
    let source = StudioUpdateSource(Bundle.main.object(forInfoDictionaryKey: "LogoStudioGitHubRepository") as? String ?? "")
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    #if STUDIO_SIGNED_UPDATER
    private var signedUpdater: SPUStandardUpdaterController?
    #endif
    private var timer: Timer?
    private var task: Task<Void, Never>?
    private var manualRequested = false
    private var aboutPanel: StudioAboutPanel?
    private let present: (@escaping @MainActor () -> Void) -> Void

    init(defaults: UserDefaults = .standard, present: @escaping (@escaping @MainActor () -> Void) -> Void) {
        self.defaults = defaults
        self.present = present
    }
    static var menuTitles: [String] {
        [StudioL10n.t("检查更新", "Check for updates"), StudioL10n.t("自动更新", "Automatic updates"), StudioL10n.t("关于", "About")]
    }
    var enabled: Bool { defaults.bool(forKey: Self.enabledKey) }
    /// Keep the menu indicator tied to the configured updater's actual setting.
    var automaticChecksPreference: Bool {
        #if STUDIO_SIGNED_UPDATER
        if let updater = signedUpdater?.updater { return updater.automaticallyChecksForUpdates }
        #endif
        return enabled
    }
    var configured: Bool { source != nil && StudioReleaseVersion(version) != nil }

    func start() {
        #if STUDIO_SIGNED_UPDATER
        // Release packaging requires a valid, signed appcast and a public EdDSA key.
        // Sparkle, not the GitHub JSON fallback, verifies and installs update archives.
        if signedUpdater == nil,
           let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String, !feed.isEmpty,
           let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !key.isEmpty {
            let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            signedUpdater = controller
            // A previous notification-only opt-in is not permission to
            // install updates. Migrate once, then use Sparkle's own preferences.
            if !defaults.bool(forKey: Self.migrationKey) {
                let legacy = StudioUpdatePreferences.migrate(legacyChecks: enabled)
                controller.updater.automaticallyDownloadsUpdates = legacy.installs
                controller.updater.automaticallyChecksForUpdates = legacy.checks
                defaults.set(true, forKey: Self.migrationKey)
            }
        }
        if signedUpdater != nil { return }
        #endif
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAutomatically() }
        }
        timer.tolerance = 300
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Avoid a launch-time modal immediately after opening the menu-bar app.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.checkAutomatically() }
    }
    func stop() { timer?.invalidate(); timer = nil; task?.cancel(); task = nil; aboutPanel?.close() }
    func setEnabled(_ value: Bool) {
        defaults.set(value, forKey: Self.enabledKey)
        if value { checkAutomatically() }
    }
    private func checkAutomatically() {
        let last = defaults.object(forKey: Self.lastKey) as? Date
        if StudioUpdateSchedule.isDue(enabled: enabled, configured: configured, last: last, now: Date()) {
            check(manual: false)
        }
    }
    func settings() {
        #if STUDIO_SIGNED_UPDATER
        if let updater = signedUpdater?.updater {
            let checks = NSButton(checkboxWithTitle: StudioL10n.t("每日自动检查新版", "Check daily for updates"), target: nil, action: nil)
            let installs = NSButton(checkboxWithTitle: StudioL10n.t("自动下载并安装已签名更新", "Automatically download and install signed updates"), target: nil, action: nil)
            checks.state = updater.automaticallyChecksForUpdates ? .on : .off
            installs.state = updater.automaticallyDownloadsUpdates ? .on : .off
            let stack = NSStackView(views: [checks, installs])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 8
            stack.frame.size = stack.fittingSize
            let alert = NSAlert()
            alert.messageText = StudioL10n.t("自动更新", "Automatic updates")
            alert.informativeText = StudioL10n.t("开启自动安装也会开启自动检查。仅下载并安装签名验证通过的正式版本，通常在退出应用时安装，必要时重新启动。关闭自动安装后仍可手动更新。未公证的版本可能需要 macOS 安全确认。", "Automatic installation also enables checking. Only authenticated releases are downloaded and installed, normally on quit, with relaunch when appropriate. Manual updates remain available. macOS may ask you to approve an unnotarized update.")
            alert.accessoryView = stack
            alert.addButton(withTitle: StudioL10n.t("保存", "Save"))
            alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn {
                let preference = StudioUpdatePreferences(checks: checks.state == .on, installs: installs.state == .on)
                // Disable downloading before turning off checks. Enable checks
                // first when turning on automatic installation.
                if !preference.installs { updater.automaticallyDownloadsUpdates = false }
                updater.automaticallyChecksForUpdates = preference.checks
                if preference.installs { updater.automaticallyDownloadsUpdates = true }
            }
            return
        }
        #endif
        let (alert, checkbox) = automaticCheckAlert()
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { setEnabled(checkbox.state == .on) }
    }

    private func automaticCheckAlert() -> (NSAlert, NSButton) {
        let checkbox = NSButton(checkboxWithTitle: StudioL10n.t("每日自动检查新版并提示", "Check daily and notify about new releases"), target: nil, action: nil)
        checkbox.state = enabled ? .on : .off
        checkbox.sizeToFit()
        let alert = NSAlert()
        alert.messageText = StudioL10n.t("自动更新", "Automatic updates")
        alert.informativeText = configured
            ? StudioL10n.t("开启后，应用运行期间每日检查 GitHub 正式版本。新版本可从发布页面下载。自动安装需要已签名的发布源，当前不可用。", "When enabled, GlowLogoStudio checks GitHub daily while running. Download new versions from the Releases page. Automatic installation requires a signed update feed and is currently unavailable.")
            : StudioL10n.t("此测试版尚未配置 GlowLogoStudio 的 GitHub 发布仓库。可提前保存自动检查偏好；配置发布源后才会联网。自动安装需要签名发布源。", "This test build has no GlowLogoStudio GitHub release repository configured. You can save your checking preference now; no requests are sent until a release source is configured. Automatic installation requires a signed feed.")
        alert.accessoryView = checkbox
        alert.addButton(withTitle: StudioL10n.t("保存", "Save"))
        alert.addButton(withTitle: StudioL10n.t("取消", "Cancel"))
        return (alert, checkbox)
    }

    func check(manual: Bool) {
        #if STUDIO_SIGNED_UPDATER
        if let signedUpdater {
            if manual { signedUpdater.checkForUpdates(nil) }
            return
        }
        #endif
        guard let source, let current = StudioReleaseVersion(version) else {
            if manual {
                message(StudioL10n.t("尚未配置更新源", "Update source not configured"),
                        StudioL10n.t("GlowLogoStudio \(version)（构建 \(build)）。等待维护者公开 GitHub 仓库及正式 Release；测试版不会使用上游 LogoLight 的更新。", "GlowLogoStudio \(version) (build \(build)). Waiting for the maintainer's public GitHub repository and official Releases. This test build never checks upstream LogoLight updates."))
            }
            return
        }
        if task != nil {
            manualRequested = manualRequested || manual
            return
        }
        manualRequested = manual
        defaults.set(Date(), forKey: Self.lastKey)
        task = Task { [weak self] in
            let result: Result<StudioUpdateResult, Error>
            do { result = .success(try await StudioUpdateResult.check(source: source, current: current)) }
            catch { result = .failure(error) }
            guard !Task.isCancelled, let self else { return }
            let wasManual = self.manualRequested
            self.task = nil
            self.manualRequested = false
            switch result {
            case .success(.current):
                if wasManual { self.message(StudioL10n.t("已是最新版本", "You're up to date"), "GlowLogoStudio \(self.version)") }
            case .success(.available(let latest, let url)):
                guard wasManual || (self.enabled && self.defaults.string(forKey: Self.notifiedKey) != latest) else { return }
                self.defaults.set(latest, forKey: Self.notifiedKey)
                self.message(StudioL10n.t("发现新版本 \(latest)", "Version \(latest) is available"),
                             StudioL10n.t("当前版本：\(self.version)。前往官方 GitHub Release 查看说明并下载。不会自动覆盖当前应用。", "Current version: \(self.version). Visit the official GitHub Release to read the notes and download. Your current app will not be replaced automatically."),
                             link: url, button: StudioL10n.t("查看发布", "View release"))
            case .failure(let error):
                if wasManual {
                    let detail = (error as? StudioUpdateResult.Failure) == .notPublished
                        ? StudioL10n.t("尚未找到公开的正式 Release。", "No public stable Release was found.")
                        : StudioL10n.t("无法读取正式发布信息，请检查网络连接或稍后重试。", "Could not read official release information. Check your connection or try again later.")
                    self.message(StudioL10n.t("无法检查更新", "Update check unavailable"), detail)
                }
            }
        }
    }

    private func makeAboutPanel() -> StudioAboutPanel {
        let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap { NSImage(contentsOf: $0) }
            ?? NSApp.applicationIconImage
        return StudioAboutPanel(version: version, source: source, icon: icon,
            licenseURL: Bundle.main.url(forResource: "LICENSE-LogoLight", withExtension: "txt"))
    }

    func about() {
        let panel = aboutPanel ?? makeAboutPanel()
        aboutPanel = panel
        panel.show()
    }

    #if DEBUG
    static func smokeTest() {
        let suite = "GlowLogoStudio-UpdateMenu-Test-" + UUID().uuidString
        let testDefaults = UserDefaults(suiteName: suite)!
        defer { testDefaults.removePersistentDomain(forName: suite) }
        let controller = StudioUpdateController(defaults: testDefaults) { _ in }
        precondition(!controller.automaticChecksPreference)
        testDefaults.set(true, forKey: Self.enabledKey)
        precondition(controller.automaticChecksPreference)
        precondition(controller.automaticCheckAlert().1.state == .on)
        testDefaults.set(false, forKey: Self.enabledKey)
        precondition(!controller.automaticChecksPreference)
        precondition(controller.automaticCheckAlert().1.state == .off)
        let (automatic, checkbox) = controller.automaticCheckAlert()
        let about = controller.makeAboutPanel()
        precondition(menuTitles.count == 3 && menuTitles.allSatisfy { !$0.contains("…") && !$0.contains("...") })
        precondition(automatic.messageText == menuTitles[1])
        precondition(automatic.accessoryView === checkbox && automatic.buttons.count == 2)
        about.verifyLayout(expectedVersion: controller.version)
        guard !about.window.hidesOnDeactivate else {
            print("FAIL: About closes/hides on accessory app deactivation (NSPanel default).")
            exit(3)
        }
        guard about.window.collectionBehavior.contains(.moveToActiveSpace) else {
            print("FAIL: About does not follow the current desktop space.")
            exit(3)
        }
        about.verifyPresentation()
        print("Release settings: three titles, automatic-check preference, centered About name/version/icon OK; configured=\(controller.configured)")
    }
    static func renderAbout(to folder: String) {
        let controller = StudioUpdateController { _ in }
        let panel = controller.makeAboutPanel()
        panel.verifyLayout(expectedVersion: controller.version)
        panel.render(to: URL(fileURLWithPath: folder).appendingPathComponent("about.png"))
    }
    #endif

    private func message(_ title: String, _ detail: String, link: URL? = nil, button: String? = nil) {
        present {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = detail
            if let button { alert.addButton(withTitle: button) }
            alert.addButton(withTitle: StudioL10n.t("关闭", "Close"))
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn, let link { NSWorkspace.shared.open(link) }
        }
    }
}
