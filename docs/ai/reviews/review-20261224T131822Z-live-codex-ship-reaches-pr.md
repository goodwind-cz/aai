# Code review: live-codex-ship-reaches-pr

security_relevant: true

```yaml
review:
  scope: origin/main...HEAD (f7b84047), 22 files
  spec: docs/specs/SPEC-DRAFT-spec-live-codex-ship-reaches-pr.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "live-ship-clone.mjs:38-41,60-77; TEST-6601, TEST-6602 rerun green" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-ship-clone.mjs:109-131 is the only read after start; TEST-6603 rerun green. Its coverage and the parser are B-1 and B-3" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-runs.mjs:336 adds options only when clone is set; shipsInClone; TEST-6602" }
      - { ac: Spec-AC-04, call: compliant, citation: "live-ship-clone.mjs:49-106; TEST-6604, TEST-6605, seed TEST-012; cancel during preparation probed at 7 points, no directory left" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "D9: live-project-runs.mjs:631-635 stores an unconfirmed pull request when the turn parked a question (B-2)" }
      - { ac: Spec-AC-06, call: compliant, citation: "live-proof.log; gh pr view 777: CLOSED, mergedAt null, head 3ef0d3ce" }
      - { ac: Spec-AC-07, call: compliant, citation: "product doc section 'What a Codex ship can reach'; TEST-6610" }
      - { ac: confirmed-scope, call: compliant, citation: "all 22 paths map: library, runs, routes, inventory, platform, waiting, panel, preferences and seed to Will do 1-2; product doc, USER_GUIDE, CHANGELOG to Will do 4; PROFILES, suite-map, tests, INDEX, ledgers, issue, spec support them" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/live-waiting.mjs, line: 29, issue: "B-1 exponential regex on run-written STATE", failure_scenario: "a STATE under 400 bytes hangs the Live server" }
      - { rank: BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 635, issue: "B-2 unconfirmed pull request shown while parked", failure_scenario: "a parked turn whose text holds any /pull/N link" }
      - { rank: BLOCKING, file: tests/skills/live-project-control.test.mjs, line: 1862, issue: "B-3 test name claims a universal negative it does not prove", failure_scenario: "git run in the clone on the park or pull-request path stays green" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 628, issue: "NB-1 only the first pull request link is checked", failure_scenario: "final text names an older PR first" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 584, issue: "NB-2 substring match of the ref", failure_scenario: "ref x accepts the PR of ref x-2" }
      - { rank: NON-BLOCKING, file: tests/skills/live-project-control.test.mjs, line: 1781, issue: "NB-3 TEST-011 leaves out commondir", failure_scenario: "a regression in that attack is not caught" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 224, issue: "NB-4 reassigning drops the clone path", failure_scenario: "cancel, then assign to Claude Code" }
  cannot_verify:
    - { claim: "the sandbox holds on Linux and Windows", closes_with: "codex sandbox probes there" }
    - { claim: "M1 to M4: write denials, and Codex running no planted git config on resume, beyond fsmonitor and hooks", closes_with: "the probe scripts and logs kept as evidence; a rerun for each new Codex version" }
    - { claim: "the live run holds for HEAD: its log does not name the Live commit it ran", closes_with: "the commit of the Live instance, or a new live run" }
    - { claim: "the full suite sweep is green", closes_with: "the sweep planned before the pull request" }
  overall: fail
```

No coaching found in the dispatch. TEST-6601 to 6610 and the worktree-seed suite were rerun in a scratch clone: all green.
Repro directory: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-scratch`. The `REV-*` tests are in `copy/tests/skills/rev-repro.test.mjs`.

## Blocking

### B-1 A run can hang the whole Live server (live-waiting.mjs:29, reached from live-ship-clone.mjs:129)

`focusRef` uses `(?:[ \t]+.*\n)*?[ \t]+ref_id:`. The indent can be split between `[ \t]+` and `.*` in several ways per line, so a `current_focus` block without `ref_id` costs exponential time. The regex is older, but this change is the first to feed it a file an untrusted run wrote. The 1 MiB limit does not help.

- `node redos.mjs <dir> N`: 12 lines 134 ms, 13 lines 560 ms, 14 lines (145 bytes) 2215 ms, 40 lines killed after 20 s.
- `REV-1`: a stand-in agent writes the 40-line file; the board then gives no answer in 15 s. Pause and cancel of every other run are served by the same blocked process.
- Fix: find `ref_id` with a line loop, and add a test with a hostile STATE.

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-scratch/redos.mjs

### B-2 An unconfirmed pull request is stored and shown when the run parks a question (live-project-runs.mjs:631-635)

The check is skipped when `waiting` is set, but `claimed` is still written to `pr`. `REV-2`: the agent parks and says "See https://evil.example/a/b/pull/7"; the board returns `task.pr = {"number":7,"url":"https://evil.example/a/b/pull/7"}`, which the card renders as a link named "PR #7". D9 says a pull request counts only after GitHub confirms it in the project's repository. Merging stays guarded, because the status check refuses a foreign link.

- Fix: drop `claimed` when a clone run is waiting, or confirm it there too.

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-scratch/copy/tests/skills/rev-repro.test.mjs

### B-3 TEST-6603 claims more than it proves (live-project-control.test.mjs:1862, wrapper test-aai-live-serve.sh)

The name says nothing planted "executes through Live". The test covers an ended turn, board reads, resume and cancel. I added `git status` in the clone before the pull request check and on the park path; all ten TEST-66xx rows stayed green. The review canon makes such a name blocking. No such call exists in the shipped code.

- Fix: rename it to the paths it covers, or add the park, answer, pause and pull-request paths.

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-scratch/b3-mutation.patch (apply it, run the TEST-66xx rows: exit 0)

## Non-blocking

- NB-1 live-project-runs.mjs:628: only the first `/pull/N` in the final text is checked. `REV-3`: "Builds on .../pull/12. Opened .../pull/44" ends **blocked** ("PR #12 je ve stavu MERGED") although 44 is open and valid. Recommended: remediate in tree, try each distinct link.
- NB-2 live-project-runs.mjs:584: `headRef.includes(ref)` accepts `feature/x-2` for ref `x`, so another task's open PR could be recorded. Recommended: remediate in tree, match the ref as a whole name segment.
- NB-3 live-project-control.test.mjs:1781: the spec says TEST-011 uses "every planted attack", but the fetch fixture skips `commondir`. I ran the documented fetch by hand with `commondir`, `config.worktree`, `sshCommand` and `packObjectsHook` planted: exit 0, nothing executed. Recommended: remediate in tree, add it to the fixture.
- NB-4 live-project-runs.mjs:224: assigning a cancelled task again sets `clone = NULL`, so the card no longer names a clone that may hold unpushed work. Read from the code, not run. Recommended: follow-up or remediate.

## Next steps

Fix B-1 to B-3 with tests that fail first, record a disposition for NB-1 to NB-4, then review again.
