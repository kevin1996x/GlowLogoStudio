import Foundation

/// A local, transient signal: the hook never writes prompts, code or paths.
public enum StudioAgentState: String, Codable, Sendable, CaseIterable {
    case idle, working, waiting, done
    public var effect: LogoEffect {
        switch self {
        case .idle: .none
        case .working: .breathe
        case .waiting: .pulse
        case .done: .heartbeat
        }
    }
    public var label: String {
        switch self {
        case .idle: "空闲"
        case .working: "AI 工作中"
        case .waiting: "等待确认"
        case .done: "任务完成"
        }
    }
    var priority: Int {
        switch self {
        case .idle: 0
        case .done: 1
        case .working: 2
        case .waiting: 3
        }
    }
    var lifetime: TimeInterval {
        switch self {
        case .idle: 0
        case .done: 10
        case .working: 1800
        case .waiting: 900
        }
    }
}
public struct StudioAgentSignal: Codable, Sendable {
    public let state: StudioAgentState
    public let timestamp: TimeInterval
    public init(state: StudioAgentState, timestamp: TimeInterval) {
        self.state=state; self.timestamp=timestamp
    }
    public static func active(_ signals: [StudioAgentSignal], now: TimeInterval, completionDuration: Double = 10) -> [StudioAgentSignal] {
        let duration = completionDuration.isFinite ? min(max(completionDuration, 3), 60) : 10
        return signals.filter {
            $0.timestamp.isFinite && $0.timestamp >= 0 && $0.timestamp <= now + 5 && $0.state != .idle &&
            now - $0.timestamp < ($0.state == .done ? duration : $0.state.lifetime)
        }
    }
    public static func resolve(_ signals: [StudioAgentSignal], now: TimeInterval, completionDuration: Double = 10) -> StudioAgentState {
        active(signals, now: now, completionDuration: completionDuration)
            .map(\.state).max { $0.priority < $1.priority } ?? .idle
    }
}
