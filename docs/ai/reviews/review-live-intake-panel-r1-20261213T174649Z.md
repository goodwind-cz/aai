# Code review: live-intake-panel, round 1

```yaml
review:
  scope: "git diff 3bb970e3...219acdf0 (branch change/live-intake-panel; 3bb970e3 = origin/main)"
  spec: docs/specs/SPEC-0380-spec-live-intake-panel.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/live-intake-queue.mjs:161 (contract line, lib scanStranded reused), :162-168 links; TEST-7720 PASS (2 cases)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/lib/live-intake-queue.mjs:146-152 (contract line :148); TEST-7721 PASS" }
      - { ac: Spec-AC-03, call: compliant,
          citation: ".aai/scripts/lib/live-intake-queue.mjs:33-49 confirmationPending (contract line :46), :65-80 scopePending; TEST-7722 PASS" }
      - { ac: Spec-AC-04, call: non-compliant,
          citation: "reader side compliant (live-intake-queue.mjs:82-97, :172-174; TEST-7723 PASS), but the note is not visible on the page: B1 (live-control.css:131 hides #waiting, which now holds #intake-queue-body); intake Will do 2 asks for a visible note" }
      - { ac: Spec-AC-05, call: compliant,
          citation: ".aai/scripts/lib/live-intake-queue.mjs:124-128 (contract line :126), aai-live-serve.mjs:662 readPrs: a.liveStatus; TEST-7724 PASS" }
      - { ac: Spec-AC-06, call: non-compliant,
          citation: "links-only render aai-live-serve.mjs:494-502 and /intake-doc route :642-652 are correct, but the items are not shown in a browser while nothing else waits: B1; TEST-7725 runs render() on a CSS-less fake DOM and cannot see it" }
      - { ac: Spec-AC-07, call: compliant,
          citation: "CHANGELOG.md:33, docs/USER_GUIDE.md:1542-1546, product doc :183-207, PROFILES.yaml:171, suite-map.yaml:662,677-689; TEST-7726 PASS" }
      - { ac: confirmed-scope, call: compliant,
          citation: "all 18 changed paths map to the Surface list (see walk below); the skill-suite.yml 32->33 bump is required: all-suites w2=1638 s + 300 s = 1938 s > 1920 s" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/aai-live-serve.mjs, line: 438,
          issue: "#intake-queue-body is placed inside <section id=\"waiting\">, which the page's own stylesheet (.aai/scripts/lib/live-control.css:131, served as /project-panel.css and linked at aai-live-serve.mjs:427) hides entirely with #waiting:has(#intake-body:empty + #waiting-body[data-empty]) { display: none; }. render() sets data-empty whenever no question is parked (aai-live-serve.mjs:471). Every intake item and every gh note is then display:none.",
          failure_scenario: "No parked human_input and no open project decision (the ordinary idle state) while an intake PR waits to merge, or gh fails auth: the data carries the items/note, render() writes them, and a real browser shows nothing; the section is invisible. backed-by: repro docs/ai/reviews/review-live-intake-panel-r1-20261213T174649Z-repro-B1.sh (exit 1: waiting.display=none pr_link_rects=0; positive control with a parked question: display=block)" }
      - { rank: BLOCKING, file: tests/skills/lib/live-intake-queue.test.mjs, line: 315,
          issue: "Test name claims a universal negative ('/intake-doc serves listed documents only') but asserts it with one made-up key (0123456789abcdef, :334) that names no file, so it cannot tell 'only listed' from 'only existing'.",
          failure_scenario: "A regression in doc(key) that resolves any working-tree intake document by key (serving unlisted documents) still passes TEST-7725. backed-by: repro docs/ai/reviews/review-live-intake-panel-r1-20261213T174649Z-repro-B2.sh (exit 1: mutant serves an unlisted confirmed draft; TEST-7725 pass 1 fail 0 against it)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-intake-queue.mjs, line: 161,
          issue: "build() runs scanStranded synchronously on the /data.json request path: one spawnSync `git diff` per fetched origin ref (30 s timeout each), at most twice per interval (timer and after each PR read settles). The whole server (/data.json, /answer, /project) stalls for that time.",
          failure_scenario: "A checkout with a few hundred fetched remote branches: measured 242 ms for 19 refs on this repo, so ~3-4 s of frozen server every 30 s at 300 refs; a hung git blocks up to 30 s per ref. Same pattern as readLive's spawnSync, and local git is not 'the network' per D1, so not a spec breach." }
  cannot_verify:
    - { claim: "Real `gh pr list` answers (field shapes, `state` values OPEN/CLOSED, `files[].path`) match the stub",
        closes_with: "one manual run against the real repository, or the existing intake-stranded.mjs --prs output on the same host" }
    - { claim: "GraphQL rate-limit cost of two 100-PR queries with `files` every 30 s for a page left open all day is acceptable",
        closes_with: "gh api rate_limit before/after an hour of the page open" }
    - { claim: "gh's timeout kill (SIGKILL) leaves no grandchild holding stdout, so `inflight` is released promptly",
        closes_with: "a timed-out real gh run with ps observation; the stub is a single node process" }
    - { claim: "Rendering in a real browser beyond the B1 CSS rule (layout of the new cards, Czech labels)",
        closes_with: "a headless-browser check of the served page in both languages after B1 is fixed" }
  overall: fail
```

security_relevant: true

## Scope and spec

- Diff: `git diff 3bb970e3...219acdf0` in `/Users/ales/Projects/aai-worktrees/live-intake-panel` (worktree mode, `worktree.user_decision: worktree`, base `origin/main` = `3bb970e3`). Working tree: only `docs/ai/EVENTS.jsonl` (modified, ledger) and the untracked intake draft, both outside the review diff.
- Frozen spec: `docs/specs/SPEC-0380-spec-live-intake-panel.md` (has `## Confirmed Scope` and a Surface list).
- Dispatch note: the dispatch named focus areas (async gh read, `/intake-doc` route, escaping, no control). It did not pre-rate severity or exclude areas; recorded here per the anti-gaming contract. The full review scope was reviewed anyway; both blocking findings sit outside the security focus areas' "read path" wording (one is page CSS, one a test name).

## Commands run

| Command | Exit | Result |
|---|---|---|
| `env -u AAI_ROLE bash tests/skills/test-aai-live-intake-queue.sh` | 0 | TEST-7720..7726 PASS (11 s) |
| `bash tests/skills/test-aai-live-serve.sh` | 0 | 23 PASS lines, no FAIL (2 min 20 s) |
| `node .aai/scripts/select-suites.mjs --selected-plan-from <all 156 suites> --weights tests/skills/suite-weights.tsv` | 0 | `runners=2 w2=1638`; 1638 + 300 = 1938 s > 32 x 60, so the 33-minute bump is required (TEST-4039) |
| `scanStranded({ root: <worktree> })` timing probe | 0 | 242 ms, 19 origin refs, 7 items |
| `bash docs/ai/reviews/review-live-intake-panel-r1-20261213T174649Z-repro-B1.sh` | 1 | `waiting.display=none pr_link_rects=0` (control with `data-empty` removed: `display=block pr_link_rects=1`, exit 0) |
| `bash docs/ai/reviews/review-live-intake-panel-r1-20261213T174649Z-repro-B2.sh` | 1 | TEST-7725 passes against the mutant; mutant serves an unlisted confirmed draft (`listed=false served=true`) |

Neither repro opens a server port or reaches the network (B1 uses headless Chrome on a local file; B2 runs the suite's own stubbed cases on free ports).

## Spec-AC walk

- **Spec-AC-01: compliant.** `live-intake-queue.mjs:161` is the contract line verbatim. The local `scanStranded` wrapper (:156-160) calls the lib's `scanStranded` unchanged and only forwards its notes. Links: `pr` rows use the PR URL through `webLink`, `branch` rows use `refs/remotes/origin/<where>`, and `pending` rows link only when `readSmall` finds the file (:162-168). TEST-7720 passes, including the marker without a draft (no link).
- **Spec-AC-02: compliant.** :148 is the contract line verbatim; ids come from `intakeShape` on `files[].path`. TEST-7721 passes (#41 only).
- **Spec-AC-03: compliant.** `confirmationPending` skips fences, stops at the next `## ` heading, and matches exactly `pending` (contract line :46). `scopePending` takes only intake-shaped files from the INTAKE_COMMON directories, through `readSmall` (lstat regular file, 1 MiB cap, realpath containment). TEST-7722 passes.
- **Spec-AC-04: non-compliant.** Reasons and statuses match D4 exactly (`ENOENT`, `killed` timeout, last stderr line, non-array JSON). The note line is :174 verbatim, and `prList` is dropped on failure, so no `pr` rows remain. But intake Will do 2 asks that "the dashboard says so in a **visible** note", and in a real browser the note is hidden whenever nothing else waits (B1). TEST-7723's page arm runs `render()` on a fake DOM without the stylesheet.
- **Spec-AC-05: compliant.** There is at most one read in flight, a start throttle per interval (:124-128), and `read()` never awaits. `--no-live-status` passes `readPrs: false` and the "off" note. TEST-7724 passes: 10 polls all under 1 s and exactly two `pr list` calls.
- **Spec-AC-06: non-compliant.** The render is links and text only. Every value goes through `esc()` (double-quoted attributes; `esc` escapes `"`), and hrefs are only `http(s)://` PR URLs or `/intake-doc/<16 hex>`. There is no button, form or input, and no POST route. The route is GET-only (405 otherwise), checks for a loopback Host (same regex as `/answer`; the server also refuses to bind a non-loopback host at :110-114), looks the key up only in the snapshot map, and sends `text/plain` with nosniff, no-store and `default-src 'none'`. It writes nothing. But "SHALL show one link per item" fails in a browser in the idle state (B1).
- **Spec-AC-07: compliant.** The product doc, the USER_GUIDE `/aai-live` entry, one CHANGELOG `## [unreleased] — feat: the dashboard shows intakes that wait on you` heading, PROFILES `core`, and the suite-map rows are in place. TEST-7726 passes.
- **confirmed-scope: compliant.** Changed paths map as follows:
  - `lib/live-intake-queue.mjs` and `aai-live-serve.mjs` → Will do 1 and 2.
  - The new suite (`.sh` plus `.test.mjs`) → Behaviour change "one new test suite" / Will do 3.
  - `test-aai-live-serve.sh` (a gh stub on the two live-status-on starts; every other start in that suite and in `live-project-update`, `live-project-control`, `csv-intake-decision` and `intake-doc-pr` already passes `--no-live-status`) → Will do 3.
  - `PROFILES.yaml`, `suite-map.yaml`, `suite-weights.tsv`, `test-aai-hygiene-pack.sh` and `test-aai-suite-select.sh` → "the governance pins it moves".
  - `skill-suite.yml` → the conditional bump. It is required, as verified above.
  - Product doc, USER_GUIDE and CHANGELOG → Will do 4.
  - The spec, `docs/INDEX.md`, `docs/ai/EVENTS.jsonl` and `docs/ai/tests/test-runs.jsonl` → ride records.

  There is no unannounced extra. Note: the B1 fix will most likely need `.aai/scripts/lib/live-control.css`, which is **not** on the Surface list. See next steps.

Deviation from the frozen spec (reasonable, listed per canon): D6 says the CSS sibling rule between `#intake-body` and `#waiting-body` is untouched, and it is. The spec did not account for the second, `:has()` rule in `live-control.css`, and that rule is the cause of B1.

## Findings

### B1 (BLOCKING): the intake items and notes are invisible while nothing else waits
- Where: `.aai/scripts/aai-live-serve.mjs:438` (element placement), together with `.aai/scripts/lib/live-control.css:131` and `aai-live-serve.mjs:471`.
- Failure scenario: the owner has no parked question and no open project decision, and one `codex/intake/*` PR waits for a human merge, which is exactly the case this feature exists for. `/data.json` carries the item and `render()` writes the card into `#intake-queue-body`. Then `#waiting:has(#intake-body:empty + #waiting-body[data-empty])` matches, because the adjacency of `#intake-body` and `#waiting-body` is unchanged, so the whole section is `display:none`. The same happens to `Intake pull requests not shown: <reason>`, which makes the gh failure silent: the exact outcome Will do 2 rules out.
- backed-by: repro `docs/ai/reviews/review-live-intake-panel-r1-20261213T174649Z-repro-B1.sh`, exit 1. It takes the markup verbatim from the served source and uses the real stylesheet, computed by headless Chrome. Its positive control is the same page with `data-empty` removed, which shows `display:block`.
- Fix direction (the orchestrator decides): extend the hide rule so it also requires `#intake-queue-body:empty`, for example `#waiting:has(#intake-body:empty + #waiting-body[data-empty]):has(#intake-queue-body:empty) { display: none; }`. That is a one-line change to `live-control.css`, which is outside the Surface list, so it needs a disclosed spec amendment (additive-with-disclosure; the canon assigns scope changes to the owner). Add a regression check that can see CSS: at minimum a pin that the `#waiting` hide rule names `#intake-queue-body`, or a headless check like the repro.

### B2 (BLOCKING): the TEST-7725 name overclaims "serves listed documents only"
- Where: `tests/skills/lib/live-intake-queue.test.mjs:315` (name) and `:334` (the only negative assertion: key `0123456789abcdef`, which maps to no file).
- Failure scenario: a later change makes `doc(key)` resolve any working-tree intake document whose key matches, so unlisted documents get served. TEST-7725 stays green.
- backed-by: repro `docs/ai/reviews/review-live-intake-panel-r1-20261213T174649Z-repro-B2.sh`, exit 1. It applies the mutant to a copy, runs TEST-7725 (pass 1 fail 0), and then shows the mutant serving a confirmed, unlisted draft. The shipped `doc()` itself is correct: it reads only the snapshot map.
- Fix: assert 404 for the key of a document that **exists** but is not listed, for example `docKey(null, 'docs/issues/CHANGE-DRAFT-scope-done.md')` (the confirmed draft the fixture already has). The alternative is to rename the case to what it proves.

### NB1 (NON-BLOCKING, P3): synchronous stranded scan on the request path
- Where: `.aai/scripts/lib/live-intake-queue.mjs:161`, reached from `read()` on every `/data.json` once the snapshot is a full interval old, and again after each PR read settles.
- Failure scenario: as in the YAML block. Measured 242 ms for 19 refs. The cost grows linearly with fetched origin refs, and the whole single-threaded server stalls for that time.
- Recommended disposition: (d) `accepted residual: synchronous local git scan on /data.json, a cost, no observed bite; same spawnSync pattern as readLive`. If the owner prefers a queue entry, use (b) `fu-live-intake-scan-async` (P3, ref live-intake-panel) to move `scanStranded` off the request path.

### INFO (never gate)
- `ghQuery` (:82-97): when stdout exceeds the 32 MiB `maxBuffer`, Node kills the child and sets `killed`, so the reason reads "timed out" instead of an overflow. Unreachable at `--limit 100` in practice.
- `docs/product/live-agent-dashboard-served-locally.md` frontmatter `updated: 2026-12-06` was not bumped.
- `pending` marker rows link any regular file inside the checkout that the marker's `path` names, not only intake-shaped paths. Markers are local files written by `intake-doc-submit.mjs`, the route is Host-guarded and the server is loopback-bound, so no new reader is exposed. D7 permits this as written.

## Warning dispositions (H6)

| Warning | Recommended disposition |
|---|---|
| NB1 | (d) accepted residual: "synchronous local git scan on /data.json, a cost, no observed bite; same spawnSync pattern as readLive" (P3 assurance/cost). Alternative: (b) `fu-live-intake-scan-async` |

## Next steps

1. Remediation round: fix B1 (CSS hide rule plus a CSS-aware regression check), with a disclosed spec amendment adding `.aai/scripts/lib/live-control.css` to the Surface list. Fix B2 (assert 404 on a real but unlisted document's key, or rename). Each fix needs a RED-first test.
2. Re-run `test-aai-live-intake-queue.sh` and `test-aai-live-serve.sh`, plus the `aai-live` suites that read `live-control.css`, if any pin its contents.
3. Re-review (round 2): both repros must exit 0 on the fixed tree.
