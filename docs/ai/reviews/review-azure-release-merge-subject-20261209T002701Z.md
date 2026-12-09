# Code review — azure-release-merge-subject (GitHub issue #635)

```yaml
review:
  scope: "uncommitted working tree vs merge-base 29271bfd42e1a461c3b497ed23634ea45edfb379, STATE code_review.scope paths (.aai/scripts/release-finish.mjs .aai/scripts/release-cut.mjs .aai/scripts/aai-release.mjs .aai/scripts/aai-release.sh .aai/scripts/aai-release.ps1 .aai/SKILL_RELEASE.prompt.md tests/skills/lib/aai-release.test.mjs tests/skills/test-aai-release-cut.sh docs/USER_GUIDE.md docs/product/release-command-finish.md CHANGELOG.md) plus the untracked intake and spec drafts"
  spec: docs/specs/SPEC-0351-spec-azure-release-merge-subject.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: "release-finish.mjs:200,219-220 (AZURE_MERGE_SUBJECT gated on isAzure, before the GitHub forms); covered-set loop release-finish.mjs:228-231 now includes the Azure merge; TEST-5411 pass" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "release-finish.mjs:219 `azure?...:null`; GitHub `#N` forms unchanged at :221-225; TEST-5412 pass" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "release-finish.mjs:211-212 `git log <head> ^<prev> ^<since> --` (subset of the old prev..head range, cannot widen); release-cut.mjs:137,160,172 forward to audit; TEST-5413 pass incl. the tag-bounds case" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "release-finish.mjs:201-208 resolveSince refuses `since` (exit 20 via catch at :867) before any write; local cut runs check before branch creation (aai-release.mjs:191-193); TEST-5414 pass" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "release-finish.mjs:280 journalShape accepts absent/null/full SHA; :708-709 resume identity check; :715-720 fresh confirm resolves before journal write; :484 recut reuses record.since; TEST-5415 pass; reviewer probes: recut mutation reddens TEST-5415, a journal with the key deleted resumes to the verified tag" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "aai-release.mjs:44-45,53,60-62,71,80,101-105,264-278; TEST-5416 pass; reviewer probe: -S / -Si:abc bind since, -Since -Confirm refuses exit 1, -Since true is a value. Deviation: usage heads not extended (see INFO-1)" }
      - { ac: Spec-AC-07, call: compliant,
          citation: "TEST-5417: validation round 2 rc 0 for test-aai-release.sh, test-aai-release-cut.sh, test-aai-prompt-diet.sh (docs/ai/reports/VALIDATION-20261209-0023-azure-release-merge-subject.md); reviewed files byte-identical to proof commit e4538044 (cmp)" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/release-finish.mjs, line: 867,
          issue: "The finish's printed Resume line never carries --since; for a refusal before the journal exists (missing-notes, base-moved, since) the baseline is not journaled, so the verbatim resume drops it. The local check's resumeLine (release-cut.mjs:89-92) does carry it, so the two paths disagree.",
          failure_scenario: "Azure first release: `--confirm --since <baseline>` with one unnoted post-baseline commit refuses missing-notes and prints `Resume: node .../release-finish.mjs --root R --version v9 --confirm` (reviewer probe RVPROBE2 in scratch). After adding the notes the operator runs that line verbatim; the audit now covers the pre-baseline history and refuses again naming legacy commits. Fails safe (more refusal, never a wider pass), but the printed remedy is wrong." }
      - { rank: NON-BLOCKING, file: docs/product/release-command-finish.md, line: 63,
          issue: "'On Azure Repos the audit attributes both PR subject forms ...' is unqualified, but the offline audit (local `--confirm --no-remote` check, and a plan without an origin) never resolves the platform, so neither Azure form is recognised there (spec Out of scope; pre-existing for `Merged PR`).",
          failure_scenario: "An Azure user with merge-commit PRs reads this and runs the local cut `--confirm --no-remote`; the hashless merge stays unnumbered and its merged commits refuse missing-notes, contrary to the doc." }
  cannot_verify:
    - { claim: "Azure Repos writes merge-commit subjects exactly as `Merge pull request <N> from <src> into <target>` (single line, no refs/heads/ prefix, branch names without spaces).",
        closes_with: "A live Azure Repos merge-commit completion (existing open registry item for a live Azure proof on first adoption)." }
    - { claim: "PowerShell launcher end-to-end binding of -Since under Windows PowerShell 5.1 / pwsh -File (only the module parse and the sh/ps1 parity sed are exercised here).",
        closes_with: "The Windows Pester leg on CI running the launcher with -Since and -Since:<ref>." }
    - { claim: "TEST-5417 suite results are taken from the round-2 validation report, not re-run by the reviewer.",
        closes_with: "CI run of the three suites on the PR head." }
  overall: pass
```

security_relevant: false

## Scope and method

Worktree `/Users/ales/Projects/aai-worktrees/azure-release-merge-subject`, branch `fix/azure-release-merge-subject`, uncommitted diff against `29271bfd`. Every reviewed file is byte-identical to the validation proof commit `e4538044` (cmp). Spec read first, then the full diff in one pass. Ledger diffs (decisions.jsonl, EVENTS.jsonl) are pure appends (0 removed lines). No implementation of issue #636 (AAI-authored commit handling) appears in the diff.

Dispatch note: the dispatch listed focus areas without pre-rating severity or excluding scope; the full scope was reviewed regardless.

## Evidence run by the reviewer

- `env -u AAI_ROLE node --test --test-name-pattern 'TEST-541[1-6]' tests/skills/lib/aai-release.test.mjs` in the worktree: 6 pass, 0 fail.
- Scratch copy (rsync of the worktree, no .git) under the session scratchpad:
  - Mutation `audit(rolled.notes,true,newBase,record.since||null)` -> `...,null)`: TEST-5415 fails with `REFUSED: missing-notes — ... feat: legacy work`. So TEST-5415 really exercises the re-cut path with the journaled baseline.
  - RVPROBE: a journal stopped after `pushed`, with the `since` key deleted (old-journal shape): resume with `--since <sha~1>` refuses `identity ... (none)`, and resume without it finishes with the verified Azure tag. Closes validation NB-4.
  - RVPROBE2: the pre-journal missing-notes refusal under `--since` prints a resume line without `--since` (finding NB-1 below).
  - parseArgs probes (ps1): `-S abc` and `-Si:abc` -> since=abc; `-since true` -> since="true" (value, not bool-join); `-Since -Confirm` and bare `-Since` -> exit 1 `--since needs a value`.

## Correctness notes (no finding)

- Audit range: `git log <head> ^<prev> ^<since> --` equals the old `<prev>..<head>` when no baseline is given, and is always a subset otherwise, so the baseline cannot widen the audit. The trailing `--` prevents ref/path ambiguity.
- Covered set: for a numbered merge M inside the range, every commit in M^1..M^2 is reachable from M. If M is excluded by the baseline, so are those commits. If M is included, its diff against M^1 accounts for them. No commit is both uncovered and unaudited through this change.
- Azure-only gating is the same `isAzure()` used by `Merged PR`, and the platform is resolved only for online audits and the remote finish.
- Refusals happen before any write. Plan: the audit subprocess refuses. Local cut: `check` runs before any branch or worktree is created. Fresh remote confirm: `resolveSince` runs before the journal write (`atomicSave`, :720), and only the pre-existing run claim precedes it. Resume: refuses before any stage write.
- Journal additivity: `since` is optional (undefined, null or a full SHA). A fresh run without a baseline stores null.

## Findings

### NB-1 (NON-BLOCKING, P3): the finish's Resume line drops `--since` before the journal exists
`.aai/scripts/release-finish.mjs:867`. The failure scenario is in the YAML above. The failure is safe, because following the line can only refuse more, never pass wider. But the printed remedy is wrong, and it does not match the local path, which carries the flag (`release-cut.mjs:89-92`).
Recommended disposition: **remediate-in-tree**. When `sinceRef` is set and `record` is null (or `record.since` is unset), append ` --since <sinceRef>`, quoted the same way as the version, to the Resume line. Add a one-line assertion to TEST-5414 or TEST-5415. Alternative: promote to a follow-up (P3).

### NB-2 (NON-BLOCKING, P3): the product doc's Azure attribution sentence is unqualified
`docs/product/release-command-finish.md:63`. The failure scenario is in the YAML above.
Recommended disposition: **remediate-in-tree**. Change the sentence to "On Azure Repos the remote audit (plan with an origin, and `--confirm`) attributes ..." and add "the offline local cut audits them as unnumbered". Alternative: `accepted residual: doc scope matches the Azure publication section; the offline limitation predates this ride and is named in the spec Out of scope`.

### INFO-1: deviation from the spec implementation plan
The plan said to add `--since` "to both usage heads". The `FLAG_NAMES.*.head` strings (aai-release.mjs:44-45) are unchanged. The flag appears in its own usage line instead (:53), which meets Spec-AC-06 ("the usage SHALL name the flag"). This is listed as a deviation only. The SKILL_RELEASE usage block was also shortened (`v1.2.3` became `v1`) to stay byte-neutral on the prompt corpus (validation NB-5). The documentation remains accurate.

### INFO-2: test strength
- TEST-5411 has no negative control. An Azure merge attributed to PR 7 while the notes omit `#7` is not asserted to be NAMED. The existing `Merged PR` cases cover that classifier behaviour.
- TEST-5413, TEST-5414 and TEST-5415 fail for the intended reason: the spec mutation cells and the reviewer's re-cut mutation produce assertion failures, not infrastructure errors.

## Warning dispositions (H6)
- NB-1: remediate-in-tree (recommended); the alternative is a follow-up with the `fu-release-` prefix. The orchestrator records the choice.
- NB-2: remediate-in-tree (recommended); the alternative is the `accepted residual:` wording above.

## Next steps
Fold NB-1 and NB-2 in tree, or record their dispositions. Then run the PR ceremony. The orchestrator owns the rebase onto the current origin/main (validation NB-6), which must append to the ledgers.
