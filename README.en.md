# GlowLogoStudio

<img src="docs/previews/app-icon.png" width="96" alt="GlowLogoStudio luminous L app icon">

**Turn your MacBook's illuminated logo into a light that reflects your workflow.**

English · [简体中文](README.md)

GlowLogoStudio is a local macOS menu bar utility for MacBook Pro models with a physically illuminated Apple logo. Control brightness and effects, or let the logo respond to local AI coding activity, battery state, charging, and sound.

> **v1.0.1 · Stable release.** Includes EdDSA-verified automatic installation via Sparkle. Ad-hoc signed, not Apple notarized.

<img src="docs/previews/menu-controls-en-dark.png" width="320" alt="GlowLogoStudio lighting modes and settings menu excerpt">

<sub>Offscreen render excerpt of the v1.0.0 lighting modes and settings menu, excluding the hardware-logo preview; not a live hardware photograph.</sub>

## Features

| Feature | What it does |
| :--- | :--- |
| Lighting | On/off, brightness, battery brightness, charging breathing; steady, breathe, pulse, heartbeat, double flash, lighthouse, candle, and Morse code |
| AI status light | Optional local Codex and Claude Code hooks; four customizable appearances, previews and multi-session priorities |
| Smart power management | Optional quiet-hour dimming, battery-power cap, low-battery suppression and lock-screen pause |
| Sound response | System audio or microphone; volume response, bass-onset detection (approximately 30–180 Hz), adjustable sensitivity |
| Control Center | Logo toggle, lighting mode cycle (including AI), brightness cycle |
| Version management | Check for updates, daily checks, optional signed automatic installation and About; offline by default |
| Timed pause | Darken for 10/30/60/120 minutes or a custom 1–1440 minutes, then resume without changing the switch or mode |
| Personalization | Hide the menu bar icon, compact menu, Simplified Chinese by default or English after relaunch, launch at login, optional lid-closed lighting under supported conditions |

GlowLogoStudio builds on [Ark0N/LogoLight](https://github.com/Ark0N/LogoLight), inheriting its hardware interface and core lighting effects. Its main additions are customizable four-state AI lighting, power-saving policies, expanded sound response, a compact bilingual menu and additional Control Center shortcuts. See the [feature comparison](docs/COMPARISON.md).

[Download v1.0.1](https://github.com/kevin1996x/GlowLogoStudio/releases/tag/v1.0.1) · [Changelog](CHANGELOG.md).

## Quick start

### 1. Check compatibility

| Component | Requirement |
| :--- | :--- |
| Hardware | MacBook Pro with a controllable, physically illuminated logo / PROLED XDR display; not every MacBook supports it |
| Main app | macOS 14+ deployment target; actual development testing has been on Apple silicon and macOS 27.3.1 |
| Sound mode | macOS 14.2+ and appropriate system audio or microphone permissions |
| Control Center | macOS 26+; full Xcode 26+ is required to build the extension |
| Toolchain | Swift 6, Xcode or Command Line Tools providing a macOS 26+ SDK; Python 3.8+ for optional AI hooks |

GlowLogoStudio uses undocumented CoreBrightness APIs. macOS updates may break compatibility, and a deployment target is not proof of device coverage. Do not disable SIP, bypass Gatekeeper, or elevate privileges simply to control the logo.

### 2. Install the app (recommended full variant)

| Release asset | Contents |
| :--- | :--- |
| [`GlowLogoStudio-1.0.1.zip`](https://github.com/kevin1996x/GlowLogoStudio/releases/download/v1.0.1/GlowLogoStudio-1.0.1.zip) | Full app including the macOS Control Center extension |
| [`GlowLogoStudio-1.0.1-source.zip`](https://github.com/kevin1996x/GlowLogoStudio/releases/download/v1.0.1/GlowLogoStudio-1.0.1-source.zip) | Source, build scripts and documentation for review and development |

Download the full ZIP from this project's [GitHub Releases](https://github.com/kevin1996x/GlowLogoStudio/releases), extract it, and drag `GlowLogoStudio.app` into Applications. Quit other logo-control apps, then launch GlowLogoStudio.

**First launch:** This version is not notarized by Apple. If macOS reports an unidentified developer or missing notarization, only after verifying the source and file integrity and accepting the risks, follow [Apple's official instructions](https://support.apple.com/en-us/102445): attempt to open the app, then select System Settings → Privacy & Security → Open Anyway and confirm the per-app exception. If macOS reports malware, a damaged download, or a managed-device policy restriction, stop and investigate. Do not disable Gatekeeper or SIP or remove quarantine attributes. If you prefer not to accept the risk, review and build from source locally.

**Upgrade and uninstall:** Quit the previous build and keep a backup outside Applications. The renaming preserves the existing bundle ID, preference keys and AI state directory, so existing hooks still work if their script paths remain valid. Do not run both versions. To uninstall, disable launch at login, quit, remove Control Center controls if desired, and delete the app. Remove manually configured AI hooks separately.

### 3. Build from source

On a Mac, from the project root:

```sh
make app
open build/GlowLogoStudio-MenuBar.app
```

For the optional Control Center extension, use:

```sh
make controls
open build/GlowLogoStudio.app
```

Both use local ad-hoc signing by default. The build does not install or overwrite your existing app. Quit other logo-controlling utilities before running either build, and run only one variant at a time. See the [build guide](docs/BUILD.md) for toolchain, signing, updates, and troubleshooting.

### 4. Use the menu

Click the GlowLogoStudio menu bar icon to open controls; Option-click it for a quick logo toggle. Adjust the main brightness, choose an effect, or enable AI mode. Main brightness at 0% is the minimum level, not the logical off switch; AI brightness at 0% temporarily darkens the light. Animation speed, sound settings and pause are directly accessible; Battery-follow and charging breathing are side by side on the home card; More settings groups power, lid behavior, application preferences and version management.

- **Pause lighting:** choose 10, 30, 60 or 120 minutes, or enter a custom whole-minute duration from 1 to 1440. The deadline counts elapsed sleep time; Resume now or expiry re-evaluates other restrictions. The pause is local to the current app run. The Control Center toggle continues to represent the logical switch.
- **Hide icon:** choose More settings → Hide menu bar icon and confirm. Background launches retain the hidden choice. Reopen the already running app to restore the icon; if the app is not running, launch it and open it again. This recovery path still needs testing on the target Mac.

In this release, native checkmarks in More settings reflect the saved automatic-update, launch-at-login, and hide-icon settings. A dash indicates pending system login-item approval. Disabling a setting or restoring the icon clears its checkmark.

## Lighting modes

| Mode | Visual effect |
| :--- | :--- |
| Steady | Stable brightness |
| Breathe | Smooth rise and fall |
| Pulse | Brief rise followed by a fade |
| Heartbeat | A paired beat followed by a pause |
| Double flash | Two short flashes with a longer gap |
| Lighthouse | Periodic bright flash |
| Candle | Gentle, irregular brightness |
| AI agent | Local event state and configured effects |
| Sound | Audio level or bass onsets |
| Morse code | Dots, dashes and gaps with live preview |

Hover over a mode for its description. Manual animations have six speeds; AI uses per-state settings and sound has no global animation speed.

## Local AI lighting

| Tool | Current compatibility |
| :--- | :--- |
| Codex, Claude Code | Built-in local hook adapters, all four states after setup |
| DeepSeek Harness | Experimental official bridges may support working/done; configuration and verification needed |
| WorkBuddy / CodeBuddy | CodeBuddy CLI events can be adapted; WorkBuddy desktop compatibility unverified |
| Gemini CLI | Official hooks available, a new adapter is needed; web chat is not directly supported |

See the [AI integration guide](docs/AI-HOOKS.md) for events, limitations and official links. 

Enable the AI agent tile in the menu. The default mapping is:

| State | Default appearance |
| :--- | :--- |
| Idle / interrupted | Steady |
| Working | Breathe |
| Needs approval | Pulse |
| Turn completed | Heartbeat for about 10 seconds |

In AI settings, configure each state's effect (including off), brightness (0–100% in 5% steps or battery-capped), and animation speed (0.5–2×). Set completion duration to 3–60 seconds. Previews do not save changes automatically or force on a manually switched-off logo.

Multiple-session priority: approval > working > completed > idle. Completion refers to the end of a turn, not the whole project. Charging breathing is suspended while AI mode is active; the disabled home checkbox shows the saved preference, which is restored on exit.

Generate a local hook configuration and manually review and merge it into your existing tool settings using the [AI hook guide](docs/AI-HOOKS.md). The app does not install or trust hooks on your behalf.

```sh
python3 integrations/agent_signal.py --config codex
python3 integrations/agent_signal.py --config claude
```

The guide also includes manual signals for testing without an AI client. Hooks executing in remote or cloud environments are not automatically relayed to your Mac.

## Control Center shortcuts

Open the Control Center build, edit controls in macOS and search for GlowLogoStudio. Add any of these independently:

| Control | Behavior |
| :--- | :--- |
| Logo toggle | Switch lighting on/off |
| Lighting mode | Cycle steady → breathe → pulse → heartbeat → double flash → lighthouse → candle → AI agent |
| Brightness | Cycle 10% → 25% → 50% → 75% → 100% → battery level |

Selecting a fixed level disables global battery brightness; AI-owned brightness blocks manual edits; choosing a manual effect leaves AI mode without starting microphone input. Brightness or effect adjustments never turn a manually switched-off logo on. AI, battery and power limits still constrain the actual brightness.

## Privacy and safety

- The last Morse message and app preferences are stored locally; avoid entering sensitive text you do not want retained.
- The local AI bridge writes only state and timestamp, using a hashed session identifier as the filename; it stores no chat, prompts or source code and makes no network requests.
- Sound is analyzed in memory only when sound mode is active, not recorded to disk or uploaded. Microphone access requires separate permission.
- Power policies temporarily limit lighting without changing stored brightness or the manual on/off choice. Lid-closed lighting can keep the Mac awake and increase heat or power draw; never put an awake Mac in a bag.
- Update checks contact only the configured GlowLogoStudio release source on a manual check or opt-in schedule. No lighting, sound, or AI data is uploaded. Sparkle distribution updates require signatures.
- The app entry point disables the upstream administrator and passwordless sudoers fallback. It does not automatically elevate privileges when unsupported.

See [security and privacy](SECURITY.md).

## Updates

More settings → Check for updates / Automatic updates / About. The full v1.0.0 GitHub Release build is configured with this project's official repository. You can check stable releases manually or opt into daily notifications, then visit Releases to download the update yourself. It does not automatically download or install updates. Default source builds have no repository configured, perform no network update checks, and do not check LogoLight releases. Full 1.0.1 includes Sparkle 2.11.2: opt into daily checks and separately automatic downloading and installation of EdDSA-authenticated releases, normally on quit. Both default to off; previous check-only consent does not grant installation permission. Online upgrades require the signed feed and a newer signed release. Unnotarized apps may still require macOS approval. See the [update publishing guide](docs/UPDATES.md).

## FAQ

- **Logo stays dark?** Confirm that the Mac has a physical illuminated logo, the private hardware API works, and other logo utilities have quit. A deployment target is not proof of hardware compatibility.
- **Brightness is disabled?** Battery following, AI-owned brightness or a currently active power/pause policy can take over brightness and show the effective level. Switch modes or clear the relevant rule to restore manual control.
- **AI status does not change?** Check AI mode, hook trust/configuration, brightness and power settings; consult the hook guide above. Cloud hooks do not automatically relay to the Mac.
- **Sound mode does not respond?** Check the selected audio input and system permissions. Do not disable system security.
- **Control Center controls are missing?** Run the full build on macOS 26+. Remove an older AI-only control manually; AI is now included in the mode cycle.
- **Menu icon disappeared?** The hide-icon setting may be on. Reopen the running app to show it; the recovery path still needs target-device verification.
- **Why aren't updates downloaded automatically?** This version checks and notifies only; signed auto-install is not enabled. Download updates manually from GitHub Releases.
- **Why is the logo dark with the lid closed?** Lid behavior depends on power, system sleep and private interfaces. Do not disable protections or force the Mac to stay awake as a workaround.

## Tests and development

```sh
make test-portable  # Linux / macOS: Python hooks and static build checks
make test           # macOS: portable checks plus Swift tests
```

v1.0.1 native validation: all 383 Swift and 8 Python tests passed, along with bilingual UI smoke checks. See [validation](docs/VALIDATION.md) and the [release-candidate code and security review](docs/RELEASE-REVIEW.md).

Physical LED effects, icon recovery, real audio and Control Center interaction still require live testing. See the [validation record](docs/VALIDATION.md).

Developer docs: [architecture](docs/ARCHITECTURE.md) · [build & release checklist](docs/BUILD.md) · [roadmap](docs/ROADMAP.md) · [feature comparison](docs/COMPARISON.md).

Keep personal hook configurations, session data, signing credentials, build artifacts and private paths out of any public repository.

### Development and contribution

- `Sources/LogoLightCore/`: hardware, effects, safe local reads, IPC and power policy.
- `Sources/LogoLight/`: AppKit menu, settings, preview and updates.
- `Sources/LogoLightTests/`: Swift regression tests using simulated hardware and audio.
- `Controls/`: WidgetKit and App Intents extension.
- `integrations/`, `scripts/` and `Resources/`: local hooks, build/test scripts, icons and localization.
- Add regression tests for changes, run `make test`, and validate on target hardware. Keep both languages and MIT attribution current. Forks should use independent bundle IDs, release sources and branding; never reuse private signing keys.

## Support the developer <a id="support"></a>

GlowLogoStudio remains free and open source. If it helps you, consider [voluntary custom-amount support on Afdian](https://afdian.com/a/kevin1996) for ongoing development and maintenance. Sponsorship does not restrict or unlock any features; creator verification and payment availability are determined by Afdian.

A GitHub star, issue report, code contribution, or sharing the project is equally appreciated. Thank you for your support!

## Credits and license

GlowLogoStudio is an independent derivative of [Ark0N/LogoLight](https://github.com/Ark0N/LogoLight) under the MIT License, pinned to commit [5572bd8](https://github.com/Ark0N/LogoLight/tree/5572bd8c88ab1a380ed026c198a3ca1270f2e40c) (upstream version 1.4.1). Thanks to its author and contributors for the original hardware research, lighting engine and application framework.

It is not a from-scratch implementation and contains no paid Backglow code. It is not affiliated with Apple, Backglow or other third-party products. The app uses a distinct redesigned luminous L icon while retaining the upstream license and attribution.

MIT License · [Original license](LICENSE) (Copyright © 2026 Ark0N) · [Attribution notice](NOTICE.md)

**Name and marks:** GlowLogoStudio is an independent project name; preliminary public search found no obvious exact-name software, but is not formal trademark clearance. Apple, Mac and MacBook Pro are Apple Inc. trademarks referenced for compatibility only. The app uses its own L application icon. The home, Morse and AI previews use the system Apple symbol solely to depict the physical logo light; this is not product branding or affiliation. This description is not a license for the symbol or a guarantee of trademark clearance. See [NOTICE](NOTICE.md) and the [release review](docs/RELEASE-REVIEW.md).
