#!/usr/bin/env python3
"""Create a signed full-application appcast, without uploading anything.

Uses the pinned official Sparkle SDK and a named macOS Keychain signing key.
No private key is exported or written to the source tree.
"""
import argparse
import base64
import hashlib
import plistlib
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path
from zipfile import BadZipFile, ZipFile

PIN = "5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528"
NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk-archive", type=Path, required=True)
    parser.add_argument("--account", required=True, help="Sparkle Keychain account (not the private key)")
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    archive = args.archive.resolve()
    output = args.output.resolve()
    # Never use assertions for release validation: python -O removes them.
    def require(condition, message):
        if not condition:
            parser.error(message)

    def matches(pattern, value):
        return isinstance(value, str) and re.fullmatch(pattern, value) is not None

    def canonical_base64(value, size):
        if not isinstance(value, str):
            return False
        try:
            raw = base64.b64decode(value, validate=True)
            return len(raw) == size and base64.b64encode(raw).decode("ascii") == value
        except (ValueError, TypeError):
            return False

    require(not output.exists(), "Refusing to overwrite existing appcast; choose a new output path.")
    host_path = "GlowLogoStudio.app/Contents/Info.plist"
    control_path = "GlowLogoStudio.app/Contents/PlugIns/LogoLightControls.appex/Contents/Info.plist"
    try:
        with ZipFile(archive) as z:
            names = z.namelist()
            require(names.count(host_path) == 1, "A single host Info.plist is required")
            require(names.count(control_path) == 1, "Full controls bundle required")
            metadata = plistlib.loads(z.read(host_path))
    except (OSError, BadZipFile, plistlib.InvalidFileException, ValueError) as error:
        parser.error(f"Cannot read application archive metadata: {error}")
    require(isinstance(metadata, dict), "Application Info.plist must be a dictionary")
    version = metadata.get("CFBundleShortVersionString")
    build = metadata.get("CFBundleVersion")
    repo = metadata.get("LogoStudioGitHubRepository")
    bundle = metadata.get("CFBundleIdentifier")
    require(matches(r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)", version), "Invalid stable release version")
    require(matches(r"[0-9]+", build), "Invalid build number")
    require(matches(r"[A-Za-z0-9-]+/[A-Za-z0-9_.-]+", repo) and repo.split("/")[1] not in (".", ".."), "Invalid release repository")
    require(matches(r"[A-Za-z0-9][A-Za-z0-9.-]*", bundle), "Invalid application bundle identifier")
    require(archive.name == f"GlowLogoStudio-{version}.zip", "Application archive name does not match its version")
    require(metadata.get("SUFeedURL") == f"https://raw.githubusercontent.com/{repo}/main/updates/control-center.xml", "Unexpected signed appcast URL")
    for key in ("SURequireSignedFeed", "SURequireFeedBundleIdentifier", "SUVerifyUpdateBeforeExtraction"):
        require(metadata.get(key) is True, f"{key} must be true")
    require(metadata.get("SUAllowsPackageUpdates") is False, "Package updates must be disabled")
    require(metadata.get("SUAllowsKeyRotationBeforeExtraction") is False, "Key rotation before extraction must be disabled")
    expiration = metadata.get("SUSignedFeedFailureExpirationInterval")
    require(type(expiration) is int and expiration == 0, "Signed feed validation must not expire")
    expected_public = metadata.get("SUPublicEDKey")
    require(canonical_base64(expected_public, 32), "Invalid embedded EdDSA public key")
    with tempfile.TemporaryDirectory(prefix="glowlogostudio-sign-") as tmp:
        stage = Path(tmp)
        # Hash exactly the private temporary SDK copy before extracting executables.
        import shutil
        sdk_copy = stage / "sdk.tar.xz"
        shutil.copyfile(args.sdk_archive, sdk_copy)
        with sdk_copy.open("rb") as stream:
            digest = hashlib.sha256()
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(block)
        require(digest.hexdigest() == PIN, "SDK digest mismatch")
        subprocess.run(["tar", "-xf", str(sdk_copy), "-C", str(stage), "./bin/generate_keys", "./bin/sign_update"], check=True)
        public = subprocess.check_output([str(stage / "bin/generate_keys"), "--account", args.account, "-p"], text=True).strip()
        require(canonical_base64(public, 32) and public == expected_public, "Keychain public key does not match app")
        tool = [str(stage / "bin/sign_update"), "--account", args.account]
        signature = subprocess.check_output(tool + ["-p", str(archive)], text=True).strip()
        require(canonical_base64(signature, 64), "Invalid EdDSA archive signature")
        subprocess.run(tool + ["--verify", str(archive), signature], check=True)
        ET.register_namespace("sparkle", NS)
        rss = ET.Element("rss", {"version": "2.0"})
        channel = ET.SubElement(rss, "channel")
        ET.SubElement(channel, "title").text = "GlowLogoStudio"
        ET.SubElement(channel, "link").text = f"https://github.com/{repo}/releases"
        ET.SubElement(channel, f"{{{NS}}}bundleIdentifier").text = bundle
        item = ET.SubElement(channel, "item")
        ET.SubElement(item, "title").text = f"GlowLogoStudio {version}"
        ET.SubElement(item, "description").text = "Signed stable GlowLogoStudio release."
        ET.SubElement(item, f"{{{NS}}}version").text = build
        ET.SubElement(item, f"{{{NS}}}shortVersionString").text = version
        ET.SubElement(item, f"{{{NS}}}minimumSystemVersion").text = "14.0"
        ET.SubElement(item, "enclosure", {
            "url": f"https://github.com/{repo}/releases/download/v{version}/{archive.name}",
            "length": str(archive.stat().st_size),
            "type": "application/octet-stream",
            f"{{{NS}}}edSignature": signature,
        })
        signed = stage / "control-center.xml"
        ET.ElementTree(rss).write(signed, encoding="utf-8", xml_declaration=True)
        subprocess.run(tool + [str(signed)], check=True)
        subprocess.run(tool + ["--verify", str(signed)], check=True)
        output.parent.mkdir(parents=True, exist_ok=True)
        with output.open("xb") as file:
            file.write(signed.read_bytes())
        print(f"Verified signed appcast: {output}; build {build}; no publication performed.")

if __name__ == "__main__":
    main()
