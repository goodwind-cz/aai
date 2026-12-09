# Code review: promo-target-side-pin

```yaml
review:
  scope: "git diff -- .aai/scripts/lib/release-promotion.mjs tests/skills/lib/aai-release.test.mjs tests/skills/test-aai-release-cut.sh docs/product/release-command-finish.md CHANGELOG.md; plus untracked docs/issues/ISSUE-0144-promo-target-side-pin.md and docs/specs/SPEC-0355-spec-promo-target-side-pin.md (inline, base main 3a2fa0ee)"
  spec: docs/specs/SPEC-0355-spec-promo-target-side-pin.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/release-promotion.mjs:213-215; TEST-6459 (tests/skills/lib/aai-release.test.mjs:1852) rerun rc 0, both promote_submodules on and off" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/lib/release-promotion.mjs:215 (refusal inside step 1, before any push); TEST-6460 rerun rc 0" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "diff touches only the pin check, no lease/push-order/resume line; TEST-6461 rerun rc 0; node --test TEST-645x/646x 10/10 pass" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "docs/product/release-command-finish.md:70; TEST-6462 rerun rc 0" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Behaviour against a live Azure Repos / GitHub remote (fixture uses local bare repositories and a transport stub)",
        closes_with: "one real promotion run with a target-side hotfix pin on a hosted remote" }
    - { claim: "A pin removed from the submodule target between the first read and the step-3 re-read is caught by promotion-pin-unreachable",
        closes_with: "a race test that rewinds the submodule target between step 1 and step 3; the code path (release-promotion.mjs step 3) is unchanged and reads the remote afresh" }
  overall: pass
```

security_relevant: false

## Scope and spec

- Scope: inline paths listed above, worktree `/Users/ales/Projects/aai-worktrees/promo-target-side-pin`, branch `fix/promo-target-side-pin`, base `main` (3a2fa0ee). `git status --porcelain` shows only the scope files plus the ride's generated index and append-only ledgers (docs/INDEX.md, docs/ai/EVENTS.jsonl, docs/ai/decisions.jsonl), which are not reviewed as code.
- Spec: `docs/specs/SPEC-0355-spec-promo-target-side-pin.md` (frozen, ceremony 2). Intake: `docs/issues/ISSUE-0144-promo-target-side-pin.md`.
- No coaching in the dispatch (no expected findings, severities or exclusions).

## AC table walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | `release-promotion.mjs:213-215`: `present && ancestor(pin, heads[target])` is computed first; a pin on the target skips the source check, and `modeFor()` (line 87) then returns `up-to-date`, so no submodule push and no `promotion-pin-unreachable` under `promote_submodules: off`. TEST-6459 asserts exit 0, the `up-to-date master` line, submodule master unchanged, only the workspace master pushed, the workspace target containing the release merge, and the hotfix pin kept in the promoted tree, for both config variants. RED log `docs/ai/tdd/promo-target-side-pin/red-20261209T172842Z.log` shows the pre-change `promotion-pin-off-source` refusal (product RED). |
| Spec-AC-02 | compliant | Refusal condition `!present \|\| (!onTarget && !onSource)` still throws inside step 1, before the push loop. TEST-6460 asserts exit 20, the cause line naming vendor/module, both master refs unchanged, and no master push. Mutation record removes the throw and reddens it. |
| Spec-AC-03 | compliant | Only the pin-check line changed; the lease (`--force-with-lease` on observed), the submodules-first order, step 3 re-read and step 4 read-back are untouched. TEST-6461 runs 6450-6456 and 6458 individually; rerun rc 0. |
| Spec-AC-04 | compliant | Doc line 70 reads "a pin is on neither its submodule's source nor its target branch" and explains the verify-only case. TEST-6462 rerun rc 0; TEST-6457 (cause name) still covered by the release-cut suite in validation. |

TEST-xxx evidence: all four selectors re-run by the reviewer (`env -u AAI_ROLE bash tests/skills/test-aai-release-cut.sh <selector>`, rc 0 each); `node --test --test-name-pattern 'TEST-645|TEST-646' tests/skills/lib/aai-release.test.mjs` reported 10 tests, 10 pass, 0 fail. Mutation records for all four rows exist under `docs/ai/tdd/spec-promo-target-side-pin/` (TEST-6459 record: verdict RED, selector honoured).

Deviations from the frozen spec: none in code. The spec carries a disclosed post-freeze amendment to its closure paragraph (validation round 1 B1), recorded via spec-amend; not a code deviation.

## Findings

No BLOCKING and no NON-BLOCKING findings.

INFO (non-gating):
- `release-promotion.mjs:215`: the refusal hint says "push it to <source> first". For a target-side hotfix pin on a third branch (the TEST-6460 case), pushing it to the submodule target would also unblock the run. Pushing to source is a correct remediation (the pin is then promoted by merge), so no failure scenario; wording only.
- Logic check of the boolean: refuse iff pin absent, or present and on neither head. Pin on both heads, on target only, or on source only all pass the check, matching the spec's edge-case list.

## cannot_verify

1. Live hosted-remote round trip (Azure/GitHub): the fixture uses local bare repositories and the existing transport stub. Closes with one real promotion run with a target-side hotfix pin.
2. Concurrent removal of the pin from the submodule target between step 1 and step 3: relies on the unchanged step-3 re-read (`promotion-pin-unreachable`); no race test. Closes with a race fixture.

## Warning dispositions (H6)

None needed: no NON-BLOCKING findings.

## Next steps

Review PASS on both verdicts. Proceed to the PR ceremony (stage this report with the scope).
