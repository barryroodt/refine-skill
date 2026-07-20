import { validatePath, validateModelEnv } from "./validate.js";
import { defaultPiTimeout } from "./providers.js";
import { buildDockerArgs } from "./docker.js";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";

const __pkg = JSON.parse(
  readFileSync(
    path.join(path.dirname(fileURLToPath(import.meta.url)), "..", "package.json"),
    "utf8"
  )
);
const DEFAULT_IMAGE = `ghcr.io/barryroodt/refine-skill:${__pkg.version}`;

const PULL_POLICIES = ["always", "never", "missing"];

const USAGE = `usage: refine-skill <path> [options]

options:
  --iterations N      max passes (default 3)
  --model M           pi model id (default claude-sonnet-4-5)
  --image TAG         image override
  --pull POLICY       always | never | missing (default missing)
  --no-log            skip writing .refine/log.json
  --dry-run           print docker invocation, don't run
  --verbose           stream pi output uncut
  --pi-timeout SECS   per-pi-call timeout (default 600; auto 1800 for opus/fable-class)`;

export { USAGE };

export function parseArgs(argv) {
  if (argv.length === 0 || argv[0].startsWith("--")) {
    return { ok: false, error: `missing path\n\n${USAGE}` };
  }
  const rest = argv;
  const opts = {
    path: rest[0],
    iterations: 3,
    model: "claude-sonnet-4-5",
    image: DEFAULT_IMAGE,
    pull: "missing",
    noLog: false,
    dryRun: false,
    verbose: false,
    piTimeout: null,
  };
  for (let i = 1; i < rest.length; i++) {
    const arg = rest[i];
    const next = rest[i + 1];
    switch (arg) {
      case "--iterations": {
        const n = Number(next);
        if (!Number.isInteger(n) || n < 1) {
          return { ok: false, error: `--iterations must be a positive integer (got: ${next})` };
        }
        opts.iterations = n;
        i++;
        break;
      }
      case "--model":
        if (!next) return { ok: false, error: `--model requires a value` };
        opts.model = next;
        i++;
        break;
      case "--image":
        if (!next) return { ok: false, error: `--image requires a value` };
        opts.image = next;
        i++;
        break;
      case "--pull":
        if (!PULL_POLICIES.includes(next)) {
          return {
            ok: false,
            error: `--pull must be one of ${PULL_POLICIES.join(", ")} (got: ${next})`,
          };
        }
        opts.pull = next;
        i++;
        break;
      case "--pi-timeout": {
        const n = Number(next);
        if (!Number.isInteger(n) || n < 10) {
          return { ok: false, error: `--pi-timeout must be an integer >= 10 (got: ${next})` };
        }
        opts.piTimeout = n;
        i++;
        break;
      }
      case "--no-log":
        opts.noLog = true;
        break;
      case "--dry-run":
        opts.dryRun = true;
        break;
      case "--verbose":
        opts.verbose = true;
        break;
      default:
        return { ok: false, error: `unknown option: ${arg}\n\n${USAGE}` };
    }
  }
  return { ok: true, opts };
}

export async function runCli(argv, deps) {
  const { env, log, err, spawn } = deps;

  const parsed = parseArgs(argv);
  if (!parsed.ok) {
    err(parsed.error);
    return 1;
  }
  const { opts } = parsed;

  const pathCheck = validatePath(opts.path);
  if (!pathCheck.ok) {
    err(`error: ${pathCheck.error}`);
    return pathCheck.code;
  }

  const envCheck = validateModelEnv(opts.model, env);
  if (!envCheck.ok) {
    err(`error: ${envCheck.error}`);
    return envCheck.code;
  }

  const dockerArgs = buildDockerArgs({
    absPath: pathCheck.absPath,
    envVarsToForward: envCheck.envVarsToForward,
    image: opts.image,
    pull: opts.pull,
    iterations: opts.iterations,
    model: opts.model,
    noLog: opts.noLog,
    piTimeout: opts.piTimeout ?? defaultPiTimeout(opts.model),
    verbose: opts.verbose,
    isTTY: !!deps.isTTY,
  });

  if (opts.dryRun) {
    log(`docker ${dockerArgs.join(" ")}`);
    return 0;
  }

  return await spawn(dockerArgs, { env });
}
