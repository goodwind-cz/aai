---
id: spec-state-file-crlf
type: spec
number: null
status: implementing
frozen_sha256: d147ea729d391d6176cc0938364bab28ce6baf6afd8ba85d8d93ee1da68464a5
mutation_gate: v1
ceremony_level: 3
user_visible: true
product_doc: docs/product/ride-status-and-resume.md
links:
  requirement: state-file-crlf
  rfc: null
  pr: []
  commits: []
---

# A STATE file with CRLF line endings is read and written like one with LF

SPEC-FROZEN: true

## Links
- Requirement: state-file-crlf (docs/issues, ISSUE-0180)
- Supersedes one clause of `spec-state-commands-silent-harm` (SPEC-0412): D8 and the part of Spec-AC-08 that says a normal write stores a CRLF file with LF. The rest of SPEC-0412 stays in force, and so does SPEC-0408 (a scope or waiver write keeps CRLF and refuses a file with mixed line endings).
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-27

### Will do
- Every reader of `docs/ai/STATE.yaml` gives the same answer for a CRLF file as for the same file with LF. All readers are searched for and listed in the spec with their result; one shared test runs them on both forms.
- After that, a successful `state.mjs` write keeps the CRLF line endings of the file.
- The test of the live page that failed on main with "database is locked" no longer fails on a short lock. If the product code is the cause, the fix is made there.

### Won't do
- CRLF support for other files.
- A change of the STATE format.
- Conversion of existing files.

### Behaviour changes
- A STATE file with CRLF keeps CRLF after a write. Before, a normal write turned it into LF.
- Readers that found nothing in a CRLF file now find the ride, the question and the record.

## Readers

Found by a search of the whole repository for the file name and for the variables that carry its path or text. Outside `.aai/scripts/` no code reads the file. "Before" is the result of the shared test on origin/main 8069f8e7, "same" means one answer for LF, CRLF and mixed line endings. All of them give one answer now.

| Script | What it reads | Before |
|---|---|---|
| lib/live-waiting.mjs | ride in focus | nothing in CRLF |
| lib/live-waiting.mjs | question, options, token | the question without its ride |
| lib/live-ship-clone.mjs | question parked in a clone (through live-waiting) | no question in CRLF |
| validation-outcome-check.mjs | intake and spec in focus | nothing in CRLF |
| lib/test-residue.sh | ride in focus | nothing in CRLF |
| close-work-item.mjs | notes of the recorded runs | empty notes in CRLF, so a recorded usage counted as missing |
| generate-overview.mjs | focus, phase, strategy, verdicts, question | nothing in CRLF except the worktree decision |
| close-work-item.mjs | remediation runs; what to reconcile after a close | same |
| aai-live-serve.mjs | progress of the ride | same |
| branch-guard.mjs, nothing-left-behind.mjs, triage.mjs | ride in focus, project status | same |
| check-committed-scope.mjs, lib/product-doc-decision.mjs, lib/ride-start.mjs | review scope, base | same |
| check-state.mjs (also for aai-doctor.mjs) | validity, duplicate keys, stale items | same |
| hook-gate.mjs, claude-hook-gate.sh, pre-commit-checks.sh | open work, phase, verdicts | same |
| deslop-unrequested.mjs, evidence-digest.mjs, round-budget.mjs | documents in focus | same |
| lane-gate.mjs, merge-policy.mjs | strategy, documents in focus, verdicts | same |
| lib/check-binding.mjs, lib/recheck.mjs | judged round, security flag | same |
| lib/live-project-inventory.mjs, lib/live-project-runs.mjs | rides of the project panel, parked ride | same |
| lib/stale-work-items.mjs, lib/state-core.mjs, lib/state-engine.mjs | lines, open items | same |
| metrics-flush.mjs, ride-handoff.mjs, ride-stall.mjs, ride-status.mjs, orchestration-dispatch.mjs | runs, snapshot, status | same |
| state.mjs | defaults of a tick, every write | same |
| validation-waiver.mjs | verdict, notes | same |

Scripts that name the file and do not read what is in it are listed in the test with the reason (they copy, archive, ignore or mention it).

## Design

- D1 Readers. The five broken readers convert CRLF to LF when they read the file, as the others do; `close-work-item.mjs` uses the shared `splitLines`. No parser changes.
- D2 Shared test. `tests/skills/lib/state-line-endings.test.mjs` runs each reader on one STATE with LF, CRLF and alternating line endings, and compares output and exit code. The answer must also hold a value that is only in STATE, so a reader that finds nothing in all three forms fails. A function that a script does not export runs from its own source text.
- D3 Later readers. The same file searches `.aai/scripts/` for scripts that name STATE. One without a probe and without a reason fails. `test-aai-hygiene-pack.sh` runs this part for every change.
- D4 Writes. `loadState` says which line ending the file has, and every `state.mjs` write passes it on. CRLF only when every line ends with CRLF; anything else is LF. So a file with mixed line endings is stored with LF, as today, and the two writes that refuse such a file (`set-code-review` with a scope, `set-validation --keep-verdict`) still refuse it.
- D5 Not changed: `metrics-flush.mjs`, `ride-handoff.mjs` and `check-state.mjs --repair` store LF. They are not `state.mjs` writes, and no reader depends on the line ending any more.
- D6 Receipt test. The test read the receipt database without a wait. After a run ends, the panel's own handler for the end of the runner opens the same database for writing, so a read can meet its lock. The product code waits 1500 ms on every read; the test now does the same in both places where it reads. The product code is not at fault.

## Implementation strategy
- Strategy: tdd
- Rationale: protected state surface; each defect needs an observed failure on the old code.

## Isolation and review
- Worktree recommendation: required
- Worktree rationale: protected state engine (L3) while other rides are in flight.
- User decision: worktree
- Base ref: origin/main
- Worktree branch/path: fix/state-file-crlf in a linked worktree
- Inline review scope: branch diff against origin/main

## Acceptance Criteria Mapping
- Maps to: Will do 1
  - Spec-AC-01: `bash tests/skills/test-aai-state-line-endings.sh`, exit 0.
- Maps to: Will do 2
  - Spec-AC-02, Spec-AC-03: `bash tests/skills/test-aai-state.sh`, exit 0.
- Maps to: Will do 3
  - Spec-AC-04: `bash tests/skills/test-aai-live-serve.sh test_8510_receipt_read_waits`, exit 0.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN STATE has CRLF or mixed line endings every reader SHALL give the answer it gives for the same file with LF, and a script that names STATE without a probe or a reason SHALL fail the test. | done | docs/ai/tdd/spec-state-file-crlf/mutation-TEST-001.txt, docs/ai/tdd/spec-state-file-crlf/mutation-TEST-002.txt, docs/ai/tdd/spec-state-file-crlf/red-TEST-001.log, docs/ai/tdd/spec-state-file-crlf/green-TEST-001-002.log | — | — |
| Spec-AC-02 | WHEN a state.mjs write succeeds on a file whose lines all end with CRLF the system SHALL keep CRLF on every line and store the content it stores for LF. | done | docs/ai/tdd/spec-state-file-crlf/mutation-TEST-003.txt, docs/ai/tdd/spec-state-file-crlf/red-TEST-003.log, docs/ai/tdd/spec-state-file-crlf/green-TEST-003-004.log | — | — |
| Spec-AC-03 | WHEN the file has mixed line endings a write SHALL store it with LF, or refuse it unchanged where only single entries may change. | done | docs/ai/tdd/spec-state-file-crlf/mutation-TEST-004.txt, docs/ai/tdd/spec-state-file-crlf/green-TEST-003-004.log | — | — |
| Spec-AC-04 | WHILE another process holds the receipt database for a short time the live update test SHALL wait and read the receipt. | done | docs/ai/tdd/spec-state-file-crlf/mutation-TEST-005.txt, docs/ai/tdd/spec-state-file-crlf/red-TEST-005.log, docs/ai/tdd/spec-state-file-crlf/green-TEST-005.log | — | — |

## Implementation plan
- `.aai/scripts/lib/live-waiting.mjs`, `validation-outcome-check.mjs`, `lib/test-residue.sh`, `generate-overview.mjs`, `close-work-item.mjs` (D1, hash pin last).
- `.aai/scripts/lib/state-core.mjs`, `lib/state-engine.mjs`, `state.mjs` (D4).
- `tests/skills/lib/state-line-endings.test.mjs`, `test-aai-state-line-endings.sh`, `test-aai-state.sh`, `test-aai-hygiene-pack.sh`, `suite-map.yaml` (D2, D3), `live-project-update.test.mjs`, `test-aai-live-serve.sh` (D6).
- `docs/product/ride-status-and-resume.md`, `CHANGELOG.md`.

Seams: `state.mjs` writes what all readers read. TEST-001 reads one file with every reader, and TEST-003 proves that a write changes neither the content nor the line endings, so a written CRLF file is such a file.

Registry items closed by this scope:

- fu-state-crlf-not-kept-nor-read

`fu-round-budget-path-edges` also names CRLF, but in the header of a spec file, which is out of scope.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-state-line-endings.sh | `test_001_readers_agree`: each reader on LF, CRLF and mixed line endings | lib/live-waiting.mjs `sed:s/stateText\.replace\(\/\\r\\n\?\/g, '\\n'\)/stateText/` | green |
| TEST-002 | Spec-AC-01 | unit | tests/skills/test-aai-state-line-endings.sh | `test_002_every_reader_is_listed`: no script names STATE without a probe or a reason | loop-digest.mjs `sed:s/^import fs/const statePath = 0; import fs/m` | green |
| TEST-003 | Spec-AC-02 | integration | tests/skills/test-aai-state.sh | `test_094_line_endings_survive`: every writing subcommand in a row on an LF and a CRLF copy gives the same content, each with its own line ending | lib/state-core.mjs `sed:s/ && !/ && /` | green |
| TEST-004 | Spec-AC-03 | integration | tests/skills/test-aai-state.sh | `test_094_line_endings_survive`: the same calls on a file with mixed line endings store LF; the scope write refuses and leaves every byte | lib/state-core.mjs `sed:s/ && !/ ?? !/` | green |
| TEST-005 | Spec-AC-04 | integration | tests/skills/test-aai-live-serve.sh | `test_8510_receipt_read_waits`: a receipt is read while another process holds the write lock for 400 ms | tests/skills/live-project-update.test.mjs `sed:s/busy_timeout = 1500/busy_timeout = 0/` | green |

Residual risks:

- The search finds a script by the file name or by the usual variable names. A script that builds the path in another way is not found.
- Native Windows is proven by CI only.
- A lock longer than 1500 ms still fails the update test.

## Verification
- The suites above, the suites of the changed scripts, one full sweep, CI with the Windows jobs. RED and GREEN logs under `docs/ai/tdd/spec-state-file-crlf/`.

## Evidence contract
Each validation, TDD and review artifact records ref_id, the Spec-AC and TEST ids, the command, the exit code, the evidence path and the commit.
