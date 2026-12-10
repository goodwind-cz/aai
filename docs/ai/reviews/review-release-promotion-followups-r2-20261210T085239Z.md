# Code review (re-review after remediation): release-promotion-followups

```yaml
review:
  scope: a6c3da8b..057ead09 (remediation delta on fix/release-promotion-followups); prior full-scope review docs/ai/reviews/review-release-promotion-followups-20261210T084907Z.md
  spec: docs/specs/SPEC-0362-spec-release-promotion-followups.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "no code or test change in the delta (git diff --quiet a6c3da8b..057ead09 -- .aai tests); prior walk stands; mutation-gate GATE PASS" }
      - { ac: Spec-AC-02, call: compliant, citation: "unchanged; prior walk stands" }
      - { ac: Spec-AC-03, call: compliant, citation: "unchanged code; D2 text now matches identityEnv (release-promotion.mjs:133-139, per-field env || config)" }
      - { ac: Spec-AC-04, call: compliant, citation: "unchanged; prior walk stands" }
      - { ac: Spec-AC-05, call: compliant, citation: "docs/product/release-command-finish.md:74-75 reworded; TEST-6564 green on re-run; spec-amend list --strict rc 0; spec-lint rc 0 on both specs" }
      - { ac: Spec-AC-06, call: compliant, citation: "unchanged; prior walk stands" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "TEST-6562 identity isolation on a CI Linux runner with no global identity (carried from round 1)",
        closes_with: "the PR's Linux CI run" }
    - { claim: "Preview writes nothing inside submodule checkouts (carried from round 1; code reading only)",
        closes_with: "a per-submodule show-ref/count-objects assertion in TEST-6560" }
  overall: pass
```

security_relevant: false

## Scope

Delta `git diff a6c3da8b..057ead09`: product doc (2 bullets), SPEC-0353 Spec-AC-03 row, this ride's spec D2 and D4, two spec_amendment records with their fu-amend trackers, telemetry appends. No file under `.aai/` or `tests/` changed.

## Round-1 findings: resolution

- NB-1 (submodule-config dry-run claim): resolved. The product doc and D4 now say the dry-run shows only a missing or ambiguous `.gitmodules` URL as BLOCKED and a climbing relative URL is found only at `--confirm`. Matches the code: `previewPromotion` calls `gitlinks()` (which throws promotion-submodule-config for missing/ambiguous URL, caught into a BLOCKED line) and never calls `resolveUrl()`; `promoteRelease` calls `resolveUrl()` in step 1, before any push.
- NB-2 (identity per field): resolved. Doc and D2 now state name from `GIT_COMMITTER_NAME` else `user.name`, email from `GIT_COMMITTER_EMAIL` else `user.email`, each on its own, refusal when either is missing. Matches `identityEnv` (`process.env.X || get(key)`; an empty env value falls back to config, consistent with "else").
- NB-3 (SPEC-0353 AC-03 lists skipped): resolved. The row now lists up-to-date, fast-forward, merge or unknown, and says skipped is decided only at `--confirm`, consistent with amended D7 and the code.

## Ledger records

- `spec_amendment` on SPEC-0353 (what: AC-03 mode list without skipped) matches the AC-03 row edit; tracked by `fu-amend-release-promote-target-2-ae799b`.
- `spec_amendment` on this ride's spec (what: D2 per-field identity, D4 BLOCKED only for missing/ambiguous URL) matches the D2/D4 text edits; tracked by `fu-amend-release-promotion-followups`.
- `frozen_sha256` restamped on both specs; `spec-amend list --strict` exits 0.
- EVENTS.jsonl, decisions.jsonl and test-runs.jsonl at 057ead09 keep a6c3da8b's bytes as an exact prefix; `git ls-files -ci` is empty.

## Checks run

- `node .aai/scripts/spec-amend.mjs list --strict` rc 0.
- `node .aai/scripts/spec-lint.mjs --path` on both specs: rc 0, rc 0.
- `node .aai/scripts/mutation-gate.mjs --spec docs/specs/SPEC-0362-spec-release-promotion-followups.md` rc 0 (GATE PASS, 7 rows).
- `bash tests/skills/test-aai-release-finish.sh test_6564_promotion_docs_reconciled` PASS.

## INFO (non-gating, no new finding)

- The preview reads `.gitmodules` from the release base tree, while `--confirm` reads it from the promoted tree (`ws.next`, a merge in merge mode). A `.gitmodules` defect present only on the target side would therefore also surface only at `--confirm`. This is existing behaviour from before this ride; the new wording ("the dry-run shows a missing or ambiguous URL") remains accurate for the tree it reads. No disposition needed.

## Warning dispositions (H6)

No open WARNINGs: NB-1, NB-2 and NB-3 are remediated in-tree at 057ead09.

## Next steps

Proceed to PR.
