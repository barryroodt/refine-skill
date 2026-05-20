#!/usr/bin/env bats

setup() {
  EXTRACT="$BATS_TEST_DIRNAME/../lib/extract-json.sh"
}

@test "extracts a single fenced json block" {
  out=$(printf 'header\n```json\n{"a":1}\n```\nfooter\n' | bash "$EXTRACT")
  [ "$out" = '{"a":1}' ]
}

@test "keeps only the LAST json block when multiple appear" {
  out=$(printf '```json\n{"a":1}\n```\n--\n```json\n{"b":2}\n```\n' | bash "$EXTRACT")
  [ "$out" = '{"b":2}' ]
}

@test "exits 1 when no fenced json block present" {
  run bash -c 'printf "no block here\n" | bash "'"$EXTRACT"'"'
  [ "$status" -eq 1 ]
}

@test "exits 1 when block contents are not valid JSON" {
  run bash -c 'printf "\`\`\`json\nnope: not json\n\`\`\`\n" | bash "'"$EXTRACT"'"'
  [ "$status" -eq 1 ]
}

@test "preserves multi-line json block" {
  out=$(printf '```json\n{\n  "score": 100,\n  "items": []\n}\n```\n' | bash "$EXTRACT")
  echo "$out" | jq -e '.score == 100 and .items == []' >/dev/null
}
