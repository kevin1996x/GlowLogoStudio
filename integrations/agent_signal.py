#!/usr/bin/env python3
"""Local-only status bridge; no prompt, transcript or audio storage, no network."""
import argparse
import fcntl
import hashlib
import json
import math
import os
import re
import secrets
import shlex
import stat
import sys
import time
from pathlib import Path

STATES = ("idle", "working", "waiting", "done")
CODEX = {"UserPromptSubmit": "working", "PreModelRequest": "working", "PreToolUse": "working", "PostToolUse": "working", "PermissionRequest": "waiting", "Stop": "done", "Interrupt": "idle", "SessionEnd": "idle"}
CLAUDE = {"UserPromptSubmit": "working", "PreToolUse": "working", "PostToolUse": "working", "PermissionRequest": "waiting", "Stop": "done", "SessionEnd": "idle"}

def directory():
    return Path.home() / "Library/Application Support/LogoStudio/agent-events"

# Only bridge-owned, valid, long-expired signals are eligible for removal.
# The retention window is much longer than any active signal lifetime.
RETENTION_SECONDS = 7 * 86400
CLEANUP_INTERVAL = 3600
SIGNAL_NAME = re.compile(r"[0-9a-f]{64}\.json")

def safe_regular(info):
    return (stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid()
            and info.st_mode & 0o022 == 0)

def prune_expired(dirfd, now):
    """Cooperate with publishers, never remove unrelated or unsafe files."""
    marker = os.open(".glowlogostudio-cleanup-v1", os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK,
                     0o600, dir_fd=dirfd)
    try:
        info = os.fstat(marker)
        if not safe_regular(info) or info.st_size not in (0, 1):
            return
        if info.st_size == 1 and os.read(marker, 1) != b"1":
            return
        # A newly created marker is empty; only a completed scan writes a byte.
        if info.st_size and now - info.st_mtime < CLEANUP_INTERVAL:
            return
        cutoff = now - RETENTION_SECONDS
        deadline = time.monotonic() + 0.25
        with os.scandir(dirfd) as entries:
            for entry in entries:
                if time.monotonic() >= deadline:
                    return  # Retry on the next hook; keep hook latency bounded.
                if not SIGNAL_NAME.fullmatch(entry.name):
                    continue
                try:
                    initial = entry.stat(follow_symlinks=False)
                    if not safe_regular(initial) or not 0 < initial.st_size < 4096 or initial.st_mtime > cutoff:
                        continue
                    fd = os.open(entry.name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK,
                                 dir_fd=dirfd)
                    with os.fdopen(fd, "rb") as stream:
                        opened = os.fstat(stream.fileno())
                        if not safe_regular(opened) or opened.st_mtime > cutoff or not 0 < opened.st_size < 4096:
                            continue
                        data = stream.read(4096)
                    if len(data) >= 4096:
                        continue
                    signal = json.loads(data)
                    if not isinstance(signal, dict) or set(signal) != {"state", "timestamp"}:
                        continue
                    stamp = signal["timestamp"]
                    if (signal["state"] not in STATES or type(stamp) not in (int, float)
                            or not math.isfinite(stamp) or not 0 <= stamp < cutoff):
                        continue
                    # Recheck the directory entry against the opened descriptor.
                    # Updated bridge writers share the directory lock.
                    current = os.stat(entry.name, dir_fd=dirfd, follow_symlinks=False)
                    if (safe_regular(current) and current.st_dev == opened.st_dev
                            and current.st_ino == opened.st_ino
                            and current.st_mtime_ns == opened.st_mtime_ns
                            and current.st_size == opened.st_size):
                        os.unlink(entry.name, dir_fd=dirfd)
                except (OSError, ValueError, OverflowError, TypeError):
                    continue
        os.lseek(marker, 0, os.SEEK_SET)
        os.write(marker, b"1")
        os.utime(marker, None)
    finally:
        os.close(marker)

def publish(state, identity):
    base = directory()
    base.mkdir(parents=True, exist_ok=True, mode=0o700)
    dirfd = os.open(base, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(dirfd)
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o022:
            raise ValueError("Unsafe signal directory")
        # Lock the directory itself rather than a user-replaceable lock file.
        fcntl.flock(dirfd, fcntl.LOCK_EX)
        key = hashlib.sha256(identity.encode("utf-8")).hexdigest()
        tmp = ".signal-" + secrets.token_hex(16)
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                     0o600, dir_fd=dirfd)
        try:
            with os.fdopen(fd, "w") as f:
                json.dump({"state": state, "timestamp": time.time()}, f)
            os.replace(tmp, key + ".json", src_dir_fd=dirfd, dst_dir_fd=dirfd)
        finally:
            try:
                os.unlink(tmp, dir_fd=dirfd)
            except FileNotFoundError:
                pass
        # Maintenance failure must never discard a successfully published event.
        try:
            prune_expired(dirfd, time.time())
        except (OSError, ValueError, OverflowError, TypeError):
            pass
    finally:
        os.close(dirfd)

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
