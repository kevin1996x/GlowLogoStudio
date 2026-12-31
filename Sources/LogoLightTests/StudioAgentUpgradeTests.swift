import Foundation
import LogoLightCore

@MainActor
func studioAgentUpgradeTests(_ t: TestHarness) {
    t.test("studio AI defaults preserve the original state mapping") {
        let settings = StudioAgentSettings()
        t.expectEqual(StudioAgentState.allCases.map { settings.appearance($0).light.effect }, StudioAgentState.allCases.map(\.effect))
        t.expectEqual(settings.completionDuration, 10)
    }
    t.test("studio AI preferences round-trip and normalize values") {
        var settings = StudioAgentSettings(completionSeconds: 500)
        settings.setAppearance(.init(light: .off, brightness: -1, speed: 3), for: .idle)
        let decoded = try JSONDecoder().decode(StudioAgentSettings.self, from: JSONEncoder().encode(settings))
        t.expectEqual(decoded.appearance(.idle), .init(light: .off, brightness: 0, speed: 2))
        t.expect(decoded.appearance(.idle).suppressLighting)
        t.expectEqual(decoded.completionDuration, 60)
    }
    t.test("studio AI completion duration is configurable; priority remains unchanged") {
        let done = StudioAgentSignal(state: .done, timestamp: 0)
        t.expectEqual(StudioAgentSignal.resolve([done], now: 20, completionDuration: 30), .done)
        t.expectEqual(StudioAgentSignal.resolve([done], now: 20, completionDuration: 5), .idle)
        t.expectEqual(StudioAgentSignal.resolve([done, .init(state: .waiting, timestamp: 15)], now: 20, completionDuration: 30), .waiting)
    }
    t.test("AI 0.2.0 settings without battery key migrate without losing choices") {
        let old = Data(#"{"light":"pulse","brightness":0.35,"speed":1.5}"#.utf8)
        let decoded = try JSONDecoder().decode(StudioAgentAppearance.self, from: old)
        t.expectEqual(decoded, .init(light: .pulse, brightness: 0.35, speed: 1.5))
        let new = StudioAgentAppearance(light: .breathe, followsBattery: true)
        t.expectEqual(try JSONDecoder().decode(StudioAgentAppearance.self, from: JSONEncoder().encode(new)), new)
    }
    t.test("battery-follow brightness uses charge ceiling and avoids double scaling") {
        let a = StudioAgentAppearance(light: .steady, brightness: 0, followsBattery: true)
        t.expect(!a.suppressLighting)
        t.expectEqual(a.lightingOverride(batteryCharge: 0.6).brightness(1), 0.6)
        t.expectEqual(a.lightingOverride(batteryCharge: 0.6).brightness(0.6), 0.6)
        t.expectEqual(a.lightingOverride(batteryCharge: 0.6).brightness(0.35), 0.35)
        t.expectEqual(a.lightingOverride(batteryCharge: nil).brightness(0.9), 0.9)
        t.expectEqual(a.lightingOverride(batteryCharge: .nan).brightness(0.9), 0.9)
        t.expect(a.lightingOverride(batteryCharge: 0).isSuppressed)
        t.expectEqual(a.lightingOverride(batteryCharge: 0.6, power: .init(brightnessCeiling: 0.25)).brightness(1), 0.25)
        t.expect(a.lightingOverride(batteryCharge: 0.6, power: .init(suppressLighting: true)).isSuppressed)
    }
    t.test("screen previews show the selected brightness, battery cap and animation duration") {
        let steady = StudioAgentAppearance(light: .steady, followsBattery: true)
        t.expectEqual(steady.previewGlow(elapsed: 0, base: 0.9, batteryCharge: 0.42), 0.42)
        t.expectEqual(StudioAgentAppearance(light: .off).previewGlow(elapsed: 0, base: 1, batteryCharge: nil), 0)
        let slow = StudioAgentAppearance(light: .breathe, brightness: 0.4, speed: 0.5)
        t.expect(slow.previewDuration >= 12.6)
        t.expectEqual(slow.previewGlow(elapsed: 0, base: 1, batteryCharge: nil), 0.4)
        t.expectEqual(slow.previewGlow(elapsed: 4, base: 1, batteryCharge: nil), 0)
        t.expect(slow.previewGlow(elapsed: 8, base: 1, batteryCharge: nil) > 0)
    }
    t.test("studio temporary overrides preserve base brightness and apply ceilings") {
        let settings = StudioLightingOverride(brightnessScale: 0.5, speed: 2, brightnessCeiling: 0.2)
        t.expectEqual(settings.brightness(0.8), 0.2)
        t.expectEqual(settings.steps([FadeStep(lit: true, fade: 2, hold: 1)]), [FadeStep(lit: true, fade: 1, hold: 0.5)])
        t.expectEqual(StudioLightingOverride(suppressLighting: true).brightness(1), 0)
        t.expectEqual(StudioLightingOverride().brightness(0.8), 0.8)
    }
}

@MainActor
func studioLightingIntegrationTests(_ t: TestHarness) async {
    await t.test("temporary darkening preserves the system switch, base brightness and restores") {
        let f = Fixture(direct: true, timeDriven: true)
        f.controller.setBrightness(0.5)
        for _ in 0..<1000 { await Task.yield() }
        f.controller.setStudioLighting(.init(suppressLighting: true))
        for _ in 0..<1000 { await Task.yield() }
        t.expectEqual(f.daemon.mode, 2)
        t.expectEqual(f.controller.brightness, 0.5)
        t.expect(f.daemon.level < 0.02, "suppressed at \(f.daemon.level)")
        t.expect(!f.controller.animator!.isPlaying)
        f.controller.setStudioLighting(.init())
        for _ in 0..<1000 { await Task.yield() }
        t.expect(abs(f.daemon.level - 0.265) < 0.05, "restored at \(f.daemon.level)")
    }
    await t.test("changing AI and power state never turns on a manually disabled logo") {
        let f = Fixture(backlightMode: 0, direct: true)
        f.controller.setStudioLighting(.init(brightnessScale: 0.5), effect: .pulse)
        f.controller.setStudioLighting(.init(suppressLighting: true))
        f.controller.setStudioLighting(.init())
        for _ in 0..<100 { await Task.yield() }
        t.expectEqual(f.daemon.mode, 0)
        t.expect(f.daemon.log.isEmpty)
        t.expectEqual(f.controller.effect, .pulse)
    }
    await t.test("preview changes active animation but not the selected effect; clearing restores it") {
        let f = Fixture(direct: true)
        f.controller.setEffect(.pulse)
        let appearance = StudioAgentAppearance(light: .breathe, brightness: 0.5, speed: 2)
        f.controller.setStudioLighting(appearance.lightingOverride(batteryCharge: nil, preview: true))
        t.expectEqual(f.controller.effect, .pulse)
        t.expectEqual(f.controller.animator!.activeEffect, .breathe)
        f.controller.setStudioLighting(.init(), effect: .heartbeat)
        t.expectEqual(f.controller.effect, .heartbeat)
        t.expectEqual(f.controller.animator!.activeEffect, .heartbeat)
        f.controller.animator?.pause()
    }
    await t.test("preview never powers on a manually disabled logo") {
        let f = Fixture(backlightMode: 0, direct: true)
        f.controller.setStudioLighting(StudioAgentAppearance(light: .heartbeat).lightingOverride(batteryCharge: 0.5, preview: true))
        f.controller.setStudioLighting(.init())
        t.expectEqual(f.daemon.mode, 0)
        t.expect(f.daemon.log.isEmpty)
    }
    await t.test("suppression stops audio input until the policy permits playback again") {
        let f = Fixture(direct: true)
        f.controller.setStudioLighting(.init(), effect: .sound)
        for _ in 0..<100 { await Task.yield() }
        t.expect(f.controller.animator!.isPlaying)
        f.controller.setStudioLighting(.init(suppressLighting: true))
        for _ in 0..<100 { await Task.yield() }
        t.expect(!f.controller.animator!.isPlaying)
        t.expectEqual(f.controller.effect, .sound)
        f.controller.setStudioLighting(.init())
        for _ in 0..<100 { await Task.yield() }
        t.expect(f.controller.animator!.isPlaying)
        f.controller.animator?.pause()
    }
}
