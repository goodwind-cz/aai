# Code review: fix/state-silent-harm (git diff origin/main...HEAD, HEAD fe50fa47)

Reviewer: claude-sonnet-5-5. Start 2026-12-27T10:06:00+0100, end 2026-12-27T10:20:48+0100.

```yaml
review:
  scope: origin/main...HEAD (fe50fa47)
  spec: docs/specs/SPEC-DRAFT-spec-state-commands-silent-harm.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "reconcile-telemetry.mjs trackedPath/uncommittedPart/computeUnion; TEST-001 passes; mutations of dest rel and staged-check rel fail it" }
      - { ac: Spec-AC-02, call: compliant, citation: "state.mjs BOOL_FLAGS, parseArgs; TEST-002" }
      - { ac: Spec-AC-03, call: compliant, citation: "state.mjs dropDecisionDetails/cmdSetWorktree; TEST-003; NOTE mutation fails it" }
      - { ac: Spec-AC-04, call: compliant, citation: "state.mjs cmdSetFocus guard; reproduced exit 2 + no write; TEST-004" }
      - { ac: Spec-AC-05, call: compliant, citation: "state.mjs lastEndedRun + append-run warning; TEST-005" }
      - { ac: Spec-AC-06, call: compliant, citation: "resolveRideRef uses refFlag; empty/null/My-Ride/ab refused exit 2; TEST-006" }
      - { ac: Spec-AC-07, call: compliant, citation: "workItem/setItemField, cmdClearFocus; reproduced item with no phase/status, inline [], no block" }
      - { ac: Spec-AC-08, call: compliant, citation: "loadForWrite; TEST-008; bind-check call site not covered (NB-1)" }
      - { ac: confirmed-scope, call: compliant, citation: "every path maps to Will do 1 (code, prompt, diet ledger/pin, product doc, CHANGELOG, tests, evidence)" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-state.sh, line: null, issue: "no test covers CRLF for bind-check", failure_scenario: "replacing loadForWrite with loadState at state.mjs:1937 leaves the suite green (mutation run); bind-check on a CRLF STATE would silently go back to LF" }
      - { rank: NON-BLOCKING, file: .aai/scripts/state.mjs, line: 1249, issue: "'~' is read as no ride for the recorded ride but not for the compared ride", failure_scenario: "focus ref_id '~', recorded ride ISSUE-0001 with branch and path, set-worktree --user-decision undecided: the branch and path are nulled and the NOTE names them, although the focus names no ride (reproduced)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/state.mjs, line: 1217, issue: "details survive 'undecided' and reach the next ride", failure_scenario: "ride A decided with branch/path, set-worktree --user-decision undecided (same ride, nothing dropped, ref_id nulled), ride B in focus, set-worktree --user-decision worktree: B records A's branch and path (reproduced). Disclosed as residual risk 2; undecided is not called by any prompt or script" }
      - { rank: NON-BLOCKING, file: .aai/scripts/state.mjs, line: 438, issue: "'help' in BOOL_FLAGS has no effect", failure_scenario: "removing it keeps all of test-aai-state.sh green (mutation); handling reads flags.help !== undefined, so a consumed word changes nothing" }
      - { rank: NON-BLOCKING, file: .aai/scripts/reconcile-telemetry.mjs, line: 340, issue: "cleanupSource opens path.join(sib, rel); relPath opens the same file", failure_scenario: "replacing rel by relPath there keeps all of test-aai-reconcile-telemetry.sh green (equivalent mutant: case-insensitive and link names resolve to the one file). Harmless; rel could stay relPath" }
  cannot_verify:
    - { claim: "Linux (case-sensitive) and Windows behaviour of TEST-001 and of ino/dev identity, including ino collisions across devices", closes_with: "CI run on ubuntu and windows legs; dev comparison is not mutation-tested" }
    - { claim: "Spec-AC-08 'one full sweep SHALL pass'", closes_with: "validator's full sweep log (I ran reconcile, state, prompt-diet, autonomy, round-budget, typed-writes: all rc 0)" }
    - { claim: "owner sign-off of the post-freeze amendment (spec-amend list --strict shows unsigned-tracked, class contract, fu-amend-spec-state-commands-silent-harm open)", closes_with: "owner signature or reversal before merge" }
  overall: pass
```

## Method
Read the full diff and surroundings (state.mjs, state-engine.mjs, state-core.mjs, check-binding.mjs, git-blob.mjs, prompts, callers). Reproduced in scratch copies: tech-extraction guard (over a ride, over none, over an extraction), set-worktree foreign/same/undecided/no-focus/explicit --ref, set-strategy and set-worktree ref shapes, clear-focus (no phase/status, first-field phase, inline empty list, no blocks, mismatch), CRLF STATE read by check-state, dispatcher and ride-status (same output as LF), reconcile on two linked worktrees with a lower-case ledger name, stray positional after --keep-verdict, reset-block --force with a bogus word. Mutations in a scratch archive of HEAD: dest rel, staged-check rel (both caught); dev check, cleanup rel, bind-check loadForWrite, 'help', NOTE base_ref (last one caught).
No working call became a refusal that a prompt, script or test makes today; the new refusals match the CHANGELOG list.
Messages, CHANGELOG and product doc match the code. Prompt edits (TECH_EXTRACT, STATE_FALLBACK) match the commands.
No coaching in the dispatch prompt.
