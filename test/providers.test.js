import { test } from "node:test";
import assert from "node:assert/strict";
import { requiredEnvVar, providerName, defaultPiTimeout } from "../src/providers.js";

test("claude-* models require ANTHROPIC_API_KEY", () => {
  assert.equal(requiredEnvVar("claude-sonnet-4-5"), "ANTHROPIC_API_KEY");
  assert.equal(requiredEnvVar("claude-haiku-4-5"), "ANTHROPIC_API_KEY");
});

test("gpt-* and o-series models require OPENAI_API_KEY", () => {
  assert.equal(requiredEnvVar("gpt-5"), "OPENAI_API_KEY");
  assert.equal(requiredEnvVar("o1-preview"), "OPENAI_API_KEY");
  assert.equal(requiredEnvVar("o3-mini"), "OPENAI_API_KEY");
});

test("gemini-* models require GEMINI_API_KEY (pi's env-var name, not GOOGLE_API_KEY)", () => {
  assert.equal(requiredEnvVar("gemini-2.5-pro"), "GEMINI_API_KEY");
});

test("providerName maps model prefix to pi --provider value", () => {
  assert.equal(providerName("claude-sonnet-4-5"), "anthropic");
  assert.equal(providerName("gpt-5"), "openai");
  assert.equal(providerName("o3-mini"), "openai");
  assert.equal(providerName("gemini-2.5-pro"), "google");
  assert.equal(providerName("grok-4"), "xai");
  assert.equal(providerName("mistral-large-2"), "mistral");
  assert.equal(providerName("groq/llama-3.3-70b"), "groq");
  assert.equal(providerName("ollama/gemma3"), "ollama");
  assert.equal(providerName("local/whatever"), "local");
  assert.equal(providerName("madeup-xyz"), null);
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

test("defaultPiTimeout gives opus/fable-class models 1800s, others 600s", () => {
  assert.equal(defaultPiTimeout("claude-opus-4-8"), 1800);
  assert.equal(defaultPiTimeout("claude-fable-5"), 1800);
  assert.equal(defaultPiTimeout("claude-sonnet-4-5"), 600);
  assert.equal(defaultPiTimeout("claude-haiku-4-5"), 600);
  assert.equal(defaultPiTimeout("gpt-5"), 600);
});
