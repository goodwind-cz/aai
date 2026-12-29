# Code review: win-test-run-kills-foreign-process

```yaml
review:
  scope: "git diff origin/main...HEAD (head 2ec8dca1)"
  spec: docs/specs/SPEC-DRAFT-spec-win-test-run-kills-foreign-process.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-run-tests.sh:891-912 (winpid or return 1; taskkill only on a returned pid); TEST-9951 test_029 passes (one call on mapped pid for timeout, none and rc 3 for ended command)" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/aai-run-tests.sh:906-911 (kill -KILL fallback only); TEST-9952 test_031 passes (no call, leader dead, rc 124)" }
      - { ac: Spec-AC-03, call: cannot-verify, citation: ".github/workflows/ps1-quality.yml:404-408, 603-628, 803-827 wire the logging taskkill and both count checks; TEST-9953 test_043 is static only; real behaviour needs a windows-latest run" }
      - { ac: Spec-AC-04, call: compliant, citation: ".github/workflows/ps1-quality.yml:465, 681, 887 (timeout-minutes 5), :943-955 (180 s bounded wait naming the child, process list); TEST-9954 test_044 passes" }
      - { ac: Spec-AC-05, call: compliant, citation: "docs/product/windows-test-wrapper.md:52-57, CHANGELOG.md:33-38; TEST-9955 test_045 passes" }
      - { ac: confirmed-scope, call: compliant, citation: "every path maps to Will do 1-3 or its ceremony (INDEX.md, EVENTS.jsonl, decisions.jsonl are lifecycle/ledger companions); no unannounced extra" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-run-tests.sh, line: 910, issue: "after a timeout kill the later always-reap call reaches aai_msys_tree_kill again with no winpid and falls to kill -KILL on an already-reaped MSYS pid", failure_scenario: "if MSYS reused that pid for an unrelated MSYS process within the grace window, it is killed; confined to MSYS, never a Windows system process, and the same exposure existed before" }
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-DRAFT-spec-win-test-run-kills-foreign-process.md, line: 98, issue: "AC table Status is planned, Evidence is a dash and Test Plan Status is pending although tests exist and pass", failure_scenario: "close ceremony or docs audit reads the spec as undelivered until the rows are set terminal" }
    # no BLOCKING findings
  cannot_verify:
    - { claim: "the logging taskkill stub (sh script found through the Windows Path) is resolved by Git Bash and reaches the real taskkill.exe via exec of a backslash SYSTEMROOT path", closes_with: "a green ps1-quality run on windows-latest showing taskkill calls: success=0 timeout=1 in both smoke steps" }
    - { claim: "on real Windows /proc/<pid>/winpid is gone after wait, so the post-run reap makes no call", closes_with: "same CI run; plus the old-wrapper red run named in the spec Verification" }
    - { claim: "the 5-minute step limit and the bounded doctored-child wait fire on a real hang", closes_with: "a deliberate hang on the branch workflow" }
    - { claim: "the root-cause evidence table (runs 52593702803, 52595205180, 52606048760)", closes_with: "the run logs; not inspected here" }
  overall: pass
```

security_relevant: false

## Scope and spec

Diff `origin/main...HEAD` against the spec above and ISSUE-0186. No coaching in the dispatch.

## Evidence

Run under `env -u AAI_ROLE`: `tests/skills/test-aai-win-fallback.sh` and `test-aai-win-fallback-corpus.sh` both pass, including test_029, 031, 043, 044, 045. `bash -n` on the wrapper is clean. `spec-amend list --strict` exits 0; the contract amendment of the earlier spec is filed unsigned with tracking follow-up `fu-amend-ci-windows-leg-waits-and-e03229` (additive-with-disclosure), which the owner may accept.

The fix is correct at the cause: `aai_msys_winpid` returns 1 for empty, `0` or non-numeric, and `taskkill` runs only on a returned pid. In the timeout path the watchdog reads a live winpid and makes one call; the later reap finds no entry and makes none, which matches the exactly-one claim.

## Findings

1. NON-BLOCKING, aai-run-tests.sh:910. Residual MSYS-pid reuse on the leader-only kill. Disposition: accepted residual (P3, no observed bite, no false record); the spec already states D2.
2. NON-BLOCKING, spec AC table. Statuses are still planned and evidence empty. Disposition: remediate in tree at close (set Spec-AC rows and Test Plan status terminal with the TEST ids and the CI run).

## Warning dispositions

Finding 1: `accepted residual: confined to MSYS, pre-existing, no observed bite`. Finding 2: remediate in tree before close.

## Next steps

Run `ps1-quality` on the branch (old wrapper red, fix green) to close Spec-AC-03 and the cannot_verify list; sign or accept the amendment follow-up.
