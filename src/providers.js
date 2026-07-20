// Model-prefix routing. Each entry: [regex, requiredEnvVars (any-of), providerName].
// requiredEnvVars is an array — if any one is present, validation passes.
const PREFIX_TABLE = [
  [/^claude-/, ["ANTHROPIC_API_KEY", "ANTHROPIC_OAUTH_TOKEN"], "anthropic"],
  [/^gpt-/, ["OPENAI_API_KEY"], "openai"],
  [/^o[13](-|$)/, ["OPENAI_API_KEY"], "openai"],
  [/^gemini-/, ["GEMINI_API_KEY"], "google"],
  [/^grok-/, ["XAI_API_KEY"], "xai"],
  [/^mistral-/, ["MISTRAL_API_KEY"], "mistral"],
  [/^groq\//, ["GROQ_API_KEY"], "groq"],
  [/^ollama\//, [], "ollama"],
  [/^local\//, [], "local"],
];

// Back-compat: returns the FIRST required env var, or null if none.
export function requiredEnvVar(model) {
  for (const [re, vars] of PREFIX_TABLE) {
    if (re.test(model)) return vars[0] ?? null;
  }
  return null;
}

// Returns full any-of list (or [] if no specific requirement).
export function requiredEnvVars(model) {
  for (const [re, vars] of PREFIX_TABLE) {
    if (re.test(model)) return vars;
  }
  return [];
}

export function providerName(model) {
  for (const [re, , provider] of PREFIX_TABLE) {
    if (re.test(model)) return provider;
  }
  return null;
}

// Default per-pi-call timeout (seconds) by model tier. Opus/fable-class models
// routinely exceed the 600s baseline on a single judge or hitl call (a judge
// pass alone was observed at ~450s, and mid-apply overruns surface as exit 12),
// so give them headroom. Everything else keeps the fast default so a genuine
// hang is still caught quickly. Override explicitly with --pi-timeout.
export function defaultPiTimeout(model) {
  return /opus|fable/i.test(model) ? 1800 : 600;
}
