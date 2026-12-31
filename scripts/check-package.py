#!/usr/bin/env python3
"""Validate package templates and version metadata without requiring macOS."""
import json
import plistlib
import re
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

version = (ROOT / "VERSION").read_text().strip()
build_number = (ROOT / "BUILD_NUMBER").read_text().strip()
assert re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version), "Invalid marketing version"
assert re.fullmatch(r"[0-9]+", build_number), "Invalid build number"

metadata = {
    "$(BUNDLE_ID)": "local.logostudio.LogoStudio",
    "$(VERSION)": version,
    "$(BUILD_NUMBER)": build_number,
}


def render_plist(path):
    text = (ROOT / path).read_text()
    for placeholder, value in metadata.items():
        text = text.replace(placeholder, value)
    assert "$(" not in text, f"Unresolved template placeholders in {path}"
    return plistlib.loads(text.encode())


host = render_plist("Resources/Info.plist")
extension = render_plist("Controls/Info.plist")
entitlements = render_plist("Controls/Controls.entitlements")

assert host["LogoStudioGitHubRepository"] == ""
assert "SUFeedURL" not in host and "SUPublicEDKey" not in host
assert host["CFBundleIdentifier"] == metadata["$(BUNDLE_ID)"]
assert extension["CFBundleIdentifier"] == host["CFBundleIdentifier"] + ".Controls"
assert host["CFBundleDisplayName"] == extension["CFBundleDisplayName"] == "GlowLogoStudio"
assert host["CFBundleName"] == "GlowLogoStudio"
assert host["CFBundleIdentifier"] == "local.logostudio.LogoStudio"
for locale in ("en", "zh-Hans"):
    assert '"CFBundleDisplayName" = "GlowLogoStudio";' in (ROOT / "Controls" / (locale + ".lproj") / "InfoPlist.strings").read_text()
assert 'Library/Application Support/LogoStudio/agent-events' in (ROOT / "integrations/agent_signal.py").read_text()
assert 'Library/Application Support/LogoStudio/agent-events' in (ROOT / "Sources/LogoLight/StatusItemController.swift").read_text()
assert host["CFBundlePackageType"] == "APPL"
assert extension["CFBundlePackageType"] == "XPC!"
assert host["CFBundleExecutable"] == "LogoLight"
assert extension["CFBundleExecutable"] == "LogoLightControls"
assert host["LSMinimumSystemVersion"] == "14.0"
assert extension["LSMinimumSystemVersion"] == "26.0"
assert extension["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
assert entitlements["com.apple.security.app-sandbox"] is True
assert entitlements["com.apple.security.temporary-exception.mach-lookup.global-name"] == [
    host["CFBundleIdentifier"] + ".control"
]

for bundle in (host, extension):
    assert bundle["CFBundleShortVersionString"] == version
    assert bundle["CFBundleVersion"] == build_number
    assert sorted(bundle["CFBundleLocalizations"]) == ["en", "zh-Hans"]

for resource_dir in ("Resources", "Controls"):
    for locale in ("en", "zh-Hans"):
        assert (ROOT / resource_dir / (locale + ".lproj")).is_dir()
assert (ROOT / "Resources/AppIcon.icns").is_file()
assert (ROOT / "LICENSE").is_file()
assert json.loads((ROOT / "Controls/const_extract_protocols.json").read_text())

print(f"Package templates OK: GlowLogoStudio {version} (build {build_number}); host and extension IDs match.")
# The full app receives the standard name; menu-bar-only remains distinguishable.
assert 'prepare_stage "${STUDIO_APP_PATH:-build/GlowLogoStudio.app}"' in (ROOT / "scripts/build-studio-controls.sh").read_text(), "Full app must not have a ControlCenter suffix"
assert 'prepare_stage "${STUDIO_APP_PATH:-build/GlowLogoStudio-MenuBar.app}"' in (ROOT / "scripts/build-studio.sh").read_text(), "Menu-bar-only build must not occupy the full app's name"
print("Default bundle names verified: full app standard, menu-only distinct.")


# Exercise the path/staging helper independently of Xcode. This catches
# accidental overwrites and cleanup regressions without building a Mac app.
with tempfile.TemporaryDirectory(prefix="glowlogostudio-build-check-") as temp_dir:
    parent = Path(temp_dir)
    existing = parent / "Existing build.app"
    existing.mkdir()
    sentinel = existing / "do-not-overwrite.txt"
    sentinel.write_text("original")
    preamble = ". scripts/build-common.sh; VERSION=0.4.0; BUILD_NUMBER=8;"
    failed = subprocess.run(
        ["sh", "-ec", preamble + ' prepare_stage "$1"', "staging-check", str(existing)],
        cwd=ROOT, capture_output=True, text=True,
    )
    assert failed.returncode == 2 and "Existing build preserved" in failed.stderr
    assert sentinel.read_text() == "original"
    assert not (parent / "Existing build.app.build-lock").exists()

    destination = parent / "Test output.app"
    result = subprocess.run(
        ["sh", "-ec", preamble + ' prepare_stage "$1"; mkdir "$APP"; '
         'printf "finished" > "$APP/check.txt"; finish_build', "staging-check", str(destination)],
        cwd=ROOT, capture_output=True, text=True,
    )
    assert result.returncode == 0, result.stderr
    assert (destination / "check.txt").read_text() == "finished"
    assert not (parent / "Test output.app.build-lock").exists()
    assert not list(parent.glob(".glowlogostudio-stage.*"))

    blocked = parent / "Concurrent.app"
    lock = parent / "Concurrent.app.build-lock"
    lock.mkdir()
    failed = subprocess.run(
        ["sh", "-ec", preamble + ' prepare_stage "$1"', "staging-check", str(blocked)],
        cwd=ROOT, capture_output=True, text=True,
    )
    assert failed.returncode == 2 and "build lock" in failed.stderr
    assert lock.is_dir() and not blocked.exists()
print("Staging checks OK: protected existing output, successful publish, and concurrent-build lock.")

# Test release configuration validation without downloading anything or signing.
for arguments, success in [
    ("STUDIO_GITHUB_REPOSITORY=owner/GlowLogoStudio", True),
    ("STUDIO_GITHUB_REPOSITORY=owner/..", False),
    ("STUDIO_GITHUB_REPOSITORY=https://github.com/owner/repo", False),
    ("STUDIO_UPDATE_FEED_URL=https://github.com/owner/repo/appcast.xml", False),
    ("STUDIO_SPARKLE_SDK=/tmp/unverified-sdk", False),
    ("STUDIO_SPARKLE_ARCHIVE=/tmp/not-verified.tar.xz", False),
    ("STUDIO_ADHOC_SIGNED_UPDATES=1", False),
    ("STUDIO_ADHOC_SIGNED_UPDATES=unexpected", False),
    ("STUDIO_ADHOC_SIGNED_UPDATES=1; STUDIO_VARIANT=menu-bar; STUDIO_GITHUB_REPOSITORY=owner/repo; STUDIO_SPARKLE_ARCHIVE=/tmp/fake; STUDIO_UPDATE_FEED_URL=https://raw.githubusercontent.com/owner/repo/main/updates/control-center.xml", False),
    ("STUDIO_ADHOC_SIGNED_UPDATES=1; STUDIO_VARIANT=controls; STUDIO_GITHUB_REPOSITORY=owner/repo; STUDIO_SPARKLE_ARCHIVE=/tmp/fake; STUDIO_UPDATE_FEED_URL=http://127.0.0.1:18765/appcast.xml", False),
]:
    result = subprocess.run(
        ["sh", "-ec", ". scripts/build-common.sh; " + arguments + "; load_build_metadata"],
        cwd=ROOT, capture_output=True, text=True,
    )
    assert (result.returncode == 0) == success, result.stderr
print("Release source checks OK: empty by default, validates repository and rejects partial signed-update configuration.")
