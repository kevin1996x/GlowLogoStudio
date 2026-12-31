import Foundation

/// GlowLogoStudio is deliberately unprivileged: unsupported private API fails closed.
public struct StudioNoAdminShell: AdminShell {
    public init() {}
    public func run(script: String, prompt: String) throws {
        throw LogoLightError.commandFailed(exitCode: 1, message: "Direct logo control is unavailable. GlowLogoStudio will not invoke administrator commands.")
    }
}
public struct StudioNoSudo: PasswordlessSudo {
    public init() {}
    public func run(_ command: PrivilegedCommand) async throws {
        throw LogoLightError.commandFailed(exitCode: 1, message: "Administrator commands are disabled in GlowLogoStudio.")
    }
    public func canRun(_ command: PrivilegedCommand) async -> Bool { false }
}
