import Foundation

/// Local, session-only lights-out timer. Independent of the logical switch and saved settings.
/// A wall-clock deadline counts time asleep; the first refresh at or after it expires the pause.
public struct StudioTimedPause: Equatable, Sendable {
    public static let durations = [10, 30, 60, 120]
    public static let allowedMinutes = 1...1440

    /// A custom duration is whole minutes only; reject empty, decimals, signs and overflow.
    public static func parseMinutes(_ text: String) -> Int? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }),
              let minutes = Int(value), allowedMinutes.contains(minutes) else { return nil }
        return minutes
    }
    public private(set) var deadline: Date?

    public init() {}

    @discardableResult
    public mutating func start(minutes: Int, now: Date) -> Bool {
        guard Self.allowedMinutes.contains(minutes), now.timeIntervalSinceReferenceDate.isFinite else { return false }
        deadline = now.addingTimeInterval(Double(minutes) * 60)
        return true
    }

    public mutating func cancel() { deadline = nil }

    public func remainingMinutes(at now: Date) -> Int? {
        guard let deadline, now.timeIntervalSinceReferenceDate.isFinite else { return nil }
        let remaining = deadline.timeIntervalSince(now)
        guard remaining.isFinite, remaining > 0 else { return nil }
        // Clamp a backward wall-clock adjustment rather than overflowing Int.
        return Int(ceil(min(remaining, Double(Self.allowedMinutes.upperBound * 60)) / 60))
    }

    @discardableResult
    public mutating func refresh(at now: Date) -> Bool {
        guard remainingMinutes(at: now) != nil else { deadline = nil; return false }
        return true
    }
}
