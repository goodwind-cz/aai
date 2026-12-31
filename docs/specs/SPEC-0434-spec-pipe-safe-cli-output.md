---
id: spec-pipe-safe-cli-output
type: spec
number: 434
status: done
mutation_gate: v1
frozen_sha256: d7d91fdf5e7765bab22c3c3f1a1a8059f9d062179fb3722c07e91eaa539f11ff
ceremony_level: 2
user_visible: false
product_doc: skip — internal scripts; the only change is that long output is no longer cut
links:
  requirement: console-log-then-exit-across-41-clis
  rfc: null
  pr:
    - 845
  commits: []
---

# Seven scripts deliver long output whole through a pipe

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `console-log-then-exit-across-41-clis` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only).
- Uses the exit rule of `spec-cli-output-survives-a-pipe` (D1 to D4). The specs that govern the seven scripts fix their exit codes and their text; neither changes, so none gets an amendment.
- Registry items closed by this scope: none. `fu-cli-exit-truncates-pipe-sweep` was dropped on 2026-09-13 as a duplicate of the intake.

## Confirmed Scope
Confirmed by: owner, in chat, 2026-12-31 (resolve all open intakes)

### Will do
- `check-cd-subshell-leak.mjs`, `check-base-ref-pins.mjs`, `check-committed-scope.mjs`, `tracked-ignored.mjs`, `unattended-gate.mjs`, `roadmap-propose.mjs` and `ride-sweep.mjs` no longer cut output above 64 KiB on a pipe with a slow reader. Exit codes and text stay the same. One slow-reader test covers all seven and proves its own precondition.
- DEBT-0003, DEBT-0004, DEBT-0005, DEBT-0006, DEBT-0007, ISSUE-0039, ISSUE-0043 and ISSUE-0044 are closed, each with its own evidence checked again on current main. An item that cannot be confirmed stays open as a follow-up.
- ISSUE-0041 is closed with its known limit, which the owner accepted on 2026-12-31: a write to a gitignored file or to an already modified file is not noticed. The limit is written where the isolation is documented.
- TEST-007(e) of `test-aai-repo-tripwire.sh` passes when the suite runs directly with bash, or a follow-up is filed.

### Won't do
- A wider output rewrite of scripts without a shown cut.
- A mechanical lock on the shipping checkout.
- A rewrite of the 61 `grep` calls that are not pinned.

### Behaviour changes
- Large outputs of the seven scripts arrive whole.

## Implementation strategy

- Strategy: tdd
- Rationale: the cut can be reproduced for every script, which gives the first failing test.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: other rides are in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `chore/console-log-then-exit-across-41-clis`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Observations

Measured on 2026-12-31 on main (47be210d), macOS, Node 24, with synthetic input. The reader starts after one second. The exit code was the same in every case.

| Script | Bytes to a file | Bytes through the pipe |
|---|---|---|
| `check-cd-subshell-leak.mjs --json` | 440171 | 65536 |
| `check-base-ref-pins.mjs --json` | 433335 | 65536 |
| `unattended-gate.mjs summary` | 151932 | 65536 |
| `check-committed-scope.mjs --json` | 120076 | 65536 |
| `roadmap-propose.mjs harvest --json` | 106584 | 65536 |
| `ride-sweep.mjs --json`, stub docker | 163249 | 65536 |
| `tracked-ignored.mjs --all` | 91490 | 65460 |
| `tracked-ignored.mjs --staged` | 90690 | 65342 |

- [O1] In all seven, `process.exit()` follows the output. On a pipe it drops what the reader has not taken yet.
- [O2] Read during the triage of 2026-12-31, not measured: the other scripts under `.aai` that call `process.exit()` print only a usage line, a one-line verdict or a fixed help text before it.
- [O3] Three test suites copy `tracked-ignored.mjs` alone into a fixture, and its header promises no import from sibling scripts.
- [O4] TEST-007(e) builds a fixture without `lib/test-residue.sh` and expects no output at all. Outside a test the wrapper prints a note that this library is missing. A run through the wrapper or the framework sets a variable that turns the note off, so the case fails only when the suite is started directly with bash.

## Decisions

### D1: six scripts use the existing guard library

They call `exit()` and `runMain()` from `lib/cli-pipe-guard.mjs`, as about 60 scripts do. No `try` block in the six holds a call that exits, so the exception behind `exit()` always reaches `runMain()`.

### D2: `tracked-ignored.mjs` gets the same rule without an import

It sets `process.exitCode` and returns. The handler for a reader that closes early is repeated in the file, because of O3.

### D3: TEST-007(e) says that it runs inside a test

The call sets `AAI_RESIDUE_IN_TEST=1`. The case keeps its strict check for no output. The wrapper does not change: outside a test its note is right.

### D4: the closes carry their evidence in the intakes

Each of the eight intakes gets a `Closure evidence` section with one row for every registry id it covers. The status change follows in the close step.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN one of the seven scripts prints more than 65536 bytes to a pipe whose reader starts late, THEN the reader SHALL receive the same bytes as a file, with the same exit code and the same stderr. | done | TEST-9981 PASS, RED on the old code; mutation RED | — | D1, D2 |
| Spec-AC-02 | WHEN the reader closes the pipe early, THEN the exit code of the seven scripts SHALL stay the documented one and stderr SHALL show no `EPIPE` error. | done | TEST-9982 PASS; mutation RED | — | D1, D2 |
| Spec-AC-03 | WHEN `test-aai-repo-tripwire.sh` is started directly with bash, THEN TEST-007 SHALL pass. | done | TEST-007 PASS when run directly, RED on the old code; mutation RED | — | D3 |

Spec-AC-01 and 02 map to Will do item 1, 03 to item 3. Item 2 is document work without a test of its own; see Verification.

## Implementation plan

- `.aai/scripts/`: the seven scripts.
- `tests/skills/test-aai-pipe-safe.sh`, `tests/skills/test-aai-repo-tripwire.sh`, `tests/skills/suite-map.yaml`.
- `CHANGELOG.md`, the eight intakes, `docs/ai/decisions.jsonl`.

## Test Plan

Command: `bash tests/skills/<file> <function>`, where the function name starts with `test_<number>`. TEST-9981 fails when a fixture gives 65536 bytes or fewer, so it cannot pass on a small output. TEST-9982 pins what already holds and is green before the change. `ride-sweep.mjs` runs only against a stub docker that lists malformed ids, so it never inspects or removes anything.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9981 | Spec-AC-01 | integration | tests/skills/test-aai-pipe-safe.sh | Seven scripts, a file against a slow pipe reader | sed:s/process\.exitCode = err\.code;/process.exit(err.code);/ in .aai/scripts/lib/cli-pipe-guard.mjs exits before the output is taken | green |
| TEST-9982 | Spec-AC-02 | integration | tests/skills/test-aai-pipe-safe.sh | Seven scripts, a reader that takes one byte and leaves | sed:s/=== 'EPIPE'/=== 'EPIPE_NEVER'/ in .aai/scripts/tracked-ignored.mjs lets the write error through | green |
| TEST-007 | Spec-AC-03 | integration | tests/skills/test-aai-repo-tripwire.sh | The wrapper cases, started without the wrapper | sed:s/'' \| 0\) echo "AAI-RESIDUE: NOTE - lib/*) echo "AAI-RESIDUE: NOTE - lib/ in .aai/scripts/aai-run-tests.sh prints the note inside a test too | green |

The mutation runner itself counts as a test, so it cannot show the defect of TEST-007. That proof is the direct run of the suite before and after the change.

Residual risk: Linux runs only in CI. If a platform does not cut a print-then-exit script at all, TEST-9981 says so in a note. The seven scripts were not tried on Windows.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-pipe-safe --skill aai-repo-tripwire --skill aai-tracked-ignored --skill aai-pre-commit-checks --skill aai-product-docs --skill aai-learned-routing --skill aai-stale-work-items --skill aai-unattended --skill aai-roadmap --skill aai-ride-select --skill aai-ride-sweep --skill aai-merge-cleanup --skill aai-hygiene-pack --skill aai-suite-select`
- Will do item 2: every registry id that an intake names under `Notes` has a row in its `Closure evidence`; the commands named there give the stated result; `node .aai/scripts/docs-audit.mjs --check --strict` is clean after the close.
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.
