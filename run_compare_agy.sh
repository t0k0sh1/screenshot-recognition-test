#!/usr/bin/env bash
# Usage: ./run_compare_agy.sh <agy-model> <new-screenshot> <run-name> [effort]
# Example: ./run_compare_agy.sh gemini-4-neon-high screenshots/new_diff.png neon_high_diff_1
#
# Same conditions as run_compare.sh, but through the Antigravity CLI (agy).
# Isolation: the model runs in a fresh temp directory outside this project that
# contains only current.png, new.png and .agents/hooks.json. A PreToolUse hook
# (scripts/agy_guard.py) allows only read_file/view_file on paths inside that
# directory (plus `finish`) and denies every other tool call, failing closed.
# The guard's decisions are saved to guard.log. After the run, the saved agy
# conversation is deleted so no run can recall an earlier one.
set -euo pipefail
cd "$(dirname "$0")"
project="$PWD"

model="$1"; new_png="$2"; name="$3"; effort="${4:-}"
out_dir="$project/runs/$name"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir" "$work_dir.guard.log"' EXIT
mkdir -p "$out_dir" "$work_dir/.agents"
cp screenshots/current.png "$work_dir/current.png"
cp "$new_png" "$work_dir/new.png"
cat > "$work_dir/.agents/hooks.json" <<EOF
{"benchmark-guard": {"PreToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "python3 -I $project/scripts/agy_guard.py", "timeout": 10}]}]}}
EOF

prompt=$(sed -e "s#{{CURRENT}}#$work_dir/current.png#" -e "s#{{NEW}}#$work_dir/new.png#" prompts/compare.md)

cd "$work_dir"
agy -p "$prompt" \
  --model "$model" \
  ${effort:+--effort "$effort"} \
  --output-format stream-json \
  --print-timeout 600s > "$out_dir/stream.jsonl" 2> "$out_dir/stderr.log" || true
cp "$work_dir.guard.log" "$out_dir/guard.log" 2>/dev/null || : > "$out_dir/guard.log"

python3 - "$out_dir" <<'EOF'
import json, sys, pathlib
out = pathlib.Path(sys.argv[1])
calls, result, conv, usage, status = [], "", None, {}, None
for line in (out / "stream.jsonl").read_text().splitlines():
    try:
        ev = json.loads(line)
    except json.JSONDecodeError:
        continue
    if ev.get("event") == "init":
        conv = ev.get("conversation_id")
    s = ev.get("step_update", {})
    if s.get("step_type") == "tool" and s.get("state") in ("DONE", "ERROR"):
        info = s.get("tool_info", {})
        line = f'{s["state"]} {s.get("tool_name")} {json.dumps(info.get("parameters", {}), ensure_ascii=False)}'
        if info.get("error"):
            line += f'  -> {info["error"].get("message", "")}'
        calls.append(line)
    if s.get("usage"):
        for k, v in s["usage"].items():
            usage[k] = usage.get(k, 0) + v
    if ev.get("event") == "result":
        r = ev.get("result", {})
        result, status = r.get("response", ""), r.get("status")
(out / "tool_calls.txt").write_text("\n".join(calls) + "\n")
(out / "result.txt").write_text(result + "\n")
(out / "conversation_id.txt").write_text((conv or "") + "\n")
print("tool calls:"); print("\n".join(calls))
print("status:", status, "usage:", usage)
print(result)
EOF

conv=$(tr -d '\n' < "$out_dir/conversation_id.txt")
if [ -n "$conv" ]; then
  agy conversations clean --yes "$conv" > /dev/null 2>&1 || true
  rm -rf "$HOME/.gemini/antigravity-cli/brain/$conv"
fi
