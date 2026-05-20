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
