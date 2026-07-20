# Changelog

## [0.1.6](https://github.com/barryroodt/refine-skill/compare/v0.1.5...v0.1.6) (2026-07-20)


### Features

* model preflight, tier-scaled pi-timeout, normalized stop + regression summary ([#11](https://github.com/barryroodt/refine-skill/issues/11)) ([43d17b0](https://github.com/barryroodt/refine-skill/commit/43d17b0586a02ed386c06d2239bacee5b2828444))

## [0.1.5](https://github.com/barryroodt/refine-skill/compare/v0.1.4...v0.1.5) (2026-07-17)

> First **published** build since 0.1.2 — bundles the latest Anthropic models + the pi 0.80.8 upgrade (0.1.3) and the git shadow-ownership fix (0.1.4). Those versions were tagged by earlier release runs but published no artifacts; the release pipeline needed these fixes first.


### Bug Fixes

* smoke test reads container output; run smoke on PRs ([#9](https://github.com/barryroodt/refine-skill/issues/9)) ([f358101](https://github.com/barryroodt/refine-skill/commit/f3581014161e67c09d2dc0d710b97e14b18847db))

## [0.1.4](https://github.com/barryroodt/refine-skill/compare/v0.1.3...v0.1.4) (2026-07-17)


### Bug Fixes

* shadow git dubious-ownership + deterministic release smoke test ([#7](https://github.com/barryroodt/refine-skill/issues/7)) ([dcaf2b4](https://github.com/barryroodt/refine-skill/commit/dcaf2b4e212e3b95885a94ba5706a74fa8aa8183))

## [0.1.3](https://github.com/barryroodt/refine-skill/compare/v0.1.2...v0.1.3) (2026-07-17)


### Features

* **models:** add the latest Anthropic models — `claude-sonnet-5`, `claude-sonnet-4-6`, `claude-opus-4-8`, `claude-fable-5` — to the available model list, and correct Opus pricing to $5/$25 ([#3](https://github.com/barryroodt/refine-skill/issues/3))
* **docker:** upgrade the pi coding agent 0.50.0 → 0.80.8 (migrate `@mariozechner/pi-coding-agent` → `@earendil-works/pi-coding-agent`) and bump the base image to `node:22`, so the 2026 Anthropic models resolve ([#3](https://github.com/barryroodt/refine-skill/issues/3))
* **ci:** adopt release-please for automated tagging + releasing; publish to npm via OIDC trusted publishing ([#5](https://github.com/barryroodt/refine-skill/issues/5))


### Bug Fixes

* **ci:** run node --test with explicit file list for Node 20 ([#2](https://github.com/barryroodt/refine-skill/issues/2)) ([2f78f55](https://github.com/barryroodt/refine-skill/commit/2f78f55b3baf5b5ac30dcd2f97c0328561ff3eae))

## 0.1.2 (2026-05-20)

First successful real-LLM run with `--model gemini-2.5-flash` exposed two
follow-up bugs:

- **Stop logic**: Pass 1 with `items=[]` (skill already scores well, no
  improvements proposed) should stop, not run another pass. Rule 1
  ("pass 1 never stops") now applies only when items are present; an
  empty item list always stops with `all_obsolete` regardless of pass.
- **Debug log preservation**: When a pi call crashes (exit ≥ 10), the
  per-pass `judge.out` / `judge.err` / `hitl.out` / `hitl.err` lived only
  inside the shadow worktree, which is destroyed at finalize. The user
  saw `stop_reason: pi_crash` with nothing to diagnose. `finalize_and_exit`
  now copies `$SHADOW/.refine-internal/` into `$work/.refine/debug/` on
  any error exit so the user can read the original pi response.

## 0.1.1 (2026-05-20)

Real-LLM integration. The 0.1.0 stub-only tests masked a stack of bugs that
made `refine.sh` invoke `pi` with no CLI args (which launches pi's interactive
TUI inside the container and writes ANSI escape codes into `judge.json`).
Caught only when a real `npx @jumptag/refine-skill` call wedged for minutes
producing no output. Fixed:

- **`refine.sh`**: invokes real pi with `-p --mode text --no-session
  --no-extensions --no-prompt-templates --no-themes --provider <p>
  --model <m> --skill <path> --tools <list> <prompt>`. Stub path retained
  via `REFINE_USE_STUB=1` (tests set it; image entrypoint does not).
- **Judge output contract**: skill-forge-judge returns markdown, not JSON.
  Harness now asks the skill to also emit a fenced ` ```json ` block; new
  `lib/extract-json.sh` pulls it out and validates with `jq -e`.
- **Hitl prompt**: instructs the skill to commit one git commit per applied
  item under the shadow worktree so per-item diffs can be captured.
- **Provider derivation**: `refine.sh` now maps model prefix → pi `--provider`
  value (anthropic / openai / google / xai / mistral / groq / ollama / local).
- **`providers.js` env-var fix**: `gemini-*` now requires `GEMINI_API_KEY`
  (pi's actual env-var name), not `GOOGLE_API_KEY`. The 0.1.0 mapping would
  have rejected valid Gemini setups and accepted invalid ones.
- **`validate.js`**: forwarded provider keys now include
  `ANTHROPIC_OAUTH_TOKEN`, `ZAI_API_KEY`, `MINIMAX_API_KEY`,
  `AI_GATEWAY_API_KEY` to match pi 0.50's full list.
- **`shadow.sh`**: `shadow_sync_back` now excludes `.refine-internal`
  (per-pass scratch dir) in addition to `.git` and `.refine`. Without
  this fix the user's skill directory would be polluted with internal
  scratch files on every run.
- **`.gitignore`**: ignores `.envrc`, `.env*`, `.refine-internal/`.

Users of 0.1.0 should treat it as broken; upgrade to 0.1.1 or later.

## 0.1.0 (2026-05-20)

Initial release.

- `npx @jumptag/refine-skill <path>` runs skill-forge judge → hitl in a Docker sandbox.
- Pi.dev harness, 15+ provider models.
- Deterministic stop rules: `all_obsolete`, `delta_below_threshold`, `tradeoff_floor`, `max_iterations`.
- In-place output + `.refine/log.json` telemetry (toggle with `--no-log`).
- Bundles `skill-forge-{judge,hitl}` from [WrathZA/skillforge](https://github.com/WrathZA/skillforge) (Apache 2.0, tag `2026.04.30`). See `NOTICE`.
