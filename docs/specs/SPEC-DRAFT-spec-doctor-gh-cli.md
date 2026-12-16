---
id: spec-doctor-gh-cli
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: 82dc4cb7230080b632dcbc83ee8e2013763f1a1df2f35bf28e4861dadafa04f2
ceremony_level: 2
user_visible: true
product_doc: docs/product/aai-doctor.md
links:
  requirement: doctor-gh-cli
  intake: docs/issues/ISSUE-DRAFT-doctor-gh-cli.md
  rfc: null
  pr: []
  commits: []
---

# /aai-doctor reports a missing or unauthenticated host CLI, and the intake refusal names it

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-doctor-gh-cli.md` (id `doctor-gh-cli`).
- Code: `.aai/scripts/aai-doctor.mjs` (`runDoctor`), `.aai/scripts/lib/platform-adapter.mjs` (`resolvePlatform`, `authStatus`), `.aai/scripts/intake-doc-submit.mjs` (the `authStatus()` refusal), `.aai/scripts/pr-platform.mjs` (`classify`, `readOriginUrl`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no item on the doctor host-CLI check or the intake auth refusal text; `fu-doctor-declined-vocab-undeclared` (CAT-17 vocabulary) and the `fu-platform-adapter-*` items (lane-gate, merge-policy, watch-ci calling gh directly) are different subjects and stay open.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-16

### Will do
- /aai-doctor (.aai/scripts/aai-doctor.mjs and its SKILL_DOCTOR prompt wording if needed) gains a check: when the project's platform is GitHub (use the existing classifier, .aai/scripts/pr-platform.mjs / lib/platform-adapter.mjs — do not re-derive), report `gh` missing, or present but not authenticated (`gh auth status` non-zero), as DEGRADED with the one-line remedy (install GitHub CLI; `gh auth login`) and the list of AAI features that need it (intake submission/merge, aai-pr, aai-issues, release, merge). Azure: the analogous `az` check only if the adapter already has an equivalent seam; otherwise leave Azure untouched and say so. Non-GitHub/unknown platform: no finding.
- The check never makes a network call beyond `gh auth status`, has a short timeout, and degrades to an info line if it cannot run.
- intake-doc-submit's exit-3 message names the missing/unauthenticated gh explicitly when that is the cause, with the same remedy line.
- Tests (RED first) with a stubbed PATH: gh absent; gh present but auth fails; gh ok; non-GitHub remote.

### Won't do
- Installing gh, any auth handling, changes to how intakes are submitted, Azure work beyond an existing seam.

### Behaviour changes
- Doctor can report DEGRADED in GitHub projects without a working gh; intake-doc-submit exit-3 text changes.

## Implementation strategy

- Strategy: tdd
- Rationale: every case reproduces deterministically with a stub `gh`/`az` on a constructed PATH and a fixture origin URL. Each TEST is written first and observed failing on the pre-change tree.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/doctor-gh-cli` on branch `fix/doctor-gh-cli`.
- User decision: worktree
- Base ref: main
- Inline review scope: `.aai/scripts/aai-doctor.mjs`, `.aai/scripts/lib/platform-adapter.mjs`, `.aai/scripts/intake-doc-submit.mjs`, `tests/skills/test-aai-doctor.sh`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/test-aai-intake-doc-pr.sh`, `tests/skills/suite-map.yaml`, `CHANGELOG.md`, `docs/product/aai-doctor.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (shared wording). `lib/platform-adapter.mjs` exports `HOST_CLI_FEATURES` (the AAI features that need the host CLI: intake submission and merge, `/aai-pr`, `/aai-issues`, `/aai-release`, `/aai-merge`) and `hostCliLine(platform, auth)`. It maps an `authStatus` token to one line `<problem>; remedy: <remedy>`, or null when there is nothing to say (`ok`, `skipped`, any other platform). GitHub: `cli_missing` reads "the GitHub CLI (gh) is not installed or not on PATH; remedy: install the GitHub CLI (https://cli.github.com), then run `gh auth login`"; `unauthenticated` reads "the GitHub CLI (gh) is installed but not authenticated (`gh auth status` failed); remedy: run `gh auth login`". Azure (the existing seam, D4) maps `cli_missing`, `unauthenticated` and `extension_missing` the same way. `authStatus` itself is not changed.

D2 (doctor CAT-23 Host CLI). `aai-doctor.mjs` gains `catHostCli(root, opts)`, appended to `runDoctor`. It loads `lib/platform-adapter.mjs` with a dynamic import guarded by try/catch at module load, so a partial copy of the layer degrades instead of crashing the whole doctor. Outcomes:
- classifier unavailable (import failed, or an older adapter that lacks `resolvePlatform`, `authStatus`, `hostCliLine` or `HOST_CLI_FEATURES`), or the probe throws: `SKIP` with the reason, an info line that is not a finding; every other category is still reported.
- `resolvePlatform({ repoRoot: root })` reports `legacy` (an unknown or absent remote with no recorded platform), a `mismatch`, or a platform other than `github`/`azure`: not reported (null), like CAT-19 to CAT-22.
- otherwise `authStatus(platform, { runner })` with a runner that forces `timeout: HOST_CLI_TIMEOUT_MS` (5000 ms) on every spawn and records any spawn error other than `ENOENT`. A recorded error (timeout, permission) is `SKIP`: "`gh auth status` could not run (timed out after 5s); run it yourself". `ok` is `PASS`. Any other token is `WARN` with `<platform>: <hostCliLine>; needed by: <HOST_CLI_FEATURES>`.
- `--json` detail: `{ platform, cli, auth, timeout_ms }`.
The only commands spawned are the ones `authStatus` already runs (`gh auth status`; for Azure `az account show` and `az extension show`): no other network call. A WARN keeps exit 0 (doctor exit map unchanged); the SKILL_DOCTOR wrapper already reads any WARN as DEGRADED, so its wording is not changed.

D3 (intake refusal). `intake-doc-submit.mjs` builds its non-`ok` refusal from `hostCliLine`: `host authentication failed: <hostCliLine>`, which the existing catch prints as `INTAKE SUBMIT REFUSE ...` with exit 3. A token `hostCliLine` does not know keeps today's text. Submission behaviour is otherwise unchanged.

D4 (Azure). The adapter already has the equivalent seam: `authStatus('azure')` probes `az account show` and the `azure-devops` extension and returns `ok`, `cli_missing`, `unauthenticated` or `extension_missing`. CAT-23 covers Azure through that seam, with no new Azure code.

D5 (wiring). `tests/skills/suite-map.yaml` row `aai-doctor` gains the glob `.aai/scripts/lib/platform-adapter.mjs`. `install_doctor_copy` in `tests/skills/test-aai-doctor.sh` copies the adapter and its imports so fixture doctors load the real classifier. `CHANGELOG.md` gains one entry `## [unreleased] — fix: /aai-doctor reports a missing or unauthenticated GitHub CLI, and the intake refusal names it`. `docs/product/aai-doctor.md` gains a CAT-23 section.

Out of scope: `aai-release.mjs` and `release-finish.mjs` also call `authStatus` and keep their own messages; `intake-stranded` keeps its side note. No SKILL_DOCTOR prompt edit, so no prompt-diet ledger change; no new `.aai/**` file, so no PROFILES entry.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Will do 1 and 4: gh absent | Spec-AC-01 | `bash tests/skills/test-aai-doctor.sh test_9120_cat23_gh_absent` | Exit 0. GitHub origin, PATH without gh: CAT-23 WARN naming gh, the install remedy, `gh auth login` and all five features; exit 0. RED on the pre-change tree. |
| Will do 1 and 4: gh unauthenticated, gh ok | Spec-AC-02 | `bash tests/skills/test-aai-doctor.sh test_9121_cat23_gh_auth` | Exit 0. Stub gh whose `auth status` exits 1: WARN not authenticated with `gh auth login`; exit 0: PASS. The stub log holds only `auth status`. RED on the pre-change tree. |
| Will do 1 and 4: non-GitHub remote; Azure seam | Spec-AC-03 | `bash tests/skills/test-aai-doctor.sh test_9122_cat23_platforms` | Exit 0. gitlab.com origin and a local-path origin: no CAT-23 line, even with gh absent. Azure origin with az absent: CAT-23 WARN naming az. RED on the pre-change tree. |
| Will do 2: short timeout, degrade | Spec-AC-04 | `bash tests/skills/test-aai-doctor.sh test_9123_cat23_degrades` | Exit 0. A gh stub that sleeps 30 s: CAT-23 SKIP "could not run", doctor done in under 20 s. A fixture without the adapter: CAT-23 SKIP, no crash. RED on the pre-change tree. |
| Will do 3: intake exit 3 | Spec-AC-05 | `bash tests/skills/test-aai-intake-doc-pr.sh test_9124` | Exit 0. gh absent: exit 3, stderr names "GitHub CLI (gh) is not installed" and the same remedy line as the doctor; gh auth failing: names "not authenticated" and `gh auth login`. RED on the pre-change tree. |
| D5 wiring, changelog, product doc | Spec-AC-06 | `bash tests/skills/test-aai-doctor.sh test_9125_cat23_wiring` | Exit 0. The suite-map row names the adapter; the changelog heading exists once; the product doc names CAT-23. RED on the pre-change tree. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the resolved platform is github and no gh is on PATH THEN `aai-doctor.mjs --json` SHALL report CAT-23 WARN whose reason names gh, `install the GitHub CLI`, `gh auth login`, intake submission, `/aai-pr`, `/aai-issues`, `/aai-release` and `/aai-merge`, AND the doctor SHALL exit 0. | done | docs/ai/tdd/doctor-gh-cli/red-9120.log, docs/ai/tdd/doctor-gh-cli/green-9120.log, docs/ai/tdd/spec-doctor-gh-cli/mutation-TEST-9120.txt | — | |
| Spec-AC-02 | WHEN gh is on PATH and `gh auth status` exits non-zero THEN CAT-23 SHALL be WARN naming `not authenticated` and `gh auth login`; WHEN it exits 0 THEN CAT-23 SHALL be PASS; AND the stub SHALL have been invoked only with the arguments `auth status`. | done | docs/ai/tdd/doctor-gh-cli/red-9121.log, docs/ai/tdd/doctor-gh-cli/green-9121.log, docs/ai/tdd/spec-doctor-gh-cli/mutation-TEST-9121.txt | — | |
| Spec-AC-03 | WHEN the origin is a non-GitHub non-Azure host or a local path and no platform is recorded THEN no CAT-23 category SHALL be reported; WHEN the origin is Azure DevOps and az is absent THEN CAT-23 SHALL be WARN naming the Azure CLI. | done | docs/ai/tdd/doctor-gh-cli/red-9122.log, docs/ai/tdd/doctor-gh-cli/green-9122.log, docs/ai/tdd/spec-doctor-gh-cli/mutation-TEST-9122.txt | — | |
| Spec-AC-04 | WHEN `gh auth status` does not finish within 5 s THEN CAT-23 SHALL be SKIP naming that it could not run and the doctor SHALL finish in under 20 s; WHEN the platform adapter cannot be loaded, or loads without the exports the check reads, THEN CAT-23 SHALL be SKIP and the doctor SHALL still report the other categories and exit 0 or 1. | done | docs/ai/tdd/doctor-gh-cli/red-9123.log, docs/ai/tdd/doctor-gh-cli/green-9123.log, docs/ai/tdd/doctor-gh-cli/red-r2-9123.log, docs/ai/tdd/doctor-gh-cli/green-r2-9123.log, docs/ai/tdd/doctor-gh-cli/green-r3-9123.log, docs/ai/tdd/spec-doctor-gh-cli/mutation-TEST-9123.txt | — | |
| Spec-AC-05 | WHEN intake-doc-submit refuses because gh is missing or not authenticated THEN it SHALL exit 3 with stderr naming the cause and carrying the same `remedy:` text `hostCliLine` gives the doctor. | done | docs/ai/tdd/doctor-gh-cli/red-9124.log, docs/ai/tdd/doctor-gh-cli/green-9124.log, docs/ai/tdd/spec-doctor-gh-cli/mutation-TEST-9124.txt | — | |
| Spec-AC-06 | `tests/skills/suite-map.yaml` row `aai-doctor` SHALL list `.aai/scripts/lib/platform-adapter.mjs`; `CHANGELOG.md` SHALL contain exactly one line `## [unreleased] — fix: /aai-doctor reports a missing or unauthenticated GitHub CLI, and the intake refusal names it`, or after a release rollup the same title under its dated heading; AND `docs/product/aai-doctor.md` SHALL name CAT-23. | done | docs/ai/tdd/doctor-gh-cli/red-9125.log, docs/ai/tdd/doctor-gh-cli/green-9125.log, docs/ai/tdd/spec-doctor-gh-cli/mutation-TEST-9125.txt | — | One-world: accepts the rolled form. |

## Implementation plan

Add `HOST_CLI_FEATURES` and `hostCliLine` to the adapter; add the guarded dynamic import, `HOST_CLI_TIMEOUT_MS` and `catHostCli` to the doctor and append it to `runDoctor`; replace the refusal text in intake-doc-submit; wire the suite row, the fixture copy list, the changelog and the product doc.

Test design: doctor tests build a clean fixture (`build_clean_fixture <name>`), set `remote.origin.url` to the host under test, and run the fixture's doctor copy with `PATH` set to a directory that holds symlinks to `node` and `git` plus, per case, a stub `gh` or `az` (a `#!/bin/sh` script that logs its argv and exits with the case's status, or sleeps). The real machine's gh is never on that PATH. The intake test reuses the `host()` fixture of `intake-doc-pr.test.mjs` with the gh stub replaced by an unresolvable interpreter (missing) or `AUTH_FAIL=1` (unauthenticated).

Seams: the classifier to the doctor (TEST-9120 to 9122 use a real origin URL through the real `resolvePlatform`), the adapter's `authStatus` argv to a real spawned stub (TEST-9121 asserts the argv), and the shared remedy line from the adapter into both consumers (TEST-9124 compares the submit stderr with `hostCliLine`).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9120 | Spec-AC-01 | integration | tests/skills/test-aai-doctor.sh | `bash tests/skills/test-aai-doctor.sh test_9120_cat23_gh_absent`: github.com origin, PATH without gh; CAT-23 WARN with remedy and five features; exit 0. RED pre-change: no CAT-23. | sed:s/return hostCli\('WARN'/return hostCli('PASS'/ in .aai/scripts/aai-doctor.mjs reports a missing gh as healthy | green |
| TEST-9121 | Spec-AC-02 | integration | tests/skills/test-aai-doctor.sh | `bash tests/skills/test-aai-doctor.sh test_9121_cat23_gh_auth`: stub gh exit 1 gives WARN not authenticated; exit 0 gives PASS; argv log is exactly `auth status`. RED pre-change: no CAT-23. | sed:s/if \(auth === 'ok'\) return hostCli/if (auth !== 'cli_missing') return hostCli/ in .aai/scripts/aai-doctor.mjs reports an unauthenticated gh as healthy | green |
| TEST-9122 | Spec-AC-03 | integration | tests/skills/test-aai-doctor.sh | `bash tests/skills/test-aai-doctor.sh test_9122_cat23_platforms`: gitlab.com and local-path origins with gh absent give no CAT-23; dev.azure.com origin with az absent gives WARN naming the Azure CLI. RED pre-change: no Azure WARN. | sed:s/if \(resolved.legacy .. resolved.mismatch .. !HOST_CLI_PLATFORMS.includes\(platform\)\) return null;/if (resolved.mismatch) return null;/ in .aai/scripts/aai-doctor.mjs checks gh for a non-GitHub remote | green |
| TEST-9123 | Spec-AC-04 | integration | tests/skills/test-aai-doctor.sh | `bash tests/skills/test-aai-doctor.sh test_9123_cat23_degrades`: gh stub sleeping 30 s gives SKIP within 20 s; a fixture without lib/platform-adapter.mjs gives SKIP and exit 0 or 1; an adapter without hostCliLine and HOST_CLI_FEATURES gives SKIP, CAT-01 still reported, exit 0. RED pre-change: no CAT-23. | sed:s/const HOST_CLI_TIMEOUT_MS = 5000;/const HOST_CLI_TIMEOUT_MS = 60000;/ in .aai/scripts/aai-doctor.mjs lets a hung gh stall the doctor | green |
| TEST-9124 | Spec-AC-05 | integration | tests/skills/test-aai-intake-doc-pr.sh | `bash tests/skills/test-aai-intake-doc-pr.sh test_9124`: gh missing and gh auth failing each exit 3 with the named cause and the `hostCliLine` remedy, and no intake branch is pushed. RED pre-change: stderr reads `host authentication cli_missing`. | sed:s/const line = hostCliLine\(platform.platform, auth\);/const line = null;/ in .aai/scripts/intake-doc-submit.mjs restores the token-only refusal | green |
| TEST-9125 | Spec-AC-06 | inspection | tests/skills/test-aai-doctor.sh | `bash tests/skills/test-aai-doctor.sh test_9125_cat23_wiring`: suite row, one changelog heading, product doc names CAT-23. RED pre-change: none present. | sed:s/reports a missing or unauthenticated GitHub CLI, and the intake refusal names it/reports the GitHub CLI/ in CHANGELOG.md breaks the heading | green |

Material untested risk: Windows resolution of `gh.exe`/`az.cmd` is the adapter's existing, separately tested path (`azSpawnSpec`, TEST-6592 family); the doctor adds only the runner timeout. A real `gh auth status` with a token makes one network call to GitHub, which the scope allows.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree. Logs go under `docs/ai/tdd/doctor-gh-cli/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doctor.sh` and `... test-aai-intake-doc-pr.sh` pass whole.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/doctor-gh-cli/`, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.
