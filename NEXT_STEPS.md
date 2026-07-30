# Next Steps

Tracking what's left after v0.1.2 manual release (2026-05-20).

## CI / release pipeline

- [ ] **Add `NPM_TOKEN` repo secret.** Generate at https://www.npmjs.com/settings/barryroodt/tokens → "Granular Access Token" → scope: publish to `@jumptag/*` → set `gh secret set NPM_TOKEN`. Required before `release.yml` can publish on tag push.
- [ ] **Add `ANTHROPIC_API_KEY` repo secret** (or pick a cheaper provider). Required for `release.yml`'s e2e job. Use a Console API key, NOT an OAuth token (OAuth has the extra-usage gate).
- [ ] **Test release.yml on `v0.1.3` tag**, not v0.1.2 — 0.1.2 is already published and would 403 on retry. When ready: bump to 0.1.3, `git tag v0.1.3 && git push --tags`, watch with `gh run watch`.
- [ ] **Decide on multi-arch image strategy.** Currently `ghcr.io/barryroodt/refine-skill:0.1.2` is linux/arm64 only (manual buildx broke on cross-arch GPG). Release.yml is wired for `docker/build-push-action` multi-arch on GHA runners (amd64-native, no QEMU GPG bug) — should work once tag-triggered.

## Evals (Braintrust)

- [ ] **Install + first run.** `cd evals && npm install`, then `REFINE_EVAL_DRYRUN=1 npm run eval:dryrun` to smoke-test wiring. Push to Braintrust with `BRAINTRUST_API_KEY` set.
- [ ] **Free-model validation pass.** Run against Gemini/Groq free tier (`REFINE_EVAL_MODEL=gemini-2.5-flash` or `groq/llama-3.3-70b-versatile`) before paying for sonnet runs.
- [ ] **Grow fixture set.** Currently 2 fixtures — add ~8 more starter skills spanning grades F→B so scorers see distribution.
- [ ] **CI gate (later).** Wire `npm --prefix evals run eval` into `release.yml` behind a separate `EVAL=1` env, mirroring the existing `E2E_LLM=1` pattern. Don't block release on it until scorer thresholds are calibrated.

## Code follow-ups (queued for v0.2.0)

- [ ] **`--provider` CLI flag.** Closes the auto-routing gap for Cerebras, OpenRouter, Azure, Bedrock, AI Gateway, ZAI, MiniMax (all enumerated in MODELS.md as "not yet auto-routed").
- [ ] **Retry-on-429.** Detect rate-limit in pi stderr, sleep `Retry-After` seconds, retry once. Currently any 429 → exit 12.
- [ ] **Token telemetry.** `log.total_tokens` stays `{0,0}` — needs pi `--mode rpc` parsing or session-jsonl scraping.
- [ ] **Stale-lock takeover.** `.refine/.lock.d` left behind by a crashed-without-trap parent blocks next run. Write a PID into the dir; on collision, check if PID still alive → if not, take over.
- [ ] **`--summary` final stdout line.** One terse human-readable line at end (`[refine] converged after 3 passes: 26→90 (F→C)`). Distinct from the per-phase stderr progress.

## Friction follow-ups (2026-07-17 refine session)

Shipped this pass:
- Model preflight against the image's bundled pi catalog → dedicated **exit 5** with nearest-slug suggestions (was a generic exit-10 crash). `docker/bin/refine.sh`.
- `--pi-timeout` auto-scales to 1800s for opus/fable-class models (600s otherwise), still overridable. `src/cli.js` / `src/providers.js`.
- Stop rule 4 compares normalized `score/max` fractions, not raw points, so a risen rubric `max` can no longer hide a regression. `docker/lib/decide-stop.sh`.
- `log.json` carries a `summary` block (`input`/`best`/`final` fractions + `regressed_below_input`) so a caller can detect converge-below-input and revert. `docker/lib/log-writer.sh`.
- README documents the image↔catalog coupling and the `pipefail`/`PIPESTATUS` requirement when filtering streamed output.

Upstream (skill-forge judge/rubric, `WrathZA/skillforge`, baked via `SKILLFORGE_REF`) — not fixable in this repo:
- Judge scores prose, not executability: grade A/B skills shipped tool-call and `git`/`gh` semantic defects across every model. Needs a tool-signature / command-semantics oracle or a dry-run check. Mitigated here only by the skill-doc banner + Agent Rule 9.
- Rubric re-injects literal example values over intentional `<placeholder>` tokens (model-dependent; strongest models preserve them).
- Rubric rewards concision over completeness — collapses load-bearing checklists/enumerations.

Deferred here (deliberate):
- Auto-revert to `summary.best` on regression is intentionally NOT done. The judge is noisy/prose-only, so silently discarding a pass's real improvements is worse than surfacing `summary` and letting the caller (skill Agent Rule 9) revert deliberately.

## Documentation

- [ ] **GitHub release notes** for v0.1.2 — pull from `CHANGELOG.md`: `gh release create v0.1.2 --notes-file <(awk '/^## 0\\.1\\.2/,/^## 0\\.1\\.1/' CHANGELOG.md)`. Does NOT trigger release.yml when made via `gh release create` without tag push.
- [ ] **Add a "Real-world example" section to README** — show the actual e2e/fixtures/small-skill → refined diff (F→C, +64 score, 11 commits) as a screenshot or transcript. Concrete proof beats abstract claims.

## Security debt

- [ ] **Rotate `ANTHROPIC_OAUTH_TOKEN`** in `~/Projects/jumptag/refine-skill/.envrc`. Exposed in conversation context 3× during 2026-05-20 session. Revoke at https://claude.ai/settings/account → API tokens, generate fresh, re-add to `.envrc` (which is now `.gitignore`d).

## Already shipped (do not re-do)

- v0.1.2 to npm: `@jumptag/refine-skill@0.1.2` (public, MIT)
- v0.1.2 to GHCR: `ghcr.io/barryroodt/refine-skill:0.1.2` + `:latest` (public, arm64)
- Repo metadata: public, 10 topics, description, homepage → npm
- LICENSE + NOTICE files
- README badges (npm version, ghcr, license)
- MODELS.md
- 40 node + 26 bash tests, all green
- End-to-end refined run verified: F → C, +64 score, 11 commits applied
