```yaml
review:
  scope: "round 3 remediation delta: git show 0ad02992 (parent dbe9db5f). Overall verdict covers the full ride: c79c30b1 (round 1) + b3422a8c..dbe9db5f (round 2) + 0ad02992 (this round); files from the origin/main merge b3422a8c are out of scope."
  spec: docs/specs/SPEC-0350-spec-aai-authored-commits-no-notes.md (amended D6, D7, D7 disclosure 2026-12-09T02:37:29Z)
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: "TEST-6431 green (reviewer selector run). The remediation edits release-finish.mjs:245 only by adding diff flags; it adds no commit call site" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "TEST-6432 green (reviewer selector run); unchanged since round 1" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "TEST-6433 green (reviewer selector run); unchanged since round 1" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "release-notes-gate.mjs rule a1 unchanged by 0ad02992; TEST-6434 green" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "release-notes-gate.mjs:33 rule a2, release-finish.mjs:245; TEST-6435 green" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "release-notes-gate.mjs:33 `aai-(?!project-)`; TEST-6436 at tests/skills/lib/release-notes-docs.test.mjs:368,391,403 (aai-project-deploy case expected listed) and :418 (ratchet: no template skill uses aai-project-*); green; reverting the lookahead on a scratch copy fails TEST-6436 on the v7 case" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Rule a2 relieves the #636 reporter's real history",
        closes_with: "Run release-finish.mjs --audit in the reporter's main checkout and confirm that its vendored update and close commits leave the missing list. TEST-6435 is a synthetic mirror only. Carried from round 2." }
    - { claim: "Rule a2 works when the release runs from a fresh git worktree or clone of a gitignored-layer downstream",
        closes_with: "pinInCheckout reads <root>/.aai/system/AAI_PIN.md; a worktree of such a downstream has no .aai/, so a2 stays inert. This fails safe (the commits stay listed). Closed by an observed release from a worktree. Carried from round 2." }
    - { claim: "Windows/CRLF behaviour of TEST-6435/6436",
        closes_with: "A Windows CI leg. Carried from round 2." }
  overall: pass
```

security_relevant: false

# Code review round 3 (remediation re-review): aai-authored-commits-no-notes

## Scope and spec
- Remediation commit 0ad02992 (`git show 0ad02992`; parent dbe9db5f). It changes 7 files: release-finish.mjs, release-notes-gate.mjs, decisions.jsonl, the round-2 report, the product page, the spec, and release-notes-docs.test.mjs.
- The overall verdict covers the full ride: round 1 (c79c30b1), round 2 (951ae8b5, d079c3d7, dbe9db5f) and this commit. The origin/main merge files are excluded, as in round 2.
- Spec: docs/specs/SPEC-0350-spec-aai-authored-commits-no-notes.md. `spec-amend list --strict` exits 0, so the re-stamped `frozen_sha256` matches. spec-lint `--path` passes with 0 findings.
- Preflight: the worktree is on fix/aai-commits-no-notes and `git status --porcelain` was clean before and after the reviewer runs.
- Dispatch note: the dispatch named the round-2 findings to verify and suggested the mutation probe. It did not pre-rate severity or exclude any area. I reviewed the full remediation delta.

## Round-2 findings
- **BLOCKING-1 (a2 exempted `aai-project-*` project skills): resolved.**
  - The fix is release-notes-gate.mjs:33, `aai-(?!project-)[^/]+\/`.
  - The round-2 repro now returns `""` (listed) for `.claude/skills/aai-project-deploy/SKILL.md` and `.agents/skills/aai-project-x/SKILL.md`. `.claude/skills/aai-build/SKILL.md` stays `vendored layer update`.
  - RED proof, run on a scratch `git archive HEAD` copy: I reverted the lookahead to `aai-[^/]+\/`. `env -u AAI_ROLE bash tests/skills/test-aai-release-notes.sh test_6436` then exits 1 with `not ok 1 - TEST-6436 ... chore(aai): update vendored AAI to v7 plus an aai-project skill: expected listed=true`. With the fix in the worktree, the same selector passes.
  - The lookahead matches the existing project-owned rule in aai-sync.mjs:669 (`name.startsWith('aai-project-')`) and sync-harness-skills.mjs:309. Edge names such as `aai-project/` or `aai-projects/` are treated the same way by all three.
  - The new ratchet at the test's line 418 asserts that no template skill folder in this repository uses the reserved prefix. Without that assertion, a future template skill named `aai-project-*` would silently lose the exemption.
- **NB-1 (r2) (product page overstated a2's guarantees for a1): resolved.** docs/product/release-notes-gate.md:29 now scopes the "still listed" sentence to the gitignored case, names `aai-project-*`, and adds "With a tracked pin, the pin rewrite is the witness and any layer path counts." That matches rule a1 (LAYER_PATH, which includes the shims and `.github/`).
- **cannot_verify (`git show` colour/textconv): closed.**
  - release-finish.mjs:245 now passes `--no-textconv --no-color`.
  - Reviewer probe in a scratch repository with `color.ui=always` and a `*.jsonl` textconv (`tr a-z A-Z`):
    - Without the flags, the added line comes out as `ESC[32m+ESC[m...{"EVENT"...`, so CLOSE_EVENT would not match.
    - With the flags, the output is a plain `+{"event":"work_item_closed"}`.

## D7 disclosure vs code
The spec line for D7 now ends with: "`aai-project-*` is the name AAI tells projects to give their own skills, so those folders are excluded from the `aai-*` skill set and TEST-6436 covers one." This matches the regex at line 33 and the comment at lines 26-31. It is recorded as spec_amendment 2026-12-09T02:37:29Z (owner_signoff false, tracked_by fu-amend-aai-authored-commits-no-notes). spec-amend lists it as unsigned-tracked, so the owner's sign-off is still owed. That is the existing follow-up, not a new finding.

The exclusion covers only `.claude/skills` and `.agents/skills`. `.codex/skills/aai-project-x/...` stays exempt. That is consistent: stepIndex in aai-sync.mjs:863-871 copy-replaces those index trees wholesale, so a project skill there would be overwritten by the next sync anyway. Project-local entries live in `*.local`, which only the README path exempts.

## Reviewer runs
- Selectors test_6431 to test_6436 (`env -u AAI_ROLE bash tests/skills/test-aai-release-notes.sh <sel>`): all rc 0, PASS.
- Lookahead-revert mutation on a scratch copy: TEST-6436 fails (see above).
- Path probe of aaiAuthoredExemption and the git-show flag probe: see above.
- No full suite was run; a full sweep follows.

## Findings
None (BLOCKING or NON-BLOCKING) in the remediation delta. No new defect: the release-finish change only adds two read-only diff flags, and the gate change narrows an exemption, so any error fails safe by keeping a commit listed.

INFO (does not gate): the TEST-6436 row of the spec's Test Plan still describes "four that add a settings, CLAUDE.md, AGENTS.md or project-skill edit". The test now has five such cases. The v7 case is a project-skill edit too, so the row's claim stays true; only the count is stale.

## Full-ride status
- Round 1: NB-1 resolved in round 2. NB-2 promoted to fu-commit-inventory-shell-string-blind (P3). NB-3 resolved by D6/D7.
- Round 2: BLOCKING-1 and NB-1 resolved here.

No open WARNINGs remain. Both verdicts pass for the full ride scope.

## Warning dispositions (H6)
- r2 BLOCKING-1: remediated in tree (0ad02992; RED-proofed by the TEST-6436 v7 case).
- r2 NB-1: remediated in tree (0ad02992).
- r1 NB-2: fu-commit-inventory-shell-string-blind (already filed).
- Spec amendments D6/D7 and the D7 disclosure: fu-amend-aai-authored-commits-no-notes (owner sign-off owed).

## Next steps
Run the full sweep, then the PR. The three cannot_verify items stay visible for merge readiness. Owner sign-off on fu-amend-aai-authored-commits-no-notes is still owed.
