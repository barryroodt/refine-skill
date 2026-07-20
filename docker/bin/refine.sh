#!/usr/bin/env bash
# refine.sh — container outer loop. Orchestrates pi judge -> decide_stop -> pi hitl.
#
# Usage: refine.sh /work --iterations N --model M --image TAG [--no-log] [--pi-timeout SECS]
#
# Two pi paths (selected by env, not flags):
#   REFINE_USE_STUB=1    → stub mode (tests). call_pi exports PI_STUB_MODE/PASS/SHADOW
#                          and invokes $PI_BIN with no CLI args.
#   REFINE_USE_STUB=0    → real pi: -p --mode text --skill ... --provider ... <prompt>
#
# Exit codes:
#   0    converged cleanly
#   1    max iterations reached
#   2    bad args / invalid work dir
#   5    model not found in image catalog
#   10   pi crash / timeout
#   11   judge output: no fenced ```json block, or block not valid JSON
#   12   hitl partial apply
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
EXTRACT_JSON="$LIB/extract-json.sh"

PI_BIN="${PI_BIN:-pi}"
USE_STUB="${REFINE_USE_STUB:-0}"

SKILLS_DIR="${REFINE_SKILLS_DIR:-/opt/refine-skill/skills}"
JUDGE_SKILL="$SKILLS_DIR/skill-forge-judge"
HITL_SKILL="$SKILLS_DIR/skill-forge-hitl"

# Progress logger. One line per phase. Goes to stderr so it reaches the
# user terminal even when stdout is piped. Format: [refine HH:MM:SS] msg
say() {
  if [[ "${REFINE_QUIET:-0}" != "1" ]]; then
    printf '[refine %s] %s\n' "$(date -u +%H:%M:%S)" "$*" >&2
  fi
}

# Wall-clock elapsed (sec) since named anchor. Stores anchors in shell vars.
TS_START=$(date +%s)
elapsed() { echo $(( $(date +%s) - TS_START )); }

# call_pi <phase: judge|hitl> <out-file> <err-file> <tools> <skill-dir> <prompt>
# Branches on USE_STUB. Stub gets env vars + no CLI args. Real pi gets full args.
call_pi() {
  local phase="$1" out="$2" err="$3" tools="$4" skill="$5" prompt="$6"
  if [[ "$USE_STUB" == "1" ]]; then
    PI_STUB_MODE="$phase" PI_STUB_PASS="$pass" PI_STUB_SHADOW="$SHADOW" \
      PI_STUB_FIXTURES="${PI_STUB_FIXTURES:-}" \
      "$PI_BIN" > "$out" 2> "$err"
    return $?
  fi
  local args=(
    -p
    --mode text
    --no-session
    --no-extensions
    --no-prompt-templates
    --no-themes
    --provider "$provider"
    --model "$model"
    --skill "$skill"
    --tools "$tools"
    "$prompt"
  )
  if [[ "$verbose" == "1" ]]; then
    # Tee pi stderr to our stderr so user sees live tool calls / token usage.
    if command -v timeout >/dev/null 2>&1; then
      timeout "$pi_timeout" "$PI_BIN" "${args[@]}" > "$out" 2> >(tee "$err" >&2)
    else
      "$PI_BIN" "${args[@]}" > "$out" 2> >(tee "$err" >&2)
    fi
  else
    if command -v timeout >/dev/null 2>&1; then
      timeout "$pi_timeout" "$PI_BIN" "${args[@]}" > "$out" 2> "$err"
    else
      "$PI_BIN" "${args[@]}" > "$out" 2> "$err"
    fi
  fi
}

# --- arg parse ---
work=""; iterations=3; model="claude-sonnet-4-5"; image=""; no_log=0; pi_timeout=600
verbose=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --iterations) iterations="$2"; shift 2 ;;
    --model) model="$2"; shift 2 ;;
    --image) image="$2"; shift 2 ;;
    --no-log) no_log=1; shift ;;
    --pi-timeout) pi_timeout="$2"; shift 2 ;;
    --verbose) verbose=1; shift ;;
    /*) work="$1"; shift ;;
    *) echo "refine.sh: unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$work" && -d "$work" && -f "$work/SKILL.md" ]] || {
  echo "refine.sh: invalid work dir: $work" >&2; exit 2;
}

say "starting: $work (model=$model, iterations=$iterations)"

# --- derive provider from model (mirrors host providers.js) ---
# For groq/ollama/local, the model id includes a "<provider>/" prefix in our
# user-facing convention. Pi expects --provider and --model separately and
# prefixes internally, so strip the prefix when present.
case "$model" in
  claude-*)             provider="anthropic" ;;
  gpt-*|o1*|o3*)        provider="openai" ;;
  gemini-*)             provider="google" ;;
  grok-*)               provider="xai" ;;
  mistral-*)            provider="mistral" ;;
  groq/*)               provider="groq";   model="${model#groq/}" ;;
  ollama/*)             provider="ollama"; model="${model#ollama/}" ;;
  local/*)              provider="local";  model="${model#local/}" ;;
  stub|stub:*)          provider="stub" ;;     # for tests
  *)                    provider="anthropic" ;; # fallback; pi will error if mismatched
esac

# --- preflight: model resolves in the bundled pi catalog ---
# The pi model catalog lives in the Docker *image*, not the npm CLI, so a valid
# provider slug the image predates otherwise fails deep in the first judge call
# as a generic crash (exit 10) with a useless "verbose-retry" hint. Catch it
# here with an actionable signal instead. `pi --list-models` lists only a
# provider whose credential env var is present; we forward it, so the list is
# authoritative. Skip under stub mode and when the catalog can't be read (never
# false-fail on an unreadable catalog).
if [[ "$USE_STUB" != "1" ]]; then
  if catalog=$("$PI_BIN" --list-models 2>/dev/null) && [[ -n "$catalog" ]]; then
    if ! grep -qiF -- "$model" <<<"$catalog"; then
      stem="${model%%-[0-9]*}"
      {
        echo "refine.sh: model '$model' not found in the image's pi catalog."
        echo "The catalog is baked into image '$image', not the npm CLI; a newer"
        echo "model may require a newer image tag. Closest supported slugs:"
        grep -ioE "${stem}[a-zA-Z0-9._-]*" <<<"$catalog" | sort -u | sed 's/^/    /' || true
      } >&2
      exit 5
    fi
  fi
fi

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
say "preparing shadow worktree"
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
  # On error exits, preserve pass-N scratch (judge.out/err, hitl.out/err)
  # under /work/.refine/debug/ so the user can diagnose without entering
  # the (now-destroyed) container.
  if [[ "$code" -ge 10 && -d "$SHADOW/.refine-internal" ]]; then
    mkdir -p "$work/.refine/debug"
    cp -r "$SHADOW/.refine-internal/." "$work/.refine/debug/" 2>/dev/null || true
  fi
  shadow_sync_back "$SHADOW" "$work" 2>/dev/null || true
  if [[ "$no_log" -eq 0 && -f "$LOG_PATH" ]]; then
    log_finalize "$LOG_PATH" "$reason" 2>/dev/null || true
  fi
  exit "$code"
}
trap 'finalize_and_exit 130 interrupted' SIGINT
trap 'finalize_and_exit 143 interrupted' SIGTERM

# --- prompts ---
# Judge prompt: ask the skill to do its scoring AND emit a fenced JSON block.
build_judge_prompt() {
  cat <<EOF
Apply the skill-forge-judge rubric to the skill at $SHADOW (SKILL.md plus any references/). Use only the read tool — do not modify files.

After your normal markdown report, append a single fenced \`\`\`json code block as the LAST thing in your response. Schema:

\`\`\`json
{
  "score": <int>,
  "max": <int>,
  "grade": "A|B|C|D|F",
  "items": [
    { "id": 1, "title": "<short>", "priority": "HIGH|MEDIUM|LOW", "body": "<one-sentence improvement>" }
  ]
}
\`\`\`

The JSON block is parsed by the refine harness and must be valid JSON. If you have no improvements to suggest, emit \`"items": []\`.
EOF
}

# Hitl prompt: apply the prior judge's items to shadow. Auto-approve.
build_hitl_prompt() {
  local judge_md="$1"
  cat <<EOF
Apply the numbered improvements below to the skill at $SHADOW. Use the read, edit, write, and bash tools. Auto-approve every item (mode "(A)pprove all"). After each item, run:

  git -C $SHADOW add -A
  git -C $SHADOW -c user.email=refine@jumptag -c user.name=refine-skill commit -m "<item title>"

so each applied item produces exactly one commit. Skip items you cannot apply cleanly; do not bundle.

---
$judge_md
EOF
}

# --- pass loop ---
prev_score=0
prev_max=0
stop_reason=""
for ((pass=1; pass<=iterations; pass++)); do
  pass_dir="$SHADOW/.refine-internal/passes/$pass"
  mkdir -p "$pass_dir"
  say "pass $pass/$iterations: judging skill (calling pi)..."
  ts_judge=$(date +%s)

  # --- judge ---
  judge_prompt=$(build_judge_prompt)
  call_pi judge "$pass_dir/judge.out" "$pass_dir/judge.err" \
    "read" "$JUDGE_SKILL" "$judge_prompt" || {
    # A model the image doesn't know can slip past preflight (unreadable
    # catalog) and surface here; classify it as exit 5, not a generic crash.
    if [[ "$pass" -eq 1 ]] && grep -qiE 'model .*not found|unknown model|no such model' \
        "$pass_dir/judge.err" 2>/dev/null; then
      say "pass $pass: model '$model' not resolvable in image catalog"
      finalize_and_exit 5 model_not_found
    fi
    say "pass $pass: judge crashed after $(($(date +%s)-ts_judge))s (see /work/.refine/debug)"
    finalize_and_exit 10 pi_crash
  }
  say "pass $pass: judge returned in $(($(date +%s)-ts_judge))s"

  # Extract JSON block. In stub mode the stub already wrote JSON to stdout,
  # so judge.out is already pure JSON; extract-json handles both shapes
  # (no fenced block → treat whole stdin as JSON if valid).
  if jq -e . "$pass_dir/judge.out" >/dev/null 2>&1; then
    cp "$pass_dir/judge.out" "$pass_dir/judge.json"
  else
    bash "$EXTRACT_JSON" < "$pass_dir/judge.out" > "$pass_dir/judge.json" 2> "$pass_dir/judge.parse-err" || {
      finalize_and_exit 11 judge_parse
    }
  fi

  # --- decide stop ---
  reason=$(bash "$DECIDE_STOP" \
    --pass "$pass" --prev-score "$prev_score" --prev-max "$prev_max" \
    --max-iter "$iterations" \
    --judge "$pass_dir/judge.json") || {
    finalize_and_exit 11 judge_parse
  }

  score=$(jq -r '.score' "$pass_dir/judge.json")
  max=$(jq -r '.max' "$pass_dir/judge.json")
  grade=$(jq -r '.grade' "$pass_dir/judge.json")
  item_count=$(jq '.items | length' "$pass_dir/judge.json")
  delta=$(( pass == 1 ? 0 : score - prev_score ))
  say "pass $pass: score=$score/$max grade=$grade delta=$delta items=$item_count"

  if [[ -n "$reason" ]]; then
    say "pass $pass: stopping ($reason)"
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
  say "pass $pass: applying $item_count item(s) via hitl (calling pi)..."
  ts_hitl=$(date +%s)
  hitl_prompt=$(build_hitl_prompt "$(cat "$pass_dir/judge.out")")
  call_pi hitl "$pass_dir/hitl.log" "$pass_dir/hitl.err" \
    "read,edit,write,bash" "$HITL_SKILL" "$hitl_prompt" || {
    say "pass $pass: hitl crashed after $(($(date +%s)-ts_hitl))s (see /work/.refine/debug)"
    finalize_and_exit 12 hitl_partial
  }
  applied=$(cd "$SHADOW" && git rev-list --count "$start_sha"..HEAD)
  say "pass $pass: hitl returned in $(($(date +%s)-ts_hitl))s, $applied commit(s) applied"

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
  prev_max="$max"
done

if [[ -z "$stop_reason" ]]; then
  stop_reason="max_iterations"
  exit_code=1
else
  exit_code=0
fi

say "done: stop_reason=$stop_reason total_elapsed=$(elapsed)s"
finalize_and_exit "$exit_code" "$stop_reason"
