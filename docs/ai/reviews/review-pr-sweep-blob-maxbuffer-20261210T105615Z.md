# Code review, round 2: pr-sweep-blob-maxbuffer (ceremony L1, single dual-verdict pass)

Copy to: `docs/ai/reviews/review-pr-sweep-blob-maxbuffer-20261210T105615Z.md`

```yaml
review:
  scope: "remediation delta git diff 31445edd..92a485e1, plus the full final diff git diff origin/main...92a485e1 (HEAD 92a485e1, based on current origin/main)"
  spec: docs/specs/SPEC-0363-spec-pr-sweep-blob-maxbuffer.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/pr-sweep.mjs:187,190,225; TEST-6580 6/6 green; (c)/(d) now repeat 60 calls; the status-only mutation went RED 3/3 (TEST-6580(c) true)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/merge-policy.mjs:861,864; TEST-6581 6/6 green; 60 forced overflows must all throw; the status-only mutation went RED 3/3 (forced=9..13/60-returned)" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "tests/skills/suite-map.yaml:1078; pr-sweep.mjs:187,225 and merge-policy.mjs:861,1497 carry maxBuffer (TEST-6582 counts '4 0'); CHANGELOG.md:33 once; the heading regex now accepts the same-day [vYYYY.MM.DD.N] form (test-aai-merge-policy.sh:5549); TEST-6582 6/6 green" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/pr-sweep.mjs, line: 203,
          issue: "Pre-existing and outside this spec (D2 keeps today's classification for a numeric git exit). readGitBlob returns null, which means path absent, for ANY non-zero git exit whose ref resolves as a commit. That includes a blob that is missing from the object store: a damaged repo, or a partial clone whose lazy fetch fails. readAtBase is not affected, because its stderr regex catches 'bad object'.",
          failure_scenario: "The record commit exists but its EVENTS.jsonl blob is missing. git show exits 128 with 'fatal: bad object', cat-file -e <rec>^{commit} succeeds, before='' and after.startsWith('') is true, so isStaleHeadSafeDelta ALLOWS a rewrite of the ledger. Repro: scratchpad/reviewer-r2/probe/repro-missing-blob.sh prints true (want false). Fix shape: before returning null, confirm the path is absent from the tree (for example, empty `git ls-tree <ref> -- <path>` output) and rethrow otherwise." }
  cannot_verify:
    - { claim: "Full sweep and CI green at 92a485e1 (Linux and Windows legs)",
        closes_with: "The ride's full sweep now running in the ride worktree, plus CI on the PR head. I ran only TEST-6580/6581/6582 (6x each), hygiene-pack test_102 and pipe-safe." }
    - { claim: "The ENOBUFS shapes on Linux and Windows CI runners",
        closes_with: "CI run. On darwin, node v22.23.1, 300 forced overflows gave {code ENOBUFS, status 0} 286 times and {code ENOBUFS, status null, SIGTERM} 14 times. The err.code check covers both, so the outcome does not depend on the ratio." }
    - { claim: "Live reproduction against the real >1 MiB ledgers at 92a485e1 (live-after.log predates the round-2 change)",
        closes_with: "Re-run the live probe at 92a485e1. Under the constraint I did not touch /Users/ales/Projects/aai." }
    - { claim: "Behaviour of the merge with PR #654, which carries the same follow_up line",
        closes_with: "The second merge resolves the decisions.jsonl tail. The follow-ups reader is first-wins on duplicate ids, and status comes only from follow_up_status, so a duplicate identical line is a NOTE, not a reopen. Confirm after both merge with follow-ups.mjs list and verify-closures." }
  overall: pass
```

security_relevant: true

## Scope and preflight

- Scope: the remediation delta `git diff 31445edd..92a485e1`, one commit, `92a485e1 fix(gates): an overflow whose git already exited is a read failure too`. I also read the full final diff `git diff origin/main...92a485e1`. 92a485e1 sits on current origin/main.
- Files: `.aai/scripts/lib/pr-sweep.mjs`, `.aai/scripts/merge-policy.mjs`, `tests/skills/test-aai-merge-policy.sh`, `tests/skills/suite-map.yaml`, `CHANGELOG.md`, the spec (D2 amendment and mutation cells), and `docs/ai/decisions.jsonl`. EVENTS and INDEX changes are telemetry only.
- I was read-only on the ride worktree, which has a sweep running. Everything that executed or mutated a file ran in a throwaway detached worktree at the literal scratch path `.../scratchpad/reviewer-r2/wt` on 92a485e1, and that worktree has been removed with `git worktree remove --force`. Probes and the repro live under `.../scratchpad/reviewer-r2/probe/`.
- Dispatch note: the dispatch named the checks to make, but it did not pre-rate severity or exclude scope. I reviewed the full scope.

## Round-1 findings: closure

| Finding | Status | Evidence |
|---|---|---|
| B-1 (BLOCKING): ENOBUFS with status 0 read as an absent path | closed | `if (err?.code \|\| typeof err?.status !== 'number') throw err;` at pr-sweep.mjs:190 and merge-policy.mjs:864. Header comments and spec D2 are amended (decisions.jsonl spec_amendment 2026-12-10T10:46:34Z, tracked by `fu-amend-spec-pr-sweep-blob-maxbuffer`, unsigned and disclosed). TEST-6580(c)/(d) and the TEST-6581 forced case now loop 60 times. With the mutation (status-only check restored), both tests went RED 3 of 3 runs. Without it, both went GREEN 6 of 6. The recorded mutation evidence agrees: mutation-TEST-6580/6581.txt verdict RED, selector_honoured yes, red-r2-6580/6581.log. |
| NB-1: same-day `.N` release heading | closed | test-aai-merge-policy.sh:5549 adds `(\.[0-9]+)?` inside the bracket. |
| Validation B2: `grep -q` pipe in TEST-6582 | closed | test-aai-merge-policy.sh:5535-5538 now captures the awk output and uses `assert_payload_has_line` from `tests/skills/lib/assert-payload.sh`, which does a whole-line `case` match with no pipe, so the semantics equal `grep -qxF`. `test-aai-hygiene-pack.sh test_102_pgq_ratchet_gate_and_bite` passes: "live gate clean at 0 occurrence(s)". |
| Validation B3: verify-closures MISS for `fu-pr-sweep-blob-maxbuffer` | closed | The carried `follow_up` line is byte-identical to the line on PR #654's branch (sha1 909258ed... on both sides, one line each). It is followed by `follow_up_status done` (resolved_by pr-sweep-blob-maxbuffer). `follow-ups.mjs verify-closures` reports miss=0. |

## Node execFileSync error shapes (probed on node v22.23.1, darwin)

| failure | code | status | signal | new classification |
|---|---|---|---|---|
| git exit, path missing / bad ref | undefined | 128 | null | git exit (unchanged) |
| `sh -c 'exit 1'` | undefined | 1 | null | git exit |
| binary not found / bad cwd | ENOENT | null | null | read failure |
| timeout | ETIMEDOUT | null | SIGTERM | read failure |
| ENOBUFS, git already exited | ENOBUFS | 0 | null | read failure (was path absent before round 2) |
| ENOBUFS, killed | ENOBUFS | null | SIGTERM | read failure |

A plain non-zero git exit carries no `code`, so the classification by `err.code` is correct. On this machine the status-0 shape is now the dominant overflow shape (286 of 300). That makes the round-1 code's fail-open far more frequent than the 5 to 7 percent round 1 measured, and it makes the 60-repeat test deterministic in practice.

## Can a failed git read become an ALLOW?

- `isStaleHeadSafeDelta`:
  - A failed `git diff --name-only` returns false.
  - Any spawn-level failure in `readGitBlob` is rethrown (code set, or status not a number) and returns false.
  - When git exits non-zero and `cat-file -e <ref>^{commit}` fails for any reason, the function rethrows and returns false.
  - One remaining path ALLOWs: git exits non-zero, the commit resolves, but the blob itself cannot be read. A missing or corrupt object, or a failed lazy fetch in a partial clone, is classified as path absent, and a rewrite then reads as an append. This is pre-existing and was not introduced by this diff; the spec's D2 explicitly keeps it. Repro below, ranked NB-2.
- `merge-policy --check`:
  - `getChangedFiles` throwing denies with `base_unavailable`.
  - `readAtBase` rethrows spawn-level failures. A git exit whose stderr names a bad object or revision becomes `base_unavailable`. Otherwise the commit is confirmed before null is returned.
  - A null result leads to `no_policy` or `policy_invalid`. Both are denies, never `allowed`. The missing-blob case throws `base_unavailable` (probed).

## Spec-AC walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | pr-sweep.mjs:187,225 (maxBuffer), :190 (classification); TEST-6580 (a)-(d) green 6/6; the 60-call forced overflow returns false every time; the mutation is RED 3/3 |
| Spec-AC-02 | compliant | merge-policy.mjs:861,864; TEST-6581 green 6/6 (`big=1200000 forced=threw absent=null bad=base_unavailable`); the mutation is RED 3/3 |
| Spec-AC-03 | compliant | suite-map.yaml:1078; four reads carry maxBuffer (pr-sweep.mjs:187,225; merge-policy.mjs:861,1497); CHANGELOG.md:33 exactly once; the heading regex accepts `[unreleased]`, `[vYYYY.MM.DD]` and `[vYYYY.MM.DD.N]` |

Spec checks: `spec-lint --path <spec>` gives LINT PASS (0 findings). `spec-amend list --strict` exits 0 and lists both amendments as `unsigned-tracked` under `fu-amend-spec-pr-sweep-blob-maxbuffer`. The owner's sign-off is still owed under the additive-with-disclosure convention; that is disclosed, not hidden.

Deviations from the frozen spec: D2 was amended post-freeze to classify by `err.code`, and the TEST-6580/6581 mutation cells were renamed to model the status-0 shape. Both are disclosed in decisions.jsonl and point to the round-1 findings. No undisclosed deviation was found.

## Findings

### NB-2 (NON-BLOCKING, P2, pre-existing): a record-side blob that cannot be read is classified as an absent ledger
- File: `.aai/scripts/lib/pr-sweep.mjs:190-203` (the numeric-exit branch of `readGitBlob`).
- Failure scenario: the record commit resolves, but its `docs/ai/EVENTS.jsonl` blob is missing from the object store. This happens with a damaged object store, or in a blobless or partial clone whose promisor fetch fails. `git show` exits 128 ("fatal: bad object ..."), so `err.code` is unset and status is 128. `cat-file -e <rec>^{commit}` succeeds, the function returns null, `before` becomes `''`, and `after.startsWith('')` is true, so the stale-head check ALLOWS a rewrite.
- Backed by: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/reviewer-r2/probe/repro-missing-blob.sh <worktree-at-92a485e1> <empty-dir>`. It printed `true (want false)` and exited 1.
- Why not BLOCKING: this diff did not introduce it, and it fails no AC of this frozen spec, whose D2 keeps the numeric-exit classification on purpose. It needs object-store damage or a failed lazy fetch, which is not a state the gate normally sees. `readAtBase` handles the same case correctly through its stderr regex.
- Suggested fix: before returning null, prove the path is absent from the ref's tree. For example, `git ls-tree <ref> -- <path>` with empty output means absent, and any output means a read failure, so rethrow. An alternative is to mirror `readAtBase` and capture stderr, then rethrow on `bad object|unable to read`.
- Recommended disposition: (b) a typed follow-up, `suggested: fu-pr-sweep-missing-blob-reads-absent` (P2, ref pr-sweep-blob-maxbuffer, source this report). Remediating it in-tree would widen the frozen spec, which would need another amendment.

### INFO (not gating)
- `docs/ai/decisions.jsonl`: the carried `follow_up` line keeps its original ts `2026-12-10T08:42:52Z` and sits after later lines. That follows from the byte-identity requirement. No reader I found enforces ts order on this ledger, and `follow-ups.mjs` / `verify-closures` read it cleanly.
- The TEST-6581 forced loop counts any throw as a pass. That is fine here: since round 2 an overflow cannot reach the `base_unavailable` path, and a mutation that throws unconditionally is caught by `big=`.

## Warning dispositions (H6)
- B-1, NB-1 (round 1), and validation B2 and B3: remediated in tree (a), verified above.
- NB-2 (new, P2, pre-existing): recommended (b), `suggested: fu-pr-sweep-missing-blob-reads-absent`. The orchestrator files it; this read-only reviewer did not.

## Next steps
1. File the NB-2 follow-up (orchestrator).
2. Let the ride's full sweep finish, then confirm CI is green on the PR head.
3. Owner sign-off on `fu-amend-spec-pr-sweep-blob-maxbuffer` (two unsigned contract amendments) remains owed.

state_update_commands:
```bash
node .aai/scripts/state.mjs set-code-review \
  --required true --status pass \
  --scope "origin/main...92a485e1 (round-2 delta 31445edd..92a485e1): .aai/scripts/lib/pr-sweep.mjs .aai/scripts/merge-policy.mjs tests/skills/test-aai-merge-policy.sh tests/skills/suite-map.yaml CHANGELOG.md docs/specs/SPEC-0363-spec-pr-sweep-blob-maxbuffer.md docs/ai/decisions.jsonl" \
  --base-ref origin/main \
  --report docs/ai/reviews/review-pr-sweep-blob-maxbuffer-20261210T105615Z.md \
  --notes "PASS round 2. B-1 closed (err.code classification at pr-sweep.mjs:190 / merge-policy.mjs:864; mutation RED 3/3, green 6/6); NB-1 closed (.N heading); validation B2 closed (assert_payload_has_line, test_102 clean); B3 closed (carried follow_up byte-identical to PR #654, verify-closures miss=0). NB-2 P2 pre-existing: readGitBlob reads a missing record-side blob (commit resolves, git exit 128) as absent -> ALLOW of a rewrite (repro scratch repro-missing-blob.sh); disposition (b) suggested: fu-pr-sweep-missing-blob-reads-absent. security_relevant true."
```
