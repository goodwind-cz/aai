```yaml
review:
  scope: "1f3975da8db00bdd1a8db45878461944dc05cf4b..72e109c0c5ae735d997f36088ec15b6a875f0de4"
  spec: docs/specs/SPEC-0342-spec-release-azure-remote-finish.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-5401; tests/skills/lib/aai-release.test.mjs:1127-1143" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-5402; .aai/scripts/release-finish.mjs:143-150,251-256,798-819; .aai/scripts/lib/platform-adapter.mjs:276-375" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-5403; .aai/scripts/lib/release-submodule-pins.mjs:14-90" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-5404; tests/skills/lib/aai-release.test.mjs:1227-1247" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-5405; .aai/scripts/release-finish.mjs:601-657" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/test-aai-release-cut.sh:950-955; validation run test-20261204-045825" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Live Azure DevOps CLI and PR Update API response, policy, and authorization behavior", closes_with: "A disposable authorized Azure project round trip with a policy denial, successful completion, and remote annotated-tag read-back" }
    - { claim: "Native Windows cmd.exe and PowerShell 5.1 execution of the Azure release", closes_with: "A native Windows run with a spaced or Unicode project/repository name and a valid plus-sign branch" }
  overall: pass
```

# Code review, round 3 — Azure remote release finish

security_relevant: true

## Scope

Reviewed the frozen spec, intake, full committed 24-file diff from `1f3975da8db00bdd1a8db45878461944dc05cf4b` to detached proof `72e109c0c5ae735d997f36088ec15b6a875f0de4`, and the final independent validation report. The proof checkout's only uncommitted file was an event-ledger append, outside this explicit committed-diff scope. The publication checkout's adapter, finish, test, and spec bytes match the proof checkout. No implementation file or STATE field was changed by this review.

## Spec compliance

| AC | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | Compliant | TEST-5401 invokes the Node CLI, inspects the Azure plan, and checks checkout, remote refs, journal absence, and zero `gh` calls (`tests/skills/lib/aai-release.test.mjs:1127-1143`). |
| Spec-AC-02 | Compliant | Exact source/target/head/repository binding and policy-respecting squash completion occur in `release-finish.mjs:251-256,798-819` and `platform-adapter.mjs:313-375`. B-01's effective fetch **and** push URL guard at `release-finish.mjs:143-150` rejects an identical rewrite to an unrelated writable peer before mutation; TEST-5402 asserts this at `aai-release.test.mjs:1180-1198`. B-02's Windows name fallback binds one repository and project UUID from an organization-scoped read-only listing, and unsafe branch text stays outside `cmd.exe` arguments while exact filtering continues across pages (`platform-adapter.mjs:276-375`; `aai-release.test.mjs:1313-1351`). |
| Spec-AC-03 | Compliant | The helper reads gitlinks from the immutable merge tree, resolves path URLs through Git and checks fresh remotes recursively (`release-submodule-pins.mjs:14-90`); TEST-5403 passes. |
| Spec-AC-04 | Compliant | TEST-5404 exercises unavailable, unconfigured, and nested pins and asserts no local or remote tag (`aai-release.test.mjs:1227-1247`). Failure diagnostics name the path and revision without the remote URL (`release-submodule-pins.mjs:66-82`). |
| Spec-AC-05 | Compliant | A tag is created only after the pin gate, pushed with an absent-ref lease, checked as an annotated object with rolled notes, and verified at the approved merge SHA. Matching published tags resume and conflicting ones refuse (`release-finish.mjs:601-657`; TEST-5405). |
| Spec-AC-06 | Compliant | The existing GitHub, unsupported-host, and local-only release cases ran in the independent full suite. |

TEST-5401 through TEST-5405 exist as named Node tests and passed in the full suite. TEST-5406 is the specified Bash suite-level label; its required `test-aai-release-cut.sh` suite ran, although the literal ID is absent from that file. This is a label discrepancy, not missing behavioral evidence. The frozen spec's AC rows still say `planned`; the open-doc close ceremony must reconcile their status and evidence. No behavioral deviation from the frozen spec was found.

## Code quality

No open BLOCKING or NON-BLOCKING finding. The two earlier blocking findings were independently checked against the exact candidate. The focused review command `AAI_ROLE=subagent bash .aai/scripts/aai-run-tests.sh node --test --test-name-pattern 'TEST-5402|B-02' tests/skills/lib/aai-release.test.mjs` exited 0 with four passes, zero failures and zero skips. `git diff --check` over the committed scope and `node --check` for the modified adapter, finish, and new pin helper also exited 0. The independent full-suite run `test-20261204-045825` exited 0 with 146 passes and one optional Hermes skip. The focused test wrapper reported an unrelated temporary live-status index residue note; it did not alter the candidate or test result.

## Cannot verify

The host fixture proves request shape, exact-head and policy flags, local Git effects, and recovery. It does not prove a live Azure service's CLI/API response, policy enforcement, or authorization. A disposable authorized project round trip with both policy denial and successful completion, followed by remote tag read-back, would close this gap. The `hostPlatform=win32` fixture checks launcher arguments and adapter behavior, but native `cmd.exe` and PowerShell 5.1 have not executed this Azure release flow; a native Windows run with names containing spaces or Unicode and a plus-sign branch would close that gap. These are explicit residual evidence boundaries, not findings under the frozen spec's fixture-based test plan.

## Disposition

Both verdicts pass. No warning requires a follow-up disposition. Proceed with the PR ceremony after the orchestrator records the review verdict and reconciles the open spec's AC rows.
