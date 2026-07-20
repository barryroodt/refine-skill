#!/usr/bin/env bats

setup() {
  DECIDE="$BATS_TEST_DIRNAME/../lib/decide-stop.sh"
  FIX="$BATS_TEST_DIRNAME/fixtures"
}

@test "pass 1 never stops when items present" {
  run bash "$DECIDE" --pass 1 --prev-score 0 --max-iter 3 --judge "$FIX/judge-pass-1.json"
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "pass 1 stops if items=[] (skill already good)" {
  run bash "$DECIDE" --pass 1 --prev-score 0 --max-iter 3 --judge "$FIX/judge-empty-items.json"
  [ "$status" -eq 0 ]
  [ "$output" = "all_obsolete" ]
}

@test "empty items -> all_obsolete" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-empty-items.json"
  [ "$status" -eq 0 ]
  [ "$output" = "all_obsolete" ]
}

@test "all items obsolete-regex -> all_obsolete" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-all-obsolete.json"
  [ "$status" -eq 0 ]
  [ "$output" = "all_obsolete" ]
}

@test "delta < 2 -> delta_below_threshold" {
  run bash "$DECIDE" --pass 2 --prev-score 110 --max-iter 3 --judge "$FIX/judge-mixed.json"
  [ "$status" -eq 0 ]
  [ "$output" = "delta_below_threshold" ]
}

@test "delta negative -> delta_below_threshold" {
  run bash "$DECIDE" --pass 2 --prev-score 110 --max-iter 3 --judge "$FIX/judge-pass-1.json"
  [ "$status" -eq 0 ]
  [ "$output" = "delta_below_threshold" ]
}

@test "all items tradeoff -> tradeoff_floor" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-all-tradeoff.json"
  [ "$status" -eq 0 ]
  [ "$output" = "tradeoff_floor" ]
}

@test "mixed items, delta >= 2 -> continue" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-mixed.json"
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "normalized: raw gain but risen max -> delta_below_threshold" {
  # 100/120 = 0.833 -> 110/150 = 0.733 is a regression despite raw +10.
  run bash "$DECIDE" --pass 2 --prev-score 100 --prev-max 120 --max-iter 3 --judge "$FIX/judge-max-rose.json"
  [ "$status" -eq 0 ]
  [ "$output" = "delta_below_threshold" ]
}

@test "normalized: real fractional gain -> continue" {
  # 90/120 = 0.750 -> 105/120 = 0.875 clears the 0.02 threshold, so continue.
  run bash "$DECIDE" --pass 2 --prev-score 90 --prev-max 120 --max-iter 3 --judge "$FIX/judge-mixed.json"
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "pass > max-iter -> max_iterations" {
  run bash "$DECIDE" --pass 4 --prev-score 100 --max-iter 3 --judge "$FIX/judge-mixed.json"
  [ "$status" -eq 0 ]
  [ "$output" = "max_iterations" ]
}

@test "malformed JSON -> exit 11" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-malformed.json"
  [ "$status" -eq 11 ]
}
