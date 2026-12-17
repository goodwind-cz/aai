---
id: spec-intake-push-to-main
type: spec
number: 386
status: done
mutation_gate: v1
frozen_sha256: ecb0735e2a175eb56a5cb3cb0fd4b6ed97c0ba70b2ae90e383dae41d628bf804
ceremony_level: 3
user_visible: true
product_doc: docs/product/intake-documentation-pr.md
links:
  requirement: intake-push-to-main
  intake: docs/issues/CHANGE-0308-intake-push-to-main.md
  rfc: null
  pr: []
  commits: []
---

# Intake is pushed straight to main: push first, non-blocking PR fallback, an intake-only REF-GUARD exception and intake.merge push

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0308-intake-push-to-main.md` (id `intake-push-to-main`). Submitted with the current helper as PR #731, which itself took about 25 minutes because this repository refuses auto-merge and its CI runs a full suite on a docs-only PR: the problem this spec solves.
- Prior specs: `docs/specs/SPEC-0344-spec-intake-documentation-pr.md` (helper, receipts), `docs/specs/SPEC-0377-spec-intake-lands-on-main.md` (default submission, pending marker, host-side scope guard D2), `docs/specs/SPEC-0379-spec-intake-merge-fallback.md` (wait-and-merge, `intake.merge`). Their contracts stay for `intake.merge: auto`; this spec adds the `push` mode and makes it the default.
- Guard: `.aai/templates/git-hooks/reference-transaction.sh` (AAI:REF-GUARD, `docs/specs/SPEC-0156-spec-agent-shell-can-write-the-shipping-repo.md`).
- Code: `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/intake-doc-guard.mjs`, `.aai/scripts/lib/intake-doc.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/lib/live-project-submit.mjs`, `.aai/scripts/lib/live-project-panel.js`, `.aai/scripts/aai-doctor.mjs`, `.aai/scripts/install-pre-commit-hook.mjs`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, POSIX sh hooks).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about intake submission, intake merge or the ref-guard exception.

## Confirmed Scope

Confirmed by: owner, 2026-12-17

### Will do
- `intake-doc-submit.mjs` first tries to push a commit holding ONLY the numbered intake plus the generated index/overview companions directly to `main`, from its isolated detached checkout (seconds, no PR).
- On a non-fast-forward rejection (someone pushed meanwhile) it fetches `main` once, renumbers the intake with the allocator, regenerates the companions and retries once.
- When the push is refused by `main`'s protection (branch protection, rulesets, permission), it falls back to today's PR but does not block the agent: it opens the PR and returns; waiting for checks and merging are completed by a background/detached process or the next AAI run (the pending marker plus intake-stranded / aai-live already surface it). The existing pending-marker and merge-wait code is reused; no busy waiting in the agent's turn.
- An exception in the local AAI:REF-GUARD hook only for this intake commit: allowed only when the pushed/updated commit's diff against its parent contains exclusively the allowed intake paths (the same allow-list `intake-doc-submit` already enforces for auto-merge). Everything else stays refused.
- Config `intake.merge`: `push` (NEW DEFAULT) | `auto` | `wait` | `local`, in `docs/ai/project-config.yaml` via `lib/project-config.mjs`; `merge_wait_minutes` keeps working for the PR fallback.
- Docs (product doc `intake-documentation-pr.md`, `consumer-config.md`, `AGENTS.md` / `SKILL_INTAKE` wording), the aai-live intake panel and `/aai-doctor` messages are updated accordingly.

### Won't do
- Changes to downstream CI.
- Bypassing `main`'s protection: no `--admin`, no bypass actors, no force push.
- Pushing anything other than the intake commit directly.

### Behaviour changes
- In projects with an unprotected `main`, an intake lands on `main` in seconds without a PR and without CI; the numbering guards then run only on `main` after the push.
- In protected projects the agent no longer waits up to 30 minutes for the intake PR.
- `intake.merge` gains the value `push`, which becomes the default (previously `auto`).
- AAI:REF-GUARD gains a narrow exception for an intake-only commit.

## Implementation strategy

- Strategy: tdd
- Rationale: the change adds a second path by which an AAI script writes `main` without an operator, and widens a safety guard. Every new case is written first and observed failing on the unchanged tree; each Test Plan row carries a mutation record. Tests use local bare-origin fixtures and a stubbed `gh`; none reaches GitHub.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: ceremony level 3 (the scope edits `.aai/templates/git-hooks/reference-transaction.sh` and `.aai/scripts/install-pre-commit-hook.mjs`, both in `protected_paths_l3`), and the main checkout is shared with other sessions.
- User decision: worktree (made by the dispatching orchestrator on the owner's brief of 2026-12-17 before Planning; recorded, not an autopilot default)
- Base ref: origin/main
- Worktree branch/path: `change/intake-push-to-main` at `/Users/ales/Projects/aai-worktrees/intake-push-to-main`
- Inline review scope: `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/intake-doc-guard.mjs`, `.aai/scripts/lib/intake-doc.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/lib/live-project-submit.mjs`, `.aai/scripts/lib/live-project-panel.js`, `.aai/scripts/aai-doctor.mjs`, `.aai/templates/git-hooks/reference-transaction.sh`, `.aai/SKILL_INTAKE.prompt.md`, `.aai/AGENTS.md`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/test-aai-intake-doc-pr.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `docs/product/intake-documentation-pr.md`, `docs/product/consumer-config.md`, `CHANGELOG.md`, this spec
- Code review required: true

## Scope

D1 (push first). In `intake.merge: push` (the new default), when no submission branch or prepared receipt exists for the intake, the helper builds the intake commit exactly as today (isolated detached checkout of the fetched `main`, allocator, companion regeneration, `stagedScope`, `guardIntake`), then pushes it with a plain push and no force option: `git push --porcelain origin <head>:refs/heads/main`. Success is a zero exit AND `ls-remote` reporting `refs/heads/main` at `<head>`. On success it removes the pending marker, prints `INTAKE PUSHED main <head> <numbered path>` and exits 0. No PR, no `gh pr` call and no submission receipt. The author checkout is never touched (dirty or not). No GitHub protection or rulesets API is read: the decision comes from the push result alone, so a host answering HTTP 403 to those APIs (a private repository on a free plan) changes nothing and is never reported as an error.
The following exact line is a contract with the mutation column (indentation free):
- `const pushed = spawnSync('git', ['push', '--porcelain', 'origin', `${head}:refs/heads/main`], { cwd, encoding: 'utf8', timeout: 120000 });`

D2 (rejection classes and one retry). `classifyPush({ status, stdout, stderr })` in `lib/intake-doc.mjs` returns `{ kind, reason, text }`, deterministic over git's own output:
- `pushed`: status 0.
- `non-fast-forward`: a porcelain line `!<TAB><src>:<dst><TAB>[rejected] (non-fast-forward)` or `... [rejected] (fetch first)`.
- `refused`: everything else, with `reason` set to `protected` for a `[remote rejected]` line (GitHub GH006 protected branch, GH013 rulesets, Azure TF402455, any pre-receive refusal), `permission` for an HTTP 403 or a "Permission ... denied" line, otherwise `unknown`, followed by the last stderr or porcelain line.
On `non-fast-forward` the helper fetches `main` once, discards the built commit, rebuilds it on the new `main` (the allocator renumbers, companions are regenerated, guards re-run) and pushes once more. A second `non-fast-forward`, or any `refused`, prints `INTAKE PUSH refused (<reason>): <text>` and takes the D3 fallback with the last built commit. It never retries a `refused` push.
The following exact lines are a contract (indentation free):
- `if (/^!\t[^\t]*\t\[rejected\] \((?:non-fast-forward|fetch first)\)$/m.test(stdout)) return { kind: 'non-fast-forward', reason: 'non-fast-forward' };`
- `if (outcome.kind === 'non-fast-forward' && attempt === 0) {`

D3 (non-blocking PR fallback). After a refused push the helper publishes the same commit on `codex/intake/<id>` and opens the PR exactly as today (receipts, identity checks, the SPEC-0377 D2 host file-list guard, the auto-merge request). If auto-merge is enabled it exits 0 as today. If the host refuses the auto-merge request (the SPEC-0379 fallback case) the helper does not wait: it writes the pending marker with the reason `waiting in the background for the checks of PR #<n>, then merge`, starts a detached process `intake-doc-submit.mjs --await-merge <n> <head> --path <draft>` (its own session, stdin ignored, output to `<git common dir>/aai/intake-pending/<id>.log`, unref'd), prints `INTAKE MERGE deferred: a background process waits for the checks of PR #<n>, then merges (log <file>)` and exits 0. The background process re-derives host and repository with the same checks as a submission, confirms the open PR by branch, head and identity, runs the existing `waitAndMerge` with `merge_wait_minutes`, removes the marker on a merge, or rewrites it with `merge unavailable: <reason>`. A process that dies leaves the marker, so `intake-stranded`, the docs-audit report and aai-live keep showing the intake, and re-running the submission resumes from the existing branch and PR. `intake.merge: auto` keeps the foreground wait of SPEC-0379; `wait` and `local` are unchanged.
The following exact line is a contract (indentation free):
- `if (settings.merge === 'push' && merge.fallback) return deferMerge(beforeWait, pr);`

D4 (AAI:REF-GUARD intake exception). The hook keeps refusing a `refs/heads/main` update without `AAI_GIT_WRITE=1`, except when all of the following hold, checked by `node <checkout>/.aai/scripts/intake-doc-guard.mjs --ref-update <old> <new>` (the checkout is `git rev-parse --show-toplevel`, else the parent of the common git dir):
- the transaction holds exactly one `refs/heads/main` line, its old and new values both non-zero (no creation, no deletion);
- `<new>` is a commit whose only parent is `<old>` (a single-commit fast-forward);
- its diff against that parent holds exactly one new numbered intake path and otherwise only `COMPANIONS` paths, and passes `guardIntake` (status draft, identity, regular files, the one creation event in EVENTS).
When node or the guard script is absent, or the check fails, the hook refuses with the existing message. An allowed update prints `AAI:REF-GUARD allowed an intake-only refs/heads/main update (<numbered path>)` on stderr. This covers a local `main` that fast-forwards onto a pushed intake (pull, merge `--ff-only`) and an origin on disk that runs the hook. The helper's own push does not update `refs/heads/main` locally and needs no exception.
The following exact lines are a contract (indentation free):
- `if (parents.length !== 1 || parents[0] !== old) throw new Error('not a single-commit fast-forward of main');`
- `if aai_ok="$(node "$aai_guard" --ref-update "$aai_old" "$aai_new" 2>/dev/null)"; then`

D5 (`intake.merge`). `INTAKE_MERGE_VALUES` becomes `push, auto, wait, local` and `INTAKE_MERGE_DEFAULT` becomes `push`. The error text becomes `invalid intake.merge "<v>" (push, auto, wait or local)`. `merge_wait_minutes` is unchanged and caps both the foreground wait (`auto`) and the background wait (`push` fallback).
The following exact line is a contract (indentation free):
- `export const INTAKE_MERGE_DEFAULT = 'push';`

D6 (docs, aai-live, doctor). `docs/product/intake-documentation-pr.md` describes the push default, the retry, the non-blocking fallback, the exception and the setting, and tells downstream projects to run `docs-audit` and the doc-numbering guards on `main` because an unprotected `main` gets the intake without CI. `docs/product/consumer-config.md` lists `push`. `.aai/AGENTS.md` (the sanctioned exception, lines 49-51) and `.aai/SKILL_INTAKE.prompt.md` STEP 2.65 describe push first and the fallback. aai-live: `helperOutcome` maps `INTAKE PUSHED` to a submission state `pushed` (no URL, no error) and treats it as success (no `--recover` retry); the panel shows `On main (pushed directly)` for it and the submit button's title names push first. `/aai-doctor` CAT-17 PASS text names the intake-only exception (the installer's `Effect:` line is unchanged, see Amendments). One CHANGELOG heading `## [unreleased] — feat: intake is pushed straight to main, with a non-blocking PR fallback`.

D7 (companions). Prompt-corpus growth gets a `JUSTIFIED_ADDITIONS` entry and the TEST-012 checkpoint bump. No new `.aai/**` file, so PROFILES is unchanged. Cases live in the existing `tests/skills/lib/intake-doc-pr.test.mjs` and `tests/skills/test-aai-intake-doc-pr.sh`; no new suite.

D8 (disclosed test changes). The SPEC-0344/0377/0379 cases exercise the PR flow against an unprotected fixture origin. Under the new default they would push. The fixture therefore writes an untracked `docs/ai/project-config.yaml` with `intake:` / `merge: auto`, and the `intakeConfig` helper keeps `merge: auto` in an `intake:` body that names no `merge` row; their assertions are unchanged. TEST-7368 changes its error text to the four values and its absent-settings default to `push`. TEST-7369 keeps its strings; the new docs strings live in TEST-8308.

Non-goals: downstream CI; repository settings; any GitHub protection API call; a force or lease push; pushing anything but the intake commit; Azure beyond what the shared code already does; a configurable retry count.

## Amendments

- 2026-12-17, Implementation (a reduction, additive with disclosure, `--signoff none`; the owner's merge direction signs it): D6 and Spec-AC-10 no longer change the installer's `Effect:` line. That text is not in the owner's Will do list (it names doctor messages, not installer output) and is pinned byte-for-byte by the frozen bash-reference parity suite of `install-pre-commit-hook` (`tests/skills/lib/install-pre-commit-hook.test.mjs` TEST-3984 and the K-case stdout comparisons); changing it would widen the ride into that suite. `install-pre-commit-hook.mjs` leaves the review scope. The doctor's CAT-17 text, which the owner named, carries the exception. `catGitRefGuard` is exported from `aai-doctor.mjs` so TEST-8310 calls the real check.
- 2026-12-17, Implementation (wording precision, `--signoff none`): Spec-AC-02 and TEST-8302 name pushes to `refs/heads/main`. The allocator's existing create-only reservation push (`--force-with-lease=<ref>:` to `refs/aai/docnums/*`) and the existing create-only branch push of the PR fallback are not pushes to main and are unchanged.
- 2026-12-17, Implementation (a hazard the feature introduced, additive with disclosure, `--signoff none`): after a second non-fast-forward `main` has moved again, so the PR fallback's existing stale-base check (`currentBase`) would refuse with exit 3. The helper therefore fetches `main` and rebuilds the commit once more for the PR; it does not push to `main` a third time. TEST-8303 arm (b) covers it (two pushes to main, one PR create, exit 0).
- 2026-12-17, Implementation (a hazard the feature introduced, `--signoff none`): the four hook templates are capped at 330 lines (`tests/skills/test-aai-git-hook-templates.sh` TEST-3444) and the template must hold no early-closing reader pipe (TEST-3437). The D4 hook therefore keeps only the transaction scan and one guard call; the zero-value, parent and allow-list checks live in `refUpdateIntake` (`lib/intake-doc.mjs`), and the guard's own stdout names the intake for the allowed line. The D4 contract line becomes `if aai_ok="$(node "$aai_guard" --ref-update "$aai_old" "$aai_new" 2>/dev/null)"; then` and the TEST-8306 mutation cell follows it. The hook looks for the guard script at the checkout top level, then beside the common git dir.
- 2026-12-17, Validation round 1 (a hazard the feature introduced, `--signoff none`): `tests/skills/test-aai-state.sh` TEST-6508 (SPEC-0361 Spec-AC-04) checked that the ride diff touches no `protected_paths_l3` file other than the three state engine files, on every branch. Its owner approval names the `decision-menu-options-parser` ride only, so on any later branch it refused every L3 ride, this one included (`.aai/templates/git-hooks/reference-transaction.sh`). The diff arm now runs on a branch whose name holds `decision-menu-options-parser` only; the owner-decision ledger arm is unchanged. On a detached CI checkout the branch reads `HEAD`, so the diff arm no longer runs anywhere after that ride; the ledger arm stays the whole test there. TEST-8306 also gained two refused hook edges: two `refs/heads/main` lines in one transaction, and a shell with no node on PATH.
- 2026-12-17, Code review round 1 (a hazard the feature introduced, `--signoff none`): the hook ran `intake-doc-guard.mjs` from the working tree, which a fast-forward merge, pull or hard reset has already replaced with the incoming commit's files; where `.aai/` is tracked, a commit could supply its own guard (repro in `docs/ai/reviews/review-20261217T121552Z.md`). D4 adds one more refusal: the hook refuses before node runs when `git diff --quiet <old> <new> -- .aai` reports a change, so an intake commit never touches `.aai/`. TEST-8306 gained the arm (a commit that rewrites a tracked guard and adds `src/app.js` is refused), RED first (`docs/ai/tdd/intake-push-to-main/red/test_8306-self-judging-commit.log`). D1 success is judged by origin main containing the pushed commit after a fetch (`merge-base --is-ancestor`), not by `ls-remote` equality, so a later commit on top or a lost push reply no longer sends a landed intake to the PR fallback. D3's background process also accepts the intake PR when the host already merged it (it clears the marker and prints `INTAKE MERGED`); a closed, unmerged PR stays a failure.
- 2026-12-17, Code review round 2 (a hazard the feature introduced): the hook still ran the checker file found in the working tree, so a case variant `.AAI/` path (on a case-insensitive disk it overwrites `.aai/`, tracked or gitignored), an uncommitted checker edit, or a symlinked `.aai` let a non-intake update through (repros R1 to R4 in `docs/ai/reviews/review-20261217T123200Z.md`). D4 now runs the checker only when it is the old commit's own: `.aai` is a tracked tree in the old `main` (`git cat-file -t <old>:.aai` is `tree`), the update changes no `.aai` path in any letter case (`:(top,icase).aai`), the checkout's `.aai` equals the old commit's (`git diff --quiet <old> -- ':(top,icase).aai'`), and none of `.aai`, `.aai/scripts`, `.aai/scripts/lib` or the checker is a symlink; otherwise the update is refused. The guard script is looked for at the checkout top level only (the common-dir fallback is gone). Consequence: where `.aai/` is gitignored (the usual downstream install) the exception never applies; the push itself still delivers the intake to the origin, and a local `main` catches up with `AAI_GIT_WRITE=1` as before. TEST-8306 now runs on a tracked `.aai` base and gained a second case with one arm per repro (case variant, gitignored layout, uncommitted checker edit under a plain `git commit`, symlinked `.aai`), each red first (`docs/ai/tdd/intake-push-to-main/red/test_8306-checker-hardening.log`); TEST-8301 and TEST-8305 gained the lost-reply landed push and the already-merged or closed PR, red against the round-1 code (`docs/ai/tdd/intake-push-to-main/red/test_8301-8305-landed-merged.log`).
- 2026-12-17, PR #734 review (Codex P2, a hazard the feature introduced): a caller that lost the result of a landed push could neither retry (exit 3, the rebuilt checkout already held the numbered copy) nor `--recover` (it only knew PRs). D1 adds: with no submission branch and no prepared receipt, the helper (and `--recover`, when the draft is present) fetches `main`; when exactly one numbered intake with this id and the saved draft's content (number aside) is already there, it clears the marker, prints `INTAKE PUSHED main <main> <path>` and pushes nothing. `--recover` takes this path only when no PR receipt exists (a PR flow keeps `recoverPR` and its `INTAKE PR <url>`, TEST-6420), and a same-id intake with other content on main is never reported as delivered. aai-live adopts such a recovered `INTAKE PUSHED` in place of the first run's error (`recoveredOutcome`, PR #736 Codex P2). TEST-8301 gained the case (a retry and a `--recover` after a landed push), red first (`docs/ai/tdd/intake-push-to-main/red/test_8301-retry-after-landed-push.log`).
- Sign-off: the orchestrator signs off every amendment above under the owner's standing grant ("udělej vše ty"), 2026-12-17.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01. Verification: TEST-8301.
- Intake AC-002 maps to Spec-AC-02. Verification: TEST-8302.
- Intake AC-003 maps to Spec-AC-03. Verification: TEST-8303.
- Intake AC-004 maps to Spec-AC-04. Verification: TEST-8304.
- Intake AC-005 maps to Spec-AC-05. Verification: TEST-8305.
- Intake AC-006 maps to Spec-AC-06. Verification: TEST-8306.
- Intake AC-007 maps to Spec-AC-07. Verification: TEST-8307.
- Intake AC-008 maps to Spec-AC-08, Spec-AC-09 and Spec-AC-10. Verification: TEST-8308, TEST-8309, TEST-8310.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `intake.merge` is absent and the origin `main` accepts the push the system SHALL push exactly one commit whose only parent is the previous `main` and whose diff holds only the numbered intake and companion pages, make no `gh pr` call, create no `codex/intake/` branch, leave the dirty author checkout byte-identical, print `INTAKE PUSHED`, leave no marker and exit 0. | done | docs/ai/tdd/intake-push-to-main/green/test_8301.log | — | D1 |
| Spec-AC-02 | WHEN a commit lands on the origin `main` between the build and the push the system SHALL never overwrite it: every push to `refs/heads/main` carries no force or lease option and the final origin `main` has that commit as an ancestor. | done | docs/ai/tdd/intake-push-to-main/green/test_8302.log | — | D1, D2 |
| Spec-AC-03 | WHEN the first push is rejected as non-fast-forward the system SHALL fetch once, renumber against the new `main` (a concurrent CHANGE-0001 makes this intake CHANGE-0002), regenerate companions and push once more; WHEN the second push is also rejected the system SHALL open the PR instead. | done | docs/ai/tdd/intake-push-to-main/green/test_8303.log | — | D2 |
| Spec-AC-04 | WHEN the push is refused by the origin (a pre-receive refusal) the system SHALL open the documentation PR; `classifyPush` SHALL classify non-fast-forward, fetch first, GH006, GH013, TF402455, HTTP 403, permission denied, unknown text and success deterministically, and only the two rejected forms as `non-fast-forward`. | done | docs/ai/tdd/intake-push-to-main/green/test_8304.log | — | D2, D3 |
| Spec-AC-05 | WHEN the push is refused and the host refuses auto-merge the system SHALL return within 15 s with `INTAKE MERGE deferred`, exit 0, keep the pending marker and have made no plain merge call; the background process SHALL then merge the submitted head once the checks pass and remove the marker. | done | docs/ai/tdd/intake-push-to-main/green/test_8305.log | — | D3 |
| Spec-AC-06 | WHEN AAI:REF-GUARD sees a `refs/heads/main` update without `AAI_GIT_WRITE=1` the system SHALL allow it only for a single-commit fast-forward whose diff is one numbered intake plus companions, and SHALL refuse an extra path, a two-commit fast-forward, a creation and a deletion, also with a dirty main checkout. | done | docs/ai/tdd/intake-push-to-main/green/test_8306.log | — | D4 |
| Spec-AC-07 | `intakeSettings` SHALL default to `push` for an absent file or section, accept `push`, `auto`, `wait` and `local`, and refuse any other value naming the four values. | done | docs/ai/tdd/intake-push-to-main/green/test_8307.log | — | D5 |
| Spec-AC-08 | The product doc, consumer-config doc, AGENTS.md, SKILL_INTAKE STEP 2.65 and one CHANGELOG `## [unreleased]` heading SHALL name the push default, the fallback and `docs-audit` / doc-numbering on `main`. | done | docs/ai/tdd/intake-push-to-main/green/test_8308.log | — | D6, D7 |
| Spec-AC-09 | WHEN the helper pushed directly the aai-live submission SHALL record state `pushed` without a recover retry and the panel SHALL label it `On main (pushed directly)`. | done | docs/ai/tdd/intake-push-to-main/green/test_8309.log | — | D6 |
| Spec-AC-10 | The `/aai-doctor` CAT-17 PASS text SHALL name the intake-only exception, and the doctor probe SHALL still report the installed template as armed. | done | docs/ai/tdd/intake-push-to-main/green/test_8310.log | — | D6 |

## Implementation plan

- `lib/intake-doc.mjs`: `classifyPush`; `refUpdateIntake(cwd, old, new)` (parents check, one intake candidate, `guardIntake`).
- `intake-doc-guard.mjs`: `--ref-update <old> <new>` mode printing `INTAKE GUARD OK ...` or refusing with exit 3.
- `reference-transaction.sh`: collect the main lines; for exactly one non-zero/non-zero main line without `AAI_GIT_WRITE=1`, locate the guard script and allow on its exit 0; otherwise the existing refusal.
- `intake-doc-submit.mjs`: factor the isolated build into `build(base)` returning `{ head, numbered }`; push loop (at most two attempts) in `push` mode for a fresh intake; `--await-merge <n> <head>` mode; `deferMerge`.
- `lib/project-config.mjs`: values and default.
- `lib/live-project-submit.mjs` and `lib/live-project-panel.js`: `pushed` state.
- `aai-doctor.mjs`: wording, and `catGitRefGuard` exported for the test.
- Edge cases: a dirty author checkout; a non-fast-forward with a concurrent intake of the same type; two rejections; a refused push followed by an accepted auto-merge; a dead background process (marker stays); a hook with node absent (refuse).

## Test Plan

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-8301 | Spec-AC-01 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8301`: no project config, unprotected bare origin, author checkout with a modified tracked file and an untracked file. Exit 0, `INTAKE PUSHED main <sha> docs/issues/CHANGE-0001-example.md`, origin main parent equals old main, diff names only the intake and companions, no `pr` call in the host log, no `codex/intake/` ref on origin, author `git status` and file bytes unchanged, no marker. RED pre-change: a PR is opened. | target `.aai/scripts/lib/project-config.mjs`; `sed:s/export const INTAKE_MERGE_DEFAULT = 'push';/export const INTAKE_MERGE_DEFAULT = 'auto';/` makes the default open a PR and the case must fail | green |
| TEST-8302 | Spec-AC-02 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8302`: the git transport stub commits a foreign file onto the bare main just before the first push to main. Every logged push argv to `refs/heads/main` lacks `--force`, `-f`, `--force-with-lease` and a `+` refspec (the allocator's create-only reservation push is not a push to main); the final origin main has the foreign commit as an ancestor. RED pre-change: no push to main happens. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/\['push', '--porcelain', 'origin'/['push', '--porcelain', '--force', 'origin'/` force-pushes over the foreign commit and the case must fail | green |
| TEST-8303 | Spec-AC-03 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8303`: (a) the stub lands a concurrent `CHANGE-0001-other` intake on main before the first push: two pushes to main, one extra fetch, the pushed intake is `CHANGE-0002-example.md`, exit 0. (b) the stub lands a foreign commit before every push: two pushes to main, then `INTAKE PUSH refused (non-fast-forward)` and a PR create. RED pre-change: no push to main. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(outcome\.kind === 'non-fast-forward' && attempt === 0\) \{/if (false) {/` never retries and arm (a) must fail | green |
| TEST-8304 | Spec-AC-04 | unit + integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8304`: `classifyPush` over fixed porcelain/stderr samples (non-fast-forward, fetch first, GH006, GH013, TF402455, HTTP 403, permission denied, unknown, success) returns the expected kind and reason; plus a bare origin whose pre-receive hook prints a GH006 line and exits 1: `INTAKE PUSH refused (protected)`, one PR create, auto-merge enabled, exit 0. RED pre-change: `classifyPush` is not exported. | target `.aai/scripts/lib/intake-doc.mjs`; `sed:s/return \{ kind: 'refused', reason: 'protected', text \};/return { kind: 'non-fast-forward', reason: 'protected', text };/` classifies a remote refusal as retryable and the case must fail | green |
| TEST-8305 | Spec-AC-05 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8305`: protected origin, `AUTO_MERGE_FAIL`, `CHECKS_SEQ` pending for several polls then passing, `merge_wait_minutes: 0.2`. The helper exits 0 within 15 s with `INTAKE MERGE deferred`, the marker holds the background reason and no plain merge is logged at return; within 30 s the background process makes exactly one plain merge pinned to the head and removes the marker. RED pre-change: no push mode. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(settings\.merge === 'push' && merge\.fallback\) return deferMerge\(beforeWait, pr\);//` makes the helper wait in the foreground and the case must fail | green |
| TEST-8306 | Spec-AC-06 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8306`: a clone with the template hook installed, a modified tracked file and an untracked file in its checkout, `AAI_GIT_WRITE` unset. `git merge --ff-only` onto an intake-only commit succeeds and prints the allowed line; onto an intake plus `src/app.js` commit, onto two stacked intake commits, an `update-ref` creation of main in a fresh repo and `update-ref -d` all fail with `AAI:REF-GUARD refused`. `intake-doc-guard.mjs --ref-update` agrees on each. RED pre-change: the intake-only merge is refused. | target `.aai/templates/git-hooks/reference-transaction.sh`; `sed:s/if aai_ok="\$\(node "\$aai_guard" --ref-update "\$aai_old" "\$aai_new" 2>\/dev\/null\)"; then/if true; then/` allows every single main update and the case must fail | green |
| TEST-8307 | Spec-AC-07 | unit | tests/skills/test-aai-intake-doc-pr.sh | `test_8307`: `intakeSettings` over no file, an `attribution:`-only file, `merge: push`, `merge: auto`, `merge: sometimes`; the last names `(push, auto, wait or local)`. RED pre-change: default is auto and push is refused. | target `.aai/scripts/lib/project-config.mjs`; `sed:s/\['push', 'auto', 'wait', 'local'\]/['auto', 'wait', 'local']/` refuses push and the case must fail | green |
| TEST-8308 | Spec-AC-08 | unit | tests/skills/test-aai-intake-doc-pr.sh | `test_8308` pins the docs: product doc names `intake.merge: push`, `INTAKE PUSHED`, `INTAKE MERGE deferred`, `non-fast-forward`, `docs-audit` and doc-numbering on main; consumer-config names `push`; AGENTS.md and SKILL_INTAKE name push first; CHANGELOG has the heading (or its rolled form). RED pre-change: strings absent. | target `docs/product/intake-documentation-pr.md`; `sed:s/INTAKE PUSHED/INTAKE SENT/g` drops the documented line and the case must fail | green |
| TEST-8309 | Spec-AC-09 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8309`: a real push-path run's stdout through `helperOutcome` gives `{ state: 'pushed', url: null, error: null }`; `live-project-panel.js` renders the `pushed` label. RED pre-change: the run is reported as an error. | target `.aai/scripts/lib/live-project-submit.mjs`; `sed:s/if \(!error && pushed\) return/if (false) return/` reports a pushed intake as an error and the case must fail | green |
| TEST-8310 | Spec-AC-10 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8310`: `catRefGuard`-equivalent doctor run (`aai-doctor.mjs --json`) over a fixture with the template hook installed reports CAT-17 PASS with `intake-only`. RED pre-change: `catGitRefGuard` is not exported and the text is absent. | target `.aai/scripts/aai-doctor.mjs`; `sed:s/intake-only single-commit update/main update/` drops the wording and the case must fail | green |

Seams crossed: helper to origin (real git push against a bare repository, TEST-8301..8305); helper to allocator and companion generators on a moved `main` (TEST-8303); helper to host (stubbed `gh` with argv log, TEST-8303..8305); helper to the pending marker read by `intake-stranded` and aai-live (TEST-8305); the hook to `intake-doc-guard.mjs` and `guardIntake` (real git transactions, TEST-8306); the helper's stdout to aai-live (TEST-8309); the installed hook to the doctor probe (TEST-8310).

Residual risks:
- Real GitHub push rejection text is reproduced from known samples (GH006, GH013, TF402455, HTTP 403), not observed live in a test; unknown text is classified `refused` and falls back to a PR, never retried or forced.
- The push path is proven only against local fixtures: this repository's `main` is protected, so here every intake takes the fallback.
- In an unprotected repository an intake reaches `main` without CI; the local guards (allocator, `guardIntake`) ran before the push and the doc-numbering guards run on `main` afterwards (in this repo's CI; downstream projects are told to run them).
- The background waiter is a detached process; a machine sleep or reboot ends it. The marker then stays and the next submission or `/aai-merge` completes the merge.
- The hook spawns node for an unauthorized `main` update; without node it refuses as before.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-intake-doc-pr --skill aai-git-ref-guard --skill aai-prompt-diet --skill aai-doctor` exits 0.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and no command of the ride reached real GitHub except the sanctioned intake submission (#731) and the ride's own PR.

## Evidence contract

Per artifact: ref_id `intake-push-to-main`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/intake-push-to-main/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |
