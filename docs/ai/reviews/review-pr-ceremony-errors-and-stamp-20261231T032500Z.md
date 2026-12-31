# Code review: pr-ceremony-errors-and-stamp

```yaml
review:
  scope: git diff origin/main...HEAD, branch fix/pr-ceremony-errors-and-stamp, head c994b7ba45c5a7fc270d31e7411c01c43efffd28
  spec: docs/specs/SPEC-0432-spec-pr-ceremony-errors-and-stamp.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "allocate-doc-number.mjs PUSH_CAUSES.unsupported + explainReservationFailure; TEST-9971 green (ran, rc 0), names both refs, cause, remedy, and proves the remedy completes --reserve" }
      - { ac: Spec-AC-02, call: compliant, citation: "PUSH_CAUSES.permission; TEST-9972 green (hook with TF401027 plus a 9-row table)" }
      - { ac: Spec-AC-03, call: compliant, citation: "connection patterns + timeout branch in PUSH_ADVICE; TEST-9973 green (closed port, silent push shim at 3000 ms names AAI_DOCNUM_NETWORK_TIMEOUT_MS)" }
      - { ac: Spec-AC-04, call: compliant, citation: "classifyPushFailure returns unknown unless exactly one cause; TEST-9974 green incl. --reserve output and two-cause / free-text rows" }
      - { ac: Spec-AC-05, call: compliant, citation: "runNetworkGit sets LC_ALL=C for push; TEST-9975 green (translating shim, collision still retried, cause still named)" }
      - { ac: Spec-AC-06, call: compliant, citation: "close-work-item.mjs hasEmptyLink/fillEmptyLink in runStampPr; TEST-9976 green (first run fills doc and spec, no event added, second run byte-identical, four empty spellings)" }
      - { ac: Spec-AC-07, call: compliant, citation: "notStampable branch exits 2 naming the held value; TEST-9977 green (10 shapes, mixed pair leaves the empty half unchanged)" }
      - { ac: Spec-AC-08, call: compliant, citation: "RFC-0016 rows B and E and 'First measured baseline' with the no-comparison sentence; SKILL_PR.prompt.md:374; product doc; CHANGELOG; TEST-9978 green. Roadmap entry and RFC frontmatter close are announced for the close stage after this review" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to a Will do item: allocator, close script, pin, tests, SKILL_PR, product doc, changelog, RFC and the typed-writes pin of phase B (Will do 1 to 3); EVENTS, decisions, test-runs, INDEX are ceremony ledgers. docs/ai/roadmap.yaml is not yet changed: close stage" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/allocate-doc-number.mjs, line: 641, issue: "HTTP 401/403 from a push is classified permission, though a proxy or rate limiter can answer 403 for a reachable server", failure_scenario: "a corporate proxy answering 403 to the push shows 'sign in with an account that may create refs' instead of the proxy; the next step is misleading but Git's text is shown in the same warning and nothing is lost" }
  cannot_verify:
    - { claim: "The wording of real GitHub, Azure DevOps and ssh refusals matches the patterns", closes_with: "one live refusal of each kind, as the spec's residual risk already states; fu-azure-live-proof-on-adoption stays open" }
    - { claim: "Git on a Windows runner honours LC_ALL=C for push messages", closes_with: "the Windows CI leg of the doc-number-reservation suite" }
    - { claim: "Full-repo docs audit is CLEAN after the close", closes_with: "docs-audit --check --strict after the close step; doc-numbering TEST-013 fails now only on the expected false-open of this ride and of RFC-0016 (draft with 10 of 12 linked docs done) before the close" }
    - { claim: "No other suite is affected by the changed stamp message ('stamped pr #N' replaces 'stamped pr TBD -> #N') or the new warning text", closes_with: "the full sweep after the close; a grep of the tree found no consumer outside the two suites run here" }
  overall: pass
```

security_relevant: false

## What was run

All in a private copy at the head, each with `env -u AAI_ROLE`, no full sweep.

- test-aai-doc-number-reservation.sh: all tests passed, rc 0 (63 PASS lines, TEST-9971 to 9975 and 9978 included).
- test-aai-close-work-item.sh: all tests passed, rc 0 (83 PASS lines, TEST-9976 and 9977 included).
- framework run of aai-prompt-diet, aai-typed-writes, aai-merge-cleanup: PASS (the merge-cleanup tripwire warning came from my own audit run writing an event into the copy).
- aai-doc-numbering: 36 of 37 arms, the failing arm is test_013_regression (audit not CLEAN). Cause measured: a probable-false-open of this ride and RFC-0016 listed as draft-with-delivery. Both are cleared by the close stage that follows this review. TEST-029 (close-work-item hash pin) passed.
- Probe of classifyPushFailure with extra strings: GH013 and GH006 rule rejections, SSL certificate errors and a 407 are unknown or connection as designed, never guessed.

## Reading notes

- The refs for the warning come from reserveAtomic (refNames present on every non-exhausted failure), so explainReservationFailure cannot hit an undefined list; the exhausted branch dies before the warning.
- Exit codes, retry and collision handling are untouched, as the Won't do list requires. LC_ALL=C is applied only to `git push` including the release pushes of the sequential Azure path.
- The stamp never overwrites: hasEmptyLink requires the field once, in the links block, with only empty values; anything else is refused with the held value named.

## Warning disposition

NB-1 (403 as permission): accepted residual: assurance-strength P3, Git's own text is printed in the same warning, no false record is left.

## Coaching check

The dispatch prompt did not characterize expected findings or pre-rate severity.

## Next steps

Close stage: spec numbering, AC rows to terminal status, RFC-0016 frontmatter, roadmap entry, full sweep, push.

## Delta after the pull request was opened (PR #843)

A review bot reported that `--stamp-pr` took a PR field with nested content for empty. It reproduced: exit 1 instead of 2 on the test fixture, a write on a document with its close event. The fix refuses such a field and names the nested line.

- Validation of `0b63d076` (independent, claude-sonnet-5-5): PASS, no blocking finding. The new cases fail with the old script. Its remark on the wording of the hash pin is fixed in `5ae29a88`; the script is the same in both commits.
- Code review of `98647308..5ae29a88` (independent, claude-sonnet-5-5): spec_compliance pass, code_quality pass, 0 blocking.
- NB-2: an indented comment under an empty field is refused, and the message calls it what the field holds. Accepted residual: assurance-strength P3, nothing is written and the user sees the line.
