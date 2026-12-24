# Code review - silent-loss-in-cleanup-hooks-and-sweep - round 2 (full)

```yaml
review:
  scope: 3576660f3662180b353588f473f9ecede053eca2..cafc3d8ca68e843ccbe67dbff3253f4efb234014
  spec: docs/specs/SPEC-0400-spec-silent-loss-in-cleanup-hooks-and-sweep.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/hidden-edits.mjs:24-66; .aai/scripts/merge-cleanup.mjs:829, 1082, 1095, 1311; TEST-7801, TEST-7802, TEST-7803" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/lib/merge-hooks-json.mjs:301-303; test_7804" }
      - { ac: Spec-AC-03, call: compliant,
          citation: ".aai/scripts/lib/pr-sweep.mjs:198-207; test_7805" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "RED logs 7801..7805 and 7801-ignorestat; TEST-7806; sweep test-20261224-042034 rc 0 on cafc3d8c" }
      - { ac: confirmed-scope, call: compliant,
          citation: "18 changed paths mapped below" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "the check answers the same on Windows and on Linux file systems",
        closes_with: "TEST-7801 to TEST-7803 green in the CI legs for those platforms" }
    - { claim: "the check answers the same on other git versions (all evidence is from git 2.54.0, Apple)",
        closes_with: "the CI run on the runner's git version" }
  overall: pass
```

security_relevant: false

Reviewer model: claude-opus-5-6, the same reviewer context as round 1. The ride's implementer is recorded as the same model, in a separate context. The dispatch did not predict findings, rate severity or exclude areas.

## Scope

The full range was reviewed again, not only the change since round 1. The checkout is at cafc3d8c; its only uncommitted change is two validation lines in `docs/ai/EVENTS.jsonl`. Since 55a6336c the product change is one line in `hidden-edits.mjs`; the rest is the new test arm, the amended Test Plan row, the round 1 review files and ledger lines.

## Round 1 finding

**B1 (core.ignoreStat disabled the hidden-edit check): closed.**

- `hidden-edits.mjs:24` now passes `-c core.ignoreStat=false` on every git call of the module.
- `docs/ai/reviews/repro-silent-loss-ignorestat.sh` exits 0: the engine keeps the worktree and the edit.
- The regression arm `ignorestat` in TEST-7801 has a RED log. I removed the override in a disposable clone and TEST-7801 failed (exit 1).
- The override also holds when the setting comes from the user config, the worktree config or `GIT_CONFIG_COUNT` variables. With the setting on and no edit, nothing is reported.

## AC walk

- **Spec-AC-01, compliant.** The check runs in the plan, before the step and as the last check. I probed it for other settings that could blind it: `feature.manyFiles`, `index.version`, `index.skipHash`, `core.splitIndex`, `core.untrackedCache`, `core.checkStat`, `core.ignoreCase`, `core.symlinks`, `core.fileMode`, `core.fsmonitor`, `core.fsyncMethod` and `diff.ignoreSubmodules`. The edited files were named in each case. A file truncated to empty with an epoch timestamp and an empty file that grew are also named. The real index bytes stay unchanged.
- **Spec-AC-02, compliant.** Code unchanged since round 1; test_7804 passes.
- **Spec-AC-03, compliant.** Code unchanged since round 1; test_7805 passes.
- **Spec-AC-04, compliant.** The three defects have RED and GREEN logs, the wiring test passes, and the full sweep on this exact head has rc 0 (155 pass, 1 skip: aai-hermes-skills, runtime not prepared).
- **confirmed-scope, compliant.** Will do: `hidden-edits.mjs`, `merge-hooks-json.mjs`, `pr-sweep.mjs`, `merge-cleanup.mjs`, `PROFILES.yaml`, `suite-map.yaml`, three test files. Behaviour changes: `CHANGELOG.md`, the product doc. Supporting records: the spec, `docs/INDEX.md`, `EVENTS.jsonl`, `decisions.jsonl`, `test-runs.jsonl`, the round 1 report and its repro.

Tests I ran, all exit 0: TEST-7801, 7802, 7803, 7806, test_7804, test_7805. `spec-lint` is clean and `spec-amend list --strict` exits 0. The three ledgers keep the base as an exact byte prefix.

Deviations from the frozen spec: none. The Test Plan row of TEST-7801 was amended to name the new arm; the amendment is recorded as class measurement and no AC text changed.

## INFO (not gating)

- The mutation record for TEST-7801 does not cover the `ignorestat` arm. The RED log and the mutation above show that the arm bites.
- A marked file that has CRLF in the index under an explicit `text` attribute is reported although nobody edited it. This follows D1 and keeps the worktree.

## Warning dispositions

There are no NON-BLOCKING findings, so no disposition is owed.

## Next steps

Proceed to the PR step. The CI legs close the two cannot_verify entries.
