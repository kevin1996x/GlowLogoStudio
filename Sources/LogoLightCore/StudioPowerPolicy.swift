import Foundation

/// All options are opt-in. These preferences limit the emitted light, never the user's stored brightness or system switch.
public struct StudioPowerSettings: Codable, Equatable, Sendable {
    public var nightEnabled = false
    /// Local wall-clock minutes since midnight (22:00–07:00 by default).
    public var nightStartMinute = 22 * 60
    public var nightEndMinute = 7 * 60
    /// Upper bound on the user's perceived brightness during quiet hours.
    public var nightBrightnessCeiling = 0.25
    public var lowBatteryEnabled = false
    public var lowBatteryThreshold = 0.20
    public var pauseWhenLocked = false
    public var batteryCapEnabled = false
    public var batteryBrightnessCeiling = 0.5

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case nightEnabled, nightStartMinute, nightEndMinute, nightBrightnessCeiling
        case lowBatteryEnabled, lowBatteryThreshold, pauseWhenLocked
        case batteryCapEnabled, batteryBrightnessCeiling
    }

    /// Missing fields in 0.4.0 preferences retain the previous behavior.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nightEnabled = try c.decodeIfPresent(Bool.self, forKey: .nightEnabled) ?? nightEnabled
        nightStartMinute = try c.decodeIfPresent(Int.self, forKey: .nightStartMinute) ?? nightStartMinute
        nightEndMinute = try c.decodeIfPresent(Int.self, forKey: .nightEndMinute) ?? nightEndMinute
        nightBrightnessCeiling = try c.decodeIfPresent(Double.self, forKey: .nightBrightnessCeiling) ?? nightBrightnessCeiling
        lowBatteryEnabled = try c.decodeIfPresent(Bool.self, forKey: .lowBatteryEnabled) ?? lowBatteryEnabled
        lowBatteryThreshold = try c.decodeIfPresent(Double.self, forKey: .lowBatteryThreshold) ?? lowBatteryThreshold
        pauseWhenLocked = try c.decodeIfPresent(Bool.self, forKey: .pauseWhenLocked) ?? pauseWhenLocked
        batteryCapEnabled = try c.decodeIfPresent(Bool.self, forKey: .batteryCapEnabled) ?? batteryCapEnabled
        batteryBrightnessCeiling = try c.decodeIfPresent(Double.self, forKey: .batteryBrightnessCeiling) ?? batteryBrightnessCeiling
    }

    public var normalized: Self {
        var copy = self
        copy.nightStartMinute = min(max(copy.nightStartMinute, 0), 1439)
        copy.nightEndMinute = min(max(copy.nightEndMinute, 0), 1439)
        copy.nightBrightnessCeiling = copy.nightBrightnessCeiling.isFinite ? min(max(copy.nightBrightnessCeiling, 0.05), 1) : 0.25
        copy.lowBatteryThreshold = copy.lowBatteryThreshold.isFinite ? min(max(copy.lowBatteryThreshold, 0.05), 0.50) : 0.20
        copy.batteryBrightnessCeiling = copy.batteryBrightnessCeiling.isFinite
            ? min(max(copy.batteryBrightnessCeiling, 0.05), 1) : 0.5
        return copy
    }
}

public enum StudioPowerReason: String, Equatable, Sendable {
    case normal, quietHours, lowBattery, locked, batteryCap, timedPause
}

/// A temporary override. Implement suppression as zero emitted light and cancel animation while retaining the logical on/off choice.
public struct StudioPowerDecision: Equatable, Sendable {
    public let brightnessCeiling: Double
    public let suppressLighting: Bool
    public let reason: StudioPowerReason

    public init(brightnessCeiling: Double = 1, suppressLighting: Bool = false, reason: StudioPowerReason = .normal) {
        self.brightnessCeiling = brightnessCeiling.isFinite ? min(max(brightnessCeiling, 0), 1) : 1
        self.suppressLighting = suppressLighting
        self.reason = reason
    }

    /// A matched policy owns brightness even when its ceiling exceeds the saved value.
    public var managesBrightness: Bool { reason != .normal || suppressLighting || brightnessCeiling < 1 }

    public func limitedBrightness(_ base: Double) -> Double {
        suppressLighting ? 0 : min(max(base.isFinite ? base : 0, 0), brightnessCeiling)
    }

    public static let normal = Self()
}

public enum StudioPowerPolicy {
    /// Start inclusive, end exclusive. Supports both overnight schedules and daytime ones.
    /// Equal start/end is treated as disabled rather than unexpectedly dimming all day.
    public static func isQuietTime(minuteOfDay: Int, start: Int, end: Int) -> Bool {
        guard (0..<1440).contains(minuteOfDay), (0..<1440).contains(start), (0..<1440).contains(end),
              start != end else { return false }
        if start < end { return minuteOfDay >= start && minuteOfDay < end }
        return minuteOfDay >= start || minuteOfDay < end
    }

    public static func evaluate(settings: StudioPowerSettings, minuteOfDay: Int, batteryCharge: Double?,
                                isPluggedIn: Bool?, screenLocked: Bool, temporarilyPaused: Bool = false) -> StudioPowerDecision {
        let settings = settings.normalized
        if temporarilyPaused {
            return .init(brightnessCeiling: 0, suppressLighting: true, reason: .timedPause)
        }
        if settings.pauseWhenLocked && screenLocked {
            return .init(brightnessCeiling: 0, suppressLighting: true, reason: .locked)
        }
        if settings.lowBatteryEnabled, isPluggedIn == false, let batteryCharge,
           batteryCharge.isFinite, (0...1).contains(batteryCharge), batteryCharge <= settings.lowBatteryThreshold {
            return .init(brightnessCeiling: 0, suppressLighting: true, reason: .lowBattery)
        }
        let quiet = settings.nightEnabled &&
            isQuietTime(minuteOfDay: minuteOfDay, start: settings.nightStartMinute, end: settings.nightEndMinute)
        let battery = settings.batteryCapEnabled && isPluggedIn == false
        // Both caps compose by taking the stricter upper bound, never multiplying.
        if battery && (!quiet || settings.batteryBrightnessCeiling < settings.nightBrightnessCeiling) {
            return .init(brightnessCeiling: settings.batteryBrightnessCeiling, reason: .batteryCap)
        }
        if quiet {
            return .init(brightnessCeiling: settings.nightBrightnessCeiling, reason: .quietHours)
        }
        return .normal
    }
}
