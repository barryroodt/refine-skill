// Braintrust eval harness for refine-skill.
//
// Run:
//   cd evals && npm install
//   export BRAINTRUST_API_KEY=...
//   export ANTHROPIC_API_KEY=... # or whichever provider matches REFINE_EVAL_MODEL
//   npm run eval
//
// Knobs (env):
//   REFINE_EVAL_MODEL       pi model id (default: claude-haiku-4-5)
//   REFINE_EVAL_ITERATIONS  max passes per run (default: 3)
//   REFINE_EVAL_IMAGE       docker image override (default: refine-skill:dev)
//   REFINE_EVAL_FIXTURES    comma-separated subset of fixture dir names
//   REFINE_EVAL_DRYRUN      "1" → skip Braintrust, print task results to stdout
//   REFINE_EVAL_PROJECT     Braintrust project name (default: refine-skill)

import { Eval } from "braintrust";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, readdirSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..");
const FIXTURE_ROOT = path.join(REPO_ROOT, "e2e", "fixtures");
const BIN = path.join(REPO_ROOT, "bin", "refine-skill");

const MODEL = process.env.REFINE_EVAL_MODEL || "claude-haiku-4-5";
const ITERATIONS = Number(process.env.REFINE_EVAL_ITERATIONS || 3);
const IMAGE = process.env.REFINE_EVAL_IMAGE || "refine-skill:dev";
const FIXTURE_FILTER = (process.env.REFINE_EVAL_FIXTURES || "")
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean);

function listFixtures() {
  const all = readdirSync(FIXTURE_ROOT).filter((n) =>
    statSync(path.join(FIXTURE_ROOT, n)).isDirectory()
  );
  return FIXTURE_FILTER.length
    ? all.filter((n) => FIXTURE_FILTER.includes(n))
    : all;
}

function copyFixture(name) {
  const dst = mkdtempSync(path.join(tmpdir(), `refine-eval-${name}-`));
  const src = path.join(FIXTURE_ROOT, name);
  const r = spawnSync("cp", ["-r", `${src}/.`, dst]);
  if (r.status !== 0) throw new Error(`cp failed for ${name}: ${r.stderr}`);
  return dst;
}

function runRefine(workDir) {
  return spawnSync(
    BIN,
    [
      workDir,
      "--iterations",
      String(ITERATIONS),
      "--model",
      MODEL,
      "--image",
      IMAGE,
    ],
    { stdio: ["ignore", "pipe", "pipe"], env: process.env, encoding: "utf8" }
  );
}

function readLog(workDir) {
  const logPath = path.join(workDir, ".refine", "log.json");
  return JSON.parse(readFileSync(logPath, "utf8"));
}

const dataset = () =>
  listFixtures().map((name) => ({
    input: { fixture: name },
    metadata: { fixture: name, model: MODEL, iterations: ITERATIONS },
  }));

async function task(input) {
  const work = copyFixture(input.fixture);
  const started = Date.now();
  const result = runRefine(work);
  const elapsed_ms = Date.now() - started;
  let log = null;
  let log_error = null;
  try {
    log = readLog(work);
  } catch (e) {
    log_error = String(e.message ?? e);
  }
  return {
    fixture: input.fixture,
    exit_code: result.status,
    elapsed_ms,
    stderr_tail: (result.stderr || "").split("\n").slice(-40).join("\n"),
    log,
    log_error,
  };
}

// Scorers — every scorer returns 0..1 (Braintrust convention).
// Each receives ({output, expected, input, metadata}).

const scoreLift = ({ output }) => {
  const log = output?.log;
  if (!log || !Array.isArray(log.passes) || log.passes.length === 0) {
    return { name: "score_lift", score: 0 };
  }
  const first = log.passes[0]?.score ?? 0;
  const last = log.passes.at(-1)?.score ?? 0;
  const max = log.passes[0]?.max ?? 100;
  // Normalize lift to fraction of remaining headroom from pass-1 score.
  const headroom = Math.max(1, max - first);
  const lift = Math.max(0, last - first) / headroom;
  return { name: "score_lift", score: Math.min(1, lift) };
};

const converged = ({ output }) => {
  const log = output?.log;
  if (!log) return { name: "converged", score: 0 };
  const ok =
    log.stop_reason &&
    log.stop_reason !== "max_iterations" &&
    log.stop_reason !== null;
  return { name: "converged", score: ok ? 1 : 0 };
};

const applyRate = ({ output }) => {
  const log = output?.log;
  if (!log) return { name: "apply_rate", score: 0 };
  let proposed = 0;
  let applied = 0;
  for (const p of log.passes ?? []) {
    for (const it of p.items ?? []) {
      proposed += 1;
      if (it.status === "applied") applied += 1;
    }
  }
  if (proposed === 0) return { name: "apply_rate", score: 1 }; // nothing to apply = vacuously ok
  return { name: "apply_rate", score: applied / proposed };
};

const efficiency = ({ output }) => {
  // Lift per pass — penalize burning iterations for small gains.
  const log = output?.log;
  if (!log || !log.passes?.length) return { name: "efficiency", score: 0 };
  const first = log.passes[0]?.score ?? 0;
  const last = log.passes.at(-1)?.score ?? 0;
  const max = log.passes[0]?.max ?? 100;
  const headroom = Math.max(1, max - first);
  const lift = Math.max(0, last - first) / headroom;
  return { name: "efficiency", score: Math.min(1, lift / log.passes.length) };
};

const ranCleanly = ({ output }) => {
  // exit 0 = natural convergence, 1 = max-iter (still a valid run).
  // Any other code = crash / config error.
  const ok =
    output && (output.exit_code === 0 || output.exit_code === 1) && !output.log_error;
  return { name: "ran_cleanly", score: ok ? 1 : 0 };
};

const scorers = [scoreLift, converged, applyRate, efficiency, ranCleanly];

if (process.env.REFINE_EVAL_DRYRUN === "1") {
  // Skip Braintrust — useful to validate task wiring without an API key.
  const rows = dataset();
  for (const row of rows) {
    const output = await task(row.input);
    const scores = Object.fromEntries(
      scorers.map((fn) => {
        const { name, score } = fn({ output, input: row.input });
        return [name, score];
      })
    );
    console.log(JSON.stringify({ input: row.input, scores, exit_code: output.exit_code }, null, 2));
  }
} else {
  Eval(process.env.REFINE_EVAL_PROJECT || "refine-skill", {
    data: dataset,
    task,
    scores: scorers,
    metadata: { model: MODEL, iterations: ITERATIONS, image: IMAGE },
  });
}
