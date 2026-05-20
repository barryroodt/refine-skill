#!/usr/bin/env bash
# refine.sh — container outer loop. Orchestrates pi judge -> decide_stop -> pi hitl.
#
# Usage: refine.sh /work --iterations N --model M --image TAG [--no-log] [--pi-timeout SECS]
#
# Env contract:
#   PI_BIN   path to pi (or stub) executable.        default: `pi`
#
# Exit codes (also written to log.stop_reason where applicable):
#   0    converged cleanly
#   1    max iterations reached
#   10   pi crash
#   11   judge output malformed
#   12   hitl partial apply
#   13   disk / OOM
#   14   lock held
#   130  SIGINT
#   143  SIGTERM

set -euo pipefail

LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib"
# shellcheck source=../lib/shadow.sh
source "$LIB/shadow.sh"
# shellcheck source=../lib/log-writer.sh
source "$LIB/log-writer.sh"
DECIDE_STOP="$LIB/decide-stop.sh"
PI_BIN="${PI_BIN:-pi}"

# --- arg parse ---
work=""; iterations=3; model="claude-sonnet-4-5"; image=""; no_log=0; pi_timeout=600
while [[ $# -gt 0 ]]; do
  case "$1" in
    --iterations) iterations="$2"; shift 2 ;;
    --model) model="$2"; shift 2 ;;
    --image) image="$2"; shift 2 ;;
    --no-log) no_log=1; shift ;;
    --pi-timeout) pi_timeout="$2"; shift 2 ;;
    /*) work="$1"; shift ;;
    *) echo "refine.sh: unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$work" && -d "$work" && -f "$work/SKILL.md" ]] || {
  echo "refine.sh: invalid work dir: $work" >&2; exit 2;
}

# --- lock ---
mkdir -p "$work/.refine"
LOCK_DIR="$work/.refine/.lock.d"
if mkdir "$LOCK_DIR" 2>/dev/null; then
  trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT
else
  echo "refine.sh: another refine running on $work" >&2
  exit 14
fi

# --- shadow setup ---
SHADOW="${REFINE_SHADOW_DIR:-/var/refine/shadow}"
rm -rf "$SHADOW"
mkdir -p "$(dirname "$SHADOW")"
shadow_init "$work" "$SHADOW"

# --- log setup ---
LOG_PATH="$work/.refine/log.json"
skill_name=$(awk -F': *' '/^name:/ {print $2; exit}' "$work/SKILL.md")
[[ -z "$skill_name" ]] && skill_name="$(basename "$work")"
if [[ "$no_log" -eq 0 ]]; then
  log_init "$LOG_PATH" "$skill_name" "$model" "$image"
fi

# --- signal handling ---
finalize_and_exit() {
  local code="$1"
  local reason="$2"
  shadow_sync_back "$SHADOW" "$work" || true
  if [[ "$no_log" -eq 0 && -f "$LOG_PATH" ]]; then
    log_finalize "$LOG_PATH" "$reason"
  fi
  exit "$code"
}
trap 'finalize_and_exit 130 interrupted' SIGINT
trap 'finalize_and_exit 143 interrupted' SIGTERM

# --- pass loop ---
prev_score=0
stop_reason=""
for ((pass=1; pass<=iterations; pass++)); do
  pass_dir="$SHADOW/.refine-internal/passes/$pass"
  mkdir -p "$pass_dir"

  # --- judge ---
  if ! PI_STUB_MODE=judge PI_STUB_PASS="$pass" PI_STUB_SHADOW="$SHADOW" \
       "$PI_BIN" > "$pass_dir/judge.json" 2> "$pass_dir/judge.err"; then
    finalize_and_exit 10 pi_crash
  fi

  # --- decide stop ---
  reason=$(bash "$DECIDE_STOP" \
    --pass "$pass" --prev-score "$prev_score" --max-iter "$iterations" \
    --judge "$pass_dir/judge.json") || {
    finalize_and_exit 11 judge_parse
  }

  score=$(jq -r '.score' "$pass_dir/judge.json")
  max=$(jq -r '.max' "$pass_dir/judge.json")
  grade=$(jq -r '.grade' "$pass_dir/judge.json")
  delta=$(( pass == 1 ? 0 : score - prev_score ))

  if [[ -n "$reason" ]]; then
    if [[ "$no_log" -eq 0 ]]; then
      pass_record=$(jq -n \
        --argjson n "$pass" --argjson score "$score" --argjson max "$max" \
        --arg grade "$grade" --argjson delta "$delta" \
        '{ n: $n, score: $score, max: $max, grade: $grade, delta: $delta, items: [], stopped_before_hitl: true }')
      log_append_pass "$LOG_PATH" "$pass_record"
    fi
    stop_reason="$reason"
    break
  fi

  # --- hitl ---
  start_sha=$(cd "$SHADOW" && git rev-parse HEAD)
  if ! PI_STUB_MODE=hitl PI_STUB_PASS="$pass" PI_STUB_SHADOW="$SHADOW" \
       "$PI_BIN" > "$pass_dir/hitl.log" 2> "$pass_dir/hitl.err"; then
    finalize_and_exit 12 hitl_partial
  fi

  # --- per-item diffs ---
  items_json="[]"
  for sha in $(shadow_diff_since "$SHADOW" "$start_sha"); do
    msg=$(cd "$SHADOW" && git log -1 --format=%s "$sha")
    diff=$(shadow_show_commit "$SHADOW" "$sha")
    items_json=$(jq --arg sha "$sha" --arg msg "$msg" --arg diff "$diff" \
      '. + [{sha: $sha, commit_message: $msg, status: "applied", diff: $diff}]' <<<"$items_json")
  done

  if [[ "$no_log" -eq 0 ]]; then
    pass_record=$(jq -n \
      --argjson n "$pass" --argjson score "$score" --argjson max "$max" \
      --arg grade "$grade" --argjson delta "$delta" --argjson items "$items_json" \
      '{ n: $n, score: $score, max: $max, grade: $grade, delta: $delta, items: $items }')
    log_append_pass "$LOG_PATH" "$pass_record"
  fi

  prev_score="$score"
done

if [[ -z "$stop_reason" ]]; then
  stop_reason="max_iterations"
  exit_code=1
else
  exit_code=0
fi

finalize_and_exit "$exit_code" "$stop_reason"
