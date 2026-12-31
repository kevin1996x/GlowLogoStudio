import AppKit
import LogoLightCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Draws the control panel to PNGs and quits, without touching the logo (debug builds only).
        if ProcessInfo.processInfo.environment["LOGOSTUDIO_COMPACT_SMOKE"] != nil {
            let panel = ControlPanel()
            panel.update(PanelState(status: LogoStatus(isSupported: true, setting: .on, source: .daemon,
                isLit: true, outputLevel: 0.5), canControlDirectly: true, effect: .breathe, brightness: 0.65))
            panel.updateAgentStatus(enabled: false, subtitle: "", canToggle: true)
            panel.smokeTest()
            StudioUpdateController.smokeTest()
            StatusItemController.smokeMoreMenu()
            StatusItemController.smokeSpeedMenu(state: PanelState(status: LogoStatus(isSupported: true, setting: .on, source: .daemon,
                isLit: true, outputLevel: 0.5), canControlDirectly: true, effect: .breathe, brightness: 0.6))
            StudioMorseDialog.smokeTest(state: PanelState(status: LogoStatus(isSupported: true, setting: .on,
                source: .daemon, isLit: true, outputLevel: 0.5), canControlDirectly: true, effect: .none, brightness: 0.8))
            NSApp.terminate(nil)
            return
        }
        if ProcessInfo.processInfo.environment["LOGOSTUDIO_AGENT_SETTINGS_SMOKE"] != nil {
            StudioAgentPreferences.smokeTest()
            NSApp.terminate(nil)
            return
        }
        if ProcessInfo.processInfo.environment["LOGOSTUDIO_SETTINGS_PREVIEW"] != nil {
            StudioAgentPreferences.show(StudioAgentSettings())
            StudioPowerMonitor { _ in }.showSettings()
            StudioSoundSettings.show {}
            NSApp.terminate(nil)
            return
        }
        if let folder = ProcessInfo.processInfo.environment["LOGOSTUDIO_RENDER_AGENT_DIALOG"] {
            StudioAgentPreferences.renderPreview(to: folder)
            NSApp.terminate(nil)
            return
        }
        if let folder = ProcessInfo.processInfo.environment["LOGOSTUDIO_RENDER_ABOUT"] {
            StudioUpdateController.renderAbout(to: folder)
            NSApp.terminate(nil)
            return
        }
        if let folder = ProcessInfo.processInfo.environment["LOGOSTUDIO_RENDER_MORSE_DIALOG"] {
            StudioMorseDialog.renderPreview(to: folder)
            NSApp.terminate(nil)
            return
        }
        if let folder = ProcessInfo.processInfo.environment["LOGOLIGHT_RENDER_PANEL"] {
            PanelRenderer.render(to: folder)
            NSApp.terminate(nil)
            return
        }
        #endif

        var makeController: @MainActor () -> LogoController = { LogoController.live(permitPrivilegedFallback: false) }
        #if DEBUG
        // A pretend logo, shown in the menu's live view, for Macs without one (debug builds only).
        if ProcessInfo.processInfo.environment["LOGOLIGHT_SIMULATE"] != nil { makeController = { LogoController.simulated() } }
        #endif
        statusItemController = StatusItemController(controller: makeController())

        #if DEBUG
        // Opens the menu on launch, for checking the UI without clicking (debug builds only).
        if ProcessInfo.processInfo.environment["LOGOLIGHT_OPEN_MENU"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.statusItemController?.openMenu()
            }
        }
        #endif
    }

    /// Finder/Spotlight reopening is the recovery path when the menu item is intentionally hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if statusItemController?.restoreMenuBarIconIfHidden() == true { return false }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusItemController?.prepareToQuit()
    }
}
