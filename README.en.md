# GlowLogoStudio

<img src="docs/previews/app-icon.png" width="96" alt="GlowLogoStudio luminous L application icon">

**Turn your MacBook's illuminated logo into a light that reflects your workflow.**

English · [简体中文](README.md)

GlowLogoStudio is an independent, open-source native macOS menu bar utility for compatible MacBook Pro models with a physically illuminated logo. It responds to lighting settings, AI activity, sound and power state.

[Download latest release](https://github.com/kevin1996x/GlowLogoStudio/releases/latest) · [Changelog](CHANGELOG.md) · [Support development](#support)

<img src="docs/previews/menu-en-dark.png" width="320" alt="Full English GlowLogoStudio home menu: hardware logo preview, brightness, lighting effects and settings">

<sub>Offscreen AppKit rendering of the full home menu. The top shows the in-app light preview, not a photo of the physical hardware.</sub>

## Features

- **Ten modes:** steady, breathing, pulse, heartbeat, double flash, lighthouse, candle, AI agent, sound, and Morse code; main brightness, animation speed and live preview.
- **AI status light:** four independently customizable local Codex and Claude Code states, with multisession priority, brightness and speed.
- **Smart power management:** battery following, charging breathing, battery and quiet-hour brightness caps, low-battery suppression and lock-screen pause; timed pause of 1–1440 minutes with automatic or manual resume.
- **Sound response:** system audio or microphone, volume or bass-onset detection, adjustable sensitivity.
- **Quick controls:** three Control Center controls (switch, lighting mode, brightness); launch at login, hide menu bar icon, Simplified Chinese and English.

Based on [Ark0N/LogoLight](https://github.com/Ark0N/LogoLight), retaining the upstream hardware interface and core effects while adding AI, sound and power enhancements, bilingual UI and Control Center controls. See the [feature comparison](docs/COMPARISON.md).

## Compatibility

| Component | Requirement |
| --- | --- |
| Hardware | MacBook Pro with a controllable, physically illuminated logo; not every MacBook supports it |
| Main app | macOS 14+ deployment target; current full release is ARM64, development tested on Apple silicon with macOS 27.3.1 |
| Sound mode | macOS 14.2+ and applicable audio permissions |
| Control Center | macOS 26+; full Xcode 26+ required to build the extension |

The app uses undocumented CoreBrightness APIs; macOS updates may affect compatibility. A deployment target is not proof of real-device coverage. Do not disable SIP, Gatekeeper or elevate privileges solely to control the logo.

## Install and use

1. Download the full application ZIP from [GitHub Releases](https://github.com/kevin1996x/GlowLogoStudio/releases/latest). A source archive is available for review and development. Verify the published SHA-256 checksum.
2. Extract, move `GlowLogoStudio.app` to Applications, quit other logo-control utilities, then launch the app.
3. Click the menu bar icon to select effects and adjust brightness and speed; Option-click toggles the logo. With the full build, search for GlowLogoStudio in macOS Edit Controls to add the switch, lighting mode or brightness controls.

**Safety:** The current release is ad-hoc signed and not notarized by Apple. If macOS reports an unidentified developer, only after verifying the source and checksum and accepting the risks, follow [Apple's official instructions](https://support.apple.com/en-us/102445): attempt to open the app, then choose System Settings → Privacy & Security → Open Anyway and confirm the per-app exception. Stop and investigate malware, damaged-file or managed-device restrictions; do not remove quarantine attributes or disable protections. Alternatively, review and build from source.

Main brightness at 0% is the minimum level; manual off switches the light off, while AI 0% temporarily suppresses it. AI-owned brightness, battery following or active power rules can lock main brightness. Timed pause is local to the current app run and counts sleep time. If the menu icon is hidden, try reopening the running app; this recovery path still needs target-device testing. Quit and back up the older version before upgrading; run only one build. To uninstall, disable launch at login, remove controls as desired, quit and delete the app; remove manually configured hooks separately.

## AI integration

Direct adapters support local **Codex and Claude Code** hooks. Default appearances:

| State | Appearance |
| --- | --- |
| Idle / interrupted | Steady |
| Working | Breathe |
| Needs approval | Pulse |
| Turn completed | Heartbeat (10 seconds, adjustable) |

Keep the source hook script available, generate templates from the source root, review and **merge** them into existing client settings, then trust the hook as required by the client:

```sh
python3 integrations/agent_signal.py --config codex
python3 integrations/agent_signal.py --config claude
```

Approval takes precedence over working, completion and idle; completion means only the current turn ended. Hooks do not force on a manually switched-off logo. DeepSeek Harness experimental bridges may support partial events; CodeBuddy CLI needs adaptation, WorkBuddy desktop is unverified, and Gemini CLI needs a dedicated adapter. Web chats, remote machines and cloud tasks do not automatically relay local events. See the [AI integration guide](docs/AI-HOOKS.md).

## Updates and privacy

- Signed Sparkle updates in the full release offer independent opt-in daily checks and automatic download/install under More Settings → Auto Updates; both are off by default. Only official EdDSA-verified feeds and archives are accepted, usually installed on quit with a restart when needed. Non-notarized updates may still require macOS confirmation. Existing check permission does not authorize installs. Default source builds have no update feed and do not automatically access the network. See the [update publishing guide](docs/UPDATES.md).
- AI hooks store only local state and timestamps associated with hashed session IDs, not chats, prompts or code. No hook network requests or automatic approval. Sound is analyzed in memory, not recorded or uploaded; microphone permission is separate. Preferences and the last Morse message stay local.
- No automatic administrator commands. Lid-closed lighting may increase heat and power draw; never put an awake Mac in a bag. See [security and privacy](SECURITY.md).

## Build and contribute

Swift 6 and macOS 26+ SDK; AI hooks need Python 3.8+. From the source root:

```sh
make app          # build/GlowLogoStudio-MenuBar.app
make controls     # build/GlowLogoStudio.app (full Xcode)
make test         # macOS: Swift and Python tests
make test-portable # Linux/macOS: Python and static checks
```

Both build variants are locally ad-hoc signed by default; neither automatically installs or overwrites an existing app. Source layout: `Sources/LogoLightCore/` (hardware and logic), `Sources/LogoLight/` (AppKit), `Sources/LogoLightTests/` (tests), `Controls/` (WidgetKit), `integrations/` (hooks), `scripts/` (build tools).

Issues and PRs are welcome. Add regression tests, verify on target hardware, maintain both languages, and keep personal hook settings, session data, build artifacts and signing credentials out of the repository. Forks should have independent bundle IDs, feeds, branding and signing keys.

[Build guide](docs/BUILD.md) · [Architecture](docs/ARCHITECTURE.md) · [Validation](docs/VALIDATION.md) · [Release security review](docs/RELEASE-REVIEW.md) · [Roadmap](docs/ROADMAP.md)

## Support development <a id="support"></a>

This project is free and open source. If it helps your workflow, [support development on Afdian with an amount of your choice](https://afdian.com/a/kevin1996). Sponsorship is voluntary, unlocks or restricts no features, and payment/creator verification status is subject to the platform. Stars, issues, PRs and sharing are equally welcome.

## Credits and license

Based on MIT-licensed [Ark0N/LogoLight](https://github.com/Ark0N/LogoLight), pinned to [5572bd8](https://github.com/Ark0N/LogoLight/tree/5572bd8c88ab1a380ed026c198a3ca1270f2e40c). Thanks to its author and contributors. No paid Backglow code is included.

MIT · [Original license](LICENSE) (Copyright © 2026 Ark0N) · [Attribution](NOTICE.md)

GlowLogoStudio uses its independent L icon; the system Apple symbol in home, AI and Morse previews only depicts the physical light, not product branding. Apple, Mac and MacBook Pro are trademarks of Apple Inc., referenced for compatibility only. The project is not an official Apple product or affiliated with Apple; this statement is not a graphic-use license or trademark clearance.
