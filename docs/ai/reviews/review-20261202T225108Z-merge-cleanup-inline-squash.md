```yaml
review:
  scope: f837f176a416df0e338c7619712a6cdc429c6cb8..0e55cf2626c1b7446e1cbb2030bd95eea19671fb (nine explicit candidate paths)
  spec: docs/specs/SPEC-0334-spec-merge-cleanup-inline-squash.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:414,595,602,1209; TEST-6141" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:425,1186,1193; TEST-6142" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:424,1208; TEST-6143" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:427,428,435,602; TEST-6144" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:605,1209; TEST-6145" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:265,1209; TEST-6146, TEST-036, full merge-cleanup suite" }
  code_quality:
    verdict: pass
    findings:
      - rank: NON-BLOCKING
        file: .aai/scripts/merge-cleanup.mjs
        line: 435
        issue: "P3: ignored-path collision search scans every target path for every ignored path."
        failure_scenario: "A downstream checkout with 50,000 tracked target paths and 50,000 ignored build files can perform up to 2.5 billion path comparisons on each inline gate; plan runs it once and apply runs it twice. Cleanup can take an impractical time even when there is no collision."
  cannot_verify:
    - { claim: "Live Azure DevOps cleanup on Windows behaves like the normalized Azure fixture", closes_with: "A Windows integration run against an Azure DevOps test PR and repository" }
    - { claim: "No external process changes the checkout, base worktree occupancy, or ignored files between proof and Git transition", closes_with: "An integration test with concurrent mutation or an exclusive repository lock across proof and switch" }
  overall: pass
```
security_relevant: false

# Code review: inline squash cleanup

Scope: the nine paths in `/private/tmp/aai-614-candidate.paths`, exactly diffed from `f837f176a416df0e338c7619712a6cdc429c6cb8` to `0e55cf2626c1b7446e1cbb2030bd95eea19671fb`. The publication checkout has only those nine modified paths and no staged additions beyond that candidate. The `docs/ai/STATE.yaml` review scope names seven principal paths; the explicit candidate list additionally includes the generated index and append-only event ledger. The latter is a byte-exact append in the diff. The frozen spec is `docs/specs/SPEC-0334-spec-merge-cleanup-inline-squash.md`.

## Spec compliance

| AC | Call | Evidence |
|---|---|---|
| Spec-AC-01 | compliant | `syncGate` and `syncBase` switch the exact source to base, then compare-and-delete; TEST-6141 passed in GitHub and Azure fixtures. |
| Spec-AC-02 | compliant | Dirty status retains the checkout and `keepLocalBranch` reports local retention independently; TEST-6142 passed staged, unstaged, untracked, and retry arms. |
| Spec-AC-03 | compliant | The source OID check and deletion-time OID check retain moved tips; TEST-6143 passed. |
| Spec-AC-04 | compliant | Missing, diverged, occupied, and ignored-collision gates precede switch; TEST-6144 passed, including case-folded collision. |
| Spec-AC-05 | compliant | Retry derives current Git state and compares the source OID; TEST-6145 passed interruption, no-op repeat, and moved-tip arms. |
| Spec-AC-06 | compliant | PR read-back and merged ancestry gate remain before handlers; TEST-6146 passed source-proof and remote-lease arms. TEST-036 and the complete merge-cleanup suite passed. |

The six named selector logs are `docs/ai/validation/aai-614-r4-TEST-6141.log` through `aai-614-r4-TEST-6146.log`, each exit 0. `docs/ai/validation/aai-614-r4-TEST-036.log` also exits 0. `docs/ai/validation/aai-614-linux-framework.log` records `aai-merge-cleanup PASS` in the 145-pass, one-skip framework run on proof HEAD `0e55cf2626c1b7446e1cbb2030bd95eea19671fb`. Baseline failures are in `docs/ai/tdd/merge-cleanup-inline-squash/red-1.log` through `red-6.log`. No spec deviation found. The AC table still says `planned` because the spec is implementing; its close ceremony remains separate from this code verdict.

## Code quality

One NON-BLOCKING P3 finding: `.aai/scripts/merge-cleanup.mjs:435` performs a nested ignored-by-target path search. In a downstream repository with 50,000 ignored build outputs and 50,000 target files, it may do 2.5 billion path comparisons without finding a collision; apply calls the gate twice. The named suite does not measure large repositories. Disposition: **accepted residual:** no observed bite in this candidate's fixtures or full suite; replace the nested scan with indexed exact and ancestor checks when large-checkout performance becomes a supported requirement. No BLOCKING findings.

## Cannot verify

- Live Azure DevOps on Windows was not run. Close with a Windows Azure DevOps integration run against a test PR and repository.
- The proof-to-switch interval is not protected against an external concurrent Git or filesystem actor. Close with a concurrency test or a repository lock spanning proof and transition. Git's switch and update-ref still enforce their own safety at mutation time.

## Next step

Record `set-code-review` as pass with this report, preserving the accepted-residual note, then finish the spec close ceremony and PR preparation.
