#!/bin/sh
# Build GlowLogoStudio with all of its native WidgetKit Control Center controls.
# Full Xcode (macOS SDK 26+) is required; no incomplete bundle is emitted.
# Does not install, launch, notarize or deploy the app.
set -eu
cd "$(dirname "$0")/.."
. scripts/build-common.sh

require_macos
STUDIO_VARIANT=controls
load_build_metadata

# Use a full Xcode without changing the computer's global xcode-select setting.
# Explicit STUDIO_XCODE_DIR takes precedence; otherwise try the active developer
# directory, then the conventional installation at /Applications/Xcode.app.
if [ -n "${STUDIO_XCODE_DIR:-}" ]; then
    XCODE_DIR="$STUDIO_XCODE_DIR"
else
    XCODE_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}"
    case "$XCODE_DIR" in *.app) XCODE_DIR="$XCODE_DIR/Contents/Developer";; esac
    if [ ! -x "$XCODE_DIR/usr/bin/xcodebuild" ] && [ -x /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild ]; then
        XCODE_DIR=/Applications/Xcode.app/Contents/Developer
    fi
fi
case "$XCODE_DIR" in *.app) XCODE_DIR="$XCODE_DIR/Contents/Developer";; esac
[ -x "$XCODE_DIR/usr/bin/xcodebuild" ] \
    || die "Full Xcode is required. Set STUDIO_XCODE_DIR to its Developer directory, or install and open Xcode."
export DEVELOPER_DIR="$XCODE_DIR"

xcode_tool() { xcrun "$@"; }
PROCESSOR="$(xcode_tool --find appintentsmetadataprocessor 2>/dev/null || true)"
[ -n "$PROCESSOR" ] && xcode_tool --find actool >/dev/null 2>&1 \
    || die "Xcode's actool and appintentsmetadataprocessor are required. Open Xcode once to complete setup."
require_sdk

prepare_stage "${STUDIO_APP_PATH:-build/GlowLogoStudio.app}"
APPEX="$APP/Contents/PlugIns/LogoLightControls.appex"
build_host release

# Supply the icon as an asset catalog as well as an icns so Control Center can
# find it in the gallery. Generate this in the private staging directory.
ASSETS="$STAGING/assets/Assets.xcassets"
mkdir -p "$ASSETS/AppIcon.appiconset"
iconutil -c iconset Resources/AppIcon.icns -o "$STAGING/assets/AppIcon.iconset"
cp "$STAGING/assets/AppIcon.iconset/"*.png "$ASSETS/AppIcon.appiconset/"
{
    printf '{ "images": [\n'
    sep=""
    for size in 16 32 128 256 512; do
        for scale in 1 2; do
            [ "$scale" = 1 ] && file="icon_${size}x${size}.png" || file="icon_${size}x${size}@2x.png"
            printf '%s  { "idiom": "mac", "size": "%sx%s", "scale": "%sx", "filename": "%s" }' "$sep" "$size" "$size" "$scale" "$file"
            sep=","
        done
    done
    printf '\n], "info": { "version": 1, "author": "xcode" } }\n'
} > "$ASSETS/AppIcon.appiconset/Contents.json"
printf '{ "info": { "version": 1, "author": "xcode" } }\n' > "$ASSETS/Contents.json"
xcode_tool actool --compile "$APP/Contents/Resources" --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist "$STAGING/assets/partial.plist" \
    --output-format human-readable-text --errors "$ASSETS" > "$STAGING/assets/actool.log" 2>&1 \
    || { cat "$STAGING/assets/actool.log" >&2; exit 1; }
# actool supplies Assets.car for the Control Center gallery, but its generated legacy
# .icns can contain fewer sizes. Preserve the full-resolution source ICNS for About/Finder.
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"

# Build the Apple-silicon WidgetKit extension without an Xcode project.
echo "==> Building Control Center extension"
OBJ="$STAGING/controls"
TARGET="arm64-apple-macos26.0"
SDK="$(xcode_tool --sdk macosx --show-sdk-path)"
TOOLCHAIN="$(cd "$(dirname "$PROCESSOR")/../.." && pwd)"
mkdir -p "$OBJ" "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"

# Xcode 27's driver accepts the protocol list directly; Xcode 26 exposes the
# same option via the frontend. Preserve the upstream extraction strategy.
if xcode_tool swiftc -const-gather-protocols-list Controls/const_extract_protocols.json -typecheck - < /dev/null 2>&1 \
    | grep -q "unknown argument: '-const-gather-protocols-list'"; then
    set -- -Xfrontend -const-gather-protocols-file -Xfrontend Controls/const_extract_protocols.json
else
    set -- -const-gather-protocols-list Controls/const_extract_protocols.json
fi
xcode_tool swiftc -module-name LogoLightControls -O -whole-module-optimization -swift-version 6 \
    -sdk "$SDK" -target "$TARGET" -application-extension -parse-as-library \
    -emit-const-values-path "$OBJ/LogoLightControls.swiftconstvalues" \
    "$@" -Xlinker -application_extension -Xlinker -e -Xlinker _NSExtensionMain \
    -o "$APPEX/Contents/MacOS/LogoLightControls" \
    Controls/BacklightControl.swift Sources/LogoLightCore/ControlLink.swift
fill Controls/Info.plist "$APPEX/Contents/Info.plist"
cp -R Controls/zh-Hans.lproj Controls/en.lproj "$APPEX/Contents/Resources/"

# The app-intent metadata is required for WidgetKit to discover the controls.
printf '%s\n' Controls/BacklightControl.swift Sources/LogoLightCore/ControlLink.swift > "$OBJ/sources.txt"
printf '%s\n' "$OBJ/LogoLightControls.swiftconstvalues" > "$OBJ/constvalues.txt"
: > "$OBJ/none.txt"
XCODE_BUILD="$(xcode_tool xcodebuild -version | awk '/Build version/ { print $3 }')"
[ -n "$XCODE_BUILD" ] || die "Cannot determine Xcode build version. Complete Xcode's initial setup."
"$PROCESSOR" --toolchain-dir "$TOOLCHAIN" --module-name LogoLightControls --sdk-root "$SDK" \
    --xcode-version "$XCODE_BUILD" \
    --platform-family macOS --deployment-target 26.0 --target-triple "$TARGET" \
    --bundle-identifier "$BUNDLE_ID.Controls" --output "$APPEX/Contents/Resources" \
    --binary-file "$APPEX/Contents/MacOS/LogoLightControls" --source-file-list "$OBJ/sources.txt" \
    --swift-const-vals-list "$OBJ/constvalues.txt" --metadata-file-list "$OBJ/none.txt" \
    --static-metadata-file-list "$OBJ/none.txt" --compile-time-extraction --deployment-aware-processing \
    --no-app-shortcuts-localization > "$OBJ/metadata.log" 2>&1 \
    || { cat "$OBJ/metadata.log" >&2; exit 1; }
[ -d "$APPEX/Contents/Resources/Metadata.appintents" ] \
    || die "The App Intents processor did not create metadata."
find "$APPEX/Contents/Resources/Metadata.appintents" -type f | grep -q . \
    || die "The App Intents metadata directory is empty."
fill Controls/Controls.entitlements "$OBJ/Controls.entitlements"

echo "==> Signing extension and host"
sign_bundle --entitlements "$OBJ/Controls.entitlements" "$APPEX"
sign_bundle "$APP"
codesign --verify --strict --deep "$APP"
finish_build
