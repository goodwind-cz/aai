# Code review - silent-loss-in-cleanup-hooks-and-sweep - round 1 (full)

```yaml
review:
  scope: 3576660f3662180b353588f473f9ecede053eca2..55a6336ca3d2446562b3b106688b0b5fac50a4d8
  spec: docs/specs/SPEC-0400-spec-silent-loss-in-cleanup-hooks-and-sweep.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: non-compliant,
          citation: ".aai/scripts/lib/hidden-edits.mjs:24; repro docs/ai/reviews/repro-silent-loss-ignorestat.sh (exit 1)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/lib/merge-hooks-json.mjs:301-303; test_7804" }
      - { ac: Spec-AC-03, call: compliant,
          citation: ".aai/scripts/lib/pr-sweep.mjs:198-207; test_7805" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "red-7801..7805.log, red-on-base.log; TEST-7806; sweep test-20261224-030606 rc 0" }
      - { ac: confirmed-scope, call: compliant,
          citation: "15 changed paths mapped below" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/hidden-edits.mjs, line: 24,
          issue: "the git calls do not override core.ignoreStat; with it set, git writes the temporary index entries as assume-unchanged and diff-files compares nothing",
          failure_scenario: "core.ignoreStat=true in the repository or user config, an edited tracked file in the ride worktree, then merge-cleanup apply: exit 0, remove-worktree done, the edit is lost" }
  cannot_verify:
    - { claim: "the check answers the same on Windows and on Linux file systems",
        closes_with: "TEST-7801 to TEST-7803 green in the CI legs for those platforms" }
    - { claim: "the check answers the same on other git versions (all evidence is from git 2.54.0, Apple)",
        closes_with: "the CI run on the runner's git version" }
  overall: fail
```

security_relevant: false

Reviewer model: claude-opus-5-6. The ride's implementer is recorded as the same model, in a separate context. The dispatch did not predict findings, rate severity or exclude areas.

## Scope

- Spec-frozen range as above, read in the detached checkout at 55a6336c. The only uncommitted tracked change there is two validation lines in `docs/ai/EVENTS.jsonl`.
- `spec-lint --path`: no findings. `spec-amend list --strict`: exit 0; the one amendment is recorded as class measurement.

## BLOCKING B1 - `core.ignoreStat=true` switches the hidden-edit check off

`.aai/scripts/lib/hidden-edits.mjs:24` (the `-c` overrides), effect at lines 57 to 61.

The module rebuilds the marked entries in a temporary index "without flags". It overrides `core.fsmonitor` and `core.splitIndex`, but not `core.ignoreStat`. When that setting is true, `git update-index --index-info` sets the assume-unchanged bit on every entry it writes. `git diff-files` then skips all of them, and `hiddenEdits` returns `{ paths: [] }`.

This is also a setting that creates assume-unchanged flags without anyone running `update-index`: in my probe, `git worktree add` with `core.ignoreStat=true` marked every file `h`, an edit did not appear in `git status`, and a plain `git worktree remove` succeeded.

Failure scenario, run through the real engine on the suite's own fixture: set `core.ignoreStat=true` in the repository, mark `UNRELATED.txt` assume-unchanged, edit it, run `merge-cleanup apply`. Result: `remove-worktree: done`, `Cleanup: complete.`, exit 0, edit gone. Spec-AC-01 requires `worktree_dirty` with the path.

- Repro: `env -u AAI_ROLE bash docs/ai/reviews/repro-silent-loss-ignorestat.sh` exits 1 on this candidate. An optional argument names another checkout to test.
- Fix tried on a disposable clone: add `'-c', 'core.ignoreStat=false'` to the overrides on line 24. The repro then exits 0 with the worktree kept and the file named, and TEST-7801 to TEST-7803 pass.
- The remediation needs a regression arm (for example in TEST-7801) that fails without the override. No existing test or validation probe sets this option.

BLOCKING B1: core.ignoreStat=true disables the hidden-edit check and the worktree is removed with the edit backed-by: repro docs/ai/reviews/repro-silent-loss-ignorestat.sh

## AC walk

- **Spec-AC-01, non-compliant.** With default settings the behaviour is right: TEST-7801, 7802 and 7803 pass, and the check runs in the plan, before the step and as the last check (`merge-cleanup.mjs:1311`, `1082`, `1095`). B1 breaks the unconditional "marked assume-unchanged and differs" clause.
- **Spec-AC-02, compliant.** test_7804 passes. The new condition matches the only branch that deletes a group. My extra probes also held: two hooks leaving one group (the second stays), a user key with value `null`, a `__proto__` key, and a move to a group without a matcher.
- **Spec-AC-03, compliant.** test_7805 passes. A listed entry and a failing `ls-tree` both rethrow; the caller returns false.
- **Spec-AC-04, compliant.** RED logs exist for the three defects and round 1 repeated them on base 3576660f. The profile and suite-map rows exist. Sweep test-20261224-030606 has rc 0: 155 pass, 1 skip (aai-hermes-skills, runtime not prepared). The remediation of B1 changes the code that sweep covered.
- **confirmed-scope, compliant.** Will do (the three fixes with tests): `hidden-edits.mjs`, `merge-hooks-json.mjs`, `pr-sweep.mjs`, `merge-cleanup.mjs`, `PROFILES.yaml`, `suite-map.yaml`, three test files. Behaviour changes: `CHANGELOG.md`, the product doc. Supporting records: the spec, `docs/INDEX.md`, `EVENTS.jsonl`, `decisions.jsonl`.

Tests I ran, all exit 0: TEST-7801, 7802, 7803, 7806, test_7804, test_7805.

Deviations from the frozen spec: B1 only.

## INFO (not gating)

- A marked file that has CRLF in the index under an explicit `text` attribute is reported as differing although nobody edited it. This follows D1 (git's own comparison through the filters) and errs toward keeping the worktree.
- `readAtBase` in `merge-policy.mjs` is out of scope by the spec. I probed it with a missing blob: it throws `base_unavailable`, so it does not share the defect.
- `merge-cleanup.mjs` is exactly at its 1493-line ceiling. The B1 fix does not touch that file.

## Warning dispositions

There are no NON-BLOCKING findings, so no disposition is owed.

## Next steps

1. Remediate B1 with a RED-first regression arm.
2. Re-validate the changed module, then re-review.
