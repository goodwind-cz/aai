```yaml
review:
  scope: "PR #616 working tree against origin/main, with post-open changes against 58eabed00479f49d11c0ce63aa86c554e1dc0dc9"
  spec: docs/specs/SPEC-0334-spec-merge-cleanup-inline-squash.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:411,599,667,1201, TEST-6141, TEST-6147, TEST-6148" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:422,1189,1204, TEST-6142, TEST-6147" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:421,1211, TEST-6143" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:429,442,606, TEST-6144, TEST-6147" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:610,1201, TEST-6145, TEST-6148" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/merge-cleanup.mjs:264,420,1189, TEST-6146, TEST-036" }
  code_quality:
    verdict: pass
    findings:
      - rank: NON-BLOCKING
        file: .aai/scripts/lib/merge-outcomes.mjs
        line: 29
        issue: "P3. The ignored-path collision search scans every target path per ignored path."
        failure_scenario: "A checkout with 50,000 tracked target paths and 50,000 ignored outputs may do 2.5 billion path comparisons per gate and make inline cleanup impractical."
  cannot_verify:
    - { claim: "Live Azure DevOps cleanup on Windows behaves like the normalized Azure fixture", closes_with: "A Windows integration run against an Azure DevOps test PR and repository" }
    - { claim: "The complete merge-cleanup suite passes on Linux at the remediated PR head", closes_with: "A passing framework check on the pushed remediation commit" }
    - { claim: "No external process can change checkout state between proof and transition", closes_with: "Exclusive locking across the relevant Git and filesystem operations, or a concurrent-actor integration test for a specific interleaving" }
  overall: pass
```
security_relevant: false

# Code review for PR #616

Reviewed the full PR against origin/main and the post-open delta against 58eabed00479f49d11c0ce63aa86c554e1dc0dc9. The uncommitted changes are the two engine files, the merge-cleanup suite, the changelog and the product page. The three append-only ledgers retain the base byte-for-byte, and their new records and both generated JSON projections parse. The acceptance criteria are from [SPEC-0334](../../specs/SPEC-0334-spec-merge-cleanup-inline-squash.md).

## Spec compliance

| AC | Call | Evidence |
|---|---|---|
| Spec-AC-01 | Compliant | TEST-6141 proves the switch, synchronized base, and exact ref deletion with both provider fixtures. TEST-6147 permits a clean unchanged submodule. TEST-6148 tests local source retention when a switch changes HEAD and then fails. |
| Spec-AC-02 | Compliant | TEST-6142 retains staged, unstaged and untracked changes and distinguishes local retention from remote deletion on retry. TEST-6147 retains direct and nested initialized submodule edits that status would otherwise hide. |
| Spec-AC-03 | Compliant | TEST-6143 retains a moved inline tip. TEST-6145 also retains a tip advanced before retry. |
| Spec-AC-04 | Compliant | TEST-6144 proves missing, diverged and occupied bases and ignored collisions preserve checkout and refs. TEST-6147 keeps the checkout when either transition changes an initialized gitlink. |
| Spec-AC-05 | Compliant | TEST-6145 covers retries after synchronization, including the no-op and moved-tip cases. TEST-6148 proves a failed switch can change HEAD while leaving the base behind and a later apply finishes from current Git state. |
| Spec-AC-06 | Compliant | TEST-6146 covers read-back and ancestry proofs and independently retains a moved origin ref. TEST-036 covers the existing remote deletion lease. The full merge-cleanup suite passed in the previous Linux framework run. |

The initial failures and the passing selectors are recorded under docs/ai/tdd/merge-cleanup-inline-squash/. TEST-6147 and TEST-6148 are registered in the complete suite and by name.

## External review and remediation

- GitHub thread PRRT_kwDORMHhts6-4nAh identified a defect at the published head. The gate now inspects gitlink changes on the source-to-local-base and local-base-to-fetched-base transitions, and names the initialized path that blocks either. See red-TEST-6147.log and TEST-6147.
- I independently reproduced checkout movement and local branch deletion after Git hid direct and nested submodule changes. Every initialized member now receives an explicit status check. See red-TEST-6147-hidden-dirty.log, red-TEST-6147-nested-hidden.log and TEST-6147.
- I independently reproduced local branch deletion after a failing post-checkout hook changed HEAD and left the base unsynchronized. A failed inline switch, or a successful inline switch followed by retained base synchronization, now keeps the local source and reports the remote outcome independently. See red-TEST-6148.log and TEST-6148.

## Code quality

No blocking findings. The ignored-path search retains the P3 performance concern from the earlier review. With many tracked paths and ignored outputs, it can perform billions of comparisons before finding a collision or returning clean. accepted residual: no observed slowdown in the fixtures. Index the path checks when large-checkout performance becomes a supported requirement.

## Cannot verify

- The Azure fixture covers provider normalization. Live Azure DevOps on Windows needs an integration run against a test repository and PR.
- The full Linux framework log predates the post-open remediation. The remediated head needs its own check run. The two new selectors and the outcome-table and source-size checks passed independently in disposable checkouts.
- An external actor can still change Git or filesystem state between checks and transitions. Git verifies native switch constraints, and deletion compares the expected source OID atomically. Concurrency guarantees beyond those checks require an exclusive lock or targeted concurrent-actor evidence.
