import Foundation
import LogoLightCore

@MainActor
func studioSoundUpgradeTests(_ t: TestHarness) {
    t.test("sound defaults preserve original volume response and choose system audio") {
        let config = StudioSoundConfiguration.defaults
        t.expectEqual(config.input, .system)
        t.expectEqual(config.mode, .volume)
        t.expectEqual(config.volumeLevel(0.4), 0.4)
        t.expect(StudioSoundConfiguration(sensitivity: 2).volumeLevel(0.4) > 0.4)
        t.expect(StudioSoundConfiguration(sensitivity: 0.5).volumeLevel(0.4) < 0.4)
        t.expectEqual(StudioSoundConfiguration(sensitivity: .nan).sensitivity, 1)
        t.expectEqual(StudioSoundConfiguration(sensitivity: 999).sensitivity, 2)
    }
    t.test("sound settings persist and are isolated in a test defaults suite") {
        let key = "GlowLogoStudioSoundTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: key)!
        defer { defaults.removePersistentDomain(forName: key) }
        t.expectEqual(StudioSoundConfiguration.load(from: defaults), .defaults)
        let config = StudioSoundConfiguration(mode: .beat, input: .microphone, sensitivity: 1.5)
        config.save(to: defaults)
        t.expectEqual(StudioSoundConfiguration.load(from: defaults), config)
    }
    t.test("bass filter rejects high-frequency tone while passing drum-band energy") {
        func bass(_ frequency: Double) -> Double {
            let rate = 48000.0
            let data = (0..<4800).map { Float(0.5 * sin(2 * .pi * frequency * Double($0) / rate)) }
            var filter = StudioBassFilter()
            return data.withUnsafeBufferPointer { (filter.energy($0, channelCount: 1, sampleRate: rate) / Double(data.count)).squareRoot() }
        }
        t.expect(bass(80) > 0.15)
        t.expect(bass(80) > 10 * bass(2000))
    }
    t.test("bass filter retains out-of-phase stereo bass and buffer continuity") {
        let rate = 48000.0
        let data = (0..<4800).flatMap { i -> [Float] in
            let v = Float(0.5 * sin(2 * .pi * 80 * Double(i) / rate))
            return [v, -v]
        }
        var all = StudioBassFilter()
        let whole = data.withUnsafeBufferPointer { all.energy($0, channelCount: 2, sampleRate: rate) }
        var split = StudioBassFilter()
        let a = Array(data.prefix(4800)).withUnsafeBufferPointer { split.energy($0, channelCount: 2, sampleRate: rate) }
        let b = Array(data.suffix(4800)).withUnsafeBufferPointer { split.energy($0, channelCount: 2, sampleRate: rate) }
        t.expect(whole > 100)
        t.expect(abs(whole - (a+b)) < 0.001)
    }
    t.test("bass onsets trigger once per synthetic kick, with silence between") {
        var meter = StudioBeatMeter()
        var beats = 0
        for frame in 0..<200 {
            let step = frame % 50
            let bass = step < 8 ? 0.16 : 0.001
            if meter.add(bassRMS: bass, broadbandRMS: bass + 0.005, seconds: 0.01) { beats += 1 }
            if step == 0 { t.expectEqual(meter.level, 1) }
        }
        t.expectEqual(beats, 4)
        t.expect(meter.level < 0.1)
    }
    t.test("steady bass and loud high-frequency sound do not retrigger beats") {
        var meter = StudioBeatMeter()
        var beats = 0
        for _ in 0..<100 {
            if meter.add(bassRMS: 0.1, broadbandRMS: 0.12, seconds: 0.01) { beats += 1 }
        }
        t.expectEqual(beats, 1)
        t.expectEqual(meter.level, 0)
        for _ in 0..<100 {
            if meter.add(bassRMS: 0.01, broadbandRMS: 0.5, seconds: 0.01) { beats += 1 }
        }
        t.expectEqual(beats, 1)
    }
    t.test("higher beat sensitivity detects quieter low-frequency onsets") {
        var low = StudioBeatMeter()
        var high = StudioBeatMeter()
        t.expect(!low.add(bassRMS: 0.0015, broadbandRMS: 0.002, seconds: 0.01, sensitivity: 0.5))
        t.expect(high.add(bassRMS: 0.0015, broadbandRMS: 0.002, seconds: 0.01, sensitivity: 2))
    }
}
