#!/usr/bin/env bash
# log-writer.sh — manage .refine/log.json assembly with jq.

log_init() {
  local path="$1"
  local skill="$2"
  local model="$3"
  local image="$4"
  mkdir -p "$(dirname "$path")"
  jq -n \
    --arg skill "$skill" \
    --arg model "$model" \
    --arg image "$image" \
    --arg started "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{
      version: 1,
      skill: $skill,
      started_at: $started,
      finished_at: null,
      model: $model,
      image: $image,
      stop_reason: null,
      total_tokens: { input: 0, output: 0 },
      passes: []
    }' > "$path"
}

log_append_pass() {
  local path="$1"
  local pass_json="$2"
  local tmp
  tmp=$(mktemp)
  jq --argjson p "$pass_json" '.passes += [$p]' "$path" > "$tmp" && mv "$tmp" "$path"
}

log_finalize() {
  local path="$1"
  local stop_reason="$2"
  local tmp
  tmp=$(mktemp)
  # Also derive a normalized best/final/input summary so the caller can tell
  # whether the "converged" state actually beat the input. The rubric `max`
  # can move between passes, so every comparison is on the score fraction, not
  # raw points. `input` = pass 1 (judged the original skill), `final` = last
  # judged pass (the committed state), `best` = highest-scoring pass.
  jq --arg sr "$stop_reason" \
     --arg finished "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
     '.stop_reason = $sr
      | .finished_at = $finished
      | ( .passes | map(. + { pct: (if (.max // 0) > 0 then (.score / .max) else 0 end) }) ) as $p
      | .summary = (
          if ($p | length) == 0 then null
          else
            ($p[0]) as $input
            | ($p | max_by(.pct)) as $best
            | ($p[-1]) as $final
            | {
                input: { pass: $input.n, score: $input.score, max: $input.max, pct: $input.pct },
                best:  { pass: $best.n,  score: $best.score,  max: $best.max,  pct: $best.pct },
                final: { pass: $final.n, score: $final.score, max: $final.max, pct: $final.pct },
                regressed_below_input: ($final.pct < $input.pct)
              }
          end )' \
     "$path" > "$tmp" && mv "$tmp" "$path"
}
