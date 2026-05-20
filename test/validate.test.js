import { test } from "node:test";
import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { validatePath, validateModelEnv } from "../src/validate.js";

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
  assert.match(result.error, /ANTHROPIC_OAUTH_TOKEN/);
  assert.match(result.error, /claude-/);
});

test("validateModelEnv passes when ANTHROPIC_OAUTH_TOKEN present (no API key)", () => {
  const result = validateModelEnv("claude-sonnet-4-5", {
    ANTHROPIC_OAUTH_TOKEN: "oat-...",
  });
  assert.equal(result.ok, true);
  assert.ok(result.envVarsToForward.includes("ANTHROPIC_OAUTH_TOKEN"));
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
