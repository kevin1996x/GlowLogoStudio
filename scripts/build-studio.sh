#!/bin/sh
# Build the menu-bar-only GlowLogoStudio bundle. Never install, launch or notarize.
set -eu
cd "$(dirname "$0")/.."
. scripts/build-common.sh

require_macos
STUDIO_VARIANT=menu-bar
load_build_metadata
require_sdk
prepare_stage "${STUDIO_APP_PATH:-build/GlowLogoStudio-MenuBar.app}"
build_host "${STUDIO_CONFIGURATION:-debug}"

echo "==> Signing menu-bar app"
sign_bundle "$APP"
codesign --verify --strict --deep "$APP"
finish_build
