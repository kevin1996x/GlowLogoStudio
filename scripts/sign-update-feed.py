#!/usr/bin/env python3
"""Create a signed full-application appcast, without uploading anything.

Uses the pinned official Sparkle SDK and a named macOS Keychain signing key.
No private key is exported or written to the source tree.
"""
import argparse
import hashlib
import plistlib
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path
from zipfile import ZipFile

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
    if output.exists():
        parser.error("Refusing to overwrite existing appcast; choose a new output path.")
    with ZipFile(archive) as z:
        metadata = plistlib.loads(z.read("GlowLogoStudio.app/Contents/Info.plist"))
        assert "GlowLogoStudio.app/Contents/PlugIns/LogoLightControls.appex/Contents/Info.plist" in z.namelist(), "Full controls bundle required"
    version = metadata["CFBundleShortVersionString"]
    build = metadata["CFBundleVersion"]
    repo = metadata["LogoStudioGitHubRepository"]
    bundle = metadata["CFBundleIdentifier"]
    assert re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version)
    assert re.fullmatch(r"[0-9]+", build)
    assert re.fullmatch(r"[A-Za-z0-9-]+/[A-Za-z0-9_.-]+", repo)
    assert archive.name == f"GlowLogoStudio-{version}.zip"
    assert metadata["SUFeedURL"] == f"https://raw.githubusercontent.com/{repo}/main/updates/control-center.xml"
    assert all(metadata[k] is True for k in ("SURequireSignedFeed", "SURequireFeedBundleIdentifier", "SUVerifyUpdateBeforeExtraction"))
    assert metadata["SUAllowsPackageUpdates"] is False
    assert metadata["SUAllowsKeyRotationBeforeExtraction"] is False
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
        assert digest.hexdigest() == PIN, "SDK digest mismatch"
        subprocess.run(["tar", "-xf", str(sdk_copy), "-C", str(stage), "./bin/generate_keys", "./bin/sign_update"], check=True)
        public = subprocess.check_output([str(stage / "bin/generate_keys"), "--account", args.account, "-p"], text=True).strip()
        assert public == metadata["SUPublicEDKey"], "Keychain public key does not match app"
        tool = [str(stage / "bin/sign_update"), "--account", args.account]
        signature = subprocess.check_output(tool + ["-p", str(archive)], text=True).strip()
        assert re.fullmatch(r"[A-Za-z0-9+/]{86}==", signature)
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
