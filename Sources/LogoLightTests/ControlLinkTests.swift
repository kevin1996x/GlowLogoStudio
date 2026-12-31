import Foundation
import LogoLightCore

/// Holds clients' answers, written on other threads.
private final class Answers: @unchecked Sendable {
    private let lock = NSLock()
    private var outcomes: [ControlLink.Outcome] = []
    func append(_ outcome: ControlLink.Outcome) { lock.withLock { outcomes.append(outcome) } }
    var all: [ControlLink.Outcome] { lock.withLock { outcomes } }
    var states: [ControlLink.State?] {
        all.map { if case .answered(let state) = $0 { state } else { nil } }
    }
}

/// Serves the main run loop, as the app does, until `done` or 5 s.
@MainActor
private func serve(until done: () -> Bool) {
    let deadline = Date().addingTimeInterval(5)
    while !done(), Date() < deadline {
        CFRunLoopRunInMode(.defaultMode, 0.01, false)
    }
}

@MainActor
func controlLinkTests(_ t: TestHarness) {
    t.test("the control's answer survives the trip as data") {
        for state in [ControlLink.State(isOn: true, isAvailable: true), .init(isOn: false, isAvailable: true),
                      .init(isOn: false, isAvailable: false)] {
            t.expectEqual(ControlLink.State(data: state.data), state)
        }
        t.expect(ControlLink.State(data: Data([1])) == nil, "too short")
        t.expect(ControlLink.State(data: Data([1, 1, 1])) == nil, "too long")
        t.expect(ControlLink.State(data: Data([2, 1])) == nil, "invalid switch boolean")
        t.expect(ControlLink.State(data: Data([1, 2, 3, 0, 100, 0])) == nil, "invalid availability boolean")
        t.expect(ControlLink.State(data: Data(repeating: 1, count: 4096)) == nil, "oversized reply")
    }

    t.test("extended control state round-trips independently of the original toggle") {
        let details = ControlLink.Details(agentEnabled: true, brightness: 75, mode: .agent, followsBattery: true, canAdjust: true)
        let state = ControlLink.State(isOn: true, isAvailable: true, details: details)
        t.expectEqual(ControlLink.State(data: state.data), state)
        t.expectEqual(ControlLink.State(data: state.legacyData), .init(isOn: true, isAvailable: true))
        t.expectEqual(state.legacyData.count, 2)
        t.expect(ControlLink.State(data: Data([1,1,4,1,75,5])) == nil, "unknown version")
        t.expect(ControlLink.State(data: Data([1,1,1,32,75,5])) == nil, "unknown flags")
        t.expect(ControlLink.State(data: Data([1,1,1,1,101,5])) == nil, "invalid percent")
        t.expect(ControlLink.State(data: Data([1,1,1,1,70,99])) == nil, "invalid effect")
        let denied = ControlLink.State(isOn: false, isAvailable: true,
            details: .init(agentEnabled: false, brightness: 25, mode: .pulse, canAdjust: false, accepted: false))
        t.expectEqual(ControlLink.State(data: denied.data), denied)
    }
    t.test("brightness presets cycle at intermediate values and wrap without turning the logo on") {
        t.expectEqual([0, 10, 20, 25, 49, 50, 75, 99, 100].map(ControlLink.nextBrightness(after:)), [10,25,25,50,50,75,100,100,10])
        t.expectEqual(ControlLink.allKinds, ["Backlight", "EffectCycle", "BrightnessStep"])
    }
    t.test("new brightness cycle includes battery mode and always exits to ten percent") {
        t.expectEqual(ControlLink.nextBrightnessMode(after: 0, followsBattery: false), .fixed(10))
        t.expectEqual(ControlLink.nextBrightnessMode(after: 10, followsBattery: false), .fixed(25))
        t.expectEqual(ControlLink.nextBrightnessMode(after: 99, followsBattery: false), .fixed(100))
        t.expectEqual(ControlLink.nextBrightnessMode(after: 100, followsBattery: false), .battery)
        for charge in [0, 20, 75, 100] {
            t.expectEqual(ControlLink.nextBrightnessMode(after: charge, followsBattery: true), .fixed(10))
        }
    }
    t.test("AI lock flag is round-tripped only in the new brightness-aware protocol") {
        let state = ControlLink.State(isOn: true, isAvailable: true,
            details: .init(agentEnabled: true, brightness: 30, mode: .agent, agentBrightnessLocked: true))
        t.expectEqual(ControlLink.State(data: state.data)?.details?.agentBrightnessLocked, true)
        t.expectEqual(ControlLink.State(data: state.data(expanded: true))?.details?.agentBrightnessLocked, false)
        t.expectEqual(ControlLink.State(data: state.legacyData)?.details, nil)
    }
    t.test("power ownership is negotiated independently from AI and older clients") {
        let state = ControlLink.State(isOn: true, isAvailable: true,
            details: .init(agentEnabled: true, brightness: 25, mode: .agent, accepted: false,
                           agentBrightnessLocked: true, powerBrightnessLocked: true))
        t.expectEqual(ControlLink.State(data: state.data), state)
        let v2 = ControlLink.State(data: state.data(expanded: true, brightnessAware: true))
        t.expectEqual(v2?.details?.agentBrightnessLocked, true)
        t.expectEqual(v2?.details?.powerBrightnessLocked, false)
        t.expectEqual(v2?.details?.accepted, false)
        t.expectEqual(ControlLink.State(data: state.data(expanded: true))?.details?.agentBrightnessLocked, false)
        t.expect(ControlLink.State(data: Data([1,1,2,32,75,5])) == nil, "v2 cannot carry power flag")
    }
    t.test("manual effect cycling excludes permission-requiring sound, Morse and AI modes") {
        t.expectEqual(ControlLink.Mode.allCases.map(\.next), [.breathe, .pulse, .heartbeat, .doubleFlash, .steady, .steady, .steady, .lighthouse, .candle, .steady])
    }
    t.test("the consolidated mode control includes AI but never starts audio or Morse") {
        t.expectEqual(ControlLink.Mode.allCases.map(\.consolidatedNext),
            [.breathe, .pulse, .heartbeat, .doubleFlash, .steady, .steady, .steady, .lighthouse, .candle, .agent])
        t.expectEqual(ControlLink.Mode.candle.next, .steady)
    }
    t.test("expanded modes preserve old request replies and raw values") {
        t.expectEqual(ControlLink.Mode.allCases.map(\.rawValue), Array(0...9).map { UInt8($0) })
        for mode in [ControlLink.Mode.doubleFlash, .lighthouse, .candle] {
            let state = ControlLink.State(isOn: false, isAvailable: true,
                details: .init(agentEnabled: false, brightness: 50, mode: mode))
            t.expectEqual(ControlLink.State(data: state.data(expanded: true))?.details?.mode, mode)
            t.expectEqual(ControlLink.State(data: state.data(expanded: false))?.details?.mode, .steady)
            t.expectEqual(state.legacyData, Data([0, 1]))
        }
        t.expectEqual(ControlLink.Mode.heartbeat.legacyNext, .steady)
        t.expectEqual(ControlLink.Mode.heartbeat.next, .doubleFlash)
        t.expect(ControlLink.Request.detailsExpanded.usesExpandedModes)
        t.expect(!ControlLink.Request.details.usesExpandedModes)
    }
    t.test("old switch and three new requests use distinct response protocols on the same port") {
        let id = "test.glowlogostudio.controls.\(getpid())"
        var on = false, agent = false, brightness = 25
        var mode = ControlLink.Mode.steady
        var requests: [ControlLink.Request] = []
        guard let server = ControlLinkServer(appBundleID: id, handler: { request in
            requests.append(request)
            switch request {
            case .turnOn: on = true
            case .turnOff: on = false
            case .agentOn, .agentOnExpanded: agent = true; mode = .agent
            case .agentOff, .agentOffExpanded: agent = false; mode = .steady
            case .nextBrightness, .nextBrightnessExpanded: brightness = ControlLink.nextBrightness(after: brightness)
            case .nextEffect, .nextEffectExpanded: mode = request.usesExpandedModes ? mode.next : mode.legacyNext; agent = false
            case .nextMode: mode = mode.consolidatedNext; agent = mode == .agent
            case .state, .details, .detailsExpanded, .detailsBrightness, .detailsPower: break
            case .nextBrightnessMode, .nextBrightnessPower: break
            }
            return .init(isOn: on, isAvailable: true, details: .init(agentEnabled: agent, brightness: brightness, mode: mode))
        }) else { return t.expect(false, "could not register the test port") }
        defer { server.invalidate() }
        let answers = Answers()
        let expected: [ControlLink.Request] = [.state, .agentOn, .nextBrightness, .nextEffect, .details, .turnOn]
        Thread.detachNewThread {
            for request in expected { answers.append(ControlLink.send(request, toApp: id)) }
        }
        serve { answers.all.count == expected.count }
        t.expectEqual(requests, expected)
        t.expectEqual(answers.states[0]?.details, nil)
        t.expectEqual(answers.states[1]?.details?.agentEnabled, true)
        t.expectEqual(answers.states[2]?.details?.brightness, 50)
        t.expectEqual(answers.states[3]?.details?.mode, .steady)
        t.expectEqual(answers.states[4]?.isOn, false)
        t.expectEqual(answers.states[5]?.isOn, true)
        t.expectEqual(answers.states[5]?.details, nil)
    }

    t.test("legacy and expanded extensions receive compatible modes from the same server") {
        let id = "test.glowlogostudio.expanded.\(getpid())"
        var mode = ControlLink.Mode.heartbeat
        guard let server = ControlLinkServer(appBundleID: id, handler: { request in
            if request == .nextEffectExpanded { mode = mode.next }
            return .init(isOn: false, isAvailable: true, details: .init(agentEnabled: false, brightness: 50, mode: mode))
        }) else { return t.expect(false, "could not register expanded test port") }
        defer { server.invalidate() }
        let answers = Answers()
        let requests: [ControlLink.Request] = [.nextEffectExpanded, .details, .detailsExpanded, .state]
        Thread.detachNewThread {
            for request in requests { answers.append(ControlLink.send(request, toApp: id)) }
        }
        serve { answers.all.count == requests.count }
        t.expectEqual(answers.states.count, 4)
        guard answers.states.count == 4 else { return }
        t.expectEqual(answers.states[0]?.details?.mode, .doubleFlash)
        t.expectEqual(answers.states[1]?.details?.mode, .steady)
        t.expectEqual(answers.states[2]?.details?.mode, .doubleFlash)
        t.expectEqual(answers.states[3]?.details, nil)
        t.expectEqual(answers.states[2]?.isOn, false)
    }

    t.test("consolidated request cycles Candle to AI to Steady without switching on") {
        let id = "test.glowlogostudio.consolidated.\(getpid())"
        var mode = ControlLink.Mode.candle
        guard let server = ControlLinkServer(appBundleID: id, handler: { request in
            if request == .nextMode { mode = mode.consolidatedNext }
            return .init(isOn: false, isAvailable: true, details: .init(agentEnabled: mode == .agent, brightness: 50, mode: mode))
        }) else { return t.expect(false, "could not register consolidated test port") }
        defer { server.invalidate() }
        let answers = Answers()
        Thread.detachNewThread {
            for _ in 0..<2 { answers.append(ControlLink.send(.nextMode, toApp: id)) }
        }
        serve { answers.all.count == 2 }
        t.expectEqual(answers.states.map { $0?.details?.mode }, [.agent, .steady])
        t.expectEqual(answers.states.map { $0?.details?.agentEnabled }, [true, false])
        t.expectEqual(answers.states.map { $0?.isOn }, [false, false])
    }

    t.test("brightness ownership protocol preserves old details and rejects lock bypass") {
        let id = "test.glowlogostudio.brightness.\(getpid())"
        var mode = ControlLink.BrightnessMode.fixed(100)
        var locked = false
        guard let server = ControlLinkServer(appBundleID: id, handler: { request in
            if request == .agentOnExpanded { locked = true }
            let denied = locked && (request == .nextBrightnessMode || request == .nextBrightnessExpanded)
            if request == .nextBrightnessMode && !denied {
                switch mode {
                case .fixed(let percent): mode = ControlLink.nextBrightnessMode(after: percent, followsBattery: false)
                case .battery: mode = ControlLink.nextBrightnessMode(after: 70, followsBattery: true)
                }
            }
            let battery = mode == .battery
            let brightness = battery ? 70 : 10
            return .init(isOn: false, isAvailable: true, details: .init(agentEnabled: locked, brightness: brightness,
                         mode: locked ? .agent : .steady, followsBattery: battery, accepted: !denied, agentBrightnessLocked: locked))
        }) else { return t.expect(false, "could not register brightness test port") }
        defer { server.invalidate() }
        let answers = Answers()
        let requests: [ControlLink.Request] = [.nextBrightnessMode, .nextBrightnessMode, .agentOnExpanded,
                                              .detailsBrightness, .nextBrightnessMode, .nextBrightnessExpanded]
        Thread.detachNewThread {
            for request in requests { answers.append(ControlLink.send(request, toApp: id)) }
        }
        serve { answers.all.count == requests.count }
        guard answers.states.count == requests.count else { return t.expect(false, "missing response") }
        t.expectEqual(answers.states[0]?.details?.followsBattery, true)
        t.expectEqual(answers.states[1]?.details?.followsBattery, false)
        t.expectEqual(answers.states[2]?.details?.agentBrightnessLocked, false)
        t.expectEqual(answers.states[3]?.details?.agentBrightnessLocked, true)
        t.expectEqual(answers.states[4]?.details?.accepted, false)
        t.expectEqual(answers.states[5]?.details?.accepted, false)
        t.expect(answers.states.allSatisfy { $0?.isOn == false })
    }

    t.test("new power-aware IPC replies carry effective brightness and preserve old wire formats") {
        let id = "test.glowlogostudio.power.\(getpid())"
        guard let server = ControlLinkServer(appBundleID: id, handler: { request in
            let denied = [.nextBrightness, .nextBrightnessExpanded, .nextBrightnessMode, .nextBrightnessPower].contains(request)
            return .init(isOn: true, isAvailable: true, details:
                .init(agentEnabled: false, brightness: 25, mode: .pulse, accepted: !denied, powerBrightnessLocked: true))
        }) else { return t.expect(false, "could not register power test port") }
        defer { server.invalidate() }
        let answers = Answers()
        let requests: [ControlLink.Request] = [.state, .details, .detailsBrightness, .detailsPower,
                                               .nextBrightnessMode, .nextBrightnessPower]
        Thread.detachNewThread {
            for request in requests { answers.append(ControlLink.send(request, toApp: id)) }
        }
        serve { answers.all.count == requests.count }
        guard answers.states.count == requests.count else { return t.expect(false, "missing response") }
        t.expectEqual(answers.states[0]?.details, nil)
        t.expectEqual(answers.states[1]?.details?.powerBrightnessLocked, false)
        t.expectEqual(answers.states[2]?.details?.powerBrightnessLocked, false)
        t.expectEqual(answers.states[3]?.details?.powerBrightnessLocked, true)
        t.expectEqual(answers.states[3]?.details?.brightness, 25)
        t.expectEqual(answers.states[4]?.details?.accepted, false)
        t.expectEqual(answers.states[5]?.details?.accepted, false)
        t.expectEqual(answers.states[5]?.details?.powerBrightnessLocked, true)
    }

    t.test("the port is named after the app") {
        t.expectEqual(ControlLink.portName(forApp: "app.logolight.LogoLight"), "app.logolight.LogoLight.control")
    }

    t.test("nothing answers when the app isn't running") {
        t.expectEqual(ControlLink.send(.state, toApp: "test.logolight.nobody.\(getpid())", timeout: 0.2), .notRunning)
    }

    t.test("the app's server answers each request with the state after it") {
        let app = "test.logolight.\(getpid())"
        var isOn = true
        var requests: [ControlLink.Request] = []
        guard let server = ControlLinkServer(appBundleID: app, handler: { request in
            requests.append(request)
            if request != .state { isOn = request == .turnOn }
            return ControlLink.State(isOn: isOn, isAvailable: true)
        }) else { return t.expect(false, "couldn't register the port") }
        defer { server.invalidate() }
        t.expect(ControlLinkServer(appBundleID: app) { _ in .init(isOn: false, isAvailable: false) } == nil,
                 "a second copy can't take the name")

        // The client blocks, so it runs on another thread while this one serves the main run loop,
        // as the app's does.
        let answers = Answers()
        Thread.detachNewThread {
            for request in [ControlLink.Request.state, .turnOff, .state, .turnOn] {
                answers.append(ControlLink.send(request, toApp: app))
            }
        }
        serve { answers.all.count == 4 }
        t.expectEqual(requests, [.state, .turnOff, .state, .turnOn])
        t.expectEqual(answers.states.map { $0?.isOn }, [true, false, false, true])
    }

    t.test("requests sent at once from several threads are each answered, and handled once") {
        // CF gives every caller in a process the same remote port; one that invalidated it while another
        // was waiting would lose that one's answer (and the extension would then send it again).
        let app = "test.logolight.burst.\(getpid())"
        var handled = 0
        guard let server = ControlLinkServer(appBundleID: app, handler: { _ in
            handled += 1
            usleep(5_000)
            return ControlLink.State(isOn: true, isAvailable: true)
        }) else { return t.expect(false, "couldn't register the port") }
        defer { server.invalidate() }
        let answers = Answers()
        for _ in 0..<4 {
            Thread.detachNewThread { answers.append(ControlLink.send(.state, toApp: app)) }
        }
        serve { answers.all.count == 4 }
        t.expectEqual(answers.all.count, 4)
        t.expect(answers.states.allSatisfy { $0 != nil }, "every request answered: \(answers.all)")
        t.expectEqual(handled, 4)
    }

    t.test("a request the app is too busy to answer comes back as no answer, not as not running") {
        let app = "test.logolight.busy.\(getpid())"
        guard let server = ControlLinkServer(appBundleID: app, handler: { _ in
            ControlLink.State(isOn: true, isAvailable: true)
        }) else { return t.expect(false, "couldn't register the port") }
        defer { server.invalidate() }
        // The main run loop isn't served meanwhile, as while the app shows the password dialog.
        let answers = Answers()
        Thread.detachNewThread { answers.append(ControlLink.send(.state, toApp: app, timeout: 0.2)) }
        let deadline = Date().addingTimeInterval(3)
        while answers.all.isEmpty, Date() < deadline { usleep(10_000) }
        t.expectEqual(answers.all, [.noAnswer])
        // Handle the late request, so it doesn't reach the next test.
        CFRunLoopRunInMode(.defaultMode, 0.05, false)
    }
}
