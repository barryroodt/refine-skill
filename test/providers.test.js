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
