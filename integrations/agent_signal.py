#!/usr/bin/env python3
"""Local-only status bridge; no prompt, transcript or audio storage, no network."""
import argparse
import hashlib
import json
import os
import shlex
import stat
import sys
import tempfile
import time
from pathlib import Path

STATES = ("idle", "working", "waiting", "done")
CODEX = {"UserPromptSubmit": "working", "PreModelRequest": "working", "PreToolUse": "working", "PostToolUse": "working", "PermissionRequest": "waiting", "Stop": "done", "Interrupt": "idle", "SessionEnd": "idle"}
CLAUDE = {"UserPromptSubmit": "working", "PreToolUse": "working", "PostToolUse": "working", "PermissionRequest": "waiting", "Stop": "done", "SessionEnd": "idle"}

def directory():
    return Path.home() / "Library/Application Support/LogoStudio/agent-events"

def publish(state, identity):
    base = directory()
    base.mkdir(parents=True, exist_ok=True, mode=0o700)
    info = base.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o022:
        raise ValueError("Unsafe signal directory")
    key = hashlib.sha256(identity.encode("utf-8")).hexdigest()
    fd, tmp = tempfile.mkstemp(prefix=".signal-", dir=base)
    try:
        with os.fdopen(fd, "w") as f:
            json.dump({"state": state, "timestamp": time.time()}, f)
        os.replace(tmp, base / (key + ".json"))
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)

def config(tool):
    events = CODEX if tool == "codex" else CLAUDE
    # Resolve the absolute path at generation time; user chooses where to install.
    exe = "/usr/bin/python3"
    prefix = shlex.join([exe, str(Path(__file__).resolve()), "--hook", tool])
    return {"hooks": {event: [{"matcher": "*", "hooks": [{"type": "command", "command": prefix, "timeout": 3}]}] for event in events}}

def main():
    p = argparse.ArgumentParser(description=__doc__)
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--emit", choices=STATES)
    g.add_argument("--hook", choices=("codex", "claude"))
    g.add_argument("--config", choices=("codex", "claude"))
    p.add_argument("--session", default="manual")
    args = p.parse_args()
    if args.config:
        print(json.dumps(config(args.config), indent=2))
        return
    if args.emit:
        publish(args.emit, "manual:" + args.session)
        return
    # Hooks fail open: never decide an approval or block any agent operation.
    try:
        data = json.loads(sys.stdin.buffer.read(2 * 1024 * 1024))
        if not isinstance(data, dict): return
        session = data.get("session_id")
        event = data.get("hook_event_name")
        table = CODEX if args.hook == "codex" else CLAUDE
        if not isinstance(session, str) or not session or not isinstance(event, str) or event not in table:
            return
        publish(table[event], args.hook + ":" + session)
    except (OSError, ValueError, TypeError):
        pass
    # Empty stdout: default agent behavior, including normal approval prompts.

if __name__ == "__main__":
    main()
