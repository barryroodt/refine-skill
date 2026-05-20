#!/usr/bin/env bash
set -euo pipefail
mode="${PI_STUB_MODE:?}"
pass="${PI_STUB_PASS:?}"
fixtures="${PI_STUB_FIXTURES:?}"

if [[ "$mode" == "judge" ]]; then
  cat "$fixtures/judge-pass-${pass}.json"
elif [[ "$mode" == "hitl" && "$pass" == "1" ]]; then
  # Hang on first hitl so refine.sh's SIGINT trap fires.
  trap 'exit 130' SIGINT
  sleep 30
else
  shadow="${PI_STUB_SHADOW:?}"
  cd "$shadow"
  printf '\nmark\n' >> SKILL.md
  git -c user.email=s@x -c user.name=s add SKILL.md
  git -c user.email=s@x -c user.name=s commit -q -m "stub: pass $pass"
fi
