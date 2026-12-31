import Foundation

public enum StudioSoundMode: String, CaseIterable, Codable, Sendable {
    case volume, beat
}

public enum StudioSoundInput: String, CaseIterable, Codable, Sendable {
    case system, microphone
}

/// Persist only user choices. Audio buffers, waveforms, and inferred metrics stay in memory.
public struct StudioSoundConfiguration: Codable, Equatable, Sendable {
    public static let defaults = Self()
    public static let allowedSensitivities: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    public let mode: StudioSoundMode
    public let input: StudioSoundInput
    public let sensitivity: Double

    public init(mode: StudioSoundMode = .volume, input: StudioSoundInput = .system, sensitivity: Double = 1) {
        self.mode = mode
        self.input = input
        self.sensitivity = sensitivity.isFinite ? min(max(sensitivity, 0.5), 2) : 1
    }

    private static let key = "LogoStudioSoundConfiguration"

    @MainActor
    public static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data)
        else { return .defaults }
        return Self(mode: value.mode, input: value.input, sensitivity: value.sensitivity)
    }

    @MainActor
    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    /// Default volume mode is the old response, exactly. Higher sensitivity lifts quieter signals.
    public func volumeLevel(_ loudness: Double) -> Double {
        guard loudness.isFinite else { return 0 }
        return pow(min(max(loudness, 0), 1), 1 / sensitivity)
    }
}

/// Streaming 30–180 Hz bass energy filter. State is per channel (no phase cancellation between
/// stereo channels), and continuous across buffers. The latter matters particularly for kick drums.
public struct StudioBassFilter: Sendable {
    private struct Channel: Sendable {
        var dc = 0.0
        var first = 0.0
        var second = 0.0
    }
    private var channels = [Channel]()
    private var lastRate = 0.0

    public init() {}

    /// Return sum of squared bass samples; caller combines channels/buffers then takes RMS.
    public mutating func energy(_ samples: UnsafeBufferPointer<Float>, channelCount: Int,
                                channelOffset: Int = 0, sampleRate: Double) -> Double {
        guard channelCount > 0, channelOffset >= 0, channelCount <= 64, channelOffset <= 64 - channelCount,
              sampleRate.isFinite, sampleRate >= 1000 else { return 0 }
        if sampleRate != lastRate {
            channels.removeAll(keepingCapacity: true)
            lastRate = sampleRate
        }
        if channelOffset + channelCount > channels.count {
            channels.append(contentsOf: repeatElement(Channel(), count: channelOffset + channelCount - channels.count))
        }
        let highPass = 1 - exp(-2 * .pi * 30 / sampleRate)
        let lowPass = 1 - exp(-2 * .pi * 180 / sampleRate)
        var energy = 0.0
        // Loop channel-first so each channel's filter lives in local registers for the buffer.
        for c in 0..<channelCount {
            var state = channels[channelOffset + c]
            for i in stride(from: c, to: samples.count, by: channelCount) {
                let raw = Double(samples[i])
                let x = raw.isFinite ? max(-1, min(1, raw)) : 0
                state.dc += highPass * (x - state.dc)
                state.first += lowPass * (x - state.dc - state.first)
                state.second += lowPass * (state.first - state.second)
                energy += state.second * state.second
            }
            channels[channelOffset + c] = state
        }
        return energy
    }
}

/// Adaptive onset detector. A new pulse needs both actual low-frequency content and a rise
/// over the recent bass envelope. A cooldown prevents a long kick or sub-bass tone double-triggering.
/// No metronome is generated; brightness follows actual detected onsets rather than guessed BPM.
public struct StudioBeatMeter: Sendable {
    public private(set) var level = 0.0
    private var background = 0.0
    private var previous = 0.0
    private var elapsed = 1.0
    private var age = 1.0

    public init() {}

    @discardableResult
    public mutating func add(bassRMS: Double, broadbandRMS: Double, seconds: Double, sensitivity: Double = 1) -> Bool {
        guard bassRMS.isFinite, broadbandRMS.isFinite, seconds.isFinite, seconds > 0 else { return false }
        let dt = min(seconds, 1)
        let bass = max(0, bassRMS)
        let wide = max(0, broadbandRMS)
        let gain = sensitivity.isFinite ? min(max(sensitivity, 0.5), 2) : 1
        elapsed += dt
        age += dt
        let threshold = 1.0 + 1.25 / gain
        let floor = 0.002 / gain
        let onset = elapsed >= 0.18 && bass >= floor && bass >= wide * 0.12 &&
                    bass > max(floor, background * threshold) &&
                    bass > max(floor, previous * (1.0 + 0.12 / gain))
        if onset { elapsed = 0; age = 0 }
        // Rise slowly and fall more slowly to adapt to naturally varying track volume.
        let alpha = 1 - exp(-dt / (bass > background ? 0.28 : 0.55))
        background += alpha * (bass - background)
        previous += (1 - exp(-dt / 0.045)) * (bass - previous)
        // A hold lets the lamp reach the peak, then an exponential tail fades it between beats.
        level = age < 0.10 ? 1 : exp(-(age - 0.10) / 0.09)
        if level < 0.035 { level = 0 }
        return onset
    }
}
