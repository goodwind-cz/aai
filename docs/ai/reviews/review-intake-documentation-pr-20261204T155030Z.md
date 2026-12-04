```yaml
review:
  scope: fccfefea2b6a40806438c015e1f239a9e89bf8e6..c4ce9a6a23fc67491bf0055ba065754f7c16ac0e
  spec: docs/specs/SPEC-0344-spec-intake-documentation-pr.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/SKILL_INTAKE.prompt.md:39; TEST-001" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:127; TEST-002" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:178; TEST-003" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:243; TEST-004" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:129; TEST-005 and TEST-005b..005e" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:106; TEST-006" }
      - { ac: Spec-AC-07, call: non-compliant, citation: "TEST-007 at tests/skills/lib/intake-doc-pr.test.mjs:224 does not exercise before-push or directed-merge gitlink refusal promised by the frozen Test Plan" }
      - { ac: Spec-AC-08, call: non-compliant, citation: "TEST-009 at tests/skills/lib/intake-doc-pr.test.mjs:289 changes the expected SHA, not the fetched PR head promised by the frozen Test Plan" }
      - { ac: Spec-AC-09, call: non-compliant, citation: "TEST-010 at tests/skills/lib/intake-doc-pr.test.mjs:305 does not run its documented CI command on a gitlink candidate or assert zero policy writes" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "A GitHub required check or Azure build policy is installed and blocks hosted merges", closes_with: "Repository-owner policy read-back and a rejected hosted merge on a gitlink PR" }
    - { claim: "Live GitHub and Azure Repos behavior matches the simulated host clients", closes_with: "Authenticated end-to-end runs on both provider test repositories" }
  overall: fail
```

security_relevant: true

# Code review: intake documentation PR

## Scope and evidence

Reviewed exactly `fccfefea2b6a40806438c015e1f239a9e89bf8e6..c4ce9a6a23fc67491bf0055ba065754f7c16ac0e` in `/private/tmp/aai-intake-pr-validation-finalfix.p9981x7x/repo`. The committed changed-path list matches `/private/tmp/aai-intake-pr-proof-finalfix-paths.txt`; `git diff --check` exited 0. The proof checkout's separate unstaged `docs/ai/EVENTS.jsonl` modification is outside this immutable range. The frozen spec is `docs/specs/SPEC-0344-spec-intake-documentation-pr.md`. The checked validation report is `docs/ai/reports/VALIDATION-20261204-150449-intake-documentation-pr.md`; its full framework run exited 0 with 146 passes and 2 environment skips. I also read `/private/tmp/aai-intake-doc-ci-contract.log`, which independently exercised a valid guard result (exit 0) and a mode-160000 candidate (exit 3) in disposable Git.

## Acceptance criteria

| AC | Call | Evidence and gap |
| --- | --- | --- |
| Spec-AC-01 | compliant | Local intake prompt retains offline default; TEST-001 and ordinary intake suite passed. |
| Spec-AC-02 | compliant | Submit fetches main and uses a detached worktree; TEST-002 compares author HEAD, index, tracked and untracked bytes. |
| Spec-AC-03 | compliant | The selected draft goes through the installed allocator and available tracked companions; TEST-003 passed. |
| Spec-AC-04 | compliant | Prepared branch and confirmed open PR target main, with draft status; TEST-004 passed. |
| Spec-AC-05 | compliant | Prepared/create receipts and read-back guard against duplicate publication; TEST-005 and independent retry cases passed. |
| Spec-AC-06 | compliant | Platform adapter chooses GitHub or Azure and rejects unknown/unavailable hosts; TEST-006 passed. |
| Spec-AC-07 | non-compliant | The production guard checks raw gitlink modes and is called before push and in directed merge. The frozen TEST-007 additionally requires an integrated before-fake-push gitlink refusal, including an otherwise allowed companion path. Its checked-in body calls only the standalone guard (`tests/skills/lib/intake-doc-pr.test.mjs:224-240`). |
| Spec-AC-08 | non-compliant | The production merge preflight fetches current main/head. Frozen TEST-009 requires swapping the fetched PR head after validation; the checked-in case passes a wrong `--expect-head` while the provider and remote head remain unchanged (`tests/skills/lib/intake-doc-pr.test.mjs:289-291`). |
| Spec-AC-09 | non-compliant | The product documentation gives the CI command and both required-policy instructions. Frozen TEST-010 requires executing that command on valid and gitlink commits and checking zero policy writes. The checked-in case only matches prose and checks one valid commit (`tests/skills/lib/intake-doc-pr.test.mjs:305-313`). The separate disposable proof confirms current behavior but does not make the promised regression test part of the suite. |

The focused suite labels its profile smoke check TEST-011 and its wiring check TEST-012, while the frozen plan assigns those IDs to the prompt-diet and layer-profile companions. Both named companion suites passed, so this is a traceability mismatch rather than another missing behavior check.

## Code quality

No production defect was found in the immutable diff. In particular, `.aai/scripts/lib/intake-doc.mjs:41-76` inspects both raw Git modes and validates the draft, and `:85-103` binds directed merge to fetched base/head commits. The test-plan gaps above determine the spec verdict; there are no separate code-quality warnings to disposition.

## Cannot verify

- Hosted required-check enforcement is an external repository-owner configuration step. Close with a policy read-back and a rejected hosted merge on a gitlink PR.
- GitHub and Azure Repos were simulated. Close with authenticated end-to-end runs on provider test repositories.

## Next step

Add the three frozen integration scenarios to the checked-in focused suite, rerun it, and request a fresh independent review. The separate CI guard proof can be reused as a fixture pattern. No production files or STATE were edited by this review.
