# Code review r2 (delta) — decision-menu-options-parser (CHANGE-0176), ceremony L3

```yaml
review:
  scope: "git diff 20f99dbe..31d4118f (delta over r1 scope git diff 5785b2b7..20f99dbe; cumulative git diff 5785b2b7..31d4118f)"
  spec: docs/specs/SPEC-0361-spec-decision-menu-options-parser.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "unchanged by delta; r1 citation stands (CODE_REVIEW-decision-menu-options-parser.md)" }
      - { ac: Spec-AC-02, call: compliant, citation: "unchanged by delta; legacy reader still only reads the explicit marker, never prose (live-waiting.mjs:74-77)" }
      - { ac: Spec-AC-03, call: compliant, citation: "unchanged by delta; r1 citation stands" }
      - { ac: Spec-AC-04, call: compliant, citation: "unchanged by delta; no protected_paths_l3 file touched in 20f99dbe..31d4118f" }
      - { ac: Spec-AC-05, call: compliant, citation: "live-waiting.mjs:69-91 legacyMenu (lastIndexOf reader); question stripped at :90; TEST-6509 green on 31d4118f (reviewer re-run, rc 0)" }
      - { ac: Spec-AC-06, call: compliant, citation: "unchanged by delta; r1 citation stands" }
      - { ac: Spec-AC-07, call: compliant, citation: "unchanged by delta; r1 citation stands" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-waiting.mjs, line: 74,
          issue: "lastIndexOf picks the LAST 'AAI_OPTIONS ' in the question, including one inside a label or detail string of the legacy JSON; the old regex took the leftmost marker on the last line, so a legacy suffix whose option text names the marker was a menu and is now prose",
          failure_scenario: "question 'Q AAI_OPTIONS [{\"label\":\"use AAI_OPTIONS now\"}]' (or label '\"AAI_OPTIONS x\"', or detail 'see AAI_OPTIONS [1]'): old reader -> 1 option, new reader -> null (no buttons, question shown with the raw JSON). Reviewer differential probe, scratch r2/diff.mjs. No real legacy question in decisions/EVENTS has this shape" }
    info:
      - "Two markers on one last line ('Q AAI_OPTIONS [..] AAI_OPTIONS [..]'): old -> prose (whole tail failed JSON.parse), new -> menu from the last array with the first marker left in the displayed question. Within D5 wording ('one trailing suffix'); benign."
      - "A tail holding U+2028/U+2029: old regex '.' rejected it, new /[\\r\\n]/ accepts it if JSON parses. Benign."
  cannot_verify:
    - { claim: "The full suite is green at 31d4118f",
        closes_with: "a sweep at 31d4118f; the delta's full_sweep event and test-runs row (run test-20261210-060346) are bound to head 20f99dbe, and the reviewer ran only test_6509 at 31d4118f" }
  overall: pass
```

security_relevant: false

## Scope and spec

Delta `git diff 20f99dbe..31d4118f` (one commit, `fix(live): read the legacy AAI_OPTIONS suffix in linear time`).
Code: `.aai/scripts/lib/live-waiting.mjs` (+10/-5) and `tests/skills/test-aai-live-serve.sh` TEST-6509 (+5/-1).
Ledgers: EVENTS (+3), test-runs (+1), decisions.jsonl (+1 follow_up). All three base blobs at 20f99dbe are byte-exact prefixes of the head files (reviewer `cmp`), HAZ-LEDGER holds.
Spec: D5 (legacy migration) and Spec-AC-05.

Dispatch note: the dispatch listed focus cases to check (legacy semantics and timing). It did not pre-rate any severity. I reviewed the whole delta regardless.

## NB-1 from r1: is the new reader linear on every input?

Yes. Every step is one pass over the string: `lastIndexOf` with a fixed 12-char needle, `slice`, `trimEnd`, `startsWith`/`endsWith`, `/[\r\n]/` (no backtracking), `JSON.parse`, `trim`.
Reviewer probes (scratch `r2/diff.mjs`, `r2/t.mjs`):
- 1 MB of `x`, 1 MB of whitespace before a marker, a marker plus 1 MB of `[`, and a marker plus `[`, 1 MB of spaces and `x` each take 0-1 ms.
- The TEST-6509 input (`" AAI_OPTIONS [" x 40000`, 560 KB) through `readWaiting`: new lib 2 ms; the r1 lib (`git show 20f99dbe:...live-waiting.mjs`) 20 205 ms.
- Old regex alone grows quadratically: 2000 / 4000 / 8000 markers take 58 / 237 / 872 ms.

r1 NB-1 is remediated in-tree.

## Legacy semantics: old regex against new reader (differential, same inputs)

| Case | Old | New |
|---|---|---|
| marker at start of question | menu | same |
| after a space, a tab, a newline, or NBSP | menu, question stripped | same |
| glued (`Q?AAI_OPTIONS [..]`) | null | same |
| trailing whitespace or newlines after `]` | menu | same |
| prose after `]` | null | same |
| two spaces after the marker | null | same |
| JSON split across lines | null | same |
| earlier marker on a previous line, valid one on the last line | menu from the last line, earlier text kept | same |
| malformed JSON | prose unchanged | same |
| two markers on one last line | null (parse fails) | menu from the last one (INFO) |
| label or detail text containing `AAI_OPTIONS ` | menu | null or bad JSON, so prose (NB-R2-1) |
| tail containing U+2028 | null | menu (INFO) |

The real legacy shape is the Codex HITL-6 question `...?\nAAI_OPTIONS [...]`, folded by `>-` into `...? AAI_OPTIONS [...]`. It reads the same under both readers, and TEST-6509 case 1 pins it. No question carrying `AAI_OPTIONS` survives in decisions.jsonl or EVENTS.jsonl to test beyond that (grep: only the follow-up prose). So nothing regresses for real legacy questions.

## Findings

### NB-R2-1 (NON-BLOCKING, P3): `.aai/scripts/lib/live-waiting.mjs:74`, the marker inside option text
- **What changed:** `lastIndexOf` binds to the last occurrence. If an option's label or detail contains `AAI_OPTIONS ` (after whitespace, a quote, or anywhere), the reader either bails at the char-before check (:75) or parses a tail fragment. The whole suffix then degrades to prose. The old regex read it as a menu.
- **Failure scenario:** `Q AAI_OPTIONS [{"label":"use AAI_OPTIONS now"}]` now gives no buttons, and the question shows the raw JSON.
- **Impact:** the operator still has the free-text box, and no false record results. No real question has this shape.
- **Linear fix that keeps the exact old semantics:** the old match can only start on the last line (`.` excludes line terminators), and every candidate on that line shares the same tail end. So: trim the end, find the start of the last line (last `\n`, `\r`, U+2028 or U+2029), take the first `AAI_OPTIONS ` at or after it that sits at the line start or after whitespace (`indexOf` loop, linear), then do one `endsWith(']')` and one `JSON.parse`.
- **Recommended disposition:** remediate in-tree if a further round happens anyway. Otherwise `accepted residual: P3 edge of a migration reader that fu-live-aai-options-legacy-removal deletes one release after ship; degrades to the free-text path, leaves no false record, never observed`.

### INFO (non-gating)
- Two markers on one last line now give a menu from the last array, not prose. This fits D5's "one trailing suffix". The displayed question keeps the first marker text.
- A U+2028/U+2029 inside the tail is now accepted.
- The code comment at :71-73 correctly says "the last marker", which documents the new choice.

## Timing assertion (TEST-6509, test-aai-live-serve.sh:993-995)
- **It catches the old bug:** against the r1 lib the same input takes 20.2 s, against the 3 s bound.
- **Margin:** the new code takes about 2 ms, so the bound is roughly 1500x away from the passing path. CI load would have to slow the run by three orders of magnitude to flake it, so flake risk is negligible.
- **Fast runners:** the measured interval includes one 560 KB `writeFileSync`, which is still milliseconds. The old code fails it unless the runner is about 7x faster than this machine.
- **Correctness check:** the assertion also checks `options.length === 0`.
- **Name:** "must be read in linear time" is a bounded-time check on one adversarial shape, not a proof of linearity. That is acceptable for a NON-BLOCKING remediation, and the test name does not claim a universal negative.

## Ledger appends
- decisions.jsonl gains `fu-live-panel-typed-answer-vs-option-id` (P3), which disposes r1 NB-2 per H6 (b). `follow-ups.mjs list` shows it open, so the ledger reader accepts it.
- The EVENTS rows (full_sweep, check_dispatched, validation_verdict) and the test-runs row are bound to head 20f99dbe. They do not cover 31d4118f (see cannot_verify).

## cannot_verify
- The full suite at 31d4118f. Closed by a sweep at that head. The reviewer ran only `test_6509_legacy_aai_options_question` at 31d4118f: rc 0, PASS.

## Warning dispositions
- r1 NB-1: remediated in-tree (31d4118f).
- r1 NB-2: filed as `fu-live-panel-typed-answer-vs-option-id` (decisions.jsonl).
- r2 NB-R2-1: recommended remediate-in-tree (exact linear fix above), else the `accepted residual:` line quoted above. The orchestrator records the choice.

## Next steps
Get a sweep or validation that binds to 31d4118f (or later), then record the NB-R2-1 disposition and run the PR.
