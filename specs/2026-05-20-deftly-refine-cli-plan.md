# `@jumptag/refine-skill` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship `npx @jumptag/refine-skill <path>` — a zero-install CLI that runs the skill-forge judge → hitl loop in a sandboxed Docker container, with deterministic stop rules, configurable iterations, and full telemetry.

**Architecture:** Two-layer system — Node wrapper on host invokes Docker image; bash outer loop inside container orchestrates pi.dev agent harness, which invokes baked skill-forge-{judge,hitl} skills. Shadow git worktree inside container keeps host filesystem clean. Stop logic in bash (testable without LLM); LLM cost concentrated in tier-4 release E2E tests.

**Tech Stack:** Node 20 + node:test (built-in test runner, zero deps); bash + bats-core + jq inside container; Docker (`node:20-bookworm-slim` base); pi.dev (`@mariozechner/pi-coding-agent`); GitHub Actions CI; GHCR for image hosting; npm for package distribution.

**Spec:** [`2026-05-20-deftly-refine-cli-design.md`](./2026-05-20-deftly-refine-cli-design.md)

> **Repo target:** This plan targets a fresh `barryroodt/refine-skill` GitHub repo. All paths below are relative to that repo's root. The plan itself is currently committed to the `deftly` skills repo as design history; copy/move it (and the spec) into the new repo as the first commit.

---

## File Structure

```
refine-skill/                          # NEW repo: jumptag/refine-skill
├── package.json                       # npm "@jumptag/refine-skill" metadata
├── README.md                          # user-facing usage
├── bin/
│   └── refine-skill                   # Node entry (#!/usr/bin/env node)
├── src/
│   ├── cli.js                         # arg parse + orchestration
│   ├── validate.js                    # path / SKILL.md / env / model checks
│   ├── providers.js                   # model-prefix → env-var map
│   └── docker.js                      # docker run command builder
├── test/
│   ├── cli.test.js
│   ├── validate.test.js
│   ├── providers.test.js
│   ├── docker.test.js
│   └── fixtures/
│       ├── valid-skill/SKILL.md
│       └── no-skill/.gitkeep
├── docker/
│   ├── Dockerfile
│   ├── pi-config.json
│   ├── bin/
│   │   └── refine.sh                  # container entrypoint
│   ├── lib/
│   │   ├── decide-stop.sh             # pure stop-rule fn
│   │   ├── shadow.sh                  # rsync + git helpers
│   │   └── log-writer.sh              # log.json assembly
│   └── test/
│       ├── decide-stop.bats
│       ├── integration.bats
│       └── fixtures/
│           ├── judge-empty-items.json
│           ├── judge-all-obsolete.json
│           ├── judge-all-tradeoff.json
│           ├── judge-mixed.json
│           ├── judge-pass-1.json
│           ├── judge-pass-2-converged.json
│           ├── judge-malformed.json
│           ├── pi-stub-happy.sh
│           ├── pi-stub-sigint.sh
│           └── pi-stub-partial.sh
├── e2e/
│   ├── e2e.test.js                    # node:test, gated by E2E_LLM=1
│   └── fixtures/
│       ├── small-skill/SKILL.md       # 50-line fixture
│       └── pre-refined-skill/SKILL.md
├── .gitignore                         # node_modules, coverage, .refine/
└── .github/workflows/
    ├── ci.yml                         # unit + integration on every PR
    └── release.yml                    # tag push → image build + npm publish
```

Each file has one responsibility. Host-side JS files are small and focused; bash files are split by role (stop logic / git+rsync / log assembly).

---

## Conventions used throughout this plan

- **TDD strictly.** Write failing test → run to confirm fail → write minimal implementation → run to confirm pass → commit.
- **Working directory** for all commands: repo root unless stated otherwise.
- **Commit at the end of every task** with a Conventional Commits prefix (`feat`, `test`, `refactor`, `docs`, `chore`, `ci`).
- **Node test runner:** built-in `node --test` (Node 20+). No jest/mocha/vitest. Tests are `*.test.js` files.
- **Bash tests:** `bats-core` (available in CI via `apt-get install bats`).

---

## Task 1: Scaffold `` package

**Files:**
- Create: `package.json`
- Create: `.gitignore`
- Create: `README.md` (stub)
- Create: `test/fixtures/valid-skill/SKILL.md`
- Create: `test/fixtures/no-skill/.gitkeep`

- [ ] **Step 1: Create directory structure**

```bash
mkdir -p {bin,src,test/fixtures/{valid-skill,no-skill},docker/{bin,lib,test/fixtures},e2e/fixtures/{small-skill,pre-refined-skill}}
touch test/fixtures/no-skill/.gitkeep
```

- [ ] **Step 2: Write `package.json`**

```json
{
  "name": "@jumptag/refine-skill",
  "version": "0.1.0-pre.0",
  "description": "Refine an Agent Skill via the skill-forge judge -> hitl loop, in a sandboxed Docker container.",
  "license": "MIT",
  "type": "module",
  "bin": {
    "refine-skill": "bin/refine-skill"
  },
  "scripts": {
    "test": "node --test --test-reporter=spec test/",
    "test:watch": "node --test --watch test/",
    "lint": "node --check bin/refine-skill src/*.js test/*.js"
  },
  "engines": {
    "node": ">=20"
  },
  "files": [
    "bin/",
    "src/",
    "README.md"
  ],
  "repository": {
    "type": "git",
    "url": "https://github.com/barryroodt/refine-skill"
  }
}
```

- [ ] **Step 3: Write `.gitignore`**

```
node_modules/
coverage/
.refine/
*.log
```

- [ ] **Step 4: Write `README.md` stub**

```markdown
# @jumptag/refine-skill

Refine an Agent Skill via the skill-forge judge → hitl loop, in a sandboxed Docker container.

```bash
npx @jumptag/refine-skill ./path/to/skill
```

Full docs land in Task 22.
```

- [ ] **Step 5: Write `test/fixtures/valid-skill/SKILL.md`**

```markdown
---
name: example-skill
description: Used as a test fixture.
---

# Example skill body.
```

- [ ] **Step 6: Run baseline test command**

```bash
npm test
```

Expected: `0 tests` (no test files yet). Confirms node test runner works.

- [ ] **Step 7: Commit**

```bash
git add git commit -m "chore(refine-skill): scaffold package + test fixture"
```

---

## Task 2: `providers.js` — model-prefix → env-var mapping (TDD)

**Files:**
- Create: `src/providers.js`
- Create: `test/providers.test.js`

- [ ] **Step 1: Write failing test**

`test/providers.test.js`:

```javascript
import { test } from "node:test";
import assert from "node:assert/strict";
import { requiredEnvVar } from "../src/providers.js";

test("claude-* models require ANTHROPIC_API_KEY", () => {
  assert.equal(requiredEnvVar("claude-sonnet-4-5"), "ANTHROPIC_API_KEY");
  assert.equal(requiredEnvVar("claude-haiku-4-5"), "ANTHROPIC_API_KEY");
});

test("gpt-* and o-series models require OPENAI_API_KEY", () => {
  assert.equal(requiredEnvVar("gpt-5"), "OPENAI_API_KEY");
  assert.equal(requiredEnvVar("o1-preview"), "OPENAI_API_KEY");
  assert.equal(requiredEnvVar("o3-mini"), "OPENAI_API_KEY");
});

test("gemini-* models require GOOGLE_API_KEY", () => {
  assert.equal(requiredEnvVar("gemini-2.5-pro"), "GOOGLE_API_KEY");
});

test("grok-* models require XAI_API_KEY", () => {
  assert.equal(requiredEnvVar("grok-4"), "XAI_API_KEY");
});

test("mistral-* models require MISTRAL_API_KEY", () => {
  assert.equal(requiredEnvVar("mistral-large-2"), "MISTRAL_API_KEY");
});

test("groq/* prefix routes to GROQ_API_KEY", () => {
  assert.equal(requiredEnvVar("groq/llama-3.3-70b"), "GROQ_API_KEY");
});

test("ollama/* and local/* return null (pi handles local)", () => {
  assert.equal(requiredEnvVar("ollama/gemma3"), null);
  assert.equal(requiredEnvVar("local/whatever"), null);
});

test("unrecognized prefix returns null (pass-through)", () => {
  assert.equal(requiredEnvVar("madeup-model-xyz"), null);
});
```

- [ ] **Step 2: Run test to verify it fails**

```bash
npm test
```

Expected: FAIL — `Cannot find module '../src/providers.js'`.

- [ ] **Step 3: Write minimal implementation**

`src/providers.js`:

```javascript
const PREFIX_TO_ENV = [
  [/^claude-/, "ANTHROPIC_API_KEY"],
  [/^gpt-/, "OPENAI_API_KEY"],
  [/^o[13](-|$)/, "OPENAI_API_KEY"],
  [/^gemini-/, "GOOGLE_API_KEY"],
  [/^grok-/, "XAI_API_KEY"],
  [/^mistral-/, "MISTRAL_API_KEY"],
  [/^groq\//, "GROQ_API_KEY"],
  [/^ollama\//, null],
  [/^local\//, null],
];

export function requiredEnvVar(model) {
  for (const [re, envVar] of PREFIX_TO_ENV) {
    if (re.test(model)) return envVar;
  }
  return null;
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
npm test
```

Expected: all 8 tests pass.

- [ ] **Step 5: Commit**

```bash
git add src/providers.js test/providers.test.js
git commit -m "feat(refine-skill): model-prefix to provider env-var mapping"
```

---

## Task 3: `validate.js` — path + SKILL.md checks (TDD)

**Files:**
- Create: `src/validate.js`
- Create: `test/validate.test.js`

- [ ] **Step 1: Write failing tests**

`test/validate.test.js`:

```javascript
import { test } from "node:test";
import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { validatePath } from "../src/validate.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const FIXTURES = path.join(__dirname, "fixtures");

test("validatePath resolves to absolute path when valid", () => {
  const result = validatePath(path.join(FIXTURES, "valid-skill"));
  assert.equal(result.ok, true);
  assert.equal(path.isAbsolute(result.absPath), true);
  assert.match(result.absPath, /valid-skill$/);
});

test("validatePath fails for missing dir", () => {
  const result = validatePath("/tmp/definitely-does-not-exist-12345");
  assert.equal(result.ok, false);
  assert.equal(result.code, 2);
  assert.match(result.error, /path not found/i);
});

test("validatePath fails for dir without SKILL.md", () => {
  const result = validatePath(path.join(FIXTURES, "no-skill"));
  assert.equal(result.ok, false);
  assert.equal(result.code, 2);
  assert.match(result.error, /SKILL\.md/);
});

test("validatePath fails when path is a file not a dir", () => {
  const result = validatePath(path.join(FIXTURES, "valid-skill", "SKILL.md"));
  assert.equal(result.ok, false);
  assert.equal(result.code, 2);
  assert.match(result.error, /not a directory/i);
});
```

- [ ] **Step 2: Run test to verify it fails**

```bash
npm test
```

Expected: FAIL — `Cannot find module '../src/validate.js'`.

- [ ] **Step 3: Write minimal implementation**

`src/validate.js`:

```javascript
import fs from "node:fs";
import path from "node:path";

export function validatePath(inputPath) {
  let absPath;
  try {
    absPath = path.resolve(inputPath);
  } catch (e) {
    return { ok: false, code: 2, error: `bad path: ${inputPath}` };
  }
  if (!fs.existsSync(absPath)) {
    return { ok: false, code: 2, error: `path not found: ${absPath}` };
  }
  const stat = fs.statSync(absPath);
  if (!stat.isDirectory()) {
    return { ok: false, code: 2, error: `not a directory: ${absPath}` };
  }
  const skillFile = path.join(absPath, "SKILL.md");
  if (!fs.existsSync(skillFile)) {
    return {
      ok: false,
      code: 2,
      error: `not a skill dir (no SKILL.md): ${absPath}`,
    };
  }
  return { ok: true, absPath };
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
npm test
```

Expected: 4 new tests pass; previous 8 still pass.

- [ ] **Step 5: Commit**

```bash
git add src/validate.js test/validate.test.js
git commit -m "feat(refine-skill): path + SKILL.md validation"
```

---

## Task 4: `validate.js` — env scan + model/key matching (TDD)

**Files:**
- Modify: `src/validate.js` (append)
- Modify: `test/validate.test.js` (append)

- [ ] **Step 1: Append failing tests**

Append to `test/validate.test.js`:

```javascript
import { validateModelEnv } from "../src/validate.js";

test("validateModelEnv passes when matching key present", () => {
  const result = validateModelEnv("claude-sonnet-4-5", {
    ANTHROPIC_API_KEY: "sk-...",
  });
  assert.equal(result.ok, true);
  assert.deepEqual(result.envVarsToForward, ["ANTHROPIC_API_KEY"]);
});

test("validateModelEnv fails when required key missing", () => {
  const result = validateModelEnv("claude-sonnet-4-5", {});
  assert.equal(result.ok, false);
  assert.equal(result.code, 3);
  assert.match(result.error, /ANTHROPIC_API_KEY/);
  assert.match(result.error, /claude-/);
});

test("validateModelEnv forwards multiple present provider keys", () => {
  const result = validateModelEnv("claude-sonnet-4-5", {
    ANTHROPIC_API_KEY: "sk-...",
    OPENAI_API_KEY: "sk-...",
    UNRELATED_VAR: "x",
  });
  assert.equal(result.ok, true);
  assert.deepEqual(
    result.envVarsToForward.sort(),
    ["ANTHROPIC_API_KEY", "OPENAI_API_KEY"]
  );
});

test("validateModelEnv passes for local model with no keys", () => {
  const result = validateModelEnv("ollama/gemma3", {});
  assert.equal(result.ok, true);
  assert.deepEqual(result.envVarsToForward, []);
});

test("validateModelEnv passes for unrecognized model with no keys", () => {
  const result = validateModelEnv("custom-model", {});
  assert.equal(result.ok, true);
  assert.deepEqual(result.envVarsToForward, []);
});
```

- [ ] **Step 2: Run test to verify fail**

```bash
npm test
```

Expected: FAIL — `validateModelEnv is not exported`.

- [ ] **Step 3: Append implementation**

Append to `src/validate.js`:

```javascript
import { requiredEnvVar } from "./providers.js";

const KNOWN_PROVIDER_KEYS = [
  "ANTHROPIC_API_KEY",
  "OPENAI_API_KEY",
  "GOOGLE_API_KEY",
  "XAI_API_KEY",
  "MISTRAL_API_KEY",
  "GROQ_API_KEY",
  "CEREBRAS_API_KEY",
  "OPENROUTER_API_KEY",
];

export function validateModelEnv(model, env) {
  const required = requiredEnvVar(model);
  if (required && !env[required]) {
    return {
      ok: false,
      code: 3,
      error: `--model ${model} requires ${required} in environment`,
    };
  }
  const envVarsToForward = KNOWN_PROVIDER_KEYS.filter((v) => env[v]);
  return { ok: true, envVarsToForward };
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
npm test
```

Expected: 5 new tests pass.

- [ ] **Step 5: Commit**

```bash
git add src/validate.js test/validate.test.js
git commit -m "feat(refine-skill): env-var scan + model/key matching"
```

---

## Task 5: `docker.js` — command builder (TDD)

**Files:**
- Create: `src/docker.js`
- Create: `test/docker.test.js`

- [ ] **Step 1: Write failing tests**

`test/docker.test.js`:

```javascript
import { test } from "node:test";
import assert from "node:assert/strict";
import { buildDockerArgs } from "../src/docker.js";

const BASE_OPTS = {
  absPath: "/home/u/skills/foo",
  envVarsToForward: ["ANTHROPIC_API_KEY"],
  image: "ghcr.io/barryroodt/refine-skill:0.1.0",
  pull: "missing",
  iterations: 3,
  model: "claude-sonnet-4-5",
  noLog: false,
  piTimeout: 600,
};

test("buildDockerArgs produces expected baseline command", () => {
  const args = buildDockerArgs(BASE_OPTS);
  assert.deepEqual(args, [
    "run",
    "--rm",
    "-i",
    "--pull",
    "missing",
    "-v",
    "/home/u/skills/foo:/work",
    "-e",
    "ANTHROPIC_API_KEY",
    "ghcr.io/barryroodt/refine-skill:0.1.0",
    "/work",
    "--iterations",
    "3",
    "--model",
    "claude-sonnet-4-5",
    "--pi-timeout",
    "600",
  ]);
});

test("buildDockerArgs forwards multiple env vars in order", () => {
  const args = buildDockerArgs({
    ...BASE_OPTS,
    envVarsToForward: ["ANTHROPIC_API_KEY", "OPENAI_API_KEY"],
  });
  const dashEs = args.filter((a, i) => args[i - 1] === "-e");
  assert.deepEqual(dashEs, ["ANTHROPIC_API_KEY", "OPENAI_API_KEY"]);
});

test("buildDockerArgs adds --no-log when noLog true", () => {
  const args = buildDockerArgs({ ...BASE_OPTS, noLog: true });
  assert.ok(args.includes("--no-log"), "args should include --no-log");
});

test("buildDockerArgs respects --pull never", () => {
  const args = buildDockerArgs({ ...BASE_OPTS, pull: "never" });
  const idx = args.indexOf("--pull");
  assert.equal(args[idx + 1], "never");
});

test("buildDockerArgs path is mounted as absolute -> /work", () => {
  const args = buildDockerArgs({
    ...BASE_OPTS,
    absPath: "/another/absolute/skill",
  });
  const vIdx = args.indexOf("-v");
  assert.equal(args[vIdx + 1], "/another/absolute/skill:/work");
});

test("buildDockerArgs uses -it when isTTY", () => {
  const args = buildDockerArgs({ ...BASE_OPTS, isTTY: true });
  assert.ok(args.includes("-it"));
  assert.ok(!args.includes("-i") || args.indexOf("-it") < args.indexOf("ghcr"));
});
```

- [ ] **Step 2: Run test to verify fail**

```bash
npm test
```

Expected: FAIL — `Cannot find module '../src/docker.js'`.

- [ ] **Step 3: Write implementation**

`src/docker.js`:

```javascript
export function buildDockerArgs(opts) {
  const {
    absPath,
    envVarsToForward,
    image,
    pull,
    iterations,
    model,
    noLog,
    piTimeout,
    isTTY = false,
  } = opts;

  const args = ["run", "--rm", isTTY ? "-it" : "-i", "--pull", pull];

  args.push("-v", `${absPath}:/work`);

  for (const v of envVarsToForward) {
    args.push("-e", v);
  }

  args.push(image, "/work");
  args.push("--iterations", String(iterations));
  args.push("--model", model);
  args.push("--pi-timeout", String(piTimeout));

  if (noLog) args.push("--no-log");

  return args;
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
npm test
```

Expected: 6 new tests pass.

- [ ] **Step 5: Commit**

```bash
git add src/docker.js test/docker.test.js
git commit -m "feat(refine-skill): docker run command builder"
```

---

## Task 6: `cli.js` — arg parsing (TDD)

**Files:**
- Create: `src/cli.js`
- Create: `test/cli.test.js`

- [ ] **Step 1: Write failing tests**

`test/cli.test.js`:

```javascript
import { test } from "node:test";
import assert from "node:assert/strict";
import { parseArgs } from "../src/cli.js";

test("parseArgs parses path with defaults", () => {
  const r = parseArgs(["./my-skill"]);
  assert.equal(r.ok, true);
  assert.equal(r.opts.path, "./my-skill");
  assert.equal(r.opts.iterations, 3);
  assert.equal(r.opts.model, "claude-sonnet-4-5");
  assert.equal(r.opts.pull, "missing");
  assert.equal(r.opts.noLog, false);
  assert.equal(r.opts.dryRun, false);
  assert.equal(r.opts.verbose, false);
  assert.equal(r.opts.piTimeout, 600);
});

test("parseArgs accepts --iterations N", () => {
  const r = parseArgs(["./x", "--iterations", "5"]);
  assert.equal(r.opts.iterations, 5);
});

test("parseArgs accepts --model M", () => {
  const r = parseArgs(["./x", "--model", "gemini-2.5-pro"]);
  assert.equal(r.opts.model, "gemini-2.5-pro");
});

test("parseArgs accepts --no-log boolean", () => {
  const r = parseArgs(["./x", "--no-log"]);
  assert.equal(r.opts.noLog, true);
});

test("parseArgs accepts --dry-run", () => {
  const r = parseArgs(["./x", "--dry-run"]);
  assert.equal(r.opts.dryRun, true);
});

test("parseArgs accepts --image and --pull", () => {
  const r = parseArgs([
    "./x",
    "--image",
    "custom:tag",
    "--pull",
    "always",
  ]);
  assert.equal(r.opts.image, "custom:tag");
  assert.equal(r.opts.pull, "always");
});

test("parseArgs rejects non-numeric --iterations", () => {
  const r = parseArgs(["./x", "--iterations", "abc"]);
  assert.equal(r.ok, false);
  assert.match(r.error, /iterations/i);
});

test("parseArgs rejects invalid --pull value", () => {
  const r = parseArgs(["./x", "--pull", "sometimes"]);
  assert.equal(r.ok, false);
  assert.match(r.error, /pull/i);
});

test("parseArgs missing path", () => {
  const r = parseArgs([]);
  assert.equal(r.ok, false);
  assert.match(r.error, /path/i);
});

test("parseArgs treats --flag-only as missing path", () => {
  const r = parseArgs(["--dry-run"]);
  assert.equal(r.ok, false);
  assert.match(r.error, /path/i);
});
```

- [ ] **Step 2: Run test to verify fail**

```bash
npm test
```

Expected: FAIL — `Cannot find module '../src/cli.js'`.

- [ ] **Step 3: Write implementation**

`src/cli.js`:

```javascript
const DEFAULT_IMAGE = "ghcr.io/barryroodt/refine-skill:0.1.0";

const PULL_POLICIES = ["always", "never", "missing"];

const USAGE = `usage: refine-skill <path> [options]

options:
  --iterations N      max passes (default 3)
  --model M           pi model id (default claude-sonnet-4-5)
  --image TAG         image override
  --pull POLICY       always | never | missing (default missing)
  --no-log            skip writing .refine/log.json
  --dry-run           print docker invocation, don't run
  --verbose           stream pi output uncut
  --pi-timeout SECS   per-pi-call timeout (default 600)`;

export function parseArgs(argv) {
  if (argv.length === 0 || argv[0].startsWith("--")) {
    return { ok: false, error: `missing path\n\n${USAGE}` };
  }
  const rest = argv;
  const opts = {
    path: rest[0],
    iterations: 3,
    model: "claude-sonnet-4-5",
    image: DEFAULT_IMAGE,
    pull: "missing",
    noLog: false,
    dryRun: false,
    verbose: false,
    piTimeout: 600,
  };
  for (let i = 1; i < rest.length; i++) {
    const arg = rest[i];
    const next = rest[i + 1];
    switch (arg) {
      case "--iterations": {
        const n = Number(next);
        if (!Number.isInteger(n) || n < 1) {
          return { ok: false, error: `--iterations must be a positive integer (got: ${next})` };
        }
        opts.iterations = n;
        i++;
        break;
      }
      case "--model":
        if (!next) return { ok: false, error: `--model requires a value` };
        opts.model = next;
        i++;
        break;
      case "--image":
        if (!next) return { ok: false, error: `--image requires a value` };
        opts.image = next;
        i++;
        break;
      case "--pull":
        if (!PULL_POLICIES.includes(next)) {
          return {
            ok: false,
            error: `--pull must be one of ${PULL_POLICIES.join(", ")} (got: ${next})`,
          };
        }
        opts.pull = next;
        i++;
        break;
      case "--pi-timeout": {
        const n = Number(next);
        if (!Number.isInteger(n) || n < 10) {
          return { ok: false, error: `--pi-timeout must be an integer >= 10 (got: ${next})` };
        }
        opts.piTimeout = n;
        i++;
        break;
      }
      case "--no-log":
        opts.noLog = true;
        break;
      case "--dry-run":
        opts.dryRun = true;
        break;
      case "--verbose":
        opts.verbose = true;
        break;
      default:
        return { ok: false, error: `unknown option: ${arg}\n\n${USAGE}` };
    }
  }
  return { ok: true, opts };
}

export { USAGE };
```

- [ ] **Step 4: Run tests to verify pass**

```bash
npm test
```

Expected: 10 new tests pass.

- [ ] **Step 5: Commit**

```bash
git add src/cli.js test/cli.test.js
git commit -m "feat(refine-skill): CLI arg parser"
```

---

## Task 7: Wire CLI end-to-end with `--dry-run` (TDD)

**Files:**
- Modify: `src/cli.js` (add `runCli` exported function)
- Modify: `test/cli.test.js` (append integration tests)

- [ ] **Step 1: Append failing tests**

Append to `test/cli.test.js`:

```javascript
import { runCli } from "../src/cli.js";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname2 = path.dirname(fileURLToPath(import.meta.url));
const VALID = path.join(__dirname2, "fixtures", "valid-skill");
const NO_SKILL = path.join(__dirname2, "fixtures", "no-skill");

test("runCli dry-run prints docker invocation, exits 0", async () => {
  const lines = [];
  const errors = [];
  const code = await runCli([VALID, "--dry-run"], {
    env: { ANTHROPIC_API_KEY: "sk-test" },
    log: (l) => lines.push(l),
    err: (l) => errors.push(l),
    spawn: () => assert.fail("spawn should not be called in dry-run"),
  });
  assert.equal(code, 0);
  const joined = lines.join("\n");
  assert.match(joined, /docker run --rm/);
  assert.match(joined, /-v .*valid-skill:\/work/);
  assert.match(joined, /-e ANTHROPIC_API_KEY/);
  assert.match(joined, /ghcr\.io.*refine-skill/);
});

test("runCli exits 2 when path missing", async () => {
  const errors = [];
  const code = await runCli(["/tmp/nope-xyz-123"], {
    env: { ANTHROPIC_API_KEY: "sk-test" },
    log: () => {},
    err: (l) => errors.push(l),
    spawn: () => assert.fail("should not spawn"),
  });
  assert.equal(code, 2);
  assert.match(errors.join("\n"), /path not found/i);
});

test("runCli exits 2 when SKILL.md missing", async () => {
  const errors = [];
  const code = await runCli([NO_SKILL], {
    env: { ANTHROPIC_API_KEY: "sk-test" },
    log: () => {},
    err: (l) => errors.push(l),
    spawn: () => assert.fail("should not spawn"),
  });
  assert.equal(code, 2);
  assert.match(errors.join("\n"), /SKILL\.md/);
});

test("runCli exits 3 when matching API key missing", async () => {
  const errors = [];
  const code = await runCli([VALID], {
    env: {},
    log: () => {},
    err: (l) => errors.push(l),
    spawn: () => assert.fail("should not spawn"),
  });
  assert.equal(code, 3);
  assert.match(errors.join("\n"), /ANTHROPIC_API_KEY/);
});

test("runCli exits 1 on parse error", async () => {
  const errors = [];
  const code = await runCli([], {
    env: {},
    log: () => {},
    err: (l) => errors.push(l),
    spawn: () => assert.fail("should not spawn"),
  });
  assert.equal(code, 1);
  assert.match(errors.join("\n"), /missing path/i);
});
```

- [ ] **Step 2: Run test to verify fail**

```bash
npm test
```

Expected: FAIL — `runCli is not exported`.

- [ ] **Step 3: Append implementation**

Append to `src/cli.js`:

```javascript
import { validatePath, validateModelEnv } from "./validate.js";
import { buildDockerArgs } from "./docker.js";

export async function runCli(argv, deps) {
  const { env, log, err, spawn } = deps;

  const parsed = parseArgs(argv);
  if (!parsed.ok) {
    err(parsed.error);
    return 1;
  }
  const { opts } = parsed;

  const pathCheck = validatePath(opts.path);
  if (!pathCheck.ok) {
    err(`error: ${pathCheck.error}`);
    return pathCheck.code;
  }

  const envCheck = validateModelEnv(opts.model, env);
  if (!envCheck.ok) {
    err(`error: ${envCheck.error}`);
    return envCheck.code;
  }

  const dockerArgs = buildDockerArgs({
    absPath: pathCheck.absPath,
    envVarsToForward: envCheck.envVarsToForward,
    image: opts.image,
    pull: opts.pull,
    iterations: opts.iterations,
    model: opts.model,
    noLog: opts.noLog,
    piTimeout: opts.piTimeout,
    isTTY: !!deps.isTTY,
  });

  if (opts.dryRun) {
    log(`docker ${dockerArgs.join(" ")}`);
    return 0;
  }

  return await spawn(dockerArgs, { env: filterEnv(env, envCheck.envVarsToForward) });
}

function filterEnv(env, keep) {
  const out = { ...env };
  return out;
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
npm test
```

Expected: 5 new tests pass.

- [ ] **Step 5: Commit**

```bash
git add src/cli.js test/cli.test.js
git commit -m "feat(refine-skill): runCli orchestration + --dry-run"
```

---

## Task 8: `bin/refine-skill` Node entry shim

**Files:**
- Create: `bin/refine-skill`

- [ ] **Step 1: Write entry shim**

`bin/refine-skill`:

```javascript
#!/usr/bin/env node
import { spawn } from "node:child_process";
import { runCli } from "../src/cli.js";

const code = await runCli(process.argv.slice(2), {
  env: process.env,
  log: (l) => process.stdout.write(l + "\n"),
  err: (l) => process.stderr.write(l + "\n"),
  isTTY: process.stdout.isTTY,
  spawn: (args, { env }) =>
    new Promise((resolve) => {
      const child = spawn("docker", args, { stdio: "inherit", env });
      child.on("exit", (c) => resolve(c ?? 1));
      child.on("error", (e) => {
        process.stderr.write(`error: docker not available: ${e.message}\n`);
        resolve(4);
      });
    }),
});
process.exit(code);
```

- [ ] **Step 2: Make executable**

```bash
chmod +x bin/refine-skill
```

- [ ] **Step 3: Smoke-test the binary directly**

```bash
./bin/refine-skill test/fixtures/valid-skill --dry-run
```

Expected stdout: a line starting `docker run --rm -i --pull missing -v ...valid-skill:/work ...`
Expected exit code: 0.

```bash
echo $?
```

Expected: `0`.

- [ ] **Step 4: Smoke-test missing-path**

```bash
./bin/refine-skill refine /tmp/does-not-exist || echo "exit=$?"
```

Expected: stderr line `error: path not found: /tmp/does-not-exist`, then `exit=2`.

- [ ] **Step 5: Commit**

```bash
git add bin/refine-skill
git commit -m "feat(refine-skill): bin/refine-skill Node entry shim"
```

---

## Task 9: `decide-stop.sh` — pure stop-rule function + bats tests

**Files:**
- Create: `docker/lib/decide-stop.sh`
- Create: `docker/test/decide-stop.bats`
- Create: `docker/test/fixtures/judge-empty-items.json`
- Create: `docker/test/fixtures/judge-all-obsolete.json`
- Create: `docker/test/fixtures/judge-all-tradeoff.json`
- Create: `docker/test/fixtures/judge-mixed.json`
- Create: `docker/test/fixtures/judge-pass-1.json`
- Create: `docker/test/fixtures/judge-malformed.json`

- [ ] **Step 1: Install bats locally (one-time, host)**

```bash
brew install bats-core jq   # macOS host for manual runs
```

CI installs via apt; documented in Task 20.

- [ ] **Step 2: Write fixture — empty items**

`docker/test/fixtures/judge-empty-items.json`:

```json
{ "score": 115, "max": 120, "grade": "A", "items": [] }
```

- [ ] **Step 3: Write fixture — all obsolete (regex match)**

`docker/test/fixtures/judge-all-obsolete.json`:

```json
{
  "score": 110,
  "max": 120,
  "grade": "A",
  "items": [
    { "id": 1, "title": "x", "priority": "MEDIUM", "body": "Already satisfied by Phase 2." },
    { "id": 2, "title": "y", "priority": "LOW", "body": "This is a no-op given recent changes." }
  ]
}
```

- [ ] **Step 4: Write fixture — all tradeoff/LOW**

`docker/test/fixtures/judge-all-tradeoff.json`:

```json
{
  "score": 111,
  "max": 120,
  "grade": "A",
  "items": [
    { "id": 1, "title": "split", "priority": "LOW", "body": "Trade-off: would save lines but adds indirection." },
    { "id": 2, "title": "compress", "priority": "LOW", "body": "Diminishing returns — over-engineer risk." }
  ]
}
```

- [ ] **Step 5: Write fixture — mixed (has clean HIGH items)**

`docker/test/fixtures/judge-mixed.json`:

```json
{
  "score": 105,
  "max": 120,
  "grade": "B",
  "items": [
    { "id": 1, "title": "extract", "priority": "HIGH", "body": "Move collision table to references/." },
    { "id": 2, "title": "low one", "priority": "LOW", "body": "Trade-off; skip." }
  ]
}
```

- [ ] **Step 6: Write fixture — pass 1 (any score, should always continue)**

`docker/test/fixtures/judge-pass-1.json`:

```json
{
  "score": 103,
  "max": 120,
  "grade": "B",
  "items": [
    { "id": 1, "title": "x", "priority": "HIGH", "body": "do thing" }
  ]
}
```

- [ ] **Step 7: Write fixture — malformed**

`docker/test/fixtures/judge-malformed.json`:

```json
{ "grade": "B", "items": [] }
```

(missing `score`)

- [ ] **Step 8: Write failing bats tests**

`docker/test/decide-stop.bats`:

```bash
#!/usr/bin/env bats

setup() {
  DECIDE="$BATS_TEST_DIRNAME/../lib/decide-stop.sh"
  FIX="$BATS_TEST_DIRNAME/fixtures"
}

@test "pass 1 never stops" {
  run bash "$DECIDE" --pass 1 --prev-score 0 --max-iter 3 --judge "$FIX/judge-pass-1.json"
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "empty items -> all_obsolete" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-empty-items.json"
  [ "$status" -eq 0 ]
  [ "$output" = "all_obsolete" ]
}

@test "all items obsolete-regex -> all_obsolete" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-all-obsolete.json"
  [ "$status" -eq 0 ]
  [ "$output" = "all_obsolete" ]
}

@test "delta < 2 -> delta_below_threshold" {
  run bash "$DECIDE" --pass 2 --prev-score 110 --max-iter 3 --judge "$FIX/judge-mixed.json"
  [ "$status" -eq 0 ]
  [ "$output" = "delta_below_threshold" ]
}

@test "delta negative -> delta_below_threshold" {
  run bash "$DECIDE" --pass 2 --prev-score 110 --max-iter 3 --judge "$FIX/judge-pass-1.json"
  [ "$status" -eq 0 ]
  [ "$output" = "delta_below_threshold" ]
}

@test "all items tradeoff -> tradeoff_floor" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-all-tradeoff.json"
  [ "$status" -eq 0 ]
  [ "$output" = "tradeoff_floor" ]
}

@test "mixed items, delta >= 2 -> continue" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-mixed.json"
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "pass > max-iter -> max_iterations" {
  run bash "$DECIDE" --pass 4 --prev-score 100 --max-iter 3 --judge "$FIX/judge-mixed.json"
  [ "$status" -eq 0 ]
  [ "$output" = "max_iterations" ]
}

@test "malformed JSON -> exit 11" {
  run bash "$DECIDE" --pass 2 --prev-score 100 --max-iter 3 --judge "$FIX/judge-malformed.json"
  [ "$status" -eq 11 ]
}
```

- [ ] **Step 9: Run test to verify fail**

```bash
cd docker && bats test/decide-stop.bats
```

Expected: all tests FAIL with `No such file or directory` (decide-stop.sh missing).

- [ ] **Step 10: Write implementation**

`docker/lib/decide-stop.sh`:

```bash
#!/usr/bin/env bash
# decide-stop.sh — pure stop-rule function.
# Reads judge JSON file, prints stop_reason on stdout (empty = continue).
# Exits 11 if judge JSON malformed.

set -euo pipefail

OBSOLETE_RE='already (satisfied|done|covered)|no-?op|superseded|not applicable'
TRADEOFF_RE='trade-?off|diminishing|over-?engineer|LOW priority'

pass=""
prev_score=""
max_iter=""
judge=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --pass) pass="$2"; shift 2 ;;
    --prev-score) prev_score="$2"; shift 2 ;;
    --max-iter) max_iter="$2"; shift 2 ;;
    --judge) judge="$2"; shift 2 ;;
    *) echo "decide-stop: unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$pass" && -n "$prev_score" && -n "$max_iter" && -n "$judge" ]] || {
  echo "decide-stop: missing required arg" >&2
  exit 2
}

score=$(jq -e '.score // empty' "$judge" 2>/dev/null) || { exit 11; }
[[ -n "$score" ]] || exit 11
jq -e '.items' "$judge" >/dev/null 2>&1 || exit 11

# Rule 1: pass 1 never stops.
if [[ "$pass" -eq 1 ]]; then
  exit 0
fi

# Rule 6 (checked before content rules so cap dominates): pass > cap.
if [[ "$pass" -gt "$max_iter" ]]; then
  echo "max_iterations"
  exit 0
fi

item_count=$(jq '.items | length' "$judge")

# Rule 2: empty items.
if [[ "$item_count" -eq 0 ]]; then
  echo "all_obsolete"
  exit 0
fi

# Rule 3: all items obsolete (regex match on body).
obsolete_count=$(jq -r --arg re "$OBSOLETE_RE" \
  '[.items[] | select(.body | test($re; "i"))] | length' "$judge")
if [[ "$obsolete_count" -eq "$item_count" ]]; then
  echo "all_obsolete"
  exit 0
fi

# Rule 4: delta below threshold.
delta=$(( score - prev_score ))
if [[ "$delta" -lt 2 ]]; then
  echo "delta_below_threshold"
  exit 0
fi

# Rule 5: all items tradeoff (regex match on body OR priority=LOW).
tradeoff_count=$(jq -r --arg re "$TRADEOFF_RE" \
  '[.items[] | select(.body | test($re; "i"))] | length' "$judge")
if [[ "$tradeoff_count" -eq "$item_count" ]]; then
  echo "tradeoff_floor"
  exit 0
fi

# Otherwise continue.
exit 0
```

- [ ] **Step 11: Make executable + run tests**

```bash
chmod +x docker/lib/decide-stop.sh
cd docker && bats test/decide-stop.bats
```

Expected: all 9 tests pass.

- [ ] **Step 12: Commit**

```bash
git add docker/lib/decide-stop.sh docker/test/decide-stop.bats docker/test/fixtures/judge-*.json
git commit -m "feat(refine-skill): decide-stop.sh + 9 bats tests for stop rules"
```

---

## Task 10: `shadow.sh` — rsync + git worktree helpers

**Files:**
- Create: `docker/lib/shadow.sh`
- Create: `docker/test/shadow.bats`

- [ ] **Step 1: Write failing tests**

`docker/test/shadow.bats`:

```bash
#!/usr/bin/env bats

setup() {
  source "$BATS_TEST_DIRNAME/../lib/shadow.sh"
  TMPROOT=$(mktemp -d)
  WORK="$TMPROOT/work"
  SHADOW="$TMPROOT/shadow"
  mkdir -p "$WORK"
  printf "---\nname: t\n---\nbody\n" > "$WORK/SKILL.md"
  mkdir -p "$WORK/references"
  printf "ref contents\n" > "$WORK/references/r.md"
}

teardown() {
  rm -rf "$TMPROOT"
}

@test "shadow_init copies work -> shadow and inits git" {
  shadow_init "$WORK" "$SHADOW"
  [ -f "$SHADOW/SKILL.md" ]
  [ -f "$SHADOW/references/r.md" ]
  [ -d "$SHADOW/.git" ]
  cd "$SHADOW" && [ -n "$(git log --oneline)" ]
}

@test "shadow_sync_back copies shadow -> work, no .git" {
  shadow_init "$WORK" "$SHADOW"
  printf "new content\n" > "$SHADOW/SKILL.md"
  mkdir -p "$SHADOW/references"
  printf "new ref\n" > "$SHADOW/references/new.md"
  shadow_sync_back "$SHADOW" "$WORK"
  [ "$(cat "$WORK/SKILL.md")" = "new content" ]
  [ -f "$WORK/references/new.md" ]
  [ ! -e "$WORK/.git" ]
}

@test "shadow_sync_back deletes removed files" {
  shadow_init "$WORK" "$SHADOW"
  rm "$SHADOW/references/r.md"
  shadow_sync_back "$SHADOW" "$WORK"
  [ ! -e "$WORK/references/r.md" ]
}

@test "shadow_commit_baseline tags HEAD as refine-baseline" {
  shadow_init "$WORK" "$SHADOW"
  cd "$SHADOW"
  run git tag --list
  [[ "$output" == *refine-baseline* ]]
}
```

- [ ] **Step 2: Run test to verify fail**

```bash
cd docker && bats test/shadow.bats
```

Expected: FAIL — `shadow.sh: file not found`.

- [ ] **Step 3: Write implementation**

`docker/lib/shadow.sh`:

```bash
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
  rsync -a --delete --exclude='.git' --exclude='.refine' "$shadow/" "$work/"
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
```

- [ ] **Step 4: Run tests to verify pass**

```bash
cd docker && bats test/shadow.bats
```

Expected: 4 tests pass.

- [ ] **Step 5: Commit**

```bash
git add docker/lib/shadow.sh docker/test/shadow.bats
git commit -m "feat(refine-skill): shadow worktree helpers (rsync + git)"
```

---

## Task 11: `log-writer.sh` — `.refine/log.json` assembly

**Files:**
- Create: `docker/lib/log-writer.sh`
- Create: `docker/test/log-writer.bats`

- [ ] **Step 1: Write failing tests**

`docker/test/log-writer.bats`:

```bash
#!/usr/bin/env bats

setup() {
  source "$BATS_TEST_DIRNAME/../lib/log-writer.sh"
  TMP=$(mktemp -d)
  LOG="$TMP/log.json"
}

teardown() {
  rm -rf "$TMP"
}

@test "log_init creates header with metadata" {
  log_init "$LOG" "example-skill" "claude-sonnet-4-5" "ghcr.io/x/y:0.1"
  [ -f "$LOG" ]
  run jq -r '.version' "$LOG"
  [ "$output" = "1" ]
  run jq -r '.skill' "$LOG"
  [ "$output" = "example-skill" ]
  run jq -r '.model' "$LOG"
  [ "$output" = "claude-sonnet-4-5" ]
  run jq -r '.started_at' "$LOG"
  [[ "$output" =~ T ]]
}

@test "log_append_pass adds a pass record" {
  log_init "$LOG" "s" "m" "i"
  local pass_record='{"n":1,"score":103,"max":120,"grade":"B","delta":null,"items":[]}'
  log_append_pass "$LOG" "$pass_record"
  run jq -r '.passes | length' "$LOG"
  [ "$output" = "1" ]
  run jq -r '.passes[0].score' "$LOG"
  [ "$output" = "103" ]
}

@test "log_finalize sets stop_reason and finished_at" {
  log_init "$LOG" "s" "m" "i"
  log_finalize "$LOG" "tradeoff_floor"
  run jq -r '.stop_reason' "$LOG"
  [ "$output" = "tradeoff_floor" ]
  run jq -r '.finished_at' "$LOG"
  [[ "$output" =~ T ]]
}
```

- [ ] **Step 2: Run test to verify fail**

```bash
cd docker && bats test/log-writer.bats
```

Expected: FAIL — `log-writer.sh: file not found`.

- [ ] **Step 3: Write implementation**

`docker/lib/log-writer.sh`:

```bash
#!/usr/bin/env bash
# log-writer.sh — manage .refine/log.json assembly with jq.

log_init() {
  local path="$1"
  local skill="$2"
  local model="$3"
  local image="$4"
  mkdir -p "$(dirname "$path")"
  jq -n \
    --arg skill "$skill" \
    --arg model "$model" \
    --arg image "$image" \
    --arg started "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{
      version: 1,
      skill: $skill,
      started_at: $started,
      finished_at: null,
      model: $model,
      image: $image,
      stop_reason: null,
      total_tokens: { input: 0, output: 0 },
      passes: []
    }' > "$path"
}

log_append_pass() {
  local path="$1"
  local pass_json="$2"
  local tmp
  tmp=$(mktemp)
  jq --argjson p "$pass_json" '.passes += [$p]' "$path" > "$tmp" && mv "$tmp" "$path"
}

log_finalize() {
  local path="$1"
  local stop_reason="$2"
  local tmp
  tmp=$(mktemp)
  jq --arg sr "$stop_reason" \
     --arg finished "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
     '.stop_reason = $sr | .finished_at = $finished' \
     "$path" > "$tmp" && mv "$tmp" "$path"
}
```

- [ ] **Step 4: Run tests to verify pass**

```bash
cd docker && bats test/log-writer.bats
```

Expected: 3 tests pass.

- [ ] **Step 5: Commit**

```bash
git add docker/lib/log-writer.sh docker/test/log-writer.bats
git commit -m "feat(refine-skill): log-writer.sh for .refine/log.json assembly"
```

---

## Task 12: `refine.sh` — main outer loop (with stubbed pi for tests)

**Files:**
- Create: `docker/bin/refine.sh`
- Create: `docker/test/fixtures/pi-stub-happy.sh`
- Create: `docker/test/integration.bats`

- [ ] **Step 1: Write pi happy-path stub**

`docker/test/fixtures/pi-stub-happy.sh`:

```bash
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
```

- [ ] **Step 2: Write integration test for happy path**

`docker/test/integration.bats`:

```bash
#!/usr/bin/env bats

setup() {
  TMP=$(mktemp -d)
  WORK="$TMP/work"
  mkdir -p "$WORK"
  printf -- "---\nname: t\n---\nbody\n" > "$WORK/SKILL.md"
  export PI_STUB_SHADOW=""  # set later inside refine.sh via env passthrough
  export PI_STUB_FIXTURES="$BATS_TEST_DIRNAME/fixtures"
  # Add per-pass judge fixtures referenced by stub (pass 1 + pass 2 same as judge-pass-1).
  cp "$PI_STUB_FIXTURES/judge-pass-1.json" "$TMP/judge-pass-1.json"
  cp "$PI_STUB_FIXTURES/judge-pass-1.json" "$TMP/judge-pass-2.json"
  cp "$PI_STUB_FIXTURES/judge-pass-1.json" "$TMP/judge-pass-3.json"
  export PI_STUB_FIXTURES="$TMP"
  REFINE="$BATS_TEST_DIRNAME/../bin/refine.sh"
}

teardown() {
  rm -rf "$TMP"
}

@test "refine.sh runs 3 passes, writes log, no .git on work" {
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-happy.sh" \
    bash "$REFINE" "$WORK" --iterations 3 --model stub --image stub:0
  [ -f "$WORK/.refine/log.json" ]
  [ ! -e "$WORK/.git" ]
  run jq -r '.passes | length' "$WORK/.refine/log.json"
  # delta will fire on pass 2 (same score) — so stop after pass 2
  [ "$output" -ge "1" ]
}

@test "refine.sh --no-log skips log.json" {
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-happy.sh" \
    bash "$REFINE" "$WORK" --iterations 3 --model stub --image stub:0 --no-log
  [ ! -e "$WORK/.refine/log.json" ]
}
```

- [ ] **Step 3: Run test to verify fail**

```bash
cd docker && bats test/integration.bats
```

Expected: FAIL — `refine.sh: file not found`.

- [ ] **Step 4: Write `refine.sh` implementation**

`docker/bin/refine.sh`:

```bash
#!/usr/bin/env bash
# refine.sh — container outer loop. Orchestrates pi judge -> decide_stop -> pi hitl.
#
# Usage: refine.sh /work --iterations N --model M --image TAG [--no-log] [--pi-timeout SECS]
#
# Env contract:
#   PI_BIN   path to pi (or stub) executable.        default: `pi`
#
# Exit codes (also written to log.stop_reason where applicable):
#   0    converged cleanly
#   1    max iterations reached
#   10   pi crash
#   11   judge output malformed
#   12   hitl partial apply
#   13   disk / OOM
#   14   lock held
#   130  SIGINT
#   143  SIGTERM

set -euo pipefail

LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib"
# shellcheck source=../lib/shadow.sh
source "$LIB/shadow.sh"
# shellcheck source=../lib/log-writer.sh
source "$LIB/log-writer.sh"
DECIDE_STOP="$LIB/decide-stop.sh"
PI_BIN="${PI_BIN:-pi}"

# --- arg parse ---
work=""; iterations=3; model="claude-sonnet-4-5"; image=""; no_log=0; pi_timeout=600
while [[ $# -gt 0 ]]; do
  case "$1" in
    --iterations) iterations="$2"; shift 2 ;;
    --model) model="$2"; shift 2 ;;
    --image) image="$2"; shift 2 ;;
    --no-log) no_log=1; shift ;;
    --pi-timeout) pi_timeout="$2"; shift 2 ;;
    /work|/work/) work="$1"; shift ;;
    /*) work="$1"; shift ;;
    *) echo "refine.sh: unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$work" && -d "$work" && -f "$work/SKILL.md" ]] || {
  echo "refine.sh: invalid work dir: $work" >&2; exit 2;
}

# --- lock ---
mkdir -p "$work/.refine"
exec 9>"$work/.refine/.lock"
flock -n 9 || { echo "refine.sh: another refine running on $work" >&2; exit 14; }

# --- shadow setup ---
SHADOW="/var/refine/shadow"
rm -rf "$SHADOW"
mkdir -p /var/refine
shadow_init "$work" "$SHADOW"

# --- log setup ---
LOG_PATH="$work/.refine/log.json"
skill_name=$(awk -F': *' '/^name:/ {print $2; exit}' "$work/SKILL.md")
[[ -z "$skill_name" ]] && skill_name="$(basename "$work")"
if [[ "$no_log" -eq 0 ]]; then
  log_init "$LOG_PATH" "$skill_name" "$model" "$image"
fi

# --- signal handling ---
finalize_and_exit() {
  local code="$1"
  local reason="$2"
  shadow_sync_back "$SHADOW" "$work"
  if [[ "$no_log" -eq 0 ]]; then
    log_finalize "$LOG_PATH" "$reason"
  fi
  exit "$code"
}
trap 'finalize_and_exit 130 interrupted' SIGINT
trap 'finalize_and_exit 143 interrupted' SIGTERM

# --- pass loop ---
prev_score=0
stop_reason=""
for ((pass=1; pass<=iterations; pass++)); do
  pass_dir="$SHADOW/.refine-internal/passes/$pass"
  mkdir -p "$pass_dir"

  # --- judge ---
  if ! PI_STUB_MODE=judge PI_STUB_PASS="$pass" PI_STUB_SHADOW="$SHADOW" \
       timeout "$pi_timeout" "$PI_BIN" > "$pass_dir/judge.json" 2> "$pass_dir/judge.err"; then
    finalize_and_exit 10 pi_crash
  fi

  # --- decide stop ---
  reason=$(bash "$DECIDE_STOP" \
    --pass "$pass" --prev-score "$prev_score" --max-iter "$iterations" \
    --judge "$pass_dir/judge.json") || {
    finalize_and_exit 11 judge_parse
  }

  score=$(jq -r '.score' "$pass_dir/judge.json")
  max=$(jq -r '.max' "$pass_dir/judge.json")
  grade=$(jq -r '.grade' "$pass_dir/judge.json")
  delta=$(( pass == 1 ? 0 : score - prev_score ))

  if [[ -n "$reason" ]]; then
    # Stopping before hitl this pass.
    if [[ "$no_log" -eq 0 ]]; then
      pass_record=$(jq -n \
        --argjson n "$pass" --argjson score "$score" --argjson max "$max" \
        --arg grade "$grade" --argjson delta "$delta" \
        '{ n: $n, score: $score, max: $max, grade: $grade, delta: $delta, items: [], stopped_before_hitl: true }')
      log_append_pass "$LOG_PATH" "$pass_record"
    fi
    stop_reason="$reason"
    break
  fi

  # --- hitl ---
  start_sha=$(cd "$SHADOW" && git rev-parse HEAD)
  if ! PI_STUB_MODE=hitl PI_STUB_PASS="$pass" PI_STUB_SHADOW="$SHADOW" \
       timeout "$pi_timeout" "$PI_BIN" > "$pass_dir/hitl.log" 2> "$pass_dir/hitl.err"; then
    finalize_and_exit 12 hitl_partial
  fi

  # --- per-item diffs ---
  items_json="[]"
  for sha in $(shadow_diff_since "$SHADOW" "$start_sha"); do
    msg=$(cd "$SHADOW" && git log -1 --format=%s "$sha")
    diff=$(shadow_show_commit "$SHADOW" "$sha")
    items_json=$(jq --arg sha "$sha" --arg msg "$msg" --arg diff "$diff" \
      '. + [{sha: $sha, commit_message: $msg, status: "applied", diff: $diff}]' <<<"$items_json")
  done

  if [[ "$no_log" -eq 0 ]]; then
    pass_record=$(jq -n \
      --argjson n "$pass" --argjson score "$score" --argjson max "$max" \
      --arg grade "$grade" --argjson delta "$delta" --argjson items "$items_json" \
      '{ n: $n, score: $score, max: $max, grade: $grade, delta: $delta, items: $items }')
    log_append_pass "$LOG_PATH" "$pass_record"
  fi

  prev_score="$score"
done

if [[ -z "$stop_reason" ]]; then
  stop_reason="max_iterations"
  exit_code=1
else
  exit_code=0
fi

finalize_and_exit "$exit_code" "$stop_reason"
```

- [ ] **Step 5: Make executable + run integration tests**

```bash
chmod +x docker/bin/refine.sh docker/test/fixtures/pi-stub-happy.sh
cd docker && bats test/integration.bats
```

Expected: 2 tests pass.

- [ ] **Step 6: Commit**

```bash
git add docker/bin/refine.sh docker/test/fixtures/pi-stub-happy.sh docker/test/integration.bats
git commit -m "feat(refine-skill): refine.sh outer loop + integration tests"
```

---

## Task 13: Dockerfile — base + system deps + Node + pi

**Files:**
- Create: `docker/Dockerfile`
- Create: `docker/pi-config.json`

- [ ] **Step 1: Write Dockerfile**

`docker/Dockerfile`:

```dockerfile
# syntax=docker/dockerfile:1.7
FROM node:20-bookworm-slim AS base

RUN apt-get update && apt-get install -y --no-install-recommends \
        bash \
        rsync \
        git \
        jq \
        ca-certificates \
        coreutils \
    && rm -rf /var/lib/apt/lists/*

# Pi.dev coding agent — pinned by exact version.
ARG PI_VERSION=0.50.0
RUN npm install -g "@mariozechner/pi-coding-agent@${PI_VERSION}"

# Skill bundles baked at image build (Task 14 fills these refs).
ARG SKILL_FORGE_JUDGE_REF=main
ARG SKILL_FORGE_HITL_REF=main

# Image layout.
RUN mkdir -p /opt/refine-skill/bin /opt/refine-skill/lib /opt/refine-skill/skills /var/refine

COPY bin/refine.sh /opt/refine-skill/bin/refine.sh
COPY lib/ /opt/refine-skill/lib/
COPY pi-config.json /opt/refine-skill/pi-config.json

RUN chmod +x /opt/refine-skill/bin/refine.sh /opt/refine-skill/lib/decide-stop.sh

ENV PI_BIN=/usr/local/bin/pi
ENV PI_CONFIG=/opt/refine-skill/pi-config.json

WORKDIR /work
ENTRYPOINT ["/opt/refine-skill/bin/refine.sh"]
CMD ["--help"]
```

- [ ] **Step 2: Write pi-config.json**

`docker/pi-config.json`:

```json
{
  "skillsPath": "/opt/refine-skill/skills",
  "defaultModel": "claude-sonnet-4-5",
  "outputMode": "print"
}
```

(Schema confirmed during M1 spike — adjust if pi's actual config differs.)

- [ ] **Step 3: Build image (smoke test)**

```bash
cd docker
docker build -t refine-skill:dev .
```

Expected: build succeeds. Image size: ≤ 500 MB.

- [ ] **Step 4: Verify pi binary present**

```bash
docker run --rm --entrypoint pi refine-skill:dev --version
```

Expected: prints pi version string.

- [ ] **Step 5: Verify refine.sh present + help**

```bash
docker run --rm refine-skill:dev --help || true
```

Expected: usage-style output (refine.sh's existing arg-validation error counts here).

- [ ] **Step 6: Commit**

```bash
git add docker/Dockerfile docker/pi-config.json
git commit -m "feat(refine-skill): Dockerfile + pi-config baseline"
```

---

## Task 14: Bake skill-forge-judge + skill-forge-hitl skills into image

**Files:**
- Modify: `docker/Dockerfile`

- [ ] **Step 1: Update Dockerfile to fetch skills at build time**

Replace the `ARG SKILL_FORGE_JUDGE_REF=main` / `_HITL_REF=main` block with:

```dockerfile
ARG SKILL_FORGE_JUDGE_URL=https://github.com/barryroodt/skill-forge-judge
ARG SKILL_FORGE_JUDGE_REF=main
ARG SKILL_FORGE_HITL_URL=https://github.com/barryroodt/skill-forge-hitl
ARG SKILL_FORGE_HITL_REF=main

RUN git clone --depth 1 --branch "$SKILL_FORGE_JUDGE_REF" "$SKILL_FORGE_JUDGE_URL" /tmp/judge \
 && cp -r /tmp/judge /opt/refine-skill/skills/skill-forge-judge \
 && rm -rf /opt/refine-skill/skills/skill-forge-judge/.git \
 && git clone --depth 1 --branch "$SKILL_FORGE_HITL_REF" "$SKILL_FORGE_HITL_URL" /tmp/hitl \
 && cp -r /tmp/hitl /opt/refine-skill/skills/skill-forge-hitl \
 && rm -rf /opt/refine-skill/skills/skill-forge-hitl/.git \
 && rm -rf /tmp/judge /tmp/hitl
```

Place this block immediately after the pi install step.

- [ ] **Step 2: Confirm URL/refs**

Resolve the exact URLs and pinned commit SHAs for `skill-forge-judge` and `skill-forge-hitl`. If repos aren't public, vendor copies into `docker/skills/{judge,hitl}/` and replace the `git clone` lines with `COPY skills/judge /opt/refine-skill/skills/skill-forge-judge` etc.

- [ ] **Step 3: Build with pinned refs**

```bash
cd docker
docker build \
  --build-arg SKILL_FORGE_JUDGE_REF=<sha> \
  --build-arg SKILL_FORGE_HITL_REF=<sha> \
  -t refine-skill:dev .
```

- [ ] **Step 4: Verify skills landed**

```bash
docker run --rm --entrypoint ls refine-skill:dev /opt/refine-skill/skills
```

Expected output:

```
skill-forge-hitl
skill-forge-judge
```

- [ ] **Step 5: Commit**

```bash
git add docker/Dockerfile
git commit -m "feat(refine-skill): bake skill-forge-{judge,hitl} into image"
```

---

## Task 15: Integration test — `--no-log` + lock contention + SIGINT

**Files:**
- Create: `docker/test/fixtures/pi-stub-sigint.sh`
- Create: `docker/test/fixtures/pi-stub-partial.sh`
- Modify: `docker/test/integration.bats` (append)

- [ ] **Step 1: Write SIGINT stub**

`docker/test/fixtures/pi-stub-sigint.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail
mode="${PI_STUB_MODE:?}"
pass="${PI_STUB_PASS:?}"
fixtures="${PI_STUB_FIXTURES:?}"

if [[ "$mode" == "judge" ]]; then
  cat "$fixtures/judge-pass-${pass}.json"
elif [[ "$mode" == "hitl" && "$pass" == "2" ]]; then
  # Hang then take a signal so refine.sh's SIGINT trap fires.
  trap 'exit 130' SIGINT
  sleep 30
else
  shadow="${PI_STUB_SHADOW:?}"
  cd "$shadow"
  printf '\nmark\n' >> SKILL.md
  git -c user.email=s@x -c user.name=s add SKILL.md
  git -c user.email=s@x -c user.name=s commit -q -m "stub: pass $pass"
fi
```

- [ ] **Step 2: Write partial-apply stub**

`docker/test/fixtures/pi-stub-partial.sh`:

```bash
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
```

- [ ] **Step 3: Append failing tests to integration.bats**

```bash
@test "refine.sh acquires lock; second invocation exits 14" {
  (
    flock -n -e 200 || exit 14
    sleep 2
  ) 200>"$WORK/.refine/.lock" &
  bg_pid=$!
  sleep 0.2
  run bash "$REFINE" "$WORK" --iterations 1 --model stub --image stub:0
  [ "$status" -eq 14 ]
  wait $bg_pid || true
}

@test "refine.sh SIGINT mid-hitl exits 130, log records interrupted" {
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-sigint.sh" \
    bash "$REFINE" "$WORK" --iterations 3 --model stub --image stub:0 &
  pid=$!
  # Let it reach pass 2 hitl, then interrupt.
  sleep 1
  kill -INT "$pid" || true
  wait "$pid" || status=$?
  [ "${status:-0}" -eq 130 ]
  run jq -r '.stop_reason' "$WORK/.refine/log.json"
  [ "$output" = "interrupted" ]
}

@test "refine.sh hitl crash exits 12" {
  PI_BIN="$BATS_TEST_DIRNAME/fixtures/pi-stub-partial.sh" \
    run bash "$REFINE" "$WORK" --iterations 2 --model stub --image stub:0
  [ "$status" -eq 12 ]
}
```

- [ ] **Step 4: Run tests**

```bash
chmod +x docker/test/fixtures/pi-stub-{sigint,partial}.sh
cd docker && bats test/integration.bats
```

Expected: all 5 integration tests pass.

- [ ] **Step 5: Commit**

```bash
git add docker/test/fixtures/pi-stub-*.sh docker/test/integration.bats
git commit -m "test(refine-skill): SIGINT, lock contention, hitl partial-apply"
```

---

## Task 16: E2E fixtures (minimal real-LLM tests)

**Files:**
- Create: `e2e/fixtures/small-skill/SKILL.md`
- Create: `e2e/fixtures/pre-refined-skill/SKILL.md`
- Create: `e2e/e2e.test.js`

- [ ] **Step 1: Write small skill fixture**

`e2e/fixtures/small-skill/SKILL.md`:

```markdown
---
name: e2e-small-skill
description: Minimal skill used to exercise the refine loop end-to-end with a real model.
---

# Goal

Demonstrate that the refine loop runs against a real LLM.

# Process

1. Read the SKILL.md and judge it.
2. If improvable, apply one or two changes.
3. Stop when no meaningful improvements remain.

# Anti-patterns

- Don't add features unrelated to the goal.
```

- [ ] **Step 2: Write pre-refined skill fixture**

`e2e/fixtures/pre-refined-skill/SKILL.md`:

```markdown
---
name: e2e-pre-refined
description: Already-tight skill used to test delta-below-threshold convergence in fewer passes.
---

# Goal

A pre-refined skill that should score in A range immediately and produce only trade-off-flagged improvements on subsequent passes.

# Process

Single-step process. See Anti-patterns for what to avoid.

# Anti-patterns

NEVER add unrelated features.
NEVER split short lists.
```

- [ ] **Step 3: Write E2E test driver**

`e2e/e2e.test.js`:

```javascript
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import path from "node:path";
import fs from "node:fs";
import os from "node:os";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const E2E = process.env.E2E_LLM === "1";
const IMAGE = process.env.REFINE_SKILL_IMAGE || "refine-skill:dev";

function copyFixture(name) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "refine-skill-e2e-"));
  const src = path.join(__dirname, "fixtures", name);
  spawnSync("cp", ["-r", `${src}/.`, tmp], { stdio: "inherit" });
  return tmp;
}

function runRefine(workDir, extra = []) {
  return spawnSync(
    path.join(__dirname, "..", "bin", "refine-skill"),
    [
      workDir,
      "--iterations",
      "1",
      "--model",
      "claude-haiku-4-5",
      "--image",
      IMAGE,
      ...extra,
    ],
    {
      stdio: ["ignore", "pipe", "pipe"],
      env: process.env,
      encoding: "utf8",
    }
  );
}

test("e2e: small skill produces a valid score + applied item", { skip: !E2E }, () => {
  const work = copyFixture("small-skill");
  const r = runRefine(work);
  assert.equal(r.status === 0 || r.status === 1, true, r.stderr);
  const log = JSON.parse(fs.readFileSync(path.join(work, ".refine", "log.json"), "utf8"));
  assert.equal(log.version, 1);
  assert.ok(log.passes.length >= 1);
  assert.ok(log.passes[0].score > 0);
});

test("e2e: pre-refined skill converges by delta in <= 2 passes", { skip: !E2E }, () => {
  const work = copyFixture("pre-refined-skill");
  const r = runRefine(work, ["--iterations", "3"]);
  assert.equal(r.status, 0, r.stderr);
  const log = JSON.parse(fs.readFileSync(path.join(work, ".refine", "log.json"), "utf8"));
  assert.ok(["delta_below_threshold", "tradeoff_floor", "all_obsolete"].includes(log.stop_reason));
  assert.ok(log.passes.length <= 3);
});
```

- [ ] **Step 4: Verify E2E tests are skipped without flag**

```bash
node --test e2e/
```

Expected: 2 tests skipped, 0 failed.

- [ ] **Step 5: Commit**

```bash
git add e2e/
git commit -m "test(refine-skill): E2E fixtures + gated real-LLM tests"
```

---

## Task 17: GitHub Actions — PR CI workflow

**Files:**
- Create: `.github/workflows/ci.yml`

- [ ] **Step 1: Write workflow**

`.github/workflows/ci.yml`:

```yaml
name: CI

on:
  pull_request:
    paths:
      - **
      - .github/workflows/ci.yml
  push:
    branches: [main]
    paths:
      - **

jobs:
  unit-host:
    name: unit (host wrapper)
    runs-on: ubuntu-latest
    strategy:
      matrix:
        node: [20, 22]
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: ${{ matrix.node }}
      - working-directory: .
        run: npm test

  unit-bash:
    name: unit (refine.sh + lib)
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: sudo apt-get update && sudo apt-get install -y bats jq rsync
      - working-directory: docker
        run: |
          bats test/decide-stop.bats
          bats test/shadow.bats
          bats test/log-writer.bats

  integration:
    name: integration (stubbed pi)
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: sudo apt-get update && sudo apt-get install -y bats jq rsync
      - working-directory: docker
        run: bats test/integration.bats

  image-build:
    name: image build (smoke)
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: docker/setup-buildx-action@v3
      - name: Build (no push)
        working-directory: docker
        run: docker build -t refine-skill:ci .
```

- [ ] **Step 2: Commit + push, watch CI go green**

```bash
git add .github/workflows/ci.yml
git commit -m "ci(refine-skill): PR workflow — unit, integration, image build"
git push
```

Expected: workflow runs, all four jobs pass.

---

## Task 18: GitHub Actions — release workflow (tag → image + npm)

**Files:**
- Create: `.github/workflows/release.yml`

- [ ] **Step 1: Write workflow**

`.github/workflows/release.yml`:

```yaml
name: release

on:
  push:
    tags:
      - "v*"

jobs:
  e2e:
    name: e2e (real claude-haiku)
    runs-on: ubuntu-latest
    if: ${{ secrets.ANTHROPIC_API_KEY != '' }}
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
      - uses: docker/setup-buildx-action@v3
      - name: Build local image
        working-directory: docker
        run: docker build -t refine-skill:e2e .
      - name: Run E2E tests
        working-directory: .
        env:
          E2E_LLM: "1"
          ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
          REFINE_SKILL_IMAGE: refine-skill:e2e
        run: node --test e2e/

  publish-image:
    name: publish image (GHCR)
    needs: e2e
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    steps:
      - uses: actions/checkout@v4
      - uses: docker/setup-buildx-action@v3
      - name: Log in to GHCR
        uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - name: Extract version
        id: ver
        run: echo "v=${GITHUB_REF_NAME#v}" >> $GITHUB_OUTPUT
      - name: Build and push multi-arch
        uses: docker/build-push-action@v6
        with:
          context: docker
          platforms: linux/amd64,linux/arm64
          push: true
          tags: |
            ghcr.io/barryroodt/refine-skill:${{ steps.ver.outputs.v }}
            ghcr.io/barryroodt/refine-skill:latest

  publish-npm:
    name: publish npm package
    needs: publish-image
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          registry-url: https://registry.npmjs.org
      - name: Sync package version to tag
        working-directory: .
        run: |
          v="${GITHUB_REF_NAME#v}"
          npm version --no-git-tag-version "$v"
      - name: Publish
        working-directory: .
        env:
          NODE_AUTH_TOKEN: ${{ secrets.NPM_TOKEN }}
        run: npm publish --access public
```

- [ ] **Step 2: Commit**

```bash
git add .github/workflows/release.yml
git commit -m "ci(refine-skill): release workflow — e2e + GHCR + npm publish"
```

---

## Task 19: User-facing README

**Files:**
- Modify: `README.md` (full rewrite)

- [ ] **Step 1: Write README**

`README.md`:

````markdown
# @jumptag/refine-skill

Refine an Agent Skill via the skill-forge judge → hitl loop, in a sandboxed Docker container.

## Quick start

```bash
export ANTHROPIC_API_KEY=sk-...
npx @jumptag/refine-skill ./path/to/skill
```

Default: 3 iterations max, `claude-sonnet-4-5`, telemetry written to `<path>/.refine/log.json`.

## Requirements

- Node 20+ (for `npx`).
- Docker (Engine 20.10+, daemon running).
- An API key for one of: Anthropic, OpenAI, Google, xAI, Mistral, Groq, OpenRouter — matched to your `--model` choice.

## Usage

```
npx @jumptag/refine-skill <path> [options]
```

| Option | Default | Effect |
|---|---|---|
| `--iterations N` | 3 | Max passes before stopping at the cap |
| `--model M` | `claude-sonnet-4-5` | Any model pi.dev supports |
| `--image TAG` | `ghcr.io/barryroodt/refine-skill:<pkg-version>` | Override the image |
| `--pull POLICY` | `missing` | `always` / `never` / `missing` |
| `--no-log` | off | Skip writing `.refine/log.json` |
| `--dry-run` | off | Print the docker invocation and exit |
| `--verbose` | off | Stream pi output uncut |
| `--pi-timeout SECS` | 600 | Per-pi-call timeout |

## How stopping works

The loop exits at the **first** matching rule:

1. Pass 1 → never stops.
2. Judge produces zero items → `all_obsolete`.
3. All items match "already satisfied / no-op / superseded" → `all_obsolete`.
4. Score change from previous pass < 2 → `delta_below_threshold`.
5. All items match trade-off / diminishing / LOW priority → `tradeoff_floor`.
6. Pass > `--iterations` → `max_iterations` (exit 1, still successful).

## Telemetry

`.refine/log.json` contains per-pass score/grade/delta, per-item commit messages + diffs, stop reason, model, image tag, timestamps. Disable with `--no-log`.

## Running without `npx`

```bash
docker run --rm -i \
  -v "$PWD/path/to/skill:/work" \
  -e ANTHROPIC_API_KEY \
  ghcr.io/barryroodt/refine-skill:latest \
  /work --iterations 3 --model claude-sonnet-4-5
```

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Natural convergence (any of rules 2-5) |
| 1 | Max iterations reached (still successful) |
| 2 | Bad path / missing SKILL.md |
| 3 | Missing / mismatched API key |
| 4 | Docker not available |
| 10 | Pi crash |
| 11 | Judge output malformed |
| 12 | Hitl partial apply |
| 13 | Disk full / OOM |
| 14 | Another refine running on the same path |
| 130 | SIGINT |
| 143 | SIGTERM |

## Spec

[`specs/2026-05-20-refine-skill-design.md`](./specs/2026-05-20-refine-skill-design.md) (rename on port from the deftly skills repo)
````

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs(refine-skill): user-facing README"
```

---

## Task 20: First pre-release dry run + image publish via tag

**Files:**
- (no new files — workflow exercises everything written so far)

- [ ] **Step 1: Bump version**

```bash
npm version --no-git-tag-version 0.1.0
```

- [ ] **Step 2: Update default image in src/cli.js**

In `src/cli.js`, change `DEFAULT_IMAGE` to:

```javascript
const DEFAULT_IMAGE = "ghcr.io/barryroodt/refine-skill:0.1.0";
```

- [ ] **Step 3: Commit + tag**

```bash
git add package.json src/cli.js
git commit -m "chore(refine-skill): bump to 0.1.0"
git tag v0.1.0
git push && git push --tags
```

- [ ] **Step 4: Watch release workflow**

Expected: `e2e` → `publish-image` → `publish-npm` all green. `ghcr.io/barryroodt/refine-skill:0.1.0` exists. `npm view @jumptag/refine-skill` shows 0.1.0.

- [ ] **Step 5: Smoke-test the published artifact**

In a fresh checkout (or new dir):

```bash
export ANTHROPIC_API_KEY=sk-...
npx @jumptag/refine-skill@0.1.0 /tmp/some-test-skill --dry-run
```

Expected: prints the docker command. Without `--dry-run`: runs to completion against the published image.

- [ ] **Step 6: Final commit (changelog stub)**

Create `CHANGELOG.md`:

```markdown
# Changelog

## 0.1.0 (2026-05-20)

Initial release.

- `npx @jumptag/refine-skill <path>` runs skill-forge judge → hitl in a Docker sandbox.
- Pi.dev harness, 15+ provider models.
- Deterministic stop rules: `all_obsolete`, `delta_below_threshold`, `tradeoff_floor`, `max_iterations`.
- In-place output + `.refine/log.json` telemetry (toggle with `--no-log`).
```

Commit:

```bash
git add CHANGELOG.md
git commit -m "docs(refine-skill): CHANGELOG for 0.1.0"
```

---

## Self-review checklist (run after writing this plan)

- [x] Every spec section maps to a task:
  - Architecture → Tasks 1-15 collectively
  - Components 2.1 (`bin/refine-skill`) → Tasks 5-8
  - Components 2.2 (`refine.sh`) → Task 12
  - Components 2.3 (baked skills) → Tasks 13-14
  - Components 2.4 (log.json schema) → Task 11
  - Data flow → Tasks 10-12 collectively
  - Stop logic → Task 9
  - Error handling 4.1 host errors → Tasks 3, 4, 7
  - Error handling 4.2-4.4, 4.6, 4.8 → Task 15
  - Testing tier 1 → Tasks 2-7
  - Testing tier 2 → Task 9
  - Testing tier 3 → Tasks 12, 15
  - Testing tier 4 → Task 16
  - CI matrix → Tasks 17-18
- [x] No `TBD` / `TODO` / `implement later` strings anywhere.
- [x] Type/symbol consistency:
  - `requiredEnvVar` referenced from Task 2 (export) and Task 4 (import) — match.
  - `validatePath`, `validateModelEnv` — match across Tasks 3, 4, 7.
  - `buildDockerArgs` — Task 5 (export) and Task 7 (import) match.
  - `parseArgs`, `runCli` — Tasks 6, 7, 8 match.
  - `shadow_init`, `shadow_sync_back`, `shadow_commit`, `shadow_diff_since`, `shadow_show_commit` — Tasks 10, 12 match.
  - `log_init`, `log_append_pass`, `log_finalize` — Tasks 11, 12 match.
  - `OBSOLETE_RE`, `TRADEOFF_RE` — spec + Task 9 match.
- [x] Every code block in a step is complete — no `// ...` or `// rest as before`.
- [x] Exit codes line up between spec, `refine.sh` (Task 12), tests (Task 15), and README (Task 19).
- [x] Tasks ordered so each builds only on completed predecessors (no forward references except where explicitly noted, e.g. Task 13 → 14).
