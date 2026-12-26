```yaml
review:
  scope: origin/main...HEAD (601ed5c9), whole range, round 2 of the second code review (ROUND 8 of the ride)
  spec: docs/specs/SPEC-0408-spec-typed-scope-and-waiver-writes.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-001/002 green in my own run of tests/skills/test-aai-typed-writes.sh (rc 0, 11 tests); list round trip through PyYAML and both readers incl. '#', ': ', quotes, NBSP, BOM, U+FFFF, null/~/yes; 117 real STATE files written with --scope-path, none refused, none changed outside scope/scope_ref_id/updated_at_utc (one without code_review block gets one, as on main)" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-003/004; lib/review-scope.mjs:55-90; comment between items now unreadable-and-named (repro below); see NB-2 for a wording gap" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-005/008; manual run of 13 --scope texts against a fixture with spaced/comma names: refusals and stored neighbours as specified" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-006; waiver written for CHANGE-n and slug refs, after another ride's flush, UTF-8 CRLF STATE kept CRLF (116/116 lines)" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-007; subagent -> exit 3 STATE unchanged; fail in last_validation or only in the ride's own record -> exit 1; authority containing a record sentinel without '[' is stored and read back faithfully" }
      - { ac: Spec-AC-06, call: cannot-verify, citation: "pwsh 7 run green inside TEST-010; Windows PowerShell 5.1 only in the windows-5_1 job (disclosed)" }
      - { ac: Spec-AC-07, call: compliant, citation: "TEST-009; docs/rfc/RFC-0016...md phase table" }
      - { ac: Spec-AC-08, call: compliant, citation: "TEST-011; ledger row full sweep test-20261225-214924 rc 0 at c72c6de9 (only ledger commits since); sweep not repeated here, as ordered" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to a Will do item (typed writes + readers, RFC-0016 status), its tests/registrations/generated files, or the one announced behaviour change (ambiguous scope refused at write)" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/USER_GUIDE.md, line: 3020, issue: "NB-1 'any file name' / heading 'Review scopes with any file name' also in docs/product/typed-review-scope-and-waiver.md:12,16 and CHANGELOG.md:33 states more than the code does", failure_scenario: "a file named a\\b.md (valid on POSIX), ' lead.md' or a name with a control character is refused by --scope-path (scopePathProblem, review-scope.mjs:97-110); the same product page lists the refusals under Interfaces, the opening sentence does not" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/product-doc-decision.mjs, line: 144, issue: "NB-2 for a text scope the two readers return the same entries, but the product-doc reader then drops tokens scopePathProblem refuses (../x.md, /abs.md, a\\b.md), not only tokens starting with '-' as D3 says; check-committed-scope keeps them and reports them as not on disk", failure_scenario: "STATE text scope 'a.md ../x.md /abs.md a\\b.md -flag b.md': product-doc files = [a.md, b.md]; check-committed-scope --from-state checked 2, degraded names ../x.md, /abs.md, a\\b.md, -flag. Loud on one side, silent on the other; Spec-AC-02 wording 'the same paths' is wider" }
      - { rank: NON-BLOCKING, file: CHANGELOG.md, line: 38, issue: "NB-3 'It refuses while the ride has a recorded pass or fail' is narrower than the code: last_validation.status pass/fail for ANY ride also refuses (validation-waiver.mjs write: 'last_validation records <s> for <ride>')", failure_scenario: "ride-two PASS recorded and unflushed, focus ride-one: command refuses; the changelog sentence suggests it would write. The product page (line 'a pass or fail recorded last or for this ride') is accurate" }
  cannot_verify:
    - { claim: "both writes round-trip under Windows PowerShell 5.1 (Pester file, native-call quoting, stdin from the 5.1 pipeline, UTF-16 Out-File)", closes_with: "green windows-5_1 job on the pull request; Pester file read for 5.1 pitfalls, none found (ASCII only, no -Encoding utf8NoBOM, files for text, Should used as in the other Pester files)" }
    - { claim: "the RFC-0016 phase B evidence (Azure and no-atomic server probes)", closes_with: "probe logs or a repeat against such servers; only the table and the merged changes were read" }
    - { claim: "the 426-file measurement quoted in the spec residual risks", closes_with: "a repeat on that corpus; I measured 117 files of this machine: 111 accepted by readVerdicts, 6 refused (2 hand edits with keys no AAI version writes, 1 free-text comment, 1 old invalid 'work_items:' twice, 1 file without last_validation, 1 stray top-level key), all hand-edited or old-version shapes" }
    - { claim: "the full sweep result", closes_with: "a repeat; only its ledger row was read, my own run was the typed-writes suite alone" }
  overall: pass
```

# Code review: typed-scope-and-waiver-writes, round 2 of the second review

security_relevant: true

Scope: `git diff origin/main...HEAD` at 601ed5c9, the whole range. Spec: SPEC-0408-spec-typed-scope-and-waiver-writes (frozen, ceremony level 3). Reviewer model claude-sonnet-5-5 (the implementer was claude-opus-5-6). The dispatch characterised no finding and excluded no area; the brief states the owner limit of 2026-12-25 and the severity rule, which I applied as given.

## Round 1 findings, checked

- B1 (a comment between list items read in part): fixed. With `# reviewed` at column 0 between two items, `check-committed-scope --from-state --strict` now exits 1 with "code_review.scope is not readable (lines after the value may still belong to it ...); nothing from it is used", and `set-code-review` refuses the rewrite and writes nothing. Reproduced with the first reviewer's repro adapted to my fixture (the repro stops after the first variant because the second write is refused, which is the intended behaviour).
- B2 (a recorded FAIL of the ride waived): fixed. The first reviewer's sequence (ride-one FAIL, ride-two PASS flushed, focus ride-one, waiver write) now exits 1 with "the record of ride-one holds status: fail" from `--keep-verdict`; STATE unchanged; the gate stays closed. Also tried: FAIL set directly in last_validation (exit 1, "a waiver never replaces a verdict").

## Reviewed afresh (reproduced in my own fixtures, nothing found blocking)

- Round 8 code: `append-run --note ""` and `--note "   "` leave out the note; `--note $'x\ry'` is written as two lines; a `note: >-` without text (old versions) and `note: >-  ` with trailing blanks behave as specified (first accepted, second refused with the line named). `textFieldLines` is also used by metrics-flush for notes; its output for text without a bare CR is unchanged.
- Tool-written STATE damaged or refused (BLOCKING class): wrote scope (list, text, clear) and the waiver into STATE files holding tool-written hard values (quotes, `: `, `#`, `[x]`, `{a: b}`, `- a`, unterminated `"`, a line `scope: nope` inside notes, report paths with quotes, folded multi-line notes); each result is valid YAML (PyYAML) and differs only in the named entries. 117 real STATE files: 0 refused by the scope write, 0 damaged.
- Waiver after a real flush of another ride (metrics-flush full reset, new ride, append-run): accepted, exit 0; slug refs work.
- Authority and reason text: `a]b [c`, trailing backslash, a record sentinel without `[`, `Owner authority:` inside: stored exactly and read back through the gate; `[AAI-VALIDATION-` anywhere is refused before the write.
- Single-writer: `AAI_ROLE=subagent` gives exit 3, STATE byte-identical. Writes go through state.mjs's atomic tmp+rename with the raw-content check, and `--keep-verdict` is evaluated on the lines the same call writes back.
- Hand-edited scope shapes (tag, spacing before the colon, duplicate key, folded value with an inner comment, invalid UTF-8, mixed line endings) refuse with exit 1 and no change. Several other hand shapes (a multi-line quoted value, a flow list, `|+`) are rewritten and exit 0 with valid YAML; that is the owner-chosen limit of D1 and falls under the severity rule, not a finding.
- Readers: a text scope and a list read to the same entries in both scripts; `main...` is a range again; `-dash.md`, `x/`, `null`, `~`, `yes` survive as literal list paths. Files outside the two readers (`ride-handoff`, `metrics-flush`, `check-role-output`) were checked for scope access; none reads the field other than as a block of lines (the `scope` in check-role-output is the result block's own).
- Partial layer update: review-scope.mjs and every script that imports it or the new state-engine exports are all in the `core` list of PROFILES.yaml (lines 197, 196, 266, 281, 290, 322, 333); a partial update would fail loudly at import, not read wrongly.
- Windows PowerShell 5.1 (read only): file is ASCII, text goes by file or stdin, UTF-8 with mark and UTF-16 with mark are covered, and the workflow path lists now name every script the Pester file runs.
- Universal test names ("never read in part", "a recorded verdict is never turned into a waiver"): I tried a comment inside the list, blank line inside the list (unreadable, named), a FAIL only in the ride's own record, a FAIL in last_validation of another ride; no counterexample on any shape the waiver accepts.

## Stated bound, judged

Control characters and U+0085/2028/2029 passed to other state.mjs commands are stored as given, as on main; the waiver command refuses lines holding the last three in `last_validation`/`metrics`. I accept it as a disclosed pre-existing bound: it does not damage a tool-written file from this change, it is tracked as `fu-state-text-control-characters`, and the waiver refusal is the safe direction. The scope write is not affected because `--scope` refuses control characters and Zl/Zp.

## Does the waiver command make owner approval easier than today?

No. Today anyone with state access can type a `by=operator` record in `set-validation --notes` with no other text. The command asks for more: all five elements, an authority text for `by=operator` (a claim, not evidence, as the spec says), refuses a recorded pass/fail on the ride or in last_validation, requires the ride in focus, and the same single-writer guard applies. Replaced notes are printed.

## NON-BLOCKING findings and recommended dispositions

- NB-1 (P3): "any file name" overstates; names with a backslash, outer whitespace or control characters are refused. Disposition: remediate in tree by saying "file names with spaces, commas ... (a few characters are refused, see below)" in USER_GUIDE.md:3018-3020, the product doc lines 12 and 16 and the CHANGELOG heading line 33, or accepted residual: the product page lists the refusals under Interfaces and no false record is left in a ledger. Orchestrator records it.
- NB-2 (P3): the product-doc reader ignores more text tokens than D3 names. Disposition: promote to a follow-up (suggested id `fu-product-doc-reader-token-filter`, not filed by me) or amend D3 and Spec-AC-02 wording to "same entries"; no data is lost because check-committed-scope names every such token.
- NB-3 (P3): CHANGELOG.md:38 wording. Disposition: remediate in tree, one sentence: "while last_validation or the ride's own record holds a pass or fail".

accepted residual: NB-1 and NB-3 are wording only, no behaviour bite and no false ledger record; NB-2 is a P3 assurance gap with a loud counterpart reader.

## Next steps

Fold NB-1 and NB-3 in tree if the owner wants the words exact; decide NB-2. Nothing blocks merge from this review. The windows-5_1 job must go green before Spec-AC-06 moves to done.
