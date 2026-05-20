#!/usr/bin/env bats

setup() {
  source "$BATS_TEST_DIRNAME/../lib/shadow.sh"
  TMPROOT=$(mktemp -d)
  WORK="$TMPROOT/work"
  SHADOW="$TMPROOT/shadow"
  mkdir -p "$WORK"
  printf -- "---\nname: t\n---\nbody\n" > "$WORK/SKILL.md"
  mkdir -p "$WORK/references"
  printf "ref contents\n" > "$WORK/references/r.md"
}

teardown() {
  rm -rf "$TMPROOT"
}

@test "shadow_init copies work -> shadow and inits git" {
  shadow_init "$WORK" "$SHADOW"
  [ -f "$SHADOW/SKILL.md" ]
  [ -f "$SHADOW/references/r.md" ]
  [ -d "$SHADOW/.git" ]
  cd "$SHADOW" && [ -n "$(git log --oneline)" ]
}

@test "shadow_sync_back copies shadow -> work, no .git" {
  shadow_init "$WORK" "$SHADOW"
  printf "new content\n" > "$SHADOW/SKILL.md"
  mkdir -p "$SHADOW/references"
  printf "new ref\n" > "$SHADOW/references/new.md"
  shadow_sync_back "$SHADOW" "$WORK"
  [ "$(cat "$WORK/SKILL.md")" = "new content" ]
  [ -f "$WORK/references/new.md" ]
  [ ! -e "$WORK/.git" ]
}

@test "shadow_sync_back deletes removed files" {
  shadow_init "$WORK" "$SHADOW"
  rm "$SHADOW/references/r.md"
  shadow_sync_back "$SHADOW" "$WORK"
  [ ! -e "$WORK/references/r.md" ]
}

@test "shadow_commit_baseline tags HEAD as refine-baseline" {
  shadow_init "$WORK" "$SHADOW"
  cd "$SHADOW"
  run git tag --list
  [[ "$output" == *refine-baseline* ]]
}
