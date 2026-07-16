# Supported Models

`@jumptag/refine-skill` delegates model routing to [pi.dev](https://github.com/earendil-works/pi), which talks to 15+ providers. This page documents the model IDs you can pass to `--model`, the env-var the harness expects, and where to get a key.

Pricing changes constantly — figures are last-known order-of-magnitude only. Check the provider's pricing page before relying on the cost column.

---

## Quick reference

| Model ID | Provider | Env var | Cost / 1M in | Cost / 1M out | Notes |
|---|---|---|---|---|---|
| `claude-haiku-4-5` | Anthropic | `ANTHROPIC_API_KEY` or `ANTHROPIC_OAUTH_TOKEN` | $1 | $5 | 200K ctx. **Recommended default — best price/quality for the refine loop.** |
| `claude-sonnet-4-5` | Anthropic | `ANTHROPIC_API_KEY` or `ANTHROPIC_OAUTH_TOKEN` | $3 | $15 | 1M ctx. Harness default; solid all-rounder. |
| `claude-sonnet-4-6` | Anthropic | `ANTHROPIC_API_KEY` or `ANTHROPIC_OAUTH_TOKEN` | $3 | $15 | 1M ctx. Sonnet 4.5's point-release successor. |
| `claude-sonnet-5` | Anthropic | `ANTHROPIC_API_KEY` or `ANTHROPIC_OAUTH_TOKEN` | $2 | $10 | 1M ctx. **Newest flagship — near-Opus quality at Sonnet cost.** Intro price $2/$10 through 2026-08-31, then $3/$15. |
| `claude-opus-4-8` | Anthropic | `ANTHROPIC_API_KEY` or `ANTHROPIC_OAUTH_TOKEN` | $5 | $25 | 1M ctx. **Strongest — latest Opus.** Overkill for small skills. |
| `claude-fable-5` | Anthropic | `ANTHROPIC_API_KEY` or `ANTHROPIC_OAUTH_TOKEN` | $10 | $50 | 1M ctx, 128K output. Most capable widely-released model; always-on adaptive thinking. Priciest — reserve for the hardest skills. |
| `gpt-5` | OpenAI | `OPENAI_API_KEY` | $5 | $15 | Comparable to Sonnet. |
| `gpt-4o-mini` | OpenAI | `OPENAI_API_KEY` | $0.15 | $0.60 | Cheap; quality lower than Haiku for prompt-eval tasks. |
| `o3-mini` | OpenAI | `OPENAI_API_KEY` | $1.10 | $4.40 | Reasoning model; slower but stronger on rubric scoring. |
| `gemini-2.5-flash` | Google | `GEMINI_API_KEY` | $0.30 | $2.50 | **Free tier: 5 req/min, 12K tokens/min — too low for hitl. Paid tier has 1000+ RPM.** |
| `gemini-2.5-pro` | Google | `GEMINI_API_KEY` | $1.25 | $10 | Better quality than Flash; same free-tier headache. |
| `grok-4` | xAI | `XAI_API_KEY` | $5 | $15 | Comparable to Sonnet. |
| `mistral-large-2` | Mistral | `MISTRAL_API_KEY` | $2 | $6 | Europe-hosted alternative. |
| `groq/llama-3.3-70b-versatile` | Groq | `GROQ_API_KEY` | free / $0.59 | free / $0.79 | **Free tier: 12K TPM — too low for the judge prompt (~33K tokens).** Use paid Dev tier. |
| `groq/llama-3.1-8b-instant` | Groq | `GROQ_API_KEY` | free / $0.05 | free / $0.08 | Higher TPM headroom; quality marginal for rubric scoring. |
| `ollama/<model>` | Ollama (local) | — | free | free | Requires the container to reach your host's ollama (network setup). |
| `local/<model>` | local proxy | — | free | free | Same caveats as ollama. |

> The Anthropic rows above are curated highlights. The bundled pi agent (0.80.8) also exposes `claude-opus-4-1`/`4-5`/`4-6`/`4-7` and date-pinned aliases (e.g. `claude-sonnet-4-5-20250929`); run `pi --list-models` inside the image or see [models.dev](https://models.dev) for the full catalog.

---

## Picking a model

The refine loop makes two calls per pass:

1. **Judge** (~30K-token prompt, ~3K-token response) — needs ≥40K context window.
2. **Hitl** (~5K-token prompt + iterative tool-call loop, often 5–15 inner calls per item) — bursts request count fast.

Constraints, in order of how often they break things:

| Constraint | Free tiers that fail | Workaround |
|---|---|---|
| Requests per minute (RPM) | Gemini Flash (5), most free tiers | Use paid tier or Anthropic |
| Tokens per minute (TPM) | Groq llama-3.3-70b (12K) | Switch to llama-3.1-8b (30K) or paid Dev tier |
| Context window | Models < 32K context | Pick anything modern (Haiku, Flash, llama-3.x are all fine) |
| Tool-call support | Most non-flagship models | Stick to flagship Claude/GPT/Gemini/Llama |

**The pragmatic pick: `claude-haiku-4-5` with a Console API key.** ~$0.01–0.05 per refine run on a typical skill. No rate-limit surprises.

---

## Where to get keys

| Provider | Console URL | Key prefix | Notes |
|---|---|---|---|
| Anthropic (API) | https://console.anthropic.com → API Keys | `sk-ant-api03-...` | Pay-per-token; works for any third-party app. |
| Anthropic (OAuth) | `claude` CLI login or Claude.ai subscription | `sk-ant-oat01-...` | Subscription-backed. Third-party apps need "extra usage" credit added at https://claude.ai/settings/usage. |
| OpenAI | https://platform.openai.com/api-keys | `sk-proj-...` | Pay-per-token. |
| Google AI Studio | https://aistudio.google.com/apikey | `AIza...` | Free tier exists but limited (see TPM/RPM notes above). |
| xAI | https://console.x.ai | `xai-...` | Pay-per-token. |
| Mistral | https://console.mistral.ai/api-keys | starts with `key-` or similar | Pay-per-token. |
| Groq | https://console.groq.com/keys | `gsk_...` | Generous free tier (RPM-wise); TPM caps bite the judge prompt. |
| OpenRouter | https://openrouter.ai/keys | `sk-or-v1-...` | Routes to many providers via one key; pay-per-token. |
| Cerebras | https://cloud.cerebras.ai → API Keys | `csk-...` | Fast inference; small model selection. |
| Ollama | local install | — | Run `ollama serve` on host; container must reach it. |

---

## Provider-prefix mapping (how the harness routes)

The refine harness picks `--provider` for pi based on the leading characters of `--model`. If you pass a model that doesn't match any prefix, the harness falls back to `--provider anthropic` (and pi will error out if that mismatches your key).

| `--model` prefix | Routed to pi `--provider` | Required env var |
|---|---|---|
| `claude-*` | `anthropic` | `ANTHROPIC_API_KEY` or `ANTHROPIC_OAUTH_TOKEN` |
| `gpt-*`, `o1*`, `o3*` | `openai` | `OPENAI_API_KEY` |
| `gemini-*` | `google` | `GEMINI_API_KEY` |
| `grok-*` | `xai` | `XAI_API_KEY` |
| `mistral-*` | `mistral` | `MISTRAL_API_KEY` |
| `groq/<model>` | `groq` (prefix stripped) | `GROQ_API_KEY` |
| `ollama/<model>` | `ollama` (prefix stripped) | — |
| `local/<model>` | `local` (prefix stripped) | — |
| anything else | falls back to `anthropic` | — |

**Not yet auto-routed** (would land on the Anthropic fallback and fail): Cerebras, OpenRouter, Azure OpenAI, Bedrock, AI Gateway, ZAI, MiniMax. If you need one of these, open an issue with the model id you want to use and we'll add the prefix.

---

## Verifying a model works (before a full refine run)

Cheapest sanity check is a dry-run on the harness side:

```bash
export ANTHROPIC_API_KEY=sk-ant-api03-...
npx @jumptag/refine-skill ./skill --dry-run --model claude-haiku-4-5
```

`--dry-run` prints the constructed `docker run` command and exits without spending any tokens. Confirms key was detected + forwarded.

For a real one-call probe (~$0.001 on Haiku), run a single-iteration refine on the small fixture:

```bash
cp -r e2e/fixtures/small-skill /tmp/probe
npx @jumptag/refine-skill /tmp/probe --iterations 1 --model claude-haiku-4-5
jq '{stop_reason, score: .passes[0].score, items: .passes[0].items|length}' /tmp/probe/.refine/log.json
```
