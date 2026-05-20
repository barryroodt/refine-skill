const PREFIX_TO_ENV = [
  [/^claude-/, "ANTHROPIC_API_KEY"],
  [/^gpt-/, "OPENAI_API_KEY"],
  [/^o[13](-|$)/, "OPENAI_API_KEY"],
  [/^gemini-/, "GOOGLE_API_KEY"],
  [/^grok-/, "XAI_API_KEY"],
  [/^mistral-/, "MISTRAL_API_KEY"],
  [/^groq\//, "GROQ_API_KEY"],
  [/^ollama\//, null],
  [/^local\//, null],
];

export function requiredEnvVar(model) {
  for (const [re, envVar] of PREFIX_TO_ENV) {
    if (re.test(model)) return envVar;
  }
  return null;
}
