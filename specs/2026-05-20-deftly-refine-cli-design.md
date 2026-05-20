# `@jumptag/refine-skill` — CLI design

> **Naming note (2026-05-20):** This was originally drafted as
> `deftly refine` (a `deftly` CLI with a `refine` subcommand). After
> brainstorming, we chose npm scoped-pkg distribution — `@jumptag/`
> namespace (`@deftly` and other preferred scopes were taken).
> One-repo-per-pkg shape: this design lives in repo
> `barryroodt/refine-skill`, ships pkg `@jumptag/refine-skill`, image
> `ghcr.io/barryroodt/refine-skill`. The pkg binary is `refine-skill`
> (no subcommand) — invocation is `npx @jumptag/refine-skill <path>`.

**Status:** approved (brainstorming)
**Date:** 2026-05-20
**Source session:** [refine-skill-workflow.md](./refine-skill-workflow.md)

## Goal

One-command, zero-install (beyond Docker + Node) refinement of any
Agent Skill. Wraps the proven judge → hitl → judge loop captured in
the session summary, runs in a sandboxed container, supports any
LLM provider via pi.dev's harness.

```bash
npx @jumptag/refine-skill ~/.claude/skills/my-skill
# → refined files in place + .refine/log.json telemetry
```

## Non-goals

- Refining anything other than Agent Skill directories.
- Hosting / running the judge or hitl skills outside this image
  (they live upstream; we bake pinned versions at image build).
- Replacing skill-forge-judge's scoring rubric or skill-forge-hitl's
  per-item review UX.
- Multi-skill batch refinement (one path per invocation).
- Web UI, daemon mode, or persistent service.

## Locked constraints

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Agent harness | pi.dev (`@mariozechner/pi-coding-agent`) | Provider-agnostic (15+ LLMs), first-class skills support, JSON output mode for automation, four-tool model (read/write/edit/bash) covers everything skill-forge needs. |
| Output mode | Always in-place | User explicitly chose. Simplest contract: refined files appear where original files were. Telemetry sidecar in `.refine/log.json`. |
| Distribution | npx wrapper **and** raw `docker run` documented | npm provides version pinning + zero-install UX; raw docker is the escape hatch. |
| Stop logic | Mechanical + deterministic phrase-match | Reproducible across runs. Convergence rules live in code, not in a prompt. |
| Telemetry | Full record (per-pass + per-item diffs embedded) | Source of truth for audit/replay. `--no-log` disables. |
| Iterations | Default 3, configurable via `--iterations` | Matches source-session cadence. Hard cap stays user-controlled. |

## Architecture

Three layers, one boundary.

```
┌─────────────────────────────────────────────────┐
│ HOST                                            │
│  npx @jumptag/refine-skill <path> [options]     │
│   └─ bin/refine-skill (Node, ~80 LOC)           │
│       ├─ validate path + SKILL.md               │
│       ├─ scan env for provider API keys         │
│       └─ docker run --rm                        │
│            -v <abs-path>:/work                  │
│            -e <provider-key-vars>               │
│            ghcr.io/barryroodt/refine-skill:vX      │
│            /work --iterations N --model M       │
└──────────────────────┬──────────────────────────┘
                       │ bind-mount /work
┌──────────────────────▼──────────────────────────┐
│ CONTAINER (debian-slim + node + git + pi)       │
│  /opt/refine-skill/bin/refine.sh   ← outer loop       │
│   ├─ rsync /work → /var/refine/shadow           │
│   ├─ git init shadow worktree                   │
│   ├─ pass loop (1..N):                          │
│   │   ├─ pi --print --json → judge skill        │
│   │   ├─ jq: parse score + items                │
│   │   ├─ decide_stop() — deterministic          │
│   │   ├─ pi --print → hitl skill                │
│   │   └─ append to in-memory log                │
│   ├─ rsync shadow → /work (--exclude=.git)      │
│   └─ write /work/.refine/log.json               │
│                                                 │
│  /opt/refine-skill/skills/skill-forge-judge/          │
│  /opt/refine-skill/skills/skill-forge-hitl/           │
│  ← copied at docker build, version-pinned       │
└─────────────────────────────────────────────────┘
```

**Single boundary** = bind mount `/work`. Host wrapper does no LLM
work. Container does no docker work. Each side testable
independently.

### Why pi inside container, not on host

- Skills, provider config, pi version all pinned at image build.
- User upgrade path: bump `npx @jumptag/refine-skill@x.y.z`. Image
  tag follows package version. No host-side pi-install drift to debug.
- Hermetic: no runtime skill download, no PATH dependencies.

### Why shadow worktree, not `git init` inside `/work`

The agent loop needs git (skill-forge-hitl commits per item). The
user's host filesystem must not gain a `.git` directory in their
skill path (would create nested repos for skills under VCS, or
pollute non-VCS skill dirs). Shadow worktree at
`/var/refine/shadow/` keeps `.git` inside the container. Rsync back
excludes `.git`.

## Components

### `bin/refine-skill` — Node wrapper (host)

~80 LOC. Single file. Node stdlib only.

```
refine-skill <path> [options]
  --iterations N      max passes (default 3)
  --model M           pi model id (default claude-sonnet-4-5)
  --image TAG         image override (default ghcr.io/barryroodt/refine-skill:<pkg-version>)
  --pull POLICY       always | never | missing (default missing)
  --no-log            skip writing .refine/log.json
  --dry-run           print docker invocation, don't run
  --verbose           stream pi output uncut
  --pi-timeout SECS   per-pi-call timeout (default 600)
```

First positional argument is `<path>`. No subcommand layer — pkg
name itself signals the verb (`@jumptag/refine-skill`).

Responsibilities:
- Validate `<path>` exists and contains `SKILL.md`.
- Resolve absolute path (Docker bind mount requirement).
- Scan env for known provider key vars
  (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GOOGLE_API_KEY`, etc.).
  Forward via `-e VAR` flags (pass by reference, never read values).
- Match `--model` prefix to required provider key using this table;
  fail if required key absent:

  | Model prefix | Required env var |
  |---|---|
  | `claude-*` | `ANTHROPIC_API_KEY` |
  | `gpt-*` / `o1*` / `o3*` | `OPENAI_API_KEY` |
  | `gemini-*` | `GOOGLE_API_KEY` |
  | `grok-*` | `XAI_API_KEY` |
  | `mistral-*` | `MISTRAL_API_KEY` |
  | `groq/*` | `GROQ_API_KEY` |
  | `ollama/*` / `local/*` | (none — pi handles local routing) |

  Unrecognized prefix → pass through to pi, let pi error if
  unsupported. Mapping table lives in `src/providers.js`, updated
  as pi adds providers.
- Build and exec `docker run`. Inherit stdio. Forward exit code.

Non-responsibilities: no parsing of agent output, no iteration
logic, no telemetry, no API calls.

### `refine.sh` — outer loop (container `/opt/refine-skill/bin/`)

Bash. Owns convergence, telemetry, iteration counting, exit codes.

Per-pass sequence:

1. `pi --print --json --skill skill-forge-judge --input "Judge $SHADOW"` → `passes/N/judge.json`
2. `jq` extracts: `score`, `max`, `grade`, `items[]` (each
   `{id, title, priority, body}`).
3. `decide_stop()` — see Stop logic below.
4. If continuing: write `passes/N/approved.json`. Invoke
   `pi --print --skill skill-forge-hitl --input "Apply passes/N/approved.json under $SHADOW, auto-approve mode"` → `passes/N/hitl.log`.
5. After hitl, capture per-item diffs:
   `git -C $SHADOW log --format=%H "$START_SHA"..HEAD` → for each
   sha, `git show --format=fuller $sha > passes/N/items/$id.patch`.
6. Append pass record to in-memory log.
7. Loop.

Init step (before pass 1):
- `rsync -a /work/ /var/refine/shadow/`
- `cd /var/refine/shadow && git init && git add . && git commit -m "refine-baseline"`

Teardown:
- `rsync -a --delete --exclude=.git /var/refine/shadow/ /work/`
- Unless `--no-log`: write `/work/.refine/log.json` (per-pass
  records + per-item patches embedded inline).
- Print one-line summary to stdout.

Refactor stop-rule logic into `decide_stop()` function that takes
judge JSON and prev-pass state on stdin, prints stop_reason or
empty string on stdout. Enables unit testing without pi.

### Skill bundles (baked at image build)

- `/opt/refine-skill/skills/skill-forge-judge/` — copied at `docker build`
  from upstream source, version pinned via `ARG SKILL_FORGE_JUDGE_REF=...`.
- `/opt/refine-skill/skills/skill-forge-hitl/` — same.

Pi config (committed in image at `/opt/refine-skill/pi-config.json`)
points pi's skill loader at `/opt/refine-skill/skills/`.

`refine-skill` skill is **not** baked. Its role (orchestration) is
replaced by `refine.sh`. Documented in spec rationale.

### `.refine/log.json` — output artifact schema

```json
{
  "version": 1,
  "skill": "<skill-name from SKILL.md frontmatter>",
  "started_at": "<ISO-8601>",
  "finished_at": "<ISO-8601>",
  "model": "<pi model id>",
  "image": "<image tag>",
  "stop_reason": "converged | delta_below_threshold | all_obsolete | tradeoff_floor | max_iterations | interrupted | pi_crash | judge_parse | hitl_partial",
  "total_tokens": { "input": <int>, "output": <int> },
  "passes": [
    {
      "n": <int>,
      "score": <int>, "max": <int>, "grade": "A|B|C|D|F",
      "delta": <int|null>,
      "body_lines": { "before": <int>, "after": <int> },
      "items": [
        {
          "id": <int>,
          "title": "...",
          "priority": "HIGH|MEDIUM|LOW",
          "status": "applied|obsolete|skipped|failed|pending",
          "commit_message": "...",
          "diff": "<unified diff>"
        }
      ],
      "references_created": ["path/to/new-ref.md"]
    }
  ]
}
```

## Data flow

End-to-end walkthrough of one invocation.

### Inputs
- `<path>` on host (e.g. `~/.claude/skills/scaffold-project-workspace/`),
  must contain `SKILL.md`.
- env: at least one provider API key matching `--model`.

### Sequence

**Host wrapper:**
1. Resolve `<path>` to absolute path.
2. Stat `<path>/SKILL.md`. Missing → exit 2.
3. Build docker command, `-e` forward present provider keys.
4. Exec docker. Inherit stdio. Forward exit code.

**Container:**
5. `rsync -a /work/ /var/refine/shadow/`.
6. `git init && git add . && git commit -m "refine-baseline"` in
   shadow. `.git` lives only here.
7. Pass loop:
   - pi judge → judge.json.
   - Parse, decide stop. Break if stop.
   - pi hitl applies approved items, commits per item in shadow.
   - Capture per-item diffs from shadow's git log.
   - Append pass record to in-memory log.
8. `rsync -a --delete --exclude=.git /var/refine/shadow/ /work/`.
9. Write `/work/.refine/log.json` unless `--no-log`.
10. Stdout summary: `[refine-skill] converged after 3 passes: 103→111 (B→A). log: /work/.refine/log.json`.
11. Exit with stop_reason-mapped code.

### Host post-state

```
<path>/
   SKILL.md                  ← refined
   references/
     <new-ref>.md            ← created during refine
     ...
   .refine/
     log.json                ← telemetry (omitted if --no-log)
```

No `.git`. No container side-effects on host.

## Stop logic (deterministic)

In `decide_stop()`, evaluate in order. First match wins.

| Order | Condition | stop_reason |
|-------|-----------|-------------|
| 1 | pass == 1 | (no stop, continue) |
| 2 | `items[]` empty | `all_obsolete` |
| 3 | every item body matches `OBSOLETE_RE` | `all_obsolete` |
| 4 | `score - prev_score < 2` | `delta_below_threshold` |
| 5 | every item body matches `TRADEOFF_RE` | `tradeoff_floor` |
| 6 | pass > iterations cap | `max_iterations` |
| 7 | none of above | (continue) |

Two regex constants in `refine.sh`:

```bash
OBSOLETE_RE='already (satisfied|done|covered)|no-?op|superseded|not applicable'
TRADEOFF_RE='trade-?off|diminishing|over-?engineer|LOW priority'
```

Rules 2-3 fire when the judge has nothing meaningful left to suggest
(empty items, or items that flag themselves as redundant). Rule 5
fires when every remaining item carries an explicit trade-off
caveat — matches the source-session "judgment-call stop" pattern.

Exits 0 and 1 are both **successful terminations**:
- `0` = natural convergence (rules 2-5)
- `1` = ran to iterations cap without natural convergence (rule 6)

Exit 1 prints the same stdout summary as exit 0; no stderr error.
Stderr error messages pair only with exit codes ≥ 2.

Regexes are source-of-truth constants. Bumped only with a
corresponding update to skill-forge-judge's phrasing guarantees.

## Error handling

| # | Failure | Detection | Response | Exit |
|---|---------|-----------|----------|------|
| 4.1a | path missing | host fs.stat | stderr msg | 2 |
| 4.1b | SKILL.md missing | host fs.stat | stderr msg | 2 |
| 4.1c | no provider key | host env scan | stderr msg with options | 3 |
| 4.1d | model/key mismatch | host model→provider match | stderr msg | 3 |
| 4.1e | docker not installed | `docker version` fails | stderr msg | 4 |
| 4.2 | pi crash | non-zero exit or `--pi-timeout` hit | log `{type:pi_crash}`, rsync, write log | 10 |
| 4.3 | judge JSON malformed | jq parse error / missing field | dump raw to `.refine/debug/`, log | 11 |
| 4.4 | hitl partial apply | pi exits mid-loop | per-item status reflects state, rsync, log | 12 |
| 4.5 | network failure | (handled by pi itself) | falls through to 4.2 if pi gives up | 10 |
| 4.6 | SIGINT/SIGTERM | bash trap | forward to pi, rsync, log `stop_reason: interrupted` | 130/143 |
| 4.7 | disk full / OOM | rsync fails / OOM-kill | stderr, no rsync | 13 |
| 4.8 | concurrent run | `flock /work/.refine/.lock` fails | stderr with holder pid | 14 |

Exit codes summary:

```
 0   converged cleanly
 1   max iterations reached without convergence
 2   bad path
 3   missing/mismatched API key
 4   docker problem
10   pi crash
11   judge output malformed
12   hitl partial apply
13   disk / OOM
14   lock held
130  SIGINT
143  SIGTERM
```

Exit codes 0 and 1 are successful terminations (see Stop logic) —
both produce the stdout summary, neither produces a stderr error.

Exit codes ≥ 2 always pair with a log entry (unless `--no-log`) and
a stderr message.

Pi handles its own provider-API retries — `refine.sh` adds no
retry layer. Duplicating retries at the bash level would re-run
completed work.

## Testing

Four tiers. LLM cost concentrated in tier 4.

### Tier 1 — host wrapper unit

Pure Node. No docker, no network. Every PR.

- arg parse → docker args
- path validation (missing dir / missing SKILL.md → exit 2)
- env scan finds provider keys
- model→provider matching
- `--dry-run` prints docker invocation, doesn't spawn
- `--no-log` flag propagates to container
- ~15 tests, sub-second.

### Tier 2 — `refine.sh` stop logic unit

Bash + jq + bats-core. No pi. Drives `decide_stop()` with fixture
JSONs. Every PR.

| Test | Fixture | Expected |
|---|---|---|
| empty items stop | `items: []` | `all_obsolete` |
| obsolete-regex stop | all item bodies match `OBSOLETE_RE` | `all_obsolete` |
| Δ<2 stop | score=110, prev=109 | `delta_below_threshold` |
| Δ negative stop | score=108, prev=110 | `delta_below_threshold` |
| tradeoff-floor stop | all item bodies match `TRADEOFF_RE` | `tradeoff_floor` |
| max-iter stop | 4 passes all Δ≥2, no tradeoff markers | `max_iterations` |
| pass1 no-stop | any score | continues |
| mixed-priority continues | half items LOW + tradeoff, half HIGH clean | continues |
| malformed JSON | missing `score` field | exit 11 |

~10 tests.

### Tier 3 — container integration

Real bash, real git, real rsync, real jq. **Stubbed pi**: bash
script that `cp fixtures/judge-pass-$N.json` and exits 0. Every PR.

- clean refine 3 passes → /work modified, no .git, log well-formed
- `--no-log` → no log written
- SIGINT mid-pass-2 → pass-1 changes present, log has interrupted
- lock held → second invocation exits 14
- partial hitl → log records mixed statuses, exit 12

~8 tests, ~30s total.

### Tier 4 — E2E real LLM

Three tests. Tagged releases only. Cost-capped.

| Test | Skill | Model | Asserts |
|---|---|---|---|
| small skill, 1 iter | 50-line fixture SKILL.md | claude-haiku-4-5 | score produced, ≥1 item applied, log valid |
| converge by delta | pre-refined fixture | claude-haiku-4-5 | stops at pass 2 with `delta_below_threshold` |
| converge by tradeoff-floor | judge marks all LOW | claude-haiku-4-5 | stops with `tradeoff_floor` |

Per-test budget: <50K input, <10K output tokens. Total per
release: ~$0.30 on Haiku.

### Intentionally not tested

- Pi internals (upstream).
- Skill-forge skill quality (separate repos).
- Specific score values across runs (non-deterministic).
- Per-item diff content (non-deterministic).

We test the **harness**, not the agent's outputs.

### CI matrix

```
GitHub Actions:
  unit-host:      node 20, 22                  → every PR
  unit-refine-sh: ubuntu + bash + bats         → every PR
  integration:    docker build + stubbed pi    → every PR
  e2e:            real claude-haiku            → tag push only
  image-build:    multi-arch (amd64, arm64)    → tag push, push to ghcr.io
```

## Out of scope (deferred)

Captured in source session's open questions, not in v1:
- Reverse-feeding refine findings into the judge rubric itself.
- Scoring `references/` files (currently judge only scores root SKILL.md).
- Telemetry aggregation across multiple skills (refine-log-aggregator).
- Auto-applying refine to adapter skills (`scaffold-{cc,codex,gemini,copilot}-extensions`).

## Open questions for implementation plan

1. **Image base.** `node:20-bookworm-slim` vs `node:20-alpine`?
   Alpine smaller but glibc/musl friction with native deps in pi.
   Default proposal: `node:20-bookworm-slim`. Confirm during M1.

2. **Pi version pin policy.** Pin to exact patch version at image
   build, or accept patch-range? Trade reproducibility against
   security fixes. Default proposal: exact pin in image, dependabot
   keeps it fresh.

3. **Multi-skill batch.** Out of v1 scope but worth an
   `@jumptag/refine-skill <path-or-glob>` ergonomic call-out?
   Default proposal: single path only in v1, document `xargs`
   pattern for batch.

4. **Skill-forge skill source.** Are skill-forge-{judge,hitl}
   versioned and tagged in an accessible repo, or do we vendor
   copies into this repo's image-build context? Default proposal:
   reference upstream by git SHA in `Dockerfile`, fail build if
   refs missing.

## References

- Source session summary: [refine-skill-workflow.md](./refine-skill-workflow.md)
- Pi.dev: https://pi.dev / https://github.com/earendil-works/pi /
  https://www.npmjs.com/package/@mariozechner/pi-coding-agent
- Agent Skills spec: https://github.com/anthropics/skills/tree/main/spec
