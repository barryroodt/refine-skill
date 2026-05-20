#!/usr/bin/env bash
# extract-json.sh — pull the LAST ```json ... ``` fenced block out of stdin
# and emit it (raw JSON) on stdout. Exits non-zero if no block found or
# the extracted content is not valid JSON.

set -euo pipefail

awk '
  BEGIN { in_block = 0; buf = ""; last = "" }
  /^```json[[:space:]]*$/ { in_block = 1; buf = ""; next }
  in_block && /^```[[:space:]]*$/ { in_block = 0; last = buf; next }
  in_block { buf = buf $0 "\n"; next }
  END { if (last != "") printf "%s", last }
' | {
  out=$(cat)
  if [[ -z "$out" ]]; then
    printf '%s\n' 'extract-json: no fenced ```json block found' >&2
    exit 1
  fi
  echo "$out" | jq -e . >/dev/null 2>&1 || {
    echo "extract-json: fenced block contents are not valid JSON" >&2
    echo "---block---" >&2
    echo "$out" >&2
    exit 1
  }
  echo "$out"
}
