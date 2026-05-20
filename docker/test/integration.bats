#!/usr/bin/env bats

setup() {
  TMP=$(mktemp -d)
  WORK="$TMP/work"
  mkdir -p "$WORK"
  printf -- "---\nname: t\n---\nbody\n" > "$WORK/SKILL.md"
  export PI_STUB_FIXTURES="$BATS_TEST_DIRNAME/fixtures"
  # Per-pass judge fixtures referenced by stub: same fixture for passes 1..3.
  cp "$PI_STUB_FIXTURES/judge-pass-1.json" "$TMP/judge-pass-1.json"
  cp "$PI_STUB_FIXTURES/judge-pass-1.json" "$TMP/judge-pass-2.json"
  cp "$PI_STUB_FIXTURES/judge-pass-1.json" "$TMP/judge-pass-3.json"
  export PI_STUB_FIXTURES="$TMP"
  export REFINE_SHADOW_DIR="$TMP/shadow"
  export REFINE_USE_STUB=1
  REFINE="$BATS_TEST_DIRNAME/../bin/refine.sh"
}

teardown() {
  rm -rf "$TMP"
}

@test "refine.sh runs passes, writes log, no .git on work" {
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-happy.sh" \
    run bash "$REFINE" "$WORK" --iterations 3 --model stub --image stub:0
  [ "$status" -eq 0 ] || [ "$status" -eq 1 ]
  [ -f "$WORK/.refine/log.json" ]
  [ ! -e "$WORK/.git" ]
  run jq -r '.passes | length' "$WORK/.refine/log.json"
  [ "$output" -ge "1" ]
}

@test "refine.sh --no-log skips log.json" {
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-happy.sh" \
    run bash "$REFINE" "$WORK" --iterations 3 --model stub --image stub:0 --no-log
  [ ! -e "$WORK/.refine/log.json" ]
}

@test "refine.sh exits 14 when lock already held" {
  mkdir -p "$WORK/.refine/.lock.d"
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-happy.sh" \
    run bash "$REFINE" "$WORK" --iterations 1 --model stub --image stub:0
  [ "$status" -eq 14 ]
}

@test "refine.sh SIGTERM mid-hitl exits 143, log records interrupted" {
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-sigint.sh" \
    bash "$REFINE" "$WORK" --iterations 3 --model stub --image stub:0 &
  pid=$!
  sleep 1
  kill -TERM "$pid" || true
  wait "$pid" || status=$?
  [ "${status:-0}" -eq 143 ]
  run jq -r '.stop_reason' "$WORK/.refine/log.json"
  [ "$output" = "interrupted" ]
}

@test "refine.sh hitl crash exits 12" {
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-partial.sh" \
    run bash "$REFINE" "$WORK" --iterations 2 --model stub --image stub:0
  [ "$status" -eq 12 ]
}
