---
id: spec-live-intake-panel
type: spec
number: 380
status: done
mutation_gate: v1
frozen_sha256: 397c3524102b5f8a54ddc0a4220cfb1ed14df15f76c4f576e6b5cc4253a4ef52
ceremony_level: 2
links:
  requirement: live-intake-panel
  intake: docs/issues/CHANGE-0305-live-intake-panel.md
  rfc: null
  pr:
    - 709
  commits:
    - b5c6e91786de7b68515427a02754673fadeeb8d8
---

# The dashboard shows intakes that wait on you

SPEC-FROZEN: true

## Links

- Intake: `docs/issues/CHANGE-0305-live-intake-panel.md` (ref `live-intake-panel`), landed on main through intake PR #706. Its `## Confirmed Scope` is owner-confirmed (owner, 2026-12-13) and is copied below unchanged.
- Code read: `.aai/scripts/aai-live-serve.mjs` (`buildData`, `readLive`, `page`, `handleAnswer`, `main`), `.aai/scripts/lib/stranded-intakes.mjs` (`scanStranded`, `intakeShape`), `.aai/scripts/intake-stranded.mjs` (the `gh pr list` queries), `.aai/scripts/lib/intake-doc.mjs` (`intakeTypes`), `.aai/templates/CHANGE_TEMPLATE.md` (the `## Confirmed Scope` block).
- Product docs read: `docs/product/intake-documentation-pr.md`, `docs/product/intake-confirmed-scope.md`, `docs/product/live-agent-dashboard-served-locally.md`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about the dashboard showing intakes; `fu-aai-live-output-normalize` concerns `aai-live.mjs`, which this scope does not touch.

## Confirmed Scope

Copied unchanged from the intake.

Confirmed by: owner, 2026-12-13

### Will do
1. In the dashboard's "waits on you" area, add three kinds of items, each with a link to the PR or doc:
   a. stranded intakes, reusing `lib/stranded-intakes.mjs`, not reimplementing it;
   b. intake PRs that are still waiting to merge (open `codex/intake/*` PRs);
   c. intakes that are waiting for scope confirmation, using what SPEC-0378 makes observable (a local intake document whose Confirmed Scope block reads `Confirmed by: pending`).
2. Reading intake PRs uses `gh`. Without `gh`, or with auth or network failure, those items are not shown and the dashboard says so in a visible note. It never fails silently and never blocks the page.
3. The disclosed behaviour changes below.
4. Product doc for aai-live, user docs, and a CHANGELOG `## [unreleased] — <title>` heading.

### Won't do
- Any control from the dashboard: no merge, confirm, submit or acknowledge buttons for these items.
- Any change to other dashboard sections.
- Any change to the intake scripts' behaviour.

### Behaviour changes
- The dashboard calls `gh pr list` (cached/throttled, following the existing aai-live refresh pattern; no extra network per page refresh beyond what the existing pattern does).
- One new test suite, plus a one-minute bump of the skills-selected-sharded timeout-minutes in `.github/workflows/skill-suite.yml` if TEST-4039 requires it.
- The governance pins it moves.

## Surface list (every path this scope may change, mapped to the owner points)

Anything outside this list is an unannounced extra under the confirmed-scope rule.

| Path | Point | Why |
|------|-------|-----|
| `.aai/scripts/lib/live-intake-queue.mjs` (new) | 1, 2 | The reader: stranded (via `scanStranded`), waiting intake PRs, scope-pending drafts, the throttled background `gh pr list` and the listed-document lookup. |
| `.aai/scripts/aai-live-serve.mjs` | 1, 2 | `/data.json` gains `intakes`; the "Waits on you" section gains one element and its render; one read-only `GET /intake-doc/<key>` route for document links. |
| `tests/skills/test-aai-live-intake-queue.sh` (new) and `tests/skills/lib/live-intake-queue.test.mjs` (new) | 3 | The one new test suite (a bash entry point running its node cases, as `test-aai-intake-doc-pr.sh` does). |
| `tests/skills/test-aai-live-serve.sh` | 3 | The two existing server starts that run with the live-status scan on (TEST-005, TEST-014) get a `gh` stub that fails on PATH, so the existing suite never reaches real GitHub through the new read. No assertion changes. |
| `.aai/system/PROFILES.yaml` | 3 | Governance pin: classify the new `.aai` file (core, beside the other aai-live libraries). |
| `tests/skills/suite-map.yaml`, `tests/skills/suite-weights.tsv`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/test-aai-suite-select.sh` | 3 | Governance pins of a new suite: its suite-map row (and the new lib in the aai-live-serve row), its fallback weight, the row-count pin (155 -> 156) and the unsampled-fallback list of TEST-4037. |
| `.github/workflows/skill-suite.yml` | 3 | Only if TEST-4039 requires it: `skills-selected-sharded` `timeout-minutes` 32 -> 33. |
| `docs/product/live-agent-dashboard-served-locally.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md` | 4 | Product doc, user docs, one `## [unreleased] — <title>` heading. |
| Ride records (`docs/specs/` this spec, `docs/issues/` the intake, `docs/ai/` ledgers, reports, roadmap, generated index and overview pages) | — | The factory's own ride bookkeeping, written by its scripts. |

Not changed: `.aai/scripts/intake-stranded.mjs`, `.aai/scripts/lib/stranded-intakes.mjs`, `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/aai-live.{mjs,sh,ps1}`, `.aai/scripts/generate-live-status.mjs`, `.aai/scripts/lib/live-project-*.{mjs,js}`, `.aai/SKILL_LIVE.prompt.md` and every other prompt. The aai-live launcher twins (`aai-live.sh`, `aai-live.ps1`) are thin launchers of `aai-live.mjs` and are not touched, so their parity is unchanged.

## Implementation strategy

- Strategy: tdd
- Rationale: the change adds a network read to a page the owner keeps open all day, and its failure mode is the one the owner named: a silent or blocking dashboard. Each case is written first and observed failing on the unchanged tree (no `intakes` field, no reader module, no route). Every Test Plan row gets a mutation record from `mutation-run.mjs`. Tests stub `gh` with a script on PATH or an explicit path, and use a local bare origin. No test reaches real GitHub.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: a PR-bound, multi-surface change. The ride already runs in its own worktree.
- User decision: worktree (made by the dispatching orchestrator before the ride; autopilot default)
- Base ref: origin/main
- Worktree branch/path: `change/live-intake-panel` at `/Users/ales/Projects/aai-worktrees/live-intake-panel`
- Inline review scope: `.aai/scripts/lib/live-intake-queue.mjs`, `.aai/scripts/aai-live-serve.mjs`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-live-intake-queue.sh`, `tests/skills/lib/live-intake-queue.test.mjs`, `tests/skills/test-aai-live-serve.sh`, `tests/skills/suite-map.yaml`, `tests/skills/suite-weights.tsv`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/test-aai-suite-select.sh`, `.github/workflows/skill-suite.yml`, `docs/product/live-agent-dashboard-served-locally.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`
- Code review required: true

## Scope

D1 (the reader). A new module `.aai/scripts/lib/live-intake-queue.mjs` exports `createIntakeQueue({ root, intervalSeconds, readPrs, gh, ghTimeoutMs })`, returning `{ read(), doc(key) }`, plus the pure helpers it is built from (`confirmationPending(text)`, `scopePending(root)`, `readIntakePrs(root, options)`). `read()` returns the current snapshot and never waits for the network:

```
{ checked_at, pull_requests: { status: 'ok'|'pending'|'unavailable'|'off', reason, checked_at },
  waiting_prs: [{ number, title, url, branch, ids }],
  stranded: [{ id, source, where, path, reason, link }],
  scope_pending: [{ id, path, link }],
  notes: [string] }
```

D2 (stranded intakes, point 1a). `stranded` is `scanStranded({ root, prs })` from `lib/stranded-intakes.mjs`, called as is. `prs` is the last successful pull-request list (D4), or `null` before the first answer and when the read is off or failed, so the branch and pending-marker rows are always shown. An intake whose id is carried by a waiting intake PR (D3) is listed there only, not a second time here. A row links to its PR URL (`pr` rows), to its document on the fetched branch (`branch` rows), or to its document in the served checkout when the marker's path exists there (`pending` rows); a row with no reachable document shows its path without a link. The following exact line is a contract (indentation free):
- `const stranded = scanStranded({ root, prs: prInput }).items.filter(item => !waitingIds.has(item.id));`

D3 (intake PRs waiting to merge, point 1b). From the open pull-request list, every PR whose head branch starts with `codex/intake/` (the submission branch of `intake-doc-submit.mjs`), with number, title, URL, branch and the intake ids of its intake-shaped files (`intakeShape`). Other open PRs and closed ones are not listed. The following exact line is a contract (indentation free):
- `.filter(pr => pr.state === 'OPEN' && String(pr.headRefName || '').startsWith(INTAKE_BRANCH))`

D4 (the `gh` read, point 2 and the first behaviour change). The same two read-only queries `intake-stranded.mjs --prs` makes, run with the served checkout as working directory: `gh pr list --state open --limit 100 --json number,state,title,headRefName,url,files` and `gh pr list --state closed --search is:unmerged --limit 100 --json number,state,headRefName,url,files`, environment `GH_PROMPT_DISABLED=1`, each bounded by a 20 s timeout. They run asynchronously in the background (`execFile`), at most one read in flight, started by a `read()` only when the previous read started at least `intervalSeconds` ago. The server passes its `--live-status-interval` (default 30 s), so the pull-request read follows the live-status scan's own cache window: a page polling every 5 s causes at most one read per window, and no read happens while no page polls. `--no-live-status`, which turns the background scan off, turns this read off too. Outcomes:
- success: `status: 'ok'`; the lists feed D2 and D3;
- `gh` missing (`ENOENT`): `status: 'unavailable'`, reason `gh not found`;
- non-zero exit (authentication, network, host error): `status: 'unavailable'`, reason `gh pr list failed (<last stderr line>)`;
- timeout: `status: 'unavailable'`, reason `gh pr list timed out`;
- output that is not a JSON array: `status: 'unavailable'`, reason `gh pr list returned unreadable JSON`.
While unavailable, the last successful lists are dropped, no pull-request item is shown (D3 empty, no `pr` rows in D2), and `notes` carries `Intake pull requests not shown: <reason>`. Before the first answer the note is `Checking intake pull requests…`; with the read off it is `Intake pull requests not read: the live-status scan is off (--no-live-status)`. The following exact lines are a contract (indentation free):
- `if (Date.now() - prStartedAt < intervalMs) return;`
- `notes.push('Intake pull requests not shown: ' + prs.reason);`

D5 (intakes waiting for scope confirmation, point 1c). SPEC-0378 makes this observable: every intake template ends with `## Confirmed Scope` and the line `Confirmed by: pending` until the user confirms, then `Confirmed by: <who>, <date>`. `scopePending(root)` lists every intake-shaped file (`intakeShape`, the INTAKE_COMMON type table) directly in an intake directory of the served checkout's working tree whose `## Confirmed Scope` section's first `Confirmed by:` line reads exactly `pending`. Lines inside fenced code blocks are ignored; a document without the section (grandfathered) or with a confirmed line is not listed; spec drafts are not intake-shaped and are never listed. Files are read with a 1 MiB cap and `lstat` (regular files only). Each item links to its document. The following exact line is a contract (indentation free):
- `if (by) return by[1] === 'pending';`

D6 (the page, point 1 and the Won't do). The "Waits on you" section of the classic page gains one element, `<div id="intake-queue-body"></div>`, after the existing parked-decision card (the CSS sibling rule between `#intake-body` and `#waiting-body` is untouched). `render(d)` fills it from `d.intakes`: one card per non-empty group ("Intake pull requests waiting to merge", "Stranded intakes (not on main)", "Intakes waiting for scope confirmation", with Czech labels through the page's `t()`), each item a link that opens in a new tab, then the notes as visible text. A pull-request URL is linked only when it starts with `https://` or `http://`. Every value goes through `esc()` in a one-line `innerHTML` sink (TEST-007's rule). The section holds links and text only: no button, form or input, and no `POST` route is added. Other sections, the parked-decision card and the project panel are unchanged.

D7 (document links). `GET /intake-doc/<key>` (key: 16 lowercase hex characters, a hash of the item's ref and path) serves the text of a document listed in the current snapshot, and nothing else: an unknown key is 404. The Host header must be loopback, as for `/answer` (403 otherwise). A `branch` row is read with `git show <ref>:<path>` from the fetched ref; any other row is read from the served checkout's working tree, only when its real path stays inside the checkout and it is a regular file under 1 MiB. The response is `text/plain; charset=utf-8` with `x-content-type-options: nosniff`, `cache-control: no-store` and `content-security-policy: default-src 'none'`. It writes nothing. Any other method is 405.

D8 (governance and docs, points 3 and 4). The new module is classified `core` in `.aai/system/PROFILES.yaml` beside the other aai-live libraries. The new suite gets its `suite-map.yaml` row, the new module joins the `aai-live-serve` row's globs, the suite gets a fallback weight of 512 s in `suite-weights.tsv` (unsampled, as every new suite), the hygiene row-count pin moves 155 -> 156 and TEST-4037's unsampled list gains the suite. If TEST-4039 then fails, `skills-selected-sharded` `timeout-minutes` moves 32 -> 33 with a comment in the file's own style. `docs/product/live-agent-dashboard-served-locally.md` and `docs/USER_GUIDE.md` (the `/aai-live` entry) describe the three item kinds, the links, the `gh` read and its note; `CHANGELOG.md` gets one `## [unreleased] — feat: the dashboard shows intakes that wait on you` heading.

Non-goals: any control for these items; a scan of other worktrees for pending drafts; fetching inside the dashboard (refs are as of the last fetch, as for `intake-stranded.mjs`); changes to the project panel (`live-project-panel.js`) or to `generate-live-status.mjs`.

## Amendments

- 2026-12-13, code review round 1 (additive with disclosure, `--signoff none`; the owner's merge direction signs it; no new path, all within the Surface list):
  - B1 (D6): `live-control.css` hides the whole "Waits on you" section while no question or project decision is parked (`#waiting:has(#intake-body:empty + #waiting-body[data-empty]) { display: none; }`), which made every intake item and the `gh` note invisible in the idle state. The classic page's own inline style in `aai-live-serve.mjs` now carries `section#waiting:has(#intake-body + #waiting-body + #intake-queue-body:not(:empty)){display:block}`, which is more specific, so the section shows whenever intake items or notes are rendered and stays hidden otherwise. `live-control.css` is unchanged. TEST-7725 pins both rules; the reviewer's headless-Chrome repro now computes `waiting.display=block`.
  - B2 (D7): TEST-7725 also asserts 404 for the key of a document that exists in the checkout but is not listed (`CHANGE-DRAFT-scope-done.md`), so "listed documents only" is proven, not just an unknown key.
  - NB1 accepted as a residual: the local stranded-intake scan (one `git diff` per fetched origin branch) runs synchronously on `/data.json` once per interval, the same pattern as the live-status scan; follow-up `fu-live-intake-scan-async`.
  - PR #709 Codex P1 (D5): an intake document the reader refuses (over the 1 MiB cap, not a regular file, outside the checkout, unreadable) was silently left out of `scope_pending`. It is still never read, but `scopePending(root, skipped)` now reports it and the snapshot carries the note `Intake document not scanned for scope confirmation: <path> (<reason>)`. TEST-7722 gains the oversized and symlinked arms (RED `docs/ai/tdd/live-intake-panel/red/test_7722_r2.log`).
  - Validation round 1 B1: the roadmap pair `live-intake-panel` is held off the branch until intake PR #706 is on main (follow-up `fu-live-intake-roadmap-pair`); it names a document id only #706 carries.

## Acceptance Criteria Mapping

- Will do 1a maps to Spec-AC-01. Verification: TEST-7720.
- Will do 1b maps to Spec-AC-02. Verification: TEST-7721.
- Will do 1c maps to Spec-AC-03. Verification: TEST-7722.
- Will do 2 maps to Spec-AC-04 and Spec-AC-05. Verification: TEST-7723 and TEST-7724.
- Will do 1 (links) and Won't do (no control) map to Spec-AC-06. Verification: TEST-7725.
- Will do 3 and 4 map to Spec-AC-07. Verification: TEST-7726.
- Intake AC-001 to AC-006 map to Spec-AC-01 to Spec-AC-06 in order.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the served checkout has a fetched origin branch adding an intake not on main and a pending marker the system SHALL list both under `intakes.stranded` with a link, SHALL NOT list again an intake carried by a waiting intake PR, and SHALL compute the rows with `scanStranded` from `lib/stranded-intakes.mjs`. | done | docs/ai/tdd/live-intake-panel/green/test_7720.log | — | D2 |
| Spec-AC-02 | WHEN the open pull-request list holds a PR on a `codex/intake/` branch and a PR on another branch the system SHALL list exactly the first under `intakes.waiting_prs` with its number, URL and intake id. | done | docs/ai/tdd/live-intake-panel/green/test_7721.log | — | D3 |
| Spec-AC-03 | WHEN the served working tree holds intake drafts with `Confirmed by: pending`, with a confirmed line, without the section, with `pending` only inside a code fence, and a spec draft reading pending the system SHALL list exactly the first under `intakes.scope_pending` with a link. | done | docs/ai/tdd/live-intake-panel/green/test_7722.log, docs/ai/tdd/live-intake-panel/red/test_7722_r2.log | — | D5 |
| Spec-AC-04 | WHEN `gh` is missing, exits non-zero on authentication, or exceeds its timeout the system SHALL show no pull-request item, set `pull_requests.status` to `unavailable` with the reason, carry `Intake pull requests not shown: <reason>` in the notes rendered on the page, and still list the branch, marker and scope-pending items. | done | docs/ai/tdd/live-intake-panel/green/test_7723.log | — | D4, D6 |
| Spec-AC-05 | WHEN the page polls `/data.json` ten times within one interval the system SHALL start the `gh` read at most once (two `gh pr list` calls), SHALL answer every poll while `gh` is still running, and with `--no-live-status` SHALL make no `gh` call and show the read-off note. | done | docs/ai/tdd/live-intake-panel/green/test_7724.log | — | D4 |
| Spec-AC-06 | WHEN the page renders intake items the system SHALL show one link per item (PR URL or `/intake-doc/<key>`) and no button, form or input in the section; `GET /intake-doc/<key>` SHALL serve a listed document as plain text, 404 an unlisted key and refuse a non-loopback Host. | done | docs/ai/tdd/live-intake-panel/green/test_7725.log, docs/ai/tdd/live-intake-panel/red/test_7725_r2.log | — | D6, D7 |
| Spec-AC-07 | The product doc and USER_GUIDE SHALL describe the intake items and the `gh` note, CHANGELOG SHALL carry one `## [unreleased] — feat: the dashboard shows intakes that wait on you` heading, PROFILES SHALL classify the new module and suite-map SHALL carry the new suite row. | done | docs/ai/tdd/live-intake-panel/green/test_7726.log | — | D8 |

## Implementation plan

- `lib/live-intake-queue.mjs`: as D1 to D5 and the document lookup of D7. `readIntakePrs` uses `execFile` (promise) with `timeout`, `killSignal: 'SIGKILL'`, `maxBuffer` 32 MiB; `gh` defaults to `'gh'` (resolved on PATH). `createIntakeQueue` keeps one snapshot, rebuilt at most once per interval and right after a pull-request read settles; the document map is replaced on each rebuild.
- `aai-live-serve.mjs`: build the queue in `main()` with `root: ROOT`, `intervalSeconds: a.liveInterval`, `readPrs: a.liveStatus`; `buildData` adds `intakes: queue.read()`; the page adds the element and the render lines; the router adds `/intake-doc/<key>` before the 404.
- Edge cases: no `origin` or main ref (scanStranded's own note is passed through to `notes`); a marker whose path is absent from this checkout (row without link); a PR without a `files` field (no ids); a non-array `gh` answer; a symlinked or oversized draft (not read); an intake directory that does not exist (skipped).

## Test Plan

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-7720 | Spec-AC-01 | integration | tests/skills/test-aai-live-intake-queue.sh | `test_7720` runs the TEST-7720 cases of `tests/skills/lib/live-intake-queue.test.mjs`. A clone with a local bare origin has a branch adding `CHANGE-DRAFT-stranded-one`, a pending marker for `marker-one` and an open `codex/intake/waiting-one` PR (stub `gh`) whose intake id also has a branch. After the read settles, `stranded` holds the branch row and the marker row with links, and no row for `waiting-one`. RED pre-change: the module does not exist. | target `.aai/scripts/lib/live-intake-queue.mjs`; `sed:s/scanStranded\(\{ root, prs: prInput \}\)\.items/[]/` drops the stranded rows and the case must fail | green |
| TEST-7721 | Spec-AC-02 | integration | tests/skills/test-aai-live-intake-queue.sh | `test_7721` (live-intake-queue.test.mjs): the stub's open list has `codex/intake/waiting-one` (#41) and `feature/other` (#42); the closed list has `codex/intake/closed-one` (#43). `waiting_prs` is exactly #41 with its URL and id `waiting-one`. RED pre-change: the module does not exist. | target `.aai/scripts/lib/live-intake-queue.mjs`; `sed:s/startsWith\(INTAKE_BRANCH\)/length >= 0/` lists every open PR and the case must fail | green |
| TEST-7722 | Spec-AC-03 | integration | tests/skills/test-aai-live-intake-queue.sh | `test_7722` (live-intake-queue.test.mjs): working-tree files `CHANGE-DRAFT-needs-scope` (pending), `CHANGE-DRAFT-scope-done` (confirmed), `ISSUE-DRAFT-old-shape` (no section), `CHANGE-DRAFT-fenced` (pending only inside a fence, confirmed outside) and `docs/specs/SPEC-DRAFT-spec-pending` (pending). `scope_pending` is exactly `needs-scope` with a link. RED pre-change: the module does not exist. | target `.aai/scripts/lib/live-intake-queue.mjs`; `sed:s/if \(by\) return by\[1\] === 'pending';/if (by) return true;/` lists the confirmed draft and the case must fail | green |
| TEST-7723 | Spec-AC-04 | integration | tests/skills/test-aai-live-intake-queue.sh | `test_7723` (live-intake-queue.test.mjs): three arms, `gh` path that does not exist, a stub exiting 1 with `HTTP 401: Bad credentials`, and a stub sleeping past a 300 ms timeout. Each yields `status: unavailable` with `gh not found`, the 401 text, or `timed out`, an empty `waiting_prs`, no `pr` rows, the note `Intake pull requests not shown: <reason>`, and the branch, marker and scope rows still present. The page's own `render()` run on that payload shows the note in `intake-queue-body`. RED pre-change: the module does not exist. | target `.aai/scripts/lib/live-intake-queue.mjs`; `sed:s/notes\.push\('Intake pull requests not shown: ' \+ prs\.reason\);/void 0;/` makes the failure silent and the case must fail | green |
| TEST-7724 | Spec-AC-05 | integration | tests/skills/test-aai-live-intake-queue.sh | `test_7724` (live-intake-queue.test.mjs): the real server, copied with its `.aai` tree into the fixture clone, on a free port with a stub `gh` first on PATH that logs each call and sleeps 2 s. Ten `/data.json` polls in under 2 s each answer 200 in under 1 s, and the log holds exactly two `pr list` calls once the read settles. A second server with `--no-live-status` makes no call and carries the read-off note. RED pre-change: `/data.json` has no `intakes`. | target `.aai/scripts/lib/live-intake-queue.mjs`; `sed:s/if \(Date\.now\(\) - prStartedAt < intervalMs\) return;/void 0;/` re-reads on every poll and the case must fail | green |
| TEST-7725 | Spec-AC-06 | integration | tests/skills/test-aai-live-intake-queue.sh | `test_7725` (live-intake-queue.test.mjs): against the TEST-7724 server, the page's own `render()` run on its `/data.json` puts one `<a href` per item into `intake-queue-body` (the PR URL and `/intake-doc/` links) and no `<button`, `<form` or `<input`. `GET` of a listed `/intake-doc/<key>` returns 200 `text/plain` with the draft's text; an unlisted key returns 404; `Host: evil.example` returns 403; `POST` returns 405. RED pre-change: no element, no route (404 for every key). | target `.aai/scripts/aai-live-serve.mjs`; `sed:s/const doc = queue\.doc\(key\);/const doc = null;/` breaks the document link and the case must fail | green |
| TEST-7726 | Spec-AC-07 | unit | tests/skills/test-aai-live-intake-queue.sh | `test_7726` (live-intake-queue.test.mjs) pins the docs and governance: the product doc names `codex/intake/`, `Confirmed by: pending` and `gh pr list`; USER_GUIDE's `/aai-live` entry names the three item kinds; CHANGELOG has the heading exactly once; PROFILES lists the new module under core; suite-map has the `aai-live-intake-queue` row and the module in the `aai-live-serve` row. RED pre-change: the strings are absent. | target `CHANGELOG.md`; `sed:s/## \[unreleased\] — feat: the dashboard shows intakes that wait on you/## [unreleased] — feat: removed/` drops the heading and the case must fail | green |

Residual risks:
- Real GitHub answers are not exercised; tests never touch real GitHub. The query shape is the one `intake-stranded.mjs --prs` already runs against this repository.
- The detector sees only refs as of the last fetch; the dashboard never fetches.
- A draft waiting for confirmation in another worktree is not listed (the intake's recorded assumption).
- Browser rendering is exercised through the page's own `render()` on a fake DOM, as the existing aai-live suite does, not in a real browser.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-live-intake-queue.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-live-intake-queue --skill aai-live-serve --skill aai-layer-profiles --skill aai-hygiene-pack --skill aai-suite-select` (selected + CORE between rounds) exits 0.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, no test reached real GitHub, and the delivery matches the surface list.

## Evidence contract

Per artifact: ref_id `live-intake-panel`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/live-intake-panel/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.
