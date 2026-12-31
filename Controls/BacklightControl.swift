import AppIntents
import AppKit
import SwiftUI
import WidgetKit

// The Control Center control (macOS 26 and later): one switch for the logo, which can also be placed in
// the menu bar. It runs in this sandboxed extension, which can't touch the logo, so it asks the running
// GlowLogoStudio over `ControlLink` (Sources/LogoLightCore/ControlLink.swift, compiled in too).
// scripts/build-studio-controls.sh builds the extension into the GlowLogoStudio app bundle.

@main
struct LogoLightControls: WidgetBundle {
    var body: some Widget {
        BacklightControl()
        EffectCycleControl()
        BrightnessStepControl()
    }
}

// MARK: - Backlight

struct BacklightControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ControlLink.kind, provider: BacklightValue()) { isOn in
            ControlWidgetToggle(isOn: isOn, action: SetBacklightIntent()) {
                Label("GlowLogoStudio", systemImage: isOn ? "lightbulb.fill" : "lightbulb.slash")
            }
            .tint(.blue)
        }
        .displayName("GlowLogoStudio")
        .description("Turns the logo on the back of the lid on or off.")
    }
}

/// What the switch shows: the app's switch, or while the app isn't running, what it showed last.
struct BacklightValue: ControlValueProvider {
    var previewValue: Bool { true }

    func currentValue() async throws -> Bool {
        // The logo is lit unless something turned it off.
        await ContainingApp.currentState()?.isOn ?? true
    }
}

struct SetBacklightIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Turn GlowLogoStudio On or Off"
    static let description = IntentDescription("Turns the logo on the back of the lid on or off, through GlowLogoStudio.")

    @Parameter(title: "GlowLogoStudio")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        // GlowLogoStudio drops a change it can't take yet (it's waiting for a password or `sudo`), and
        // answers with the switch as it is.
        guard try await ContainingApp.ask(value ? .turnOn : .turnOff).isOn == value else { throw ControlError.busy }
        return .result()
    }
}

// MARK: - Main brightness and manual effect

struct QuickStateValue: ControlValueProvider {
    var previewValue: ControlLink.Details { .init(agentEnabled: false, brightness: 50, mode: .breathe) }
    func currentValue() async throws -> ControlLink.Details {
        await ContainingApp.currentState()?.details ?? previewValue
    }
}

struct BrightnessStepControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ControlLink.brightnessKind, provider: QuickStateValue()) { value in
            ControlWidgetButton(action: NextBrightnessIntent()) {
                Label {
                    if value.powerBrightnessLocked {
                        Text(verbatim: String(localized: "Smart power") + " \(value.brightness)%")
                    } else if value.agentBrightnessLocked {
                        Text("AI agent")
                    } else if value.followsBattery {
                        Text(verbatim: String(localized: "Battery") + " \(value.brightness)%")
                    } else {
                        Text("\(value.brightness)%")
                    }
                } icon: {
                    Image(systemName: (value.agentBrightnessLocked || value.powerBrightnessLocked) ? "lock.fill" : (value.followsBattery ? "battery.75percent" : "sun.max.fill"))
                }
            }
            .tint(.orange)
        }
        .displayName("GlowLogoStudio brightness")
        .description("Cycle 10%, 25%, 50%, 75%, 100%, then current battery level. AI-controlled or power-managed brightness is locked.")
    }
}
struct NextBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Cycle logo brightness"
    static let description = IntentDescription("Change the brightness preset or follow battery level without switching the logo on.")
    init() {}
    func perform() async throws -> some IntentResult {
        _ = try await ContainingApp.ask(.nextBrightnessPower)
        return .result()
    }
}

struct EffectCycleControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ControlLink.effectKind, provider: QuickStateValue()) { value in
            ControlWidgetButton(action: NextEffectIntent()) {
                Label {
                    Text(value.mode.localizedTitle)
                } icon: {
                    Image(systemName: value.mode.symbol)
                }
            }
            .tint(.purple)
        }
        .displayName("GlowLogoStudio lighting mode")
        .description("Cycle Steady, Breathe, Pulse, Heartbeat, Double Flash, Lighthouse, Candle and AI agent. Sound and Morse are available in the app.")
    }
}
struct NextEffectIntent: AppIntent {
    static let title: LocalizedStringResource = "Cycle logo lighting mode"
    static let description = IntentDescription("Choose the next lighting mode without requesting audio permission.")
    init() {}
    func perform() async throws -> some IntentResult {
        _ = try await ContainingApp.ask(.nextMode)
        return .result()
    }
}

private extension ControlLink.Mode {
    var localizedTitle: LocalizedStringResource {
        switch self {
        case .steady: "Steady"
        case .breathe: "Breathe"
        case .pulse: "Pulse"
        case .heartbeat: "Heartbeat"
        case .doubleFlash: "Double Flash"
        case .lighthouse: "Lighthouse"
        case .candle: "Candle"
        case .sound: "Sound"
        case .agent: "AI agent"
        case .morse: "Morse code"
        }
    }
    var symbol: String {
        switch self {
        case .steady: "lightbulb.fill"
        case .breathe: "wind"
        case .pulse: "waveform"
        case .heartbeat: "heart.fill"
        case .doubleFlash: "bolt.fill"
        case .lighthouse: "sun.horizon.fill"
        case .candle: "flame.fill"
        case .sound: "music.note"
        case .agent: "sparkles"
        case .morse: "textformat.abc"
        }
    }
}

// MARK: - Talking to GlowLogoStudio

enum ControlError: Error, CustomLocalizedStringResourceConvertible {
    case notResponding
    case busy
    case unavailable
    case needsUpdate
    case aiBrightness
    case powerBrightness

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notResponding: "GlowLogoStudio did not respond. Open GlowLogoStudio and try again."
        case .busy: "GlowLogoStudio is busy. Try again in a moment."
        case .unavailable: "This Mac has no illuminated logo."
        case .needsUpdate: "Open the latest GlowLogoStudio version to use this control."
        case .aiBrightness: "AI controls brightness. Switch to another lighting mode to adjust it."
        case .powerBrightness: "Brightness is limited by Smart power or Pause lighting. Open GlowLogoStudio to see the reason and adjust the active setting."
        }
    }
}

/// GlowLogoStudio, the app this extension is inside.
enum ContainingApp {
    /// The extension's bundle ID without `ControlLink.extensionSuffix`.
    static var bundleID: String {
        let id = Bundle.main.bundleIdentifier ?? ""
        return id.hasSuffix(ControlLink.extensionSuffix) ? String(id.dropLast(ControlLink.extensionSuffix.count)) : id
    }

    /// GlowLogoStudio.app, three levels up from GlowLogoStudio.app/Contents/PlugIns/LogoLightControls.appex.
    static var url: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// What GlowLogoStudio says, or while it isn't running, what it said last (`nil` if never).
    static func currentState() async -> ControlLink.State? {
        // Read-only requests can fall back safely if an older host is running.
        if case .answered(let state) = ControlLink.send(.detailsPower, toApp: bundleID, timeout: 0.5) {
            lastKnownState = state
            return state
        }
        if case .answered(let state) = ControlLink.send(.detailsBrightness, toApp: bundleID, timeout: 0.5) {
            lastKnownState = state
            return state
        }
        if case .answered(let state) = ControlLink.send(.detailsExpanded, toApp: bundleID, timeout: 0.5) {
            lastKnownState = state
            return state
        }
        if case .answered(let state) = ControlLink.send(.details, toApp: bundleID, timeout: 0.5) {
            lastKnownState = state
            return state
        }
        if case .answered(let legacy) = ControlLink.send(.state, toApp: bundleID, timeout: 0.5) {
            return remember(legacy)
        }
        return lastKnownState
    }

    /// Sends `request` to GlowLogoStudio and returns its answer. If GlowLogoStudio isn't running, it's opened in
    /// the background first, and the request is sent once it's there (for up to 5 s). A request that
    /// reached GlowLogoStudio but wasn't answered in time isn't sent again: it may still be handled.
    static func ask(_ request: ControlLink.Request) async throws -> ControlLink.State {
        var outcome = ControlLink.send(request, toApp: bundleID)
        if outcome == .notRunning {
            let deadline = ContinuousClock.now + .seconds(5)
            await open()
            while outcome == .notRunning, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(100))
                outcome = ControlLink.send(request, toApp: bundleID)
            }
        }
        switch outcome {
        case .answered(let state):
            guard state.isAvailable else { throw ControlError.unavailable }
            if request.usesDetails {
                guard let details = state.details else { throw ControlError.needsUpdate }
                if !details.accepted && request == .nextBrightnessPower {
                    if details.powerBrightnessLocked { throw ControlError.powerBrightness }
                    if details.agentBrightnessLocked { throw ControlError.aiBrightness }
                }
                guard details.accepted else { throw ControlError.busy }
            }
            return remember(state)
        case .notRunning:
            throw ControlError.notResponding
        case .noAnswer:
            throw ControlError.busy
        }
    }

    /// Main toggle replies deliberately remain legacy. Preserve the cached
    /// details for the other controls rather than erasing them with a 2-byte reply.
    private static func remember(_ state: ControlLink.State) -> ControlLink.State {
        var combined = state
        if combined.details == nil { combined.details = lastKnownState?.details }
        lastKnownState = combined
        return combined
    }

    /// What GlowLogoStudio last said, kept in the extension's own defaults for when it isn't running.
    private static var lastKnownState: ControlLink.State? {
        get { (UserDefaults.standard.data(forKey: "LastKnownState")).flatMap(ControlLink.State.init(data:)) }
        set { UserDefaults.standard.set(newValue?.data, forKey: "LastKnownState") }
    }

    /// Opens GlowLogoStudio without bringing it to the front, and returns once it has launched (or failed to).
    private static func open() async {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in
                continuation.resume()
            }
        }
    }
}
