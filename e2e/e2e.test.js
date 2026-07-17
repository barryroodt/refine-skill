import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import path from "node:path";
import fs from "node:fs";
import os from "node:os";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.join(__dirname, "..");
const IMAGE = process.env.REFINE_SKILL_IMAGE || "refine-skill:dev";

// Deterministic image smoke tests. They confirm the container builds/starts,
// pi is installed with the model catalog wired, and the shadow/git
// orchestration runs end-to-end over a *stubbed* pi. Deliberately no real LLM
// call — that is slow and flaky, and convergence behaviour is already covered
// deterministically by the stubbed integration + unit suites. Because nothing
// hits a provider, no API-key secret is required.
//
// Gated behind E2E_SMOKE so `npm test` (unit) never shells into docker.
const SMOKE = process.env.E2E_SMOKE === "1";

function docker(args) {
  return spawnSync("docker", args, { encoding: "utf8" });
}

test("image: pi starts and reports the model catalog as ready", { skip: !SMOKE }, () => {
  // `pi --list-models` prints a provider's models only when its credential env
  // var is present; a non-validating placeholder is enough to confirm the
  // plumbing + bundled catalog without a real API call.
  const key = process.env.ANTHROPIC_API_KEY || "sk-ant-smoke-placeholder";
  const r = docker([
    "run",
    "--rm",
    "--entrypoint",
    "pi",
    "-e",
    `ANTHROPIC_API_KEY=${key}`,
    IMAGE,
    "--list-models",
  ]);
  assert.equal(r.status, 0, r.stderr);
  assert.match(r.stdout, /claude-sonnet-4-5/, "harness default model must be available");
  assert.match(r.stdout, /claude-haiku-4-5/, "recommended model must be available");
});

test("image: shadow/git orchestration runs end-to-end over a stubbed pi", { skip: !SMOKE }, () => {
  const work = fs.mkdtempSync(path.join(os.tmpdir(), "refine-skill-smoke-"));
  fs.writeFileSync(path.join(work, "SKILL.md"), "---\nname: smoke\n---\nbody\n");
  const fixtures = path.join(REPO, "docker", "test", "fixtures");
  const r = docker([
    "run",
    "--rm",
    "-v",
    `${work}:/work`,
    "-v",
    `${fixtures}:/stub:ro`,
    "-e",
    "REFINE_USE_STUB=1",
    "-e",
    "PI_BIN=/stub/pi-stub-happy.sh",
    "-e",
    "PI_STUB_FIXTURES=/stub",
    IMAGE,
    "/work",
    "--iterations",
    "1",
    "--model",
    "stub",
  ]);
  // 0 = converged, 1 = max iterations reached; both mean the loop ran cleanly.
  // Anything else (e.g. git "dubious ownership" in the shadow worktree) fails.
  assert.equal(r.status === 0 || r.status === 1, true, r.stdout + r.stderr);
  const log = JSON.parse(fs.readFileSync(path.join(work, ".refine", "log.json"), "utf8"));
  assert.equal(log.version, 1);
  assert.ok(log.passes.length >= 1, "at least one pass recorded");
  fs.rmSync(work, { recursive: true, force: true });
});
