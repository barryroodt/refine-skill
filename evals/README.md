# refine-skill evals

Braintrust eval harness for `@jumptag/refine-skill`. Each row runs the full CLI
against a fixture skill in `e2e/fixtures/`, parses `.refine/log.json`, and
emits five pure-JS scorers.

## Scorers

| Name | What it measures | 0–1 mapping |
|---|---|---|
| `score_lift` | Quality gain (last − first pass) as fraction of remaining headroom | `(last − first) / (max − first)`, clamped |
| `converged` | Stopped naturally (not at iteration cap) | 1 if `stop_reason ∉ {max_iterations, null}` |
| `apply_rate` | Items applied vs. proposed across all passes | `applied / proposed`; 1 if no items proposed |
| `efficiency` | Lift amortised per pass — flags slow-burn runs | `score_lift / passes.length` |
| `ran_cleanly` | Exit code 0/1 and log present | 0 on crash / missing log |

## Run

```bash
cd evals
npm install

# 1. Smoke-test wiring with no Braintrust account:
REFINE_EVAL_DRYRUN=1 \
ANTHROPIC_API_KEY=sk-... \
npm run eval:dryrun

# 2. Push to Braintrust:
export BRAINTRUST_API_KEY=...
export ANTHROPIC_API_KEY=...   # match REFINE_EVAL_MODEL provider
npm run eval
```

## Knobs

| Env | Default | Effect |
|---|---|---|
| `REFINE_EVAL_MODEL` | `claude-haiku-4-5` | Any pi-supported model id |
| `REFINE_EVAL_ITERATIONS` | `3` | Max passes per run |
| `REFINE_EVAL_IMAGE` | `refine-skill:dev` | Docker image override |
| `REFINE_EVAL_FIXTURES` | (all) | Comma-separated subset (e.g. `small-skill`) |
| `REFINE_EVAL_PROJECT` | `refine-skill` | Braintrust project name |
| `REFINE_EVAL_DRYRUN` | off | `1` → print JSON, skip Braintrust |

## Free-model swap

`REFINE_EVAL_MODEL` flows straight through to `bin/refine-skill --model`,
so any model `src/providers.js` routes will work. For Gemini free tier:

```bash
REFINE_EVAL_MODEL=gemini-2.5-flash GEMINI_API_KEY=... npm run eval
```

For Groq:

```bash
REFINE_EVAL_MODEL=groq/llama-3.3-70b-versatile GROQ_API_KEY=... npm run eval
```

## Cost note

Each row = full Docker run + LLM calls. Expect 1–3 minutes and a handful
of cents per fixture per model. Keep the fixture set tight while iterating
on scorers.

## Adding fixtures

Drop a new dir under `e2e/fixtures/<name>/` containing a `SKILL.md`. It's
picked up automatically next run.
