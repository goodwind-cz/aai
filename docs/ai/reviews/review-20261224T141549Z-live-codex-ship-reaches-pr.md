# Code review, round 3: live-codex-ship-reaches-pr

security_relevant: true

```yaml
review:
  scope: origin/main...HEAD (fde70019), 24 files
  spec: docs/specs/SPEC-0402-spec-live-codex-ship-reaches-pr.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "live-ship-clone.mjs:38-41,59-77; TEST-6601, TEST-6602 rerun green" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-ship-clone.mjs:109-131, live-waiting.mjs:28-40,117-150; TEST-6603 rerun green; reader measured linear at 1 MB" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-runs.mjs:336 adds options only for a clone; TEST-6602" }
      - { ac: Spec-AC-04, call: compliant, citation: "live-ship-clone.mjs:49-106; TEST-6604, TEST-6605, worktree-seed suite with TEST-012 rerun green" }
      - { ac: Spec-AC-05, call: compliant, citation: "live-project-runs.mjs:582-608,636-647,691-699; TEST-6606 to TEST-6609 rerun green" }
      - { ac: Spec-AC-06, call: compliant, citation: "gh pr view 777: CLOSED, mergedAt null, head 3ef0d3ce; its branch is gone from origin" }
      - { ac: Spec-AC-07, call: compliant, citation: "product doc section 'What a Codex ship can reach'; TEST-6610 rerun green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 24 paths map: clone library, runs, routes, inventory, platform, waiting, panel, preferences and seed to Will do 1-2; product doc, USER_GUIDE and CHANGELOG to Will do 4; PROFILES, suite-map, tests, INDEX, ledgers, two reviews, issue and spec support them" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/live-project-control.test.mjs, line: 1915, issue: "NB-1 the slow-reader test does not catch one of the two regexes just fixed", failure_scenario: "the old regex returns to live-waiting.mjs:129; TEST-6603 stays green and a run can hang the server again" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 680, issue: "NB-2 a later start that needs no clone drops the kept clone's path", failure_scenario: "hand over a Codex ship, assign the task again, start it as an intake or with Claude Code" }
  cannot_verify:
    - { claim: "the sandbox holds on Linux and Windows", closes_with: "codex sandbox probes there" }
    - { claim: "M1 to M4: write denials, and Codex running no planted git config on resume", closes_with: "kept probe scripts and logs; a rerun for each new Codex version" }
    - { claim: "the live run holds for HEAD: the hook installer, STATE reader and pull request check changed after it", closes_with: "a new live run, or acceptance as a residual" }
    - { claim: "the full suite sweep is green", closes_with: "the sweep planned before the pull request" }
  overall: pass
```

No coaching found in the dispatch. TEST-6601 to TEST-6610, the TEST-6603 wrapper and the worktree-seed suite were rerun in a scratch clone of HEAD: all green. spec-lint: no findings. Both ledgers keep the base as an exact prefix. The one unsigned spec amendment is tracked by `fu-amend-spec-live-codex-ship-reaches-pr`.

## Previous findings (round 2)

| Finding | Now |
|---|---|
| B-1 a hostile STATE hangs the server | fixed. 4488 combinations of start, filler and end at about 1 MB each: the slowest took 136 ms. Old and new reader agree on all 214 STATE files found in the main checkout, only one of which holds a parked question. Test gap in NB-1 |
| B-2 wrapper name too wide | fixed, function and message name the covered paths |
| NB-1 refused second start drops the clone path | fixed, TEST-6607. A related path remains, NB-2 |

## Non-blocking

### NB-1 The slow-reader test misses one of the two shapes (live-project-control.test.mjs:1915)

The old regex `\s*(.*)$` in `parseWaiting` is slow only when text precedes a U+2028, as in `x\u2028`. The test uses `\u2028x`, which that regex matches at once.

- With the old regex restored, TEST-6603 passes. The same mutant takes 698 ms at 40 kB and 2778 ms at 80 kB on `x\u2028`; HEAD takes 0 ms on both.
- The other half is covered: with the old `focusRef` regex restored, the test fails after 91 s.
- The shipped code is correct, so this does not block.
- Recommended: remediate in tree, add `'x\u2028'` to the list of ends.

Repro: `m.mjs`, `mut-time.mjs`, `mut.log`.

### NB-2 The kept clone's path is still lost on one way (live-project-runs.mjs:680)

`claim` writes `clone = NULL` for every start that is not a Codex ship. I ran it: ship with Codex, hand over, assign to Codex, start as an intake. The row then has `clone: null` while the clone, possibly with unpushed work, is still there. A start with Claude Code goes through the same line; I read that, I did not run it. No file is lost, but the card no longer names the directory the operator is meant to clean up.

- Recommended: remediate in tree, or promote to a follow-up (P3).

Repro: `copy/tests/skills/rev.test.mjs`, test `REV-1`, with `REV_AGENT=codex REV_MODE=intake`.

## Next steps

Record a disposition for NB-1 and NB-2, run the full sweep, then open the pull request.
Repro directory: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev3-scratch`.
