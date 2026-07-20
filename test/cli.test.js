import { test } from "node:test";
import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs, runCli } from "../src/cli.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const VALID = path.join(__dirname, "fixtures", "valid-skill");
const NO_SKILL = path.join(__dirname, "fixtures", "no-skill");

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
  assert.equal(r.opts.piTimeout, null);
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

test("runCli resolves default --pi-timeout 600 for non-large models", async () => {
  const lines = [];
  const code = await runCli([VALID, "--model", "claude-sonnet-4-5", "--dry-run"], {
    env: { ANTHROPIC_API_KEY: "sk-test" },
    log: (l) => lines.push(l),
    err: () => {},
    spawn: () => assert.fail("spawn should not be called in dry-run"),
  });
  assert.equal(code, 0);
  assert.match(lines.join("\n"), /--pi-timeout 600\b/);
});

test("runCli auto-scales --pi-timeout to 1800 for opus-class models", async () => {
  const lines = [];
  const code = await runCli([VALID, "--model", "claude-opus-4-8", "--dry-run"], {
    env: { ANTHROPIC_API_KEY: "sk-test" },
    log: (l) => lines.push(l),
    err: () => {},
    spawn: () => assert.fail("spawn should not be called in dry-run"),
  });
  assert.equal(code, 0);
  assert.match(lines.join("\n"), /--pi-timeout 1800\b/);
});

test("runCli honours an explicit --pi-timeout over the tier default", async () => {
  const lines = [];
  const code = await runCli([VALID, "--model", "claude-opus-4-8", "--pi-timeout", "900", "--dry-run"], {
    env: { ANTHROPIC_API_KEY: "sk-test" },
    log: (l) => lines.push(l),
    err: () => {},
    spawn: () => assert.fail("spawn should not be called in dry-run"),
  });
  assert.equal(code, 0);
  assert.match(lines.join("\n"), /--pi-timeout 900\b/);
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
