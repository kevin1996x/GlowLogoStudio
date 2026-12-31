import Foundation

/// What the menu shows: the menu bar icon, and the control panel with which of its parts can be used.
///
/// It's worked out from the logo's status and the user's choices, so the rules can be tested without
/// AppKit.
public struct PanelState: Equatable, Sendable {
    /// Whether this Mac has the illuminated logo.
    public var isSupported: Bool
    /// Whether the logo switch shows on: the setting asked for while a switch is under way, otherwise
    /// the current one. An unknown setting counts as on.
    public var isOn: Bool
    /// Waiting for a password or `sudo` (the fallback path, which can't take another change meanwhile).
    public var isBusy: Bool
    /// Whether the brightness and the effects are shown. They need direct control.
    public var showsAdjustments: Bool
    /// Whether the Sound effect is among them: the sound can be heard on this Mac (macOS 14.2 or later).
    public var showsSound: Bool
    public var effect: LogoEffect
    /// Brightness before smart-power restrictions: manual, battery-follow, or AI peak.
    public var brightness: Double
    public var powerDecision: StudioPowerDecision
    public var animationSpeed: Double
    public var displayBrightness: Double { powerDecision.limitedBrightness(brightness) }
    public var powerBrightnessLocked: Bool { powerDecision.managesBrightness }
    public var brightnessOwned: Bool { agentBrightnessLocked || powerBrightnessLocked }
    /// Whether the brightness follows the battery's charge (the Battery switch).
    public var followsBattery: Bool
    /// AI has a configured brightness override; keep manual brightness choices unchanged.
    public var agentBrightnessLocked: Bool
    /// AI temporarily takes over the charging effect, independent of brightness ownership.
    public var agentModeActive: Bool
    /// Saved charging-breathing preference, even while AI temporarily suspends it.
    public var breathesWhileCharging: Bool
    /// The Morse message being sent, if any.
    public var morse: MorseMessage?
    /// Whether Morse code repeats until it's stopped (the loop switch).
    public var morseLoops: Bool
    /// The only text in the panel: why everything is disabled, on a Mac without the logo.
    public var message: String?
    /// The menu bar icon (an SF Symbols name), and what it means.
    public var symbolName: String
    public var symbolDescription: String

    /// `requested` is the setting asked for while a switch is under way, which the panel and the icon show
    /// straight away, so the rest of the panel follows the switch at once instead of when the fade ends.
    public init(status: LogoStatus, requested: LogoIllumination? = nil, canControlDirectly: Bool,
                canFollowSound: Bool = true, effect: LogoEffect, brightness: Double, followsBattery: Bool = false,
                breathesWhileCharging: Bool = false, isBusy: Bool = false, morse: MorseMessage? = nil,
                morseLoops: Bool = false, agentBrightnessLocked: Bool = false, agentModeActive: Bool = false,
                powerDecision: StudioPowerDecision = .normal, animationSpeed: Double = 1) {
        let setting = requested ?? status.setting
        isSupported = status.isSupported
        isOn = status.isSupported && setting != .off
        self.isBusy = isBusy
        showsAdjustments = status.isSupported && canControlDirectly
        showsSound = showsAdjustments && canFollowSound
        self.effect = effect
        self.brightness = brightness
        self.powerDecision = powerDecision
        self.animationSpeed = animationSpeed.isFinite ? min(max(animationSpeed, 0.5), 2) : 1
        self.followsBattery = followsBattery
        self.agentBrightnessLocked = agentBrightnessLocked
        self.agentModeActive = agentModeActive
        self.breathesWhileCharging = breathesWhileCharging
        self.morse = canControlDirectly ? morse : nil
        self.morseLoops = morseLoops
        message = status.isSupported ? nil : "Needs a MacBook Pro with PROLED XDR Display"
        (symbolName, symbolDescription) = switch (status.isSupported, setting) {
        case (false, _): ("lightbulb.slash", "No illuminated logo on this Mac")
        case (true, .off): ("lightbulb.slash", "Logo illumination off")
        case (true, .on): ("lightbulb.fill", "Logo illumination on")
        case (true, nil): ("lightbulb", "Logo illumination unknown")
        }
    }

    /// Whether the logo switch takes clicks. It looks disabled otherwise.
    public var canSwitch: Bool { isSupported && !isBusy }

    /// Whether the brightness, the Battery and Charging switches and the effects can be changed: only
    /// while the logo is (or is being turned) on. Otherwise they're greyed out, and keep their values for
    /// when it's back on.
    public var canAdjust: Bool { showsAdjustments && isOn }

    /// Whether the brightness slider can be moved: as for the rest, and not while the battery sets the
    /// brightness. It's greyed out then, showing the charge.
    public var canChooseBrightnessSource: Bool { canAdjust && !isBusy && !brightnessOwned }
    /// AI uses independent state-specific presets; sound responds to audio rather than manual speed.
    public var usesManualAnimationSpeed: Bool { !agentModeActive && effect != .sound }
    public var canChangeAnimationSpeed: Bool { showsAdjustments && !isBusy && usesManualAnimationSpeed }
    public var canChangeBrightness: Bool { canChooseBrightnessSource && !followsBattery }
    public var canChangeCharging: Bool { canAdjust && !isBusy && !agentModeActive && !agentBrightnessLocked }

    /// Whether a Morse message is being sent, so the play button shows stop.
    public var isSendingMorse: Bool { morse != nil }
}
