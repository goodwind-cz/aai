```yaml
review:
  scope: git diff origin/main...HEAD (head eb055806); main attention git diff 601ed5c9..HEAD
  spec: docs/specs/SPEC-0408-spec-typed-scope-and-waiver-writes.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01..03, call: compliant, citation: "unchanged since 601ed5c9 PASS; typed-writes.test.mjs 28/28 pass" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-006; waiver write now also refused on moved focus (state.mjs:1040-1041)" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-007 incl. new focus-race test; red log red-TEST-007-focus-race.log shows the test failing before the fix" }
      - { ac: Spec-AC-06, call: compliant, citation: "windows-5_1 job of PR 788 at ef3cb32d (disclosed; not re-run here)" }
      - { ac: Spec-AC-07..08, call: compliant, citation: "TEST-009, TEST-011; sweep at c72c6de9 (code since then is one check in state.mjs plus one test)" }
      - { ac: confirmed-scope, call: compliant, citation: "delta paths: state.mjs and its test = D4 write; spec/issue/product doc/CHANGELOG/USER_GUIDE/RFC row/ledgers = numbering and close ceremony; no unmapped path" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/state.mjs, line: 1040, issue: "the focus compare is a raw string compare (readScalar does not unquote or strip a comment) while the waiver script's readFocusRef does; the two readers differ on a hand-edited focus", failure_scenario: "STATE with `ref_id: \"ride-one\"` in current_focus: validation-waiver write passes its own check, state.mjs refuses `the ride in focus is \"ride-one\", not ride-one`, exit 1, nothing written (reproduced in tw-r3-rev/t2.yaml). Hand-edited shape, refused safely, per the severity rule NON-BLOCKING." }
      - { rank: NON-BLOCKING, file: .aai/scripts/validation-waiver.mjs, line: 681, issue: "`replaced notes:` prints block.notes read before the write; a note changed in between is not what was replaced", failure_scenario: "another writer changes last_validation.notes of a not_run block between line 660 and the state.mjs call; the printed text is stale, the write itself is correct. Cosmetic." }
  cannot_verify:
    - { claim: "Windows PowerShell 5.1 behaviour after eb055806", closes_with: "windows-5_1 job on the PR at the head; the change since ef3cb32d touches only state.mjs and a Node test" }
    - { claim: "full framework sweep at the head", closes_with: "CI on PR 788; the last local sweep was at c72c6de9" }
  overall: pass
```

# Code review (re-review after remediation), typed-scope-and-waiver-writes

Scope: `git diff origin/main...HEAD` at eb055806, main attention `601ed5c9..HEAD`. Spec SPEC-0408. No dispatch coaching in the brief beyond the stated severity rule.

## The change since 601ed5c9
- `state.mjs` `cmdSetValidation`, `--keep-verdict` branch: after the form and verdict check it reads `current_focus.ref_id` from `state.lines` and refuses (exit 1, nothing written) when it is not `--ref`. `state.lines` is the content this call writes back, and the commit already has the optimistic concurrency check, so the check cannot go stale. Correct.
- Callers of `--keep-verdict`: only `validation-waiver.mjs:671` (always passes `--ref`) and three test call sites, all with `--ref RIDE`. Without `--ref` and with a focus set, a direct call is now refused ("not named"); nobody uses that shape. No ordinary use is refused: I ran the whole test file, 28 of 28 pass; a plain fixture waiver writes (rc 0).
- Same gap elsewhere in the command: the form check, the verdict check and now the focus check all run on the lines written back. The remaining script checks (time, text, authority, flags) do not depend on STATE. No further gap found.
- Sentences changed (state.mjs header, CHANGELOG, product doc line 57, spec D4, USER_GUIDE, product-doc "a few names are refused") are true. I confirmed that a backslash and a control character in `--scope-path` are refused and a name with space and comma is stored. The red log shows the test failed before the fix.

## Findings
Both NON-BLOCKING, see the block above. Recommended disposition: the first as a follow-up (make state.mjs compare through `unquoteScalar` or share `readFocusRef`; hand-edited shape, refusal is safe); the second as accepted residual: cosmetic output of a replaced-notes line, no false record in STATE.

security_relevant: true

## Next steps
Merge-ready on this review; CI on the PR carries the full sweep and the 5.1 leg at the head. Nothing in the checkout was modified except this report. Scratch fixtures are in tw-r3-rev (small).
