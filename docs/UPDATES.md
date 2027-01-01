# 更新发布 / Releasing updates

完整发行版内置 Sparkle 2.11.2：更多设置 → 自动更新，可独立选择每日检查以及自动下载并安装通过 EdDSA 验签的版本。两项默认关闭；旧版每日检查偏好保留，但不会授权自动安装。安装通常发生在正常退出时，必要时重启。未公证的更新可能仍需 macOS 确认。未集成 Sparkle 的早期版本仍需手动升级。签名源通过官方 GitHub 维护；默认源码构建不联网。

The full release includes Sparkle. Both automatic checks and automatic installation are opt-in. Old check-only permission does not authorize installation. The signed feed is maintained in the official GitHub repository. By default, source builds remain offline. No system-wide security settings are changed.

## Build & sign / 构建及签名

Sparkle verifies the signed appcast, signature before archive extraction, and bundle identifier. Package updates, signature-failure fallback and pre-extraction key rotation are disabled. Developer ID and notarization are preferred for public distribution. The explicit free ad-hoc profile omits hardened runtime for the host and Sparkle (Team-ID library validation would prevent the embedded framework from loading); the independent Control Center extension remains hardened. Ad-hoc signing is not Apple notarization.

1. Obtain the pinned official [Sparkle 2.11.2 SDK](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2). Verify the SHA-256 in scripts/build-common.sh; preserve its licenses.
2. Use official `bin/generate_keys --account <your-account>` to create a dedicated EdDSA key on the maintainer's Mac. Its private key stays in the login Keychain; only the public key belongs in the app. Securely back up the key. Never commit or export it to the checkout, app archive or GitHub.
3. Build the full controls app with stable bundle ID and monotonic build number:

```sh
STUDIO_GITHUB_REPOSITORY='OWNER/REPO' \
STUDIO_SPARKLE_ARCHIVE='/path/to/Sparkle-2.11.2.tar.xz' \
STUDIO_UPDATE_FEED_URL='https://raw.githubusercontent.com/OWNER/REPO/main/updates/control-center.xml' \
STUDIO_UPDATE_PUBLIC_KEY='<base64 EdDSA PUBLIC key>' \
STUDIO_ADHOC_SIGNED_UPDATES=1 \
make controls
```

For Developer ID distribution, replace the ad-hoc switch with `SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)'`. The menu-only variant requires a separate signed feed and key; the free profile is restricted to full controls builds. See [Sparkle documentation](https://sparkle-project.org/documentation/).

4. Check the bundle without starting the lighting controller or accessing the network:

```sh
codesign --verify --strict --deep build/GlowLogoStudio.app
build/GlowLogoStudio.app/Contents/MacOS/LogoLight --studio-update-diagnose
ditto -c -k --sequesterRsrc --keepParent build/GlowLogoStudio.app "GlowLogoStudio-$(cat VERSION).zip"
python3 scripts/sign-update-feed.py --sdk-archive /path/to/Sparkle-2.11.2.tar.xz \
  --account <your-account> --archive "GlowLogoStudio-$(cat VERSION).zip" \
  --output /path/to/staging/control-center.xml
```

The script validates the archived full bundle, key and feed, including when Python optimization is enabled. It signs and verifies the ZIP and signed appcast without publishing anything. Do not edit signed XML or repack the ZIP after signing. The archive name retains the version; the application inside is GlowLogoStudio.app.

5. With maintainer approval, publish the exact signed archive and checksum to the matching stable GitHub Release. Verify the uploaded asset digest; only then publish the signed appcast at updates/control-center.xml on the main branch. Test the full deployed upgrade, tamper rejection, offline failures, preserved preferences, Control Center registration and relaunch before each public release. If the signing key is lost, manually install a trusted build with a new key.

See [Sparkle publishing](https://sparkle-project.org/documentation/publishing/). Earlier builds without Sparkle require a manual upgrade; signed builds can use the published feed for newer compatible releases.
