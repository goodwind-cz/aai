---
id: spec-intake-merge-fallback
type: spec
number: 379
status: done
mutation_gate: v1
frozen_sha256: 4ef1a3b3d4040170f57648a3dec7bc74baab3ab0c3f7a3e56433ed81269cd313
ceremony_level: 2
links:
  requirement: intake-merge-fallback
  intake: docs/issues/CHANGE-0303-intake-merge-fallback.md
  rfc: null
  pr:
    - 708
  commits:
    - 78aeee00
---

# Intake PR merges itself without the "Allow auto-merge" setting: wait for checks, then a pinned merge, and the intake.merge setting

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0303-intake-merge-fallback.md` (id `intake-merge-fallback`). Submitted with the current helper as PR #704, which itself exited 4 because this repository does not allow auto-merge: the problem this spec solves.
- Prior specs: `docs/specs/SPEC-0377-spec-intake-lands-on-main.md` (default submission, auto-merge, pending marker, D2 host-side scope guard) and `docs/specs/SPEC-0344-spec-intake-documentation-pr.md` (the helper and its receipts). Their contracts stay; this spec adds a branch after the auto-merge refusal and amends one SPEC-0377 test (D7).
- Code: `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/lib/platform-adapter.mjs` (existing `prMerge` and `prView`, unchanged).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, no dependencies).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about intake submission, auto-merge or intake merge settings.

## Implementation strategy

- Strategy: tdd
- Rationale: the change extends the one place where an AAI script merges into `main` without an operator. Every new case is written first and observed failing on the unchanged tree (the helper never waits, never calls a plain `gh pr merge`, and reads no `intake:` setting). Each Test Plan row gets a mutation record. Tests stub `gh` entirely and use a local bare origin; no test reaches GitHub or merges a real PR.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: a PR-bound change to the intake merge exception, run in parallel with another ride that edits the same canon. The ride already runs in its own worktree.
- User decision: worktree (made by the dispatching orchestrator before Planning; autopilot default)
- Base ref: origin/main
- Worktree branch/path: `change/intake-merge-fallback` at `/Users/ales/Projects/aai-worktrees/intake-merge-fallback`
- Inline review scope: `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/SKILL_INTAKE.prompt.md`, `.aai/INTAKE_COMMON.md`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/test-aai-intake-doc-pr.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `docs/product/intake-documentation-pr.md`, `docs/product/consumer-config.md`, `CHANGELOG.md`, this spec
- Code review required: true

## Scope

D1 (wait-and-merge fallback). In `intake.merge: auto` (the default), after the PR is confirmed open the helper requests auto-merge exactly as SPEC-0377 D1 does. When the host refuses the auto-merge request itself (`prAutoMerge` exits non-zero, for example "Auto merge is not allowed for this repository"), the helper prints `INTAKE AUTO-MERGE unavailable: <reason>` as before and then waits for the PR's checks instead of stopping:
- It prints `INTAKE WAIT for the checks of PR #<n> (at most <N> min), then merge`.
- Each poll reads `gh pr view <n> --json state,headRefOid,reviewDecision,statusCheckRollup` through the existing release adapter `prView`. A poll ends the wait with a reason when the PR is no longer `OPEN`, when its head is no longer the submitted commit, when `reviewDecision` is `REVIEW_REQUIRED` or `CHANGES_REQUESTED`, or when any check failed. A check run counts as passed when it is `COMPLETED` with conclusion `SUCCESS`, `NEUTRAL` or `SKIPPED`, and as pending while not `COMPLETED`; a status context counts as passed on `SUCCESS` and pending on `PENDING` or `EXPECTED`. Everything else is a failure, named in the reason.
- The wait is over when no check is pending and at least one passed. A PR with no checks at all is treated as pending for a settle window of min(60 s, cap/2), so checks that have not registered yet are not skipped; after it, the merge is attempted and branch protection decides.
- The poll interval is min(15 s, max(50 ms, cap/20)); it is not a setting.
- When the wait is over the helper calls the existing adapter method `prMerge` once: `gh pr merge <n> --repo <host>/<owner>/<repo> --squash --match-head-commit <submitted head>`. Never `--admin`, never `--auto`, so branch protection still decides. On success it removes the pending marker, prints `INTAKE MERGED (squash, head <sha>)` and exits 0. A PR that a human merged during the wait (state `MERGED`) also exits 0 with `INTAKE MERGED (merged on the host while waiting)`.
- Any end of the wait other than a merge prints `INTAKE MERGE unavailable: <reason>`, writes the pending marker with reason `merge unavailable: <reason>` and exits 4. A refused merge reports the host's last stderr line as `host refused the merge: <text>`.
- No fallback after the D2 scope refusal of SPEC-0377, after an unreadable host file list, or on Azure Repos: those keep today's exit 4.
The following exact lines are a contract with the mutation column (indentation free):
- `if (checks.failed.length) return { merged: false, reason: 'checks failed: ' + checks.failed.join(', ') };`
- `if (REVIEW_BLOCKS.includes(view.reviewDecision)) return { merged: false, reason: 'branch protection requires a review (' + view.reviewDecision + ')' };`
- `if (waited >= capMs) return { merged: false, reason: 'checks did not finish within ' + minutes + ' min' };`
- `const result = release.prMerge({ repo: target, n: pr.number, head });`
- `if (!merge.fallback) return { merged: false, marker: 'auto-merge unavailable: ' + merge.reason };`

D2 (one guard for both merge paths). The SPEC-0377 D2 host file-list guard runs once, before any merge request, for the pinned head. Only a PR that passed it can reach the auto-merge request, and only a host refusal of that request (never a scope refusal) sets `fallback`, so the plain merge of D1 is reachable only through the same guard. The guard is not copied.

D3 (the `intake:` section of the project config). `docs/ai/project-config.yaml`, read by `lib/project-config.mjs`, gains a section:

```yaml
intake:
  merge: auto              # auto | wait | local
  merge_wait_minutes: 30   # a number greater than 0, at most 1440
```

- `merge: auto` (default, also when the file, the section or the key is absent): D1.
- `merge: wait`: open the PR only. No auto-merge request and no merge call. The helper prints `INTAKE AUTO-MERGE unavailable: intake.merge is wait; the PR waits for a human merge`, writes the pending marker with that reason and exits 4.
- `merge: local`: exactly as `--local` (SPEC-0377 D5), with the marker reason `local only (intake.merge: local)`.
- `merge_wait_minutes`: the cap on the D1 wait, default 30. A decimal is allowed (for example `0.5`). On timeout the reason is `checks did not finish within <N> min`, with N as configured.
- Parse rules follow the file's convention: two-space rows, quotes and a trailing ` # comment` allowed, an unknown key, a repeated key or section, or an invalid value is an error of the file. A top-level `intake: <value>` or a dotted `intake.merge:` line is an error too (the section form is the only form). Like `attribution:`, the intake settings are returned even when an unrelated line of the file is malformed, so an unrelated error never turns `wait` back into `auto`. A file that exists but cannot be read is an error for the intake settings.
- In the helper an intake settings error is a refusal, never a silent default: `INTAKE SUBMIT REFUSE <file>: line <n>: invalid intake.merge "<v>" (auto, wait or local)` (or the matching `merge_wait_minutes` text), exit 3 and the pending marker, before any host or network call. `--recover` does not read the settings.
The following exact lines are a contract (indentation free):
- `if (settings.merge === 'wait') {`
- `if (settings?.error) throw new Error(settings.error);`
- `if (!INTAKE_MERGE_VALUES.includes(v)) return { value: null, error: 'invalid intake.merge "' + v + '" (auto, wait or local)' };`

D4 (canon and docs; wording only where it describes exit 4 or auto-merge). `.aai/SKILL_INTAKE.prompt.md` STEP 2.65 says that a refused auto-merge falls back to waiting for checks and a pinned squash merge, that exit 4 now means the PR is open but not merged, and names `intake.merge`. `.aai/INTAKE_COMMON.md` is touched only if it describes exit 4 or auto-merge. `docs/product/intake-documentation-pr.md` describes the fallback, the setting, the cap and their defaults, and drops the claim that the repository setting is needed. `docs/product/consumer-config.md` lists the `intake:` section. One CHANGELOG heading `## [unreleased] — feat: intake PR merges itself after its checks when auto-merge is off`. `.aai/AGENTS.md` is not in scope (see Residual risks).

D5 (companions). Prompt-corpus byte growth gets a `JUSTIFIED_ADDITIONS` entry and a TEST-012 bump. No new `.aai/**` file, so PROFILES is unchanged unless the parallel ride's merge needs it. The new cases live in the existing `tests/skills/lib/intake-doc-pr.test.mjs` and `tests/skills/test-aai-intake-doc-pr.sh`, already in suite-map. If the suite's runtime needs it, the disclosed one-minute bump of the skills-selected-sharded `timeout-minutes` (TEST-4039) applies.

D6 (out of scope). Repository settings, the aai-live dashboard (it keeps reading `INTAKE PR` and the `INTAKE AUTO-MERGE unavailable` line; its 10-minute helper timeout ends a longer wait and its `--recover` then finds the open PR), Azure Repos beyond today's exit 4, and any refactor.

D7 (disclosed amendment of a SPEC-0377 test). TEST-7332 pinned "host refuses auto-merge, exit 4, one merge call". Under D1 that refusal leads to the wait. The test keeps its name and mutation, and now also makes the stub refuse the plain merge, so the run still ends with exit 4, the PR URL, the host text and the marker, with exactly one `--auto` call and one plain merge call. The fixture `gh` stub refuses only `--auto` merges for `AUTO_MERGE_FAIL` and gains `MERGE_FAIL`, `REVIEW_DECISION` and `CHECKS_SEQ` for the new cases.

Non-goals: changing branch protection or repository settings; a merge path for any non-intake PR; an Azure wait-and-merge; making the poll interval or settle window configurable.

## Amendments

- 2026-12-13, code review round 1 (additive with disclosure, `--signoff none`; the owner's merge direction signs it). All three are hazards the feature itself introduced (standing decision 2026-09-12) and stay inside the owner's point 1 ("never bypasses branch protection", "the pending marker stays"):
  - NB-2: the checks poll also reads `mergeStateStatus`. The helper merges only when GitHub reports `CLEAN`, `HAS_HOOKS` or `UNSTABLE`; `BLOCKED` and `UNKNOWN` keep waiting (so an admin token is never used against protection), and a PR still `BLOCKED` at the cap ends with `branch protection still blocks the merge after <N> min (BLOCKED)`; `BEHIND`, `DIRTY` and `DRAFT` end the wait at once with `the PR cannot merge (<state>)`. TEST-7363 gained the BLOCKED and DIRTY arms.
  - NB-1: the pending marker is written (silently) before the wait starts, so a run killed while waiting still leaves the intake pending; success removes it. SKILL_INTAKE STEP 2.65 says to run the helper with a timeout above `intake.merge_wait_minutes`. TEST-7361 gained the marker-during-wait arm; the prompt-diet credit is +229 B.
  - NB-4: TEST-7361 gained the no-check settle-window arm and the merged-on-host arm; TEST-7362 gained the closed-PR and moved-head arms.
  - NB-3 (a transient checks-poll failure ends the wait with exit 4 and the marker; fail-safe, no merge) is an accepted residual. NB-5 (aai-live shows the auto-merge refusal, not the merge stop reason) goes to the aai-live ride.
- 2026-12-13, PR #708 bot review (Codex P2; additive with disclosure, `--signoff none`): a plain merge command that GitHub accepts may only enqueue the PR (merge queue). After the command the helper re-reads the PR state and reports `INTAKE MERGED` only on `MERGED`; a PR still open at the cap ends with exit 4 and the marker kept. Spec-AC-02 and TEST-7361 (queued arm) say so. A hazard the feature introduced (standing decision 2026-09-12), inside point 1.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01. Verification: TEST-7360.
- Intake AC-002 maps to Spec-AC-02. Verification: TEST-7361.
- Intake AC-003 maps to Spec-AC-03 and Spec-AC-04. Verification: TEST-7362, TEST-7363 and the amended TEST-7332.
- Intake AC-004 maps to Spec-AC-05. Verification: TEST-7364.
- Intake AC-005 maps to Spec-AC-06. Verification: TEST-7365.
- Intake AC-006 maps to Spec-AC-07, Spec-AC-08 and Spec-AC-09. Verification: TEST-7366, TEST-7367 and TEST-7368.
- Intake AC-007 maps to Spec-AC-10. Verification: TEST-7369.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the host accepts auto-merge the system SHALL make exactly one `gh pr merge` call (with `--auto`), no checks poll and no plain merge, print no `INTAKE WAIT` line and exit 0. | done | docs/ai/tdd/intake-merge-fallback/green/test_7360.log | — | D1 |
| Spec-AC-02 | WHEN the host refuses auto-merge and the PR's checks are pending and then pass the system SHALL poll until they pass, call `gh pr merge <n> --squash --match-head-commit <submitted head>` exactly once without `--auto` or `--admin`, re-read the PR state until the host reports `MERGED` (an accepted command that leaves the PR open past the cap is exit 4, `the merge was accepted but the PR did not merge within N min`, marker kept), remove an existing pending marker, print `INTAKE MERGED` and exit 0. | done | docs/ai/tdd/intake-merge-fallback/green/test_7361.log | — | D1 |
| Spec-AC-03 | WHEN a check of the PR fails during the wait the system SHALL make no plain merge call, print `INTAKE MERGE unavailable: checks failed:` naming the check, keep the pending marker and exit 4. | done | docs/ai/tdd/intake-merge-fallback/green/test_7362.log | — | D1 |
| Spec-AC-04 | WHEN the PR's review decision is REVIEW_REQUIRED, or the host refuses the plain merge, the system SHALL print the reason (`requires a review`, or the host text), keep the pending marker and exit 4. | done | docs/ai/tdd/intake-merge-fallback/green/test_7363.log, docs/ai/tdd/intake-merge-fallback/green/test_7332.log | — | D1 |
| Spec-AC-05 | WHEN the checks stay pending past `merge_wait_minutes` the system SHALL make no plain merge call, print `checks did not finish within <N> min`, keep the pending marker and exit 4. | done | docs/ai/tdd/intake-merge-fallback/green/test_7364.log | — | D1, D3 |
| Spec-AC-06 | WHEN the host file list holds a path besides the intake and its generated pages and the host would refuse auto-merge the system SHALL make no `gh pr merge` call of either kind and no checks poll, and exit 4 with the D2 reason. | done | docs/ai/tdd/intake-merge-fallback/green/test_7365.log | — | D2 |
| Spec-AC-07 | WHEN `intake.merge` is `wait` the system SHALL open the PR, make no `gh pr merge` call, print `intake.merge is wait`, write the marker and exit 4. | done | docs/ai/tdd/intake-merge-fallback/green/test_7366.log | — | D3 |
| Spec-AC-08 | WHEN `intake.merge` is `local` the system SHALL make no gh, fetch, push or ls-remote call, print `INTAKE LOCAL`, write the marker with reason `local only (intake.merge: local)` and exit 0. | done | docs/ai/tdd/intake-merge-fallback/green/test_7367.log | — | D3 |
| Spec-AC-09 | WHEN `intake.merge` or `merge_wait_minutes` holds an invalid value (or the section is written in a non-section form) the system SHALL refuse with exit 3 naming the key and the allowed values, make no gh or network call, and the reader SHALL report the defaults auto and 30 for an absent file or section. | done | docs/ai/tdd/intake-merge-fallback/green/test_7368.log | — | D3 |
| Spec-AC-10 | The product doc, consumer-config doc, SKILL_INTAKE STEP 2.65 and one CHANGELOG `## [unreleased]` heading SHALL name the wait-and-merge fallback, `intake.merge` with its three values and `merge_wait_minutes` with its default 30. | done | docs/ai/tdd/intake-merge-fallback/green/test_7369.log | — | D4, D5 |

## Implementation plan

- `lib/project-config.mjs`: `INTAKE_MERGE_VALUES`, `INTAKE_MERGE_DEFAULT = 'auto'`, `INTAKE_WAIT_MINUTES_DEFAULT = 30`, `INTAKE_WAIT_MINUTES_MAX = 1440`; the parser recognizes the `intake:` header, its two rows and the non-section forms, records values and errors in an `intake` result returned in every case, and also adds the errors to the file's errors; `intakeSettings(cfg)` returns `{ merge, waitMinutes, error }`.
- `intake-doc-submit.mjs`: read the settings after the identity (not under `--recover`); `--local` or `merge: local` take the D5 path; after `INTAKE PR` a `deliver()` step returns either a merged outcome (one `clearPending` call) or a pending outcome (one `markPending` and one `process.exitCode = 4`), so the SPEC-0377 contract lines stay single; `autoMerge()` returns `fallback: true` only for a host refusal; `waitAndMerge()` and `checkBuckets()` implement D1; the sleep is `Atomics.wait`.
- Tests: the fixture stub learns `CHECKS_SEQ` (a JSON list of rollups, one per checks poll, the last repeating), `REVIEW_DECISION` and `MERGE_FAIL`, and refuses only `--auto` merges for `AUTO_MERGE_FAIL`. The cases write `docs/ai/project-config.yaml` with a small cap (for example `merge_wait_minutes: 0.05`) to keep each wait under a few seconds.
- Edge cases: a rollup that is not a list (treated as no checks); a check without a name (named `unnamed check`); a PR merged by a human during the wait; a head moved during the wait; an unreadable config file.

## Test Plan

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-7360 | Spec-AC-01 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7360` runs the TEST-7360 case of `tests/skills/lib/intake-doc-pr.test.mjs`: default host, one `pr merge` with `--auto`, no `pr view` asking for `statusCheckRollup`, no `INTAKE WAIT`, exit 0. A regression pin: it is green on the unchanged tree, so its RED is the mutation run only; disclosed. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(merge\.enabled\) return/if (false) return/` makes an accepted auto-merge fall through and the case must fail | green |
| TEST-7361 | Spec-AC-02 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7361`: `AUTO_MERGE_FAIL`, a seeded pending marker, `merge_wait_minutes: 0.05`, `CHECKS_SEQ` pending then success. Two or more checks polls, exactly one plain `pr merge` with `--squash` and `--match-head-commit` equal to the pushed head and without `--auto` or `--admin`, `INTAKE MERGED`, no marker, exit 0. Queued arm (Codex P2, PR #708): `MERGE_QUEUED`, cap 0.01: one plain merge, no `INTAKE MERGED`, exit 4, marker kept. RED pre-change: exit 4, no plain merge; queued arm RED before the fix: exit 0. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/const result = release\.prMerge\(\{ repo: target, n: pr\.number, head \}\);/const result = { status: 0 };/` skips the merge call and the case must fail | green |
| TEST-7362 | Spec-AC-03 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7362`: `AUTO_MERGE_FAIL`, `CHECKS_SEQ` with a failed `lint` check run and a failed status context. No plain merge, `INTAKE MERGE unavailable: checks failed: lint`, marker reason holds it, exit 4. RED pre-change: no wait at all, reason is only the auto-merge text. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(checks\.failed\.length\) return/if (false) return/` ignores a failed check and the case must fail | green |
| TEST-7363 | Spec-AC-04 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7363`: (a) `REVIEW_DECISION=REVIEW_REQUIRED` with passing checks: no plain merge, `requires a review (REVIEW_REQUIRED)`, exit 4, marker. (b) passing checks and `MERGE_FAIL`: one plain merge, `INTAKE MERGE unavailable: host refused the merge:` with the stub text, exit 4, marker. RED pre-change: no review or merge text. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(REVIEW_BLOCKS\.includes\(view\.reviewDecision\)\) return/if (false) return/` merges past a required review and the case must fail | green |
| TEST-7364 | Spec-AC-05 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7364`: `AUTO_MERGE_FAIL`, `merge_wait_minutes: 0.01`, checks stay pending. No plain merge, `checks did not finish within 0.01 min`, marker, exit 4, finishes within 20 s. RED pre-change: no wait text. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(waited >= capMs\) return/if (false) return/` never times out; the case's own 20 s child timeout must fail it | green |
| TEST-7365 | Spec-AC-06 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7365`: `FILES_EXTRA=src/app.js` together with `AUTO_MERGE_FAIL` and passing checks. Zero `pr merge` calls, zero checks polls, the D2 reason naming `src/app.js`, exit 4. RED pre-change: green already on the old tree (nothing merges), so RED is the mutation run only; disclosed. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(!merge\.fallback\) return/if (false) return/` lets a scope refusal reach the plain merge and the case must fail | green |
| TEST-7366 | Spec-AC-07 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7366`: `intake:` / `merge: wait`. PR URL, zero `pr merge` calls, `intake.merge is wait`, marker reason holds it, exit 4. RED pre-change: exit 0 with an auto-merge call. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(settings\.merge === 'wait'\) \{/if (false) {/` ignores wait and the case must fail | green |
| TEST-7367 | Spec-AC-08 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7367`: `merge: local` without the flag. Exit 0, `INTAKE LOCAL`, marker reason `local only (intake.merge: local)`, no host log, no fetch, push or ls-remote. RED pre-change: a PR is opened. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/localFlag \|\| settings\?\.merge === 'local'/localFlag/` ignores the setting and the case must fail | green |
| TEST-7368 | Spec-AC-09 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7368`: `merge: sometimes`, `merge_wait_minutes: 0`, `merge_wait_minutes: soon` and a top-level `intake.merge: wait` each refuse with exit 3, `INTAKE SUBMIT REFUSE` naming the key, no host log and no push; plus `loadProjectConfig` over no file and over a file with only `attribution:` answers `intakeSettings` auto, 30, no error. RED pre-change: the runs open a PR. | target `.aai/scripts/lib/project-config.mjs`; `sed:s/if \(!INTAKE_MERGE_VALUES\.includes\(v\)\) return/if (false) return/` accepts any value and the case must fail | green |
| TEST-7369 | Spec-AC-10 | unit | tests/skills/test-aai-intake-doc-pr.sh | `test_7369` pins the docs: the product doc names `intake.merge`, `wait`, `local`, `merge_wait_minutes` and `30`; consumer-config names the `intake:` section; SKILL_INTAKE names the fallback and `intake.merge`; CHANGELOG has the heading (or its rolled form). RED pre-change: the strings are absent. | target `docs/product/intake-documentation-pr.md`; `sed:s/merge_wait_minutes/wait_cap/g` drops the documented key and the case must fail | green |

Seams crossed: the helper and the host (stubbed `gh` with real argv logging, TEST-7360..7368); the helper and the project config reader (real file in the fixture, TEST-7366..7368); the helper and the pending marker read by `intake-stranded.mjs` (TEST-7361, 7362, 7364). The aai-live seam is not changed (D6) and is covered by the existing TEST-6420.

Residual risks:
- Real GitHub behaviour of `statusCheckRollup`, `reviewDecision` and a plain `gh pr merge --match-head-commit` on a protected branch is not exercised. Tests never touch GitHub; the first real submission after merge is the live proof.
- A repository with no checks at all merges after the settle window; one whose checks register later than that window is merged before they start unless protection requires them. Branch protection still decides.
- `.aai/AGENTS.md` describes the exception as "merges by host auto-merge". It stays accurate about which PR may merge, but not about the mechanism; the owner's scope excludes AGENTS.md, so this is reported, not changed.
- aai-live's 10-minute helper timeout is shorter than the default 30-minute cap; aai-live then recovers the open PR. Follow-up for the aai-live ride.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-intake-doc-pr --skill aai-prompt-diet --skill aai-doctor` (selected + CORE between rounds) exits 0.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and no command of the ride reached real GitHub except the sanctioned intake submission (#704) and the ride's own PR.

## Evidence contract

Per artifact: ref_id `intake-merge-fallback`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/intake-merge-fallback/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.
