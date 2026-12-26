---
id: spec-typed-scope-and-waiver-writes
type: spec
number: 408
status: done
mutation_gate: v1
frozen_sha256: d1a77c8bc0ac14c764520978a30a84f576c836f9bd0ac2f08fc0a09965592e0f
ceremony_level: 3
user_visible: true
product_doc: docs/product/typed-review-scope-and-waiver.md
links:
  requirement: typed-scope-and-waiver-writes
  rfc: RFC-0016
  pr:
    - 788
  commits: []
---

# The review scope and the validation waiver are written once and read one way

SPEC-FROZEN: true

## Links

- Requirement: typed-scope-and-waiver-writes (docs/issues/CHANGE-0314-typed-scope-and-waiver-writes.md)
- Umbrella: docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md, phase C, and the status row of phase B
- Patterns followed: `human_input.options` (a structured list written by `state.mjs` with quoted items), `spec-amend.mjs add --signoff owner --authority` (an owner claim names its evidence)
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (chat answer "1" to the scope table)

### Will do
- Typed writes for the review scope and the validation waiver, with matching readers.
- Correct the RFC-0016 status of phase B.

### Won't do
- Weaken the uniqueness of document numbers, or change who may waive what.
- Migrate existing STATE files.
- Change which findings block a pull request (RFC-0016 phase D).

### Behaviour changes
- An ambiguous scope is refused when it is written instead of failing later.

## Reproduction (origin/main e5437af3, 2026-12-24)

- `set-code-review --scope "docs/my file.md"` stores text that `check-committed-scope.mjs` reads as `docs/my` and `file.md`; `--scope "a.md;b.md"` is one path `a.md;b.md`.
- The two readers disagree on the same text: `check-committed-scope.mjs` splits on whitespace and commas, `lib/product-doc-decision.mjs` on whitespace only, so `a.md,b.md` (a common stored shape) is two paths for one and nothing for the other. The second also drops every non-ASCII path.
- `app/[...slug]/page.tsx` is read as a diff range by both.
- `validation-waiver.mjs` has no write operation; `by=`, `ref=`, `at=` and the quoted reason are typed inside `--notes`.

## Writers and readers

`code_review.scope`, code:

| Place | Role | Change |
|---|---|---|
| `state.mjs set-code-review` | writer | adds `--scope-path`, checks `--scope` (D1, D2) |
| `unattended-gate.mjs` HITL-8 | composes the write command | an ambiguous answer gives no command, so the ride parks |
| `check-committed-scope.mjs` | reader | shared reader |
| `lib/product-doc-decision.mjs` | reader (used by `close-work-item.mjs` and `product-doc-check.mjs`) | shared reader |
| `metrics-flush.mjs` | keeps the field on a partial flush, nulls it on a full reset | none: both act on the whole field; tested |
| `ride-handoff.mjs` | copies the block line by line | none; tested |
| `state.mjs reset-block`, `check-state.mjs` | leave or accept the field | none; tested |
| `check-role-output.mjs` | admits returned `set-code-review` commands | none: `--scope-path` is an ordinary repeated flag; tested |
| `lib/check-binding.mjs`, `lib/recheck.mjs`, `orchestration-dispatch.mjs`, `ride-status.mjs`, `aai-live-serve.mjs`, `generate-overview.mjs`, `merge-policy.mjs`, `pre-commit-checks.sh` | read other fields of the block | none |

`code_review.scope`, prompts: PLANNING step 12 and SKILL_HITL HITL-8 (write it), IMPLEMENTATION step 10 and the SKILL_CODE_REVIEW state command (write it with `--scope`; unchanged, an ambiguous value is refused there with the `--scope-path` remedy), SKILL_PR step 1 and SKILL_LOOP step 2b and 3b (read it), STATE_FALLBACK (hand edit). An agent reads either form as YAML.

Not this field: `worktree.inline_review_scope` is text for agents, no script parses it; the spec bullet `Inline review scope` is edited by `spec-scope-edit.mjs`. Both stay as they are.

The waiver record: written by hand through `set-validation --notes` and now by the typed command; carried by `metrics-flush.mjs` (`formatWaiver`, twice) into the ledger or the reset note; read by the gate in `validation-waiver.mjs` (SKILL_PR precondition), `metrics-flush.mjs`, `generate-factory-report.mjs`; its grammar line is checked by `canon.mjs`.

## Design

- D1 Stored form. A scope is stored in one of two shapes under the same key, told apart by YAML type:
  - path list: `scope:` followed by one item per line, exactly four spaces, `- ` and a JSON-quoted string. Every item is one literal repository-relative path, never a range or a pattern. Written by `set-code-review --scope-path <path>`, repeated.
  - text: the folded scalar of today, written by `--scope`.
  - A `scope:` with nested lines that are not all in the exact list shape, or with further lines under a one-line value, or with lines cut off from it by a comment at the key or the margin, is unreadable: the readers name it and take nothing from it, never a part of it.
  - In a STATE file in the form the AAI tools write, a scope write or clear changes only the scope entry (its key line and the deeper lines under it), the two stamps `scope_ref_id` and `updated_at_utc`, and the other fields the same command names. A CRLF file keeps its line endings.
  - Many hand edits are recognised, and then the command exits 1, names the lines and changes nothing: lines that YAML may still count to the scope, a comment inside the entry, a scope key that stands twice or is quoted, a tag or anchor, a value that does not end in its own lines, a key that is text inside another value, mixed line endings, invalid UTF-8.
  - Limit (owner choice 2026-12-25, "Zapsat jako omezení (Recommended)"): this does not hold for every hand-edited STATE file. There a scope write may land in the wrong block, add a second key or leave a file that is no longer valid YAML, and still exit 0. Examples, not a complete list; `state.mjs` on main does the same with them:
    - The block after `code_review` has a key like `last_validation :` or `"last_validation":`: a stamp or a field that is not there yet can go into that block.
    - The scope key is written as `? scope`: a second `scope:` is added.
    - The key `code_review` is quoted, has a space before the colon or uses `? `: a second `code_review:` block is added and hides the first. With all fields in one `{...}` line under the key the file no longer parses.
    - A `---` or `...` line stands right after the block: a field that is not there yet goes below it, and the file no longer parses.
    - The last value of the block is `|+` or `>+` text that ends in blank lines: a field that is not there yet goes above them, so the text loses them.
  - Rule for validation and review: a scope write that goes wrong on a STATE shape that no tool writes is a follow-up and does not block. These block: a STATE file written by the tools is damaged or refused, a recorded FAIL is waived, or a waiver write changes a foreign entry.
- D2 What a write refuses, exit 2, nothing written, with the `--scope-path` remedy where it helps.
  - `--scope-path`: an empty value, a control character or line separator, text that is not well-formed Unicode, leading or trailing whitespace, a backslash, an absolute path or a drive prefix, an empty, `.` or `..` segment. One trailing `/` (a directory) is allowed. `--scope-path` with `--scope` or `--clear scope` is refused.
  - `--scope` is ambiguous when:
    - it contains `;`, a backslash, `*`, `?` or a control character other than a tab or a line break;
    - a token starts or ends with a quote character, which is an attempt to quote a path;
    - it names, at the start of a token, an existing file or directory whose name contains whitespace or a comma;
    - a token reads as a range and a file of that name exists.
- D3 One reader, `lib/review-scope.mjs`, for both scripts. Text splits on whitespace and commas. A token is a range only when it is `A..B`, `A...B`, `A...` or `...B` (Git reads a missing side as `HEAD`) and every given side can be a Git revision (none of the characters Git forbids in a revision, no side that starts with `-`, `/` or `.` or ends with `/` or `.`); every other token is a path, a leading `./` removed, a token starting with `-` ignored by the product-doc reader as today. Plain words stay tokens, so descriptive texts in use today are stored and read as before.
- D4 Waiver command. `validation-waiver.mjs write --by operator|agent --ref <ref> --at <UTC> --reason-file <path|-> [--authority-file <path|->] [--state <path>]`.
  - Every element is required and has no default. `--by operator` also requires the authority text, which says where the owner decided; `--by agent` refuses it. That is stricter than typing the record by hand, and the hand route stays as it is.
  - Free text travels by file or standard input, never as an argument. UTF-8 (with or without a byte order mark) and UTF-16 with a byte order mark are read; anything else is refused. Surrounding whitespace is removed; the text must be one line without control characters, and without a second record. The reason cannot hold a double quote because the record grammar cannot.
  - The record comes from `formatWaiver`, unchanged. The write is `state.mjs set-validation --status not_run --ref <ref> --notes "<record> Owner authority: <text>" --keep-verdict`, started without a shell, so every guard of the state writer applies.
  - The command and `state.mjs set-validation --keep-verdict` accept STATE only in the exact form the AAI tools write; everything else is refused before the write, exit 1, with the number and text of the first line that does not fit and the way to correct it (owner choice 2026-12-25, "Přijmout jen přesný tvar"). One function, `readVerdicts` in `lib/state-engine.mjs`, reads that form:
    - The whole file: every line at the margin is a comment or a plain `key:` with an optional value, no key twice, and no indented line that belongs to no key.
    - `last_validation` and `metrics`: `key:` alone on its line, one field per line, two spaces per level, only the keys the tools write there, each once. A value is a plain or single-quoted scalar as `state.mjs` writes it, a `>-` text, a list of such scalars, or `[]`. So a merge key, an anchor, a tag, a flow value, a quoted key, a space before a colon, a comment or a blank line inside the block, and an unknown key are all refused.
    - Three more forms are accepted because older AAI versions wrote them: `work_items: {}`, `validator_ref` with the note `"No validation run yet."`, and a run `note: >-` without text. A file without `metrics` has no ride records and is accepted.
    - Every other ride's record in `metrics` has to fit too, because a line that cannot be read there could hide the ride's own record.
  - The status in `last_validation` and in the ride's own record under `metrics.work_items` (which another ride's flush leaves behind) must then be `not_run`, or the own record absent. A recorded FAIL is never waived by this command; after a remediation the ordinary reset to `not_run` clears it. The `verdict` fields of `agent_runs` are history and do not count.
  - The write changes `status`, `run_at_utc`, `ref_id` and `notes` of `last_validation`, the ride's own `validation` record and `updated_at_utc`, and nothing else; the limit of D1 does not apply to it, because a STATE file in another form is refused. CRLF, mixed line endings and invalid UTF-8 are treated as in D1. The checks of the form, the verdict and the focus run on the content the same call writes back, so a verdict recorded or a focus moved meanwhile refuses the write.
  - So that the tools write only that form, `append-run` leaves out an empty or blank `--note` (it wrote `note: >-` without text), and a bare carriage return in any free text of `state.mjs` counts as a line break (it put the rest of the text at the margin). One bound stays: a value that holds U+0085, U+2028 or U+2029 is still stored as given by the other `state.mjs` commands, and the waiver command refuses such a line in `last_validation` or `metrics`, because some YAML readers break it there.
  - Refused before the write: a ride that is not the focused one, a time more than 300 s ahead.
  - After the write the command reads the STATE back through the gate and fails unless the gate opens with the same values. It prints the stored record. Replaced notes are printed, never dropped silently.
- D5 RFC-0016. Phase C is marked done by this change. Phase B is `partly delivered`: see Findings.

## Findings: RFC-0016 phase B against the code

| RFC text | State | Evidence |
|---|---|---|
| Single ref: create-only push without `--atomic`, unique commit, empty lease, collision detection | delivered | SPEC-0326 (PR 607); probe: a server without atomic support accepts a single ref |
| Coupled family stays atomic, or follows a defined contract without it | delivered | SPEC-0326 keeps `--atomic`; SPEC-0320 (PR 598) defines the Azure sequence with release; probe: another server without atomic support reserves nothing and the draft stays provisional |
| Bounded network operations | delivered | SPEC-0326: one deadline for every push, fetch and lookup |
| Timeout and collision are distinguished | delivered | SPEC-0326: timeout named with its operation, ownership read back |
| Unsupported capability, permission and connectivity are distinguished; the attempted operation is named | open | probes: all three give the same `reservation push failed` warning with Git's own text; the operation is named only on a timeout or when Git prints nothing |

## Implementation strategy

- Strategy: tdd
- Rationale: protected state surface; every reader and refusal needs an observed RED on the current code.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: protected state engine (L3) while other rides are in flight.
- User decision: worktree
- Base ref: origin/main
- Worktree branch/path: change/typed-scope-and-waiver-writes in /Users/ales/Projects/aai-worktrees/typed-writes
- Inline review scope: branch diff against origin/main

## Acceptance Criteria Mapping

- Maps to: AC-001 (Will do 1)
  - Spec-AC-01: a path list comes back byte-identical in both readers and survives the other writers of the block.
  - Verification: `bash tests/skills/test-aai-typed-writes.sh`, exit 0.
- Maps to: AC-002 (Will do 1)
  - Spec-AC-02: stored text keeps its reading, the two readers agree. Spec-AC-03: ambiguous input is refused before a write.
  - Verification: the same suite, plus `test-aai-state.sh`, `test-aai-hygiene-pack.sh`, `test-aai-close-work-item.sh`, `test-aai-unattended.sh`, exit 0.
- Maps to: AC-003 (Will do 1)
  - Spec-AC-04 and Spec-AC-05: the waiver command writes a record the gate opens on, and refuses what is missing or not waivable.
  - Verification: the same suite, plus `test-aai-pr-waiver.sh`, exit 0.
- Maps to: AC-004 (Will do 1)
  - Spec-AC-06: `tests/skills/typed-writes.Tests.ps1` passes under both engines in the job `windows-5_1`.
  - Verification: the job result on the pull request; locally the same file under pwsh 7.
- Maps to: AC-005 (Will do 2)
  - Spec-AC-07: the phase B row.
- Maps to: AC-006
  - Spec-AC-08: one full `tests/skills/test-framework.sh` run.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a scope is written with set-code-review --scope-path the system SHALL store one quoted item per path, and check-committed-scope and the product-doc reader SHALL each return exactly those paths, including names with spaces, commas, semicolons, quotes, brackets, two dots and non-ASCII letters, also after a partial flush, a block reset and a ride handoff. | done | docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-001.log, docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-002.log | — | — |
| Spec-AC-02 | WHEN STATE holds a text scope the two readers SHALL return the same paths and ranges, with the paths and ranges of today for whitespace, comma and range forms, and SHALL name a list that is not in the exact stored shape and take nothing from it. | done | docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-003.log, docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-004.log | — | — |
| Spec-AC-03 | WHEN a scope is ambiguous or a list path is not a plain repository-relative path set-code-review SHALL exit 2 naming the cause and the remedy with STATE byte-identical, and the unattended gate SHALL offer no write command for it. | done | docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-005.log, docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-008.log | — | — |
| Spec-AC-04 | WHEN validation-waiver.mjs write gets actor, ride, time, reason and for an operator the owner authority it SHALL store the formatWaiver record through state.mjs and the gate SHALL open with the same values. | done | docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-006.log | — | — |
| Spec-AC-05 | WHEN an element is missing, the text cannot be stored unchanged, the verdict is not not_run, STATE is not in the exact form the AAI tools write, the ride is not in focus or the caller is a subagent the waiver command SHALL exit non-zero with STATE byte-identical. | done | docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-007.log | — | — |
| Spec-AC-06 | WHEN both writes run from Windows PowerShell 5.1 and PowerShell 7 in the existing Windows job the readers SHALL return the same paths and the same reason. | done | ps1-quality job windows-5_1 160349925757 on PR 788 at ef3cb32d (239 Pester tests passed under each engine); docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-010.log | — | — |
| Spec-AC-07 | The RFC-0016 row of phase B SHALL name the changes that delivered it and list the undelivered diagnostics as open. | done | docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-009.log | — | — |
| Spec-AC-08 | The prompts that write the scope or check the waiver SHALL name the typed form, and one full sweep SHALL pass. | done | docs/ai/tdd/spec-typed-scope-and-waiver-writes/green-TEST-011.log; full sweep test-20261225-214924 rc 0 at c72c6de9 | — | — |

## Implementation plan

- New `.aai/scripts/lib/review-scope.mjs` (classified core in `.aai/system/PROFILES.yaml`): reader, list lines, path check, text check.
- `.aai/scripts/state.mjs`, `check-committed-scope.mjs`, `lib/product-doc-decision.mjs`, `unattended-gate.mjs`, `validation-waiver.mjs`.
- `.github/workflows/ps1-quality.yml`: the two path lists gain the scope library and the waiver script.
- Prompts: PLANNING, SKILL_HITL, SKILL_PR, STATE_FALLBACK, the prompt-diet ledger entry and its pin.
- `docs/product/typed-review-scope-and-waiver.md`, `docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md`, `CHANGELOG.md`, `tests/skills/suite-map.yaml`.

Seams: `state.mjs` writes what two scripts read (TEST-001, TEST-003 run the real CLIs); the waiver command writes through `state.mjs` what the gate, the flush and the factory report read (TEST-006); PowerShell passes what Node stores (TEST-010).

Registry items closed by this scope:

- none

## Test Plan

All rows live in `tests/skills/test-aai-typed-writes.sh` unless a mutation names another target.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-typed-writes.sh | real CLIs in a Git repository: a list with spaces, comma, semicolon, quotes, hash, brackets, two dots, non-ASCII and a directory is stored, check-state accepts it, check-committed-scope checks every path clean and reports a changed one by its exact name, the product-doc reader returns the same list | review-scope.mjs `sed:s/JSON\.parse\(m\[1\]\)/m[1]/` | green |
| TEST-002 | Spec-AC-01 | integration | tests/skills/test-aai-typed-writes.sh | the stored list is unchanged after reset-block, a partial flush and a handoff to a worktree; a later --scope replaces it whole and --clear scope nulls it; check-role-output admits a returned --scope-path command | state.mjs `sed:s/scopeListLines\(2, 'scope', scopePaths\)/scopeListLines(2, 'scope', scopePaths.slice(1))/` | green |
| TEST-003 | Spec-AC-02 | integration | tests/skills/test-aai-typed-writes.sh | hand-written STATE texts (folded with spaces, commas without spaces, quoted inline, range, range plus path, leading ./, bracketed dots, prose, non-ASCII) give the same expected entries in both readers | review-scope.mjs `sed:s/\[\\s,\]\+/\\s+/` | green |
| TEST-004 | Spec-AC-02 | integration | tests/skills/test-aai-typed-writes.sh | a list with an unquoted item, a wrong indent or a stray line is named as unreadable by both readers, no path is taken from it, strict mode fails | review-scope.mjs `sed:s/if \(!m\) return unreadable/if (!m) continue; if (false) return unreadable/` | green |
| TEST-005 | Spec-AC-03 | integration | tests/skills/test-aai-typed-writes.sh | every refusal of D2 exits 2 with its cause and leaves STATE byte-identical; neighbouring valid texts (prose, ranges, comma list, apostrophe inside a name, words of a spaced path that does not exist) are stored | review-scope.mjs `sed:s/const AMBIGUOUS = .*/const AMBIGUOUS = [];/` | green |
| TEST-006 | Spec-AC-04 | integration | tests/skills/test-aai-typed-writes.sh | a record written from a file and from standard input, in UTF-8, UTF-8 with mark and UTF-16 with mark, opens the gate with the exact actor, ride, time and reason; the authority text is stored beside it; a flush of another ride keeps the record; replaced notes are printed | validation-waiver.mjs `sed:s/utf-16le/latin1/` | green |
| TEST-007 | Spec-AC-05 | integration | tests/skills/test-aai-typed-writes.sh | each missing element, authority with an agent, a double quote, two lines, a second record, invalid UTF-8, an impossible or future time, a fail or pass verdict in last_validation or only on the ride itself, a foreign ride and AAI_ROLE=subagent exit non-zero with STATE byte-identical; every form the tools write is accepted, also after an empty or blank value for each optional flag; each other spelling in the test's table is refused with its line named | state.mjs `sed:s/flags\.keep_verdict !== undefined/false/` | green |
| TEST-008 | Spec-AC-03 | integration | tests/skills/test-aai-typed-writes.sh | unattended-gate HITL-8 gives an empty target command for an ambiguous answer and the usual one for a plain path list | unattended-gate.mjs `sed:s/scopeTextProblem\(answer, process\.cwd\(\)\)/null/` | green |
| TEST-009 | Spec-AC-07 | static | tests/skills/test-aai-typed-writes.sh | the phase B row names SPEC-0320 and SPEC-0326 and is not marked not started | RFC-0016-downstream-pr-ceremony-reliability.md `sed:s/SPEC-0326/SPEC-9999/g` | green |
| TEST-010 | Spec-AC-06 | static | tests/skills/test-aai-typed-writes.sh | the Pester file covers both writes without a skip and the workflow path lists name it and the two scripts; where pwsh and Pester exist the file is run | typed-writes.Tests.ps1 `sed:s/--scope-path/--scope/g` | green |
| TEST-011 | Spec-AC-08 | static | tests/skills/test-aai-typed-writes.sh | PLANNING, SKILL_HITL and STATE_FALLBACK name --scope-path, SKILL_PR names the waiver write command | PLANNING.prompt.md `sed:s/--scope-path/--scope/g` | green |

Residual risks:

- A path with a space or comma that does not exist yet, typed with `--scope`, still reads as two paths; the write cannot know, and `check-committed-scope --strict` then fails on the parts.
- Windows PowerShell 5.1 turns non-ASCII text piped to a program into `?` unless `$OutputEncoding` is set. The command cannot see that; it prints what it stored, and the documented route is a file.
- Windows PowerShell 5.1 drops a double quote inside an argument to a program. The Windows test has no such path (Windows file names cannot hold one); that case is proven under Node only.
- `--scope-path` stores any literal path, also one that looks like a range (`main...HEAD`) or a pattern (`src/*.md`); a missing one is named by the later check. `--scope` does not notice an existing path with a space written in another letter case, after a bracket or with a doubled `/`.
- The limit of D1 for a hand-edited STATE file. Known examples are tracked as `fu-scope-write-kept-blank-lines`, `fu-scope-write-block-spelling`, `fu-scope-write-document-mark` and `fu-scope-write-hand-spelled-keys`.
- Control characters, U+0085, U+2028 and U+2029 in values of the other `state.mjs` commands are stored as given, as on main; a strict YAML parser then rejects the file or reads the text differently (`fu-state-text-control-characters`). None of the real STATE files measured holds one.
- The waiver command refuses a STATE file edited by hand in `last_validation` or `metrics`, even when the edit is harmless. Measured on 426 different STATE files of this machine: 411 accepted; 6 refused because they have no `last_validation`; 8 refused for keys, comments or quotes that no AAI version writes; 1 refused because an old AAI version left it as invalid YAML (`work_items:` twice).
- The characters U+FFFE and U+FFFF in a waiver reason, an authority text or a `--scope` text are stored as given, and a strict YAML parser then rejects the STATE file (`fu-state-text-noncharacters`). `--scope-path` escapes them.
- Scripts from before this change read a path list as an empty scope: `check-committed-scope` says there is nothing to check and exits 0 unless `--strict` is given (`fu-old-scripts-read-scope-list-empty`). Update all scripts of a project together.
- The authority text is a claim, as `by=operator` is today. It lives in `last_validation.notes`; the ledger keeps the record without it.

## Verification

- Commands: the suites named above, `node .aai/scripts/spec-lint.mjs`, one full sweep.
- Evidence artifacts: docs/ai/tdd logs and mutation records (local, gitignored).
- PASS criteria: all TEST-xxx green and all Spec-AC in a terminal status.
