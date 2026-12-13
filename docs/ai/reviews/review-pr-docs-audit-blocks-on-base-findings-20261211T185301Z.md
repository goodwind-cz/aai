# Code Review — pr-docs-audit-blocks-on-base-findings

```yaml
review:
  scope: "git diff 224bf2ec (uncommitted, worktree /Users/ales/Projects/aai-worktrees/pr-docs-audit-base-findings, branch fix/pr-docs-audit-base-findings) over the 13 listed paths, plus the intent-to-add spec"
  spec: docs/specs/SPEC-0368-spec-pr-docs-audit-blocks-on-base-findings.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "lib/docs-audit-core.mjs scopeFindingsToPaths; docs-audit.mjs main outside section; TEST-6700 rerun PASS" }
      - { ac: Spec-AC-02, call: compliant, citation: "changedPathsSince git diff <merge-base> (working tree); TEST-6701 rerun PASS" }
      - { ac: Spec-AC-03, call: compliant, citation: "ls-files --others + --no-renames new path; TEST-6702 rerun PASS; probe P5 (space + non-ASCII subdir path) blocks" }
      - { ac: Spec-AC-04, call: compliant, citation: "nothing-left-behind.mjs auditFindings n = max(count, code!=0 && count==0); outside rows excluded via reportOnly; TEST-6703 rerun PASS" }
      - { ac: Spec-AC-05, call: compliant, citation: "resolveAuditBase notes + docs-audit NOTE relay (one line); TEST-6704 rerun PASS; probe P7 (STATE base_ref origin/main on main) one NOTE, blocks" }
      - { ac: Spec-AC-06, call: compliant, citation: "runGate JSON fields audit_findings_outside_diff, items.audit_findings_outside_diff, audit_base_ref, audit_scope_note; TEST-6705 rerun PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: "stateBaseRef readScalar worktree.base_ref; explicit --base-ref wins; TEST-6706 rerun PASS" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_PR.prompt.md NOTHING-LEFT-BEHIND GATE +3 lines; ledger +220 B (34803 -> 35023 measured); TEST-6707, prompt-diet TEST-012/2936/3837 rerun PASS" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, id: NB-1, file: .aai/scripts/nothing-left-behind.mjs, line: 309,
          issue: "The on-base-branch fallback keys on the branch NAME only (and strips only an origin/ prefix). When HEAD is an ancestor of the base (merge-base == HEAD) on any other branch name, detached HEAD, or with an explicit --base-ref upstream/main while on main, the ride's committed documents are not in the changed set and their findings are reported as outside.",
          failure_scenario: "Probe P3: ride branch fix/r commits a false-open doc, the branch is fast-forwarded into origin/main, gate re-run on fix/r: docs-audit --changed-from origin/main prints CLEAN with the ride's own doc under Outside (non-blocking: 1). Only reachable after the ride's commits already sit in the base, i.e. not on the normal pre-push path." }
  cannot_verify:
    - { claim: "Behaviour on a real CI shallow checkout (actions/checkout depth 1 of a PR merge ref) falls back with the no-merge-base NOTE rather than scoping", closes_with: "One gate run inside a depth-1 PR checkout; TEST-6704 arm B covers unrelated history, my probe P8 could not reproduce a missing merge base with a local depth-1 clone" }
    - { claim: "Windows path form: toPosix(path.relative) on the finding side matches git -z output on the set side", closes_with: "TEST-6700..6702 run on the Windows CI leg" }
    - { claim: "Mutation records for TEST-6700..6707 still redden on the final tree", closes_with: "Validator r2 re-ran all eight (VALIDATION-20261211-r2); I did not re-run mutations myself" }
  overall: pass
```

security_relevant: false

## Scope and spec

- Diff: `git -C /Users/ales/Projects/aai-worktrees/pr-docs-audit-base-findings diff 224bf2ec` (uncommitted; spec file intent-to-add). STATE `worktree.user_decision: inline`, base_ref `main`; the dedicated ride worktree is the scope.
- Frozen spec: `docs/specs/SPEC-0368-spec-pr-docs-audit-blocks-on-base-findings.md` (spec-lint exit 0).
- Intake `docs/issues/ISSUE-0152-pr-docs-audit-blocks-on-base-findings.md` read as data only.
- Dispatch coaching check: the dispatch named risk areas to probe (path forms, renames, root vs top-level, detached HEAD, base_ref forms, byte-identity). It did not pre-rate severity or exclude scope; I treated the list as extra probes and reviewed the full scope.

## AC table walk

All eight Spec-AC rows compliant; each Test Plan command was re-run in this review (`env -u AAI_ROLE bash tests/skills/test-aai-golden-flow.sh <test>`), all exit 0 with their PASS line printed. Prompt-diet TEST-012, TEST-2936, TEST-3837 re-run PASS; SKILL_PR measured 34803 -> 35023 B, matching the +220 B ledger entry and the pr-preflight pin.

Deviations from the frozen spec (all additive, none weakens a guarantee):
- D5 reason text: the gate's unresolvable-base reason reads `base ref <base> does not resolve (tried origin/<base>, <base>)`; the spec gives `base ref <base> does not resolve`. AC-05 only requires the line to name the reason.
- D2: an extra unavailable case `git could not list the changes against <ref>` (diff or ls-files failing) falls back to unscoped. Not in the spec's list; fails toward blocking.
- D5: a STATE `base_ref` already of the form `origin/<x>` is tried only as itself rather than `origin/origin/<x>` then `origin/<x>`; same effective result.

## Gate correctness (the dispatch focus)

Verified by reading and by scratch probes (`/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rv/probe.sh`, fixtures under the same `rv/p/`):

- Path form / root vs top-level: docs-audit `ROOT = process.cwd()` and the gate runs it with `cwd = root`; `git -C root diff --relative` and `git -C root ls-files --others` are both relative to that same directory, and every finding `rel` is `toPosix(path.relative(root, full))`. Probe P1 (project in a `proj/` subdirectory of the git top-level): ride-edited doc blocks, untouched base doc is outside.
- Every partitioned producer carries `rel` (grep of all `violations/typeWarnings/bodyLint/nearMissWarnings/provenanceDrift.push` sites; orphans/drift are doc objects; duplicate groups use `paths`). No finding can reach `outside` through an undefined path.
- Renames: `--no-renames` contributes the new path (TEST-6702 B). Deleted paths only add entries to the set, never remove one (probe P6).
- Non-ASCII and spaces: `-z` output; probe P5 blocks.
- Uncommitted-only ride: `git diff <merge-base>` compares the working tree, so staged and unstaged count (TEST-6701 B).
- Detached HEAD at an unmerged ride commit: scoped normally, the ride's doc blocks (probe P4).
- `base_ref: origin/main` in STATE while on `main`: one NOTE, blocks (probe P7).
- Unscoped fallbacks: gate-side reasons suppress `--changed-from`, so docs-audit prints no NOTE; docs-audit-side reasons are relayed by an anchored regex. Exactly one NOTE line in either path (TEST-6704 counts it).
- Outside rows never enter `audit_findings`: the outside heading is in `reportOnly`, and the count comes from the view's verdict plus the hard-fail/exit fallback.
- Byte identity without `--changed-from`: base (224bf2ec `git archive` of `.aai/scripts`) vs candidate docs-audit on the real corpus, modes default, `--check --strict`, `--list`, `--quick`, `--strict --strict-types`, `--path docs/specs` (all `--no-event`): byte-identical output and equal exit codes in all six. `emitEvent` receives `fullResult`, and `computeHardFail` is a verbatim extraction.
- Gitignored doc created by the ride (probe P2) is reported as outside. That doc can never be part of the pull request, so this is correct by construction (INFO, not a finding).

## Findings

### NON-BLOCKING NB-1 — on-base detection is by branch name only
`.aai/scripts/nothing-left-behind.mjs:309` (`resolveAuditBase`). See the YAML block for the scenario (probe P3). Recommended disposition: **(d) accepted residual**. This is a P3 assurance-strength gap. It can only bite after the ride's commits are already in the base, which is outside the gate's pre-push use. Nothing is hidden: the finding is still printed under `audit_findings_outside_diff`, and CI's repository-wide audit still fails on it. An option if the orchestrator prefers (a): also fall back when `git merge-base --is-ancestor HEAD <ref>` holds and `HEAD` has commits not reachable before branching. That check cannot be told apart from a fresh branch with zero commits, so I do not recommend it.

accepted residual: NB-1 — the base-branch fallback keys on the current branch name; a HEAD already contained in the base (post-merge re-run, detached on the base commit, or an explicit non-origin remote base while on that branch) scopes to uncommitted changes only. Findings stay listed as non-blocking and CI's full audit still fails on them; no pre-push bite was observed.

### INFO
- When git itself fails (for example the safe.directory refusal), the reason reads `base ref <ref> does not resolve`, which names the wrong cause. It still fails toward blocking.

## cannot_verify

See the YAML block: CI shallow checkout, the Windows path form, and the mutation re-run (delegated to validator r2).

## Next steps

- The orchestrator records NB-1's disposition. Quote the `accepted residual:` line above in `code_review.notes`.
- Stage this report with the scope commit.
