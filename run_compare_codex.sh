#!/usr/bin/env bash
# Usage: ./run_compare_codex.sh <codex-model> <new-screenshot> <run-name> [effort]
# Example: ./run_compare_codex.sh gpt-6.1-terra screenshots/new_diff.png terra_high_diff_1 high
#
# Same conditions as run_compare.sh, but through the Codex CLI.
# Isolation: Codex runs in a fresh temp directory holding only current.png and
# new.png, wrapped in a macOS sandbox (scripts/codex_isolation.sb) that denies
# reading this project, ~/.claude, ~/.gemini and the Claude scratch directory to
# Codex and everything it spawns. Codex's own command sandbox cannot nest inside
# it, so shell commands fail; the model can only view images. Sessions are
# ephemeral, so no run can recall an earlier one. All events go to events.jsonl.
set -euo pipefail
cd "$(dirname "$0")"
project="$PWD"

model="$1"; new_png="$2"; name="$3"; effort="${4:-}"
out_dir="$project/runs/$name"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$out_dir"
cp screenshots/current.png "$work_dir/current.png"
cp "$new_png" "$work_dir/new.png"

# Codex views images with its image tool rather than a tool named Read.
prompt=$(sed -e "s#{{CURRENT}}#$work_dir/current.png#" -e "s#{{NEW}}#$work_dir/new.png#" \
             -e "s#Read ツールで読み込み#画像を開いて確認し#" prompts/compare.md)

cd "$work_dir"
env -u CODEX_COMPANION_SESSION_ID -u CODEX_COMPANION_TRANSCRIPT_PATH -u CLAUDE_PLUGIN_DATA \
  sandbox-exec -f "$project/scripts/codex_isolation.sb" \
  codex exec \
    -m "$model" \
    ${effort:+-c "model_reasoning_effort=\"$effort\""} \
    --skip-git-repo-check --ephemeral --sandbox read-only -C "$work_dir" \
    --json -o "$work_dir/last.txt" \
    "$prompt" < /dev/null > "$out_dir/events.jsonl" 2> "$out_dir/stderr.log" || true
cp "$work_dir/last.txt" "$out_dir/result.txt" 2>/dev/null || : > "$out_dir/result.txt"

python3 - "$out_dir" <<'EOF'
import json, sys, pathlib
out = pathlib.Path(sys.argv[1])
calls, usage = [], {}
for line in (out / "events.jsonl").read_text().splitlines():
    try:
        ev = json.loads(line)
    except json.JSONDecodeError:
        continue
    it = ev.get("item", {})
    if ev.get("type") == "item.completed" and it.get("type") not in ("agent_message", "reasoning", "error"):
        calls.append(json.dumps(it, ensure_ascii=False)[:400])
    if ev.get("type") == "turn.completed":
        usage = ev.get("usage", {})
    if ev.get("type") in ("turn.failed", "error"):
        calls.append("FAILED " + json.dumps(ev, ensure_ascii=False)[:400])
(out / "tool_calls.txt").write_text("\n".join(calls) + "\n")
print("tool calls:"); print("\n".join(calls))
print("usage:", usage)
print((out / "result.txt").read_text())
EOF
