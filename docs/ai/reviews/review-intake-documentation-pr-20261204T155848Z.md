```yaml
review:
  scope: fccfefea2b6a40806438c015e1f239a9e89bf8e6..773e1a50b29b3047473f286e082ff565fa84fc9c
  spec: docs/specs/SPEC-0344-spec-intake-documentation-pr.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/SKILL_INTAKE.prompt.md:39; TEST-001; prior checked full-intake suite" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:127,170; TEST-002" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:178-208; TEST-003; TEST-012 companion" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:220-259; TEST-004" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:40-67,129-165,220-259; TEST-005 and TEST-005b..005e" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:106-126; TEST-006" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/lib/intake-doc.mjs:41-76; tests/skills/lib/intake-doc-pr.test.mjs:249-312; TEST-007 and TEST-008" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/scripts/lib/intake-doc.mjs:85-103; tests/skills/lib/intake-doc-pr.test.mjs:326-374; TEST-009" }
      - { ac: Spec-AC-09, call: compliant, citation: "docs/product/intake-documentation-pr.md:34-44; tests/skills/lib/intake-doc-pr.test.mjs:375-405; TEST-010" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "A required GitHub check or Azure build validation policy is installed and blocks hosted merges", closes_with: "Repository-owner policy read-back and a rejected hosted merge on a gitlink PR" }
    - { claim: "Live GitHub and Azure Repos behavior matches the simulated host clients", closes_with: "Authenticated end-to-end runs in provider test repositories" }
  overall: pass
```

security_relevant: true

# Code review: intake documentation PR

## Scope and preflight

Reviewed the committed range `fccfefea2b6a40806438c015e1f239a9e89bf8e6..773e1a50b29b3047473f286e082ff565fa84fc9c` in `/private/tmp/aai-intake-pr-validation-r3.6u1fevtw/repo` against the frozen `docs/specs/SPEC-0344-spec-intake-documentation-pr.md`. The proof HEAD is the named candidate and its worktree is clean. `git diff --name-only` matches `/private/tmp/aai-intake-pr-proof-r3-paths.txt`; `git diff --check` exits 0. No STATE file exists in the detached proof, so the caller's explicit immutable range establishes the single review scope. The prior review's security marker was true and remains sticky here.

The exact-head focused run at `/private/tmp/aai-intake-pr-r3-exact-focused.log` exited 0 with 17 tests passed, zero failed or skipped. The earlier checked validation report is `docs/ai/reports/VALIDATION-20261204-150449-intake-documentation-pr.md` (146 framework passes, two environment skips) on prior proof `c4ce9a6a23fc67491bf0055ba065754f7c16ac0e`. An independent file comparison found the candidate's production files byte identical to that proof; the substantive test delta is `tests/skills/lib/intake-doc-pr.test.mjs`. The remediation's five disposable negative controls each caused the intended test failure, recorded in `docs/ai/validation/intake-documentation-pr/remediation-negative-controls.json` and corresponding logs.

## Spec compliance

| AC | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | compliant | Ordinary intake remains local in `.aai/SKILL_INTAKE.prompt.md:39`; TEST-001 passed on the exact candidate and the unchanged ordinary intake suite passed in the prior checked validation. |
| Spec-AC-02 | compliant | Submit fetches main and adds a detached worktree at that commit (`.aai/scripts/intake-doc-submit.mjs:127,170`); TEST-002 checks author HEAD, index, tracked and untracked bytes. |
| Spec-AC-03 | compliant | Only the selected draft is allocated; installed helpers update available tracked companions (`.aai/scripts/intake-doc-submit.mjs:178-208`); TEST-003 and the profile companion passed. |
| Spec-AC-04 | compliant | The prepared branch is pushed and a read confirms one open PR on main; the numbered intake stays draft (`.aai/scripts/intake-doc-submit.mjs:220-259`); TEST-004 passed. |
| Spec-AC-05 | compliant | Recovery matches repository, branch, head, base and intake identity and withholds uncertain duplicate creates (`.aai/scripts/intake-doc-submit.mjs:40-67,129-165,220-259`); TEST-005 and TEST-005b..005e passed. |
| Spec-AC-06 | compliant | Existing platform resolution and adapters choose GitHub or Azure and refuse unsupported or unavailable hosts (`.aai/scripts/intake-doc-submit.mjs:106-126`); TEST-006 passed. |
| Spec-AC-07 | compliant | Raw Git mode inspection rejects gitlinks, exact path/status guard rejects other changes (`.aai/scripts/lib/intake-doc.mjs:41-76`); TEST-007 now checks add, delete and retarget on an otherwise allowed companion before fake push and directed merge (`tests/skills/lib/intake-doc-pr.test.mjs:249-287`). TEST-008 checks scope and draft status. |
| Spec-AC-08 | compliant | Merge preflight fetches current main and the PR branch and compares the fetched head with provider and expected heads (`.aai/scripts/lib/intake-doc.mjs:85-103`); TEST-009 now swaps the actual remote branch after validation and confirms the fetch/refusal before READY or host writes (`tests/skills/lib/intake-doc-pr.test.mjs:353-374`). |
| Spec-AC-09 | compliant | Product docs supply the standalone CI command and require the GitHub/Azure check (`docs/product/intake-documentation-pr.md:34-44`); TEST-010 executes that command on valid and gitlink commits and checks no host or policy write (`tests/skills/lib/intake-doc-pr.test.mjs:375-405`). |

The frozen TEST-011 prompt-diet and TEST-012 profile companions passed in the checked prior framework run; their source files are unchanged in the candidate. The focused suite labels its profile smoke `TEST-012 companion`, matching the frozen plan. No frozen-spec deviation remains in this range.

## Code quality

No blocking or non-blocking defect found. The prior three failures concerned missing checked-in cross-boundary test evidence. The new cases exercise production entrypoints and the intended failure paths. There are no warnings requiring disposition.

## Cannot verify

- Hosted browser merge protection depends on a required check or Azure build policy installed by the repository owner. Close with policy read-back and a rejected hosted merge on a gitlink PR.
- GitHub and Azure Repos clients were simulated with local Git transport. Close with authenticated end-to-end runs in provider test repositories.

## Next step

The dual verdict is PASS. The orchestrator can record this review and continue the existing PR workflow, while retaining the two external verification limits above.
