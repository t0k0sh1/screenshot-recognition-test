#!/usr/bin/env bash
# Usage: ./run_compare_opencode.sh <provider/model[#variant]> <new-screenshot> <run-name>
# Example: ./run_compare_opencode.sh opencode/deepseek-v4.1-flash-free screenshots/new_diff.png ds41_diff_1
#
# Same conditions as run_compare.sh, but through the opencode CLI.
# Isolation: opencode runs with a private server (--standalone) in a fresh temp
# directory holding only current.png and new.png, wrapped in the same macOS
# sandbox as Codex (scripts/codex_isolation.sb), which denies reading this
# project, ~/.claude, ~/.gemini and the Claude scratch directory to opencode and
# everything it spawns. Shell, edit and web tools are denied by config. Both
# images are attached to the message. The session is deleted after the run.
set -euo pipefail
cd "$(dirname "$0")"
project="$PWD"

model="$1"; new_png="$2"; name="$3"
out_dir="$project/runs/$name"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$out_dir"
cp screenshots/current.png "$work_dir/current.png"
cp "$new_png" "$work_dir/new.png"

prompt=$(sed -e "s#{{CURRENT}}#$work_dir/current.png#" -e "s#{{NEW}}#$work_dir/new.png#" \
             -e "s#Read ツールで読み込み#添付画像を確認し#" prompts/compare.md)

config='{"permission":{"bash":"deny","edit":"deny","webfetch":"deny","websearch":"deny","external_directory":"deny"}}'

cd "$work_dir"
OPENCODE_CONFIG_CONTENT="$config" \
  sandbox-exec -f "$project/scripts/codex_isolation.sb" \
  opencode run --standalone --archived --format json -m "$model" \
    -f "$work_dir/current.png" -f "$work_dir/new.png" \
    "$prompt" < /dev/null > "$out_dir/events.jsonl" 2> "$out_dir/stderr.log" || true

python3 - "$out_dir" <<'EOF'
import json, sys, pathlib
out = pathlib.Path(sys.argv[1])
calls, texts, sessions, other = [], [], set(), []
for line in (out / "events.jsonl").read_text().splitlines():
    try:
        ev = json.loads(line)
    except json.JSONDecodeError:
        other.append(line[:300]); continue
    if ev.get("sessionID"):
        sessions.add(ev["sessionID"])
    part = ev.get("part") or {}
    if part.get("type") == "tool":
        calls.append(json.dumps(part, ensure_ascii=False)[:400])
    elif part.get("type") == "text" and part.get("text"):
        texts.append(part["text"])
    elif ev.get("type") in ("error",):
        calls.append("ERROR " + json.dumps(ev, ensure_ascii=False)[:400])
(out / "tool_calls.txt").write_text("\n".join(calls) + "\n")
(out / "result.txt").write_text(texts[-1] if texts else "")
(out / "session_ids.txt").write_text("\n".join(sorted(sessions)) + "\n")
print("event types:", sorted({json.loads(l).get("type","?") for l in (out/"events.jsonl").read_text().splitlines() if l.startswith("{")}))
print("tool calls:"); print("\n".join(calls))
if other: print("non-json:", other[:5])
print((out / "result.txt").read_text())
EOF

for s in $(cat "$out_dir/session_ids.txt"); do
  # --standalone keeps this from starting opencode's background service.
  opencode session delete --standalone "$s" >/dev/null 2>&1 || echo "could not delete session $s" >&2
done
