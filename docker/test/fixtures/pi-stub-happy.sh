#!/usr/bin/env bash
# pi-stub-happy.sh — stand-in for `pi --print [--json]`.
# Behavior: emit canned JSON for judge calls; touch shadow files + commit for hitl.
# Args: $PI_STUB_MODE = judge|hitl ; $PI_STUB_PASS = current pass number.

set -euo pipefail
mode="${PI_STUB_MODE:?must set PI_STUB_MODE}"
pass="${PI_STUB_PASS:?must set PI_STUB_PASS}"
shadow="${PI_STUB_SHADOW:?must set PI_STUB_SHADOW}"
fixtures="${PI_STUB_FIXTURES:?must set PI_STUB_FIXTURES}"

case "$mode" in
  judge)
    cat "$fixtures/judge-pass-${pass}.json"
    ;;
  hitl)
    # Simulate applying improvements: append a marker line to SKILL.md, commit.
    cd "$shadow"
    printf '\n<!-- pass %s applied -->\n' "$pass" >> SKILL.md
    git -c user.email=stub@x -c user.name=stub add SKILL.md
    git -c user.email=stub@x -c user.name=stub commit -q -m "stub: pass $pass item 1"
    ;;
  *)
    echo "unknown PI_STUB_MODE: $mode" >&2; exit 1 ;;
esac
