import fs from "node:fs";
import path from "node:path";
import { requiredEnvVars } from "./providers.js";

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

const KNOWN_PROVIDER_KEYS = [
  "ANTHROPIC_API_KEY",
  "ANTHROPIC_OAUTH_TOKEN",
  "OPENAI_API_KEY",
  "GEMINI_API_KEY",
  "XAI_API_KEY",
  "MISTRAL_API_KEY",
  "GROQ_API_KEY",
  "CEREBRAS_API_KEY",
  "OPENROUTER_API_KEY",
  "ZAI_API_KEY",
  "MINIMAX_API_KEY",
  "AI_GATEWAY_API_KEY",
];

export function validateModelEnv(model, env) {
  const required = requiredEnvVars(model);
  if (required.length > 0 && !required.some((v) => env[v])) {
    const list = required.join(" or ");
    return {
      ok: false,
      code: 3,
      error: `--model ${model} requires ${list} in environment`,
    };
  }
  const envVarsToForward = KNOWN_PROVIDER_KEYS.filter((v) => env[v]);
  return { ok: true, envVarsToForward };
}
