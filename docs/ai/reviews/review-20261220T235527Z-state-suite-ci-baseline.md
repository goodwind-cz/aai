# Code review: isolated aai-state CI baseline

```yaml
review:
  scope: "06acd6a3..fd87215d18d45de2c024333da506ffa07b0632df plus the working-tree RFC-0017 phase 0 evidence and scope documents"
  spec: docs/specs/SPEC-0395-spec-state-suite-ci-baseline.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "tests/skills/test-framework.sh:1295 | TEST-001 selected isolated PASS" }
      - { ac: Spec-AC-02, call: compliant, citation: "tests/skills/test-aai-suite-isolation.sh:2922 | TEST-002 shared runner isolation and seeded marker" }
      - { ac: Spec-AC-03, call: compliant, citation: "docs/rfc/RFC-0017-smaller-node-core-and-faster-feedback.md:303 | TEST-003 hosted shard 1, aai-state PASS 57.0 s" }
      - { ac: confirmed-scope, call: compliant, citation: "Isolated test setup and regression, RFC phase 0 measurement, and ride bookkeeping" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Hosted runner friendly name independently of the supplied job metadata", closes_with: "Retained GitHub Actions job metadata with runner_name" }
    - { claim: "Other hosted shards or performance over multiple runs", closes_with: "Separate complete shard results or a repeated calibration study" }
  overall: pass
```

security_relevant: true

## Evidence

- TEST-001: the selected fresh-checkout framework log reports isolated `aai-state PASS (46.0s)`. Before the change the absent-state log ends at the guarded-path probe with a missing-state skip. The shared `suite_execute` function only calls canonical `check-state.mjs --repair` and its validation command in the named suite's disposable checkout. A seeded path, symlinked path component, missing Node, or degraded checkout bypasses initialization. Setup failure remains a suite failure.
- TEST-002: the concurrent fixture requires `aai-state` to see the initialized file and its neighbor to see no file. The second fixture arm checks the caller marker from inside the isolated suite and also checks the source marker, so reinitialization with tester-default content would fail. Both arms passed in the retained focused fixture log. Bash syntax and `git diff --check` passed.
- TEST-003: `/workspace/scratch/aai-state-ci-hosted-shard-1.log` verifies checkout `fd87215d18d45de2c024333da506ffa07b0632df` at lines 217 and 235–236, hosted image `ubuntu-26.04` at line 17, evidence reuse off at line 428, `aai-state PASS (57.0s)` at line 434, and 39/39 successful isolated suite runs at lines 476–478. [Source job](https://github.com/goodwind-cz/aai/actions/runs/50696548219/job/156435695033)
- RFC-0017 updates phase 0 and preserves the rest of the rollout. It distinguishes the historically skipped run from the new success and leaves 512 as a fallback scheduling weight. The older sample note in `tests/skills/suite-weights.tsv:238` describes the scheduling sample's historical corpus. This single hosted observation is evidence for phase 0 and a future scheduling calibration input.
- The prior isolation and missing-Node findings are remediated. The confirmed implementation affects test setup only. The scope also includes the observed RFC update and ordinary generated closeout documents.

## Follow-up review

Spec compliance and code quality passed for the two test files updated after the first PR run. TEST-2716 and TEST-2825 reproduced the hosted Node 22 failures before the fix. TEST-2623 also reproduced the old expectation in a disposable checkout. All three targeted cases passed with the updated expectation. TEST-2716 now requires a hosted job link and a timed state-suite PASS. The other phase and umbrella checks remain in place. [Initial Node 22 failure](https://github.com/goodwind-cz/aai/actions/runs/50697919264/job/156440265637)
