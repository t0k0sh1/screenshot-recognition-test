#!/usr/bin/env bash
# Usage: ./run_compare.sh <model> <new-screenshot> <run-name> [effort]
# Example: ./run_compare.sh claude-haiku-5-5 screenshots/new_diff.png haiku_diff high
#
# Isolation: the model runs in a fresh temp directory outside this project that
# contains only current.png and new.png. Read is the only tool, and it is allowed
# only inside that directory (reads elsewhere are denied in print mode), so the
# model cannot reach answer_key.md or the HTML sources. Every tool call is logged
# to tool_calls.txt for auditing.
set -euo pipefail
cd "$(dirname "$0")"
project="$PWD"

model="$1"; new_png="$2"; name="$3"; effort="${4:-}"
# Do not let an effort level inherited from a parent Claude Code session leak in.
unset CLAUDE_EFFORT
out_dir="$project/runs/$name"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$out_dir"
cp screenshots/current.png "$work_dir/current.png"
cp "$new_png" "$work_dir/new.png"

prompt=$(sed -e "s#{{CURRENT}}#$work_dir/current.png#" -e "s#{{NEW}}#$work_dir/new.png#" prompts/compare.md)

cd "$work_dir"
claude -p "$prompt" \
  --model "$model" \
  ${effort:+--effort "$effort"} \
  --tools Read \
  --allowedTools "Read(/$work_dir/**)" \
  --permission-mode dontAsk \
  --setting-sources "" \
  --no-session-persistence \
  --output-format stream-json --verbose > "$out_dir/stream.jsonl"

python3 - "$out_dir" <<'EOF'
import json, sys, pathlib
out = pathlib.Path(sys.argv[1])
calls, result, meta = [], "", {}
for line in (out / "stream.jsonl").read_text().splitlines():
    ev = json.loads(line)
    if ev.get("type") == "assistant":
        for c in ev["message"].get("content", []):
            if c.get("type") == "tool_use":
                calls.append(f'{c["name"]} {json.dumps(c["input"], ensure_ascii=False)}')
    elif ev.get("type") == "user":
        for c in ev["message"].get("content", []) if isinstance(ev["message"].get("content"), list) else []:
            if c.get("type") == "tool_result" and c.get("is_error"):
                calls.append(f'  -> ERROR: {str(c.get("content"))[:200]}')
    elif ev.get("type") == "result":
        result = ev.get("result", "")
        meta = {k: ev.get(k) for k in ("num_turns", "duration_ms", "total_cost_usd")}
(out / "tool_calls.txt").write_text("\n".join(calls) + "\n")
(out / "result.txt").write_text(result + "\n")
print("tool calls:"); print("\n".join(calls))
print("meta:", meta)
print(result)
EOF
