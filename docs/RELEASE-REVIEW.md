# 1.0.0 发布前检查 / Release review

2026-12-31 · Initial GitHub release. Static review, native tests and packaging validation; not a formal audit.

## 代码和安全 / Code and security

| 审查项 / Area | 修正 / Resolution |
| --- | --- |
| AI Hook JSON | 文件目录和打开后的文件检查属主、写入权限与类型；拒绝符号链接、FIFO、超长文件。有界读取与原会话筛选规则保持兼容。 / Descriptor-based, nonblocking reads with owner, permissions, type and size validation. |
| Codeman 协作标记 | 同一有界读取器（32 字节上限）；进程 UID 与当前用户一致。进程名仍仅是友好协作协议。 / Same reader, UID verified; process name is not authentication. |
| 电源策略启动 | 恢复动画前预计算限制，避免启动不应开始的声音采集；模拟回归覆盖抑制、恢复。 / Apply initial policy before animation or sound capture. |
| 更新元数据 | 禁止重定向，响应流最多 2 MB，固定发布源。 / Reject redirects, bound streaming response, pinned repository. |
| Control Center IPC | 拒绝带负载的请求、未知请求与非法回复；兼容旧版本协议。非认证的本机信号，不是同一登录用户的安全边界。 / Reject payloads and malformed replies; preserve legacy protocol. |
| 可选 Sparkle 更新 | 固定官方 2.11.2 SDK 归档 SHA-256；使用私有暂存目录；仅 release，Developer ID Application 或显式完整包 EdDSA ad-hoc；签名 feed、解包前验证、绑定 bundle ID，禁止验证降级和解包前密钥轮换。 / Pinned SDK, release build, required signing and strict validation. |
| 权限与隐私 | 默认 App 无管理员命令回退、无 Sparkle 框架，公开版仅配置官方 GitHub 发布源；声音不写入录音文件，AI 状态不含聊天内容。 / No privileged fallback, no bundled updater; public build has the official repository configured for optional release checks. |
| 可维护性 | 两类安全本地文件读操作归一；中英文 README、构建、架构和变更记录同步。 / Shared reader and aligned documentation. |

The review is static and test-based, not a complete formal security audit; local same-user denial of service, changes in undocumented CoreBrightness APIs, actual hardware behavior, and future signed update deployment still require appropriate testing.

## License and attribution / 许可和署名

- Original MIT text and copyright retained in LICENSE; upstream [fixed baseline](https://github.com/Ark0N/LogoLight/tree/5572bd8c88ab1a380ed026c198a3ca1270f2e40c) and derivation in NOTICE.md. The icon is original luminous L artwork built using the retained MIT-licensed generator; system symbols come from macOS.
- Optional Sparkle 2.11.2 [official license](https://github.com/sparkle-project/Sparkle/blob/2.11.2/LICENSE) includes all bundled third-party notices and is copied intact when enabled. [Security advisory](https://github.com/sparkle-project/Sparkle/security/advisories/GHSA-x8vx-9cjg-vr2f) explains the dependency version selection. The 1.0.0 public binary contains no bundled Sparkle.
- No claim of rights over third-party marks or proprietary software. See NOTICE.md.

## Name and publication / 名称与公开发布

2026-12-31: The owner selected **GlowLogoStudio**. Exact-name Chinese and English public web searches and [GitHub repository search](https://github.com/search?q=GlowLogoStudio&type=repositories) found no obvious exact-name product or repository. Previous development branding had same-name software and Apple glyph risks; the new name excludes Apple marks and uses the original luminous L application icon. The system Apple symbol appears solely in the three hardware-light previews (not the brand or application icon); graphic use may require separate trademark permission. Public README illustrations omit the hardware-logo preview. Similar descriptive words and unindexed uses may still exist.

This is a preliminary name search, not a legal opinion or worldwide trademark clearance. Before commercial/public brand registration, review relevant classes (notably downloadable software, class 9; services if relevant, class 42) using [USPTO](https://tmsearch.uspto.gov/), [WIPO](https://www.wipo.int/en/web/global-brand-database/index), [EUIPO](https://www.euipo.europa.eu/en/search), and [CNIPA](https://sbj.cnipa.gov.cn/sbj/sbcx/), including similar spellings. Do not assume domain availability. See [Apple guidelines](https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html) and [NOTICE](../NOTICE.md).

### Public release gates / 正式发布前
- Review name and symbol usage, especially before commercial distribution. The public release uses the selected independent brand, pinned repository and stable identifiers.
- Verify actual LED, UI, Control Center, permissions and upgrade behavior on a supported Mac.
- 1.0.1 integrates EdDSA signed updates; Developer ID and notarization remain unavailable. The local isolated update tested download, install and restart; production HTTPS publication and physical hardware migration remain unverified. Review current dependency advisories before each release.
- Retain licenses, published hashes, security reporting channel and source distribution. Retain the published source, release hash and reporting channel.


## 1.0.2 follow-up

Release-signing checks no longer depend on Python assertions; invalid metadata, SDK checksums, public-key mismatch and malformed signatures are rejected in normal and optimized Python. AI state scans run on a serial background queue with single-flight polling; the updated bridge prunes only validated old owned signals. See [the validation record](VALIDATION.md) for tests and remaining live-device limitations. This targeted follow-up is not a complete security audit.
