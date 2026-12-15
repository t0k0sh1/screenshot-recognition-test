#!/usr/bin/env python3
"""PreToolUse hook for agy: keep the model inside the isolated run directory.

The hook runs with its working directory set to <run_dir>/.agents (the folder
holding hooks.json), so the run directory is its parent. Only file-reading
tools whose every path argument resolves inside the run directory are allowed,
plus `finish`. Everything else is denied. Any error also results in deny, and
every decision is appended to <run_dir>/../<run_dir name>.guard.log.
"""
import json
import os
import sys

READ_TOOLS = {"read_file", "view_file"}
ALWAYS_OK = {"finish"}

run_dir = os.path.realpath(os.path.dirname(os.getcwd()))
log_path = run_dir + ".guard.log"


def emit(decision, reason, tool="?", args=None):
    with open(log_path, "a") as f:
        f.write(json.dumps({"tool": tool, "args": args, "decision": decision, "reason": reason},
                           ensure_ascii=False) + "\n")
    print(json.dumps({"decision": decision, "reason": reason}))
    sys.exit(0)


def inside(path):
    p = os.path.realpath(os.path.expanduser(path))
    return p == run_dir or p.startswith(run_dir + os.sep)


try:
    payload = json.load(sys.stdin)
    call = payload.get("toolCall", {})
    name = call.get("name", "")
    args = call.get("args", {}) or {}
    if name in ALWAYS_OK:
        emit("allow", "harmless tool", name, args)
    if name not in READ_TOOLS:
        emit("deny", f"tool '{name}' is not allowed in this benchmark", name, args)
    paths = [v for v in args.values() if isinstance(v, str) and (v.startswith("/") or v.startswith("~"))]
    if not paths:
        emit("deny", "no absolute path argument", name, args)
    if all(inside(p) for p in paths):
        emit("allow", "inside run directory", name, args)
    emit("deny", "path outside the run directory", name, args)
except SystemExit:
    raise
except Exception as e:  # fail closed
    emit("deny", f"guard error: {e}")
