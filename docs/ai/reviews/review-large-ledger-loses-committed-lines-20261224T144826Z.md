# Code review: large-ledger-loses-committed-lines

security_relevant: false

```yaml
review:
  scope: git diff origin/main...HEAD (HEAD 5cd134b3, branch fix/large-ledger-loses-committed-lines)
  spec: docs/specs/SPEC-0403-spec-large-ledger-loses-committed-lines.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/reconcile-telemetry.mjs uncommittedPart/harvestFile/cleanupSource; TEST-7951 rc 0 in this review" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/git-blob.mjs:15-19; harvestFile refusal and finish() exit 3; TEST-7952 rc 0" }
      - { ac: Spec-AC-03, call: compliant, citation: "committedPrefixHolds, hasStagedChange; TEST-7953 and TEST-7954 rc 0" }
      - { ac: Spec-AC-04, call: compliant, citation: "D6 'wrong answer' rows fixed in metrics-flush, ride-status, recheck, intake-doc; TEST-7955..7958 rc 0; deviation: NB-1" }
      - { ac: Spec-AC-05, call: compliant, citation: "red-7951..7959 logs exit 1; mutation gate 9/9; TEST-7959 rc 0; proof sweep at the same HEAD 155 PASS, 1 SKIP" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps, see the table below" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-0403-spec-large-ledger-loses-committed-lines.md, line: 78,
          issue: "table D6 omits git readers, one of which reads a growing total and takes a failed read for an empty result (spec-amend.mjs:435-436)",
          failure_scenario: "docs/**/*.md at the base passes 64 MiB in total (24 MB here now): cat-file --batch fails, the index is empty and every merged ride reads as not merged" }
      - { rank: NON-BLOCKING, file: .aai/scripts/reconcile-telemetry.mjs, line: 219,
          issue: "a ledger path whose letter case differs from the committed path reads as absent at HEAD, so committed lines of the ride are removed",
          failure_scenario: "case-insensitive file system and --events docs/ai/events.jsonl: probe exit 0, one committed line deleted in the sibling" }
      - { rank: NON-BLOCKING, file: .aai/scripts/reconcile-telemetry.mjs, line: 409,
          issue: "when the second ledger fails to write, the first stays written and staged, while SKILL_PR exit 1 says the partial write was reverted",
          failure_scenario: "METRICS and EVENTS both stranded, EVENTS destination read-only: exit 1 with the METRICS line staged; a rerun after the repair ends correctly" }
  cannot_verify:
    - { claim: "the EVENTS shrink check of metrics-flush works on Windows (path.relative gives backslashes, which go into HEAD:<rel>)",
        closes_with: "a flush in a Windows checkout with a committed EVENTS.jsonl" }
    - { claim: "a source with line-ending conversion on Windows keeps its committed bytes",
        closes_with: "TEST-7951 on a Windows runner with core.autocrlf=true; an autocrlf=true probe on macOS passed" }
    - { claim: "PR checks pass on Linux and Windows", closes_with: "green checks on the pull request head" }
  overall: pass
```

## Scope

Diff `origin/main...HEAD`, one worktree, intake ISSUE-0173 and the frozen spec read in full. The only tracked change in the checkout before this review was orchestrator telemetry appended to `docs/ai/EVENTS.jsonl`; it is outside the reviewed range. No coaching in the dispatch.

## Spec compliance

- **Spec-AC-01**: only bytes after the committed prefix are candidates, and the rewrite starts at the end of that prefix. The destination is appended to, not re-serialized.
- **Spec-AC-02**: absence is decided by `ls-tree` with exit 0 and no entry; every other failure throws and becomes a named refusal.
- **Spec-AC-03**: the prefix is compared at harvest and again before the rewrite; staged or unmerged changes beside a line of the ride refuse.
- **Spec-AC-04**: the five "wrong answer" rows owned here are fixed with a test each. Deviation: the table is not the complete list its text claims (NB-1). The omitted readers all carry explicit limits, so the intake criterion (insufficient buffer) is met.
- **Spec-AC-05**: RED logs exist for TEST-7951 to TEST-7959 and the mutation gate reports 9 rows satisfied. The full sweep was read from the proof checkout, not rerun.

Run in this review: the reconcile-telemetry, ride-status and recheck suites whole, `test_7958` and `test_7955_large_events_shrink_is_reported` as single cases; all exit 0.

Confirmed Scope map:

| Paths | Item |
|---|---|
| `reconcile-telemetry.mjs`, `lib/git-blob.mjs`, its suite | Will do 1 |
| `metrics-flush.mjs`, `ride-status.mjs`, `lib/recheck.mjs`, `lib/intake-doc.mjs`, their suites and node tests | Will do 2 |
| `SKILL_PR.prompt.md` exit 3 | Behaviour changes line |
| `PROFILES.yaml`, `suite-map.yaml`, prompt-diet suite and ledger, pr-preflight byte count, CHANGELOG, spec | support for the above |
| `EVENTS.jsonl`, `decisions.jsonl`, `test-runs.jsonl`, INDEX, overview and factory report pages | ride records and generated pages |

`EVENTS.jsonl`, `decisions.jsonl` and `test-runs.jsonl` at HEAD keep the origin/main bytes as an exact prefix. All three closed follow-ups exist in the registry.

## Code quality

No BLOCKING finding.

### NB-1 (P3): table D6 is not complete
`docs/specs/SPEC-0403-spec-large-ledger-loses-committed-lines.md` D6 says it lists the result of a search for `git show` and `git cat-file`. Not listed: `spec-amend.mjs`, `lib/docs-audit-core.mjs` batch reads, `lib/doc-age.mjs`, `lib/project-identity.mjs`, `lib/product-translations.mjs`, `tracked-ignored.mjs`. Failure scenario: `spec-amend.mjs:435` reads every document of the base in one 64 MiB call; past that size it returns an empty index and merged rides read as not merged. Today the total is 24 MB.
Recommended disposition: promote to follow-up, suggested: `fu-spec-amend-batch-read-limit` (P3).

### NB-2 (P3): a path with different letter case reads as absent
`reconcile-telemetry.mjs` `uncommittedPart`. Probe on a case-insensitive file system with `--events docs/ai/events.jsonl`: exit 0, "cleaned 2 line(s)", and `git diff --numstat` in the sibling shows one committed line deleted. No canon caller passes `--events` or `--metrics`, and the old code did the same. `./docs/ai/EVENTS.jsonl` works; `docs//ai/...` and `docs/ai/../ai/...` are refused with exit 3.
Recommended disposition: promote to follow-up, suggested: `fu-reconcile-path-case-reads-absent` (P3).

### NB-3 (P3): exit 1 can leave the first ledger carried
`reconcile-telemetry.mjs` `main`, second loop over the ledgers. Probe with a read-only EVENTS destination: exit 1, the METRICS line stays written and staged, both sources untouched. After the permission was repaired a rerun carried the rest and cleaned both sources. `SKILL_PR` step 2b says of exit 1 that the partial write was reverted, which then holds only for the failed file.
accepted residual: no line is lost, the message "sources untouched" is true and a rerun converges.

### INFO
- When the refusal comes from the cleanup, the lines were already carried, so the `SKILL_PR` sentence "its stranded lines still need a hand" means removing a duplicate, not moving a line. Seen with a read-only source.

Checked without a finding: unterminated committed last line, CRLF checkout with `core.autocrlf=true`, a symlinked ledger directory (stops at `git add`, sources untouched), a sibling whose directory is gone, and the intake guard reading blobs with inherited `GIT_*` variables removed (a failed read refuses).

## Next steps

1. Orchestrator: record NB-1 and NB-2, or remediate them.
2. The suites run here regenerated `docs/ai/overview-data.json` and `docs/ai/overview.html` in the checkout; they are not part of the reviewed range. Decide whether to keep them.
3. Set the Spec-AC rows to their terminal status in the close step.
