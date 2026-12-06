```yaml
review:
  scope: 1ee8c4525f40847119c3b8b54abbef5415af3c20..de851f91865c432d23980bd6797b203b70b6d607
  spec: docs/specs/SPEC-0347-spec-live-index-status.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-6410/6411; prior validation report" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-6412; prior validation report" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-6413; prior validation report" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-6414; prior validation report" }
      - { ac: Spec-AC-05, call: compliant, citation: "tests/skills/live-project-control.test.mjs:847-883; TEST-6415 host green" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-6411/6416; prior validation report" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-overview.sh, line: 863, issue: "Carried P3 assurance gap: TEST-6416 obtains its close-date baseline from current HEAD", failure_scenario: "A future overview edit could remove closed_on from both executions and leave null-equals-null green; current value was independently checked as 2026-11-01." }
  cannot_verify:
    - { claim: "The new executable fixture compiles and TEST-6415 passes on native Windows at the new branch head", closes_with: "A successful native Windows CI run whose head SHA equals the pushed remediation commit" }
  overall: pass
```

security_relevant: false

# PR 631 Windows fixture re-review

## Scope and preflight

Reviewed the explicit `1ee8c4525f40847119c3b8b54abbef5415af3c20..de851f91865c432d23980bd6797b203b70b6d607` commit range. The detached proof checkout was clean before this report. Publication `STATE.yaml` records an archived, closed `live-index-status` scope with inline review and the prior PASS report. The range changes only `tests/skills/live-project-control.test.mjs`. Read the numbered frozen spec, prior report, native Windows failure log and targeted host green log. The dispatch did not coach a finding or exclude paths.

## Spec compliance

| Criterion | Call | Evidence |
|---|---|---|
| Spec-AC-01 | compliant | No producer or consumer change in this range. Prior TEST-6410/6411 and validation path-set evidence still apply. |
| Spec-AC-02 | compliant | No placement/runtime change. Prior TEST-6412 and validation still apply. |
| Spec-AC-03 | compliant | No draft lifecycle change. Prior TEST-6413 and validation still apply. |
| Spec-AC-04 | compliant | No index health or fallback change. Prior TEST-6414 and validation still apply. |
| Spec-AC-05 | compliant | The Windows-only TEST-6415 fixture now creates `gh.exe` through PowerShell `Add-Type` at `live-project-control.test.mjs:847-866`. The real route still exercises OPEN then MERGED refresh, preserves Drafts membership and checks both `gh` calls resolve to the selected checkout at lines 871-883. The prior native Windows run failed at the first PR refresh because its `.cmd` fixture returned status 4; the host rerun passes TEST-6415 and all 21 targeted dashboard, PR and update tests. Native Windows green on the new head remains an explicit verification gap below. |
| Spec-AC-06 | compliant | No overview change. Prior TEST-6411/6416 and validation still apply. |

The named TEST-6410 through TEST-6416 cases remain present. The host rerun reports 21 pass, zero fail. The earlier exact-head validation and real-data proof are unaffected by this test-only range.

## Code quality and warning disposition

No blocking defect found. The fixture invokes `powershell.exe` with an argument array, writes a fixed local C# program, and creates a native executable where the dashboard server's `PATH` finds `gh`. This addresses the Windows failure without changing the product or weakening the route assertion. `git diff --check` passes.

The previous report's P3 assurance warning for TEST-6416 remains open and unchanged. `tests/skills/test-aai-overview.sh:863-866` compares close dates with a current-HEAD baseline, which could miss a future all-null regression. The prior independent validation asserted the literal expected date, so this is not a current functional failure.

accepted residual: The current close-date value is independently verified; strengthen TEST-6416 with a literal expected date during a later test-maintenance pass. This P3 assurance gap has no observed bite and leaves no false current record.

## Cannot verify

Native Windows success for the new compiled fixture is pending. The prior Windows log proves the old `.cmd` failure, and the host rerun proves no local regression. A green native Windows CI job on the pushed remediation SHA closes this gap. It is not represented as an already passed check.

## Next step

Both review verdicts pass, with the carried P3 accepted residual. Stage this report with the remediation commit, then check the native Windows CI conclusion on the exact new head before claiming cross-platform green.
