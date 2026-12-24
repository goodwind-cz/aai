---
id: spec-large-ledger-loses-committed-lines
type: spec
number: 403
status: done
mutation_gate: v1
frozen_sha256: 9548af6f3c0b298656ece49ca68c3d10222296572cfb9220c3667a71ed51c779
ceremony_level: 2
user_visible: false
product_doc: skip — internal fix of existing scripts; no capability is added or changed
links:
  requirement: large-ledger-loses-committed-lines
  intake: docs/issues/ISSUE-0173-large-ledger-loses-committed-lines.md
  rfc: null
  pr:
    - 779
  commits: []
---

# A committed ledger line is never taken for an uncommitted one

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0173-large-ledger-loses-committed-lines.md` (id `large-ledger-loses-committed-lines`).
- Code: `.aai/scripts/reconcile-telemetry.mjs`, new `.aai/scripts/lib/git-blob.mjs`, `.aai/scripts/metrics-flush.mjs` (`eventsAppendOnlyWarning`), `.aai/scripts/ride-status.mjs` (`closedRefForBranch`), `.aai/scripts/lib/recheck.mjs`, `.aai/scripts/lib/intake-doc.mjs` (`blob`), `.aai/SKILL_PR.prompt.md` step 2b.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: `fu-ledger-show-default-maxbuffer`, `fu-reconcile-telemetry-1mib-head` (filed by PR #772), `fu-reconcile-deletes-committed-lines` (filed by PR #773). The last two are closed only after those PRs are on main.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-24

### Will do
- Stop the step from removing committed lines, and refuse when it cannot read the ledger.
- Fix the same unread-means-empty mistake in other scripts where it can lose or misjudge data.

### Won't do
- Shrink, rotate or change the format of the ledgers.
- Repair other projects.

### Behaviour changes
- The PR ceremony can report a worktree it could not read, where it silently changed it before.

## Implementation strategy

- Strategy: tdd
- Rationale: every defect reproduces deterministically in a disposable repository; each test is observed failing on origin/main before the fix counts.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree on branch `fix/large-ledger-loses-committed-lines`, assigned by the coordinating agent.
- User decision: worktree
- Base ref: main
- Inline review scope: the code files named under Links, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-reconcile-telemetry.sh`, `tests/skills/test-aai-metrics.sh`, `tests/skills/test-aai-ride-status.sh`, `tests/skills/lib/ride-status.test.mjs`, `tests/skills/test-aai-recheck.sh`, `tests/skills/lib/recheck.test.mjs`, `tests/skills/test-aai-intake-doc-pr.sh`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/suite-map.yaml`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (shared reader, `lib/git-blob.mjs`). `committedBytes(root, rev, rel, { filters })` returns the bytes of `<rev>:<rel>`, or null when `git ls-tree --full-tree <rev> -- <rel>` exits 0 and lists no entry. Every other failure throws: unknown revision, unreadable tree or blob, or more than 64 MiB of output. With `filters` the bytes are the ones git would check out (`git cat-file --filters`), so a checkout with line-ending conversion is compared with its own form.

D2 (source worktree, `reconcile-telemetry.mjs`). For each sibling worktree and each ledger, in this order:

1. A ledger that is not on disk contributes nothing. Any other read error refuses the worktree.
2. A ledger that holds no line of the ride contributes nothing, and git is not asked.
3. The committed bytes at the sibling's HEAD are read with D1. A failure refuses.
4. The committed bytes must be an exact prefix of the file on disk, ending on a line boundary; otherwise refuse. The uncommitted lines are exactly the bytes after that prefix. When HEAD has no such file, the whole file is uncommitted.
5. If the uncommitted part holds a line of the ride and the ledger has staged or unmerged changes in the sibling's index, refuse: during a merge those lines are committed on the other side.

A refusal changes nothing for that ledger in that worktree: no line is carried from it and none is removed. It prints `REFUSED <worktree>: <ledger>: <reason>` on stderr. The remaining worktrees are processed as usual, and the run exits 3. `--dry-run` lists the same refusals under `refused` in its JSON and exits 3 too. If git cannot list the worktrees, the run exits 1 instead of reporting an inline scope.

D3 (cleanup). Before the source is rewritten it is read again and step 4 is checked again on the new bytes; a mismatch refuses as in D2. The rewrite then writes only at and after the end of the committed prefix, so committed bytes are not written at all.

D4 (destination). Carried lines are appended to the bytes on disk; the existing bytes are not re-serialized. A destination that exists but cannot be read stops the run with exit 1 before any write.

D5 (`SKILL_PR` step 2b) names exit 3: relay the `REFUSED` lines and continue; nothing was changed there.

D6 (other readers). The table is the result of a search of `.aai/scripts` for `git show`, `git cat-file` and git child processes without an output limit, with each helper opened. "Wrong answer" rows are fixed here, each with a test.

| Reader | Reads | On a failed read before this change | Class | Action |
|---|---|---|---|---|
| `reconcile-telemetry.mjs` `headBlobOrNull` | EVENTS, METRICS | null, read as "nothing committed"; committed lines are deleted from other worktrees | wrong answer | fixed (D2, D3) |
| `metrics-flush.mjs` `eventsAppendOnlyWarning` | EVENTS | silent; a truncated ledger over 1 MiB is not reported | wrong answer | fixed: a real failure prints a `NOT CHECKED` warning |
| `ride-status.mjs` `closedRefForBranch` | EVENTS of a named branch | null, read as "ride not closed"; the resume verdict is `none`, so /aai-ship can start new work | wrong answer | fixed: the read has room, a real failure is an error |
| `lib/recheck.mjs` `eventsBlob` | EVENTS | limit 64 MiB, but an unreadable blob reads as an empty ledger, so a rewrite counts as append-only | wrong answer | fixed: not append-only |
| `lib/recheck.mjs` prior reports at the base | review and validation reports | limit 64 MiB, but an unreadable blob falls back to the live file, which the delta may have edited | wrong answer | fixed: `prior_report_unreadable` |
| `lib/intake-doc.mjs` `blob` | EVENTS | limit 32 MiB, but an unreadable base blob reads as an empty ledger, so an intake that replaces the ledger with one line is accepted | wrong answer | fixed: refused |
| `lib/pr-sweep.mjs` `readGitBlob` | ledgers | a missing blob reads as absent | wrong answer | fixed by PR #773 (SPEC-0400), not touched here |
| `merge-policy.mjs` `readAtBase` | merge policy, decisions | a missing blob reads as absent: no policy, or `decision_missing` | harmless: merging stays denied | listed |
| `merge-cleanup.mjs` `readBlob`, `doneDocsBetween` | ledgers, roadmap, documents | limit 256 MiB; null keeps the worktree or skips the document | harmless skip; a damaged store only | listed |
| `allocate-doc-number.mjs` `git`, used by `baseRefDocIds` | one governed document, name lists | null skips the document in the staged cross-branch number check | harmless at any real size: one document or one name list would have to pass 1 MiB; the documents are not ledgers | listed |
| `check-role-output.mjs` | EVENTS | `ls-tree` decides absence, 64 MiB, a failure refuses the handoff | error | listed |
| `canon.mjs` `readNativeCitationSource`, `aai-sync.mjs` `captureCitationProof` | decisions | 64 MiB and 16 MiB; the citation check reports it as unverified | error, reported | listed |
| `lib/metrics-flush-record.mjs`, `check-committed-scope.mjs`, `table-freshness.mjs`, `release-notes-gate.mjs`, `intake-doc-submit.mjs`, `release-finish.mjs` | ledgers, CHANGELOG, documents | explicit limits; a failure refuses or reports | error | listed |
| `lib/pr-resume.mjs` `hasPendingPrStamp` | documents | the exception ends the probe | error | listed |
| `lib/product-doc-decision.mjs`, `golden-flow.mjs`, `evidence-digest.mjs` | file name lists, revisions | a named note, or a null metric | harmless skip | listed |
| `suite-reuse.mjs`, `round-budget.mjs`, `select-suites.mjs`, `lane-gate.mjs` | manifest, changed-file lists | more suites run, or the gate stops | harmless | listed |
| `close-reconcile.mjs`, `spec-scope-edit.mjs`, `check-role-output.mjs` changed paths, `lib/tree-hash.mjs`, `mutation-run.mjs` | name lists | an exception or a refusal | error | listed |
| `pr-platform.mjs` changed files, `deslop-unrequested.mjs` diff | name list, diff | a printed note, conservative result | harmless, reported | listed |
| `lib/live-intake-queue.mjs` `doc` | one intake for display | null, the page shows no text | harmless skip | listed |
| `lib/docs-audit-core.mjs` `git` | commit dates and subjects for one document | null, no date for that document | harmless skip | listed |

Shell and PowerShell scripts read git output through pipes and have no such limit.

Companion obligations: `.aai/scripts/lib/git-blob.mjs` is a new vendored file and gets its `PROFILES.yaml` core entry and suite-map rows. The `SKILL_PR` bytes get a prompt-diet ledger entry.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| AC-001 | Spec-AC-01 | `bash tests/skills/test-aai-reconcile-telemetry.sh test_7951_large_ledger_moves_only_uncommitted` | Exit 0; fails on origin/main. |
| AC-002 | Spec-AC-02 | `bash tests/skills/test-aai-reconcile-telemetry.sh test_7952_unreadable_is_not_absent` | Exit 0; fails on origin/main. |
| AC-003 | Spec-AC-03 | `bash tests/skills/test-aai-reconcile-telemetry.sh test_7953_prefix_proof_before_rewrite`, `test_7954_merge_in_progress_is_refused` | Exit 0; both fail on origin/main. |
| AC-004 | Spec-AC-04 | TEST-7955 to TEST-7958 in the owning suites; table D6 | Exit 0; each fails on origin/main. |
| AC-005 | Spec-AC-05 | RED logs, `test_7959_wiring`, one full sweep | Logs exist; exit 0; the sweep passes. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the committed ledgers are over 1 MiB THEN the step SHALL move only uncommitted lines of the ride, and every committed byte SHALL stay in place in each source and in the destination. | done | docs/ai/reports/VALIDATION-large-ledger-loses-committed-lines-20261224T144036Z.md; docs/ai/tdd/spec-large-ledger-loses-committed-lines/: red-7951.log, mutation-TEST-7951.txt | — | — |
| Spec-AC-02 | WHEN a ledger, its committed blob or a tree on the way to it cannot be read THEN the step SHALL change nothing for that ledger in that worktree, name the worktree on stderr and exit 3, and still process the others; WHEN the readable tree has no such file THEN the whole file SHALL count as uncommitted. | done | docs/ai/reports/VALIDATION-large-ledger-loses-committed-lines-20261224T144036Z.md; docs/ai/tdd/spec-large-ledger-loses-committed-lines/: red-7952.log, mutation-TEST-7952.txt | — | — |
| Spec-AC-03 | WHEN the committed bytes are not an exact prefix of the source ledger, or the ledger has staged or unmerged changes beside a line of the ride, THEN the step SHALL refuse that ledger and leave it byte for byte as it was. | done | docs/ai/reports/VALIDATION-large-ledger-loses-committed-lines-20261224T144036Z.md; docs/ai/tdd/spec-large-ledger-loses-committed-lines/: red-7953.log, red-7954.log, mutation-TEST-7953.txt, mutation-TEST-7954.txt | — | — |
| Spec-AC-04 | Table D6 SHALL list the other git readers with their effect; each "wrong answer" row other than the PR #773 one SHALL be fixed with a test. | done | docs/ai/reports/VALIDATION-large-ledger-loses-committed-lines-20261224T144036Z.md; docs/ai/tdd/spec-large-ledger-loses-committed-lines/: red-7955.log to red-7958.log, mutation-TEST-7955.txt to mutation-TEST-7958.txt | — | — |
| Spec-AC-05 | Each fixed defect SHALL have a test that fails on origin/main and passes here; the new module and exit 3 SHALL be wired; one full sweep SHALL pass. | done | docs/ai/reports/VALIDATION-large-ledger-loses-committed-lines-20261224T144036Z.md; docs/ai/tdd/spec-large-ledger-loses-committed-lines/: red-7959.log, mutation-TEST-7959.txt | — | full sweep test-20261224-133036 rc 0 |

## Implementation plan

Add the reader; rewrite the harvest, the cleanup and the destination append of the reconcile step over bytes; switch the four other readers to it; name exit 3 in `SKILL_PR`; wire profile, suite map, prompt-diet ledger and changelog.

Seams: the object store to the reconcile step (real repositories and linked worktrees), the reconcile output to a later `git diff` of every worktree, and the reader to the metrics, resume, recheck and intake verdicts through their real entry points.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-7951 | Spec-AC-01 | integration | tests/skills/test-aai-reconcile-telemetry.sh | `bash tests/skills/test-aai-reconcile-telemetry.sh test_7951_large_ledger_moves_only_uncommitted`: both ledgers over 1 MiB with a committed line of the ride, one stranded line in one sibling and none in the other; also a foreign uncommitted line, a last line without a newline, and CRLF bytes in the committed part. | sed:s/const tail = bytes\.subarray\(prefixLength\);/const tail = bytes;/ in .aai/scripts/reconcile-telemetry.mjs reads the whole file as uncommitted | green |
| TEST-7952 | Spec-AC-02 | integration | tests/skills/test-aai-reconcile-telemetry.sh | `bash tests/skills/test-aai-reconcile-telemetry.sh test_7952_unreadable_is_not_absent`: missing blob, missing tree, unreadable file on disk, failing worktree list, dry run, a healthy sibling beside a refused one, and a ledger absent at HEAD. | sed:s/if \(listed === ''\) return null;/return null;/ in .aai/scripts/lib/git-blob.mjs reads everything as absent | green |
| TEST-7953 | Spec-AC-03 | integration | tests/skills/test-aai-reconcile-telemetry.sh | `bash tests/skills/test-aai-reconcile-telemetry.sh test_7953_prefix_proof_before_rewrite`: a changed committed line, a removed committed line, a line inserted before the committed end, and text glued to the last committed line. | sed:s/if \(!committedPrefixHolds\(bytes, head\)\)/if (false)/ in .aai/scripts/reconcile-telemetry.mjs drops the prefix proof | green |
| TEST-7954 | Spec-AC-03 | integration | tests/skills/test-aai-reconcile-telemetry.sh | `bash tests/skills/test-aai-reconcile-telemetry.sh test_7954_merge_in_progress_is_refused`: a sibling in the middle of merging a branch that already has the ride's line. | sed:s/if \(hasStagedChange\(sib, relPath\)\)/if (false)/ in .aai/scripts/reconcile-telemetry.mjs drops the index check | green |
| TEST-7955 | Spec-AC-04 | integration | tests/skills/test-aai-metrics.sh | `bash tests/skills/test-aai-metrics.sh test_7955_large_events_shrink_is_reported`: a shrunk ledger over 1 MiB warns; an unreadable blob warns `NOT CHECKED`; a repository without a commit stays silent. | sed:s/headBytes = committedBytes\(top, 'HEAD', rel\);/headBytes = null;/ in .aai/scripts/metrics-flush.mjs drops the committed read | green |
| TEST-7956 | Spec-AC-04 | integration | tests/skills/test-aai-ride-status.sh | `bash tests/skills/test-aai-ride-status.sh test_7956_large_ledger_closed_ride`: a named closed branch with a ledger over 1 MiB resumes; an unreadable ledger blob is an error; an unknown branch and a branch without a ledger stay `resume: none`. | sed:s/readCommitted \? committedEvents\(root, branch\)/readCommitted ? null/ in .aai/scripts/ride-status.mjs reads the ledger as absent | green |
| TEST-7957 | Spec-AC-04 | integration | tests/skills/test-aai-recheck.sh | `bash tests/skills/test-aai-recheck.sh test_7957_unreadable_base_blob_is_full`: a missing base ledger blob and a missing base report blob each refuse the delta round with their reason. | sed:s/return committedBytes\(root, rev, EVENTS_REL\) \?\? Buffer\.alloc\(0\);/return Buffer.alloc(0);/ in .aai/scripts/lib/recheck.mjs reads every ledger blob as empty | green |
| TEST-7958 | Spec-AC-04 | integration | tests/skills/test-aai-intake-doc-pr.sh | `bash tests/skills/test-aai-intake-doc-pr.sh test_7958`: an intake that replaces the ledger with its one line is refused when the base blob is missing; an intake on a base without a ledger still passes. | sed:s/committedBytes\(cwd, rev, rel\)/null/ in .aai/scripts/lib/intake-doc.mjs reads every blob as absent | green |
| TEST-7959 | Spec-AC-05 | inspection | tests/skills/test-aai-reconcile-telemetry.sh | `bash tests/skills/test-aai-reconcile-telemetry.sh test_7959_wiring`: profile entry, suite-map rows and the exit 3 line of `SKILL_PR` step 2b. | sed:s/lib\/git-blob\.mjs/lib\/git-gone.mjs/ in .aai/system/PROFILES.yaml drops the profile entry | green |

Material untested risk: another process that appends to a source ledger between the second read and the write can lose that append; the window existed before and is now a few system calls long. Windows checkouts are covered only by git's own conversion. A ledger over 64 MiB is refused by name, not processed.

## Verification

- RED: each test exits non-zero on origin/main code with only the test files added. Logs under `docs/ai/tdd/spec-large-ledger-loses-committed-lines/`.
- GREEN: every Test Plan command exits 0; the five owning suites pass whole.
- Selected suites plus CORE between rounds; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.

## Evidence contract

TDD: stored RED and GREEN logs per test, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, one code review over the inline review scope.
