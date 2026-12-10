---
id: spec-nested-wait-in-subagent-contract
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: b73551801aeadea004d51156a8a76024b6eec2528e0da20d289e302b1cc60e09
ceremony_level: 2
links:
  requirement: nested-wait-in-subagent-contract
  intake: docs/issues/ISSUE-DRAFT-nested-wait-in-subagent-contract.md
  rfc: null
  pr: []
  commits: []
---

# A dispatched role waits for its own sweep in the foreground

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-nested-wait-in-subagent-contract.md` (live recurrence 2026-12-09: the Validation child of the aai-live ride backgrounded its full sweep and ended its turn).
- Canonical rule this scope carries to every dispatched role: `.aai/SUBAGENT_PROTOCOL.md` `## Nested dispatch` (SPEC-0352, PR #642).
- Precedent for shape and companion obligations: `docs/specs/SPEC-0352-spec-nested-ride-stalls-on-background-child.md`, commit 3a2fa0ee.
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: `fu-nested-wait-in-subagent-contract` (P2, filed from review NB-1 of nested-ride-stalls-on-background-child; `node .aai/scripts/follow-ups.mjs list` holds no other open item on nested waits, background sweeps or stalled roles).

## Implementation strategy

- Strategy: tdd
- Rationale: the defect is prompt text, and the owner requires corpus tests that are RED on the current text and GREEN after the fix. TEST-5474, TEST-5475, TEST-5476, TEST-5477 and TEST-5479 are written first and observed failing on the pre-change tree; the background-wording scan TEST-5478 is a guard row that is green on the current text (the check found no such wording) and proves bite through its planted fixture and its mutation record. No intake-sourced strategy choice exists in STATE (the intake says "Implementation mode: Planning decides").

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in the dedicated worktree `/Users/ales/Projects/aai-worktrees/nested-wait-in-subagent-contract` on branch `fix/nested-wait-in-subagent-contract`.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/SUBAGENT_CONTRACT.md`, `.aai/VALIDATION.prompt.md`, `tests/skills/test-aai-downstream-autopilot.sh`, `tests/skills/suite-map.yaml`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-suite-reuse.sh`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3` (docs/ai/docs-audit.yaml), but the change alters the per-dispatch payload every role in every consumer project receives, so the full pipeline applies.

## Scope

1. `.aai/SUBAGENT_CONTRACT.md` gains exactly one line, the owner's sentence plus the pointer, placed in `## Standing hazards` directly after the line that begins `These bind YOU on every dispatch` (same paragraph, no new blank line, so the file grows by one line, 80 to 81):

   `Run every test sweep and long command in the foreground and wait for its result within this turn; never end your turn while a command or child you started is still running. A full sweep can take 70 minutes: wait in bounded foreground polls (SUBAGENT_PROTOCOL.md "Nested dispatch").`

   It is not a `- HAZ-` line and not a markdown bullet: the declared `standing_hazards: 5` count in `.aai/system/CANON.yaml` and the canon duplicate-rule scan (bullet lines) stay untouched. It names no harness tool, flag or parameter. The 84-line headroom guard (`tests/skills/test-aai-role-output.sh` TEST-020) and the 90-line cap (TEST-010 there, hygiene-pack test_080) keep holding.
2. `.aai/VALIDATION.prompt.md` step 5 c2, at the point where it runs the full sweep, changes `Windows. Record it there with` to `Windows; wait for it in the foreground (SUBAGENT_CONTRACT.md). Record it there with` (same line, about +54 B). The pointer does not copy the contract line.
3. Role-prompt check (recorded here, no edit): `/usr/bin/grep -n -i -E "background|async|detach|poll|wait|concurren|in parallel|end (your|the) turn|run_in"` over `.aai/IMPLEMENTATION.prompt.md`, `.aai/REMEDIATION.prompt.md`, `.aai/SKILL_CODE_REVIEW.prompt.md` and `.aai/SKILL_TDD.prompt.md` found one hit only, SKILL_CODE_REVIEW line 84 "concurrency, error handling" (a review dimension, not a sweep instruction). None of the four has wording that allows backgrounding a sweep, so none gets a pointer: each receives the contract line through every dispatch (`canon.mjs build` assembles the contract section first for all six roles). VALIDATION's only `detach` hits name a detached git checkout, not a background process. TEST-5478 turns this check into a standing guard.
4. `tests/skills/suite-map.yaml` row `aai-downstream-autopilot` gains two globs, `.aai/SUBAGENT_CONTRACT.md` then `.aai/VALIDATION.prompt.md`, placed directly after its `      - .aai/SKILL_ISSUES.prompt.md` line.
5. `tests/skills/test-aai-downstream-autopilot.sh` gains TEST-5474 to TEST-5479 (ids checked free with `git grep` in this worktree, the main checkout and every sibling worktree under `/Users/ales/Projects/aai-worktrees/`), each registered in `main()` after `test_5473_changelog_entry`.
6. Companion obligations and budget pins. Only `.aai/VALIDATION.prompt.md` is inside the `.aai/*.prompt.md` glob; `.aai/SUBAGENT_CONTRACT.md` is outside that glob and outside TEST-010's extra accounting (INTAKE_COMMON, STATE_FALLBACK, ROLE_COMMON), so its bytes carry no ledger cost (precedent: ledger entry `single-writer-canon-contradiction`). Planning read each pin named in the dispatch and the suites selected for the two touched files:
   - Credit needed, folded into scope:
     - `tests/skills/lib/prompt-diet-ledger.sh`: one `JUSTIFIED_ADDITIONS` entry starting `"<N> nested-wait-in-subagent-contract VALIDATION.prompt.md <before> -> <after>`, N the measured VALIDATION growth.
     - `tests/skills/test-aai-prompt-diet.sh` TEST-012: a dated comment line and `want_growth` raised by N.
     - `tests/skills/test-aai-suite-reuse.sh` TEST-3278: a dated credit comment and a `+ N` term appended as the last term of the `was=$((was + ...))` sum.
     - `tests/skills/test-aai-prompt-diet.sh` TEST-3837: it measures SKILL_PR plus VALIDATION bytes against a stored base, so `+ N` is appended as the last term of its `base_bytes` sum with a comment line naming this ride (a pin the dispatch did not list; found by reading the suites `select-suites.mjs` selects for a VALIDATION diff).
   - Checked, no edit: TEST-2824 and TEST-4134 (`test-aai-prompt-diet.sh`) and TEST-2923 (`test-aai-merge-cleanup.sh`) subtract every ledger entry appended after their own, so an in-glob growth credited by a new entry nets to zero; ride-state-handoff TEST-013 measures SKILL_WORKTREE plus SKILL_SHIP and TEST-3410 (`test-aai-retired-loop-runner.sh`) measures SKILL_LOOP plus BOOTSTRAP_DIFF, none touched; TEST-697 is a floor (`disk >= after`) and verify-gate TEST-006 is a floor; git-ref-guard TEST-312 accepts a credit move paid by an added entry; `canon.mjs build` byte ceiling 150000 against a largest payload of 48718 B (Validation); recheck TEST-2715 ratio 0.347 for Code Review against a 0.40 limit, about 0.352 after +282 B.
   - No new `.aai/**` file, so no PROFILES.yaml entry.
7. `CHANGELOG.md` gets one entry under its own heading `## [unreleased] — fix: a dispatched role waits for its own sweep in the foreground`, inserted above the existing `[unreleased] —` entries with a short body.

Out of scope: any hook or script that detects a backgrounded sweep; changes to `.aai/SUBAGENT_PROTOCOL.md` (its rule is already correct); pointers in IMPLEMENTATION, REMEDIATION, SKILL_CODE_REVIEW and SKILL_TDD (no wording to correct).

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Expected behavior bullet 1 (contract line with pointer, not a hazard) | Spec-AC-01 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5474_contract_foreground_wait_line` | Exit 0; exactly one contract line holds every required phrase and the pointer, it is not a bullet, the file has at most 84 lines and five `- HAZ-` lines, no harness tool name, and no other `.aai` file repeats the line. RED on the pre-change tree. |
| Expected behavior bullet 2 (VALIDATION points at the rule) | Spec-AC-02 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5475_validation_c2_points_at_contract` | Exit 0; the c2 unit holds the pointer after the full-sweep command. RED on the pre-change tree. |
| Expected behavior bullet 3 (every role gets the line through dispatch) | Spec-AC-03 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5476_every_role_payload_carries_wait_line` | Exit 0; `canon.mjs build` succeeds for every role in CANON.yaml and each payload holds the line exactly once. RED on the pre-change tree. |
| Verification bullet 1 (suite runs for the touched files) | Spec-AC-04 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5477_suite_map_selects_for_contract_and_validation` | Exit 0; `select-suites.mjs` prints `SELECTED aai-downstream-autopilot` for a SUBAGENT_CONTRACT.md diff alone and for a VALIDATION.prompt.md diff alone. RED on the pre-change tree. |
| Expected behavior bullet 3 (the four role prompts and VALIDATION hold no backgrounding wording) | Spec-AC-05 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5478_role_prompts_never_allow_background_sweep` | Exit 0; zero scanner hits in the five role prompts and exactly one hit on a planted fixture. Guard row, bite through the mutation record. |
| Verification bullet 3 (prompt growth credited 1:1) | Spec-AC-06 | `bash tests/skills/test-aai-prompt-diet.sh` and `bash tests/skills/test-aai-suite-reuse.sh test_3278_canon_wording` | Both exit 0 with the new ledger entry, the bumped TEST-012 pin, the TEST-3837 term and the dated TEST-3278 credit, each equal to the measured VALIDATION growth. |
| Consumer-visible change recorded | Spec-AC-07 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5479_changelog_entry` | Exit 0; exactly one heading line with the title in Scope item 7, under `[unreleased]` or, after a release rollup, its dated `[vYYYY.MM.DD]` form. RED on the pre-change tree. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | `.aai/SUBAGENT_CONTRACT.md` SHALL hold exactly one line that contains `in the foreground`, `within this turn`, `never end your turn while a command or child you started is still running`, `70 minutes`, `bounded foreground polls` and `SUBAGENT_PROTOCOL.md "Nested dispatch"`; that line SHALL NOT start with `- `; the file SHALL have at most 84 lines and exactly five lines starting `- HAZ-`; the line SHALL name none of `run_in_background`, `spawn_agent`, `SendMessage`, `Agent tool`, `Task tool`; and no other file under `.aai/` SHALL contain the phrase `never end your turn while a command or child you started is still running`. | done | docs/ai/tdd/nested-wait-in-subagent-contract/red-5474.log, docs/ai/tdd/nested-wait-in-subagent-contract/green-5474.log, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-5474.txt | — | |
| Spec-AC-02 | The c2 unit of `.aai/VALIDATION.prompt.md` (from the line starting `   c2)` to the line starting `   c3)`) SHALL contain `wait for it in the foreground (SUBAGENT_CONTRACT.md)`, and that text SHALL occur after the first `aai-run-tests.sh bash tests/skills/test-framework.sh` in the unit. | done | docs/ai/tdd/nested-wait-in-subagent-contract/red-5475.log, docs/ai/tdd/nested-wait-in-subagent-contract/green-5475.log, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-5475.txt | — | |
| Spec-AC-03 | WHEN `node .aai/scripts/canon.mjs build --role <R> --ref x` runs for each role declared under `roles:` in `.aai/system/CANON.yaml`, each build SHALL exit 0 and its payload SHALL contain the line `never end your turn while a command or child you started is still running` exactly once. | done | docs/ai/tdd/nested-wait-in-subagent-contract/red-5476.log, docs/ai/tdd/nested-wait-in-subagent-contract/green-5476.log, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-5476.txt | — | Seam: contract file to assembled dispatch payload. |
| Spec-AC-04 | WHEN `node .aai/scripts/select-suites.mjs --files-from` receives `.aai/SUBAGENT_CONTRACT.md` alone, and separately `.aai/VALIDATION.prompt.md` alone, each output SHALL contain `SELECTED aai-downstream-autopilot`. | done | docs/ai/tdd/nested-wait-in-subagent-contract/red-5477.log, docs/ai/tdd/nested-wait-in-subagent-contract/green-5477.log, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-5477.txt | — | Seam: suite-map to selector. |
| Spec-AC-05 | A case-insensitive scan for `background` or `without waiting` SHALL find zero hits in IMPLEMENTATION, REMEDIATION, SKILL_CODE_REVIEW, SKILL_TDD and VALIDATION prompts, and the same scanner SHALL report exactly one hit on a planted fixture line. | done | docs/ai/tdd/nested-wait-in-subagent-contract/guard-prechange-5478.log, docs/ai/tdd/nested-wait-in-subagent-contract/green-5478.log, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-5478.txt | — | Guard row; the check result is recorded in Scope item 3. |
| Spec-AC-06 | The prompt-diet suite and TEST-3278 SHALL exit 0 with one `nested-wait-in-subagent-contract` ledger entry, the bumped TEST-012 pin, the TEST-3837 term and the dated TEST-3278 credit, each equal to the measured VALIDATION growth. | done | docs/ai/tdd/nested-wait-in-subagent-contract/green-prompt-diet.log, docs/ai/tdd/nested-wait-in-subagent-contract/green-3278.log, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-012.txt, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-3837.txt, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-3278.txt | — | Credits 1:1; SUBAGENT_CONTRACT bytes carry no ledger cost. |
| Spec-AC-07 | `CHANGELOG.md` SHALL contain exactly one line `## [unreleased] — fix: a dispatched role waits for its own sweep in the foreground`, or after a release rollup the same title under its dated `## [vYYYY.MM.DD]` heading. | done | docs/ai/tdd/nested-wait-in-subagent-contract/red-5479.log, docs/ai/tdd/nested-wait-in-subagent-contract/green-5479.log, docs/ai/tdd/spec-nested-wait-in-subagent-contract/mutation-TEST-5479.txt | — | One-world: accepts the rolled form. |

## Implementation plan

Components: one contract line, one VALIDATION clause, the suite map, one test suite, the ledger, two governance test files and the changelog.

Binding text fragments (the Test Plan mutations match them verbatim):
- The contract line is the exact text quoted in Scope item 1.
- VALIDATION c2 carries `Windows; wait for it in the foreground (SUBAGENT_CONTRACT.md). Record it there with`.
- In `tests/skills/suite-map.yaml` the line after `      - .aai/SKILL_ISSUES.prompt.md` (first occurrence, inside the `aai-downstream-autopilot` row) is `      - .aai/SUBAGENT_CONTRACT.md`, then `      - .aai/VALIDATION.prompt.md`.
- The ledger entry starts `"<N> nested-wait-in-subagent-contract `.
- The TEST-3278 credit is the last term of its `was=$((was + ...))` sum; the TEST-3837 credit is the last term of its `base_bytes=$(( ... ))` sum, after `+ 736`.

Test design (all in `tests/skills/test-aai-downstream-autopilot.sh`, sharing the suite's `has` helper and `TEST_DIR`):
- TEST-5474 reads the contract with `grep -F` per phrase on the same line (select lines containing `bounded foreground polls`, require exactly one, then check the other phrases on that line), counts `^- HAZ-` lines (want 5), checks `wc -l` at most 84, checks the tool-name list absent from the line, and runs `grep -rlF` for the never-end phrase over `.aai/` expecting exactly `.aai/SUBAGENT_CONTRACT.md`.
- TEST-5475 extracts the c2 unit with awk (`/^   c2\)/` to `/^   c3\)/`), joins it to one line, and compares `index()` positions of the sweep command and the pointer.
- TEST-5476 reads the role names from the `roles:` block of the live CANON.yaml (awk, two-space indent, text before the colon), runs the real `canon.mjs build` for each into `$TEST_DIR`, and counts lines containing the never-end phrase (want 1 each); at least six roles must be found.
- TEST-5477 writes each single-file list to `$TEST_DIR` and runs the real `select-suites.mjs --files-from`, like TEST-5472.
- TEST-5478 is one shell function over a file list (`grep -n -i -E 'background|without waiting'`), run on the five live prompts (want no output) and on a planted fixture `Run the sweep in the background.` plus one neutral line (want exactly one hit).
- TEST-5479 mirrors TEST-5473's regex: `^## (\[unreleased\]|\[v?[0-9]{4}\.[0-9]{2}\.[0-9]{2}\]) — fix: a dispatched role waits for its own sweep in the foreground$`, count 1.

Edge cases decided here:
- The contract line joins the preceding paragraph in rendered Markdown; it stays one source line, which is what the tests and the 84-line guard count.
- `detach` in VALIDATION names a git checkout; the scanner deliberately omits it, and `poll` is omitted because the contract itself prescribes bounded polls.
- SUBAGENT_CONTRACT growth (+282 B) changes every role payload hash; no test pins the live hash (prompt-hash tests use fixtures; orchestration-dispatch TEST-033 compares two builds on the same tree).

Seams:
- Contract file (producer) to `canon.mjs build` dispatch payload (consumer): TEST-5476 drives the real build for every role.
- Suite map (producer) to `select-suites.mjs` (consumer): TEST-5477 drives the real selector.
- Prompt bytes (producer) to the TEST-010, TEST-012, TEST-3278 and TEST-3837 budgets (consumers): the real suites run over the real corpus.
- Prompt text (producer) to the agent that reads it (consumer): no automated test can run a dispatched harness to the end of its turn; covered by text assertions, recorded as residual risk.

## Test Plan

Every row names a directly executable command. Run suites with `env -u AAI_ROLE`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-5474 | Spec-AC-01 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5474_contract_foreground_wait_line`; phrases, pointer, not a bullet, line cap, hazard count, no tool names, single source. RED on the pre-change tree: no line. | sed:s/within this turn; never end your turn while/within this turn; end your turn while/ in .aai/SUBAGENT_CONTRACT.md removes the never-end clause | green |
| TEST-5475 | Spec-AC-02 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5475_validation_c2_points_at_contract`; pointer present in c2 after the sweep command. RED on the pre-change tree: no pointer. | sed:s/Windows; wait for it in the foreground \(SUBAGENT_CONTRACT\.md\)\./Windows./ in .aai/VALIDATION.prompt.md removes the pointer | green |
| TEST-5476 | Spec-AC-03 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5476_every_role_payload_carries_wait_line`; real build per role, line once in each payload. RED on the pre-change tree: zero occurrences. | sed:s/path: \.aai\/SUBAGENT_CONTRACT\.md/path: .aai\/SUBAGENT_PROTOCOL.md/ in .aai/system/CANON.yaml points the contract section at a file without the line | green |
| TEST-5477 | Spec-AC-04 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5477_suite_map_selects_for_contract_and_validation`; real selector for each single-file diff. RED on the pre-change tree: neither file selects the suite. | sed:s/SKILL_ISSUES\.prompt\.md\n      - \.aai\/SUBAGENT_CONTRACT\.md/SKILL_ISSUES.prompt.md/ in tests/skills/suite-map.yaml drops the contract glob from the row | green |
| TEST-5478 | Spec-AC-05 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5478_role_prompts_never_allow_background_sweep`; zero hits in five live prompts, one hit on the planted fixture. Guard row: green on the current text by design. | sed:s/RED-GREEN-REFACTOR/RED-GREEN-REFACTOR (run the sweep in the background)/ in .aai/SKILL_TDD.prompt.md plants backgrounding wording | green |
| TEST-012 | Spec-AC-06 | integration | tests/skills/test-aai-prompt-diet.sh | `bash tests/skills/test-aai-prompt-diet.sh`; ledger entry, TEST-012 pin, TEST-3837 term and TEST-010 headroom agree with the measured corpus. | sed:s/"([0-9]+) nested-wait-in-subagent-contract /"0 nested-wait-in-subagent-contract / in tests/skills/lib/prompt-diet-ledger.sh zeroes the credit | green |
| TEST-3837 | Spec-AC-06 | integration | tests/skills/test-aai-prompt-diet.sh | `bash tests/skills/test-aai-prompt-diet.sh test_3837_pr_ceremony_friction_growth_ledgered`; SKILL_PR plus VALIDATION growth over the stored base nets this ride's term. | sed:s/ \+ 380 \+ 736 \+ [0-9]+ \)\)/ + 380 + 736 ))/ in tests/skills/test-aai-prompt-diet.sh drops this ride's term | green |
| TEST-3278 | Spec-AC-06 | integration | tests/skills/test-aai-suite-reuse.sh | `bash tests/skills/test-aai-suite-reuse.sh test_3278_canon_wording`; the prompt glob stays within baseline plus credits. | sed:s/ \+ 736 \+ [0-9]+\)\)/ + 736))/ in tests/skills/test-aai-suite-reuse.sh drops this ride's credit | green |
| TEST-5479 | Spec-AC-07 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5479_changelog_entry`; exactly one matching heading, unreleased or dated. RED on the pre-change tree: no heading. | sed:s/waits for its own sweep in the foreground/waits for its sweep/ in CHANGELOG.md breaks the heading | green |

Coverage reasoning: one representative per failure class: the rule missing from the payload source (TEST-5474), the rule missing at the one step that runs a 70-minute sweep (TEST-5475), the rule present in the file but not reaching a role's payload (TEST-5476), the suite not running on a later edit of either file (TEST-5477), a role prompt that reintroduces backgrounding wording (TEST-5478), budget drift (TEST-012, TEST-3837, TEST-3278) and the changelog record (TEST-5479). The harmful outcome is a silent stall, which only a dispatched role ending its turn early can cause; TEST-5474 and TEST-5476 guard the line that prevents it.

Residual risks:
- No test runs a real dispatched harness; whether a harness resumes a parent after a background command is outside the repo. The rule holds either way.
- TEST-5478 recognizes only the words `background` and `without waiting`; wording such as "start the sweep and return" would escape it. The contract line reaches every role regardless.
- A parallel ride (ISSUE-0143) also edits the TEST-3278 credit sum, and TEST-3837 or the ledger may move on main; the second ride to merge rebases its term and restamps the affected mutation record (mechanical shift, not an amendment).
- The line count rises to 81 of the 84-line guard; three lines of headroom remain for later contract edits.

## Verification

- RED: on the pre-change tree, each of `test_5474_contract_foreground_wait_line`, `test_5475_validation_c2_points_at_contract`, `test_5476_every_role_payload_carries_wait_line`, `test_5477_suite_map_selects_for_contract_and_validation` and `test_5479_changelog_entry` exits nonzero under `env -u AAI_ROLE bash tests/skills/test-aai-downstream-autopilot.sh <fn>`; logs under `docs/ai/tdd/nested-wait-in-subagent-contract/`.
- GREEN: every Test Plan command exits 0; also `env -u AAI_ROLE bash tests/skills/test-aai-downstream-autopilot.sh` (whole suite, TEST-5470..5473 included), `env -u AAI_ROLE bash tests/skills/test-aai-role-output.sh` (TEST-010, TEST-020), `env -u AAI_ROLE bash tests/skills/test-aai-hygiene-pack.sh test_080_subagent_contract_exists`, `... test_081_no_rule_duplication`, `... test_083_subagent_contract_hazards`, and `env -u AAI_ROLE bash tests/skills/test-aai-recheck.sh` (TEST-2715).
- Suites: `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh` with the selected plus CORE suites each round, and one full sweep before close (validation c2).
- Mutation: one `node .aai/scripts/mutation-run.mjs` record per Test Plan row with verdict RED; `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Spec: `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- PASS criteria: all TEST rows green with RED or mutation evidence, all Spec-AC rows terminal with evidence.

## Evidence contract

- Implementation: RED logs for TEST-5474, TEST-5475, TEST-5476, TEST-5477 and TEST-5479, GREEN logs for all rows under `docs/ai/tdd/nested-wait-in-subagent-contract/`, mutation records under `docs/ai/tdd/spec-nested-wait-in-subagent-contract/`, the measured VALIDATION and SUBAGENT_CONTRACT byte deltas, and reconciled AC Status and Test Plan tables.
- Validation: independent re-run of each command; an independent read that the contract line is harness-neutral, is not a hazard line and is reachable from every role payload; one `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.
- Review: AC walk over the inline review scope; confirm minimal bytes, every credit equal to the measured growth, and no pointer added to the four role prompts that have no backgrounding wording.

### Evidence by strategy

| Strategy | Evidence this spec may demand |
|----------|-------------------------------|
| tdd | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the verification above; guard rows prove bite through mutation records |
