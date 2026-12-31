import Foundation

/// How the Control Center control talks to the running app: through a Mach port that the app serves,
/// named after its bundle ID.
///
/// The control runs in a sandboxed extension (`Controls/`), which may look up only this one name. Its
/// entitlements, written by `scripts/build-studio-controls.sh`, say so. It never touches the logo itself: only the
/// app does, since the app also holds levels and plays effects.
///
/// This file is compiled into the extension as well, so it uses nothing else from LogoLightCore.
public enum ControlLink {
    /// The control's kind, used by the extension and by the app's reloads.
    public static let kind = "Backlight" // Preserve the already-added switch.
    public static let agentKind = "AgentMode"
    public static let brightnessKind = "BrightnessStep"
    public static let effectKind = "EffectCycle"
    public static let allKinds = [kind, effectKind, brightnessKind]
    /// What the extension's bundle ID adds to the app's.
    public static let extensionSuffix = ".Controls"

    /// The port's name, for the app with this bundle ID.
    public static func portName(forApp bundleID: String) -> String { bundleID + ".control" }

    public enum Request: Int32, Sendable {
        /// Only asks for the state.
        case state = 1
        case turnOn = 2
        case turnOff = 3
        // Versions before 0.4 respond to the first three requests with two bytes.
        case details = 4
        case agentOn = 5
        case agentOff = 6
        case nextBrightness = 7
        case nextEffect = 8
        // v0.6 extension requests opt into expanded mode values. Existing extensions still receive
        // old wire values, including when a new mode is selected in the host.
        case detailsExpanded = 9
        case agentOnExpanded = 10
        case agentOffExpanded = 11
        case nextBrightnessExpanded = 12
        case nextEffectExpanded = 13
        // v0.8 consolidated control: new request preserves old effect-cycle behavior.
        case nextMode = 14
        // New queries and actions negotiate a brightness-ownership flag without breaking older clients.
        case detailsBrightness = 15
        case nextBrightnessMode = 16
        case detailsPower = 17
        case nextBrightnessPower = 18
        public var usesPowerOwnership: Bool { rawValue >= Request.detailsPower.rawValue }
        public var usesBrightnessOwnership: Bool { rawValue >= Request.detailsBrightness.rawValue }
        public var usesExpandedModes: Bool { rawValue >= Request.detailsExpanded.rawValue }

        public var usesDetails: Bool { rawValue >= Request.details.rawValue }
    }

    /// The modes shown in the system control. No input or microphone is started
    /// by cycling modes: Sound and Morse can still be chosen in the app.
    public enum Mode: UInt8, Sendable, CaseIterable {
        case steady = 0, breathe, pulse, heartbeat, sound, agent, morse, doubleFlash, lighthouse, candle
        public var next: Mode {
            switch self {
            case .steady: .breathe
            case .breathe: .pulse
            case .pulse: .heartbeat
            case .heartbeat: .doubleFlash
            case .doubleFlash: .lighthouse
            case .lighthouse: .candle
            case .candle, .sound, .agent, .morse: .steady
            }
        }
        public var consolidatedNext: Mode {
            self == .candle ? .agent : next
        }
        public var legacy: Mode {
            switch self {
            case .doubleFlash, .lighthouse, .candle: .steady
            default: self
            }
        }
        public var legacyNext: Mode {
            switch legacy {
            case .steady: .breathe
            case .breathe: .pulse
            case .pulse: .heartbeat
            default: .steady
            }
        }
    }

    public static let brightnessSteps = [10, 25, 50, 75, 100]
    public static func nextBrightness(after percentage: Int) -> Int {
        brightnessSteps.first { $0 > percentage } ?? brightnessSteps[0]
    }

    public enum BrightnessMode: Equatable, Sendable {
        case fixed(Int), battery
    }
    /// 10 → 25 → 50 → 75 → 100 → battery → 10; charge is not a fixed preset.
    public static func nextBrightnessMode(after percentage: Int, followsBattery: Bool) -> BrightnessMode {
        if followsBattery { return .fixed(brightnessSteps[0]) }
        if let next = brightnessSteps.first(where: { $0 > percentage }) { return .fixed(next) }
        return .battery
    }

    public struct Details: Equatable, Sendable {
        public let agentEnabled: Bool
        public let brightness: Int
        public let mode: Mode
        public let followsBattery: Bool
        public let canAdjust: Bool
        public let agentBrightnessLocked: Bool
        public let powerBrightnessLocked: Bool
        public var accepted: Bool

        public init(agentEnabled: Bool, brightness: Int, mode: Mode, followsBattery: Bool = false,
                    canAdjust: Bool = true, accepted: Bool = true, agentBrightnessLocked: Bool = false, powerBrightnessLocked: Bool = false) {
            self.agentEnabled = agentEnabled
            self.brightness = min(100, max(0, brightness))
            self.mode = mode
            self.followsBattery = followsBattery
            self.canAdjust = canAdjust
            self.agentBrightnessLocked = agentBrightnessLocked
            self.powerBrightnessLocked = powerBrightnessLocked
            self.accepted = accepted
        }
    }

    /// The app's answer, sent after it has started a change, not after the fade.
    public struct State: Equatable, Sendable {
        /// Whether the menu's switch shows on (the setting asked for, while a change is under way).
        public var isOn: Bool
        /// Whether this Mac has the logo.
        public var isAvailable: Bool
        public var details: Details?

        public init(isOn: Bool, isAvailable: Bool, details: Details? = nil) {
            self.isOn = isOn
            self.isAvailable = isAvailable
            self.details = details
        }

        public init?(data: Data) {
            guard data.count == 2 || data.count == 6 else { return nil }
            let bytes = Array(data)
            guard bytes[0] <= 1, bytes[1] <= 1 else { return nil }
            if bytes.count == 2 {
                self.init(isOn: bytes[0] != 0, isAvailable: bytes[1] != 0)
                return
            }
            // version, flags, brightness, mode; validate every field.
            guard bytes.count == 6, (1...3).contains(bytes[2]),
                  bytes[3] & (bytes[2] == 3 ? 0xC0 : bytes[2] == 2 ? 0xE0 : 0xF0) == 0,
                  bytes[4] <= 100, let mode = Mode(rawValue: bytes[5]) else { return nil }
            let flags = bytes[3]
            let details = Details(agentEnabled: flags & 1 != 0, brightness: Int(bytes[4]), mode: mode,
                                  followsBattery: flags & 2 != 0, canAdjust: flags & 4 != 0, accepted: flags & 8 != 0,
                                  agentBrightnessLocked: bytes[2] >= 2 && flags & 16 != 0,
                                  powerBrightnessLocked: bytes[2] == 3 && flags & 32 != 0)
            self.init(isOn: bytes[0] != 0, isAvailable: bytes[1] != 0, details: details)
        }

        public var legacyData: Data { Data([isOn ? 1 : 0, isAvailable ? 1 : 0]) }
        public var data: Data { data(expanded: true, brightnessAware: details?.agentBrightnessLocked == true, powerAware: details?.powerBrightnessLocked == true) }
        public func data(expanded: Bool, brightnessAware: Bool = false, powerAware: Bool = false) -> Data {
            guard let details else { return legacyData }
            var flags: UInt8 = details.agentEnabled ? 1 : 0
            if details.followsBattery { flags |= 2 }
            if details.canAdjust { flags |= 4 }
            if details.accepted { flags |= 8 }
            if (brightnessAware || powerAware) && details.agentBrightnessLocked { flags |= 16 }
            if powerAware && details.powerBrightnessLocked { flags |= 32 }
            return legacyData + Data([powerAware ? 3 : brightnessAware ? 2 : 1, flags, UInt8(details.brightness), (expanded ? details.mode : details.mode.legacy).rawValue])
        }
    }

    /// How a request went.
    public enum Outcome: Equatable, Sendable {
        case answered(State)
        /// Nothing serves the port: the app isn't running (or quit before it answered).
        case notRunning
        /// The app is running but didn't answer in time, e.g. because it's showing the password dialog.
        /// The request may still be handled later, so it mustn't be sent again.
        case noAnswer
    }

    /// One request at a time in this process. CF hands every caller the same remote port for a name,
    /// and a caller that invalidates it when it's done would lose the other callers' answers.
    private static let sendLock = NSLock()

    /// Sends `request` to the app with this bundle ID. It blocks until the answer comes, for up to twice
    /// `timeout` (one wait to send, one for the answer), plus the time any other request in this
    /// process takes.
    public static func send(_ request: Request, toApp bundleID: String, timeout: Double = 1) -> Outcome {
        sendLock.lock()
        defer { sendLock.unlock() }
        guard let port = CFMessagePortCreateRemote(nil, portName(forApp: bundleID) as CFString) else { return .notRunning }
        defer { CFMessagePortInvalidate(port) }
        var reply: Unmanaged<CFData>?
        let result = CFMessagePortSendRequest(port, request.rawValue, nil, timeout, timeout,
                                              CFRunLoopMode.defaultMode.rawValue, &reply)
        let data = reply?.takeRetainedValue() as Data?
        switch result {
        case kCFMessagePortSuccess:
            return data.flatMap(State.init(data:)).map(Outcome.answered) ?? .noAnswer
        case kCFMessagePortIsInvalid, kCFMessagePortBecameInvalidError:
            return .notRunning
        default:
            // A send or receive timeout, or a transport error.
            return .noAnswer
        }
    }
}

/// Serves the control's requests in the app. It runs on the main run loop in all its common modes,
/// so it still answers while the menu is open.
@MainActor
public final class ControlLinkServer {
    public typealias Handler = @MainActor (ControlLink.Request) -> ControlLink.State

    private let handler: Handler
    private var port: CFMessagePort?

    /// Returns `nil` if the port can't be registered, e.g. because another copy of the app has it
    /// (or another server in this process).
    public init?(appBundleID: String, handler: @escaping Handler) {
        self.handler = handler
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        var shouldFreeInfo: DarwinBoolean = false
        let name = ControlLink.portName(forApp: appBundleID) as CFString
        guard let port = CFMessagePortCreateLocal(nil, name, { _, id, payload, info in
            guard payload.map({ CFDataGetLength($0) == 0 }) ?? true,
                  let info, let request = ControlLink.Request(rawValue: id) else { return nil }
            let server = Unmanaged<ControlLinkServer>.fromOpaque(info).takeUnretainedValue()
            let state = MainActor.assumeIsolated { server.handler(request) }
            // Existing Backlight and older extensions keep their original two-byte protocol.
            let data = request.usesDetails ? state.data(expanded: request.usesExpandedModes, brightnessAware: request.usesBrightnessOwnership, powerAware: request.usesPowerOwnership) : state.legacyData
            return Unmanaged.passRetained(data as CFData)
        }, &context, &shouldFreeInfo) else { return nil }
        // In this process, the name's existing port comes back instead, without this context.
        guard !shouldFreeInfo.boolValue else { return nil }
        self.port = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    /// Stops serving. The port holds `self` unretained, so this has to happen before `self` goes away.
    public func invalidate() {
        if let port { CFMessagePortInvalidate(port) }
        port = nil
    }
}
