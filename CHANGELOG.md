# Changelog

## 0.1.0 (2026-05-20)

Initial release.

- `npx @jumptag/refine-skill <path>` runs skill-forge judge → hitl in a Docker sandbox.
- Pi.dev harness, 15+ provider models.
- Deterministic stop rules: `all_obsolete`, `delta_below_threshold`, `tradeoff_floor`, `max_iterations`.
- In-place output + `.refine/log.json` telemetry (toggle with `--no-log`).
- Bundles `skill-forge-{judge,hitl}` from [WrathZA/skillforge](https://github.com/WrathZA/skillforge) (Apache 2.0, tag `2026.04.30`). See `NOTICE`.
