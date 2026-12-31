# v1.0.0 validation / 验证记录

2026-12-31 · Apple silicon · Xcode 27.3 · build 26.

- 382 Swift regression tests + 8 Python integration tests passed. Static packaging/staging checks passed.
- Chinese and English UI smoke: all lighting modes, smart-power constraints, brightness coordination, animation speeds, About layout, six open/reopen/close rounds in each language, Morse preview, AI preview/timeout/save/cancel, menu-tracking deferral.
- Full native ARM64 application includes three WidgetKit/App Intents actions. Host and extension bundle version 1.0.0, build 26; strict deep ad-hoc signatures verified. Anonymized release build paths and stripped debug symbols before signing; final bundle checked for private builder paths.
- The full release embeds the official repository (gaoxinkevin/GlowLogoStudio). Check for updates is manual or opt-in; no Sparkle binary, no automatic installation. Default source build stays offline.
- Release and clean source archives verified for integrity and SHA-256. README uses cropped controls screenshots and the independently designed application icon. 
- Still outside automated coverage: LED on all compatible physical devices; actual macOS Control Center clicking and registration; permissions/audio inputs; real multi-desktop behavior; Developer ID signing, Apple notarization and signed automatic upgrades.

完整历史见 [CHANGELOG](../CHANGELOG.md)，实机测试与构建方法见 [BUILD](BUILD.md)。此记录不是所有设备兼容证明或完整安全审计。
