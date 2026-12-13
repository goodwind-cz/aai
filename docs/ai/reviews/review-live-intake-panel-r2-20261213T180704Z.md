# Code review r2: live-intake-panel

```yaml
review:
  scope: "git diff 3bb970e3...7ca4fb0b (branch change/live-intake-panel; ride commits 7b0f5bdb, 286d8ad6, 7ca4fb0b; 219acdf0 is a merge of main)"
  spec: docs/specs/SPEC-0380-spec-live-intake-panel.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-intake-queue.mjs:161 (contract line verbatim), :162-168 links; TEST-7720 green (re-run r2)" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-intake-queue.mjs:148 (contract line verbatim); TEST-7721 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-intake-queue.mjs:33-49 (:46 contract line), :65-80; TEST-7722 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "live-intake-queue.mjs:82-97, :131, :174 (contract line); render aai-live-serve.mjs:495-503; TEST-7723 green (reader and served-page arms)" }
      - { ac: Spec-AC-05, call: compliant, citation: "live-intake-queue.mjs:124-137 (:126 contract line); aai-live-serve.mjs:663 readPrs: a.liveStatus; TEST-7724 green (exactly two pr list calls, ten polls < 1 s)" }
      - { ac: Spec-AC-06, call: compliant, citation: "aai-live-serve.mjs:426 (amended B1 rule), :439, :495-503, :643-651, :687-688; TEST-7725 green incl. the B2 unlisted-existing-document arm; real-Chrome e2e in this review: section display=block with items, none when idle and empty" }
      - { ac: Spec-AC-07, call: compliant, citation: "CHANGELOG.md:33, docs/USER_GUIDE.md:1542, docs/product/live-agent-dashboard-served-locally.md:183-207, PROFILES.yaml:171, suite-map.yaml:662/677; TEST-7726 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 22 changed paths map: lib + serve -> Will do 1/2; test-aai-live-intake-queue.sh, live-intake-queue.test.mjs, test-aai-live-serve.sh, PROFILES, suite-map, suite-weights, hygiene-pack, suite-select, skill-suite.yml (32->33, TEST-4039) -> Will do 3 / Behaviour changes; product doc, USER_GUIDE, CHANGELOG -> Will do 4; spec, INDEX.md, EVENTS/decisions/test-runs ledgers, r1 review + repros -> ride records of the items they support. No unmapped path." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-live-serve.mjs, line: 426,
          issue: "With intake items or notes rendered and no parked question, the now-visible section shows the parked-decision card's 'Nothing waits on you.' directly above the intake items that wait on the owner.",
          failure_scenario: "Idle owner, one draft with 'Confirmed by: pending' (or any checkout run with --no-live-status, or without gh, where the note alone keeps the section visible all day): real headless Chrome shows waiting-body 'Nothing waits on you.' visible, followed by 'Intakes waiting for scope confirmation'. Contradictory copy on the panel the owner keeps open." }
    cannot_verify:
      - { claim: "The two gh pr list queries behave against real GitHub as the stub does (field shapes, closed/is:unmerged list, auth errors' stderr wording).", closes_with: "one manual /aai-live run against this repository with gh authenticated and once logged out (tests never reach GitHub by rule)." }
      - { claim: "The CSS fix holds in browsers other than Chrome (Safari, Firefox) and in the dark-mode/narrow layouts.", closes_with: "a manual look in Safari/Firefox; the rule uses :has like the hide rule it overrides, so a browser without :has shows the section unconditionally (consistent fallback)." }
      - { claim: "The synchronous stranded scan stays cheap on checkouts with many fetched origin branches (NB1 r1, accepted residual).", closes_with: "fu-live-intake-scan-async." }
  overall: pass
```

security_relevant: true

(`true` because the round-1 B2 finding, now fixed, concerned the `/intake-doc/<key>` read boundary: which files a loopback HTTP route may serve.)

## Scope and spec

- Scope: `git diff 3bb970e3...7ca4fb0b`, in the ride worktree `/Users/ales/Projects/aai-worktrees/live-intake-panel`. Code was run only in the detached proof checkout `/Users/ales/Projects/aai-worktrees/live-intake-panel-proof` (HEAD 7ca4fb0b, clean) and in scratch fixtures.
- STATE: `worktree.user_decision: worktree`, `inline_review_scope: null`, so the review used the branch range.
- Spec: `docs/specs/SPEC-0380-spec-live-intake-panel.md`, frozen, with the r1 `## Amendments` (B1 CSS override, B2 test arm, NB1 residual, roadmap pair held). `spec-amend list --strict` lists the amendment as `unsigned-tracked` (fu-amend-spec-live-intake-panel, open). That is the disclosed convention; the owner signs it at merge.
- Owner scope honoured: display only. The absence of merge, confirm and submit controls is intended and is not flagged.
- Dispatch note: the dispatch described round 1's findings, said 7ca4fb0b "claims to fix" them, and supplied an adjusted B1 repro (`/tmp/claude-501/b1fix.sh`). I treated that as context only. I checked the adjusted repro against the original: the one difference is the grep that now also picks up the page's new inline rule, and it changes nothing else. I also verified B1 independently in a real browser against the real server (below), and reviewed the whole diff, not just the r1 areas.

## Round-1 findings, re-verified adversarially

**B1 (section hidden while idle): fixed.**
- Specificity. The new rule is `section#waiting:has(#intake-body + #waiting-body + #intake-queue-body:not(:empty))`, which computes to (4,1,1). The hide rule in `live-control.css:131` is (3,2,0). Neither rule uses `!important`, and no other `#waiting` rule exists in `live-control.css`, `live-project-panel.js` or `live-panel-preferences.js`.
- Adjacency. The markup at `aai-live-serve.mjs:439` keeps `#intake-body`, `#waiting-body` and `#intake-queue-body` as direct siblings, in that order.
- Isolated fragment in headless Chrome (three states):
  - empty and idle: `display=none`. The hide rule still applies.
  - items and idle: `display=block`.
  - parked question: `display=block`.
- Real page end to end. The real server ran from a copy of the proof `.aai` tree in a fixture repo, on a free port (not 7331/7332), with a stub `gh`, and real headless Chrome was driven over CDP:
  - pending draft with `--no-live-status`: `section=block`, the link rendered and visible.
  - gh ok, nothing waiting: `section=none`.
  - gh ok with a pending draft: `section=block`.
- `/tmp/claude-501/b1fix.sh` against the proof checkout: `waiting.display=block pr_link_rects=1`, rc 0.
- TEST-7725 pins both rule strings. That pins the text, not the rendering (cannot_verify item 2).

**B2 (negative arm used only a made-up key): fixed.**
- The original r1 repro (`review-live-intake-panel-r1-20261213T174649Z-repro-B2.sh`) now reports `TEST-7725 against the mutant: rc=1 (# pass 0 # fail 1)` and exits 0 ("B2 not reproduced"). The mutant that serves any intake-shaped working-tree file is now caught.
- The new arm hashes the key exactly as `docKey` does (`sha256("\0" + rel)`). It cross-checks that derivation against the listed key, so the arm cannot quietly go vacuous if the key scheme changes.
- I also considered other mutants:
  - Dropping the Host check is caught by the 403 assertion.
  - Reading branch rows from the working tree instead of the ref is caught by TEST-7720, because the branch draft is absent from the main working tree.
  - Removing the method check is caught by the 405 assertion.

**NB1:** an accepted residual, `fu-live-intake-scan-async` (filed, decisions.jsonl 2026-12-13T17:50:02Z). It was not re-litigated.

## Fresh full pass: what was checked

- **Reader (`live-intake-queue.mjs`)**:
  - At most one read in flight, throttled by start time. The snapshot is rebuilt once per interval and right after a read settles (`builtAt = 0` in `finally`).
  - Every failure shape (ENOENT, non-zero exit, `killed` on timeout, non-array JSON, rejected promise) ends in `unavailable` with a reason, drops `prList` and writes the note.
  - `build()` cannot throw on realistic input. `scanStranded`'s git reads return null on error. `scopePending` is wrapped. `readSmall` catches, uses `lstat`, applies the 1 MiB cap and checks that the realpath stays inside the checkout. A marker `path` of `../..` or an absolute path is refused by the realpath check.
  - Branch rows rebuild `refs/remotes/origin/<where>`, and `where` is exactly the stripped ref (`stranded-intakes.mjs:107`), so the round trip is exact.
  - `git show` takes a `refs/...` argument, so no option injection is possible, and `intakeShape` restricts paths to `[a-z0-9-]`.
- **Server**:
  - `/intake-doc/<key>` is matched only as 16 hex characters. The handler checks the method first, then a loopback-only Host, then the listed-only lookup, and sends `nosniff`, `no-store` and `default-src 'none'`.
  - `--live-status-interval` is validated to be at least 1, so `intervalMs` can never be 0, which would mean a `gh` read on every poll.
- **Page**:
  - Every value goes through `esc()`, which escapes `"`, so an `href` cannot break out of its attribute.
  - PR links pass `webLink` (http or https only).
  - The section contains no button, form or input.
  - The other sections are byte-identical apart from the one added element and the one added CSS rule.
- **Test hygiene**:
  - Every other suite that starts `aai-live-serve.mjs` passes `--no-live-status`. That covers csv-intake-decision, intake-doc-pr, live-project-control, live-project-update, and the remaining starts in test-aai-live-serve.sh.
  - The only two starts with the scan on (TEST-005 and TEST-014) get the failing `gh` stub first on PATH. Nothing reaches real GitHub.
  - The new suite uses free ports and a local bare origin.
- **Governance pins**: the PROFILES core line, the suite-map row and lib glob, weight 512, the hygiene row-count pin 155 to 156, and the TEST-4037 fallback list. The CI timeout 32 to 33 carries a comment in the file's own style. The CHANGELOG heading follows the per-entry `## [unreleased] — <title>` convention.
- **Runs in this review** (proof checkout, foreground):

| Check | Result |
|-------|--------|
| `aai-run-tests.sh bash tests/skills/test-aai-live-intake-queue.sh` | rc 0, TEST-7720..7726 PASS |
| `aai-run-tests.sh bash tests/skills/test-aai-live-serve.sh` | rc 0, all passed |
| `mutation-gate.mjs --spec docs/specs/SPEC-0380-spec-live-intake-panel.md` | GATE PASS, 7 rows, degraded 0 |
| RED and GREEN logs | present for all seven tests, plus `test_7725_r2.log` |

## Findings

No BLOCKING findings.

**NB-1 (NON-BLOCKING, P3): `aai-live-serve.mjs:426` and `:439`, contradictory copy when the section is forced visible.**
- What happens: when intake items or notes are rendered and no question is parked, the section now shows. Its parked-decision card still reads "Nothing waits on you." (`render()`, `aai-live-serve.mjs:494`), and the intake items that do wait on the owner appear right below it.
- When it bites: whenever a scope-pending draft, a waiting intake PR or a stranded intake exists while idle. It is also permanent when the server runs with `--no-live-status` or without `gh`, because the note alone keeps the section visible.
- Evidence: real headless Chrome e2e (`waitingBodyShown: true` beside the queue).
- Why not fix it in tree: the obvious fix hides `#waiting-body[data-empty]` when `#intake-queue-body` is non-empty, or rewords it. Either would change the parked-decision card, which the confirmed scope's Won't do ("Any change to other dashboard sections") and D6 ("the parked-decision card … unchanged") put out of this ride's reach.
- Recommended disposition: **(b) promote to a follow-up**, for example `fu-live-idle-copy-beside-intakes`, P3, `--ref live-intake-panel`, with the source set to this report. The owner then decides the wording.

**INFO (no failure mode, does not gate):**
- `tests/skills/test-aai-suite-select.sh:2469`: the pass message says "eleven unsampled suites", but the pinned list holds twelve. The count was already off by one before this diff ("ten" for eleven), and the message is cosmetic.
- The product doc's frontmatter `updated: 2026-12-06` was not bumped.

## cannot_verify

1. The `gh pr list` queries are not tested against real GitHub, by rule. Closes with one manual `/aai-live` run against this repository with `gh` authenticated, and once logged out.
2. The CSS fix is verified in Chrome only. Closes with a manual look in Safari and Firefox. A browser without `:has` ignores both the hide rule and the override, so it shows the section unconditionally.
3. The cost of the synchronous stranded scan on checkouts with many origin branches is not measured. Closes with `fu-live-intake-scan-async`, already filed.

## Warning dispositions (H6)

- **NB-1 (this round):** recommended (b), a follow-up with an id like `fu-live-idle-copy-beside-intakes`, P3. The orchestrator files it; this reviewer files nothing.
- **r1 NB1:** (b), `fu-live-intake-scan-async`, already filed.

## Next steps

- The orchestrator records `code_review: pass` and files the NB-1 follow-up.
- Stage this report with the ride's next commit.
- The owner signs `fu-amend-spec-live-intake-panel` at merge.
- After #706 lands, re-add the roadmap pair (`fu-live-intake-roadmap-pair`).
