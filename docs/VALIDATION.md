# v1.0.1 (build 28) signed update release / 验证记录

2026-12-31 · 383 Swift and 8 Python tests passed (391); Chinese and English UI smoke passed. Full ARM64 bundle includes all three native Control Center actions, stable bundle identifier, Sparkle 2.11.2, and the original app icon. Strict nested code signatures verified; read-only packaged executable diagnostic reports sparkleLoaded=true and signedFeedConfigured=true. Actual release archive and appcast signed with the dedicated Keychain key; both signatures verify and intentionally modified copies of the ZIP and signed version in the appcast were rejected. Checked default-off preferences, embedded public key and HTTPS source, app bundle name, privacy and Sparkle license. The independent Control Center extension retains hardened runtime; free ad-hoc updater host/Sparkle omit hardening for framework loading. Earlier isolated Sparkle upgrade with the same pinned framework completed download, verification, install on quit and relaunched the replacement process. The live HTTPS upgrade from this release to a future release, physical hardware, Control Center registration after actual upgrade and Apple notarization remain outside current validation. No real lighting preferences or installed app changed.

# v1.0.1 (build 27) local candidate / 本地候选验证

2026-12-31 · 382 Swift tests and 8 Python tests passed (390). Chinese and English UI smoke verify all eight native on/off combinations across Auto updates, Launch at Login and Hide menu icon, a separate pending-approval state, and clearing checks after disabling/restoring. Automatic update preference smoke uses its own disposable defaults suite; no real preferences, login item or hardware were changed. Existing About open/reopen/close, lighting power, Morse and speed tests still pass. The local candidate uses the canonical new GitHub owner for checking, but has not been published. Full release bundle is now unversioned GlowLogoStudio.app; ZIP/source archive versioned. Physical hardware, real system login-item authorization and actual menu interactions remain for user testing.

# v1.0.0 validation / 验证记录

2026-12-31 · Apple silicon · Xcode 27.3 · build 26.

- 382 Swift regression tests + 8 Python integration tests passed. Static packaging/staging checks passed.
- Chinese and English UI smoke: all lighting modes, smart-power constraints, brightness coordination, animation speeds, About layout, six open/reopen/close rounds in each language, Morse preview, AI preview/timeout/save/cancel, menu-tracking deferral.
- Full native ARM64 application includes three WidgetKit/App Intents actions. Host and extension bundle version 1.0.0, build 26; strict deep ad-hoc signatures verified. Anonymized release build paths and stripped debug symbols before signing; final bundle checked for private builder paths.
- The full release embeds the official repository (kevin1996x/GlowLogoStudio). Check for updates is manual or opt-in; no Sparkle binary, no automatic installation. Default source build stays offline.
- Release and clean source archives verified for integrity and SHA-256. README uses cropped controls screenshots and the independently designed application icon. 
- Still outside automated coverage: LED on all compatible physical devices; actual macOS Control Center clicking and registration; permissions/audio inputs; real multi-desktop behavior; Developer ID signing, Apple notarization and signed automatic upgrades.

完整历史见 [CHANGELOG](../CHANGELOG.md)，实机测试与构建方法见 [BUILD](BUILD.md)。此记录不是所有设备兼容证明或完整安全审计。
