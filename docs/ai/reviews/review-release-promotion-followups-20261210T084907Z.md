# Code review: release-promotion-followups

```yaml
review:
  scope: origin/main...HEAD (fix/release-promotion-followups, HEAD a6c3da8b; commits 4a3051aa, 83fdb7aa, a6c3da8b)
  spec: docs/specs/SPEC-0362-spec-release-promotion-followups.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/release-promotion.mjs:287-295 (missing tracking ref joins the unknown branch, the skipped line is gone); TEST-6560 + TEST-6452 green on re-run; RED log red-6560.log; mutation-TEST-6560/6452 RED" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "release-promotion.mjs:292 verify-only suffix, no push-order entry when promote_submodules off; TEST-6561 green; mutation-TEST-6561 RED" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "identityEnv release-promotion.mjs:133-139 unchanged; refusal precedes every push (promoteRelease step 1); TEST-6562 green on re-run (empty GIT_CONFIG_GLOBAL, NOSYSTEM, local identity unset, precondition probe asserted); mutation-TEST-6562 RED" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "tests/skills/test-aai-release.sh check('TEST-6563') + wrapper test_6563_manual_tagging_promotion, ownSelector extended so it runs once; green on re-run (3 s); mutation-TEST-6563 RED" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "docs/product/release-command-finish.md:63,74-77; .aai/SKILL_RELEASE.prompt.md:87-89; SPEC-0353 D7 amendment; spec-amend list --strict rc 0; +89 B credited in prompt-diet-ledger.sh, TEST-012 (81778), TEST-3278 (+89), TEST-3534/084/109 (5605) and measured 5516 -> 5605; TEST-6564, TEST-012, TEST-3278, TEST-3534 green on re-run" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "CHANGELOG.md:33 heading; TEST-6565 (test-aai-release-cut.sh) green on re-run; mutation-TEST-6565 RED" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/product/release-command-finish.md, line: 75,
          issue: "promotion-submodule-config bullet says 'the dry-run shows it as a BLOCKED line', but the preview only runs gitlinks() (missing/ambiguous URL); it never calls resolveUrl(), so the relative-URL-climbs-above-origin variant is caught only at --confirm. Spec D4 carries the same overstatement.",
          failure_scenario: "origin https://host/repo, .gitmodules url ../../x for a pinned submodule: --dry-run prints an ordinary plan with no BLOCKED line; --confirm then refuses promotion-submodule-config after the release is merged and tagged. An operator who trusted the doc saw no warning." }
      - { rank: NON-BLOCKING, file: docs/product/release-command-finish.md, line: 74,
          issue: "promotion-identity bullet says the refusal happens when 'neither user.name and user.email nor GIT_COMMITTER_NAME and GIT_COMMITTER_EMAIL' is set; identityEnv resolves name and email independently (env || config per field), so a mixed source is accepted.",
          failure_scenario: "user.name set in config, user.email unset, GIT_COMMITTER_EMAIL exported: neither pair is complete so the doc predicts a refusal, but the merge commit is written with config name + env email." }
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-0353-spec-release-promote-target.md, line: 184,
          issue: "The amendment updated D7 and the TEST-6452 row but Spec-AC-03 still lists 'skipped' among the dry-run's per-repository modes, contradicting the amended D7 ('the preview never reports skipped').",
          failure_scenario: "A later docs-audit verify of SPEC-0353 or a future implementer reads AC-03 as the contract and restores a skipped line in the preview (or flags the current code as non-compliant)." }
  cannot_verify:
    - { claim: "TEST-6562 identity isolation holds on a CI Linux runner with no global identity",
        closes_with: "the PR's Linux CI run of test-aai-release-finish.sh; by reading, GIT_CONFIG_GLOBAL (overrides both ~/.gitconfig and XDG) + GIT_CONFIG_NOSYSTEM + local unset leave only GIT_CONFIG_PARAMETERS/GIT_CONFIG_COUNT injection uncontrolled, and the precondition probe would fail loudly rather than pass vacuously" }
    - { claim: "The preview writes nothing inside submodule checkouts (AC-01 'refs, objects and FETCH_HEAD unchanged')",
        closes_with: "TEST-6560 snapshots refs/objects/FETCH_HEAD of the workspace only (snapshot() skips nested .git dirs); submodule-side no-write rests on code reading (only rev-parse, cat-file -e, merge-base run in submodules). A per-submodule show-ref/count-objects assertion would close it." }
    - { claim: "Full-suite runtimes stay under the 900 s per-reader bound",
        closes_with: "validation report docs/ai/reports/VALIDATION-release-promotion-followups-20261210T084500Z.md (not re-run here per dispatch)" }
  overall: pass
```

security_relevant: false

## Scope

- Diff: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/release-promotion-followups` (18 files, +496/-24).
- Spec: `docs/specs/SPEC-0362-spec-release-promotion-followups.md` (frozen, ceremony 2). Intake: `docs/issues/ISSUE-0149-release-promotion-followups.md`.
- Dispatch note: the dispatch listed focus areas only; it did not pre-rate severity, predict findings or exclude scope. The full scope was reviewed.

## Code reading: previewPromotion

- Every submodule branch, checked by reading `release-promotion.mjs:263-302`:
  - no `.git` in the submodule dir: `checkout=''`, `local=false`, `t=''`, short-circuit to unknown; `verify()` is never run in a non-repo dir.
  - checkout resolving to the workspace (no own `.git`): `local=false`, unknown, as before.
  - checkout present, pin missing: unknown, as before.
  - checkout + pin, missing `origin/<target>` or `origin/<source>`: unknown (was `skipped`); listed in the push order when `promote_submodules: on`, verify-only suffix when off.
  - all present: unchanged mode computation.
- The removed `if (!s || !t) return unknown;` in `describe` is dead after the change (only caller passes `link.pin` and a non-empty `t`); no unreachable leftovers remain.
- No write: the preview still runs only `ls-remote` (workspace), `rev-parse`, `cat-file -e`, `merge-base`, `ls-tree`, `config --blob`. Git read count per submodule unchanged.
- `--confirm` path (`promoteRelease`) is byte-identical to origin/main; `skipped` remains its outcome only.

## Tests

- Re-run here, all green: node TEST-6452/6560/6561/6562 (4 pass, 0 fail); `test_6564_promotion_docs_reconciled`; `test_6565_changelog_entry`; `test_6481_split_partition`; `test_3534_rfc_and_skill`; `test_012_growth_sum_matches_ledger`; `test_3278_canon_wording`; `test_6563_manual_tagging_promotion`.
- `mutation-gate.mjs --spec` GATE PASS (7 rows); every mutation record verdict RED; RED logs present for 6560, 6452, 6564, 6565.
- TEST-6563 wiring: `ownSelector` now matches TEST-6563, so the `all` pass skips it and the wrapper runs it once; TEST-085 enforces that a wrapper id matches ownSelector and is called from `main()`.
- TEST-6560 is a real RED for the old code: `vendor/module` (single-branch clone) printed `skipped`; the confirmed run proves the remote had both branches (`fast-forward master -> pin`) and that `skipped` survives at `--confirm` for `vendor/plain`.
- TEST-6562: refusal arrives at the workspace merge in step 1 of `promoteRelease`, before any submodule is even resolved; the "submodule unchanged" assertion is therefore true by ordering. Journal key `promotion` matches `release-finish.mjs:102,712`, so `=== undefined` is not vacuous.
- Portability: TEST-6564 uses `/usr/bin/grep` with fallback, fixed-string greps; TEST-6565 is a `LC_ALL=C awk` ERE with POSIX classes; no bash-4 constructs added. Commit a6c3da8b splits a one-liner so the degenerate-pass ratchet does not read the function name `..._not_skipped` as a "skipped" pass message: a false-positive workaround, the pass message itself is unchanged in meaning.

## Docs truthfulness

- Product doc dry-run paragraph: matches the code (one `ls-remote` probe, fallback on failure, no fetch, unknown cases, skipped only at `--confirm`).
- Ten refusal causes: the code raises exactly ten distinct causes (grep of `promotionError('...')`), all ten now named in the product doc and SKILL_RELEASE. `promotion-git` (first error line, redacted) and `promotion-verify` (target lacks merge / tag does not peel) match `run()`/`redact()` and lines 248-251. Exceptions: NB-1 and NB-2 above.
- SPEC-0353 D7 amendment matches the code; NB-3 for the untouched AC-03 row.
- CHANGELOG entry: every statement matches the code.

## Ledgers

- decisions.jsonl: the D7 spec_amendment (+ its fu-amend tracker), two measurement amendments on this spec (File path cells; TEST-6565 suite move) and three follow_up_status done records. Each amendment's text exists in the spec files (verified by reading Test Plan cells, Scope item 4 and SPEC-0353 D7). The three closed follow-ups are the intake's three items.
- EVENTS.jsonl, decisions.jsonl, test-runs.jsonl: origin/main bytes are an exact prefix of HEAD. `git ls-files -ci` is empty; no docs/ai/tdd file is committed.
- The worktree carries uncommitted appends to EVENTS.jsonl and test-runs.jsonl (from test runs, including this review's targeted runs); expected telemetry.

## Warning dispositions (H6) — recommended, the orchestrator records

- NB-1 (submodule-config dry-run claim): remediate-in-tree — narrow the sentence to "a missing or ambiguous URL shows as a BLOCKED line in the dry-run; a relative URL that climbs above origin is caught at `--confirm`", with a measurement-class `spec-amend add` for D4's matching sentence. Alternative: follow-up P3 `suggested: fu-promo-submodule-config-preview-claim`.
- NB-2 (identity per-field fallback wording): remediate-in-tree — "a name and an email, each from `GIT_COMMITTER_NAME`/`GIT_COMMITTER_EMAIL` or else from `user.name`/`user.email`". Alternative: follow-up P3 `suggested: fu-promo-identity-doc-per-field`.
- NB-3 (SPEC-0353 AC-03 lists skipped): remediate-in-tree via a second disclosed `spec-amend add` on SPEC-0353 (drop `skipped` from the AC-03 mode list). Alternative: follow-up P3 `suggested: fu-promo-spec0353-ac03-skipped`.

## Next steps

- Orchestrator records the three dispositions, then proceeds to PR. None of the findings blocks merge.
