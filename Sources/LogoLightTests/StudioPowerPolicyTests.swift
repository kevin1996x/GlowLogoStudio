import Foundation
import LogoLightCore

@MainActor
func studioPowerPolicyTests(_ t: TestHarness) {
    func run(_ settings: StudioPowerSettings, minute: Int = 23 * 60, charge: Double? = 0.10,
             plugged: Bool? = false, locked: Bool = false, paused: Bool = false) -> StudioPowerDecision {
        StudioPowerPolicy.evaluate(settings: settings, minuteOfDay: minute, batteryCharge: charge,
                                   isPluggedIn: plugged, screenLocked: locked, temporarilyPaused: paused)
    }
    t.test("smart power policy is opt-in and leaves light untouched") {
        t.expectEqual(run(StudioPowerSettings(), locked: true), .normal)
    }
    t.test("quiet hours cross midnight with inclusive start and exclusive end") {
        let start = 22 * 60, end = 7 * 60
        t.expect(!StudioPowerPolicy.isQuietTime(minuteOfDay: start - 1, start: start, end: end))
        t.expect(StudioPowerPolicy.isQuietTime(minuteOfDay: start, start: start, end: end))
        t.expect(StudioPowerPolicy.isQuietTime(minuteOfDay: 0, start: start, end: end))
        t.expect(StudioPowerPolicy.isQuietTime(minuteOfDay: end - 1, start: start, end: end))
        t.expect(!StudioPowerPolicy.isQuietTime(minuteOfDay: end, start: start, end: end))
    }
    t.test("quiet hours support daytime schedules and equal times disable") {
        t.expect(StudioPowerPolicy.isQuietTime(minuteOfDay: 12 * 60, start: 10 * 60, end: 15 * 60))
        t.expect(!StudioPowerPolicy.isQuietTime(minuteOfDay: 21 * 60, start: 10 * 60, end: 15 * 60))
        t.expect(!StudioPowerPolicy.isQuietTime(minuteOfDay: 0, start: 0, end: 0))
        t.expect(!StudioPowerPolicy.isQuietTime(minuteOfDay: -1, start: 0, end: 60))
    }
    t.test("quiet hours cap brightness without suppression") {
        var settings = StudioPowerSettings()
        settings.nightEnabled = true
        settings.nightBrightnessCeiling = 0.35
        t.expectEqual(run(settings), .init(brightnessCeiling: 0.35, reason: .quietHours))
        t.expectEqual(run(settings, minute: 12 * 60), .normal)
    }
    t.test("low battery suppresses only when unplugged, including threshold") {
        var settings = StudioPowerSettings()
        settings.lowBatteryEnabled = true
        let dark = StudioPowerDecision(brightnessCeiling: 0, suppressLighting: true, reason: .lowBattery)
        t.expectEqual(run(settings), dark)
        t.expectEqual(run(settings, charge: 0.20), dark)
        t.expectEqual(run(settings, charge: 0.21), .normal)
        t.expectEqual(run(settings, plugged: true), .normal)
        t.expectEqual(run(settings, plugged: nil), .normal)
        t.expectEqual(run(settings, charge: nil), .normal)
        t.expectEqual(run(settings, charge: -.infinity), .normal)
        t.expectEqual(run(settings, charge: -0.01), .normal)
    }
    t.test("lock overrides low battery; unlock and plug in restore quiet-hour limit") {
        var settings = StudioPowerSettings()
        settings.pauseWhenLocked = true
        settings.lowBatteryEnabled = true
        settings.nightEnabled = true
        t.expectEqual(run(settings, locked: true), .init(brightnessCeiling: 0, suppressLighting: true, reason: .locked))
        t.expectEqual(run(settings), .init(brightnessCeiling: 0, suppressLighting: true, reason: .lowBattery))
        t.expectEqual(run(settings, plugged: true), .init(brightnessCeiling: 0.25, reason: .quietHours))
        t.expectEqual(run(settings, minute: 12 * 60, plugged: true), .normal)
    }
    t.test("battery cap applies only on known battery power and composes with quiet hours") {
        var settings = StudioPowerSettings()
        settings.batteryCapEnabled = true
        settings.batteryBrightnessCeiling = 0.4
        t.expectEqual(run(settings), .init(brightnessCeiling: 0.4, reason: .batteryCap))
        t.expectEqual(run(settings, plugged: true), .normal)
        t.expectEqual(run(settings, plugged: nil), .normal)
        settings.nightEnabled = true
        t.expectEqual(run(settings), .init(brightnessCeiling: 0.25, reason: .quietHours))
        settings.batteryBrightnessCeiling = 0.1
        t.expectEqual(run(settings), .init(brightnessCeiling: 0.1, reason: .batteryCap))
        settings.lowBatteryEnabled = true
        t.expectEqual(run(settings).reason, .lowBattery)
    }
    t.test("timed pause wins and resume re-evaluates all other restrictions") {
        var settings = StudioPowerSettings()
        settings.pauseWhenLocked = true
        settings.batteryCapEnabled = true
        t.expectEqual(run(settings, locked: true, paused: true), .init(brightnessCeiling: 0, suppressLighting: true, reason: .timedPause))
        t.expectEqual(run(settings, locked: true).reason, .locked)
        t.expectEqual(run(settings).reason, .batteryCap)
    }
    t.test("0.4.0 power preferences migrate with new battery cap off") {
        let old = Data("""
        {"nightEnabled":true,"nightStartMinute":1200,"nightEndMinute":360,"nightBrightnessCeiling":0.3,"lowBatteryEnabled":true,"lowBatteryThreshold":0.15,"pauseWhenLocked":true}
        """.utf8)
        let settings = try JSONDecoder().decode(StudioPowerSettings.self, from: old)
        t.expect(settings.nightEnabled && settings.lowBatteryEnabled && settings.pauseWhenLocked)
        t.expectEqual(settings.nightStartMinute, 1200)
        t.expectEqual(settings.nightBrightnessCeiling, 0.3)
        t.expectEqual(settings.lowBatteryThreshold, 0.15)
        t.expect(!settings.batteryCapEnabled)
        t.expectEqual(settings.batteryBrightnessCeiling, 0.5)
        t.expectEqual(try JSONDecoder().decode(StudioPowerSettings.self, from: JSONEncoder().encode(settings)), settings)
    }
    t.test("timed pause expires at deadline, cancellation and replacement are safe") {
        let start = Date(timeIntervalSince1970: 1000)
        var pause = StudioTimedPause()
        t.expect(!pause.refresh(at: start))
        t.expect(!pause.start(minutes: -1, now: start))
        t.expect(pause.start(minutes: 10, now: start))
        t.expectEqual(pause.remainingMinutes(at: start), 10)
        t.expectEqual(pause.remainingMinutes(at: start.addingTimeInterval(599)), 1)
        t.expect(!pause.refresh(at: start.addingTimeInterval(600)))
        t.expectEqual(pause.deadline, nil)
        t.expect(pause.start(minutes: 30, now: start))
        t.expect(pause.start(minutes: 60, now: start.addingTimeInterval(60)))
        t.expectEqual(pause.remainingMinutes(at: start.addingTimeInterval(60)), 60)
        pause.cancel()
        t.expect(!pause.refresh(at: start))
    }
    t.test("custom pause accepts whole minutes 1 through 1440 and rejects invalid inputs") {
        let now = Date(timeIntervalSince1970: 1000)
        var pause = StudioTimedPause()
        for value in [1, 17, 121, 1440] {
            t.expectEqual(StudioTimedPause.parseMinutes(" \(value) "), value)
            t.expect(pause.start(minutes: value, now: now))
            t.expectEqual(pause.remainingMinutes(at: now), value)
        }
        for text in ["", "0", "-3", "+5", "1.5", "2e2", "1441", "99999999999999999999", "abc"] {
            t.expectEqual(StudioTimedPause.parseMinutes(text), nil)
        }
        t.expect(!pause.start(minutes: 1441, now: now))
        t.expectEqual(pause.remainingMinutes(at: now), 1440)
        t.expectEqual(pause.remainingMinutes(at: now.addingTimeInterval(-3600)), 1440)
        t.expectEqual(pause.remainingMinutes(at: now.addingTimeInterval(86399)), 1)
        t.expect(!pause.refresh(at: now.addingTimeInterval(86400)))
    }
    t.test("power settings roundtrip and sanitize invalid preferences") {
        var settings = StudioPowerSettings()
        settings.nightEnabled = true
        settings.nightStartMinute = -5
        settings.nightEndMinute = 2000
        settings.lowBatteryThreshold = 1.5
        settings.nightBrightnessCeiling = -0.5
        let normalized = settings.normalized
        t.expectEqual(normalized.nightStartMinute, 0)
        t.expectEqual(normalized.nightEndMinute, 1439)
        t.expectEqual(normalized.lowBatteryThreshold, 0.5)
        t.expectEqual(normalized.nightBrightnessCeiling, 0.05)
        t.expectEqual(try JSONDecoder().decode(StudioPowerSettings.self, from: JSONEncoder().encode(normalized)), normalized)
    }
}
