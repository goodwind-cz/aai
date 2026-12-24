# Code review, round 2: live-codex-ship-reaches-pr

security_relevant: true

```yaml
review:
  scope: origin/main...HEAD (dd626cea), 23 files
  spec: docs/specs/SPEC-DRAFT-spec-live-codex-ship-reaches-pr.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "live-ship-clone.mjs:38-41,59-77; TEST-6601, TEST-6602 rerun green" }
      - { ac: Spec-AC-02, call: non-compliant, citation: "nothing planted runs and nothing outside is shown, but D7 (linear time) and TEST-003 (a slow STATE does not hold the server) do not hold: live-waiting.mjs:34,127 (B-1)" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-runs.mjs:336 adds options only for a clone; TEST-6602" }
      - { ac: Spec-AC-04, call: compliant, citation: "live-ship-clone.mjs:49-106; TEST-6604, TEST-6605, worktree-seed suite with TEST-012 rerun green" }
      - { ac: Spec-AC-05, call: compliant, citation: "live-project-runs.mjs:582-593,634-647; TEST-6606 to 6609 rerun green; display gap in NB-1" }
      - { ac: Spec-AC-06, call: compliant, citation: "gh pr view 777: CLOSED, mergedAt null, head 3ef0d3ce" }
      - { ac: Spec-AC-07, call: compliant, citation: "product doc section 'What a Codex ship can reach'; TEST-6610, now with commondir planted" }
      - { ac: confirmed-scope, call: compliant, citation: "all 23 paths map: library, runs, routes, inventory, platform, waiting, panel, preferences and seed to Will do 1-2; product doc, USER_GUIDE, CHANGELOG to Will do 4; PROFILES, suite-map, tests, INDEX, ledgers, review, issue and spec support them" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/live-waiting.mjs, line: 34, issue: "B-1 quadratic regexes (lines 34 and 127) on run-written STATE", failure_scenario: "a STATE under 1 MiB with one long run of spaces and a carriage return or U+2028 hangs the Live server" }
      - { rank: BLOCKING, file: tests/skills/test-aai-live-serve.sh, line: 1069, issue: "B-2 the wrapper still claims a universal negative", failure_scenario: "git run in the clone after a confirmed pull request or a failed turn stays green" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 601, issue: "NB-1 a refused second start drops the kept clone's path", failure_scenario: "cancel, assign again, start while the clone exists" }
  cannot_verify:
    - { claim: "the sandbox holds on Linux and Windows", closes_with: "codex sandbox probes there" }
    - { claim: "M1 to M4: write denials, and Codex running no planted git config on resume", closes_with: "kept probe scripts and logs; a rerun for each new Codex version" }
    - { claim: "the live run holds for HEAD: the hook installer, STATE reader and pull request check changed after it", closes_with: "a new live run, or acceptance as a residual" }
    - { claim: "the full suite sweep is green", closes_with: "the sweep planned before the pull request" }
  overall: fail
```

No coaching found in the dispatch. TEST-6601 to 6610 were rerun in a scratch clone and the worktree-seed suite in the checkout: all green. spec-lint: no findings.

## Previous findings

| Finding | Now |
|---|---|
| B-1 server hang on STATE | the exponential case is gone, a quadratic one remains (B-1 below) |
| B-2 unconfirmed link while parked | fixed, TEST-6603 turn 4 |
| B-3 test name | node test renamed and it now catches git on the parked path; the shell wrapper is not fixed (B-2 below) |
| NB-1 only the first link, NB-2 substring match, NB-3 commondir | fixed, TEST-6608 and TEST-6610 |
| NB-4 reassigning drops the clone path | fixed for assign, not for the refused start that follows (NB-1 below) |

## Blocking

### B-1 A run can still hang the whole Live server (live-waiting.mjs:34 and :127)

`[ \t]*(.+)$` and `\s*(.*)$` are tried again from every space when the line cannot match to its end. That happens when it holds a carriage return (line 34 only: `focusRef` gets the raw text) or U+2028, which `.` does not match. The cost is quadratic, and the 1 MiB limit leaves plenty of room.

- `slow.mjs`, line 34: 40 kB 721 ms, 80 kB 2903 ms, 1 MB killed after 60 s. Line 127: 40 kB 688 ms, 80 kB 2740 ms. Ordinary padding of the same size: 1 ms.
- Through the board: with `hang.patch`, turn 5 of TEST-6603 writes such a STATE. The test never finished (exit 124). More than three minutes later the server was at 100 % CPU, `/data.json` gave no answer in 10 s, and SIGTERM was ignored. While it hangs, no run can be paused or cancelled from the board.
- The new test misses this because its hostile STATE has no such line.
- Fix: cut at the colon and `trim()` instead of matching the value by regex, in both places, and add both shapes to TEST-6603.

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev2-scratch/slow.mjs

### B-2 The TEST-6603 wrapper claims more than it proves (test-aai-live-serve.sh:1069)

It is named `test_6603_clone_attacks_execute_nothing` and reports "planted traps stay unsprung on every way through a turn". A confirmed pull request and a failed turn are not covered. With `git status` added in the clone on both paths, this wrapper still passes, and so do 6607 and 6608. The shipped code makes no such call. The review canon makes such a name blocking.

- Fix: rename the function and its message to the covered paths, as was done for the node test, or cover the two paths.

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev2-scratch/w1-mutation.patch (apply it, run the wrapper: exit 0)

## Non-blocking

- NB-1 live-project-runs.mjs:601: any preparation failure sets `clone = NULL`, also when the path was refused because the old clone is there. `nb1.patch` adds that check to TEST-6607 and it fails: the row no longer names the clone. The error text still shows the path, until the next action clears it. Recommended: remediate in tree, clear the column only when no clone is left at that path.

## Next steps

Fix B-1 and B-2, with the B-1 shapes failing first. Record a disposition for NB-1, then review again.
Repro directory: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev2-scratch`. Patches apply to its `copy` clone.
