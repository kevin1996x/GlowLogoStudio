import Foundation
import Darwin

/// Bounded, local-only reader for signal files produced by the bundled Hook bridge.
/// No prompts, filenames, session identifiers or file contents are exposed in diagnostics.
public struct StudioAgentSignalSnapshot: Sendable {
    public let directoryAvailable: Bool
    public let signals: [StudioAgentSignal]
    public let ignoredFileCount: Int
    public let truncated: Bool

    public func health(now: TimeInterval, completionDuration: Double = 10) -> StudioAgentHealth {
        let valid = signals.filter { $0.timestamp.isFinite && $0.timestamp >= 0 && $0.timestamp <= now + 5 }
        let active = StudioAgentSignal.active(valid, now: now, completionDuration: completionDuration)
        return StudioAgentHealth(
            lastSeen: valid.map(\.timestamp).max(),
            workingCount: active.filter { $0.state == .working }.count,
            waitingCount: active.filter { $0.state == .waiting }.count,
            doneCount: active.filter { $0.state == .done }.count,
            expiredCount: valid.filter { $0.state != .idle }.count - active.count,
            invalidCount: ignoredFileCount + signals.count - valid.count
        )
    }
}

public struct StudioAgentHealth: Equatable, Sendable {
    public let lastSeen: TimeInterval?
    public let workingCount: Int
    public let waitingCount: Int
    public let doneCount: Int
    public let expiredCount: Int
    public let invalidCount: Int
}

public enum StudioAgentSignalReader {
    // Filesystem enumeration and descriptor reads must not block AppKit.
    // One serial utility queue also keeps diagnostic and polling scans from overlapping.
    private static let readQueue = DispatchQueue(label: "GlowLogoStudio.agent-signals", qos: .utility)

    public static func readAsync(directory: URL, maxSignals: Int = 256,
                                 now: TimeInterval = Date().timeIntervalSince1970) async -> StudioAgentSignalSnapshot {
        await withCheckedContinuation { continuation in
            readQueue.async {
                continuation.resume(returning: read(directory: directory, maxSignals: maxSignals, now: now))
            }
        }
    }

    private static var keys: Set<URLResourceKey> {
        [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
    }

    /// SHA-256 names from agent_signal.py. Ignore unrelated JSON and symlinks before sorting.
    public static func isSignalFilename(_ name: String) -> Bool {
        guard name.hasSuffix(".json") else { return false }
        let hash = name.dropLast(5).utf8
        return hash.count == 64 && hash.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    /// Each poll lists metadata once, sorts only compatible candidates and reads at most
    /// 512 small files, keeping at most 256 decoded signals. Old files are not deleted.
    public static func read(directory: URL, maxSignals: Int = 256,
                            now: TimeInterval = Date().timeIntervalSince1970) -> StudioAgentSignalSnapshot {
        let limit = min(max(maxSignals, 1), 256)
        let dirFD = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else { return .init(directoryAvailable: false, signals: [], ignoredFileCount: 0, truncated: false) }
        defer { close(dirFD) }
        var info = stat()
        guard fstat(dirFD, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR,
              info.st_uid == geteuid(), (info.st_mode & 0o022) == 0,
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        else { return .init(directoryAvailable: false, signals: [], ignoredFileCount: 0, truncated: false) }

        var ignored = 0
        var candidates: [(URL, Date)] = []
        for file in files {
            guard isSignalFilename(file.lastPathComponent),
                  let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, size > 0 && size < 4096
            else { ignored += 1; continue }
            candidates.append((file, values.contentModificationDate ?? .distantPast))
        }
        candidates.sort {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.0.lastPathComponent < $1.0.lastPathComponent
        }
        let decoder = JSONDecoder()
        var signals: [StudioAgentSignal] = []
        var examined = 0
        for (file, _) in candidates.prefix(512) {
            if signals.count == limit { break }
            examined += 1
            guard let data = StudioLocalFile.read(name: file.lastPathComponent, relativeTo: dirFD, maxBytes: 4095),
                  let signal = try? decoder.decode(StudioAgentSignal.self, from: data),
                  signal.timestamp.isFinite, signal.timestamp >= 0, signal.timestamp <= now + 5
            else { ignored += 1; continue }
            signals.append(signal)
        }
        return .init(directoryAvailable: true, signals: signals,
                     ignoredFileCount: ignored, truncated: examined < candidates.count)
    }
}

/// Bounded descriptor-based reads for the two local integration signals. Check the
/// opened descriptor, not only path metadata, and never block on a FIFO or follow a symlink.
enum StudioLocalFile {
    static func read(name: String, relativeTo directory: Int32 = AT_FDCWD, maxBytes: Int) -> Data? {
        let fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == geteuid(), (info.st_mode & 0o022) == 0,
              info.st_size > 0, info.st_size <= maxBytes else { return nil }
        var bytes = [UInt8](repeating: 0, count: maxBytes + 1)
        var total = 0
        while total < bytes.count {
            let count = bytes.withUnsafeMutableBytes { buffer in
                Darwin.read(fd, buffer.baseAddress!.advanced(by: total), buffer.count - total)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if count == 0 { break }
            total += count
        }
        guard total > 0, total <= maxBytes else { return nil }
        return Data(bytes.prefix(total))
    }
}
