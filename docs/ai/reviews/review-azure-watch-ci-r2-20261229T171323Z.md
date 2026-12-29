# Code review round 2: azure-watch-ci

```yaml
review:
  scope: git diff ba91bb20..cfa316d6 -- .aai tests docs/specs (uncommitted document edits excluded)
  spec: docs/specs/SPEC-0421-spec-azure-watch-ci.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "azure-checks.mjs:132-139 (posted notApplicable under a policy now waits); TEST-9881 new loop over queued, rejected, approved" }
      - { ac: Spec-AC-03, call: compliant, citation: "azure-checks.mjs:96-97 (a running build counts only through builtFrom); TEST-9884 new cases" }
      - { ac: Spec-AC-04, call: compliant, citation: "azure-checks.mjs:96-104; TEST-9884: previous-push running build gives exit 3 (blocking) or skipped (optional) without waiting the deadline; running build of this push or of unknown commit still pending" }
      - { ac: Spec-AC-02, Spec-AC-05, Spec-AC-06, Spec-AC-07, Spec-AC-08: unchanged, call: compliant, citation: "no change in the delta; platform-adapter and current-head-ci suites rc=0" }
      - { ac: confirmed-scope, call: compliant, citation: "delta paths: azure-checks.mjs, azure-watch-ci.test.mjs (Will do 1) and the spec rename/number/status/hash (ceremony)" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/azure-checks.mjs, line: 74, issue: "a running manual or draft build of a sha-valued source version now goes through builtFrom, which reads the commit; a failed read of that commit is a thrown exit 3 where the old code answered pending", failure_scenario: "an in-progress build whose merge commit the host cannot return yet makes the whole poll exit 3 instead of waiting. Fails closed, and only for manual-queue pipelines and drafts, so accepted residual (P3)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/azure-checks.mjs, line: 138, issue: "a policy that is approved (or rejected) while the posted status says notApplicable now waits until the deadline", failure_scenario: "a service that posts notApplicable for a status policy that stays approved ends in exit 3 after the full wait. This is the intended reading of D2 (only the policy says it does not apply) and now has a test, but the cost is named in no doc" }
  cannot_verify:
    - { claim: "a running build of a manual-queue pipeline reports sourceVersion as a merge commit on a real Azure project", closes_with: "a real PR build in progress; if it reports an empty or branch commit the guard falls back to pending (waits), which TEST-9884 covers with ''" }
    - { claim: "real services post notApplicable under a status policy in the way the spec assumes", closes_with: "live run (fu-azure-live-proof-on-adoption)" }
    - { claim: "the full sweep and the mutation gate after the delta", closes_with: "orchestrator's close-time sweep; not run here" }
  overall: pass
```

security_relevant: false

## What changed and how it was checked

- Build check: the early "a build that is not completed is pending" return now applies unless the pipeline is manual or the pull request is a draft and the build has a valid source version. In that case the build is tested for the current head: a running build of this push still waits, a running build of an older push yields unverified (blocking) or skipping (optional). Traced all branches; a notStarted build with an empty source version still waits.
- Status check: the two special-case ifs became one rule, `agree = bucket === (policy approved ? pass : fail)`. Equivalence checked for every old input: pass with approved, fail with not approved unchanged (so queued or running with a failed status still fails, per D2); pass with not approved and fail with approved still wait; the only changed input is posted skipping, which now waits.
- Spec: renamed to SPEC-0421, number and status set, hash restamped; body change is the Links split, recorded as a measurement amendment in decisions.jsonl.
- The previous round's warnings are untouched by this delta and keep their dispositions.

## Warning dispositions (recommended)

1. Commit read failure on a running build: accepted residual (P3), fail-closed, narrow.
2. notApplicable posted under an approved policy waits: remediate in tree by one line in the product doc "CI watch on Azure DevOps" section, or accepted residual.

## Commands (checkout cfa316d6)

- `env -u AAI_ROLE bash tests/skills/test-aai-platform-adapter.sh` rc=0 (runs the azure-watch-ci cases)
- `env -u AAI_ROLE bash tests/skills/test-aai-current-head-ci.sh` rc=0
- A direct `node --test` of the case file was started and stopped by me after the 3 minute mark (killed, rc 144); it is not evidence.
