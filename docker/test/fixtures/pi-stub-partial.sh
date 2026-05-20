#!/usr/bin/env bash
set -euo pipefail
mode="${PI_STUB_MODE:?}"; pass="${PI_STUB_PASS:?}"; fixtures="${PI_STUB_FIXTURES:?}"
shadow="${PI_STUB_SHADOW:?}"

if [[ "$mode" == "judge" ]]; then
  cat "$fixtures/judge-pass-${pass}.json"
else
  cd "$shadow"
  printf '\nitem 1\n' >> SKILL.md
  git -c user.email=s@x -c user.name=s add SKILL.md
  git -c user.email=s@x -c user.name=s commit -q -m "stub: item 1"
  # Crash before applying item 2.
  exit 1
fi
