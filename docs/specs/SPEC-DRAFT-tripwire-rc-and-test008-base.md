---
id: spec-tripwire-rc-and-test008-base
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: d88961faa18c47eb82ff3ada42cfa4664c05d156b335e02253221b06db4bd6d4
ceremony_level: 2
links:
  requirement: tripwire-rc-and-test008-base
  intake: docs/issues/ISSUE-DRAFT-tripwire-rc-and-test008-base.md
  rfc: null
  pr: []
  commits: []
---

# A tripwire FAIL line means a non-zero run, and spec-amend TEST-008 compares against a fixed base

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-tripwire-rc-and-test008-base.md` (found by the validator of PR #651 on 2026-12-10; reproduced in this worktree on `5785b2b7`).
- Canon this scope keeps: `docs/specs/SPEC-0137-spec-suites-must-not-touch-the-shipping-repo.md` D2 (the framework fails the run; the wrapper reports) and fact 3 (the framework's own append to the tracked `docs/ai/tests/test-runs.jsonl`); `docs/specs/SPEC-0159-spec-adhoc-probes-unisolated-report-only.md` D3 and D5 (kind-correct report; opt-in teeth `AAI_SHIPPING_WRITE_FATAL=1`, exit 12).
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: `fu-tripwire-fail-with-rc0` and `fu-spec-amend-test008-moving-base` (both P2, filed with the intake). `node .aai/scripts/follow-ups.mjs list` holds no other open item on the wrapper tripwire marker or on the TEST-008 base.

## Implementation strategy

- Strategy: tdd
- Rationale: both defects have a deterministic reproduction. TEST-6530, TEST-6531, TEST-6533, TEST-6534 and TEST-6535 are written first and observed failing on the pre-change tree. TEST-007 and TEST-303 are existing rows whose pinned wording changes with the fix; they are rewritten first and observed failing on the pre-change wrapper. TEST-001 is a guard row: it is green before and after, and its bite is proven by its mutation record. No intake-sourced strategy choice exists in STATE.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in the dedicated worktree `/Users/ales/Projects/aai-worktrees/tripwire-rc-and-test008-base` on branch `fix/tripwire-rc-and-test008-base`.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/scripts/aai-run-tests.sh`, `.aai/scripts/lib/repo-tripwire.sh`, `tests/skills/test-aai-repo-tripwire.sh`, `tests/skills/test-aai-suite-isolation.sh`, `tests/skills/test-aai-spec-amend.sh`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3` (docs/ai/docs-audit.yaml). The change alters the stderr contract of the test wrapper that every consumer project runs, so the full pipeline applies.

## Root causes

1. Defect 1 (`fu-tripwire-fail-with-rc0`). The exit code is not lost. The investigation checked every suspect the dispatch named. `exit "$STATUS"` at the end of `.aai/scripts/aai-run-tests.sh` returns the command's real status. The `diff` pipeline in `aai_tripwire_report` is guarded with `|| true` and only prints. No subshell or reader sits between the framework and the wrapper's exit. The cause is a wording contract. The wrapper's tripwire is report-only by design (SPEC-0137 D2: a non-zero exit there was rejected, because the framework's own end-of-run append to the tracked `docs/ai/tests/test-runs.jsonl` dirties the tree on every first run in a clean checkout). That path still prints through `aai_tripwire_report`, and the library hard-codes the verb `FAIL` (`.aai/scripts/lib/repo-tripwire.sh`, `printf '%s FAIL: %s changed the shipping repository.\n'`). The framework's tripwire, which does exit 1, prints the same `AAI-TRIPWIRE FAIL:` text. One marker therefore carries two opposite exit contracts.
2. Defect 2 (`fu-spec-amend-test008-moving-base`). `tests/skills/test-aai-spec-amend.sh` sets `BASE_REF` to the symbolic name `origin/main`, and TEST-008 reads `git show "$BASE_REF:docs/ai/decisions.jsonl"` only when it runs. Linked worktrees share refs, so a fetch in any checkout moves the base during the sweep. Every merge appends to that ledger, so the branch copy is then SHORTER than the base. Comparing against the tip is also wrong without any move: a branch behind main fails in the same way. The base that the append-only claim describes is the merge-base, not the tip.

## Scope

1. `.aai/scripts/lib/repo-tripwire.sh`: `aai_tripwire_report` takes an optional sixth argument, the verb, defaulting to `FAIL`. The first line becomes `printf '%s %s: %s changed the shipping repository.\n' "$tw_prefix" "$tw_verb" "$tw_label"` with `tw_verb="${6:-FAIL}"`. Every caller that omits it prints byte-identical output, including `tests/skills/test-framework.sh` (both its suite block and its unattributed-wave block). The CONTRACT comment names the new argument.
2. `.aai/scripts/aai-run-tests.sh`, tripwire second half, `dirty` branch: one variable `AAI_TW_VERB` is set before either report call. It is `FAIL` exactly when the invocation kind is `ad-hoc` and `AAI_SHIPPING_WRITE_FATAL` is `1` (the one wrapper path SPEC-0159 D5 makes non-zero). Otherwise it is `WARNING`. Both report calls pass it as the sixth argument. The non-ad-hoc call passes an empty fifth argument, so the library's default sentence still applies. Exit codes do not change in any case. The header comment at "SHIPPING-REPOSITORY WRITE TRIPWIRE" records that report-only output says WARNING and that FAIL appears only on the exit-12 path.
3. `.aai/scripts/aai-run-tests.ps1`: no change. It has no tripwire of its own (zero `AAI-TRIPWIRE` occurrences) and delegates to `aai-run-tests.sh`, whose stderr and exit code it passes through. TEST-6530 pins the zero count, so a future PowerShell-side tripwire has to choose its marker deliberately.
4. `tests/skills/test-aai-repo-tripwire.sh`:
   - TEST-007 arms (b) and (c) assert `AAI-TRIPWIRE WARNING: the wrapped command` and no line matching `AAI-TRIPWIRE FAIL`. The exit-code assertions (0 and 7) stay.
   - New TEST-6530 reproduces the validator's case: a framework-kind run whose only dirt is the framework's own append to a tracked `docs/ai/tests/test-runs.jsonl`. It also pins the zero count in `aai-run-tests.ps1`.
   - New TEST-6531 covers the ad-hoc pair: with the flag set, exit 12 and the FAIL line; with it unset, exit 0 and the WARNING line, and no FAIL.
   - New TEST-6535 covers the changelog heading.
   - Each new test is registered in `main()` after `test_019_full_run_leaves_no_temp_directory_behind`.
5. `tests/skills/test-aai-suite-isolation.sh` TEST-303(b): the expected suite-run block keeps its four lines. Only the first line's verb changes, from `FAIL` to `WARNING`. The suite sentence stays exactly one line, and the ad-hoc arm (a) is unchanged.
6. `tests/skills/test-aai-spec-amend.sh`:
   - New helper `t008_resolve_base <repo> <ref>` prints the 40-hex merge-base of `HEAD` and `<ref>`. If no merge-base exists, it prints `<ref>^{commit}`. If neither resolves, it prints nothing.
   - At suite start, right after `BASE_REF` is chosen, `T008_BASE_SHA="$(t008_resolve_base "$PROJECT_ROOT" "$BASE_REF")"` is computed once.
   - New helper `t008_prefix_verdict <base_file> <head_file>` prints `SHORTER by <n>`, `DIVERGES at byte offset <i>` or `PREFIX-OK base_lines=<n> appended_bytes=<m>`.
   - TEST-008's live arm reads `git show "$T008_BASE_SHA:docs/ai/decisions.jsonl"` and judges it with `t008_prefix_verdict`. The fail-closed branch is kept, and it also fires when `T008_BASE_SHA` is empty. Its INFO and FAIL lines name the SHA and the ref it came from. `AAI_SPEC_AMEND_BASE_REF` still overrides the ref and is resolved the same way.
   - New TEST-6533 and TEST-6534 drive both helpers in a scratch git repository and are registered in `main()` directly after `test_008_append_only`.
7. `CHANGELOG.md`: one entry under its own heading `## [unreleased] — fix: a tripwire FAIL line from the test wrapper now always means a non-zero exit`, inserted above the existing `[unreleased] —` entries, with a short body. It names the new WARNING wording and the unchanged exit codes.

Out of scope:
- Making the wrapper exit non-zero on suite or framework dirt. SPEC-0137 D2 rejected that, and the owner has not reopened it.
- Untracking `docs/ai/tests/test-runs.jsonl`. That is SPEC-0137's own deferred item.
- Any change to the framework's tripwire, its known-offender ratchet, or its `AAI-TRIPWIRE WARNING:` ratchet block.
- Other arms of the spec-amend suite. TEST-009 already diffs with `BASE_REF...HEAD`, which is merge-base semantics.

## Supersession disclosure

SPEC-0137 Spec-AC-02 (done) describes the wrapper's block as `AAI-TRIPWIRE FAIL:`. SPEC-0159 Spec-AC-03 (done) pins the suite and framework wrapper blocks byte-identical to its capture. This scope changes one word in that block, from `FAIL` to `WARNING`, on the report-only path. That supersedes the wording of both ACs. Their exit-code halves are kept exactly. Neither done spec is edited. This spec is the record. The owner's merge direction signs it.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Expected behavior, defect 1, report-only path | Spec-AC-01 | `bash tests/skills/test-aai-repo-tripwire.sh test_6530_framework_ledger_append_is_a_warning_not_a_fail` and `bash tests/skills/test-aai-repo-tripwire.sh test_007_wrapper_reports_the_same_violation` and `bash tests/skills/test-aai-suite-isolation.sh test_303_report_is_kind_correct_and_suite_output_byte_identical` | Exit 0. Every report-only dirty run prints the WARNING line naming the path, prints zero FAIL lines, and keeps the command's own exit code. RED on the pre-change tree. |
| Expected behavior, defect 1, opt-in teeth | Spec-AC-02 | `bash tests/skills/test-aai-repo-tripwire.sh test_6531_adhoc_fatal_is_the_only_wrapper_fail` | Exit 0. Flag set: exit 12 and one FAIL line. Flag unset: exit 0, the WARNING line, no FAIL. RED on the pre-change tree. |
| Expected behavior, defect 1, framework unchanged | Spec-AC-03 | `bash tests/skills/test-aai-repo-tripwire.sh test_001_framework_bites_on_a_dirty_suite` | Exit 0. The framework still prints `AAI-TRIPWIRE FAIL: test suite` and exits 1. Guard row; bite through the mutation record. |
| Expected behavior, defect 2, fixed base | Spec-AC-04 | `bash tests/skills/test-aai-spec-amend.sh test_6533_t008_base_is_fixed_at_suite_start` | Exit 0. The resolved base equals the fork point and stays PREFIX-OK after the base ref moves, while the moved tip itself reads SHORTER. RED on the pre-change tree. |
| Expected behavior, defect 2, real check intact | Spec-AC-05 | `bash tests/skills/test-aai-spec-amend.sh test_6534_t008_still_catches_a_rewrite` and `bash tests/skills/test-aai-spec-amend.sh test_008_append_only` | Exit 0. A branch that rewrites a base line reads DIVERGES against the resolved base, and TEST-008 passes on the live tree through the same helpers. RED on the pre-change tree. |
| Consumer-visible change recorded | Spec-AC-06 | `bash tests/skills/test-aai-repo-tripwire.sh test_6535_changelog_entry` | Exit 0. Exactly one heading with the title in Scope item 7, unreleased or rolled. RED on the pre-change tree. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `.aai/scripts/aai-run-tests.sh` runs a command that dirties the repository AND the invocation is not ad-hoc with `AAI_SHIPPING_WRITE_FATAL=1` THEN stderr SHALL contain a line beginning `AAI-TRIPWIRE WARNING: the wrapped command` and a line naming each changed path, SHALL contain no line beginning `AAI-TRIPWIRE FAIL`, and the exit code SHALL equal the wrapped command's own; this holds for a plain command exiting 0 and 7, for a degraded suite run (whose four-line block differs from the SPEC-0159 capture only in that verb), and for a framework run whose only dirt is its own append to a tracked `docs/ai/tests/test-runs.jsonl`; AND `.aai/scripts/aai-run-tests.ps1` SHALL contain zero occurrences of `AAI-TRIPWIRE`. | done | docs/ai/tdd/tripwire-rc-and-test008-base/red-6530.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-6530.log, docs/ai/tdd/tripwire-rc-and-test008-base/red-007.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-007.log, docs/ai/tdd/tripwire-rc-and-test008-base/red-303.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-303.log, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-6530.txt, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-007.txt, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-303.txt | — | |
| Spec-AC-02 | WHEN an ad-hoc command dirties the repository and exits 0 THEN with `AAI_SHIPPING_WRITE_FATAL=1` the wrapper SHALL exit 12 and print exactly one line beginning `AAI-TRIPWIRE FAIL: the wrapped command`, AND with the flag unset it SHALL exit 0, print the `AAI-TRIPWIRE WARNING: the wrapped command` line and no line beginning `AAI-TRIPWIRE FAIL`. | done | docs/ai/tdd/tripwire-rc-and-test008-base/red-6531.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-6531.log, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-6531.txt | — | |
| Spec-AC-03 | WHEN the framework runs a suite that dirties the repository THEN it SHALL still exit 1 and print `AAI-TRIPWIRE FAIL: test suite '<name>'`. | done | docs/ai/tdd/tripwire-rc-and-test008-base/guard-prechange-001.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-001.log, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-001.txt | — | Guard row. |
| Spec-AC-04 | WHEN `t008_resolve_base` resolves a ref in a repository whose `HEAD` forked from it THEN it SHALL print the 40-hex fork-point commit, AND after that ref later gains a commit that appends to the ledger, `t008_prefix_verdict` over the ledger at the resolved commit and the branch ledger SHALL print `PREFIX-OK`, while the same verdict over the moved ref's ledger SHALL print a line beginning `SHORTER`. | done | docs/ai/tdd/tripwire-rc-and-test008-base/red-6533.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-6533.log, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-6533.txt | — | Seam: base resolution to the live-arm comparison. |
| Spec-AC-05 | WHEN a branch rewrites one byte of a ledger line that exists at the resolved base THEN `t008_prefix_verdict` SHALL print a line beginning `DIVERGES`, AND TEST-008 SHALL read its live base through `T008_BASE_SHA` and judge it with `t008_prefix_verdict`, exiting 0 on the live tree. | done | docs/ai/tdd/tripwire-rc-and-test008-base/red-6534.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-6534.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-008.log, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-6534.txt, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-008.txt | — | |
| Spec-AC-06 | `CHANGELOG.md` SHALL contain exactly one line `## [unreleased] — fix: a tripwire FAIL line from the test wrapper now always means a non-zero exit`, or after a release rollup the same title under its dated `## [vYYYY.MM.DD]` heading. | done | docs/ai/tdd/tripwire-rc-and-test008-base/red-6535.log, docs/ai/tdd/tripwire-rc-and-test008-base/green-6535.log, docs/ai/tdd/spec-tripwire-rc-and-test008-base/mutation-TEST-6535.txt | — | One-world: accepts the rolled form. |

## Implementation plan

Components: one library argument, one wrapper variable, three test suites and the changelog.

Binding text fragments (the Test Plan mutations match them verbatim):
- Library: `tw_verb="${6:-FAIL}"`.
- Wrapper: `AAI_TW_VERB='WARNING'` and `AAI_TW_VERB='FAIL'` (the latter inside the ad-hoc-and-flag test).
- Spec-amend helpers: the merge-base line `git -C "$1" merge-base HEAD "$2"` and the verdict line `const t008Same=prefix.equals(base);`.
- The changelog title quoted in Scope item 7.

Test design:
- TEST-6530 builds a framework fixture with `build_framework_repo` (it already exists in the repo-tripwire suite), drops `docs/ai/tests/test-runs.jsonl` from the fixture's `.gitignore`, commits an empty tracked ledger, adds one clean fixture suite, and runs `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh` from the fixture root. It asserts exit 0, a WARNING line, a line naming `docs/ai/tests/test-runs.jsonl`, and zero lines matching `AAI-TRIPWIRE FAIL`. If the framework did not dirty the ledger, the arm fails as unproven rather than passing. Then `grep -c AAI-TRIPWIRE` over the live `.aai/scripts/aai-run-tests.ps1` must print 0.
- TEST-6531 uses one fixture repository holding the wrapper and the library, and runs `sh -c` commands that create a distinct untracked file each time (`git status` reports class, not content).
- TEST-6533 builds a scratch repository: a base commit with a two-line ledger, a branch commit that appends a line, and `T008_BASE` resolved on the branch against `main`. Then `main` gains a commit that appends a different line. It asserts the resolved value is 40 hex characters and equals `git rev-parse` of the fork commit, that the verdict against `git show <resolved>:ledger` is PREFIX-OK, and that the verdict against `git show main:ledger` begins `SHORTER`. The last assertion is a control that proves the move was real.
- TEST-6534 uses the same scratch shape, but the branch commit flips one byte of line 1. The verdict against the resolved base begins `DIVERGES`. The test also greps the suite's own TEST-008 body, so the live arm must keep using `T008_BASE_SHA` and `t008_prefix_verdict`.
- TEST-6535 uses the regex `^## (\[unreleased\]|\[v?[0-9]{4}\.[0-9]{2}\.[0-9]{2}\]) — fix: a tripwire FAIL line from the test wrapper now always means a non-zero exit$` and expects a count of 1.

Edge cases decided here:
- Ad-hoc with the flag set and a wrapped command that already failed (exit 7): the verb is FAIL and the exit stays 7, which is non-zero, so "FAIL means non-zero" holds.
- A shallow CI checkout with no merge-base: `t008_resolve_base` falls back to the ref's commit, which is today's behavior frozen at suite start. If even that fails, the arm fails closed, as it does today.
- A detached validation proof checkout: `HEAD` is the proof commit and the merge-base is its base, which is the "proof's recorded base" the intake names.

Seams:
- Library verb (producer) to the wrapper and the framework (consumers): TEST-007, TEST-6530 and TEST-6531 drive the real wrapper with the real library, and TEST-001 drives the real framework with the real library.
- The framework's ledger append (producer) to the wrapper's tripwire (consumer): TEST-6530 runs both for real.
- Base resolution (producer) to the TEST-008 live comparison (consumer): TEST-6533 and TEST-6534 drive both helpers, and TEST-008 runs them on the live tree.
- The wrapper's stderr (producer) to a human or agent reading a sweep log (consumer): the invariant "a FAIL line implies a non-zero exit" is asserted on every wrapper path above. A reader's habits are a residual risk.

## Test Plan

Every row names a directly executable command. Run suites with `env -u AAI_ROLE`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6530 | Spec-AC-01 | integration | tests/skills/test-aai-repo-tripwire.sh | `bash tests/skills/test-aai-repo-tripwire.sh test_6530_framework_ledger_append_is_a_warning_not_a_fail`; real framework under the real wrapper, the only dirt is the run ledger; exit 0, WARNING, no FAIL; ps1 holds no tripwire. RED on the pre-change tree: FAIL printed. | sed:s/AAI_TW_VERB='WARNING'/AAI_TW_VERB='FAIL'/ in .aai/scripts/aai-run-tests.sh restores the FAIL verb on the report-only path | green |
| TEST-007 | Spec-AC-01 | integration | tests/skills/test-aai-repo-tripwire.sh | `bash tests/skills/test-aai-repo-tripwire.sh test_007_wrapper_reports_the_same_violation`; dirty command exiting 0 and 7 prints WARNING and no FAIL, exit codes unchanged. RED on the pre-change tree: FAIL printed. | sed:s/tw_verb="\$\{6:-FAIL\}"/tw_verb="FAIL"/ in .aai/scripts/lib/repo-tripwire.sh ignores the caller's verb | green |
| TEST-303 | Spec-AC-01 | integration | tests/skills/test-aai-suite-isolation.sh | `bash tests/skills/test-aai-suite-isolation.sh test_303_report_is_kind_correct_and_suite_output_byte_identical`; the degraded suite-run block is the four captured lines with WARNING as the verb. RED on the pre-change tree: the verb is FAIL. | sed:s/AAI_TW_VERB='WARNING'/AAI_TW_VERB='FAIL'/ in .aai/scripts/aai-run-tests.sh restores the FAIL verb on the report-only path | green |
| TEST-6531 | Spec-AC-02 | integration | tests/skills/test-aai-repo-tripwire.sh | `bash tests/skills/test-aai-repo-tripwire.sh test_6531_adhoc_fatal_is_the_only_wrapper_fail`; flag set: exit 12 plus one FAIL line; flag unset: exit 0, WARNING, no FAIL. RED on the pre-change tree: FAIL printed with the flag unset. | sed:s/AAI_TW_VERB='FAIL'/AAI_TW_VERB='WARNING'/ in .aai/scripts/aai-run-tests.sh drops the FAIL verb from the exit-12 path | green |
| TEST-001 | Spec-AC-03 | integration | tests/skills/test-aai-repo-tripwire.sh | `bash tests/skills/test-aai-repo-tripwire.sh test_001_framework_bites_on_a_dirty_suite`; the framework still exits 1 and prints the FAIL block. Guard row: green before and after by design. | sed:s/tw_verb="\$\{6:-FAIL\}"/tw_verb="\$\{6:-WARNING\}"/ in .aai/scripts/lib/repo-tripwire.sh changes the default verb every framework caller inherits | green |
| TEST-6533 | Spec-AC-04 | integration | tests/skills/test-aai-spec-amend.sh | `bash tests/skills/test-aai-spec-amend.sh test_6533_t008_base_is_fixed_at_suite_start`; scratch repository, base resolved before main moves; PREFIX-OK against the resolved base, SHORTER against the moved tip. RED on the pre-change tree: no resolver. | sed:s/git -C "\$1" merge-base HEAD "\$2"/git -C "$1" rev-parse --verify -q "$2"/ in tests/skills/test-aai-spec-amend.sh resolves the tip instead of the fork point | green |
| TEST-6534 | Spec-AC-05 | integration | tests/skills/test-aai-spec-amend.sh | `bash tests/skills/test-aai-spec-amend.sh test_6534_t008_still_catches_a_rewrite`; a rewritten base byte reads DIVERGES; the live TEST-008 body uses the shared helpers. RED on the pre-change tree: no helpers. | sed:s/const t008Same=prefix\.equals\(base\);/const t008Same=true;/ in tests/skills/test-aai-spec-amend.sh makes the verdict accept any rewrite | green |
| TEST-008 | Spec-AC-05 | integration | tests/skills/test-aai-spec-amend.sh | `bash tests/skills/test-aai-spec-amend.sh test_008_append_only`; live ledger against the resolved base through the shared helpers. | sed:s/T008_BASE_SHA="\$\(t008_resolve_base "\$PROJECT_ROOT" "\$BASE_REF"\)"/T008_BASE_SHA=""/ in tests/skills/test-aai-spec-amend.sh empties the resolved base so the arm must fail closed | green |
| TEST-6535 | Spec-AC-06 | integration | tests/skills/test-aai-repo-tripwire.sh | `bash tests/skills/test-aai-repo-tripwire.sh test_6535_changelog_entry`; exactly one matching heading, unreleased or dated. RED on the pre-change tree: no heading. | sed:s/now always means a non-zero exit/now means a non-zero exit/ in CHANGELOG.md breaks the heading | green |

Coverage reasoning: one representative per failure class.
- A report-only path that says FAIL: TEST-6530 (the measured case), TEST-007 (plain command, exit 0 and 7) and TEST-303 (degraded suite).
- The one real wrapper failure losing its FAIL marker, or the flag leaking into WARNING: TEST-6531.
- The framework's own failure marker drifting along with the library edit: TEST-001.
- The base moving under TEST-008: TEST-6533.
- The fix hollowing out the append-only check: TEST-6534 and TEST-008.
- The changelog record: TEST-6535.

The harmful outcomes are a red sweep read as green, a green sweep read as red, and a real ledger rewrite that passes TEST-008. Each has a row.

Residual risks:
- Readers, and old agent notes, that grep for `AAI-TRIPWIRE FAIL` to find wrapper reports will now miss the report-only block. Those reports never failed a run. The framework's FAIL is unchanged.
- The merge-base is computed once per suite run. A rebase of the branch during the sweep would still change the tree under test; that is a different defect class and is not addressed.
- TEST-6533 proves the resolver and the verdict on a scratch repository. A real concurrent fetch during a real sweep is not reproduced. The live TEST-008 run covers the integration with the real ledger.

## Verification

- RED: on the pre-change tree, each of TEST-6530, TEST-6531, TEST-6533, TEST-6534 and TEST-6535, and the rewritten TEST-007 and TEST-303, exits nonzero when run by its function name. Logs go under `docs/ai/tdd/tripwire-rc-and-test008-base/`.
- GREEN: every Test Plan command exits 0. In addition:
  - `env -u AAI_ROLE bash tests/skills/test-aai-repo-tripwire.sh`, `env -u AAI_ROLE bash tests/skills/test-aai-suite-isolation.sh` and `env -u AAI_ROLE bash tests/skills/test-aai-spec-amend.sh` pass whole.
  - The reproduction from the intake (`env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-constitution` in a clean checkout) prints WARNING, no FAIL, and exits 0.
- Suites: `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh` with the selected plus CORE suites each round. One full sweep with `AAI_TEST_TIMEOUT=3600` runs before close. The library change selects a full run.
- Mutation: one `node .aai/scripts/mutation-run.mjs` record per Test Plan row with verdict RED, and `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Spec: `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- PASS criteria: all TEST rows are green with RED or mutation evidence, and all Spec-AC rows are terminal with evidence.

## Evidence contract

- Implementation: RED and GREEN logs under `docs/ai/tdd/tripwire-rc-and-test008-base/`, mutation records under `docs/ai/tdd/spec-tripwire-rc-and-test008-base/`, the before and after reproduction output, and reconciled AC Status and Test Plan tables.
- Validation: an independent re-run of each command, and an independent reproduction of both defects on the pre-change tree and of their absence after the change. One `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.
- Review: an AC walk over the inline review scope. Confirm that no exit code changed, that framework output is byte-identical, and that the TEST-008 live arm still fails closed.

### Evidence by strategy

| Strategy | Evidence this spec may demand |
|----------|-------------------------------|
| tdd | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the verification above; guard rows prove bite through mutation records |
