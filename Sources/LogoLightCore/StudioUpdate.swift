import Foundation

/// The app only recognizes stable three-component release tags, not lexicographic version strings.
public struct StudioReleaseVersion: Equatable, Comparable, Sendable, CustomStringConvertible {
    private let parts: [Int]
    public init?(_ text: String) {
        let value = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3, fields.allSatisfy({ field in
            !field.isEmpty && field.utf8.allSatisfy { (48...57).contains($0) }
                && (field.count == 1 || field.first != "0")
        }) else { return nil }
        let numbers = fields.compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        parts = numbers
    }
    public var description: String { parts.map(String.init).joined(separator: ".") }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
}

/// Release source is pinned at build time; never infer it from the upstream project.
public struct StudioUpdateSource: Equatable, Sendable {
    public let repository: String
    public init?(_ repository: String) {
        let components = repository.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 2, components.allSatisfy({ value in
            !value.isEmpty && value != "." && value != ".." && value.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 95].contains($0)
            }
        }), components[0].utf8.allSatisfy({ $0 != 46 && $0 != 95 }) else { return nil }
        self.repository = repository
    }
    public var apiURL: URL { URL(string: "https://api.github.com/repos/\(repository)/releases/latest")! }
    public var projectURL: URL { URL(string: "https://github.com/\(repository)")! }
    public func releaseURL(tag: String) -> URL { projectURL.appendingPathComponent("releases").appendingPathComponent("tag").appendingPathComponent(tag) }
}

public enum StudioUpdateResult: Equatable, Sendable {
    case current
    case available(version: String, url: URL)

    public enum Failure: Error, Equatable { case invalidRelease, notPublished, httpStatus(Int), invalidResponse }
    private struct Release: Decodable {
        let tag_name: String
        let html_url: String
        let draft: Bool
        let prerelease: Bool
    }

    public static func evaluate(_ data: Data, source: StudioUpdateSource, current: StudioReleaseVersion) throws -> Self {
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease,
              let version = StudioReleaseVersion(release.tag_name),
              let url = URL(string: release.html_url) else { throw Failure.invalidRelease }
        let expected = source.releaseURL(tag: release.tag_name)
        guard url.absoluteString == expected.absoluteString else { throw Failure.invalidRelease }
        return version > current ? .available(version: version.description, url: expected) : .current
    }

    public static func check(source: StudioUpdateSource, current: StudioReleaseVersion) async throws -> Self {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: StudioNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: source.apiURL, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("GlowLogoStudio/\(current)", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == source.apiURL else { throw Failure.invalidResponse }
        if http.statusCode == 404 { throw Failure.notPublished }
        guard http.statusCode == 200 else { throw Failure.httpStatus(http.statusCode) }
        let limit = 2_000_000
        guard http.expectedContentLength <= Int64(limit) else { throw Failure.invalidResponse }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.invalidResponse }
            data.append(byte)
        }
        return try evaluate(data, source: source, current: current)
    }
}

/// Automatic installation always implies automatic checking. Legacy checking
/// permission does not grant permission to install updates.
public struct StudioUpdatePreferences: Equatable, Sendable {
    public let checks: Bool
    public let installs: Bool
    public init(checks: Bool, installs: Bool) {
        self.checks = checks || installs
        self.installs = installs
    }
    public static func migrate(legacyChecks: Bool) -> Self {
        Self(checks: legacyChecks, installs: false)
    }
}

public enum StudioUpdateSchedule {
    public static func isDue(enabled: Bool, configured: Bool, last: Date?, now: Date) -> Bool {
        guard enabled, configured else { return false }
        guard let last else { return true }
        let elapsed = now.timeIntervalSince(last)
        return elapsed >= 86400 || elapsed < 0
    }
}

/// A moved or redirected repository requires the maintainer to explicitly reconfigure the release
/// source rather than silently sending requests to another origin.
private final class StudioNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
