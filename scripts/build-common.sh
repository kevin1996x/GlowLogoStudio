#!/bin/sh
# Shared build helpers, sourced from GlowLogoStudio's macOS packaging scripts.
# Build products are staged and signed before moving into their final path.

die() {
    printf '%s\n' "error: $*" >&2
    exit 2
}

require_macos() {
    [ "$(uname -s)" = Darwin ] || die "Building GlowLogoStudio requires macOS. Run 'make test-portable' here."
}

# VERSION and BUILD_NUMBER are kept in one place for both bundle variants.
load_build_metadata() {
    VERSION="${VERSION:-$(cat VERSION)}"
    BUILD_NUMBER="${BUILD_NUMBER:-$(cat BUILD_NUMBER)}"
    BUNDLE_ID="${BUNDLE_ID:-local.logostudio.LogoStudio}"
    SIGN_IDENTITY="${SIGN_IDENTITY:--}"
    STUDIO_GITHUB_REPOSITORY="${STUDIO_GITHUB_REPOSITORY:-}"
    if [ -n "$STUDIO_GITHUB_REPOSITORY" ]; then
        printf '%s\n' "$STUDIO_GITHUB_REPOSITORY" | grep -Eq '^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$' \
            || die "STUDIO_GITHUB_REPOSITORY must be OWNER/REPO."
        case "$STUDIO_GITHUB_REPOSITORY" in */.|*/..) die "Invalid repository.";; esac
    fi
    [ -z "${STUDIO_SPARKLE_SDK:-}" ] || die "Use STUDIO_SPARKLE_ARCHIVE (verified official SDK archive), not an extracted SDK directory."
    STUDIO_SPARKLE_SDK=""
    STUDIO_SPARKLE_ARCHIVE="${STUDIO_SPARKLE_ARCHIVE:-}"
    # GitHub official Release asset SHA-256 for Sparkle 2.11.2 (2026-12-30).
    SPARKLE_SHA256=5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528
    STUDIO_UPDATE_FEED_URL="${STUDIO_UPDATE_FEED_URL:-}"
    STUDIO_UPDATE_PUBLIC_KEY="${STUDIO_UPDATE_PUBLIC_KEY:-}"
    STUDIO_ADHOC_SIGNED_UPDATES="${STUDIO_ADHOC_SIGNED_UPDATES:-0}"
    case "$STUDIO_ADHOC_SIGNED_UPDATES" in 0|1) ;; *) die "STUDIO_ADHOC_SIGNED_UPDATES must be 0 or 1.";; esac
    if [ "$STUDIO_ADHOC_SIGNED_UPDATES" = 1 ]; then
        [ "$SIGN_IDENTITY" = "-" ] && [ "${STUDIO_VARIANT:-}" = controls ] \
            && [ -n "$STUDIO_GITHUB_REPOSITORY" ] && [ -n "$STUDIO_SPARKLE_ARCHIVE" ] \
            && [ "$STUDIO_UPDATE_FEED_URL" = "https://raw.githubusercontent.com/$STUDIO_GITHUB_REPOSITORY/main/updates/control-center.xml" ] \
            || die "Ad-hoc signed updates require a full controls release, pinned SDK, ad-hoc identity and the official HTTPS control-center feed."
    fi
    if [ -n "$STUDIO_SPARKLE_ARCHIVE$STUDIO_UPDATE_FEED_URL$STUDIO_UPDATE_PUBLIC_KEY" ]; then
        [ -n "$STUDIO_SPARKLE_ARCHIVE" ] && [ -n "$STUDIO_UPDATE_FEED_URL" ] && [ -n "$STUDIO_UPDATE_PUBLIC_KEY" ] \
            || die "Supply STUDIO_SPARKLE_ARCHIVE, STUDIO_UPDATE_FEED_URL and STUDIO_UPDATE_PUBLIC_KEY together."
        [ -n "$STUDIO_GITHUB_REPOSITORY" ] || die "A signed updater requires the official GitHub repository."
        if [ "$STUDIO_ADHOC_SIGNED_UPDATES" != 1 ]; then
            case "$SIGN_IDENTITY" in "Developer ID Application: "*" ("*")") ;; *) die "A signed updater requires Developer ID Application or an explicit full-app ad-hoc EdDSA build.";; esac
        fi
        [ -f "$STUDIO_SPARKLE_ARCHIVE" ] || die "Supply the official Sparkle 2.11.2 archive."
        STUDIO_SPARKLE_ARCHIVE="$(cd "$(dirname "$STUDIO_SPARKLE_ARCHIVE")" && pwd)/$(basename "$STUDIO_SPARKLE_ARCHIVE")"
        [ "$(shasum -a 256 "$STUDIO_SPARKLE_ARCHIVE" | awk '{print $1}')" = "$SPARKLE_SHA256" ] \
            || die "Sparkle SDK SHA-256 does not match the pinned official release."
        case "$STUDIO_UPDATE_FEED_URL" in
            "https://github.com/$STUDIO_GITHUB_REPOSITORY/releases/download/"*|"https://raw.githubusercontent.com/$STUDIO_GITHUB_REPOSITORY/"*) ;;
            *) die "Update feed must use HTTPS on the configured GitHub repository.";;
        esac
        printf '%s\n' "$STUDIO_UPDATE_FEED_URL" | grep -Eq '^https://[A-Za-z0-9./_-]+$' \
            || die "Update feed URL contains unsupported characters."
        printf '%s\n' "$STUDIO_UPDATE_PUBLIC_KEY" | grep -Eq '^[A-Za-z0-9+/]{43}=$' \
            || die "Expected a base64 EdDSA public key (never the private key)."
    fi
    printf '%s\n' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' \
        || die "VERSION must be a three-part numeric version, for example 0.4.0."
    printf '%s\n' "$BUILD_NUMBER" | grep -Eq '^[0-9]+$' \
        || die "BUILD_NUMBER must be numeric."
    printf '%s\n' "$BUNDLE_ID" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9.-]*$' \
        || die "BUNDLE_ID must be a valid bundle identifier."
}

require_sdk() {
    SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
    SDK_MAJOR="${SDK_VERSION%%.*}"
    case "$SDK_MAJOR" in ''|*[!0-9]*) die "Cannot determine the macOS SDK version.";; esac
    [ "$SDK_MAJOR" -ge 26 ] \
        || die "The source requires macOS SDK 26 or later. Install a recent Xcode or Command Line Tools."
    # Older SDKs can make a distribution build appear to be an older app.
    OS_VERSION="$(sw_vers -productVersion)"
    if [ "$SIGN_IDENTITY" != "-" ] && [ "$SDK_MAJOR" -lt "${OS_VERSION%%.*}" ] \
        && [ "${ALLOW_OLD_SDK:-0}" != 1 ]; then
        die "SDK $SDK_VERSION is older than macOS $OS_VERSION. Use a recent toolchain for a signed release (or explicitly opt in with ALLOW_OLD_SDK=1)."
    fi
}

# Only remove the temporary directory and lock created by this invocation.
cleanup_stage() {
    if [ -n "${STAGING:-}" ]; then rm -rf "$STAGING"; fi
    if [ "${LOCK_OWNED:-0}" = 1 ]; then rmdir "$LOCK" 2>/dev/null || true; fi
}

prepare_stage() {
    FINAL="$1"
    case "$FINAL" in *.app) ;; *) die "The output path must end in .app.";; esac
    [ ! -e "$FINAL" ] && [ ! -L "$FINAL" ] \
        || die "Existing build preserved: $FINAL. Set STUDIO_APP_PATH or VERSION for another output."
    mkdir -p "$(dirname "$FINAL")"
    LOCK="$FINAL.build-lock"
    mkdir "$LOCK" 2>/dev/null || die "Another build or a stale build lock exists at $LOCK."
    LOCK_OWNED=1
    trap cleanup_stage 0
    trap 'exit 129' 1
    trap 'exit 130' 2
    trap 'exit 143' 15
    # Recheck after the lock in case another build finished before acquisition.
    [ ! -e "$FINAL" ] && [ ! -L "$FINAL" ] || die "Existing build preserved: $FINAL."
    PARENT="$(cd "$(dirname "$FINAL")" && pwd)"
    STAGING="$(mktemp -d "$PARENT/.glowlogostudio-stage.XXXXXXXX")"
    APP="$STAGING/GlowLogoStudio.app"
}

finish_build() {
    [ ! -e "$FINAL" ] && [ ! -L "$FINAL" ] || die "Existing build preserved: $FINAL."
    mv "$APP" "$FINAL"
    printf '%s\n' "==> Built $FINAL ($VERSION, build $BUILD_NUMBER)"
}

# Fill only the placeholders in our versioned bundle resources. Metadata values
# were validated by load_build_metadata before being interpolated.
fill() {
    sed -e "s/\$(BUNDLE_ID)/$BUNDLE_ID/g" \
        -e "s/\$(VERSION)/$VERSION/g" \
        -e "s/\$(BUILD_NUMBER)/$BUILD_NUMBER/g" "$1" > "$2"
    plutil -lint "$2" >/dev/null
}

build_host() {
    CONFIGURATION="$1"
    case "$CONFIGURATION" in debug|release) ;; *) die "STUDIO_CONFIGURATION must be debug or release.";; esac
    if [ -n "$STUDIO_SPARKLE_ARCHIVE" ]; then
        [ "$CONFIGURATION" = release ] || die "Signed updater requires a release build."
        # Verify a private staging copy again, then extract only the pinned official artifact.
        mkdir -p "$STAGING/sparkle-sdk"
        cp "$STUDIO_SPARKLE_ARCHIVE" "$STAGING/sparkle.tar.xz"
        [ "$(shasum -a 256 "$STAGING/sparkle.tar.xz" | awk '{print $1}')" = "$SPARKLE_SHA256" ] \
            || die "Staged Sparkle SDK digest mismatch."
        tar -xf "$STAGING/sparkle.tar.xz" -C "$STAGING/sparkle-sdk"
        STUDIO_SPARKLE_SDK="$STAGING/sparkle-sdk"
        [ -d "$STUDIO_SPARKLE_SDK/Sparkle.framework" ] && [ -f "$STUDIO_SPARKLE_SDK/LICENSE" ] \
            || die "Verified archive is missing required Sparkle content."
    fi
    echo "==> Building $CONFIGURATION host"
    # Record the actual SDK, not just the deployment target. This is important
    # for macOS and Control Center to identify the host correctly.
    set --
    if [ -n "$STUDIO_SPARKLE_SDK" ]; then
        set -- --scratch-path .build-sparkle -Xswiftc -D -Xswiftc STUDIO_SIGNED_UPDATER \
            -Xswiftc -F -Xswiftc "$STUDIO_SPARKLE_SDK" \
            -Xlinker -F -Xlinker "$STUDIO_SPARKLE_SDK" \
            -Xlinker -framework -Xlinker Sparkle \
            -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'
    fi
    if [ "$CONFIGURATION" = release ]; then
        # Do not disclose the developer's checkout location in public binaries.
        set -- "$@" -Xswiftc -file-prefix-map -Xswiftc "$PWD=." \
            -Xswiftc -debug-prefix-map -Xswiftc "$PWD=."
    fi
    xcrun swift build -c "$CONFIGURATION" --product LogoLight "$@" \
        -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$SDK_VERSION"
    if [ -n "$STUDIO_SPARKLE_SDK" ]; then
        BIN="$(xcrun swift build --scratch-path .build-sparkle -c "$CONFIGURATION" --product LogoLight --show-bin-path)/LogoLight"
    else
        BIN="$(xcrun swift build -c "$CONFIGURATION" --product LogoLight --show-bin-path)/LogoLight"
    fi
    xcrun vtool -show-build "$BIN" | grep -Fq "sdk $SDK_VERSION" \
        || die "$BIN does not record SDK $SDK_VERSION."
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    cp "$BIN" "$APP/Contents/MacOS/LogoLight"
    # SwiftPM release hosts may still carry local N_OSO/debug paths.
    # Strip the staged copy before final codesigning; debug builds retain symbols.
    if [ "$CONFIGURATION" = release ]; then
        xcrun strip -S -x "$APP/Contents/MacOS/LogoLight"
    fi
    fill Resources/Info.plist "$APP/Contents/Info.plist"
    if [ -n "$STUDIO_GITHUB_REPOSITORY" ]; then
        /usr/libexec/PlistBuddy -c "Set :LogoStudioGitHubRepository $STUDIO_GITHUB_REPOSITORY" "$APP/Contents/Info.plist"
    fi
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    cp LICENSE "$APP/Contents/Resources/LICENSE-LogoLight.txt"
    cp -R Resources/zh-Hans.lproj Resources/en.lproj "$APP/Contents/Resources/"
    if [ -n "$STUDIO_SPARKLE_SDK" ]; then
        # Keep each distribution variant on its own signed appcast.
        /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $STUDIO_UPDATE_FEED_URL" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $STUDIO_UPDATE_PUBLIC_KEY" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUVerifyUpdateBeforeExtraction bool true" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SURequireSignedFeed bool true" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SURequireFeedBundleIdentifier bool true" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUSignedFeedFailureExpirationInterval integer 0" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUAllowsKeyRotationBeforeExtraction bool false" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUAllowsPackageUpdates bool false" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool false" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUAllowsAutomaticUpdates bool true" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUAutomaticallyUpdate bool false" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUScheduledCheckInterval integer 86400" "$APP/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c "Add :SUEnableSystemProfiling bool false" "$APP/Contents/Info.plist"
        mkdir -p "$APP/Contents/Frameworks"
        ditto "$STUDIO_SPARKLE_SDK/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
        cp "$STUDIO_SPARKLE_SDK/LICENSE" "$APP/Contents/Resources/LICENSE-Sparkle.txt"
        SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
        # Per official Sparkle signing instructions; never use --deep for signing.
        sign_bundle "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
        sign_bundle --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
        sign_bundle "$SPARKLE/Versions/B/Autoupdate"
        sign_bundle "$SPARKLE/Versions/B/Updater.app"
        sign_bundle "$SPARKLE"
        codesign --verify --strict --deep "$SPARKLE"
    fi
}

sign_bundle() {
    if [ "$SIGN_IDENTITY" = "-" ]; then
        TIMESTAMP="--timestamp=none"
    else
        TIMESTAMP="--timestamp"
    fi
    # Extensions must be signed before their host. Sign with the hardened
    # runtime; a local ad-hoc signature does not notarize the app.
    # Free ad-hoc Sparkle builds cannot load an embedded framework under
    # Apple's Team-ID library validation. Keep the independent WidgetKit
    # extension hardened; only the host and Sparkle code use the tested ad-hoc
    # non-hardened profile. This does not change system trust settings.
    if [ "${STUDIO_ADHOC_SIGNED_UPDATES:-0}" = 1 ]; then
        case "${*}" in
            *.appex) codesign --force --sign "$SIGN_IDENTITY" --options runtime "$TIMESTAMP" "$@" ;;
            *) codesign --force --sign "$SIGN_IDENTITY" "$TIMESTAMP" "$@" ;;
        esac
    else
        codesign --force --sign "$SIGN_IDENTITY" --options runtime "$TIMESTAMP" "$@"
    fi
}
