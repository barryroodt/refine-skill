# Changelog

## 0.1.3 (2026-07-16)

Add the latest Anthropic models and upgrade the bundled pi agent so they resolve.

- **Models**: `MODELS.md` now lists `claude-sonnet-5`, `claude-sonnet-4-6`,
  `claude-opus-4-8`, and `claude-fable-5` alongside the existing
  `claude-haiku-4-5` / `claude-sonnet-4-5`. Corrected the stale Opus pricing
  (Opus is $5/$25, not $15/$75) and replaced the superseded `claude-opus-4-7`
  row with `claude-opus-4-8`. `providers.js` is unchanged — `claude-*` already
  routes to `--provider anthropic`, so every new ID works with no routing edit.
- **Pi agent**: `docker/Dockerfile` bumps `PI_VERSION` 0.50.0 -> 0.80.8 and
  migrates from the deprecated `@mariozechner/pi-coding-agent` to
  `@earendil-works/pi-coding-agent` (github.com/earendil-works/pi). 0.50.0
  predates every 2026 Anthropic model, so pi rejects the new IDs without this
  bump. Confirmed 0.80.8's CLI still accepts every flag the harness sends
  (`-p --mode text --no-session --no-extensions --no-prompt-templates
  --no-themes --provider --model --skill --tools`) and still honors
  `ANTHROPIC_API_KEY` / `ANTHROPIC_OAUTH_TOKEN`.
- **Base image**: `node:20-bookworm-slim` -> `node:22-bookworm-slim`; pi 0.80.x
  requires Node >=22.19. `NOTICE` updated to the new package name.

The published image must be rebuilt and pushed at the `v0.1.3` tag (release.yml
on tag push) for these changes to reach `npx` users.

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
