#!/usr/bin/env bash
# shadow.sh — manage the ephemeral shadow worktree.
# Source me, then call: shadow_init <work> <shadow>; shadow_sync_back <shadow> <work>.

shadow_init() {
  local work="$1"
  local shadow="$2"
  mkdir -p "$shadow"
  rsync -a "$work/" "$shadow/"
  (
    cd "$shadow"
    git init -q
    git -c user.email=refine@jumptag -c user.name=refine-skill add .
    git -c user.email=refine@jumptag -c user.name=refine-skill commit -q -m "refine-baseline"
    git tag refine-baseline
  )
}

shadow_sync_back() {
  local shadow="$1"
  local work="$2"
  rsync -a --delete \
    --exclude='.git' \
    --exclude='.refine' \
    --exclude='.refine-internal' \
    "$shadow/" "$work/"
}

shadow_commit() {
  local shadow="$1"
  local msg="$2"
  (
    cd "$shadow"
    git -c user.email=refine@jumptag -c user.name=refine-skill add -A
    git -c user.email=refine@jumptag -c user.name=refine-skill commit -q -m "$msg"
  )
}

shadow_diff_since() {
  local shadow="$1"
  local from_ref="$2"
  (cd "$shadow" && git log --format='%H' "$from_ref"..HEAD)
}

shadow_show_commit() {
  local shadow="$1"
  local sha="$2"
  (cd "$shadow" && git show --format=fuller --unified=3 "$sha")
}
