```yaml
review:
  scope: "inline diff of .aai/scripts/aai-update.mjs, tests/skills/lib/aai-update.test.mjs, tests/skills/lib/aai-update-fixtures.mjs, tests/skills/aai-update.Tests.ps1, docs/product/aai-update.md, CHANGELOG.md, intake and frozen spec"
  spec: docs/specs/SPEC-0338-spec-aai-update-ignored-changes.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-update.mjs:345-389 and TEST-001" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/aai-update.mjs:335-342,438-445,591-600 and TEST-002/TEST-003" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/aai-update.mjs:370-377,440-443 and TEST-003" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "The candidate will receive required full CI proof on the PR", closes_with: "ci-full PR label followed by a mode=full check on that head" }
  overall: pass
```

# Review of ignored AAI update evidence

security_relevant: false

The frozen L1 specification and explicit inline scope were read. Every dirty tracked path and both new draft documents belong to this ride. The code review covered the updater, its regression tests, the reference fixture normalization, the PowerShell non-Git control, product documentation and changelog. [The independent validation report](../reports/VALIDATION-20261203T162832Z-aai-update-ignored-changes.md) records the current candidate and executable evidence.

## Spec compliance

- Spec-AC-01 is compliant. The filesystem snapshot compares vendored files independently of Git ignore rules and lists each changed path once. TEST-001 covers added, modified and removed entries. The live anonymous download matched all 28 entries against an independent inventory.
- Spec-AC-02 is compliant. The updater reports a no-op only when the layer snapshot has no changes and Git status outside it succeeds with an empty list. TEST-002 covers the refreshed pin fields and a real revision change. The second live download reported zero changes.
- Spec-AC-03 is compliant. Before- and after-snapshot errors print an unavailable notice while preserving a successful sync exit. TEST-003 and the independent after-snapshot probe cover this failure path.

## Code quality and resolved finding

The first review found that a failed `git status` was converted into an empty list, allowing an unverified `already up to date` message. The remediation retains the unavailable result and prints `Git status outside .aai/: unavailable`. It still reports verified layer changes in the same run. The new TEST-003 control covers both an empty layer and one added layer file while Git exits 128. The PowerShell suite checks a non-Git target. The original failing assertion now passes with the updated output contract. No blocking or non-blocking findings remain.

The focused updater run passed 13 tests. A clean isolated run passed all 137 Node updater tests with zero failures and skips. The PowerShell updater suite passed 18 tests with zero failures and skips. The final anonymous HTTPS probe downloaded public main without GitHub login, reported 28 changed layer files and then a genuine no-op on a second download. These results are recorded in the validation report and its hashed local evidence.

## Cannot verify and merge gate

The PR's pre-merge full-suite CI result does not exist yet. The PR needs the `ci-full` label before a new workflow run on the labeled head, followed by a passing `mode=full` check. The validation report identifies three broader local suite failures that also reproduce on the clean base commit. This review does not treat those baseline failures as introduced by the updater change.
