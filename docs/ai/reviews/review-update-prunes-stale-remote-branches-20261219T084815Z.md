```yaml
review:
  scope: "git diff origin/main...HEAD (origin/main 4e40416b, head 87378e38); round 2, remediation commit 87378e38 read in full"
  spec: docs/specs/SPEC-0390-spec-update-prunes-stale-remote-branches.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-update.mjs pruneOrigin/renderPrune, syncStep call after doctorReport; TEST-9441 rc 0 (rerun here)" }
      - { ac: Spec-AC-02, call: compliant, citation: "aai-update.mjs const args with '--refmap=' and '--no-recurse-submodules'; TEST-9442 (fixture now has overlapping +refs/heads/keep:refs/heads/local-keep and +refs/heads/*:refs/remotes/mirror/*), TEST-9447, TEST-9448 rc 0 (rerun here); mutation records 9447/9448 RED at target_sha256 672c3410 = current file" }
      - { ac: Spec-AC-03, call: compliant, citation: "dry-run returns before syncStep; TEST-9443 rc 0" }
      - { ac: Spec-AC-04, call: compliant, citation: "skip paths + outer try/catch; TEST-9444 rc 0 (5 arms)" }
      - { ac: Spec-AC-05, call: compliant, citation: "launchers byte-unchanged (git diff --stat empty for aai-update.sh/.ps1); TEST-9445 rc 0 with pwsh present; round-3 validation full sweep: update/parity/corpus suites PASS at 87378e38" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/SKILL_UPDATE.prompt.md relay step; TEST-9446 rc 0" }
      - { ac: D2-scope-text, call: compliant, citation: "round-1 non-compliance closed: D2 amended (contract line + --refmap=/--no-recurse-submodules prose), spec_amendment record class=contract, unsigned-tracked by fu-amend-update-prunes-stale-remo-0530e1 (open, P2 owner sign-off owed); B1 repro rc 0" }
      - { ac: confirmed-scope, call: compliant, citation: "aai-update.mjs -> Will do 1+2; SKILL_UPDATE, product doc -> Will do 2 relay (D7); tests, ledger, TEST-012/TEST-3998 -> Will do 3; CHANGELOG, USER_GUIDE -> Will do 3; intake/spec/INDEX/roadmap/EVENTS/decisions/reviews -> ceremony; extra fetch covered by the Behaviour changes line" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Real https/ssh fetch behaviour (credential helpers, ssh passphrase/host-key prompts on /dev/tty) ends within 120 s and leaves no lingering grandchild on Windows", closes_with: "manual run on Windows and macOS against an ssh origin with an encrypted key and no agent" }
    - { claim: "Windows git argv handling of pruneOrigin, incl. the empty-valued '--refmap=' element", closes_with: "Windows CI leg (Pester + node suite) green on 87378e38; reasoning below says Node passes it verbatim" }
    - { claim: "Behaviour on old git: --refmap (git >= 2.1) and negative refspecs (git >= 2.29); docs/TECHNOLOGY.md states no git minimum", closes_with: "a stated git floor in docs/TECHNOLOGY.md, or a CI leg on an old git; failure mode is a SKIP line, not a wrong write" }
    - { claim: "test-aai-update-check.sh TEST-003 real update against https://example.invalid triggers a DNS lookup of a reserved name (carried from round 1)", closes_with: "GIT_ALLOW_PROTOCOL=file in that suite, or acceptance as harmless" }
  overall: pass
```

# Code review (round 2): update-prunes-stale-remote-branches

security_relevant: false

- Scope: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/update-prune`, branch `change/update-prunes-stale-remote-branches`, origin/main `4e40416b`, head `87378e38`. Commit 87378e38 was read in full.
- Spec: `docs/specs/SPEC-0390-spec-update-prunes-stale-remote-branches.md` (frozen, amended once after round 1).
- Dispatch note: the dispatch named the round-1 findings to re-check and some regression angles to probe. That is focus, not a severity pre-rating or a scope exclusion. The full diff was reviewed.

## AC table walk

I re-ran all eight selectors in this review with `env -u AAI_ROLE bash tests/skills/test-aai-update-node.sh <selector>`. Each one gave rc 0: test_9441 through test_9448. pwsh is present at /opt/homebrew/bin/pwsh, so TEST-9445 ran both launchers.

Gates:
- `mutation-gate.mjs --spec ...` printed GATE PASS with 8 rows, degraded=0.
- `spec-lint.mjs --path ...` printed LINT PASS.
- `spec-amend.mjs list --strict` gave rc 0 and lists the new amendment as `unsigned-tracked`.

Mutation records for TEST-9447 (`'--refmap=', ` dropped) and TEST-9448 (`'--no-recurse-submodules', ` dropped) are RED. Their `target_sha256` of 672c3410 matches the current `.aai/scripts/aai-update.mjs`. The launchers are byte-unchanged.

## Round-1 findings re-checked

- **B1 is closed.** `bash docs/ai/reviews/review-update-prunes-stale-remote-branches-20261219T020405Z-repro-B1.sh <worktree>` gave rc 0 with "keep before: local work / after: local work".
  - TEST-9447 pins the same class with two refspecs: `refs/heads/keep:refs/heads/local-keep` (unpushed commit kept) and `+refs/heads/*:refs/remotes/mirror/*` (no mirror refs created).
  - The mutation that drops `--refmap=` turns it red.
- **N1 is closed.** `--no-recurse-submodules` is in argv. TEST-9448 sets `submodule.recurse=true` in the target config and shows the submodule's `refs/aai/marker` survives. Its mutation is RED.
- **N2 is closed.** The `extra` fixture of TEST-9442 now carries both overlapping refspecs, so TEST-9442's whole-ref comparison exercises the opportunistic-update path too.

## Regression probes

- **Prune with an empty refmap.** It still works. TEST-9441 and TEST-9445 remove gone-a and gone-b. git documents an empty `--refmap=` as "ignore configured refspecs, use only the command-line ones". Prune works from the command-line refspecs, which are the filtered origin-tracking ones.
- **Negative refspec together with `--refmap=`.** I ran a scratch fixture on git 2.54 with `^refs/heads/skip` configured and two branches deleted on origin. Result: `{"removed":2,"gone":[]}`. `refs/remotes/origin/skip` was kept and no error occurred.
- **Minimum git version.** docs/TECHNOLOGY.md declares no git floor; its Version Matrix has no git row.
  - `--refmap` exists since git 2.1 (2014) and `--no-recurse-submodules` since 1.7.x.
  - On an older git the fetch exits non-zero, so the update prints the existing `REMOTE-PRUNE SKIP fetch from origin failed` line and changes nothing.
  - This is not a defect. It is listed under cannot_verify.
- **Windows argv.** `aai-update.ps1` only runs `& node $Module @argv`. The git argv is built inside Node and passed to `spawnSync` as an array. `'--refmap='` has no space or quote, so Node's Windows command-line quoting passes it through verbatim. PowerShell never sees it. Not exercised on Windows here, so it is under cannot_verify.
- **Docs.** The product doc and the spec D2 command line match the code argv exactly. The product doc's claim "a local branch is never rewritten" is now backed by TEST-9447.

## Findings

No BLOCKING and no NON-BLOCKING findings.

INFO (does not gate), carried from round 1 and unchanged:
- POSIX `'\''` quoting in `renderPrune` is wrong for PowerShell users when a branch name contains `'`.
- If the post-fetch `for-each-ref` fails, the run over-counts `removed`.
- The SKIP line follows the doctor section without a blank line.

## cannot_verify

See the YAML block:
- real ssh/https prompts and credential helpers within the 120 s timeout, including lingering grandchildren on Windows;
- the Windows CI leg on 87378e38;
- older git (no floor stated);
- the TEST-003 DNS lookup of `example.invalid`.

## Warning dispositions (H6)

None open. Round-1 N1 and N2 were remediated in-tree in 87378e38. The spec amendment's owner sign-off is tracked by `fu-amend-update-prunes-stale-remo-0530e1` (open, P2). That item is the owner's to sign. It is not a review finding.

## Next steps

1. Record code review pass with `set-code-review`.
2. Before close, the owner signs the D2 amendment: `fu-amend-update-prunes-stale-remo-0530e1`.
3. Confirm the Windows CI leg is green on the PR head.
