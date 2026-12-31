import hashlib, json, os, shlex, stat, subprocess, sys, tempfile, time, unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("agent_signal.py")
class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, HOME=self.tmp.name)
        self.base = Path(self.tmp.name) / "Library/Application Support/LogoStudio/agent-events"
    def tearDown(self):
        self.tmp.cleanup()
    def run_hook(self, *args, payload=None):
        return subprocess.run([sys.executable, str(SCRIPT), *args], input=payload, text=True, env=self.env, check=True, capture_output=True)
    def test_local_state_only_and_approval_unchanged(self):
        payload = {"session_id":"test", "hook_event_name":"PermissionRequest", "prompt":"secret not stored", "tool_input":{"command":"private"}}
        result = self.run_hook("--hook", "codex", payload=json.dumps(payload))
        self.assertEqual(result.stdout, "")
        files = list(self.base.glob("*.json"))
        self.assertEqual(len(files), 1)
        stored = json.loads(files[0].read_text())
        self.assertEqual(set(stored), {"state", "timestamp"})
        self.assertEqual(stored["state"], "waiting")
        self.assertLess(abs(time.time()-stored["timestamp"]), 10)
        payload["hook_event_name"] = "Stop"
        self.run_hook("--hook", "codex", payload=json.dumps(payload))
        self.assertEqual(json.loads(files[0].read_text())["state"],"done")
    def test_manual_and_invalid(self):
        self.run_hook("--hook","claude",payload="invalid")
        self.assertFalse(self.base.exists())
        self.run_hook("--emit","working")
        self.assertEqual(json.loads(next(self.base.glob("*.json")).read_text())["state"],"working")
    def test_config_generation(self):
        config = json.loads(self.run_hook("--config","codex").stdout)
        self.assertIn("PermissionRequest", config["hooks"])
        self.assertIn("Stop", config["hooks"])
        self.assertFalse(self.base.exists())

    def test_codex_and_claude_events_keep_sessions_separate(self):
        events = {
            "codex": {"UserPromptSubmit": "working", "PreModelRequest": "working",
                      "PreToolUse": "working", "PostToolUse": "working",
                      "PermissionRequest": "waiting", "Stop": "done",
                      "Interrupt": "idle", "SessionEnd": "idle"},
            "claude": {"UserPromptSubmit": "working", "PreToolUse": "working",
                       "PostToolUse": "working", "PermissionRequest": "waiting",
                       "Stop": "done", "SessionEnd": "idle"},
        }
        for tool, expected in events.items():
            key = hashlib.sha256((tool + ":shared-test-id").encode()).hexdigest()
            path = self.base / (key + ".json")
            for event, state in expected.items():
                result = self.run_hook("--hook", tool, payload=json.dumps({
                    "session_id": "shared-test-id", "hook_event_name": event,
                }))
                self.assertEqual(result.stdout, "")
                self.assertEqual(json.loads(path.read_text())["state"], state)
                self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        self.assertEqual(len(list(self.base.glob("*.json"))), 2)

    def test_unrecognized_events_and_missing_fields_do_not_write_state(self):
        for payload in [None, [], {}, {"session_id": "s"},
                        {"session_id": "s", "hook_event_name": "Unknown"},
                        {"session_id": "", "hook_event_name": "Stop"}]:
            result = self.run_hook("--hook", "codex", payload=json.dumps(payload))
            self.assertEqual(result.stdout, "")
        self.assertFalse(self.base.exists())

    def test_unsafe_signal_directory_is_rejected_without_blocking_hook(self):
        self.base.mkdir(parents=True)
        self.base.chmod(0o777)
        payload = json.dumps({"session_id": "s", "hook_event_name": "PermissionRequest"})
        result = self.run_hook("--hook", "codex", payload=payload)
        self.assertEqual(result.stdout, "")
        self.assertEqual(list(self.base.iterdir()), [])

    def test_symbolic_link_signal_directory_is_not_followed(self):
        self.base.parent.mkdir(parents=True)
        target = Path(self.tmp.name) / "outside"
        target.mkdir(mode=0o700)
        self.base.symlink_to(target, target_is_directory=True)
        self.run_hook("--hook", "claude", payload=json.dumps({
            "session_id": "s", "hook_event_name": "Stop"
        }))
        self.assertEqual(list(target.iterdir()), [])

    def test_hook_templates_use_current_script_path_and_do_not_install(self):
        for tool, count in [("codex", 8), ("claude", 6)]:
            config = json.loads(self.run_hook("--config", tool).stdout)
            self.assertEqual(len(config["hooks"]), count)
            for groups in config["hooks"].values():
                hook = groups[0]["hooks"][0]
                self.assertEqual(hook["type"], "command")
                self.assertEqual(hook["timeout"], 3)
                self.assertEqual(shlex.split(hook["command"]),
                                 ["/usr/bin/python3", str(SCRIPT.resolve()), "--hook", tool])
        self.assertFalse(self.base.exists())

if __name__ == "__main__":
    unittest.main()
