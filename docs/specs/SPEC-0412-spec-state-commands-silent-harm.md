---
id: spec-state-commands-silent-harm
type: spec
number: 412
status: done
mutation_gate: v1
frozen_sha256: 406d46cdcab558a43a8721dbf43ea954d052ce6426dbbdb50375ca9cc9f13aa3
ceremony_level: 3
user_visible: true
product_doc: docs/product/ride-status-and-resume.md
links:
  requirement: state-commands-silent-harm
  rfc: null
  pr:
    - 799
  commits: []
---

# Commands that write AAI state do the right thing or say what is wrong

SPEC-FROZEN: true

## Links
- Requirement: state-commands-silent-harm (docs/issues, ISSUE-0179)
- Patterns followed: SPEC-0399 (a worktree decision names its ride), SPEC-0408 (a refused STATE write changes no byte, CRLF is kept), `spec-large-ledger-loses-committed-lines` (committed bytes are an exact prefix)
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-27; batch chosen by the owner

### Will do
- Fix the seven findings named above, each reproduced first by a test that fails on origin/main. A finding that does not reproduce is closed with that proof instead.

### Won't do
- Rewrite existing STATE files or ledgers, or change the STATE format.
- Change who may decide or sign anything.
- Add a function or a setting.

### Behaviour changes
- A command that would do the wrong thing either does the right one or refuses with a message that says what to do. The CHANGELOG names each new refusal.

## Reproduction (origin/main 4ad446f1, 2026-12-27, macOS)

- `reconcile-telemetry.mjs --ref r --events docs/ai/events.jsonl`, committed ledger `docs/ai/EVENTS.jsonl` with two lines of the ride and one uncommitted: exit 0, `cleaned 3 line(s)`, the ledger of the source checkout is empty.
- The other six are reproduced by the RED runs of TEST-002 to TEST-007.

## Design

- D1 Ledger path (`reconcile-telemetry.mjs`). When HEAD has no entry of the given name, the script asks whether the file on disk is one that Git tracks under another name (same device and file number as a path in HEAD or in the index). If so it works with that path for the committed bytes, the staged-change check and `git add`; otherwise the ledger is uncommitted as a whole, as today. Identity of the file decides, not a comparison of names, so letter case, Unicode form and links are one case, and two files that differ only in case on a case-sensitive file system stay two files. No refusal is added.
- D2 `--force` (`state.mjs`). Flags without a value (`force`, `keep_verdict`, `help`, taken from the flag table) never consume the next word. `--force` therefore covers every block named in the call.
- D3 Worktree decision. When `set-worktree --user-decision` replaces the recorded ride by another one, `branch`, `path` and `inline_review_scope` that this call does not name become `null`, and a NOTE on stderr names the ride and the values removed.
  - `base_ref`, `rationale` and `recommendation` stay. Planning writes them for the new ride before the decision (PLANNING step 12), and STATE does not record who wrote them. The NOTE names a `base_ref` that stayed.
  - The same ride deciding again, and a record that names no ride, drop nothing: whose the values are is the same ride's, or unknown.
  - A call without `--user-decision` leaves everything it does not name, as SPEC-0399 D2 says.
  - With `--user-decision undecided` the ride compared is the one in focus.
- D4 Technology extraction. `set-focus --type technology_extraction` exits 2 and writes nothing while another ride is in focus. TECH_EXTRACT names the refusal, and tells a dispatched subagent to skip its STATE steps. The guard is in the command because the prompt is not the only caller and an older copy already treats a refusal as "skip and say so".
- D5 Overlapping run. `append-run` still records a start before the end of the ride's previous run and prints one WARNING on stderr with both times. It is not refused: 333 of 2541 runs in this repository's ledger overlap an earlier run of the same ride, among them validation and review that ran side by side and runs recorded in one go afterwards. The command cannot tell those from a guessed start.
- D6 Ride shape. `set-strategy --ref` is checked like every other `--ref` (display id or slug, no bare YAML keyword), exit 2. The check moves into the shared resolver that `set-worktree` uses too. An empty focus value counts as no focus.
- D7 `clear-focus` writes `phase: closed` and `status: done` into the focused work item also when it lacks them, inside the item, with the same helper as `set-phase`. When there is no work item it says so. It no longer creates an empty `active_work_items` or `code_review` block.
- D8 Line endings stay as today: a refused call leaves every byte, a successful one stores the same content in a CRLF file as in an LF file and writes it with LF; only the writes of SPEC-0408 keep CRLF. Keeping CRLF in every write was built and taken back: on Windows the template and so a fresh STATE has CRLF, and at least five readers find nothing in such a file (live page, outcome check, test residue record, usage gate of the close, overview). Correcting them all is a change of its own.

Callers checked for the new refusals (D4, D6):

| Call | Callers | Result |
|---|---|---|
| `set-focus --type technology_extraction` | TECH_EXTRACT step 8 only | refused only over a ride, which is the defect |
| `set-strategy --ref` | INTAKE_COMMON, SKILL_INTAKE, PLANNING step 12, tests | all pass a ref that `set-focus` accepts |
| `reset-block ... --force <word>` | none; `check-role-output.mjs` admits `--force` only at the end | a word that is no block is now refused, was swallowed |

## Implementation strategy
- Strategy: tdd
- Rationale: protected state surface; every defect needs an observed RED on the current code.

## Isolation and review
- Worktree recommendation: required
- Worktree rationale: protected state engine (L3) while other rides are in flight.
- User decision: worktree
- Base ref: origin/main
- Worktree branch/path: fix/state-silent-harm in a linked worktree
- Inline review scope: branch diff against origin/main

## Acceptance Criteria Mapping
- Maps to: AC-001 (Will do 1)
  - Spec-AC-01: committed ledger lines stay, whatever name the ledger is given by.
  - Verification: `bash tests/skills/test-aai-reconcile-telemetry.sh`, exit 0.
- Maps to: AC-002 to AC-007 (Will do 1)
  - Spec-AC-02 to Spec-AC-07.
  - Verification: `bash tests/skills/test-aai-state.sh`, exit 0; the dispatch, metrics, autonomy, ride-status, ride-handoff, typed-writes and prompt-diet suites, exit 0.
- Maps to: AC-008 (Will do 1)
  - Spec-AC-08: refusals leave the bytes; successes change only their fields, also with CRLF.
  - Verification: `bash tests/skills/test-aai-state.sh`, exit 0; one full `tests/skills/test-framework.sh` run.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a ledger is named by a path that differs from its committed path but is the same file, reconcile-telemetry SHALL carry only its uncommitted lines, leave the committed bytes in every checkout and stage the committed path; a file Git does not track SHALL still be carried whole. | done | docs/ai/tdd/spec-state-commands-silent-harm/red-TEST-001.log, docs/ai/tdd/spec-state-commands-silent-harm/green-TEST-001.log | — | — |
| Spec-AC-02 | WHEN reset-block names two blocks and --force stands anywhere in the call the system SHALL reset both; without --force a passed block SHALL still be refused. | done | docs/ai/tdd/spec-state-commands-silent-harm/red-TEST-002.log, docs/ai/tdd/spec-state-commands-silent-harm/green-TEST-002.log | — | — |
| Spec-AC-03 | WHEN a decision replaces another ride's decision the system SHALL null the branch, path and inline review scope that the call does not name, keep every other field and name what it removed; the same ride, or a record without a ride, SHALL lose nothing. | done | docs/ai/tdd/spec-state-commands-silent-harm/red-TEST-003.log, docs/ai/tdd/spec-state-commands-silent-harm/green-TEST-003.log | — | — |
| Spec-AC-04 | WHILE a ride is in focus set-focus for technology extraction SHALL exit 2 without a write and name the ride. | done | docs/ai/tdd/spec-state-commands-silent-harm/red-TEST-004.log, docs/ai/tdd/spec-state-commands-silent-harm/green-TEST-004.log | — | — |
| Spec-AC-05 | WHEN a run starts before the previous run of its ride ended append-run SHALL store it and print one warning with both times. | done | docs/ai/tdd/spec-state-commands-silent-harm/red-TEST-005.log, docs/ai/tdd/spec-state-commands-silent-harm/green-TEST-005.log | — | — |
| Spec-AC-06 | WHEN the ride given to set-strategy is empty or malformed the system SHALL exit 2 without a write. | done | docs/ai/tdd/spec-state-commands-silent-harm/red-TEST-006.log, docs/ai/tdd/spec-state-commands-silent-harm/green-TEST-006.log | — | — |
| Spec-AC-07 | clear-focus SHALL write phase closed and status done into the focused work item also when it lacks them, and SHALL report only what it wrote. | done | docs/ai/tdd/spec-state-commands-silent-harm/red-TEST-007.log, docs/ai/tdd/spec-state-commands-silent-harm/green-TEST-007.log | — | — |
| Spec-AC-08 | A refused call SHALL leave STATE byte-identical, and a successful one SHALL store the same content in a file with CRLF line endings as in one with LF, and change only its own fields; one full sweep SHALL pass. | done | docs/ai/tdd/spec-state-commands-silent-harm/mutation-TEST-008.txt, docs/ai/tdd/spec-state-commands-silent-harm/green-TEST-008.log | — | — |

## Implementation plan
- `.aai/scripts/reconcile-telemetry.mjs` (D1), `.aai/scripts/state.mjs` (D2 to D7).
- `.aai/TECH_EXTRACT.prompt.md`, `.aai/STATE_FALLBACK.md`, the prompt-diet ledger entry and its pin.
- `docs/product/ride-status-and-resume.md`, `CHANGELOG.md`.

Seams: Planning writes and the later decision keep the same block (TEST-003 runs both CLIs in order); `state.mjs` writes what the dispatcher, ride-status and check-state read (TEST-003, TEST-007 and the dispatch suite); reconcile works on two real linked checkouts (TEST-001).

Registry items closed by this scope:

- fu-reconcile-path-case-reads-absent
- fu-reset-block-force-eats-block
- fu-worktree-decision-keeps-old-details
- fu-tech-extract-focus-clobber
- fu-append-run-started-guard
- fu-set-strategy-ref-shape
- fu-clearfocus-announces-unwritten-phase

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-reconcile-telemetry.sh | a ledger named through a link, and on a file system that ignores case in another letter case, keeps its committed bytes in source and destination, moves only the stranded line and stages the committed path; a staged change is still refused; an untracked ledger is carried whole; where case matters, a second file that differs only in case is its own ledger | reconcile-telemetry.mjs `sed:s/a\.ino === b\.ino/false/` | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-state.sh | four positions of --force reset a passed validation and a failed review and record both as forced; no --force, or a word that is no block, is refused | state.mjs `sed:s/!BOOL_FLAGS\.has\(key\)/true/` | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/test-aai-state.sh | after ride A decided and ride B planned, B's bare decision changes exactly the decision, its ride and A's three details, compared with an expected file in LF and CRLF; named values win; the same ride and a record without a ride lose nothing; undecided drops A's details too | state.mjs `sed:s/recorded !== ride/false/` | green |
| TEST-004 | Spec-AC-04 | integration | tests/skills/test-aai-state.sh | the call that TECH_EXTRACT names is refused over a ride, recorded with no ride and over an extraction; a ride still replaces a ride | state.mjs `sed:s/type === 'technology_extraction'(?= &&)/false/` | green |
| TEST-005 | Spec-AC-05 | integration | tests/skills/test-aai-state.sh | an overlapping start is stored with one warning; the first run, a run starting at the second the previous one ended, and another ride's runs give none | state.mjs `sed:s/Date\.parse\(started\) < last\.ended/false/` | green |
| TEST-006 | Spec-AC-06 | integration | tests/skills/test-aai-state.sh | empty, blank, malformed and keyword refs exit 2 with the file unchanged; a display id and a slug are stored | state.mjs `sed:s/const explicitRef = refFlag\(/const explicitRef = strFlag(/` | green |
| TEST-007 | Spec-AC-07 | integration | tests/skills/test-aai-state.sh | an item without phase and status gets both inside its own lines; with no item, an empty list or no list only the focus changes and the message says so | state.mjs `sed:s/bl\.splice\(at, 0, .    \$\{name\}: \$\{value\}.\)/void 0/` | green |
| TEST-008 | Spec-AC-08 | integration | tests/skills/test-aai-state.sh | seven commands in a row on an LF and a CRLF copy of one file give the same bytes | lib/state-core.mjs `sed:s/content\.replace\(\/\\r\\n\/g, '\\n'\)/content/` | green |

Residual risks:

- A `base_ref` left by the previous ride stays when the new ride had no Planning step that wrote its own. The NOTE names it; STATE cannot tell the two cases apart.
- Details stay when the record names no ride (written before SPEC-0399, or after `undecided`).
- A wrong start is named, not prevented, and cannot be corrected afterwards: `amend-run` fills only tokens.
- `check-state.mjs --repair` is not guarded against a dispatched subagent. Test suites run it on a fresh checkout, so a guard would refuse calls that work today; the prompt now tells a subagent not to run it.
- File identity relies on device and file number. On a file system that reports none, a ledger under a name Git does not track is refused (exit 3) with that reason, also when Git tracks it under no name: which of the two it is cannot be known.

## Verification
- `bash tests/skills/test-aai-reconcile-telemetry.sh`, `bash tests/skills/test-aai-state.sh`, the suites named above, one full sweep. RED and GREEN logs under `docs/ai/tdd/spec-state-commands-silent-harm/`.
- Windows and Linux file systems: CI. Locally macOS, and a case-sensitive volume by hand.

## Evidence contract
Each validation, TDD and review artifact records ref_id, the Spec-AC and TEST ids, the command, the exit code, the evidence path and the commit.
