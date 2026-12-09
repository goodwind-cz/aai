# Code review (pass 2) — azure-release-merge-subject (GitHub issue #635)

```yaml
review:
  scope: "uncommitted working tree vs HEAD 29fd7ff444623875bf2ff865dcd5eeaf364f8af9 (origin/main), paths .aai/scripts/release-finish.mjs .aai/scripts/release-cut.mjs .aai/scripts/aai-release.mjs .aai/scripts/aai-release.sh .aai/scripts/aai-release.ps1 .aai/SKILL_RELEASE.prompt.md tests/skills/lib/aai-release.test.mjs tests/skills/test-aai-release-cut.sh docs/USER_GUIDE.md docs/product/release-command-finish.md CHANGELOG.md plus the untracked intake and spec drafts; delta focus = proof e4538044 -> deefc0ea"
  spec: docs/specs/SPEC-0351-spec-azure-release-merge-subject.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: "release-finish.mjs audit() Azure-gated AZURE_MERGE_SUBJECT unchanged since pass 1 (proof diff e4538044..deefc0ea touches only runCli/resumeSince); TEST-5411 pass (reviewer re-run)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "GitHub #N forms and non-Azure null gate unchanged since pass 1; TEST-5412 pass (reviewer re-run)" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "release-finish.mjs:211 exclude=[history.previous,since] unchanged; TEST-5413 pass (reviewer re-run)" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "release-finish.mjs:201-207 resolveSince refusals unchanged; TEST-5414 pass (reviewer re-run)" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "release-finish.mjs:704-719 journal/resume identity unchanged; new :862-863 resumeSince makes the printed Resume line carry the journaled baseline (else the operator's); TEST-5415 pass incl. three new Resume assertions, each bound by a reviewer mutation (see Evidence)" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "aai-release.mjs grammar/forwarding unchanged since pass 1; TEST-5416 pass (reviewer re-run)" }
      - { ac: Spec-AC-07, call: compliant,
          citation: "TEST-5417: validation round 3 full sweep on the identical bytes rc 0, 146 PASS / 2 SKIP / 0 FAIL (docs/ai/reports/VALIDATION-20261209-0158-azure-release-merge-subject.md); all 13 scoped files cmp-identical to proof deefc0ea" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/release-finish.mjs, line: 863,
          issue: "resumeSince's bare-word allowlist adds `~` and `^` (the version allowlist on the same Resume line does not). Under zsh with EXTENDED_GLOB those are glob operators, so an unquoted operator ref containing `^` makes the printed Resume line fail to run.",
          failure_scenario: "Operator on zsh with `setopt extendedglob` runs a remote `--confirm --since main^`; a pre-journal refusal (e.g. missing-notes) prints `Resume: ... --confirm --since main^`. Pasting it gives `zsh: no matches found: main^` (reviewer probe: rc 1) and nothing runs. Fails loud, never widens the audit; after the journal exists the value is a 40-hex SHA and the issue cannot arise." }
  cannot_verify:
    - { claim: "Azure Repos writes merge-commit subjects exactly as `Merge pull request <N> from <src> into <target>` (carried from pass 1).",
        closes_with: "A live Azure Repos merge-commit completion (existing registry item for a live Azure proof on first adoption)." }
    - { claim: "PowerShell launcher end-to-end binding of -Since under Windows PowerShell 5.1 / pwsh -File, and the win32 branch of shellQuote on the new Resume suffix (only exercised by reviewer's isolated function probe, not by a test on Windows).",
        closes_with: "The Windows Pester leg on CI for the PR head." }
    - { claim: "TEST-5417 suite results (test-aai-release.sh, test-aai-release-cut.sh, test-aai-prompt-diet.sh) are taken from validation round 3, not re-run by the reviewer.",
        closes_with: "CI run of the three suites on the PR head." }
  overall: pass
```

security_relevant: false

## Scope and method

Worktree `/Users/ales/Projects/aai-worktrees/azure-release-merge-subject`, branch `fix/azure-release-merge-subject`, HEAD `29fd7ff4` (origin/main), change uncommitted. Spec read first, then the delta since pass 1.

Unchanged-scope check: all 11 scoped paths plus the intake and spec drafts are byte-identical (cmp) to the round-3 proof commit `deefc0ea`. `git diff e4538044 deefc0ea` over the scoped paths changes only four files: `release-finish.mjs` (+resumeSince, Resume suffix), `aai-release.test.mjs` (+3 Resume assertions in TEST-5415), `release-command-finish.md` (Azure sentence qualified), `CHANGELOG.md` (main's #639 entry). The other files in that proof diff (`check-role-output.mjs`, `test-aai-role-output.sh`, `test-aai-suite-reuse.sh`) are identical to `29fd7ff4` (base movement, not this change).

Dispatch note: the dispatch listed focus areas without pre-rating severity or excluding scope; the full scope was considered.

## Delta review

1. `resumeSince()` (release-finish.mjs:862-863): `record ? record.since : sinceRef`.
   - Precedence: once a journal is loaded (`record=loaded.data`, :704) or built in memory (:719), the journaled value wins; a journal with `since` null or absent prints no `--since`, which is the only resume the identity check (:709) accepts for it. Before any record exists the operator's raw `--since` is echoed. Correct per Spec-AC-05.
   - No `--since`: `sinceRef=''` and `record.since` null/undefined both yield `''`, so the Resume line is byte-identical to before.
   - Quoting (isolated function probe, darwin and win32): `0123abcd`, `HEAD~1`, `v1.2^` bare; `HEAD@{1}`, `a b` single-quoted; `it's` -> `'it'\''s'` (POSIX) / `'it''s'` (win32, PowerShell). A journaled SHA is always bare hex. See NB-1 for the `~`/`^` allowlist.
2. TEST-5415 Resume assertions: anchored `^...$` with the `m` flag; `baseline` is hex so the interpolated RegExp has no metacharacters. Reviewer mutations in a scratch rsync copy (no .git), each run of TEST-5415:
   - M1 `resumeSince` returns '' -> fail 1 (AssertionError).
   - M2 always the operator's `sinceRef` -> fail 1 (the `other` run prints `<sha>~1`).
   - M3 journal only (`record?.since`) -> fail 1 (the pre-journal `no-such-ref` line).
   All three branches of the new code are bound.
3. Product doc: the Azure sentence now names the remote audit and states the offline `--confirm --no-remote` cut reads those subjects as unnumbered. Closes pass-1 NB-2; matches the spec's Out of scope.
4. CHANGELOG: main's `fix: detached validation proof ...` entry kept verbatim above ours, 0 removed lines versus HEAD, per-entry `## [unreleased] — <title>` headings.
5. Ledgers: `docs/ai/EVENTS.jsonl` and `docs/ai/decisions.jsonl` keep HEAD's bytes as an exact prefix (cmp), 0 removed lines.

Pass-1 NB-1 (Resume line dropped `--since`): remediated by item 1, proven by item 2. Pass-1 NB-2: remediated by item 3.

## Evidence run by the reviewer

- `env -u AAI_ROLE node --test --test-name-pattern 'TEST-541[1-7]' tests/skills/lib/aai-release.test.mjs` (worktree): 6 pass, 0 fail.
- Mutations M1-M3 above (scratch copy `.../scratchpad/rv2-copy`, file restored and cmp-verified after each).
- `zsh -c 'setopt extendedglob; print -r -- main^'` -> `no matches found: main^`, rc 1; same word in default zsh, bash and pwsh prints literally.

## Findings and dispositions (H6)

- NB-1 (NON-BLOCKING, P3) release-finish.mjs:863 `~`/`^` in the bare-word allowlist. Recommended disposition: remediate-in-tree — drop `~^` from the character class so such refs are single-quoted like every other non-plain value (valid in POSIX shells and PowerShell); no test change needed (TEST-5415 uses a hex SHA and `no-such-ref`). If the orchestrator prefers not to reopen validation for it, it qualifies for disposition (d): accepted residual: zsh EXTENDED_GLOB users passing a `^`/`~` revision expression to `--since` get an unrunnable pre-journal Resume line; it fails loud, never widens the audit, and journaled baselines are bare SHAs.

## Next steps

Record the NB-1 disposition in `code_review.notes`, then proceed to the PR ceremony.
