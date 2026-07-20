#!/usr/bin/env bats

setup() {
  source "$BATS_TEST_DIRNAME/../lib/log-writer.sh"
  TMP=$(mktemp -d)
  LOG="$TMP/log.json"
}

teardown() {
  rm -rf "$TMP"
}

@test "log_init creates header with metadata" {
  log_init "$LOG" "example-skill" "claude-sonnet-4-5" "ghcr.io/x/y:0.1"
  [ -f "$LOG" ]
  run jq -r '.version' "$LOG"
  [ "$output" = "1" ]
  run jq -r '.skill' "$LOG"
  [ "$output" = "example-skill" ]
  run jq -r '.model' "$LOG"
  [ "$output" = "claude-sonnet-4-5" ]
  run jq -r '.started_at' "$LOG"
  [[ "$output" =~ T ]]
}

@test "log_append_pass adds a pass record" {
  log_init "$LOG" "s" "m" "i"
  local pass_record='{"n":1,"score":103,"max":120,"grade":"B","delta":null,"items":[]}'
  log_append_pass "$LOG" "$pass_record"
  run jq -r '.passes | length' "$LOG"
  [ "$output" = "1" ]
  run jq -r '.passes[0].score' "$LOG"
  [ "$output" = "103" ]
}

@test "log_finalize sets stop_reason and finished_at" {
  log_init "$LOG" "s" "m" "i"
  log_finalize "$LOG" "tradeoff_floor"
  run jq -r '.stop_reason' "$LOG"
  [ "$output" = "tradeoff_floor" ]
  run jq -r '.finished_at' "$LOG"
  [[ "$output" =~ T ]]
}

@test "log_finalize derives best/final/input summary on the score fraction" {
  log_init "$LOG" "s" "m" "i"
  log_append_pass "$LOG" '{"n":1,"score":100,"max":120,"grade":"B","delta":0,"items":[]}'
  log_append_pass "$LOG" '{"n":2,"score":110,"max":120,"grade":"A","delta":10,"items":[]}'
  log_append_pass "$LOG" '{"n":3,"score":110,"max":150,"grade":"B","delta":0,"items":[],"stopped_before_hitl":true}'
  log_finalize "$LOG" "delta_below_threshold"
  run jq -r '.summary.input.pass' "$LOG"
  [ "$output" = "1" ]
  run jq -r '.summary.best.pass' "$LOG"
  [ "$output" = "2" ]
  run jq -r '.summary.final.pass' "$LOG"
  [ "$output" = "3" ]
  # input 100/120=0.833, final 110/150=0.733 -> regressed.
  run jq -r '.summary.regressed_below_input' "$LOG"
  [ "$output" = "true" ]
}

@test "log_finalize summary is null when no passes recorded" {
  log_init "$LOG" "s" "m" "i"
  log_finalize "$LOG" "pi_crash"
  run jq -r '.summary' "$LOG"
  [ "$output" = "null" ]
}
