export function buildDockerArgs(opts) {
  const {
    absPath,
    envVarsToForward,
    image,
    pull,
    iterations,
    model,
    noLog,
    piTimeout,
    isTTY = false,
  } = opts;

  const args = ["run", "--rm", isTTY ? "-it" : "-i", "--pull", pull];

  args.push("-v", `${absPath}:/work`);

  for (const v of envVarsToForward) {
    args.push("-e", v);
  }

  args.push(image, "/work");
  args.push("--iterations", String(iterations));
  args.push("--model", model);
  args.push("--pi-timeout", String(piTimeout));

  if (noLog) args.push("--no-log");
  if (opts.verbose) args.push("--verbose");

  return args;
}
