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
  jq --arg sr "$stop_reason" \
     --arg finished "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
     '.stop_reason = $sr | .finished_at = $finished' \
     "$path" > "$tmp" && mv "$tmp" "$path"
}
