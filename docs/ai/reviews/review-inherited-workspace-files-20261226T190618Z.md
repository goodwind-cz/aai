# Code review: inherited-workspace-files

```yaml
review:
  scope: origin/main...HEAD (head 93b4b63c)
  spec: docs/specs/SPEC-DRAFT-spec-inherited-workspace-files.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:126-138; TEST-8951" }
      - { ac: Spec-AC-02, call: non-compliant, citation: "F-1 .aai/scripts/orchestration-dispatch.mjs:1030; F-2 .aai/scripts/lib/ride-start.mjs:114" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:213-221; TEST-8951" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:213-221; TEST-8952 to TEST-8958, TEST-8967; edges F-3, F-4" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:140-188,225-232; TEST-8959, TEST-8960" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:41-58; TEST-8964" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:94; .aai/scripts/nothing-left-behind.mjs:441-464; TEST-8965, TEST-8966" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_PR.prompt.md:350-351; docs/product/ride-completion.md; CHANGELOG.md; RFC-0016 row D; TEST-8968" }
      - { ac: confirmed-scope, call: compliant, citation: "all 22 changed paths map to the one Will do item (record, gate, tests, documentation, companions and generated pages)" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/orchestration-dispatch.mjs, line: 1030,
          issue: "the role-run evidence is read from the focused ride, not from the ride being recorded",
          failure_scenario: "a rule 4a retarget from a finished ride to a ride that already has a role run records that ride late" }
      - { rank: BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 114,
          issue: "an existing spec is recognised only by one file name pattern",
          failure_scenario: "STATE names a spec file with a shorter name and it exists; the record is still made" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 171,
          issue: "worktree.inline_review_scope is not part of the ride's own paths",
          failure_scenario: "a declared in-scope file that never reached the commit is listed as inherited and the gate is CLEAN" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 197,
          issue: "the target of a symlinked document is not seen as a page input",
          failure_scenario: "a dirty target outside docs/ changes docs/INDEX.md and is still listed as inherited" }
  cannot_verify:
    - { claim: "Spec AC-008, a full sweep passes", closes_with: "the full sweep before the close" }
    - { claim: "the 18 cases pass on Linux and native Windows, including the non-UTF-8 name", closes_with: "the CI legs on the pull request head" }
    - { claim: "TEST-8967 works from a shallow, detached CI checkout", closes_with: "the CI run of aai-golden-flow" }
    - { claim: "TEST-8967 covers the inputs of other projects; it traces file reads in a clone of this repository only", closes_with: "the same trace in a synced downstream project" }
  overall: fail
```

security_relevant: false

Reviewer model: claude-opus-5-6. This is the same model as the implementer's.
The dispatch named no expected findings, severities or excluded areas.

## Findings

### F-1 BLOCKING: a retarget records a ride that has already run

`rideStarted` tests `snapshot.focus_flushable_runs`, which counts the runs of
`current_focus`. Under rule 4a the dispatch names another ride (`out.ref_id` is
the retarget candidate), so the count belongs to the finished ride and is 0. The
candidate's own role run in STATE is ignored and a record is made late. Files the
candidate made earlier then count as foreign.

Observed: ride B had a Planning run and an untracked `mine.txt` of its own.
Reached as the focus, it gets no record (control). Reached through 4a, the tick
recorded `mine.txt`. After the ride delivered, the gate exited 0 and listed
`?? mine.txt` as inherited. This contradicts Spec-AC-02 and the constraint of
the requirement that a late record must not excuse the ride's own files.
TEST-8962 claims that no record is made after a role run, but covers only the
focused ride.

backed-by: repro docs/ai/reviews/review-inherited-workspace-files-20261226T190618Z.repro.txt

Fix: count the runs of `out.ref_id`, and add the 4a case to TEST-8962.
Disposition: remediate in tree.

### F-2 BLOCKING: a spec with another file name does not count as a sign of the start

`startedBefore` looks for `SPEC-<n>-[spec-]<ref>.md` only. The dispatcher already
knows the spec (`state_summary.spec`), and the gate itself finds specs by
`links.requirement` (.aai/scripts/nothing-left-behind.mjs:394-400). With an
unfrozen spec that STATE names and that exists, rule 6 dispatched Planning and the
record was made; the gate later exited 0 with the ride's own `mine.txt` listed.
In this repository 7 of 331 specs with a resolvable requirement have a name that
the pattern misses, for example SPEC-0341, SPEC-0345 and SPEC-0347.

backed-by: repro docs/ai/reviews/review-inherited-workspace-files-20261226T190618Z.repro.txt

Fix: also treat `state_summary.spec.present` and a spec linked by
`links.requirement` or id as evidence, with a test. Disposition: remediate in tree.

### F-3 NON-BLOCKING (P2): the inline review scope is not consulted

SKILL_PR step 1 derives the scope from `code_review.scope` and
`worktree.inline_review_scope`. `ownPaths` reads only the first. Observed in a
fixture: `app/one.txt` dirty at the start, `set-worktree --user-decision inline
--inline-scope "src/feature.txt app/one.txt"`, `set-code-review --scope
main...HEAD`, commit without `app/one.txt`. The gate exited 0 with
` M app/one.txt` inherited, and `check-committed-scope.mjs --from-state --strict
--rev HEAD` also exited 0. Before this change the gate stopped there. The frozen
D4 names only `code_review.scope`, so this is a gap of the design against the
confirmed "belongs to the PR", not a deviation from D4.
Disposition: remediate in tree by adding the inline scope when it is bound to
this ride, or promote to a follow-up.

### F-4 NON-BLOCKING (P3): a symlinked document hides its input

Observed in a fixture: `docs/issues/CHANGE-0005-linked-doc.md` is a tracked symlink
to `shared/how.md`. Editing the target changes the generated `docs/INDEX.md`,
while the gate lists a dirty `shared/how.md` as inherited with exit 0.
Suggested disposition: accepted residual, because a symlinked document is rare and
the case was only constructed. The orchestrator decides and records it.

## Checked without a finding

- Gate after `clear-focus`, and with base `main` and `origin/main`: exit 0, file listed.
- A folder replaced by a file: its deleted files block as "cannot be read or classified". Safe, though the reason is imprecise.
- A 2 GB untracked file: the first tick took about 1 s.
- The move of the source-reference constants to `lib/docs-model.mjs` keeps the generator's rule.
- A tick without `--confirm` makes no record.

## Commands

| Command | Exit |
|---|---|
| `env -u AAI_ROLE bash tests/skills/test-aai-golden-flow.sh` | 0 |
| `env -u AAI_ROLE bash tests/skills/test-aai-pr-preflight.sh` | 0 |
| `env -u AAI_ROLE bash tests/skills/test-aai-orchestration-dispatch.sh` | 0 |
| `env -u AAI_ROLE bash tests/skills/test-aai-layer-profiles.sh` | 0 |
| `node .aai/scripts/spec-amend.mjs list --strict` | 0 |
| `node .aai/scripts/docs-audit.mjs --ac-flip-check spec-inherited-workspace-files` | 0 |
| `node --input-type=module - < docs/ai/reviews/review-inherited-workspace-files-20261226T190618Z.repro.txt` | 1 (F-1 and F-2 present, control ok) |

## Next steps

1. Fix F-1 and F-2 with a test each; the repro then exits 0.
2. Record a disposition for F-3 and F-4.
3. Review the fix, then run the full sweep.
