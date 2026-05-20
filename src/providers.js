// Model-prefix routing. Each entry: [regex, envVar, providerName].
// envVar is what we forward + verify. providerName is what pi expects via --provider.
const PREFIX_TABLE = [
  [/^claude-/, "ANTHROPIC_API_KEY", "anthropic"],
  [/^gpt-/, "OPENAI_API_KEY", "openai"],
  [/^o[13](-|$)/, "OPENAI_API_KEY", "openai"],
  [/^gemini-/, "GEMINI_API_KEY", "google"],
  [/^grok-/, "XAI_API_KEY", "xai"],
  [/^mistral-/, "MISTRAL_API_KEY", "mistral"],
  [/^groq\//, "GROQ_API_KEY", "groq"],
  [/^ollama\//, null, "ollama"],
  [/^local\//, null, "local"],
];

export function requiredEnvVar(model) {
  for (const [re, envVar] of PREFIX_TABLE) {
    if (re.test(model)) return envVar;
  }
  return null;
}

export function providerName(model) {
  for (const [re, , provider] of PREFIX_TABLE) {
    if (re.test(model)) return provider;
  }
  return null;
}
