```yaml
review:
  scope: "3459d361cb2c279ce59e8de0eae7b4c6813430bb..1efef7dbf37ee610745147859edc60e11d078a90; remediation 6c65d2516cbe4981452a0b34d129ec46dcc0749d..1efef7dbf37ee610745147859edc60e11d078a90"
  spec: docs/specs/SPEC-0343-spec-local-control-skill-launcher.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-inventory.mjs:76-120,239-250; tests/skills/live-project-control.test.mjs:195-208; TEST-001 RED/GREEN logs" }
      - { ac: Spec-AC-02, call: compliant, citation: "prior independent review; retained TEST-002/TEST-004 evidence; final focused run 39/39" }
      - { ac: Spec-AC-03, call: compliant, citation: "prior independent review; tests/skills/live-project-control.test.mjs:596-616; TEST-003 and contention probe" }
      - { ac: Spec-AC-04, call: compliant, citation: "prior independent review; TEST-003 final focused run; tests/skills/live-project-control.test.mjs:596-616" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Final combined head passes hosted Windows CI", closes_with: "Rerun the Windows job against 1efef7dbf37ee610745147859edc60e11d078a90 or its byte-identical publication commit." }
    - { claim: "Native Windows junction and multi-volume containment and installed client discovery on Windows/macOS", closes_with: "Run the checkout and client probes on native hosts; prior checks simulated those conditions." }
    - { claim: "The frozen spec's first-slice baseline failure", closes_with: "Supply a source-bound pre-implementation baseline RED log; the available RED logs prove later regressions." }
    - { claim: "The two previously skipped Linux suites and clean outer test-run ledger behavior", closes_with: "Run Hermes and state suites in supported conditions and the outer framework where canonical ledger append is permitted." }
  overall: pass
```

# Independent remediation re-review — local control skill launcher

security_relevant: true

## Scope and preflight

Reviewed the clean detached proof at `1efef7dbf37ee610745147859edc60e11d078a90`. Its exact remediation range from `6c65d251` changes only `.aai/scripts/lib/live-project-inventory.mjs` and `tests/skills/live-project-control.test.mjs`; `git status --porcelain` is empty and `git diff --check` passes. The full candidate base is `3459d361`. The earlier independent full-scope report, `docs/ai/reviews/review-20261204T112249Z-local-control-skill-launcher.md`, covers the retained requirements and source. This re-review checked the changed reader and tests against the frozen spec, plus the narrow Windows fixture repair. The publication checkout contains unrelated work and was not used as a code-review diff. No code, STATE, staging, or history was changed by this review.

## Spec compliance

| Criterion | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | Compliant | The event ledger is no longer subject to the 2 MiB document bound. The reader opens a guarded regular file, snapshots its size, reads 64 KiB chunks with UTF-8 decoding, and indexes valid close events while ignoring a truncated tail. TEST-001 first failed on the old path with `completedAt: null` for an earlier completion, then passed on the fixed path with both earlier and later dates from a ledger above 2 MiB. The retained board pagination and independent CLI/Desktop settings behavior remain covered by the prior full review. |
| Spec-AC-02 | Compliant | The catalog search, local favorites, fixed operation mapping, and forged-request refusal were reviewed in the earlier full-scope report. The final focused run still passes TEST-002 and the saved Desktop TEST-004 evidence remains applicable because the relevant runtime/UI bytes did not change in this remediation. |
| Spec-AC-03 | Compliant | The checkout-bound audit operation, durable receipt, duplicate suppression, and no-event behavior remain covered by the prior review and TEST-003. The only additional receipt change is test fixture `PRAGMA busy_timeout = 1500` on direct SQLite writers; it does not change runtime behavior. |
| Spec-AC-04 | Compliant | TEST-003 still covers failed and interrupted receipts through controller restart and history pagination. The test-only SQLite wait prevents its direct seed writer from racing the supervisor's exit write. |

TEST-001, TEST-002 and TEST-003 exist in `tests/skills/live-project-control.test.mjs`. TEST-004 is the saved real Codex Desktop observation described in the prior report. The frozen Verification section's first-slice baseline RED is still a named cannot-verify gap; the large-ledger RED is a later, genuine failing-first regression.

## Ledger regression

The external [PR #626 inline finding](https://github.com/goodwind-cz/aai/pull/626#discussion_r4799885400) was real on the earlier head: the generic `localEntry` 2 MiB cap rejected `EVENTS.jsonl` and erased completion dates from the board. It is stale on this proof, fixed by commit `1efef7db` in the detached proof, with TEST-001's new large-ledger subtest. `/private/tmp/aai-catalog-pr626-large-ledger-red.log` records the old-path null result; `/private/tmp/aai-catalog-pr626-large-ledger-green.log` records 39/39 passing before the Windows fixture adjustment. The final combined run `/private/tmp/aai-catalog-pr626-final-regression.log` also passes 39/39 with zero skips.

The source keeps the document limit for Markdown and widens only `EVENTS.jsonl`. The file descriptor and captured size bound each scan to one open file and one size snapshot; inode/device/size/mtime cache keys refresh on ordinary append or replacement. `StringDecoder` preserves characters split across chunks. A partial trailing record cannot delete earlier indexed completions. The lstat-based directory and symlink guard remains in place. A single unusually large JSONL record can grow the pending string to that record's length; the normal `work_item_closed` emitter writes a small payload, and a scratch 8 MiB non-completion record still returned the later completion date. No observed defect or open warning is assigned for this limit.

## Windows fixture check

The prior hosted Windows job failed in TEST-003 with `SQLITE_BUSY` at the direct fixture seed insert while the supervisor was persisting a worker exit. The new proof adds `PRAGMA busy_timeout = 1500` to both test-only SQLite writer connections at lines 600 and 613. `/private/tmp/aai-catalog-pr626-fixture-busy-probe.log` shows a separate-process exclusive lock made the old immediate writer fail, whereas the bounded writer waited 351 ms and inserted once. The full final focused run passes. Hosted Windows has not yet been rerun on this final combined head, so its outcome is not claimed.

## Code quality

No blocking or non-blocking defect was found in the changed scope. The ledger reader replaces whole-file allocation with fixed chunk reads without dropping ordinary close events; the test repair waits for a real transient lock rather than changing the production receipt contract. There are no warnings requiring disposition.

## Cannot verify

- Hosted Windows green on the final combined head: rerun CI on this proof or a byte-identical publication commit. The previous Windows failure is specifically the fixture writer race addressed above.
- Native Windows junction/multi-volume containment and actual installed client discovery on Windows/macOS: run those native probes; prior checks simulated them.
- Frozen spec's first-slice baseline RED: supply a source-bound pre-implementation baseline artifact. The large-ledger and SQLite contention RED evidence cover later remediations only.
- The two previously skipped Linux suites and clean outer test-run ledger behavior: run the named suites and outer wrapper in supported conditions.

## Verdict and next step

Spec compliance PASS; code quality PASS; overall PASS for the stated proof. The external thread's fix is evidenced and ready for an inline reply citing the publication commit and TEST-001. Recheck hosted Windows CI before claiming cross-platform completion.
