import Foundation

/// Local AI settings. Brightness is a multiplier on the user's ordinary brightness,
/// not a write to the system setting. Off means a temporary fade to zero.
public enum StudioAgentLight: String, Codable, Sendable, CaseIterable {
    case steady, breathe, pulse, heartbeat, off, doubleFlash, lighthouse, candle
    public var effect: LogoEffect {
        switch self {
        case .steady, .off: .none
        case .breathe: .breathe
        case .pulse: .pulse
        case .heartbeat: .heartbeat
        case .doubleFlash: .doubleFlash
        case .lighthouse: .lighthouse
        case .candle: .candle
        }
    }
    public func title(_ language: StudioLanguage) -> String {
        self == .off ? language.text("熄灯", "Off") : language.effectTitle(effect)
    }
}
public struct StudioAgentAppearance: Codable, Equatable, Sendable {
    public var light: StudioAgentLight
    public var brightness: Double
    public var speed: Double
    public var followsBattery: Bool
    public init(light: StudioAgentLight, brightness: Double = 1, speed: Double = 1, followsBattery: Bool = false) {
        self.light = light; self.brightness = brightness; self.speed = speed; self.followsBattery = followsBattery
    }
    private enum CodingKeys: String, CodingKey { case light, brightness, speed, followsBattery }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(light: try container.decode(StudioAgentLight.self, forKey: .light),
             brightness: try container.decode(Double.self, forKey: .brightness),
             speed: try container.decode(Double.self, forKey: .speed),
             followsBattery: try container.decodeIfPresent(Bool.self, forKey: .followsBattery) ?? false)
    }
    public var normalized: Self {
        Self(light: light, brightness: brightness.isFinite ? min(max(brightness, 0), 1) : 1,
             speed: speed.isFinite ? min(max(speed, 0.5), 2) : 1, followsBattery: followsBattery)
    }
    public var suppressLighting: Bool { light == .off || (!followsBattery && normalized.brightness == 0) }

    /// Fixed percentages scale the main slider. Battery mode caps it at the actual charge,
    /// not a second multiplication when the main slider itself follows the battery.
    /// Without a valid battery reading, keep the ordinary brightness.
    public func lightingOverride(batteryCharge: Double?, power: StudioPowerDecision = .normal, preview: Bool = false) -> StudioLightingOverride {
        let appearance = normalized
        let battery = batteryCharge.flatMap { $0.isFinite && (0...1).contains($0) ? $0 : nil } ?? 1
        return StudioLightingOverride(brightnessScale: followsBattery ? 1 : appearance.brightness,
            speed: appearance.speed,
            brightnessCeiling: min(power.brightnessCeiling, followsBattery ? battery : 1),
            suppressLighting: suppressLighting || power.suppressLighting,
            previewEffect: preview ? light.effect : nil)
    }

    public var previewDuration: TimeInterval {
        let cycle = light.effect.cycle.reduce(0.0) { $0 + $1.fade + $1.hold }
        return cycle == 0 ? 5 : min(15, max(6, cycle / normalized.speed + 1))
    }

    /// Approximate on-screen preview, independent of real hardware, with actual timing and peak.
    public func previewGlow(elapsed: TimeInterval, base: Double, batteryCharge: Double?) -> Double {
        let settings = lightingOverride(batteryCharge: batteryCharge)
        let peak = settings.brightness(base)
        guard peak > 0, !settings.isSuppressed else { return 0 }
        let steps = settings.steps(light.effect.cycle)
        let length = steps.reduce(0.0) { $0 + $1.fade + $1.hold }
        guard length > 0 else { return peak }
        var time = max(0, elapsed).truncatingRemainder(dividingBy: length)
        var previous = peak * steps.last!.levelFraction
        for step in steps {
            let next = peak * step.levelFraction
            if time < step.fade {
                let x = step.fade > 0 ? time / step.fade : 1
                let eased = x * x * (3 - 2 * x)
                return previous + (next - previous) * eased
            }
            time -= step.fade
            if time < step.hold { return next }
            time -= step.hold
            previous = next
        }
        return previous
    }
}
public struct StudioAgentSettings: Codable, Equatable, Sendable {
    public var appearances: [String: StudioAgentAppearance]
    public var completionSeconds: Double
    public init(appearances: [String: StudioAgentAppearance] = [:], completionSeconds: Double = 10) {
        self.appearances = appearances; self.completionSeconds = completionSeconds
    }
    /// Default 100% appearances still use the main slider. A custom percentage, battery cap,
    /// or off appearance makes AI own brightness for the entire session, not just one state.
    public var controlsBrightness: Bool {
        StudioAgentState.allCases.contains { state in
            let value = appearance(state)
            return value.followsBattery || value.brightness != 1 || value.light == .off
        }
    }
    public var completionDuration: Double {
        completionSeconds.isFinite ? min(max(completionSeconds, 3), 60) : 10
    }
    public func appearance(_ state: StudioAgentState) -> StudioAgentAppearance {
        if let value = appearances[state.rawValue] { return value.normalized }
        switch state {
        case .idle: return .init(light: .steady)
        case .working: return .init(light: .breathe)
        case .waiting: return .init(light: .pulse)
        case .done: return .init(light: .heartbeat)
        }
    }
    public mutating func setAppearance(_ value: StudioAgentAppearance, for state: StudioAgentState) {
        appearances[state.rawValue] = value.normalized
    }
}

/// Temporary lighting settings composed from AI + power decisions; base slider
/// and system on/off preference remain independent.
public struct StudioLightingOverride: Equatable, Sendable {
    public var brightnessScale: Double
    public var speed: Double
    public var brightnessCeiling: Double
    public var suppressLighting: Bool
    /// A temporary preview takes precedence over the chosen/charging effects,
    /// without modifying either saved choice.
    public var previewEffect: LogoEffect?
    public init(brightnessScale: Double = 1, speed: Double = 1,
                brightnessCeiling: Double = 1, suppressLighting: Bool = false, previewEffect: LogoEffect? = nil) {
        self.brightnessScale = brightnessScale.isFinite ? min(max(brightnessScale, 0), 1) : 1
        self.speed = speed.isFinite ? min(max(speed, 0.5), 2) : 1
        self.brightnessCeiling = brightnessCeiling.isFinite ? min(max(brightnessCeiling, 0), 1) : 1
        self.suppressLighting = suppressLighting || self.brightnessScale == 0 || self.brightnessCeiling == 0
        self.previewEffect = previewEffect
    }
    public var isSuppressed: Bool { suppressLighting }
    public func brightness(_ base: Double) -> Double {
        suppressLighting ? 0 : min(max(base, 0) * brightnessScale, brightnessCeiling)
    }
    public func steps(_ steps: [FadeStep]) -> [FadeStep] {
        steps.map { FadeStep(lit: $0.lit, fade: $0.fade / speed, hold: $0.hold / speed, levelFraction: $0.levelFraction) }
    }
}
