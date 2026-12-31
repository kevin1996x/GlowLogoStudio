import Foundation
import LogoLightCore

@MainActor
func panelStateTests(_ t: TestHarness) {
    print("\nMenu panel")

    func status(_ setting: LogoIllumination?, isSupported: Bool = true) -> LogoStatus {
        LogoStatus(isSupported: isSupported, setting: setting, source: .daemon, isLit: setting == .on, outputLevel: 0.2)
    }

    t.test("with the logo on, the brightness and effects can be changed") {
        let state = PanelState(status: status(.on), canControlDirectly: true, effect: .pulse, brightness: 0.4)
        t.expect(state.isOn)
        t.expect(state.showsAdjustments)
        t.expect(state.canAdjust)
        t.expectEqual(state.effect, .pulse)
        t.expectEqual(state.brightness, 0.4)
        t.expectEqual(state.symbolName, "lightbulb.fill")
    }

    t.test("the Sound effect shows only where the sound can be heard, with the other adjustments") {
        t.expect(PanelState(status: status(.on), canControlDirectly: true, effect: .none, brightness: 1).showsSound)
        t.expect(!PanelState(status: status(.on), canControlDirectly: true, canFollowSound: false, effect: .none,
                             brightness: 1).showsSound)
        t.expect(!PanelState(status: status(.on), canControlDirectly: false, effect: .none, brightness: 1).showsSound)
        t.expect(!PanelState(status: status(.on, isSupported: false), canControlDirectly: true, effect: .none,
                             brightness: 1).showsSound)
    }

    t.test("with the logo off, they're greyed out but keep the chosen effect and brightness") {
        let state = PanelState(status: status(.off), canControlDirectly: true, effect: .breathe, brightness: 0.3)
        t.expect(!state.isOn)
        t.expect(state.showsAdjustments, "still shown")
        t.expect(!state.canAdjust, "greyed out")
        t.expectEqual(state.effect, .breathe)
        t.expectEqual(state.brightness, 0.3)
        t.expectEqual(state.symbolName, "lightbulb.slash")
    }

    t.test("an unknown setting counts as on") {
        let state = PanelState(status: status(nil), canControlDirectly: true, effect: .none, brightness: 1)
        t.expect(state.isOn)
        t.expect(state.canAdjust)
        t.expectEqual(state.symbolName, "lightbulb")
    }

    t.test("following the battery greys out only the slider, which shows the charge") {
        let state = PanelState(status: status(.on), canControlDirectly: true, effect: .pulse, brightness: 0.6,
                               followsBattery: true)
        t.expect(state.followsBattery)
        t.expect(state.canAdjust, "the Battery switch and the effects still work")
        t.expect(!state.canChangeBrightness)
        t.expectEqual(state.brightness, 0.6)
        let off = PanelState(status: status(.off), canControlDirectly: true, effect: .pulse, brightness: 0.6,
                             followsBattery: true)
        t.expect(!off.canAdjust)
        t.expect(!off.canChangeBrightness)
        let chosen = PanelState(status: status(.on), canControlDirectly: true, effect: .none, brightness: 0.6)
        t.expect(chosen.canChangeBrightness)
    }

    t.test("AI brightness ownership disables only manual brightness controls") {
        var active = PanelState(status: status(.on), canControlDirectly: true, effect: .pulse, brightness: 0.3,
                                followsBattery: true, agentBrightnessLocked: true)
        t.expect(!active.canChangeBrightness)
        t.expect(!active.canChooseBrightnessSource)
        t.expect(active.canAdjust, "mode selection must stay available")
        active.agentBrightnessLocked = false
        t.expect(active.canChooseBrightnessSource)
        t.expect(!active.canChangeBrightness, "battery still owns the slider")
        active.followsBattery = false
        t.expect(active.canChangeBrightness)
    }

    t.test("only customized AI brightness takes ownership across all four states") {
        var settings = StudioAgentSettings()
        t.expect(!settings.controlsBrightness)
        settings.setAppearance(.init(light: .candle, speed: 1.5), for: .working)
        t.expect(!settings.controlsBrightness)
        settings.setAppearance(.init(light: .candle, brightness: 0.5), for: .working)
        t.expect(settings.controlsBrightness)
        settings.setAppearance(.init(light: .candle, followsBattery: true), for: .working)
        t.expect(settings.controlsBrightness)
        settings.setAppearance(.init(light: .off), for: .working)
        t.expect(settings.controlsBrightness)
        settings.setAppearance(.init(light: .steady), for: .working)
        t.expect(!settings.controlsBrightness)
    }

    t.test("the Charging switch shows its setting, greys out with the logo off, and leaves the chosen effect") {
        let on = PanelState(status: status(.on), canControlDirectly: true, effect: .pulse, brightness: 0.6,
                            breathesWhileCharging: true)
        t.expect(on.breathesWhileCharging)
        t.expect(on.canAdjust)
        t.expect(on.canChangeBrightness, "the slider still sets the breathing's peak")
        t.expectEqual(on.effect, .pulse)
        let off = PanelState(status: status(.off), canControlDirectly: true, effect: .pulse, brightness: 0.6,
                             breathesWhileCharging: true)
        t.expect(off.breathesWhileCharging, "keeps its value")
        t.expect(!off.canAdjust)
        t.expect(on != PanelState(status: status(.on), canControlDirectly: true, effect: .pulse, brightness: 0.6))
    }

    t.test("charging setting remains visible but unavailable in AI mode, even without a brightness override") {
        var active = PanelState(status: status(.on), canControlDirectly: true, effect: .pulse, brightness: 0.6,
                                breathesWhileCharging: true, agentModeActive: true)
        t.expect(active.breathesWhileCharging, "saved choice is retained")
        t.expect(!active.canChangeCharging)
        t.expect(active.canChangeBrightness, "default AI brightness is not locked")
        active.agentModeActive = false
        t.expect(active.canChangeCharging)
        active.isBusy = true
        t.expect(!active.canChangeCharging)
        active.isBusy = false
        active.isOn = false
        t.expect(!active.canChangeCharging)
    }

    t.test("smart power caps displayed peak, locks manual brightness and restores saved choices") {
        var state = PanelState(status: status(.on), canControlDirectly: true, effect: .pulse, brightness: 0.8,
                               powerDecision: .init(brightnessCeiling: 0.4, reason: .batteryCap))
        t.expectEqual(state.displayBrightness, 0.4)
        t.expect(!state.canChangeBrightness && !state.canChooseBrightnessSource)
        t.expect(state.canAdjust && state.canChangeAnimationSpeed, "mode and speed stay independently available")
        t.expectEqual(state.brightness, 0.8)
        state.brightness = 0.25
        t.expectEqual(state.displayBrightness, 0.25)
        t.expect(!state.canChangeBrightness, "enabled battery rule is active even below its cap")
        state.powerDecision = .init(brightnessCeiling: 1, reason: .batteryCap)
        t.expect(!state.canChangeBrightness, "a configured 100% cap is still an active rule")
        state.powerDecision = .normal
        t.expect(state.canChangeBrightness)
        t.expectEqual(state.displayBrightness, 0.25)
    }
    t.test("suppression and combined AI/battery ownership preserve logical on and preferences") {
        var state = PanelState(status: status(.on), canControlDirectly: true, effect: .pulse, brightness: 0.3,
                               followsBattery: true, agentBrightnessLocked: true, agentModeActive: true,
                               powerDecision: .init(brightnessCeiling: 0, suppressLighting: true, reason: .lowBattery),
                               animationSpeed: 1.5)
        t.expectEqual(state.displayBrightness, 0)
        t.expect(state.isOn && state.canAdjust && state.followsBattery)
        t.expect(!state.canChangeAnimationSpeed && !state.canChooseBrightnessSource)
        t.expectEqual(state.animationSpeed, 1.5)
        state.powerDecision = .normal
        t.expectEqual(state.displayBrightness, 0.3)
        t.expect(!state.canChangeBrightness, "AI still owns brightness after power restriction ends")
        state.agentModeActive = false
        state.agentBrightnessLocked = false
        t.expect(state.canChangeAnimationSpeed && state.canChooseBrightnessSource && !state.canChangeBrightness)
    }
    t.test("AI always owns animation speed even if default brightness is adjustable") {
        var state = PanelState(status: status(.on), canControlDirectly: true, effect: .breathe, brightness: 0.6,
                               agentModeActive: true, animationSpeed: 0.75)
        t.expect(!state.canChangeAnimationSpeed && state.canChangeBrightness)
        t.expectEqual(state.animationSpeed, 0.75)
        state.agentModeActive = false
        t.expect(state.canChangeAnimationSpeed)
    }

    t.test("sound mode has no manual animation speed and retains the saved speed") {
        var state = PanelState(status: status(.on), canControlDirectly: true, effect: .sound, brightness: 0.6,
                               animationSpeed: 0.75)
        t.expect(!state.canChangeAnimationSpeed)
        t.expect(state.canChangeBrightness && state.canAdjust, "sound remains controllable")
        t.expectEqual(state.animationSpeed, 0.75)
        state.effect = .pulse
        t.expect(state.canChangeAnimationSpeed)
        t.expectEqual(state.animationSpeed, 0.75)
    }
    t.test("speed labels hide arbitrary AI and sound multipliers in both languages") {
        for language in StudioLanguage.allCases {
            let idle = language.animationSpeedTitle(0.75, controlledByAI: true)
            let working = language.animationSpeedTitle(1.5, controlledByAI: true)
            t.expectEqual(idle, working)
            t.expect(!idle.contains("×") && !idle.contains("0.75") && !idle.contains("1.5"))
            let sound = language.animationSpeedTitle(0.75, controlledByAI: false, soundMode: true)
            t.expect(!sound.contains("×") && !sound.contains("0.75"))
            t.expect(sound != idle)
            t.expect(language.animationSpeedTitle(0.75, controlledByAI: false).contains("0.75×"))
        }
    }

    t.test("without direct control, the brightness and effects are hidden") {
        let state = PanelState(status: status(.on), canControlDirectly: false, effect: .heartbeat, brightness: 0.5)
        t.expect(state.isOn)
        t.expect(!state.showsAdjustments)
        t.expect(!state.canAdjust)
    }

    t.test("the switch can be used, unless a password is pending or the Mac has no logo") {
        let ready = PanelState(status: status(.on), canControlDirectly: false, effect: .none, brightness: 1)
        t.expect(ready.canSwitch)
        let waiting = PanelState(status: status(.on), canControlDirectly: false, effect: .none, brightness: 1, isBusy: true)
        t.expect(!waiting.canSwitch)
        t.expect(!PanelState(status: .unsupported, canControlDirectly: true, effect: .none, brightness: 1).canSwitch)
    }

    t.test("turning on shows on at once: the brightness and effects light up before the fade ends") {
        let state = PanelState(status: status(.off), requested: .on, canControlDirectly: true, effect: .pulse,
                               brightness: 1)
        t.expect(state.isOn)
        t.expect(state.canAdjust)
        t.expect(state.canSwitch, "the switch keeps taking flips")
        t.expectEqual(state.symbolName, "lightbulb.fill")
    }

    t.test("turning off shows off at once: the brightness and effects grey out before the fade ends") {
        let state = PanelState(status: status(.on), requested: .off, canControlDirectly: true, effect: .pulse,
                               brightness: 1)
        t.expect(!state.isOn)
        t.expect(!state.canAdjust)
        t.expectEqual(state.effect, .pulse)
        t.expectEqual(state.symbolName, "lightbulb.slash")
    }

    t.test("a Mac without the logo says why, with the logo off and nothing to adjust") {
        let state = PanelState(status: .unsupported, canControlDirectly: true, effect: .pulse, brightness: 1)
        t.expect(!state.isSupported)
        t.expect(!state.isOn)
        t.expect(!state.showsAdjustments)
        t.expectEqual(state.message, "Needs a MacBook Pro with PROLED XDR Display")
        t.expectEqual(state.symbolName, "lightbulb.slash")
        t.expectEqual(state.symbolDescription, "No illuminated logo on this Mac")
    }

    t.test("there's no text in the panel on a Mac with the logo") {
        for setting in [LogoIllumination.on, .off, nil] {
            for direct in [true, false] {
                let state = PanelState(status: status(setting), canControlDirectly: direct, effect: .none, brightness: 1)
                t.expectEqual(state.message, nil)
            }
        }
    }

    t.test("states built from the same inputs are equal, and differ when an input does") {
        let a = PanelState(status: status(.on), canControlDirectly: true, effect: .none, brightness: 0.5)
        t.expectEqual(a, PanelState(status: status(.on), canControlDirectly: true, effect: .none, brightness: 0.5))
        t.expect(a != PanelState(status: status(.on), canControlDirectly: true, effect: .none, brightness: 0.6))
        t.expect(a != PanelState(status: status(.off), canControlDirectly: true, effect: .none, brightness: 0.5))
    }
}
