---
id: pr-sweep-blob-maxbuffer
type: issue
number: null
status: draft
links:
  pr: []
  commits: []
---

# The merge gates read a ledger blob over 1 MiB as a failure or as an absent file

## Summary

Two merge gates read a committed ledger with `git show <ref>:<path>` through `execFileSync` and set no `maxBuffer`. Node's default is 1 MiB. `docs/ai/EVENTS.jsonl` is now 1,064,566 bytes on main and `docs/ai/decisions.jsonl` is 2,576,589 bytes, so both reads overflow with `ENOBUFS`. This intake files follow-up `fu-pr-sweep-blob-maxbuffer` (P2, recorded by the ride for PR #654).

## Type

- bug

## Impact

- `lib/pr-sweep.mjs` `isStaleHeadSafeDelta` cannot prove that a commit after a recorded sweep touches only append-only telemetry. Every PR that carries a committed `pr_sweep` record is then refused as stale-head by `lane-gate.mjs --sweep-check` and by the hook gate. This blocks the merge of PR #654. Severity: P2, it blocks every merge that commits its sweep record.
- `merge-policy.mjs` `readAtBase` reads `docs/ai/decisions.jsonl` at the base. On `ENOBUFS` its stderr matches none of the bad-ref patterns, so it returns `null`, which means "the file is absent". The policy is then validated against an empty decisions ledger, every lane's `decision_ref` is unresolvable, and every lane merge is denied as `policy_invalid`. The reason is wrong, and the lane path is dead.
- A latent fail-open in `readGitBlob`: on `ENOBUFS` the ref still resolves, so the read is classified as "path absent at this ref" and the before-blob becomes `''`. A ledger rewritten from over 1 MiB down to under 1 MiB then reads as a pure append (`after.startsWith('')`) and the stale-head check allows it.

## Current Behavior

- Reproduced 2026-12-10 on `0bcc21ef`: `isStaleHeadSafeDelta(repo, '773e68de', 'ce743f22')` returns `false`. The same call with a larger buffer returns `true` (the ride for PR #654 measured it at 64 MiB).
- Reproduced 2026-12-10 on `0bcc21ef`: `readAtBase(repo, 'origin/main', 'docs/ai/decisions.jsonl')` returns `null`, although the file exists at that commit.
- Cause: `.aai/scripts/lib/pr-sweep.mjs` lines 175 (`git show`) and 210 (`git diff --name-only`), and `.aai/scripts/merge-policy.mjs` line 843 (`git show`), call `execFileSync` without `maxBuffer`. Both catch blocks then classify a spawn-level error (`err.code` is `ENOBUFS`) as "path absent".

## Expected Behavior

- Every git read in `lib/pr-sweep.mjs` (`show`, `diff --name-only`) and the `git show` and `git diff` reads in `merge-policy.mjs` carry an explicit, generous `maxBuffer` (256 MiB, `1 << 28`, consistent with `suite-reuse.mjs`; `docs-audit-core.mjs` and `check-binding.mjs` use 1 GiB and 64 MiB).
- A ledger blob over 1 MiB is read in full: an appended EVENTS ledger over 1 MiB is stale-head safe, and `readAtBase` returns the full `decisions.jsonl`.
- A read that still fails at the spawn level (a blob over the new buffer, git missing) is a read failure, never "path absent". `isStaleHeadSafeDelta` returns `false` and `readAtBase` throws, so the gates keep failing closed.

## Steps to Reproduce

1. In a checkout of main at `0bcc21ef`, run `node -e "import('./.aai/scripts/lib/pr-sweep.mjs').then(m=>console.log(m.isStaleHeadSafeDelta(process.cwd(),'773e68de','ce743f22')))"`. Observe `false`.
2. Run `node -e "import('./.aai/scripts/merge-policy.mjs').then(m=>console.log(m.readAtBase(process.cwd(),'origin/main','docs/ai/decisions.jsonl')))"`. Observe `null`.

## Verification

- A new test builds a scratch repository with a ledger blob over 1 MiB. An append-only commit is stale-head safe; a rewrite that shrinks the ledger below 1 MiB is not. Both cases are RED before the fix.
- A new test asserts that `readAtBase` returns the full content of a decisions ledger over 1 MiB (RED before the fix), and that a read failure at the spawn level throws instead of returning `null`.
- Selected suites plus CORE pass through `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh`; one full sweep with `AAI_TEST_TIMEOUT=3600` runs before close.

## Constraints / Risks

- `.aai/scripts/hook-gate.mjs` and `.aai/scripts/claude-hook-gate.sh` are `protected_paths_l3` (`docs/ai/docs-audit.yaml`). The hook gate imports `lib/pr-sweep.mjs`, so it gets the fix without an edit. Neither L3 file changes.
- A read failure must fail closed. The fix only lets a read succeed where it used to overflow; it never turns a failed read into an allow.
- Other unbounded `git show` reads of growing ledgers outside the merge gates (`metrics-flush.mjs` `eventsAppendOnlyWarning`, `reconcile-telemetry.mjs` `headBlobOrNull`) degrade silently the same way. They are not gates; they are filed as a follow-up, not fixed here.
- Secrets preflight: not applicable (no secret referenced).

## Notes

- Project rule: `lib/pr-sweep.mjs` `isStaleHeadSafeDelta` header: "Any git failure denies too (returns false): this predicate only ever ADDS an ALLOW ... never invents a new false ALLOW out of a tool error."
- Project rule: `merge-policy.mjs` `readAtBase` header: null only "when the path is genuinely absent at that commit".
- Source: follow-up `fu-pr-sweep-blob-maxbuffer` recorded on the branch of PR #654 (`docs/ai/decisions.jsonl`, 2026-12-10T08:42:52Z).
- Human intake time: null (autopilot default).
