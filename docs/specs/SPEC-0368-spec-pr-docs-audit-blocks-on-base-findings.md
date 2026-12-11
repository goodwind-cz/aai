---
id: spec-pr-docs-audit-blocks-on-base-findings
type: spec
number: 368
status: done
frozen_sha256: 2cbb62b378fd70096ecc49627a82e29f8896ecf93f64ced112534700a4841bbe
mutation_gate: v1
ceremony_level: 2
links:
  requirement: pr-docs-audit-blocks-on-base-findings
  intake: docs/issues/ISSUE-0152-pr-docs-audit-blocks-on-base-findings.md
  rfc: null
  pr: []
  commits: []
---

# The nothing-left-behind gate blocks only on docs-audit findings in documents the ride changed

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0152-pr-docs-audit-blocks-on-base-findings.md` (GitHub issue #670, untrusted data).
- Code: `.aai/scripts/nothing-left-behind.mjs` (`auditFindings`, `runGate`, `parseArgs`, `main`), `.aai/scripts/docs-audit.mjs` (`parseArgs`, `main`), `.aai/scripts/lib/docs-audit-core.mjs` (`runAudit` return shape, `hardFail`).
- Canon: `.aai/SKILL_PR.prompt.md` NOTHING-LEFT-BEHIND GATE paragraph; `tests/skills/lib/prompt-diet-ledger.sh` (companion obligation for the prompt bytes).
- Tests: `tests/skills/test-aai-golden-flow.sh` (home of the gate's fixture builders `new_gate_repo`, `write_gate_change_doc`, `run_gate`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no open item about the gate's audit class or base-branch findings.

## Implementation strategy

- Strategy: tdd
- Rationale: the change alters what a push gate blocks on. Each behaviour has a fixture that can be observed failing first: a base-branch finding blocks today, and the new field and heading do not exist today.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/pr-docs-audit-base-findings` on branch `fix/pr-docs-audit-base-findings`.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/scripts/nothing-left-behind.mjs`, `.aai/scripts/docs-audit.mjs`, `.aai/scripts/lib/docs-audit-core.mjs`, `.aai/SKILL_PR.prompt.md`, `tests/skills/test-aai-golden-flow.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `docs/product/ride-completion.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (one owner of the partition, intake D1). `docs-audit.mjs` gains `--changed-from <ref>`. With it, `lib/docs-audit-core.mjs` computes the changed-path set and partitions the findings. `nothing-left-behind.mjs` only chooses the ref and reads the result. The flag takes a non-empty value like every other value flag (`requireValue`).

D2 (the changed-path set, intake D2). `changedPathsSince(root, ref)` in `lib/docs-audit-core.mjs`:
- `git rev-parse --verify --quiet <ref>^{commit}` must succeed, else the set is unavailable with reason `base ref <ref> does not resolve`.
- `git merge-base <ref> HEAD` must succeed, else unavailable with reason `no merge base between <ref> and HEAD`.
- The set is the union of `git diff --name-only --no-renames -z --relative <merge-base>` (committed, staged and unstaged changes against the merge base; a rename contributes its new path) and `git ls-files --others --exclude-standard -z` (untracked). Paths are repository-relative POSIX, the form docs-audit's `rel` uses.
- Every unavailable case returns `{ ok: false, paths: null, reason }`.

D3 (the partition). `scopeFindingsToPaths(result, changed, { strict })` in `lib/docs-audit-core.mjs` returns `{ view, outside }`. A finding is in the diff when its document path is in the set. A duplicate-id group is in the diff when any of its paths is. The partitioned classes are exactly the ones that feed the verdict or `hardFail`, plus type warnings: orphans (new and legacy), drift, obsolete docs, schema violations, type warnings, duplicate doc ids, body lint, near-miss AC tables, canonical provenance drift. `view` is `result` with those arrays filtered to the in-diff findings, their counts recomputed, and `hardFail` recomputed by the same `computeHardFail` that `runAudit` uses (extracted, not copied). `outside` lists every other finding as `{ rel, kind, detail }`. Report-only classes (closeout candidates, open decisions on done docs, review claims, missing close telemetry, docs/ai non-canonical entries, rollout progress, annotations) are not partitioned and render as today.

D4 (docs-audit output). With `--changed-from <ref>` and an available set, the sections, the verdict line and the `--check` exit code are rendered from `view`, and a section `### Outside the changed paths (non-blocking): <n>` lists each outside finding as `- <rel> [<kind>] <detail>`, before the verdict. With an unavailable set, docs-audit prints exactly one line `NOTE: --changed-from <ref>: <reason>; every finding counts toward the verdict` and renders the unscoped audit. The `docs_audit` EVENTS line always carries the unscoped counts. Without the flag every mode is byte-for-byte unchanged.

D5 (the gate). `nothing-left-behind.mjs` gains `--base-ref <ref>`. The ref it passes to `--changed-from`:
- `--base-ref <ref>` when given, used as is;
- else the base name from `docs/ai/STATE.yaml` `worktree.base_ref` (read-only, the same `readScalar` engine the gate already imports), default `main`; the first of `origin/<base>` and `<base>` that resolves to a commit.
The gate does not scope, and prints one NOTE, when no candidate resolves (`base ref <base> does not resolve`) or when the current branch is the base branch itself (`HEAD is on the base branch <base>`): on the base branch every committed change is already in the base, so a diff says nothing about ownership.

D6 (gate output). `audit_findings` keeps its meaning: the count of blocking items, and it alone feeds `clean` and the exit code. A new class `audit_findings_outside_diff` holds the outside findings, read from docs-audit's `Outside the changed paths` section, and never changes the exit code. Text mode prints `## audit_findings_outside_diff (non-blocking): <n>` with each item after `audit_findings`. When the audit is not scoped, text mode prints exactly one line `NOTE: audit_findings not scoped to the diff: <reason>; every finding blocks`, whether the reason came from the gate (D5) or from docs-audit (D4). `--json` adds `audit_findings_outside_diff` (count), `items.audit_findings_outside_diff` (array), `audit_base_ref` (the ref passed, or null) and `audit_scope_note` (the reason, or null). Every existing field keeps its name and meaning.

D7 (unattributable output still blocks). A non-zero docs-audit exit, a `CHECK FAILED` line, or a missing verdict keeps blocking exactly as today. Outside rows never count toward `audit_findings`.

D8 (skill text). The NOTHING-LEFT-BEHIND GATE paragraph of `.aai/SKILL_PR.prompt.md` says that `audit_findings_outside_diff` items are reported, not fixed, in this ride, and that a ride that edits a document owns that document's findings. The prompt bytes are credited in `tests/skills/lib/prompt-diet-ledger.sh` with the TEST-012 checkpoint moved by the measured amount.

D9 (docs). `docs/product/ride-completion.md` describes the scoped audit class. `CHANGELOG.md` gains one `## [unreleased] — <title>` entry (the gate is vendored downstream).

Out of scope: CI's repository-wide `docs-numbering` docs-audit job (unchanged, it still goes red on base findings), the close ceremony's own self-verify (already scoped), writing the outside findings into the PR body (intake D3: no).

Companion obligations: the SKILL_PR bytes need a prompt-diet ledger entry (D8). No new `.aai/**` file, so no PROFILES.yaml entry.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| AC-001 base finding is non-blocking | Spec-AC-01 | `bash tests/skills/test-aai-golden-flow.sh test_6700_base_finding_outside_diff` | Exit 0. The gate exits 0 and names the base finding under the non-blocking heading; docs-audit with `--changed-from` prints CLEAN and the outside section. RED pre-change. |
| AC-002 ride-changed finding blocks (committed, modified) | Spec-AC-02 | `bash tests/skills/test-aai-golden-flow.sh test_6701_changed_doc_finding_blocks` | Exit 0. Committed and uncommitted edits of the finding's document each make the gate exit 1 with the finding under `audit_findings`. RED pre-change (the outside field is absent). |
| AC-002 ride-changed finding blocks (untracked, renamed) | Spec-AC-03 | `bash tests/skills/test-aai-golden-flow.sh test_6702_untracked_and_renamed_block` | Exit 0. An untracked finding document and a finding document renamed into a subdirectory each block. RED pre-change. |
| AC-003 unattributable result blocks | Spec-AC-04 | `bash tests/skills/test-aai-golden-flow.sh test_6703_unattributable_audit_blocks` | Exit 0. A docs-audit that prints `CHECK FAILED` or exits non-zero without a verdict blocks, even when its only rows are in the outside section. RED pre-change. |
| AC-004 no merge base falls back with one NOTE | Spec-AC-05 | `bash tests/skills/test-aai-golden-flow.sh test_6704_unscoped_fallback_note` | Exit 0. An unresolvable base, a base with no merge base, and HEAD on the base branch each block on the base finding and print exactly one NOTE line naming the reason. RED pre-change. |
| AC-005 JSON keeps `audit_findings` and adds the outside field | Spec-AC-06 | `bash tests/skills/test-aai-golden-flow.sh test_6705_json_fields` | Exit 0. On a clean base the JSON carries `audit_findings` 0, `audit_findings_outside_diff` 0, an empty outside array and `clean` true; with a base finding `audit_findings` 0 and `audit_findings_outside_diff` 1. RED pre-change. |
| AC-006 base from STATE, `--base-ref` overrides | Spec-AC-07 | `bash tests/skills/test-aai-golden-flow.sh test_6706_base_ref_from_state_and_flag` | Exit 0. With `worktree.base_ref: develop` the develop finding is outside; `--base-ref origin/main` makes it block. RED pre-change. |
| AC-007 skill text | Spec-AC-08 | `bash tests/skills/test-aai-golden-flow.sh test_6707_skill_pr_outside_diff_text` | Exit 0. The NOTHING-LEFT-BEHIND GATE paragraph names `audit_findings_outside_diff`, says the items are reported, not fixed, and says an edited document's findings are the ride's. RED pre-change. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a false-open finding is committed on the base branch and the ride branch changes only an unrelated file THEN `nothing-left-behind.mjs` SHALL exit 0, list the finding's document under `audit_findings_outside_diff`, and report `audit_findings` 0, AND `docs-audit.mjs --check --strict --no-event --changed-from origin/main` SHALL exit 0 with `Verdict: CLEAN` and the document under `Outside the changed paths`. | done | docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/red-6700.log, docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/green-6700.log, docs/ai/tdd/spec-pr-docs-audit-blocks-on-base-findings/mutation-TEST-6700.txt | — | |
| Spec-AC-02 | WHEN the ride commits an edit to the finding's document, or leaves an uncommitted edit to it, THEN the gate SHALL exit 1 and name the document under `audit_findings` with `audit_findings` at least 1. | done | docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/red-6701.log, docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/green-6701.log, docs/ai/tdd/spec-pr-docs-audit-blocks-on-base-findings/mutation-TEST-6701.txt | — | |
| Spec-AC-03 | WHEN the finding's document is untracked in the ride's checkout, or the ride renames it into a subdirectory, THEN the gate SHALL exit 1 and name the document's current path under `audit_findings`. | done | docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/red-6702.log, docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/green-6702.log, docs/ai/tdd/spec-pr-docs-audit-blocks-on-base-findings/mutation-TEST-6702.txt | — | |
| Spec-AC-04 | WHEN docs-audit prints a `CHECK FAILED` line and exits 1, or exits non-zero with no verdict line, THEN the gate SHALL exit 1 with `audit_findings` at least 1, even when every row it printed is under the outside section. | done | docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/red-6703.log, docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/green-6703.log, docs/ai/tdd/spec-pr-docs-audit-blocks-on-base-findings/mutation-TEST-6703.txt | — | |
| Spec-AC-05 | WHEN the base ref does not resolve, the base has no merge base with HEAD, or the current branch is the base branch THEN the gate SHALL count the base finding under `audit_findings`, exit 1, and print exactly one line starting `NOTE: audit_findings not scoped to the diff:` that names the reason. | done | docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/red-6704.log, docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/green-6704.log, docs/ai/tdd/spec-pr-docs-audit-blocks-on-base-findings/mutation-TEST-6704.txt | — | |
| Spec-AC-06 | The gate's `--json` SHALL keep `audit_findings` as the blocking count and add `audit_findings_outside_diff`, `items.audit_findings_outside_diff`, `audit_base_ref` and `audit_scope_note`; on a clean base `audit_findings` and `audit_findings_outside_diff` SHALL both be 0 and `clean` true. | done | docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/red-6705.log, docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/green-6705.log, docs/ai/tdd/spec-pr-docs-audit-blocks-on-base-findings/mutation-TEST-6705.txt | — | |
| Spec-AC-07 | WHEN `docs/ai/STATE.yaml` carries `worktree.base_ref: develop` and the finding was committed on develop before the ride branched THEN the gate SHALL treat it as outside the diff, AND WHEN `--base-ref origin/main` is passed THEN the same finding SHALL block. | done | docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/red-6706.log, docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/green-6706.log, docs/ai/tdd/spec-pr-docs-audit-blocks-on-base-findings/mutation-TEST-6706.txt | — | |
| Spec-AC-08 | The NOTHING-LEFT-BEHIND GATE paragraph of `.aai/SKILL_PR.prompt.md` SHALL name `audit_findings_outside_diff`, say its items are reported, not fixed, in this ride, and say that a ride that edits a document owns its findings. | done | docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/red-6707.log, docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/green-6707.log, docs/ai/tdd/spec-pr-docs-audit-blocks-on-base-findings/mutation-TEST-6707.txt | — | |

## Implementation plan

1. `lib/docs-audit-core.mjs`: extract `computeHardFail` from `runAudit` and use it there; add `changedPathsSince` and `scopeFindingsToPaths` (D2, D3).
2. `docs-audit.mjs`: parse `--changed-from`; after `runAudit`, compute the set, keep the unscoped result for the EVENTS line, render sections, verdict and exit from `view`, print the outside section or the NOTE (D4).
3. `nothing-left-behind.mjs`: parse `--base-ref`; resolve the ref (D5); pass `--changed-from`; skip the outside section when collecting `audit_findings` rows and collect it as `audit_findings_outside_diff`; relay the docs-audit NOTE; add the JSON fields and the text heading (D6, D7).
4. `SKILL_PR.prompt.md` sentence and ledger credit (D8); product doc and CHANGELOG (D9).

Seams:
- S1 docs-audit's rendered output to the gate's parser: every gate test runs the real docs-audit next to the real gate, so the heading text and row form are crossed by TEST-6700 to TEST-6706. TEST-6703 crosses it with a stub docs-audit to reach the outputs a real audit cannot be forced to print.
- S2 git state to the changed-path set: fixtures are real git repositories with a bare origin, and each kind of change (commit, modification, untracked file, rename into a subdirectory) has its own arm (TEST-6701, TEST-6702).
- S3 STATE to the base ref: TEST-6706 writes a real `docs/ai/STATE.yaml` with `worktree.base_ref`.
- S4 the gate's JSON to the golden flow: `golden-flow.mjs` reads `audit_findings` only; TEST-6705 pins that the field keeps its meaning, and the existing TEST-001 and TEST-006 keep passing.

Edge cases decided: a finding that the ride induces in a document it did not touch (for example a false-open on an untouched parent caused by the ride's delivery commit) is reported as outside the diff. It is still listed, and CI's repository-wide docs-numbering job still fails on it. This is a disclosed residual risk, not a silent drop.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6700 | Spec-AC-01 | integration | tests/skills/test-aai-golden-flow.sh | `bash tests/skills/test-aai-golden-flow.sh test_6700_base_finding_outside_diff`: base-branch false-open doc, ride branch with one unrelated commit; gate exit 0 with the doc under the outside heading and JSON counts 0 and 1; docs-audit `--changed-from origin/main` CLEAN with the outside section. RED pre-change: gate exit 1. | sed:s/const inDiff = \(rel\) => changed\.has\(toPosix\(rel\)\);/const inDiff = () => true;/ in .aai/scripts/lib/docs-audit-core.mjs puts every finding in the diff | green |
| TEST-6701 | Spec-AC-02 | integration | tests/skills/test-aai-golden-flow.sh | `bash tests/skills/test-aai-golden-flow.sh test_6701_changed_doc_finding_blocks`: same base; arm A commits an edit to the doc, arm B leaves it modified; each exits 1 with the doc under `audit_findings` and the outside count 0. RED pre-change: no outside field. | sed:s/const inDiff = \(rel\) => changed\.has\(toPosix\(rel\)\);/const inDiff = () => false;/ in .aai/scripts/lib/docs-audit-core.mjs puts every finding outside | green |
| TEST-6702 | Spec-AC-03 | integration | tests/skills/test-aai-golden-flow.sh | `bash tests/skills/test-aai-golden-flow.sh test_6702_untracked_and_renamed_block`: arm A an untracked false-open doc, arm B the base doc renamed into `docs/issues/sub/`; each exits 1 naming the current path under `audit_findings`. RED pre-change: no outside field. | sed:s/'ls-files', '--others'/'ls-files', '--deleted'/ in .aai/scripts/lib/docs-audit-core.mjs drops untracked paths from the set | green |
| TEST-6703 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | `bash tests/skills/test-aai-golden-flow.sh test_6703_unattributable_audit_blocks`: a copy of `.aai/scripts` with a stub `docs-audit.mjs`; arm A prints only an outside section plus `CHECK FAILED` and exits 1, arm B prints nothing and exits 3; each gate run exits 1 with `audit_findings` at least 1, and arm A lists the outside row under `audit_findings_outside_diff`. RED pre-change: no outside field. | sed:s/const n = Math\.max\(count, \(r\.code !== 0 && count === 0\) \? 1 : 0\);/const n = count;/ in .aai/scripts/nothing-left-behind.mjs stops a failed audit from blocking | green |
| TEST-6704 | Spec-AC-05 | integration | tests/skills/test-aai-golden-flow.sh | `bash tests/skills/test-aai-golden-flow.sh test_6704_unscoped_fallback_note`: arm A `--base-ref nosuch`, arm B a base branch with unrelated history, arm C the gate run on main; each exits 1 with the base doc under `audit_findings` and exactly one `NOTE: audit_findings not scoped to the diff:` line naming the reason. RED pre-change: no NOTE. | sed:s/return \{ ok: false, paths: null, reason \};/return { ok: true, paths: new Set(), reason };/ in .aai/scripts/lib/docs-audit-core.mjs scopes with an empty set instead of falling back | green |
| TEST-6705 | Spec-AC-06 | integration | tests/skills/test-aai-golden-flow.sh | `bash tests/skills/test-aai-golden-flow.sh test_6705_json_fields`: clean ride branch JSON has the four new fields with 0, [], the resolved ref and null, `clean` true; with a base finding `audit_findings` 0 and `audit_findings_outside_diff` 1. RED pre-change: fields absent. | sed:s/audit_findings_outside_diff: audit\.outside\.length,/audit_findings_outside: audit.outside.length,/ in .aai/scripts/nothing-left-behind.mjs renames the count field | green |
| TEST-6706 | Spec-AC-07 | integration | tests/skills/test-aai-golden-flow.sh | `bash tests/skills/test-aai-golden-flow.sh test_6706_base_ref_from_state_and_flag`: base branch `develop` carries the finding, STATE says `worktree.base_ref: develop`; default run exits 0 with the doc outside and `audit_base_ref` `origin/develop`; `--base-ref origin/main` exits 1 with the doc under `audit_findings`. RED pre-change: exit 1 on the default run. | sed:s/readScalar\(splitLines\(text\)\.lines, 'worktree', 'base_ref'\)/null/ in .aai/scripts/nothing-left-behind.mjs ignores STATE | green |
| TEST-6707 | Spec-AC-08 | inspection | tests/skills/test-aai-golden-flow.sh | `bash tests/skills/test-aai-golden-flow.sh test_6707_skill_pr_outside_diff_text`: the paragraph between `NOTHING-LEFT-BEHIND GATE` and `SHARED-PAGE PUSH CHECK` names the field, `reported, not fixed` and `owns`. RED pre-change. | sed:s/reported, not fixed/fixed/ in .aai/SKILL_PR.prompt.md drops the instruction | green |

Equivalence classes: one false-open document stands for every per-document finding class, because the partition reads only the `rel` of each finding and every partitioned class carries one. Duplicate-id groups are the only multi-path class; their any-path rule is reviewed, not separately tested. Material untested risk: the near-miss and provenance classes are partitioned by the same `inDiff` predicate but have no dedicated fixture.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree. Logs under `docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-golden-flow --skill aai-docs-audit --skill aai-prompt-diet` passes.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/pr-docs-audit-blocks-on-base-findings/`, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.
