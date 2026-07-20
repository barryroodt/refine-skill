#!/usr/bin/env bash
# decide-stop.sh — pure stop-rule function.
# Reads judge JSON file, prints stop_reason on stdout (empty = continue).
# Exits 11 if judge JSON malformed.

set -euo pipefail

OBSOLETE_RE='already (satisfied|done|covered)|no-?op|superseded|not applicable'
TRADEOFF_RE='trade-?off|diminishing|over-?engineer|LOW priority'

pass=""
prev_score=""
prev_max=""
max_iter=""
judge=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --pass) pass="$2"; shift 2 ;;
    --prev-score) prev_score="$2"; shift 2 ;;
    --prev-max) prev_max="$2"; shift 2 ;;
    --max-iter) max_iter="$2"; shift 2 ;;
    --judge) judge="$2"; shift 2 ;;
    *) echo "decide-stop: unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$pass" && -n "$prev_score" && -n "$max_iter" && -n "$judge" ]] || {
  echo "decide-stop: missing required arg" >&2
  exit 2
}

score=$(jq -e '.score // empty' "$judge" 2>/dev/null) || { exit 11; }
[[ -n "$score" ]] || exit 11
max=$(jq -r '.max // empty' "$judge")
jq -e '.items' "$judge" >/dev/null 2>&1 || exit 11

item_count=$(jq '.items | length' "$judge")

# Rule 2: empty items (fires on any pass — nothing to do means stop).
if [[ "$item_count" -eq 0 ]]; then
  echo "all_obsolete"
  exit 0
fi

# Rule 1: otherwise, pass 1 never stops (always give judge -> hitl one cycle).
if [[ "$pass" -eq 1 ]]; then
  exit 0
fi

# Rule 6 (checked before content rules so cap dominates): pass > cap.
if [[ "$pass" -gt "$max_iter" ]]; then
  echo "max_iterations"
  exit 0
fi

# Rule 3: all items obsolete (regex match on body).
obsolete_count=$(jq -r --arg re "$OBSOLETE_RE" \
  '[.items[] | select(.body | test($re; "i"))] | length' "$judge")
if [[ "$obsolete_count" -eq "$item_count" ]]; then
  echo "all_obsolete"
  exit 0
fi

# Rule 4: normalized score gain below threshold. The rubric `max` can move
# between passes (e.g. 120 -> 150), so a positive raw point delta can hide a
# normalized regression; compare fractions, not raw points. Threshold = 0.02
# (2 percentage points), matching the old ~2/120 absolute gate. prev_max
# defaults to the current max when the caller omits it (raw-delta back-compat).
: "${prev_max:=$max}"
below=$(awk -v s="$score" -v m="$max" -v ps="$prev_score" -v pm="$prev_max" \
  'BEGIN { if (m <= 0 || pm <= 0) { print "err"; exit } d = (s / m) - (ps / pm); print (d < 0.02) ? 1 : 0 }')
if [[ "$below" == "err" ]]; then
  exit 11
fi
if [[ "$below" -eq 1 ]]; then
  echo "delta_below_threshold"
  exit 0
fi

# Rule 5: all items tradeoff (regex match on body).
tradeoff_count=$(jq -r --arg re "$TRADEOFF_RE" \
  '[.items[] | select(.body | test($re; "i"))] | length' "$judge")
if [[ "$tradeoff_count" -eq "$item_count" ]]; then
  echo "tradeoff_floor"
  exit 0
fi

# Otherwise continue.
exit 0
