import Foundation

/// Independent manual animation speed; missing or unsupported stored values fall back to 1×.
public enum StudioManualSpeed {
    public static let presets: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2]
    public static func resolve(_ value: Double?) -> Double {
        guard let value, value.isFinite, presets.contains(value) else { return 1 }
        return value
    }
    public static func title(_ speed: Double) -> String {
        String(format: "%g×", resolve(speed))
    }
}
