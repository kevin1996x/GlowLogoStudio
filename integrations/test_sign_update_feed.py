"""Release-signing regression: fake archives and fake tools only; never touch Keychain."""
import base64
import hashlib
import os
import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

SCRIPT = Path(__file__).resolve().parent.parent / "scripts/sign-update-feed.py"
KEY = base64.b64encode(b"A" * 32).decode()
OTHER_KEY = base64.b64encode(b"B" * 32).decode()
SIGNATURE = base64.b64encode(b"S" * 64).decode()
SDK_BYTES = b"fixture-sdk-not-an-executable"
SDK_PIN = hashlib.sha256(SDK_BYTES).hexdigest()
HOST = "GlowLogoStudio.app/Contents/Info.plist"
CONTROL = "GlowLogoStudio.app/Contents/PlugIns/LogoLightControls.appex/Contents/Info.plist"

# Fresh ordinary/optimized interpreter, actual main() with a mock publisher's
# SDK hash and mocked external-tool calls. Never runs tar or signing tools.
RUNNER = r"""
import os, runpy, subprocess, sys
script = sys.argv[1]
module = runpy.run_path(script)
main = module["main"]
main.__globals__["PIN"] = os.environ["TEST_SDK_PIN"]

def run(args, **kwargs):
    label = "extract" if args[0] == "tar" else "verify" if "--verify" in args else "sign-feed"
    print("MOCK " + label, flush=True)
    if os.environ.get("TEST_FAILED_TOOL") == label:
        if kwargs.get("check"):
            raise subprocess.CalledProcessError(1, args)
        return subprocess.CompletedProcess(args, 1)
    return subprocess.CompletedProcess(args, 0)

def check_output(args, **kwargs):
    if args[0].endswith("generate_keys"):
        print("MOCK public-key", flush=True)
        return os.environ["TEST_PUBLIC_KEY"]
    print("MOCK sign-archive", flush=True)
    return os.environ["TEST_SIGNATURE"]

subprocess.run = run
subprocess.check_output = check_output
sys.argv = [script] + sys.argv[2:]
main()
"""


class SignUpdateFeedTests(unittest.TestCase):
    def run_case(self, *, optimized, changes=None, remove=None, controls=True,
                 sdk_bytes=SDK_BYTES, public=KEY, signature=SIGNATURE,
                 filename="GlowLogoStudio-1.0.2.zip", failed_tool=""):
        with tempfile.TemporaryDirectory(prefix="glow-sign-test-") as folder:
            directory = Path(folder)
            archive = directory / filename
            sdk = directory / "fake-sdk.tar.xz"
            output = directory / "control-center.xml"
            metadata = {
                "CFBundleShortVersionString": "1.0.2",
                "CFBundleVersion": "28",
                "LogoStudioGitHubRepository": "example/GlowLogoStudio",
                "CFBundleIdentifier": "local.logostudio.LogoStudio",
                "SUFeedURL": "https://raw.githubusercontent.com/example/GlowLogoStudio/main/updates/control-center.xml",
                "SURequireSignedFeed": True,
                "SURequireFeedBundleIdentifier": True,
                "SUVerifyUpdateBeforeExtraction": True,
                "SUAllowsPackageUpdates": False,
                "SUAllowsKeyRotationBeforeExtraction": False,
                "SUSignedFeedFailureExpirationInterval": 0,
                "SUPublicEDKey": KEY,
            }
            metadata.update(changes or {})
            if remove:
                del metadata[remove]
            with ZipFile(archive, "w") as z:
                z.writestr(HOST, plistlib.dumps(metadata))
                if controls:
                    z.writestr(CONTROL, plistlib.dumps({"CFBundleIdentifier": metadata["CFBundleIdentifier"] + ".Controls"}))
            sdk.write_bytes(sdk_bytes)
            env = dict(os.environ, TEST_SDK_PIN=SDK_PIN, TEST_PUBLIC_KEY=public,
                       TEST_SIGNATURE=signature, TEST_FAILED_TOOL=failed_tool, PYTHONDONTWRITEBYTECODE="1")
            env.pop("PYTHONOPTIMIZE", None)
            cmd = [sys.executable] + (["-O"] if optimized else [])
            completed = subprocess.run(cmd + ["-c", RUNNER, str(SCRIPT),
                "--sdk-archive", str(sdk), "--account", "fake-test-account",
                "--archive", str(archive), "--output", str(output)],
                capture_output=True, text=True, env=env, timeout=15)
            return completed, output.read_bytes() if output.exists() else None

    def test_valid_fixture_signs_and_verifies_both_interpreters(self):
        for optimized in (False, True):
            with self.subTest(optimized=optimized):
                result, output = self.run_case(optimized=optimized)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIsNotNone(output)
                self.assertIn(b"v1.0.2/GlowLogoStudio-1.0.2.zip", output)
                self.assertIn(SIGNATURE.encode(), output)
                self.assertIn("MOCK sign-feed", result.stdout)
                self.assertEqual(result.stdout.count("MOCK verify"), 2)

    def test_unsafe_metadata_rejected_before_tools_both_interpreters(self):
        cases = [
            ("no-controls", {"controls": False}),
            ("missing-field", {"remove": "CFBundleVersion"}),
            ("version", {"changes": {"CFBundleShortVersionString": "1.0.2-beta"}}),
            ("build", {"changes": {"CFBundleVersion": "-1"}}),
            ("repository", {"changes": {"LogoStudioGitHubRepository": "https://evil.example"}}),
            ("archive-name", {"filename": "unrelated.zip"}),
            ("feed-url", {"changes": {"SUFeedURL": "https://evil.example/feed.xml"}}),
            ("signed-feed", {"changes": {"SURequireSignedFeed": False}}),
            ("bound-bundle", {"changes": {"SURequireFeedBundleIdentifier": False}}),
            ("verify-extraction", {"changes": {"SUVerifyUpdateBeforeExtraction": False}}),
            ("pkg-updates", {"changes": {"SUAllowsPackageUpdates": True}}),
            ("key-rotation", {"changes": {"SUAllowsKeyRotationBeforeExtraction": True}}),
            ("version-leading-zero", {"changes": {"CFBundleShortVersionString": "01.0.2"}}),
            ("build-not-string", {"changes": {"CFBundleVersion": 28}}),
            ("repo-parent", {"changes": {"LogoStudioGitHubRepository": "example/.."}}),
            ("invalid-bundle-id", {"changes": {"CFBundleIdentifier": "invalid bundle"}}),
            ("signed-feed-not-bool", {"changes": {"SURequireSignedFeed": 1}}),
            ("signed-feed-expiration", {"changes": {"SUSignedFeedFailureExpirationInterval": 86400}}),
            ("signed-feed-expiration-not-integer", {"changes": {"SUSignedFeedFailureExpirationInterval": False}}),
            ("missing-public-key", {"remove": "SUPublicEDKey"}),
            ("malformed-public-key", {"changes": {"SUPublicEDKey": "invalid-key"}}),
        ]
        for optimized in (False, True):
            for name, options in cases:
                with self.subTest(optimized=optimized, case=name):
                    result, output = self.run_case(optimized=optimized, **options)
                    self.assertNotEqual(result.returncode, 0, result.stdout)
                    self.assertIsNone(output)
                    self.assertNotIn("MOCK", result.stdout)

    def test_bad_sdk_hash_rejected_before_extract_both_interpreters(self):
        for optimized in (False, True):
            with self.subTest(optimized=optimized):
                result, output = self.run_case(optimized=optimized, sdk_bytes=b"bad SDK")
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIsNone(output)
                self.assertNotIn("MOCK", result.stdout)

    def test_keychain_mismatch_rejected_before_sign_both_interpreters(self):
        for optimized in (False, True):
            with self.subTest(optimized=optimized):
                result, output = self.run_case(optimized=optimized, public=OTHER_KEY)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIsNone(output)
                self.assertNotIn("MOCK sign-archive", result.stdout)

    def test_malformed_signature_rejected_before_verify_both_interpreters(self):
        malformed = [
            "invalid signature",
            base64.b64encode(b"S" * 63).decode(),
            SIGNATURE[:-3] + "x==",  # non-canonical pad bits
        ]
        for optimized in (False, True):
            for signature in malformed:
                with self.subTest(optimized=optimized, signature=signature):
                    result, output = self.run_case(optimized=optimized, signature=signature)
                    self.assertNotEqual(result.returncode, 0, result.stdout)
                    self.assertIsNone(output)
                    self.assertNotIn("MOCK verify", result.stdout)
                    self.assertNotIn("MOCK sign-feed", result.stdout)

    def test_external_tool_failure_never_writes_both_interpreters(self):
        for optimized in (False, True):
            for stage in ("extract", "verify", "sign-feed"):
                with self.subTest(optimized=optimized, stage=stage):
                    result, output = self.run_case(optimized=optimized, failed_tool=stage)
                    self.assertNotEqual(result.returncode, 0, result.stdout)
                    self.assertIsNone(output)


if __name__ == "__main__":
    unittest.main()
