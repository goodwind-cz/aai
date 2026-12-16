---
id: spec-open-work-age
type: spec
number: 381
status: done
mutation_gate: v1
frozen_sha256: cad2fe185f2e8f5eb1e8a5a25498595099242b49562ba066eaa1633d9a4fe1fc
ceremony_level: 2
links:
  requirement: open-work-age
  intake: docs/issues/CHANGE-0291-open-work-age.md
  rfc: null
  pr:
    - 718
  commits:
    - d5f561f4
---

# Show how long open work has been open

SPEC-FROZEN: true

## Links

- Intake: `docs/issues/CHANGE-0291-open-work-age.md` (ref `open-work-age`). Its `## Confirmed Scope` is owner-confirmed (owner, 2026-12-14) and was amended by the owner the same day (decision menu answer, option 1, recorded in `docs/ai/decisions.jsonl` as `hitl_decision` for `open-work-age`). It is copied below unchanged.
- Code read: `.aai/scripts/generate-docs-index.mjs` (committed index and the git-ignored `docs/INDEX.audit.md` companion), `.aai/scripts/generate-overview.mjs` (`buildModel`, `decorate`, `itemCard`), `.aai/scripts/lib/index-placement.mjs`, `.aai/scripts/intake-doc-submit.mjs` (isolated worktree commit, `--local`), `.aai/scripts/lib/intake-doc.mjs` (`COMPANIONS`, `guardIntake`, `stagedScope`), `.aai/scripts/append-event.mjs`, `.aai/scripts/metrics-flush.mjs` (`buildEntry`), `.aai/scripts/lib/pr-sweep.mjs` (`isIndexMdRegenOnlySafe`), `.aai/templates/git-hooks/pre-commit-index.sh`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites, git CLI).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about document age, intake creation events or lead time.

## Confirmed Scope

Copied unchanged from the intake.

Confirmed by: owner, 2026-12-14

### Will do
1. In the overview (`generate-overview.mjs`, committed `docs/ai/overview.html` and `docs/ai/overview-data.json`) and in the git-ignored audit companion `docs/INDEX.audit.md` (written by `generate-docs-index.mjs`), each open draft or document shows `created` (date) and `open for` (whole days); each realized item shows `created`, `realized` and the days between. Dates derive from git history only (first add commit; realization = the commit or merge that set status `done` or merged the realizing PR, whichever comes first), deterministic, degrading to `unknown` for untracked files or shallow clones (never today's date, never a failure). The same commit gives identical output (AC-005): `open for` counts whole days from `created` to the HEAD commit's committer date (UTC). The committed `docs/INDEX.md` stays unchanged (owner decision, 2026-12-14).
2. Every new intake (the local `/aai-intake` path and `intake-doc-submit.mjs`) appends exactly one `doc_lifecycle` `none→draft` event to `docs/ai/EVENTS.jsonl` for the new ref.
3. On metrics flush, a closed item's METRICS record carries `lead_time` with `waiting` (created → planning started), `work` (planning started → PR opened) and `merge_wait` (PR opened → merged), each from recorded timestamps or `unknown`.

### Won't do
- Hand-written dates in frontmatter.
- Changes to numbering or the intake submission flow.
- CHANGE-0292 flow metrics.
- Age on the aai-live dashboard.
- Age columns in the committed `docs/INDEX.md`, relaxing SPEC-0010 Spec-AC-01 or the pr-sweep index exemption.

### Behaviour changes
- New age fields in the overview and a new age section in the git-ignored `docs/INDEX.audit.md`.
- Intake writes one more event (`doc_lifecycle` `none→draft`).
- METRICS records gain `lead_time`.


## Determinism decision (AC-005)

- Dates come from git history only. `docs/INDEX.md` is rebuilt by the pre-commit hook before the commit exists and is held byte-equal to a post-commit rebuild (SPEC-0010 Spec-AC-01, `test_spec0010_committed_index_idempotent`), and the pr-sweep stale-head exemption (`isIndexMdRegenOnlySafe`) ignores only its `Generated:` and `Today (UTC):` lines. A git-derived date of a document added or closed in the same commit differs between those two moments, so the committed `docs/INDEX.md` cannot carry these columns without relaxing both guards. The owner chose (2026-12-14, option 1): the age columns go to the overview and to the git-ignored `docs/INDEX.audit.md`; the committed `docs/INDEX.md` stays unchanged; no existing guard changes.
- Reference date: `open for` counts whole days from `created` to the committer date (UTC) of the HEAD commit, never the wall clock. Two runs on the same commit therefore give identical age values. The overview's existing `generatedAt` stamp is the only wall-clock value in its output and is excluded from the AC-005 comparison.

## Surface list (every path this scope may change, mapped to the owner points)

Anything outside this list is an unannounced extra under the confirmed-scope rule.

| Path | Point | Why |
|------|-------|-----|
| `.aai/scripts/lib/doc-age.mjs` (new) | 1 | The git-history reader: first add commit, realization commit, HEAD date, degrade to unknown. |
| `.aai/scripts/generate-overview.mjs` | 1 | Each item gains `age`; the item card shows created, open for or realized. |
| `.aai/scripts/generate-docs-index.mjs` | 1 | The git-ignored `docs/INDEX.audit.md` gains a `Work age` section. The committed `docs/INDEX.md` output is unchanged. |
| `.aai/scripts/intake-doc-submit.mjs` | 2 | Appends the creation event in the isolated intake commit, and in the author checkout with `--local`. |
| `.aai/scripts/lib/intake-doc.mjs` | 2 | `docs/ai/EVENTS.jsonl` joins the allowed companions; the guard accepts its diff only as exactly one appended creation event for the intake's id. |
| `.aai/scripts/metrics-flush.mjs` | 3 | Each new ledger entry carries `lead_time`. |
| `.aai/system/PROFILES.yaml` | 1 | Governance pin: classify the new `.aai` file. |
| `tests/skills/test-aai-overview.sh`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/test-aai-metrics.sh`, `tests/skills/suite-map.yaml` | 1, 2, 3 | The tests of this scope, existing assertions whose expected output gains the new fields, and the new module's suite-map globs. |
| `docs/product/open-work-age.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md` | 1, 2, 3 | Product doc, user docs, one `## [unreleased] — <title>` heading. |
| Ride records (`docs/specs/` this spec, `docs/issues/` the intake, `docs/ai/` ledgers, reports, generated index and overview pages) | — | The factory's own ride bookkeeping, written by its scripts. |

Not changed: `docs/INDEX.md`'s generated content, `.aai/scripts/lib/pr-sweep.mjs`, `.aai/templates/git-hooks/*`, `.aai/scripts/allocate-doc-number.mjs`, the intake numbering, every `.aai/*.prompt.md`, the aai-live dashboard.

## Implementation strategy

- Strategy: tdd
- Rationale: the change reads git history for every document on every overview and index run, and its failure modes are silent (a wrong date, a wall-clock dependency, a crash on a shallow clone). Each case is written first and observed failing on the unchanged tree. Every Test Plan row gets a mutation record from `mutation-run.mjs`. Fixtures are scratch git repositories with pinned commit dates (`GIT_COMMITTER_DATE`); no test touches the real tree or a Git host.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: a PR-bound, multi-surface change. The ride already runs in its own worktree.
- User decision: worktree (made by the dispatching orchestrator before the ride; autopilot default)
- Base ref: origin/main
- Worktree branch/path: `change/open-work-age` at `/Users/ales/Projects/aai-worktrees/open-work-age`
- Inline review scope: `.aai/scripts/lib/doc-age.mjs`, `.aai/scripts/generate-overview.mjs`, `.aai/scripts/generate-docs-index.mjs`, `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/lib/intake-doc.mjs`, `.aai/scripts/metrics-flush.mjs`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-overview.sh`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/test-aai-metrics.sh`, `tests/skills/suite-map.yaml`, `docs/product/open-work-age.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`
- Code review required: true

## Scope

D1 (the reader). A new module `.aai/scripts/lib/doc-age.mjs` exports `readDocHistory(root, dirs)` and `docAge(history, rel, { status, prs })`, plus `prNumbers(text)` (the `links.pr` entries of a document's frontmatter, numbers or PR URLs) and `daysBetween(from, to)`. `readDocHistory` runs three read-only git commands, once per generator run, not once per document:
- `git log --reverse -M --diff-filter=AR --name-status --format=C%x09%cI -- <dirs>`: the first commit that added each path; a rename carries the old path's date to the new path, so a draft renamed by the allocator keeps its creation date. A path added, deleted and added again keeps its first date.
- `git log --reverse -G^status:[[:space:]]*done --format=C%x09%cI --name-only -- <dirs>`: the first commit whose diff of that file adds or removes a `status: done` line (in practice the commit that set it), renames carried as above.
- `git log --format=%cI%x09%s HEAD`: the first commit on HEAD's history whose subject ends with `(#<n>)` (squash merge) or starts with `Merge pull request #<n>` (merge commit); `Revert` subjects are skipped.
It also reads the HEAD commit's committer date. Every date is the committer date converted to a UTC calendar date `YYYY-MM-DD`. History is read from HEAD only, so a file that is untracked or only staged has no creation date.
`docAge` returns `{ created, realized, open_for_days, days_to_realize }`: `created` from the first add; for a document whose status is `done`, `realized` is the earlier of its `status: done` commit and the merge commit of any PR its frontmatter lists, and `days_to_realize` the whole days between `created` and `realized`; for any other status `realized` is null and `open_for_days` is the whole days from `created` to the HEAD commit date. A missing boundary is null (rendered `unknown`), never today's date. The following exact lines are a contract (indentation free):
- `const realized = earliest(doneAt, mergedAt);`
- `open_for_days: created && history.headDate ? daysBetween(created, history.headDate) : null,`

Amendment (2026-12-14, code review rounds 1 and 2; measurement class, ACs unchanged). The reader narrows what counts, so that no line outside the frontmatter and no other repository's pull request can set a date:
- The done query is `git log --reverse -M -G^status:[[:space:]]*["']?done --format=C%x09%cI%x09%H --name-only -- <dirs>` (a quoted `"done"` too, PR review), and each candidate commit's version of the file is read through one `git cat-file --batch`; only a frontmatter `status: done` counts (a fenced example in the body does not).
- Every doc-age git call runs with `-c core.quotePath=false`, so a non-ASCII path matches its document.
- `prNumbers` returns a bare number as this repository's pull request and a PR URL as `<host>/<owner>/<repo>#<n>`; a URL counts only when its host and repository equal the `origin` remote's (https, ssh with or without a port, scp-like).

D2 (degrade). `readDocHistory` returns `{ available: false, note }` and every age is null when the root is not a git work tree, when `git rev-parse --is-shallow-repository` prints `true`, when HEAD does not resolve, or when a git command fails. Each generator prints that note on stderr as one `NOTE` line (the Degrade-with-NOTE convention) and exits as before. Nothing throws. The following exact line is a contract (indentation free):
- `if (git(root, ['rev-parse', '--is-shallow-repository']) === 'true') return unavailable('shallow clone: git history is incomplete, document ages are unknown');`

D3 (overview). `generate-overview.mjs` reads the history once per run over its scanned directories and adds `age: { created, realized, open_for_days, days_to_realize }` to every item it decorates (drafts, local drafts, in progress, delivered, releases), and `age_basis: { available, reference: 'HEAD commit date (UTC)', head_date, note }` to the model. The item card's meta line gains, for an open item, `created <date or unknown> · open for <n> days` and, for a delivered item, `created <date or unknown> · realized <date or unknown> (<n> days)`. Delivered and release items whose status is not `done` count as open.

D4 (audit companion). `generate-docs-index.mjs` appends a `## Work age` section to the git-ignored `docs/INDEX.audit.md` only: a line naming the reference (`Reference: HEAD commit date <date> (UTC)`, or the degrade note), an `### Open` table (`| ID | Type | Status | Created | Open for (days) | Path |`) over the draft and active placement members, and a `### Realized` table (`| ID | Type | Created | Realized | Days | Path |`) over the done members, with `unknown` for a null value. The committed `docs/INDEX.md` gains nothing. The following exact line is a contract (indentation free):
- `renderAgeSection(auditLines, ageRows);`

D5 (creation event, point 2). `intake-doc-submit.mjs` appends one `doc_lifecycle` event `{ from: 'none', to: 'draft' }` with ref = the document's frontmatter id, through `append-event.mjs`:
- default submission: in the isolated worktree of main, after numbering and before the generators run, so the event is part of the intake commit and lands on main with it; `docs/ai/EVENTS.jsonl` is staged with the companions;
- `--local` and `intake.merge: local`: in the author checkout's `docs/ai/EVENTS.jsonl` (uncommitted, like the draft itself).
The append is skipped when that EVENTS file already holds a `none` to `draft` event for the ref, so a retried run never writes a second one. A submission that stops before a PR exists (exit 3) writes no event; the later successful submission writes it. `docs/ai/EVENTS.jsonl` joins `COMPANIONS`; `guardIntake` accepts a change to it only when the head file is the base file plus exactly one line that parses as `doc_lifecycle`, `from: none`, `to: draft`, ref = the intake's id, and refuses anything else with `out-of-scope EVENTS change`. The following exact line is a contract (indentation free):
- `appendCreationEvent(wt, identity.id);`

D6 (lead time, point 3). Each new ledger entry built by `metrics-flush.mjs` carries `lead_time: { created_utc, planning_started_utc, pr_opened_utc, merged_utc, waiting, work, merge_wait }`. Boundaries come from recorded timestamps only: `created_utc` is the earliest `doc_lifecycle` `none` to `draft` event for the ref in `docs/ai/EVENTS.jsonl` (read-only, as the flush already reads it for verdict corroboration); `planning_started_utc` is the earliest `started_utc` of a flushed run whose role is `Planning`; `pr_opened_utc` and `merged_utc` are null because no ledger records them before the flush (the flush runs before the PR, orchestration rule 14; recording them is CHANGE-0292's flow metrics, out of scope). Each phase is the whole seconds between its two boundaries, or the string `unknown` when either boundary is null or the end precedes the start. The following exact line is a contract (indentation free):
- `waiting: span(createdUtc, planningUtc),`

Non-goals: age columns in the committed `docs/INDEX.md`; hand-written dates; age on the aai-live dashboard; a PR-open or merge recorder; changes to numbering or to the intake PR, merge and recovery flow beyond the one event.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01 (Will do 1). Verification: TEST-7800.
- Intake AC-002 maps to Spec-AC-02 (Will do 1). Verification: TEST-7801.
- Intake AC-003 maps to Spec-AC-03 (Will do 1; the generation date is the HEAD commit date per the determinism decision). Verification: TEST-7802.
- Intake AC-004 maps to Spec-AC-04 (Will do 1). Verification: TEST-7803.
- Intake AC-005 maps to Spec-AC-05 (Will do 1). Verification: TEST-7804.
- Intake AC-006 maps to Spec-AC-06 (Will do 2). Verification: TEST-7805.
- Intake AC-007 maps to Spec-AC-07 (Will do 3). Verification: TEST-7806.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a tracked draft's first add commit has committer date D the system SHALL show `created` D for it in `docs/ai/overview-data.json`, in its overview card and in the `docs/INDEX.audit.md` Work age Open table, including when the draft was later renamed. | done | docs/ai/tdd/open-work-age/green/test_7800.log, docs/ai/tdd/open-work-age/red/test_7800.log | — | D1, D3, D4 |
| Spec-AC-02 | WHEN a document with status done has a `status: done` commit and a merge commit of a PR listed in its `links.pr` the system SHALL show `realized` as the earlier of the two dates and the whole days between `created` and `realized`, in the overview and in the Realized table. | done | docs/ai/tdd/open-work-age/green/test_7801.log, docs/ai/tdd/open-work-age/red/test_7801.log | — | D1, D3, D4 |
| Spec-AC-03 | WHEN an open item was created on D1 and the HEAD commit's committer date is D2 the system SHALL show `open for` equal to the whole days from D1 to D2, independent of the wall clock. | done | docs/ai/tdd/open-work-age/green/test_7802.log, docs/ai/tdd/open-work-age/red/test_7802.log | — | D1 |
| Spec-AC-04 | WHEN a document is untracked or only staged, the checkout is a shallow clone, or the root is not a git work tree the system SHALL show `created` as unknown (null in JSON), never today's date, print one NOTE naming the reason when history is unavailable, and exit 0. | done | docs/ai/tdd/open-work-age/green/test_7803.log, docs/ai/tdd/open-work-age/red/test_7803.log | — | D2 |
| Spec-AC-05 | WHEN both generators run twice on the same commit the system SHALL produce identical `docs/ai/overview-data.json` (except `generatedAt`), `docs/ai/overview.html` (except its Generated line) and `docs/INDEX.audit.md`, and the committed `docs/INDEX.md` SHALL carry no age column. | done | docs/ai/tdd/open-work-age/green/test_7804.log, docs/ai/tdd/open-work-age/red/test_7804.log | — | D3, D4 |
| Spec-AC-06 | WHEN `intake-doc-submit.mjs` submits an intake, or runs with `--local`, the system SHALL append exactly one `doc_lifecycle` none to draft event for the intake's id (in the intake commit, or in the author checkout), SHALL NOT append a second one on a re-run, and `guardIntake` SHALL refuse an EVENTS change that is not exactly that one line. | done | docs/ai/tdd/open-work-age/green/test_7805.log, docs/ai/tdd/open-work-age/red/test_7805.log | — | D5 |
| Spec-AC-07 | WHEN `metrics-flush.mjs` flushes a ref the system SHALL write `lead_time` with `waiting` equal to the seconds from the ref's none to draft event to its earliest Planning run start, and `work` and `merge_wait` as `unknown` while their boundaries are not recorded; a ref with no creation event SHALL get `waiting` `unknown`. | done | docs/ai/tdd/open-work-age/green/test_7806.log, docs/ai/tdd/open-work-age/red/test_7806.log | — | D6 |

## Implementation plan

- `lib/doc-age.mjs`: as D1 and D2. `git` is `execFileSync('git', ['-C', root, ...args])` with `maxBuffer` 64 MiB, trimmed stdout; any throw inside `readDocHistory` becomes `unavailable('git history unreadable: <message>')`.
- `generate-overview.mjs`: `const history = readDocHistory(ROOT, [...SCAN_DIRS, SPEC_DIR])` in `buildModel`; `decorate` reads the document's frontmatter `links.pr` with `prNumbers` (it already holds the document body through `safeDocumentText`) and calls `docAge`.
- `generate-docs-index.mjs`: `readDocHistory(ROOT, SCAN_DIRS)` after placement, rows built from `draftMembers`, `activeMembers` and `doneMembers`, rendered into `auditLines` only.
- `intake-doc-submit.mjs`: `appendCreationEvent(dir, id)` reads `docs/ai/EVENTS.jsonl` (absent counts as empty), returns when a matching event exists, else runs `append-event.mjs --event doc_lifecycle --ref <id> --from none --to draft`. The isolated commit stages `docs/ai/EVENTS.jsonl` when it is tracked or is new and not ignored.
- `metrics-flush.mjs`: `leadTime(entry, eventsPath)` beside `reliabilityOf`; EVENTS absent or unreadable gives `created_utc` null.
- Edge cases: a document whose PR number has no merge commit (merge date null, realized from the status commit); `links.pr` given as URLs; a renamed document; an empty repository (HEAD unresolvable); a document added in the same commit as HEAD (created = HEAD date, open for 0).

## Test Plan

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-7800 | Spec-AC-01 | integration | tests/skills/test-aai-overview.sh | `test_7800_created_from_first_add`: a scratch repo commits `docs/issues/CHANGE-DRAFT-age-one.md` (draft) with committer date 2026-01-05, renames it to `CHANGE-0001-age-one.md` on 2026-01-07 and edits it on 2026-01-09. Overview data, the item card and the INDEX.audit.md Open row show `created` 2026-01-05. RED pre-change: no `age` field, no Work age section. | target `.aai/scripts/lib/doc-age.mjs`; `sed:s/'--diff-filter=AR'/'--diff-filter=M'/` reads only modifications and the case must fail | green |
| TEST-7801 | Spec-AC-02 | integration | tests/skills/test-aai-overview.sh | `test_7801_realized_earliest`: doc A (created 2026-01-05, `links.pr: [12]`) sets `status: done` on 2026-01-20 and a later commit `feat: a (#12)` lands on 2026-01-25: realized 2026-01-20, 15 days. Doc B (created 2026-01-05, `links.pr` as a PR URL ending `/pull/13`) has `fix: b (#13)` on 2026-01-08 before its `status: done` commit on 2026-01-10: realized 2026-01-08, 3 days. Both in overview data and the Realized table. RED pre-change: no age. | target `.aai/scripts/lib/doc-age.mjs`; `sed:s/const realized = earliest\(doneAt, mergedAt\);/const realized = doneAt;/` ignores the merge and doc B must fail | green |
| TEST-7802 | Spec-AC-03 | integration | tests/skills/test-aai-overview.sh | `test_7802_open_for_head_date`: HEAD commit on 2026-02-01, a draft created 2026-01-05: `open_for_days` 27 in overview data and the Open row, while the wall clock is later than 2026-12-01 (the run date), so a wall-clock reference would give another number. RED pre-change: no age. | target `.aai/scripts/lib/doc-age.mjs`; `sed:s/daysBetween\(created, history\.headDate\)/daysBetween(created, new Date().toISOString().slice(0, 10))/` uses the wall clock and the case must fail | green |
| TEST-7803 | Spec-AC-04 | integration | tests/skills/test-aai-overview.sh | `test_7803_unknown_degrades`: three arms, each exit 0. A staged-only draft in a repo with history: its local-draft item has `created` null and its card reads `created unknown`. A `git clone --depth 1` of the fixture: every `created` null, stderr has one `NOTE` naming the shallow clone. A plain copy outside git: every `created` null and a NOTE. No arm shows the run date. RED pre-change: no age field. | target `.aai/scripts/lib/doc-age.mjs`; `sed:s/=== 'true'\) return unavailable/=== 'never') return unavailable/` reads the shallow history and the shallow arm must fail | green |
| TEST-7804 | Spec-AC-05 | integration | tests/skills/test-aai-overview.sh | `test_7804_same_commit_identical`: both generators run twice on the TEST-7801 fixture; overview data without `generatedAt`, the HTML without its Generated line and INDEX.audit.md are byte-identical across runs; INDEX.audit.md has the Work age section; the committed-index output `docs/INDEX.md` contains no `Work age`, `Open for` or `Realized` text. RED pre-change: no Work age section. | target `.aai/scripts/generate-docs-index.mjs`; `sed:s/renderAgeSection\(auditLines, ageRows\);/renderAgeSection(lines, ageRows);/` writes the section into the committed index and the case must fail | green |
| TEST-7805 | Spec-AC-06 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_7805` runs the `TEST-7805` cases of tests/skills/lib/intake-doc-pr.test.mjs: a default submission's intake commit holds `docs/ai/EVENTS.jsonl` with exactly one line, `doc_lifecycle` ref `example` from none to draft, and the author checkout's EVENTS is untouched; `--local` run twice appends exactly one such line to the author checkout; `intake-doc-guard.mjs` refuses an intake head whose EVENTS diff adds two lines, or one line of another event, with `out-of-scope EVENTS change`, and accepts the single creation line. RED pre-change: no EVENTS change, and EVENTS is out of scope for the guard. | target `.aai/scripts/intake-doc-submit.mjs`; `sed:s/appendCreationEvent\(wt, identity\.id\);/void 0;/` drops the event from the intake commit and the case must fail | green |
| TEST-7806 | Spec-AC-07 | integration | tests/skills/test-aai-metrics.sh | `test_7806_lead_time`: a fixture STATE with a Planning run started 2026-03-02T10:00:00Z and an EVENTS creation event for the ref at 2026-03-01T10:00:00Z flushes to a ledger line with `lead_time.waiting` 86400, `work` and `merge_wait` `unknown`, `created_utc` and `planning_started_utc` set and `pr_opened_utc`/`merged_utc` null; the same fixture without the event gives `waiting` `unknown`. RED pre-change: no `lead_time`. | target `.aai/scripts/metrics-flush.mjs`; `sed:s/waiting: span\(createdUtc, planningUtc\),/waiting: 'unknown',/` and the case must fail | green |

Residual risks:
- An intake PR now appends a line to `docs/ai/EVENTS.jsonl`. When another pull request appends to EVENTS between the intake's base and its merge, the host's squash merge reports a conflict at the end of the file and the intake waits for a human (the existing exit-4 path names it; the stranded-intake detector lists it). The window is the intake PR's check time.
- Rename detection uses git's default similarity; a draft rewritten heavily in the same commit as its rename is seen as a new file and gets the later date.
- `status: done` detection reads a line added or removed; a document that was done, reopened and done again keeps its first done date.
- A PR URL counts only for the `origin` remote: in a fork clone, links to the upstream repository's pull requests do not count and `realized` falls back to the done commit. A repository without an `origin` remote counts bare numbers only.
- Downstream projects that git-ignore `docs/ai/EVENTS.jsonl` cannot commit the creation event; there the intake records none and `lead_time.waiting` stays `unknown`.
- Real GitHub merges are not exercised; merge commits are recognised by their subject shape only (`(#<n>)` and `Merge pull request #<n>`), the two shapes this repository uses.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-overview.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-metrics.sh` exits 0.
- Selected suites plus CORE between rounds (`test-framework.sh` with `--skill` for overview, intake-doc-pr, metrics, docs-audit, doc-numbering, layer-profiles, hygiene-pack, suite-select).
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- On this repository: `node .aai/scripts/generate-overview.mjs` shows a created date for the current drafts.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, the committed `docs/INDEX.md` content unchanged by the generator change, and the delivery matches the surface list.

## Evidence contract

Per artifact: ref_id `open-work-age`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/open-work-age/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.
