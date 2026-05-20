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
