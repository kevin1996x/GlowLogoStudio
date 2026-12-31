import Foundation
import LogoLightCore

@MainActor
func studioUpdateTests(_ t: TestHarness) {
    t.test("release versions are numeric and ignore draft or prerelease tags") {
        t.expect(StudioReleaseVersion("v0.10.0")! > StudioReleaseVersion("0.9.9")!)
        t.expectEqual(StudioReleaseVersion("v0.8.0"), StudioReleaseVersion("0.8.0"))
        for tag in ["v0.8.0-beta.1", "0.8", "1.2.3.4", "v-1.2.3", "1.2.03", "1.2.999999999999999999999"] {
            t.expect(StudioReleaseVersion(tag) == nil, tag)
        }
    }
    t.test("update source must identify a real GitHub owner and repository") {
        t.expectEqual(StudioUpdateSource("owner/GlowLogoStudio")?.apiURL.absoluteString,
                      "https://api.github.com/repos/owner/GlowLogoStudio/releases/latest")
        for value in ["", "../repo", "owner/repo/third", "https://github.com/owner/repo", "owner/repo?x=y", "owner/repo#x", "owner/..", "owner /repo"] {
            t.expect(StudioUpdateSource(value) == nil, value)
        }
    }
    t.test("release results distinguish newer and current versions and reject foreign URLs") {
        let source = StudioUpdateSource("owner/GlowLogoStudio")!
        let current = StudioReleaseVersion("0.8.0")!
        func data(_ tag: String, _ url: String, draft: Bool = false, prerelease: Bool = false) -> Data {
            try! JSONSerialization.data(withJSONObject: ["tag_name":tag,"html_url":url,"draft":draft,"prerelease":prerelease])
        }
        let valid = "https://github.com/owner/GlowLogoStudio/releases/tag/v0.9.0"
        t.expectEqual(try StudioUpdateResult.evaluate(data("v0.9.0",valid), source: source, current: current), .available(version: "0.9.0", url: URL(string: valid)!))
        t.expectEqual(try StudioUpdateResult.evaluate(data("v0.7.3", "https://github.com/owner/GlowLogoStudio/releases/tag/v0.7.3"), source: source,current: current), .current)
        for url in ["https://example.com/owner/GlowLogoStudio/releases/tag/v0.9.0","https://github.com/other/GlowLogoStudio/releases/tag/v0.9.0","http://github.com/owner/GlowLogoStudio/releases/tag/v0.9.0","https://github.com/owner/GlowLogoStudio/releases/tag/v9.9.9"] {
            do { _ = try StudioUpdateResult.evaluate(data("v0.9.0",url), source: source,current: current); t.expect(false, url) } catch {}
        }
        for flags in [(true,false),(false,true)] {
            do { _ = try StudioUpdateResult.evaluate(data("v0.9.0",valid,draft: flags.0,prerelease: flags.1), source: source,current: current); t.expect(false, "unstable release") } catch {}
        }
    }
    t.test("signed updater settings normalize automatic installation and checking") {
        for checks in [false, true] {
            for installs in [false, true] {
                let preference = StudioUpdatePreferences(checks: checks, installs: installs)
                t.expectEqual(preference.checks, checks || installs)
                t.expectEqual(preference.installs, installs)
            }
        }
        t.expectEqual(StudioUpdatePreferences.migrate(legacyChecks: true), StudioUpdatePreferences(checks: true, installs: false))
        t.expectEqual(StudioUpdatePreferences.migrate(legacyChecks: false), StudioUpdatePreferences(checks: false, installs: false))
    }
    t.test("automatic checks are opt-in, configured and throttled to daily") {
        let now = Date(timeIntervalSince1970: 1000000)
        t.expect(!StudioUpdateSchedule.isDue(enabled: false, configured: true, last: nil, now: now))
        t.expect(!StudioUpdateSchedule.isDue(enabled: true, configured: false, last: nil, now: now))
        t.expect(StudioUpdateSchedule.isDue(enabled: true, configured: true, last: nil, now: now))
        t.expect(!StudioUpdateSchedule.isDue(enabled: true, configured: true, last: now.addingTimeInterval(-86399), now: now))
        t.expect(StudioUpdateSchedule.isDue(enabled: true, configured: true, last: now.addingTimeInterval(-86400), now: now))
    }
}
