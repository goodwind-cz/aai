---
id: intake-push-to-main
type: change
number: 308
status: draft
user_visible: true
capability: intake-documentation-pr
links:
  pr: []
  commits: []
---

# Intake is pushed straight to main

## Summary
- `intake-doc-submit.mjs` first pushes the intake-only commit (the numbered intake plus its generated index and overview companions) directly to `main` from its isolated detached checkout. It falls back to today's documentation pull request only when `main`'s protection refuses the push, and in that case it opens the PR and returns at once instead of waiting for checks in the agent's turn.

## Motivation / Business Value
- Owner, 2026-12-17: in a downstream project without "Allow auto-merge" and with a slow CI that runs full suites even on docs-only PRs, writing an intake took 2 minutes and getting it onto `main` took 30, because the helper waits for the PR checks and then merges (SPEC-0379 D1).
- AAI cannot change downstream CI. The owner wants an intake to go straight to `main`.
- Expected impact: in projects with an unprotected `main` an intake lands in seconds; in protected projects the agent no longer blocks for up to `merge_wait_minutes`.

## Scope
- In scope: the push-first submission path, one non-fast-forward retry with renumbering, the non-blocking PR fallback, a narrow AAI:REF-GUARD exception for the intake commit, the new `intake.merge: push` default, and the docs, aai-live panel and `/aai-doctor` wording.
- Out of scope: downstream CI changes; any bypass of `main`'s protection; any direct push of anything other than the intake commit.

## Affected Area
- `.aai/scripts/intake-doc-submit.mjs` (submission flow, PR fallback, pending marker, merge wait).
- `.aai/scripts/lib/intake-doc.mjs` (the intake allow-list `COMPANIONS` and `guardIntake`).
- `.aai/scripts/lib/project-config.mjs` (`intake.merge` values and default, `intakeSettings`).
- `.aai/templates/git-hooks/reference-transaction.sh` and `.aai/scripts/install-pre-commit-hook.mjs` (AAI:REF-GUARD).
- `.aai/scripts/aai-doctor.mjs`, the aai-live intake panel (`generate-live-status.mjs` / `aai-live-serve.mjs`), `.aai/scripts/intake-stranded.mjs` (reads the pending markers).
- Docs: `docs/product/intake-documentation-pr.md`, `docs/product/consumer-config.md`, `.aai/AGENTS.md`, `.aai/SKILL_INTAKE.prompt.md` STEP 2.65.

## Project rules (context, PROJECT RULES FIRST)
- Every intake lands on `main` at once, through an intake-only documentation PR with host auto-merge: `docs/issues/CHANGE-0302-intake-lands-on-main.md:14` (Summary) and `docs/specs/SPEC-0377-spec-intake-lands-on-main.md`; codified in `.aai/AGENTS.md:49-51` and `.aai/SKILL_INTAKE.prompt.md:73` (STEP 2.65).
- Where the host refuses auto-merge the helper waits for the checks and merges once, never `--admin`, never `--auto`; `intake.merge` is `auto | wait | local` with `merge_wait_minutes` (default 30): `docs/issues/CHANGE-0303-intake-merge-fallback.md:40-42` and `docs/specs/SPEC-0379-spec-intake-merge-fallback.md`; implemented in `.aai/scripts/intake-doc-submit.mjs:200-254` and `.aai/scripts/lib/project-config.mjs:177-188`.
- Only a PR whose file list is the numbered intake plus `docs/INDEX.md`, `docs/INDEX.violations.md`, `docs/ai/overview.html`, `docs/ai/overview-data.json`, `docs/USER_GUIDE.md` (and the EVENTS ledger) may merge without an operator: `docs/product/intake-documentation-pr.md:67` and `.aai/scripts/lib/intake-doc.mjs:10` (`COMPANIONS`), enforced in `.aai/scripts/intake-doc-submit.mjs:174-176`.
- AAI:REF-GUARD, installed by `install-pre-commit-hook` (`.aai/scripts/install-pre-commit-hook.mjs:521`), refuses any `refs/heads/main` update unless `AAI_GIT_WRITE=1` is set: `.aai/templates/git-hooks/reference-transaction.sh:15-41`.
- This intake is an explicit, owner-requested change to the CHANGE-0302 / CHANGE-0303 rule (PR-first becomes push-first); the current rule above is recorded as context.

## Desired Behavior (To-Be)
- `intake.merge: push` (the new default, also without the file or the key): after the existing allocation, companion regeneration, `stagedScope` and `guardIntake` checks, the helper pushes the intake commit to `refs/heads/main` of `origin` with a plain, non-force push from its isolated detached checkout. On success it removes the pending marker and exits 0 with no PR.
- Non-fast-forward rejection (someone pushed meanwhile): fetch `main` once, rebuild the commit on the new base (renumber with the allocator, regenerate companions, re-run the guards) and push once more. A second rejection goes to the PR fallback.
- Rejection by `main`'s protection (branch protection, rulesets, missing permission) or any rejection the helper cannot classify: fall back to the documentation PR on `codex/intake/<id>`. The helper opens the PR and returns without waiting for checks. The pending marker stays; waiting and merging are completed by a detached background process or the next AAI run, reusing the existing pending-marker and `waitAndMerge` code. `intake-stranded` and aai-live surface the pending intake until it reaches `main`.
- `intake.merge: auto` keeps today's PR flow (auto-merge, else wait-and-merge); `wait` opens the PR only; `local` stays offline. `merge_wait_minutes` keeps governing the PR fallback wait.
- AAI:REF-GUARD permits a `refs/heads/main` update without `AAI_GIT_WRITE=1` only when the new commit's diff against its parent contains exclusively the intake allow-list paths (one numbered intake plus the companions). Every other update stays refused.

## Acceptance Criteria
- AC-001: With `intake.merge` absent or `push`, against a local bare-origin fixture with an unprotected `main`, a submission pushes exactly one commit whose diff against its parent holds only the numbered intake and the companion pages; it exits 0, prints the pushed head, opens no PR and leaves no pending marker.
- AC-002: The push is a plain non-force push (no `--force`, no `--force-with-lease`); a test proves a concurrent commit on the fixture origin is never overwritten.
- AC-003: On a non-fast-forward rejection the helper fetches `main` once, renumbers the intake with the allocator, regenerates the companions, re-runs the guards and retries once; a second rejection goes to the PR fallback. A fixture with a concurrent intake of the same type proves the retried intake gets the next free number.
- AC-004: A rejection classified as protection or permission, and any unclassified rejection, falls back to opening the documentation PR (stubbed host CLI); the helper returns without polling checks, keeps the pending marker with a reason, and names the fallback in its output. Classification of git stderr is deterministic and covered by fixtures for non-fast-forward, protected branch, ruleset, permission denied and unknown text.
- AC-005: After the fallback, the wait for checks and the merge are completed outside the agent's turn (a detached background process or the next AAI run) through the existing `waitAndMerge` and pending-marker code; no busy wait runs inside the helper's foreground process in push mode.
- AC-006: AAI:REF-GUARD lets a `refs/heads/main` update through without `AAI_GIT_WRITE=1` only when the new commit's diff against its parent is limited to the intake allow-list; an update touching any other path, a multi-commit update, or a non-commit update is still refused. Fixtures cover a dirty or uncommitted main checkout.
- AC-007: `intake.merge` accepts `push`, `auto`, `wait`, `local` with `push` as the default via `lib/project-config.mjs`; an invalid value still refuses with exit 3; `merge_wait_minutes` still applies to the PR fallback.
- AC-008: `docs/product/intake-documentation-pr.md`, the consumer configuration doc, `.aai/AGENTS.md` and `.aai/SKILL_INTAKE.prompt.md` describe the push default, the fallback and the setting; the product doc tells downstream projects to run `docs-audit` / the doc-numbering guards on `main`. The aai-live intake panel and `/aai-doctor` messages reflect the push default and the fallback. CHANGELOG has an `[unreleased]` entry.

## Verification
- Existing intake suites (no new suite): `env -u AAI_ROLE` runs of the intake-doc-submit, project-config, ref-guard/install-pre-commit-hook, intake-stranded, aai-live and aai-doctor suites against bare-origin fixtures (bare origin with `symbolic-ref HEAD`, fixtures set their own `user.email`/`user.name`) and a stubbed host CLI; never real GitHub.
- `node .aai/scripts/docs-audit.mjs --check --strict` and the doc-numbering guards on the resulting tree.

## Constraints / Risks
- In an unprotected repository an intake reaches `main` without CI; the numbering guards then run only on `main` after the push. This repo's main CI runs the doc-numbering guards; downstream projects should run them on `main`.
- The AAI source repo has a protected `main`, so this repo exercises the fallback path; the push path is proven only against local fixtures.
- Classifying git's rejection text is host-specific; the conservative default for unknown text is the PR fallback, never a retry or force.
- A REF-GUARD exception widens a safety guard; it must compare exactly the commit's diff against its parent and nothing else.
- No secret is referenced.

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

## Notes
- Design notes from the owner: push with a plain non-force push so a non-fast-forward is rejected (`--force-with-lease=main:<sha>` is not allowed); distinguish rejection reasons from git's stderr deterministically with a conservative default to the PR fallback; test the push path against local bare-origin fixtures.
- Observation for Planning: a push from the detached checkout updates the local `refs/remotes/origin/main`, not `refs/heads/main`; Planning decides where the REF-GUARD exception actually applies (for example a local fast-forward of `main` or an origin that runs the hook) and keeps it limited to the intake allow-list.
- Product doc decision: `user_visible: true`, capability `intake-documentation-pr` (existing `docs/product/intake-documentation-pr.md` is updated).
