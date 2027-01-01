import Foundation
import Darwin
import LogoLightCore

@MainActor
func studioAgentSignalTests(_ t: TestHarness) {
    t.test("studio agent: waiting wins across sessions") {
        t.expectEqual(StudioAgentSignal.resolve([.init(state: .working, timestamp: 100), .init(state: .waiting, timestamp: 99)], now: 101), .waiting)
    }
    t.test("studio agent: stale, future and idle signals do not animate") {
        t.expectEqual(StudioAgentSignal.resolve([.init(state: .waiting, timestamp: 1), .init(state: .working, timestamp: 9999), .init(state: .idle, timestamp: 1000)], now: 1000), .idle)
    }
    t.test("studio agent: done expires, working takes priority") {
        t.expectEqual(StudioAgentSignal.resolve([.init(state: .done, timestamp: 10)], now: 21), .idle)
        t.expectEqual(StudioAgentSignal.resolve([.init(state: .done, timestamp: 10), .init(state: .working, timestamp: 11)], now: 13), .working)
    }
    t.test("studio agent: JSON matches hook schema") {
        let data = Data("{\"state\":\"waiting\",\"timestamp\":123}".utf8)
        t.expectEqual(try JSONDecoder().decode(StudioAgentSignal.self, from: data).state, .waiting)
    }
    t.test("signal reader ignores unrelated files before limiting and reports health") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let valid = dir.appendingPathComponent(String(repeating: "a", count: 64) + ".json")
        try JSONEncoder().encode(StudioAgentSignal(state: .waiting, timestamp: 100)).write(to: valid)
        for i in 0..<300 {
            try Data("unrelated".utf8).write(to: dir.appendingPathComponent("misc-\(i).json"))
        }
        let bad = dir.appendingPathComponent(String(repeating: "b", count: 64) + ".json")
        try Data("not JSON".utf8).write(to: bad)
        let link = dir.appendingPathComponent(String(repeating: "c", count: 64) + ".json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: valid)
        let snapshot = StudioAgentSignalReader.read(directory: dir, maxSignals: 2, now: 101)
        t.expect(snapshot.directoryAvailable)
        t.expectEqual(snapshot.signals.count, 1)
        t.expectEqual(snapshot.health(now: 101).waitingCount, 1)
        t.expectEqual(snapshot.health(now: 101).invalidCount, 302)
        t.expectEqual(snapshot.health(now: 1001).expiredCount, 1)
        t.expectEqual(snapshot.health(now: 101).lastSeen, 100)
        t.expect(!snapshot.truncated)
    }
    t.test("signal reader limits decoded files and rejects future timestamps") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (char, timestamp) in [("a", 100.0), ("b", 101.0), ("c", 10000.0)] {
            let url = dir.appendingPathComponent(String(repeating: char, count: 64) + ".json")
            try JSONEncoder().encode(StudioAgentSignal(state: .working, timestamp: timestamp)).write(to: url)
        }
        let snapshot = StudioAgentSignalReader.read(directory: dir, maxSignals: 1, now: 101)
        t.expectEqual(snapshot.signals.count, 1)
        t.expect(snapshot.truncated)
        t.expectEqual(snapshot.health(now: 101).workingCount, 1)
        t.expect(!StudioAgentSignalReader.read(directory: dir.appendingPathComponent("missing")).directoryAvailable)
    }
    t.test("signal reader rejects unsafe directory and file ownership modes") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let valid = dir.appendingPathComponent(String(repeating: "a", count: 64) + ".json")
        try JSONEncoder().encode(StudioAgentSignal(state: .waiting, timestamp: 100)).write(to: valid)
        t.expectEqual(chmod(dir.path, 0o777), 0)
        t.expect(!StudioAgentSignalReader.read(directory: dir, now: 101).directoryAvailable)
        t.expectEqual(chmod(dir.path, 0o700), 0)
        t.expectEqual(chmod(valid.path, 0o666), 0)
        t.expectEqual(StudioAgentSignalReader.read(directory: dir, now: 101).signals.count, 0)
        t.expectEqual(chmod(valid.path, 0o600), 0)
        t.expectEqual(StudioAgentSignalReader.read(directory: dir, now: 101).signals.count, 1)
    }
    t.test("signal reader rejects FIFO and oversized data without blocking") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fifo = dir.appendingPathComponent(String(repeating: "a", count: 64) + ".json")
        t.expectEqual(mkfifo(fifo.path, 0o600), 0)
        let large = dir.appendingPathComponent(String(repeating: "b", count: 64) + ".json")
        try Data(repeating: 65, count: 4096).write(to: large)
        let snapshot = StudioAgentSignalReader.read(directory: dir, now: 101)
        t.expect(snapshot.directoryAvailable)
        t.expectEqual(snapshot.signals.count, 0)
        t.expectEqual(snapshot.ignoredFileCount, 2)
    }

}

@MainActor
func studioAgentAsyncReaderTests(_ t: TestHarness) async {
    await t.test("async signal reader retains local priority and availability") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (char, state) in [("a", StudioAgentState.working), ("b", .waiting)] {
            let url = dir.appendingPathComponent(String(repeating: char, count: 64) + ".json")
            try JSONEncoder().encode(StudioAgentSignal(state: state, timestamp: 100)).write(to: url)
        }
        let snapshot = await StudioAgentSignalReader.readAsync(directory: dir, now: 101)
        t.expect(snapshot.directoryAvailable)
        t.expectEqual(StudioAgentSignal.resolve(snapshot.signals, now: 101), .waiting)
        let missing = await StudioAgentSignalReader.readAsync(directory: dir.appendingPathComponent("missing"), now: 101)
        t.expect(!missing.directoryAvailable)
    }
}
