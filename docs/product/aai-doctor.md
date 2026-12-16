---
id: aai-doctor
type: product
capability: aai-doctor
status: current
delivered_by:
  - CHANGE-0079
  - spec-doctor-determinize
  - CHANGE-0135
  - spec-doctor-win-selftest
  - doctor-win-selftest
  - CHANGE-0138
  - spec-doctor-honesty-batch
  - doctor-honesty-batch
  - ci-node-24-baseline
  - doctor-gh-cli
spec: docs/specs/SPEC-0122-spec-doctor-win-selftest.md
updated: 2026-12-16
---

# `/aai-doctor` diagnoses the real Windows and agent-CLI environment it runs on

## What it does

`/aai-doctor` (`node .aai/scripts/aai-doctor.mjs`) is the AAI environment
health check — a deterministic, zero-dependency script that reports one
`PASS`/`WARN`/`FAIL`/`SKIP` line per category plus an overall verdict. The
original 13 categories cover core files, role prompts, skills, knowledge
files, `STATE.yaml` health, telemetry, git status, hooks, the RFC-0001
migration matrix, docs hygiene and vendored-layer drift.

This scope adds three more categories that answer a different question:
CI proves GitHub's own Windows image, but the failures that actually cost
time surfaced on a person's own Windows machine — a sticky-escalation
incident and a case-duplicated `Path`/`PATH` environment variable that broke
the test wrapper, both found only by manually reading logs after the fact.
`/aai-doctor` now makes that diagnosis a command instead of a debugging
session:

- **CAT-14 (Windows Self-Test)** runs the REAL `.aai/scripts/aai-run-tests.ps1`
  wrapper three times, on the machine `/aai-doctor` itself is running on —
  once expecting a clean success, once expecting a timeout, and once
  deliberately inducing a spawn failure — and reports whether each of those
  three real behaviors happened as documented.
- **CAT-15 (Windows Environment)** reports the environment the wrapper
  itself actually sees: any case-colliding environment variable group (the
  `Path`/`PATH` class of bug), which PowerShell engines are installed and
  their versions, the Git Bash candidates the wrapper would consider and
  which one it would pick, and whether Windows Subsystem for Linux is
  absent, installed-with-no-distro, or fully functional.
- **CAT-16 (Agent CLI Probe)** reports which AI agent command-line tools
  (`claude`, `codex`, `gemini`) are installed and their exact version
  string, and honestly reports that four specific orchestration-capability
  questions cannot be answered from outside a running agent session — see
  "Limits and non-goals" below.

As of CHANGE-0138, CAT-16 tells the whole truth it observes. Each CLI
record in the `--json` detail is a **tri-state**: `present` is `true`,
`false`, or the literal string `UNKNOWN`, always alongside `version` and
`reason`. A CLI that resolves on PATH but yields no usable `--version`
output is `present: true, version: null` with a named reason — existence is
never conflated with version knowledge, and a stderr diagnostic is never
presented as a version string. A probe that times out or fails for a
non-not-found cause is `UNKNOWN`, never silently folded into absence. The
one-line CAT-16 reason distinguishes these states —
`2/3 agent CLI(s) present (1 without version), 1 unknown` — so an unknown
probe is never counted as absent and never inflates the present count (a
segment is omitted when its count is zero). The codex `exec` subcommand
observation is anchored to the `Commands:`/`SUBCOMMANDS:` block of
`codex --help`; help output with no such block yields the honest
`UNKNOWN` (`codex --help output has no Commands: block`) instead of a
boolean guessed from prose.

## How to use it

```
node .aai/scripts/aai-doctor.mjs
node .aai/scripts/aai-doctor.mjs --json
node .aai/scripts/aai-doctor.mjs --strict
```

You rarely need to run it by hand after an update: every successful
`/aai-update` runs this doctor automatically and persists a provenance-stamped
**doctor field report** under `docs/ai/reports/` — attach that file when
filing an issue (see docs/product/aai-update.md).

No flags are required. `--json` prints one structured document instead of
the text report — CAT-14/CAT-15/CAT-16 each carry an extra `detail` object
with the full self-test/environment/CLI data. Detail objects appear under
`--json` only; the text report stays one `CAT-NN STATUS reason` line per
category.

`--strict` changes only the exit code: without it, `/aai-doctor` exits 0 on
a clean report or on warnings alone, and 1 only when something actually
FAILs — unchanged from before this scope. With `--strict`, it also exits 1
when any category reports WARN, so an automated caller (a pre-flight check,
a CI step) can treat "everything is at least PASS or a named SKIP" as the
bar instead of "nothing outright broke."

CAT-14 and CAT-15 run only on a real Windows host with `pwsh` or
`powershell.exe` available; anywhere else (macOS, Linux, or a Windows host
with neither engine installed) both report a named `SKIP` and spawn
nothing. CAT-16 runs on every host — the agent-CLI probe has no
Windows-specific dependency.

As of the Node 24 CI baseline (RFC-0017), **CAT-20 (Node Runtime)** reports
a Node.js runtime below the supported floor. AAI is developed and tested on
Node 24 and supports Node 22 downstream (docs/TECHNOLOGY.md). Below Node 22
the doctor prints one `CAT-20 WARN` line naming the running version, the
floor and the baseline, and `--json` carries
`detail: { running, running_major, floor_major, baseline_major }`. CAT-20 is
advisory: it never becomes FAIL, and no AAI script refuses to run on an old
Node. On Node 22 or newer, or when the version cannot be parsed, CAT-20 is
not reported at all, so category counts are unchanged.

**CAT-21 Routing Tables** reports whether the two shipped model tables
(`.aai/system/MODEL_ROUTING.yaml` and `.aai/system/PRICING.yaml`) have lapsed:
each carries a `last_updated_utc` freshness marker and a cadence, and a table
whose stamp is older than its horizon (or whose marker is missing or invalid)
prints one `CAT-21 WARN` line naming the table. The horizon defaults to each
table's own `cadence_days`; `AAI_TABLES_HORIZON_DAYS` overrides it for one run
(a value that is not a positive integer is itself a WARN). CAT-21 is WARN-only:
it never becomes FAIL, and with a fresh stamp it prints a PASS line naming both
tables. When neither table exists nothing is reported. The remedy is `/aai-update`:
the tables are refreshed centrally, not in a consumer project.

**CAT-22 Project Config** reports the consumer-owned
`docs/ai/project-config.yaml` (never written by sync or update). When the file
is absent nothing is reported. A well-formed file prints one `CAT-22 PASS`
line naming each active `routing_override@<harness>` row (for example
`claude/Code Review -> claude-sonnet-5-5`). A malformed file, an ignored
section (no harness suffix or a harness outside claude, codex, gemini and
cursor) or an override whose model id is not priced in `PRICING.yaml` prints a
`CAT-22 WARN` line with the reason; a malformed file means no override is
applied. The harness `cursor` is Grok Build (formerly Cursor); the value keeps
the old name. CAT-22 also reports the project's `pricing:` section: a project price
older than the `PRICING.yaml` cadence (or `AAI_TABLES_HORIZON_DAYS`) prints the
project price freshness WARN (`<id> verified <date> age=<n>d > <h>d`), a project
price the shipped table also prices is named shadowed, a row carrying
`unverified_utc` is named unverified, and an override to a model of another
vendor than the running harness is named cross-vendor. CAT-22 is WARN-only and
never becomes FAIL; `--json` carries
`detail: { file, status, overrides, prices, horizon_days, ignored, errors }`,
where each override has `price_source` (`shipped`, `project` or null), `vendor`
and `cross_vendor`, and each price has `stale` and `shadowed`. See
`docs/product/consumer-config.md`.

**CAT-23 Host CLI** reports whether the command-line tool of the project's git
host works. In a GitHub project it checks `gh`; in an Azure DevOps project it
checks `az` and its `azure-devops` extension. Intake submission and merge
(`/aai-intake --submit`), `/aai-pr`, `/aai-issues`, `/aai-release` and
`/aai-merge` all need it. The platform comes from the shared classifier
(`.aai/scripts/lib/platform-adapter.mjs`, the same one `/aai-pr` and the intake
submission use). The probe runs `gh auth status` (Azure: `az account show` and
`az extension show`) with a 5-second timeout.

- `PASS`: the CLI is installed and signed in.
- `WARN`: the CLI is missing, or installed but not signed in. The line names
  the fix, for example `install the GitHub CLI (https://cli.github.com), then
  run gh auth login` or `run gh auth login`, and the features that need it.
  The doctor then reports DEGRADED; the exit code stays 0 without `--strict`.
- `SKIP`: the check could not run (the probe timed out or could not start, or
  the layer has no `platform-adapter.mjs`). A SKIP is not a finding; run
  `gh auth status` yourself.
- Not reported: any other host (GitLab, Bitbucket, a local path), a remote with
  no recognised host and no `platform:` recorded in `docs/ai/pr-config.yaml`,
  or a recorded platform that contradicts the remote.

When `/aai-intake --submit` refuses for the same reason, its exit-3 message
names the same cause and remedy (`INTAKE SUBMIT REFUSE host authentication
failed: the GitHub CLI (gh) is not installed or not on PATH; remedy: ...`).
`--json` carries `detail: { platform, cli, auth, timeout_ms }`.

## Data model

None persisted. Every category is computed fresh on each invocation from
the live filesystem, git state, spawned subprocess output, and (on
Windows) a single JSON document `.aai/scripts/aai-win-selftest.ps1` prints
to its own stdout, which `aai-doctor.mjs` parses and never writes back to
disk.

## Interfaces and contracts

- `node .aai/scripts/aai-doctor.mjs [--root <path>] [--json] [--strict]` —
  exit 0 on a clean report or warnings-only (without `--strict`), exit 1 on
  any FAIL (or, with `--strict`, on any WARN too), exit 2 on a CLI usage
  error (unknown flag or a missing `--root` value).
- Category ids `CAT-14`, `CAT-15`, `CAT-16` are additive — the pre-existing
  `CAT-01`..`CAT-13` ids, their status values, and their reason wording are
  unchanged by this scope.
- `.aai/scripts/aai-win-selftest.ps1` is a new vendored script consumed only
  by `aai-doctor.mjs`; it is not a standalone user-facing command, though it
  can be run directly (`pwsh -File .aai/scripts/aai-win-selftest.ps1`) for
  manual inspection — it prints the same JSON document to stdout.
- CAT-22 Project Config is additive, WARN-only and reported only when
  `docs/ai/project-config.yaml` exists; it reads
  `.aai/scripts/lib/project-config.mjs` and `.aai/system/PRICING.yaml`.
- CAT-21 is additive and WARN-only; it reads `.aai/scripts/table-freshness.mjs`
  (`check`) and honours `AAI_TABLES_HORIZON_DAYS`.
- CAT-20 is additive and reported only below the floor; its floor and
  baseline are the exported constants `NODE_FLOOR_MAJOR` (22) and
  `NODE_BASELINE_MAJOR` (24) in `aai-doctor.mjs`, which a test keeps equal
  to docs/TECHNOLOGY.md and the CI workflow pins. Under `--strict` its WARN
  counts like any other warning.
- Zero LLM calls. The only command that may reach the network is CAT-23's
  host CLI probe (`gh auth status`; Azure: `az account show`), bounded by a
  5-second timeout; every other category makes no network access.
- CAT-23 Host CLI is additive, WARN-at-most and reported only for a GitHub or
  Azure DevOps platform; its remedy text is `hostCliLine` and its feature list
  `HOST_CLI_FEATURES` in `.aai/scripts/lib/platform-adapter.mjs`, shared with
  `intake-doc-submit.mjs`.
- CHANGE-0138 widened `detail.clis.<name>.present` from a boolean to
  boolean-or-`'UNKNOWN'` (replacing the retired ad-hoc `unknown: true`
  flag). This is visible to any consumer of the `--json` detail, including
  the field report `/aai-update` embeds verbatim: consumers must treat any
  non-`true` value as not-present. Confined to `--json`; the text report,
  the CAT-16 PASS-only status, and the exit map are unchanged.

## Limits and non-goals

- **What the self-test proves:** that `.aai/scripts/aai-run-tests.ps1`'s
  documented success/timeout/spawn-failure contract genuinely holds on THIS
  machine, right now — the same technique this repository's own CI proved
  once on GitHub's Windows image, now runnable anywhere.
- **What it does NOT prove:** a green self-test on one Windows machine says
  nothing about a different Windows machine — different WSL distro state,
  different Git-for-Windows install location, different PowerShell version,
  different antivirus/EDR interference are all real-world variables the
  self-test cannot see in advance. It also cannot reproduce the exact
  historical `Path`/`PATH` duplicate-casing defect in-process; CAT-15
  mitigates this by directly REPORTING a live collision if one currently
  exists, which is what actually matters for diagnosis.
- The four `SUBAGENT_PROTOCOL` capability fields (`multi_agent_backend`,
  `spawn_agent_available`, `spawn_model_catalog`, `fork_turns_supported`)
  are always reported as the literal string `UNKNOWN`, never inferred as
  true or false — they are runtime properties of the orchestrating agent
  session and are not observable from a child process that `/aai-doctor`
  spawns. `/aai-doctor` never keys any behavior on an installed CLI's name.
- CAT-14's spawn-failure arm never touches the host's real Git for Windows
  installation: it doctors only a throwaway child process's own
  `ProgramFiles`/`PATH` environment, pointed at a temp directory holding a
  non-executable decoy file, and cleans that temp directory up afterward.

## Links

- Request: docs/issues/CHANGE-0135-doctor-win-selftest.md
- Host CLI check (CAT-23): intake `doctor-gh-cli`, spec `spec-doctor-gh-cli`
- Spec: docs/specs/SPEC-0122-spec-doctor-win-selftest.md
- Validation evidence: docs/ai/validation/ (gitignored runtime directory —
  reports land here per ride, not committed to the repo)
