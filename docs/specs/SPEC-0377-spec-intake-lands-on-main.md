---
id: spec-intake-lands-on-main
type: spec
number: 377
status: done
mutation_gate: v1
frozen_sha256: 829eea415aaaca765c077a2ef479e7a97d916f7b487f5f9ec3e5ea63ee9a2ea8
ceremony_level: 2
links:
  requirement: intake-lands-on-main
  intake: docs/issues/CHANGE-0302-intake-lands-on-main.md
  rfc: null
  pr: []
  commits: []
---

# Every intake lands on main at once: default intake-only PR with auto-merge, and a stranded-intake detector

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0302-intake-lands-on-main.md` (id `intake-lands-on-main`). It was submitted with the current helper as PR #701, so the intake itself went straight to main.
- Prior spec: `docs/specs/SPEC-0344-spec-intake-documentation-pr.md`. It covers the submission helper, its receipts and its scope guard. This spec changes its default (opt-in `--submit` becomes the default) and amends its TEST-001 pin "Without `--submit`, intake stays fully local and offline" (D6).
- Code: `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/lib/intake-doc.mjs` (`COMPANIONS`, `guardIntake`, `intakePath`, `intakeTypes`), `.aai/scripts/lib/platform-adapter.mjs` (`githubRelease`), `.aai/scripts/docs-audit.mjs`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, no dependencies).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about intake submission, auto-merge or stranded intakes.

## Implementation strategy

- Strategy: tdd
- Rationale: the change gives an AAI script the power to merge into `main` by itself, which is otherwise an operator action. Every new case is written first and observed failing on the unchanged tree: the helper never calls `gh pr merge`, never writes a pending marker, has no `--local` mode, and no detector exists. Each Test Plan row gets a mutation record from `mutation-run.mjs`. Tests use the suite's stubbed `gh` and a local bare origin. No test reaches real GitHub.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: a PR-bound, multi-surface change. The ride already runs in its own worktree, `/Users/ales/Projects/aai-worktrees/intake-lands-on-main`, on branch `change/intake-lands-on-main`.
- User decision: worktree (made by the dispatching orchestrator before Planning; autopilot default)
- Base ref: origin/main
- Inline review scope: `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/intake-stranded.mjs`, `.aai/scripts/lib/stranded-intakes.mjs`, `.aai/scripts/lib/platform-adapter.mjs`, `.aai/scripts/lib/live-project-submit.mjs`, `.aai/scripts/docs-audit.mjs`, `.aai/SKILL_INTAKE.prompt.md`, `.aai/INTAKE_COMMON.md`, `.aai/AGENTS.md`, `.aai/system/PROFILES.yaml`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/lib/intake-stranded.test.mjs`, `tests/skills/test-aai-intake-doc-pr.sh`, `tests/skills/suite-map.yaml`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-merge-cleanup.sh`, `docs/product/intake-documentation-pr.md`, `CHANGELOG.md`, this spec
- Code review required: true

## Scope

D1 (the delivery mechanism, chosen by the owner on 2026-12-13: "PR + auto-merge"). `/aai-intake` saves and checks the draft as before, then always runs `intake-doc-submit.mjs --path <draft>`. The helper keeps its whole SPEC-0344 contract: the detached worktree from fetched `main`, allocation of only this draft, the regenerated companions, scope-guarded staging, the receipts and the confirmed PR. After the PR is confirmed open it now requests host auto-merge:
- GitHub: `gh pr merge <n> --repo <host>/<owner>/<repo> --auto --squash --match-head-commit <head>`, through a new `prAutoMerge` method on the GitHub release adapter. `--match-head-commit` pins the request to the head the helper built and checked. A later push to the branch cannot be merged by this request. Branch protection on `main` still decides when the merge happens. Auto-merge waits for the required checks and never bypasses them (no `--admin`).
- Azure Repos: no auto-merge path in this helper (the intake's recorded assumption). The run degrades as in D3 with the reason `auto-merge is not available for azure in this helper`.
- On success the helper prints `INTAKE PR <url>`, then `INTAKE AUTO-MERGE enabled (squash, head <sha>)`, removes any pending marker for this id (D4) and exits 0.
- `--submit` stays accepted by the prompt as a no-op alias for the default. The script never had that flag.

D2 (the narrow merge exception). `.aai/AGENTS.md` keeps "merging is operator-only" and gains one sanctioned exception: an intake-only documentation PR opened by `intake-doc-submit.mjs` merges itself through host auto-merge. The script enforces the exception, not prose. Immediately before requesting auto-merge it reads the PR's file list from the host (`prView` with `json: 'files'`). It requests nothing unless that list contains the numbered intake, and every other path is one of `COMPANIONS` (`docs/INDEX.md`, `docs/INDEX.violations.md`, `docs/ai/overview.html`, `docs/ai/overview-data.json`, `docs/USER_GUIDE.md`). This is a second, host-side check on top of the existing git-side `guardIntake` of the same head. Any other PR (a work ride, a release, a fix) is never auto-merged by any AAI script. The following exact line is a contract with the mutation column and must exist verbatim in `intake-doc-submit.mjs` (indentation free):
- `if (outside.length) return { enabled: false, reason: 'PR diff holds paths besides the intake and its generated pages: ' + outside.join(', ') };`

D3 (honest degradation; never silently local). Three exit codes:
- 0: the PR is open and auto-merge is enabled (or `--local`, D5).
- 3 (unchanged meaning): `INTAKE SUBMIT REFUSE <reason>`, with no PR. This covers no `origin`, no or unauthenticated `gh`/`az`, unsupported platform, offline fetch or push, and every existing SPEC-0344 refusal. When the draft's identity was readable, the helper also writes a pending marker and prints `INTAKE PENDING <marker path>`.
- 4 (new): the PR is open, but auto-merge was not enabled. The helper prints `INTAKE PR <url>`, then `INTAKE AUTO-MERGE unavailable: <reason>` and `INTAKE PENDING <marker path>`. Reasons are the host's refusal text (for example a repository with "Allow auto-merge" off), the D2 scope refusal, and the Azure reason. The PR stays open for a human merge.
`--recover` stays read-only and never requests auto-merge, as SPEC-0344 made it. The aai-live submit path (`lib/live-project-submit.mjs`) treats exit 4 with an `INTAKE PR` line as submitted and keeps the auto-merge reason. It does not discard a real PR as an error.
The following exact lines are a contract with the mutation column (indentation free):
- `process.exitCode = 4;`
- `if (pendingId) markPending(cwd, pendingId, rel, error.message);`

D4 (the pending marker). One JSON file per intake id at `<git common dir>/aai/intake-pending/<id>.json`, shape `{"v":1,"id":"<id>","path":"<draft path>","reason":"<text>","at":"<ISO UTC>"}`. It is written with `runtime-file.mjs` `atomicWrite` and read with `loadOrDegrade` (amended 2026-12-13, review round 1 B1). It lives beside the existing SPEC-0344 submission receipts: shared by every worktree of the clone, never committed, never pushed. The helper writes it on D3 exits 3 (identity readable) and 4, and on `--local`. It removes it on exit 0 with auto-merge enabled. The following exact line is a contract (indentation free):
- `clearPending(cwd, identity.id);`

D5 (the opt-out). `/aai-intake --local` is the only opt-out, for offline work or a project with no Git host. The intake is saved, checked and indexed locally as before (old STEP 2.6). Then `intake-doc-submit.mjs --local --path <draft>` validates the draft's identity, writes the pending marker with reason `local only (--local)`, prints `INTAKE LOCAL <path>` and `INTAKE PENDING <marker path>`, and exits 0. It makes no network, `gh`, `az`, fetch or push call. The detector keeps surfacing the intake until it reaches `main`. There is no flag that opens the PR without auto-merge: the owner chose auto-merge as the default, and a human can still disable it on the PR. The following exact line is a contract (indentation free):
- `if (local) {`

D6 (canon). `.aai/SKILL_INTAKE.prompt.md`: STEP 2.4's "Without `--submit` ... local and offline" sentence and STEP 2.65 change to say that the submission is the default, auto-merges, has the exit 0/3/4 contract and offers the `--local` opt-out. A new instruction says that after a submitted intake, follow-up work (Planning, implementation) starts from a branch or worktree of `main` that holds the numbered intake. The retained local DRAFT copy is never committed on a work branch. If a ride starts before the merge lands, it rebases onto `main` once the merge lands and deletes the copy. STEP 2.6 runs only for `--local` or a degraded submission. `.aai/INTAKE_COMMON.md` DURABLE DOC IDENTITY changes its "explicit /aai-intake --submit" to the default submission. `.aai/AGENTS.md` gains the rule and the D2 exception. The per-type `INTAKE_*.prompt.md` files say nothing about local-only behaviour (they only name the draft path), so they stay unchanged. SPEC-0344's TEST-001 regex pin moves to the new wording (amendment disclosed here; the behaviour it pinned is the one this spec changes).

D7 (the detector and where it surfaces). A new library `.aai/scripts/lib/stranded-intakes.mjs` and a CLI `.aai/scripts/intake-stranded.mjs [--json] [--prs] [--input <gh-pr-list.json>] [--limit <n>]`, both read-only.
- Main is `refs/remotes/origin/HEAD`'s target, else `refs/remotes/origin/main`, else `refs/heads/main`. If none exists, the scan names that and reports nothing.
- An intake path is a file directly in a type directory with the type's prefix, taken from the `INTAKE_COMMON.md` table that `intakeTypes()` reads: `docs/issues/{CHANGE,ISSUE,DEBT}`, `docs/requirements/PRD`, `docs/rfc/RFC`, `docs/releases/REL`, `docs/specs/RES`. The filename is `<PREFIX>-(DRAFT|<digits>)-<slug>.md`. A spec draft is not an intake.
- The durable id is the filename slug (the allocator keeps it). An intake is on main when an intake path with the same slug exists in main's tree.
- Branch source: every `refs/remotes/origin/*` ref other than HEAD and main (local, already-fetched refs; no fetch). Candidates are the intake paths added on the branch since its merge base with main (`git diff --name-only --no-renames --diff-filter=A <main>...<ref>`).
- PR source (`--prs`): two read-only queries, `gh pr list --state open` and `gh pr list --state closed --search is:unmerged`, each with `--limit <n>` (default 100) and `--json number,state,headRefName,url,files`, or a fixture with `--input` (amended 2026-12-13, see Amendments). Only `OPEN` and `CLOSED` (closed without merge) PRs count; `MERGED` PRs do not. With `gh` missing or failing, the PR part is skipped with the line `NOTE pull requests not scanned: <reason>` and the branch and marker parts still report. When either list is as long as `--limit`, a NOTE says it may be truncated.
- Marker source: every D4 marker whose id is not on main. A damaged marker (torn, foreign or unreadable) is still reported as a `pending` row named by its file stem with reason `marker unreadable (...)`, so it can never vanish from the report (amended 2026-12-13, review round 1 B1).
- The result is one row per stranded intake id and source: `id`, `path`, `source` (`branch`, `pr` or `pending`), `where` (branch name, `#<n> <state>` or the marker path) and `reason` for markers.
- Read-only: only `git for-each-ref`, `rev-parse`, `symbolic-ref`, `diff` and `ls-tree` reads, file reads, and the optional `gh pr list`. No fetch and no ref, index, working-tree or remote change. Exit 0 whether or not something is stranded; exit 2 on usage.
- The following exact lines are a contract (indentation free):
  - `return entries.filter(entry => !onMain.has(entry.id));`
  - `if (pr.state !== 'OPEN' && pr.state !== 'CLOSED') continue;`
  - `notes.push('pull requests not scanned: ' + reason);`
Surface: the docs-audit report. Justification: docs-audit is already the owner's docs hygiene classification. Orphan, false-open and duplicate-id findings live there, `/aai-docs-audit` renders it, and it already reads git locally. A stranded intake is a docs hygiene class ("an intake that exists, but not where the index looks"). The branch and marker parts need only local git, so they fit docs-audit's offline, deterministic contract. The PR part needs the network and `gh`, so it stays in the CLI (`--prs`), which the docs-audit section names. aai-live is a zero-token local page with no docs-hygiene surface. aai-issues triages platform issues, not documents. Both would need new plumbing; that is a follow-up, not this scope. In docs-audit's full, unscoped mode only (not `--quick`, not `--path`, not `--changed-from`), when at least one intake is stranded:
- a summary line `- Stranded intakes: <N> (<id>, ...)`;
- a section `### Stranded intakes (not on main): <N>`, with a table of Id, Source, Where and Path and a footer naming `node .aai/scripts/intake-stranded.mjs --prs` for the pull-request scan and `git fetch --prune` for fresh refs.
It is report-only. It never changes the verdict, the needs-triage count or an exit code, and a repository with nothing stranded keeps byte-identical output. The following exact line is a contract (indentation free):
- `lines.push('### Stranded intakes (not on main): ' + stranded.items.length);`

D8 (product docs and changelog). `docs/product/intake-documentation-pr.md` is updated in place: the default submission, auto-merge, the exit contract, `--local`, the detector and the "Allow auto-merge" repository setting. One `## [unreleased] — feat: every intake lands on main at once` CHANGELOG entry (house `<type>: <title>` form; amended 2026-12-13, see Amendments).

D9 (companions). New `.aai/**` files are classified in `.aai/system/PROFILES.yaml`. Prompt-corpus byte growth gets a `JUSTIFIED_ADDITIONS` entry and a TEST-012 bump. The new test file runs from `tests/skills/test-aai-intake-doc-pr.sh`, and its paths are added to the suite's `suite-map.yaml` globs.

Non-goals: rescuing the intakes stranded today (a separate ride); auto-merging any non-intake PR; an Azure auto-complete path; an aai-live or aai-issues panel for stranded intakes; fetching inside the detector.

## Amendments

- 2026-12-13, implementation (additive with disclosure, `--signoff none`; the owner's merge direction signs it):
  - D7's single `gh pr list --state all --limit 200` query with `files` failed on this repository with "unexpected end of JSON input". The host does not answer one response that large. It is now two smaller queries, open and closed-unmerged, with a default limit of 100 each. Merged PRs are no longer fetched at all; the state filter of the contract line still drops them.
  - D8's CHANGELOG heading follows the house `<type>: <title>` form stated in the CHANGELOG preamble: `feat: every intake lands on main at once`.
  - Review round 1 B1: the pending marker is a runtime sidecar, so it is written atomically and read with `loadOrDegrade`. A damaged marker is reported as a row (D4, D7). TEST-7336 and TEST-7340 gained a torn-marker case, including a torn marker alone reaching the full docs-audit report (RED `docs/ai/tdd/intake-lands-on-main/red/test_7336_r2.log` and `test_7340_r2.log`).
  - Review round 2 S1: TEST-7331 gained the missing-intake arm (a host file list holding only generated pages, or no list at all, refuses with exit 4 and no merge call). RED with the arm removed: `docs/ai/tdd/intake-lands-on-main/red/test_7331_r3.log`.
  - Disclosed test change outside the new rows: SPEC-0344's TEST-009 now clears the host log after its submission. The submission itself requests auto-merge, and the test's "no merge call" assertion is about the directed-merge preflight. AGENTS.md's +232 B is not credited in the prompt-diet ledger, because it is outside TEST-010's accounting and a credit would break TEST-2824's zero-headroom pin.
  - Post-PR CI (release dry-run): TEST-7341 also accepts the rolled `## [vYYYY.MM.DD] — feat: every intake lands on main at once` heading, because the release rehearsal re-runs every CHANGELOG reader after the rollup. The delivery-time `[unreleased]` heading of D8 is unchanged.
  - Codex P1 on PR #703 (D7, Degrade-with-NOTE): when the scan cannot run (no main ref, a branch without a merge base) and there are no rows, the full docs-audit report still prints `- NOTE stranded intakes: <note>` in its summary. A layer with no readable intake type table is not applicable and stays silent; the type-table check now runs before the main-ref check. TEST-7340 gained the no-main-ref arm (RED: docs/ai/tdd/intake-lands-on-main/red/test_7340_r4.log).

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01. Verification: TEST-7330.
- Intake AC-002 maps to Spec-AC-02. Verification: TEST-7331.
- Intake AC-003 maps to Spec-AC-03. Verification: TEST-7332 and the amended TEST-006 Azure arm.
- Intake AC-004 maps to Spec-AC-04. Verification: TEST-7333.
- Intake AC-005 maps to Spec-AC-05. Verification: TEST-7334.
- Intake AC-001 and AC-004 (no stale marker) map to Spec-AC-06. Verification: TEST-7335.
- Intake AC-006 maps to Spec-AC-07 and Spec-AC-08. Verification: TEST-7336, TEST-7338 and TEST-7339.
- Intake AC-007 maps to Spec-AC-09 and Spec-AC-10. Verification: TEST-7340 and TEST-7341.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `intake-doc-submit.mjs --path <draft>` confirms an open GitHub PR the system SHALL call `gh pr merge <n> --repo <host>/<repo> --auto --squash --match-head-commit <head>` exactly once with the PR head it built, print `INTAKE PR <url>` and `INTAKE AUTO-MERGE enabled`, and exit 0. | done | docs/ai/tdd/intake-lands-on-main/green/test_7330.log | — | D1 |
| Spec-AC-02 | WHEN the host's file list for the PR contains any path that is neither the numbered intake nor a COMPANIONS page (or lacks the intake) the system SHALL make no `gh pr merge` call, print `INTAKE AUTO-MERGE unavailable` naming the extra paths, write the pending marker and exit 4. | done | docs/ai/tdd/intake-lands-on-main/green/test_7331.log, docs/ai/tdd/intake-lands-on-main/green/test_7331_r3.log | — | D2 |
| Spec-AC-03 | WHEN the host refuses auto-merge (for example the repository does not allow it) the system SHALL print the PR URL and `INTAKE AUTO-MERGE unavailable: <host reason>`, write the pending marker and exit 4; on Azure it SHALL degrade the same way with the azure reason. | done | docs/ai/tdd/intake-lands-on-main/green/test_7332.log | — | D3 |
| Spec-AC-04 | WHEN submission fails before a PR exists (failed authentication, missing gh or unreachable origin) the system SHALL exit 3 with `INTAKE SUBMIT REFUSE`, print `INTAKE PENDING <marker>`, and leave a marker JSON with v, id, path, reason and at under the git common dir. | done | docs/ai/tdd/intake-lands-on-main/green/test_7333.log | — | D3, D4 |
| Spec-AC-05 | WHEN run with `--local` the system SHALL make no gh, fetch or push call, write the pending marker with reason `local only (--local)`, print `INTAKE LOCAL` and `INTAKE PENDING`, and exit 0. | done | docs/ai/tdd/intake-lands-on-main/green/test_7334.log | — | D5 |
| Spec-AC-06 | WHEN a submission for an id that has a pending marker ends with auto-merge enabled the system SHALL remove that marker. | done | docs/ai/tdd/intake-lands-on-main/green/test_7335.log | — | D4 |
| Spec-AC-07 | WHEN `intake-stranded.mjs --json` runs in a clone whose origin branches add intakes the system SHALL report exactly the intakes whose slug is not on main (and every pending marker whose id is not on main), ignore spec drafts and intakes already on main, and leave refs, index, working tree and markers byte-identical. | done | docs/ai/tdd/intake-lands-on-main/green/test_7336.log, docs/ai/tdd/intake-lands-on-main/green/test_7336_r2.log | — | D7 |
| Spec-AC-08 | WHEN run with `--prs` the system SHALL report intakes from OPEN and CLOSED-unmerged PRs that are not on main and skip MERGED PRs; WHEN gh is missing it SHALL print `NOTE pull requests not scanned` and still report branches and markers with exit 0. | done | docs/ai/tdd/intake-lands-on-main/green/test_7338.log, docs/ai/tdd/intake-lands-on-main/green/test_7339.log | — | D7 |
| Spec-AC-09 | WHEN a full unscoped docs-audit runs in a clone with a stranded intake the system SHALL print the summary line and the `### Stranded intakes (not on main)` section, with the verdict and `--check --strict` exit code unchanged; `--quick`, `--path` and a clone with nothing stranded SHALL print neither. | done | docs/ai/tdd/intake-lands-on-main/green/test_7340.log, docs/ai/tdd/intake-lands-on-main/green/test_7340_r2.log | — | D7 |
| Spec-AC-10 | The canon SHALL state the default submission with auto-merge, the `--local` opt-out, the follow-up-from-main rule and the narrow merge exception (SKILL_INTAKE, INTAKE_COMMON, AGENTS); the product doc and one CHANGELOG `## [unreleased]` heading SHALL describe them; the new files SHALL be classified in PROFILES and wired in suite-map. | done | docs/ai/tdd/intake-lands-on-main/green/test_7341.log | — | D6, D8, D9 |

## Implementation plan

- `lib/platform-adapter.mjs` `githubRelease`: add `prAutoMerge: ({ repo: r, n, head }) => gh(['pr', 'merge', String(n), ...repo(r), '--auto', '--squash', '--match-head-commit', head])`. Azure release gets no method; the helper checks for it.
- `intake-doc-submit.mjs`:
  - argument parsing accepts `--local` (with `--path`) alongside `--recover`;
  - `markPending` and `clearPending` use `receiptFiles`' common-dir resolution;
  - `autoMerge()` runs after the final `confirmedPR`. It reads files via `release.prView({ n, repo, json: 'files' })`, applies the D2 line, calls `prAutoMerge`, and returns `{ enabled, reason }`;
  - main prints the D1/D3 lines and sets the exit code;
  - the catch block writes the marker when `pendingId` is set.
- `lib/live-project-submit.mjs`: accept `error.code === 4` with an `INTAKE PR` line as submitted.
- `lib/stranded-intakes.mjs`: `scanStranded({ root, prs })` returns `{ main, items, notes }`, plus `pendingMarkers(root)` and `intakeShape(path)`. `intake-stranded.mjs` handles the CLI and `gh`.
- `docs-audit.mjs`: calls `scanStranded({ root: ROOT })` (no PRs) in full unscoped mode and renders D7.
- Edge cases: no origin (detector reports main missing, nothing stranded); a branch ref equal to main; a deleted marker directory; a marker with unreadable JSON (skipped with a NOTE); a PR whose `files` field is absent (treated as no intake files).

## Test Plan

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-7330 | Spec-AC-01 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7330` runs the TEST-7330 cases of `tests/skills/lib/intake-doc-pr.test.mjs`. Stubbed gh and a local bare origin. Exactly one `pr merge` call carries `--auto`, `--squash` and a `--match-head-commit` equal to the pushed branch head. stdout has the PR URL and `INTAKE AUTO-MERGE enabled`. Exit 0. RED pre-change: no merge call. | target `.aai/scripts/lib/platform-adapter.mjs`; `sed:s/'--auto', //` drops the auto flag and the case must fail | green |
| TEST-7331 | Spec-AC-02 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7331` (intake-doc-pr.test.mjs): the stub's `pr view --json files` lists an extra `src/app.js`. No `pr merge` call, the output names `src/app.js`, the marker is present, exit 4. RED pre-change: exit 0 and no marker. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(outside\.length\) return/if (false) return/` removes the host-side scope check and the case must fail | green |
| TEST-7332 | Spec-AC-03 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7332` (intake-doc-pr.test.mjs): the stub's `pr merge` fails with Auto merge is not allowed for this repository. stdout has the PR URL, the output has `INTAKE AUTO-MERGE unavailable` with the host text, the marker reason holds it, exit 4. The TEST-006 Azure arm now expects exit 4 with the azure reason. RED pre-change: exit 0 and no marker. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/process\.exitCode = 4;/process.exitCode = 0;/` hides the degradation and the case must fail | green |
| TEST-7333 | Spec-AC-04 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7333` (intake-doc-pr.test.mjs): AUTH_FAIL and a gh that cannot start. Exit 3, `INTAKE SUBMIT REFUSE`, `INTAKE PENDING`, and a marker JSON under `.git/aai/intake-pending/` with v 1, id `example`, the draft path and a non-empty reason. RED pre-change: no marker. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(pendingId\) markPending/if (false) markPending/` drops the refusal marker and the case must fail | green |
| TEST-7334 | Spec-AC-05 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7334` (intake-doc-pr.test.mjs): `--local`. Exit 0, `INTAKE LOCAL`, marker reason `local only (--local)`, no host log, and no fetch, push or ls-remote in the git log. RED pre-change: usage refusal. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/if \(local\) \{/if (false) {/` sends a local intake to the network path and the case must fail | green |
| TEST-7335 | Spec-AC-06 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7335` (intake-doc-pr.test.mjs): a failed-auth run leaves the marker; the next successful run removes it and exits 0. RED pre-change: no marker is ever written, so the first assertion fails. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/clearPending\(cwd, identity\.id\);/void 0;/` keeps a stale marker and the case must fail | green |
| TEST-7336 | Spec-AC-07 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7336` runs the TEST-7336 cases of `tests/skills/lib/intake-stranded.test.mjs`. A bare origin has branches adding a stranded CHANGE draft, a numbered ISSUE intake, a spec draft, and an intake whose slug is on main under another number. There are two markers, one with an id on main. `--json` lists exactly the stranded CHANGE, the ISSUE and the off-main marker. `for-each-ref`, `status --porcelain`, the index file hash and the marker directory listing are identical before and after. RED pre-change: the script does not exist. | target `.aai/scripts/lib/stranded-intakes.mjs`; `sed:s/!onMain\.has\(entry\.id\)/true/` reports intakes already on main and the case must fail | green |
| TEST-7338 | Spec-AC-08 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7338` (intake-stranded.test.mjs): a `--prs --input` fixture with OPEN, CLOSED and MERGED PRs, each adding an intake not on main, plus an OPEN PR whose intake is on main. Exactly the OPEN and CLOSED rows are reported, with `#<n> open` and `#<n> closed`. RED pre-change: the script does not exist. | target `.aai/scripts/lib/stranded-intakes.mjs`; `sed:s/if \(pr\.state !== 'OPEN' && pr\.state !== 'CLOSED'\) continue;/if (false) continue;/` reports the merged PR and the case must fail | green |
| TEST-7339 | Spec-AC-08 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7339` (intake-stranded.test.mjs): `--prs` with PATH holding a gh that cannot start. Exit 0, `NOTE pull requests not scanned`, and the branch rows are still present. RED pre-change: the script does not exist. | target `.aai/scripts/lib/stranded-intakes.mjs`; `sed:s/notes\.push\('pull requests not scanned: ' \+ reason\);/void 0;/` hides the degradation and the case must fail | green |
| TEST-7340 | Spec-AC-09 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7340` (intake-stranded.test.mjs): the TEST-7336 fixture with a docs-audit config. A full docs-audit prints the summary line and the section with the stranded ids. The verdict line and the `--check --strict` exit code equal those of the same clone with the branches deleted. `--quick` and `--path` print no section, and the clean clone prints none. RED pre-change: no section. | target `.aai/scripts/docs-audit.mjs`; `sed:s/lines\.push\('### Stranded intakes \(not on main\): ' \+ stranded\.items\.length\);/void 0;/` drops the section and the case must fail | green |
| TEST-7341 | Spec-AC-10 | unit | tests/skills/test-aai-intake-doc-pr.sh | `test_7341` (intake-doc-pr.test.mjs) pins the canon. SKILL_INTAKE names `gh pr merge --auto`, `--local`, exit 4 and the never-commit-the-draft rule. INTAKE_COMMON has no explicit `--submit` wording. AGENTS names the intake-only auto-merge exception. The product doc names auto-merge and `intake-stranded.mjs`. CHANGELOG has the heading, PROFILES lists both new scripts, and suite-map lists the new test. The amended TEST-001 pins the `--local` wording. RED pre-change: the strings are absent. | target `.aai/SKILL_INTAKE.prompt.md`; `sed:s/gh pr merge --auto/gh pr merge/` drops the default and the case must fail | green |

TEST-7337 is intentionally unused: the read-only proof is folded into TEST-7336. Residual risks:
- Real GitHub auto-merge behaviour (for example a PR with no required checks merging at once, or `--match-head-commit` with `--auto`) is not exercised. Tests never touch real GitHub. The first real submission after merge is the live proof; this ride's own intake PR #701 was submitted with the pre-change helper.
- On this repository `allow_auto_merge` is currently false. Until the owner enables it, submissions here exit 4 and leave the PR for a human merge (D3). This is the designed degradation, not a defect.
- The detector sees only refs as of the last fetch.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-intake-doc-pr --skill aai-prompt-diet --skill aai-layer-profiles --skill aai-docs-audit` (selected + CORE between rounds) exits 0.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and no command of the ride reached real GitHub except the sanctioned intake submission (#701) and the ride's own PR.

## Evidence contract

Per artifact: ref_id `intake-lands-on-main`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/intake-lands-on-main/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.
