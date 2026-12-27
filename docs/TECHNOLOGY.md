# Technology Contract

<!-- AAI-TEMPLATE: TECHNOLOGY_TEMPLATE v1 -->

- Generated from: `.aai/templates/TECHNOLOGY_TEMPLATE.md`
- Status: generated
- Ownership: project-generated
- Regenerate with: `.aai/TECH_EXTRACT.prompt.md`
- Notes:
  - Replace placeholders only with evidence-backed facts.
  - Keep `UNKNOWN` or `UNCERTAIN` where evidence is missing.
  - Promote durable architectural conclusions into decisions/specs when needed.

## Evidence Basis

- Generated at (UTC): 2026-07-06
- Repository root: aai (the AAI framework repository, self-hosted)
- Evidence sources:
  - repository file inventory (`.aai/scripts/`, `tests/`, `.github/workflows/`)
  - script headers and SPEC references in `.aai/scripts/*.mjs`
  - CI config: `.github/workflows/ps1-quality.yml`
  - `CHANGELOG.md`, `docs/specs/`, `docs/rfc/`
  - absence checks: no `package.json`, no lockfiles, no Dockerfiles, no
    container or deployment configs found in the repository

## Runtime / Platform

- OS / platform: cross-platform developer tooling — macOS/Linux via POSIX
  shell, Windows via PowerShell mirrors (Windows PowerShell 5.1 and pwsh 7)
- Runtime(s): Node.js for all `.mjs` tooling, invoked as plain `node`
  (`#!/usr/bin/env node`). Node 24 is the development and CI baseline, Node 22
  is the minimum supported downstream, and Node 20 is unsupported
  (end-of-life); doctor CAT-20 warns below the floor. Scripts use only
  `node:` stdlib imports and modern ESM
- Deployment target(s): none — this repository is a vendored documentation and
  workflow layer, not a deployed service. Optional report publishing to
  Cloudflare Pages via the Wrangler CLI (`.aai/scripts/cloudflare-share.mjs` with its
  `.sh`/`.ps1` launchers, `/aai-share`).
- Containers / orchestration: none detected

## Backend

- Languages:
  - JavaScript (Node ESM, `.mjs`) — all CLI tooling in `.aai/scripts/*.mjs`
    (`state.mjs`, `docs-audit.mjs`, `check-state.mjs`, `generate-docs-index.mjs`,
    and others); no TypeScript anywhere in the repository
  - POSIX shell / bash — installers, hooks, and test suites
    (`.aai/scripts/*.sh`, `tests/**/*.sh`); test suites carry a hard bash-3.2
    compatibility rule (the macOS default bash — see
    `tests/skills/test-aai-state.sh` header)
  - PowerShell — 5.1-compatible mirrors of the installers/hooks/runners
    (`.aai/scripts/*.ps1`)
  - Markdown prompt files (`.aai/*.prompt.md`) are the agent-facing "source
    code" of the workflow itself
- Frameworks: none — dependency-free by design (Node stdlib only)
- Data / persistence:
  - `docs/ai/STATE.yaml` — runtime state; written only through the
    transactional `state.mjs` CLI (SPEC-0012), which uses a structural
    line-edit engine with no YAML library; hand-edits are forbidden
  - Append-only JSONL ledgers: `docs/ai/METRICS.jsonl`, `docs/ai/EVENTS.jsonl`,
    `docs/ai/LOOP_TICKS.jsonl`, `docs/ai/decisions.jsonl`
  - Doc-number reservation on Azure Repos: Azure Repos does not advertise atomic push,
    so when `lib/platform-adapter.mjs` `resolvePlatform` answers `azure`
    (`platform: azure` in `docs/ai/pr-config.yaml`, else an Azure origin
    URL) the allocator pushes each reservation ref separately without
    `--atomic` and releases a coupled family's partial claim on collision.
  - `refs/aai/docnums/<TYPE>-<NNNN>` — doc-number RESERVATION refs in
    `origin` (CHANGE-0035 / SPEC-0047). One create-only ref per reserved
    display number (`git push --atomic --force-with-lease=<ref>: origin
    <unique-commit>:<ref>`) for coupled default families; singleton pushes
    omit `--atomic`. Ref existence is the semaphore; the attempt's unique SHA
    proves ownership during timeout recovery. Every allocator push, fetch and
    lookup uses `AAI_DOCNUM_NETWORK_TIMEOUT_MS` (integer 1..300000, default
    30000 ms, invalid settings warn and fall back). Ambiguous outcomes stay
    provisional until exact-ref ownership is proven; Azure retries require
    confirmed release of every owned partial claim.
    Frontmatter `number_reserved: false` marks a doc allocated provisionally
    (reservation push failed for a non-collision reason); completed via
    `node .aai/scripts/allocate-doc-number.mjs --reserve --path <doc>`. The
    OPTIONAL `coupled_families` key in `docs/ai/docs-audit.yaml` (parsed only
    by `.aai/scripts/lib/guard-config.mjs`) lets doc-type families share one
    counter (AAI core ships this key ABSENT).
  - Release completion journal: JSON under the shared Git directory at
    `aai/releases/<SHA256-of-version>.json`; repository/version/base/head/PR
    identity and completed transitions support resumable completion. Retained
    progress is checked against authoritative remote facts, not trusted alone.
- Messaging / jobs: none
- Auth / identity: none in-repo (gh CLI and Wrangler authentication are
  external operator concerns)

## Frontend (if any)

- Languages: static, self-contained HTML/CSS/JS artifacts only (generated
  catalogs and dashboards, e.g. `docs/SKILL_CATALOG.html` and the output of
  `generate-dashboard.mjs`)
- Frameworks: none (vanilla JS, single-file pages)
- Rendering model: static pages, data inlined at generation time
- State / data fetching: none

## Testing

- Test invocation (contract, CHANGE-0139): ONE canonical, allowlist-stable
  command shape per platform, run from the repository root:

  - Windows: `powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 <command...>`
    (`pwsh -NoProfile -File ...` runs identically but is non-canonical and is
    not covered by the two approval-allowlist prefixes)
  - POSIX (macOS/Linux/WSL shells): `bash .aai/scripts/aai-run-tests.sh <command...>`

  Run it from the repository root; when elsewhere, cd to the repo root first - never rewrite the script path relative to the current directory.
  Never invoke bash.exe, sh, or wsl directly for test runs, and never via CWD-relative paths from a subdirectory - the dispatcher owns interpreter routing.
  The fixed repo-root literal prefix is what approval allowlists match - a stable command shape is approved once, a varying one re-prompts forever.
- Unit: bash test suites in `tests/skills/` (bash-3.2 compatible), executed
  through the `.aai/scripts/aai-run-tests.sh` process-group wrapper
  (SPEC-0009 — killable process group, inline timeout watchdog)
- Integration: self-hosting suites in `tests/self-hosting/` (the framework
  validates itself); shared fixtures in `tests/fixtures/`
- E2E: not applicable (no deployed surface)
- Contract / smoke: Pester suites for PowerShell
  (`tests/skills/aai-update.Tests.ps1`, `tests/skills/aai-win-dispatch.Tests.ps1`)
  and PSScriptAnalyzer static analysis
  (settings: `.aai/scripts/PSScriptAnalyzerSettings.psd1`)
- Windows test-wrapper support matrix (Spec-AC-07 / SPEC-0046 — kept identical
  across this row, the `.sh` wrapper headers, and the `.ps1` dispatcher
  headers):

  | Platform                          | Test-wrapper contract |
  |------------------------------------|------------------------|
  | macOS                              | full SPEC-0009 contract (killable process group + inline timeout watchdog) |
  | Linux                              | full SPEC-0009 contract |
  | Windows + WSL                      | full contract, via WSL delegation (`.aai/scripts/aai-run-tests.ps1` / `aai-reap-tests.ps1`) |
  | Windows + Git-Bash-only (no WSL)   | DEGRADED: launched-tree `taskkill /T` only; detached/reparented descendants NOT guaranteed reaped (no POSIX sessions on Windows) — explicitly weaker than the SPEC-0009 contract |
  | Windows, neither WSL nor Git Bash  | `AAI-ENV-ERROR: ...`, exit 78 (sysexits `EX_CONFIG`); no test run attempted |

  Exit-code contract (CHANGE-0133 — kept identical across both wrapper
  headers, this row, and `docs/USER_GUIDE.md`): **78** — no usable POSIX
  interpreter (`AAI-ENV-ERROR`); no run attempted. **124** — the wrapped
  command RAN and was killed at `AAI_TEST_TIMEOUT` (GNU-`timeout`
  convention). **125** — the dispatcher itself could not START the command
  (a spawn/infrastructure failure, e.g. the Path/PATH duplicate-casing
  dictionary collision this scope fixes on `aai-run-tests.ps1`); one
  `AAI-SPAWN-ERROR: [<branch>] <exception>` line on stderr names the failing
  branch (`WSL` or `Git Bash`) and the real exception — the wait logic is
  never reached with a null process, and 124 is never produced for a
  command that never started. The POSIX `aai-run-tests.sh` also exits
  **125** without starting the command when it can make no private
  `XDG_CACHE_HOME` (one `AAI-XDG: REFUSED` stderr line). The environment is canonicalized (every
  OrdinalIgnoreCase-duplicate key collapsed to one survivor) once per
  dispatch, before any spawn — including the WSL usability probe itself.

  Reaper age guard (`.aai/scripts/aai-reap-tests.mjs` behind the thin
  launchers `aai-reap-tests.sh` and `aai-reap-tests.ps1`,
  "reaper-deterministic-age-guard"): the post-step survivor sweep's spare-vs-
  reap decision is STEP-START-EPOCH relative when the step owner (SKILL_LOOP /
  VALIDATION) passes `AAI_REAP_STEP_START_EPOCH` — deterministic and invariant
  to reaper overhead/host load, since both the `ps etime` sample and the
  snapshot instant grow together. Unset/invalid/future falls back to the
  legacy fixed `AAI_REAP_MIN_AGE_SECS` threshold byte-for-byte (fail-safe,
  never a global kill). The Windows path compares each process's real creation
  time in UTC milliseconds, so it never had the `ps etime` whole-second-
  rounding flake to begin with. Without Node the launchers refuse with exit 1
  and reap nothing.

  Windows-host semantics, CI-verified vs. manual (CHANGE-0136): the WSL1
  delegation path — branch routing (`AAI-BRANCH: WSL`), the timeout-124
  group-kill via the delegated `.sh` watchdog, and the marker write-back
  across the Windows-to-POSIX path boundary (`wslpath`) — is CI-verified by
  the `windows-wsl1` job in `.github/workflows/ps1-quality.yml`, which
  installs a real WSL1 Debian distro on windows-latest. The Git-Bash
  degraded-mode tree-kill COMPLETENESS, and all WSL2-specific semantics
  (e.g. the E_ACCESSDENIED class — hosted runners cannot run WSL2, no
  nested virtualization), remain field/manual-only — see SPEC-0046's Manual
  verification protocol (MV-1..MV-3) and residual risk RR-1.

  Container daemon isolation and test residue (CHANGE
  test-residue-safe-cleanup): `aai-run-tests.sh` gives every command
  `DOCKER_HOST`/`CONTAINER_HOST` = `unix:///nonexistent/aai-test-no-docker.sock`,
  `CONTAINERD_ADDRESS` = `/nonexistent/aai-test-no-containerd.sock` and
  `DOCKER_CONTEXT=default`, so tests cannot reach a container daemon, unless
  the caller sets `AAI_TEST_DOCKER=1`. With that opt-in the outermost wrapper
  exports `AAI_TEST_RUN_ID` and `AAI_TEST_RUN_START`; tests label what they
  create `aai.test.run=$AAI_TEST_RUN_ID`, and after the command the wrapper
  removes those containers, volumes and networks one by one, each re-inspected
  by id first (label equal to the run id, created at or after the run start),
  never more than 25, never with a prune or bulk verb
  (`.aai/scripts/lib/test-residue.sh`). A container inherits its image's
  labels, so a stopped container is removed with plain `rm <id>` (the daemon
  refuses one that started running meanwhile), and a running container is
  removed (`rm -f <id>`) only when its image does not carry the run label,
  which proves the label was set when the container was created; any other
  running container, or one whose state or image cannot be read, is skipped
  and reported, never stopped. Every command gets
  `AAI_RESIDUE_IN_TEST=1`; inside a test the cleanup refuses any CLI but the
  AAI test stub. A refusal of the cleanup itself turns the command's 0 into
  exit 13. `tests/skills/test-framework.sh` and `mutation-run.mjs` isolate
  every suite the same way, with no opt-in. The wrapper also
  always overrides `XDG_CACHE_HOME` (a private directory removed on exit, with
  no opt-out, so a caller's value, usually the real cache, is not passed on),
  and the framework gives every suite its own; pwsh keeps its startup profile
  data under that directory, so a suite can no longer write the real
  `~/.cache/powershell`. On Linux, when `PLAYWRIGHT_BROWSERS_PATH` is unset the
  wrapper points it at the caller's own `$XDG_CACHE_HOME/ms-playwright` (or
  `$HOME/.cache/ms-playwright`), so installed Playwright browsers stay
  visible; the directory is only read, never created or changed, and a
  caller-set `PLAYWRIGHT_BROWSERS_PATH` is kept. Other tools that keep
  installed artefacts under `XDG_CACHE_HOME` need their own path variable.

  Temp root and leftover processes (CHANGE test-residue-files-and-processes):
  the wrapper that owns a run (no inherited `AAI_TEST_OWNER`; outside a test,
  or inside one that names `AAI_RESIDUE_SANDBOX`; not Git Bash) gives its
  command `TMPDIR=<TMPDIR>/aai-tr-<8 hex>` (mode 700, holding a
  `.aai-test-run` marker with the owner id and start), `AAI_TEST_OWNER`,
  `AAI_TEST_OWNER_START`, and the marker open on descriptor 9. Afterwards it
  terminates (TERM, then KILL) only the processes that still hold the marker
  on descriptor 9 (`lsof -a -d 9`), each re-checked by pid right before each
  signal: same uid, started at or after the run start, not the wrapper or an
  ancestor, still holding the marker, same start time; more than 25 signals
  none. It reports temp entries created in the base outside the root and
  removes the root only when its exact name and its marker prove it is this
  run's, and keeps it when another filesystem is mounted inside it.
  The process check needs `lsof` and is skipped silently where none exists.
  `AAI_TEST_TMPDIR=keep` leaves the command's `TMPDIR` unchanged (the root,
  the marker and the process check stay). `AAI_RESIDUE_DRY_RUN=1` reports
  only; the exit code never changes.

  Roots of killed runs (ISSUE test-temp-leftovers): the marker also gets
  `owner=<pid> <process start> <pid space>`. Before a wrapper or
  `tests/skills/test-framework.sh` makes its own root it removes roots whose
  recorded owner process is gone, that belong to this user and that no process
  has open; in any doubt a root stays. The framework keeps its checkouts and one
  `TMPDIR` per suite in its root, and prints one warning when a run leaves new
  `aai-*` entries in the shared temp directories. A suite that can be started
  directly gets its own directory from `tests/skills/lib/suite-tmp.sh`. On macOS
  `mktemp -d` without a template ignores `TMPDIR`: always give a template
  (`mktemp -d "${TMPDIR:-/tmp}/aai-x.XXXXXX"`).

  Ride label and ride sweep (CHANGE ride-cleanup-labelled-resources): the
  wrapper that owns a run exports `AAI_RIDE_REF` (the inherited valid value,
  else `current_focus.ref_id` of the project's `docs/ai/STATE.yaml`). Tests
  that create containers, volumes, networks or images label them
  `aai.ride=$AAI_RIDE_REF` next to `aai.test.run`. The temp-root marker gets a
  second line `ride=<ref>`, and the wrapper appends one line (ride, run id,
  start, owner, root) to the ride ledger `aai-ride/runs.jsonl` (under the git
  common dir; under `AAI_RESIDUE_SANDBOX` in a test; nothing when the temp
  mode is off). The sandbox ledger records only runs that minted a run id (real mode
  records a root alone). `node .aai/scripts/ride-sweep.mjs --ref <ref>` (dry run;
  `--apply` removes, `--json` prints one object) removes, for that one ref,
  the containers, volumes, networks and images labelled `aai.ride=<ref>` (or,
  except images, labelled with a recorded run id of the ref and created at or
  after that run's start; every object is re-inspected by id and removed by a
  single-object verb, never more than 50) and the temp roots whose marker
  names the ref (through the pinned `aai_residue_tmp_cleanup`). Exit codes: 0
  done, dry run or no-op; 2 refused (ref or filter value empty or malformed,
  usage), nothing called; 3 refused (test context without the AAI test stub),
  nothing called; 4 refused (over the cap), nothing deleted. `/aai-merge`
  runs it as the engine step `ride-sweep` and `/aai-worktree cleanup` as
  sub-step 3b. A container is attributed by its inspected `aai.ride=<ref>`
  label or by a recorded run label created at or after that run's start;
  inspected labels include labels inherited from an image, so a container
  started from a ride-labelled image is attributed to that ride. A running
  container is never removed (reported `skipped ... - running`); only a
  stopped labelled container is. A container with neither label is
  never attributed and never removed.

## Tooling

- Package manager(s): none — no `package.json` or lockfile exists; zero npm
  dependencies (verified by absence check, 2026-07-06)
- Build tooling: none — scripts run directly, no build or transpile step
- Lint / format: PSScriptAnalyzer for `.ps1`; docs body lint for governed
  Markdown (`node .aai/scripts/docs-audit.mjs --lint-body` /
  `--lint-body-file`, SPEC-0013)
- CI/CD: GitHub Actions — `.github/workflows/ps1-quality.yml` (parse-checks
  every `.ps1` under Windows PowerShell 5.1 and pwsh 7, plus PSScriptAnalyzer
  on Linux; the `windows-5_1` job runs the full `tests/skills` Pester suite
  under BOTH Windows PowerShell 5.1 and pwsh 7 — CHANGE-0134 — in addition to
  the `gate` job's own Pester run on Linux, and the whole workflow runs on
  demand via `gh workflow run ps1-quality.yml` (`workflow_dispatch`))
- Local developer tooling: git + gh CLI (PR ceremony via `/aai-pr`; the agent
  never merges), installable pre-commit hook
  (`.aai/scripts/install-pre-commit-hook.sh`/`.ps1`), optional Wrangler CLI
  for `/aai-share`

## Constraints

- Required:
  - Zero runtime dependencies: Node stdlib only; nothing may introduce a
    package manifest or lockfile
  - `.mjs` scripts must run with a plain `node` invocation
  - Shell test suites must remain bash-3.2 compatible (no `${var^^}`, no
    `declare -A`, no `mapfile`)
  - `.ps1` scripts must parse under both Windows PowerShell 5.1 and pwsh 7
    (enforced by the ps1-quality CI workflow)
  - `docs/ai/STATE.yaml` is written only through `state.mjs`; JSONL ledgers
    are append-only
- Preferred:
  - Conventional-commit style messages (`feat:`/`fix:`/`docs:`/`chore:` —
    see git history)
  - Keep a Changelog format for `CHANGELOG.md`
- Operational:
  - PRs are opened via `/aai-pr`; merging is an operator-only action except
    explicit `/aai-release --confirm` authorization for its bound release PR.
    Both release frontends delegate finish behavior to dependency-free
    `release-finish.mjs`, consuming the existing notes classifier. Roll/audit
    binds one observed authoritative remote base SHA; missing objects may be
    fetched during confirm without tracking-ref/FETCH_HEAD writes, never in
    preview. Observed base moves refuse conservatively on resume. GitHub's
    match-head merge pins only the PR head; the final base-check/merge race is
    external and is not an atomic base-conditional guarantee.
  - Release publication belongs to `release.yml`; the client waits for its
    merge-SHA run and verifies peeled tag SHA and all rolled notes before
    expected-head leased cleanup and safe registered-base fast-forward.
    Native capture requires actual nonempty SHA/URL results. Finish-specific
    Windows 5.1/7 runtime and hosted Linux repetition evidence remain pending;
    local/container or static checks alone do not establish those guarantees.
  - `.aai/scripts/release-notes-gate.mjs` checks the staged patch plus the final PR-body file locally, and the PR commit range plus body in CI. Shipped surfaces require newly added nonempty rollable notes or `no-notes: <reason>`. Docs and test-only changes are exempt. Body content is data. Operators may mark the `release notes` job required; this repository does not change branch protection.
  - Pre-commit quality gates run via `.aai/scripts/pre-commit-checks.sh`
    and the installed hook; docs close gate and body lint are controlled by the
    `close_gate` / `body_lint` keys in `docs/ai/docs-audit.yaml`
    (report-only by default, SPEC-0011/SPEC-0013)

## Forbidden / Discouraged

- Forbidden:
  - Adding npm/pip/gem/etc. dependencies or package manifests
  - Hand-editing `docs/ai/STATE.yaml`
  - Bash-4+ features in test suites
- Discouraged:
  - Duplicating counts or lists across docs — defer to a single canonical
    source instead (they rot)

## Open Questions / Uncertainties

- None currently open.

## Version Matrix

| Technology | Version | Status | Evidence |
|------------|---------|--------|----------|
| Node.js | 24 baseline; 22 minimum downstream; 20 unsupported | confirmed | setup-node pins in .github/workflows; NODE_FLOOR_MAJOR in .aai/scripts/aai-doctor.mjs |
| bash | 3.2 compatibility floor (tests) | confirmed | `tests/skills/test-aai-state.sh` header |
| PowerShell | 5.1 and 7.x | confirmed | `.github/workflows/ps1-quality.yml` |
| PSScriptAnalyzer | UNKNOWN (PSGallery latest) | confirmed in CI | `.github/workflows/ps1-quality.yml` |
| Pester | 5.x | confirmed in CI | `.github/workflows/ps1-quality.yml` cache key |
| gh CLI | UNKNOWN | confirmed in use | `/aai-pr` skill (`gh pr create`) |
| Wrangler CLI | UNKNOWN | optional | `SKILLS.md` (`/aai-share` prerequisites) |

## Change Log

- 2026-07-17: Documented the CHANGE-0035 / SPEC-0047 doc-number reservation
  protocol (`refs/aai/docnums/*`, `number_reserved` marker, optional
  `coupled_families` config) under Data / persistence.
- 2026-07-06: Full rewrite. Replaced the 2026-03-06 PowerShell-generated stub
  ("Unknown" / "Not detected") with an evidence-based contract produced by
  manual repository inspection following `.aai/TECH_EXTRACT.prompt.md`
  (structure: `.aai/templates/TECHNOLOGY_TEMPLATE.md`). Verified by direct
  checks: no package manifest exists; CI workflow present; test suites and
  wrappers present; `state.mjs` transactional CLI present.
