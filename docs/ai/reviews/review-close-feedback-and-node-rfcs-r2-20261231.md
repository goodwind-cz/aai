# Code review, round 2: close-feedback-and-node-rfcs (head 40168352)

spec_compliance: PASS
code_quality: PASS (3 NON-BLOCKING findings, 0 BLOCKING)

Scope: git diff origin/main...HEAD (merge-base equals origin/main 3a735079), plus the round 1 fixes and commit 40168352. AC rows are "planned" on purpose until close.

## Walk of the AC rows
- Spec-AC-01/02: DOC_ID_RE is anchored and takes a document number only; the sole reader of evidence_ref in the transmit path is safeEvidenceRef (aai-feedback-upsert.mjs:698, used at :710). TEST-9040 and TEST-9041 PASS in the aai-feedback-upsert suite; everything_shown now reads gh arguments, drafts, ledger, stdout and stderr, which closes the round 1 gap.
- Spec-AC-03: guidance in help, post-publish text, skill prompt, FRICTION_PROTOCOL and product page stops asking for paths and states what the check cannot recognise; TEST-9042, prompt-diet and triage suites PASS.
- Spec-AC-04: RFC-0012 done, phases 4 and 5 dropped, D3 withdrawn, mode and threshold match .aai/feedback.yaml and the loader (local on a missing file).
- Spec-AC-05: RFC-0017 done with nine reconciliation rows; ci-body-recheck.test.mjs now reads the frontmatter only (line 307); recheck.test.mjs 84 and ci-body 8 pass; TEST-2310 and TEST-2623 pass.
- Spec-AC-06: weight 92, file equal to main; TEST-9044 adds the aai-state sample check on top of main's audit, harmless.
- Spec-AC-07: roadmap diff is the RFC-0017 flip and three wave_2 lines; ride-select validate OK.

## Merge and name replacement
- Ledgers start with main's bytes; suite-weights.tsv, SPEC-0313, close-work-item.mjs and its pin, and TEST-4037 equal main; SPEC-0242 holds both amendments.
- Commit 40168352: six documents rewritten, sentence meaning kept, no requirement or test changed. Search of all tracked files for the removed names and fragments: 0 files (one unrelated test-control file name hit on the shortest fragment). No added line of the branch holds one. SPEC-0192 restamped; spec-amend list --strict rc 0.

## Findings

1. NON-BLOCKING - .aai/scripts/aai-feedback-triage.mjs:4-6. Header comment still says "This slice is OFFLINE", beside lines the ride rewrote to drop slice wording. Wording only.

2. NON-BLOCKING - .aai/feedback.yaml:3-5. The CONTRACT block now says only the capture script reads the file, while the same file carries triage and upsert settings read by two other scripts (unchanged text, but it stood next to the removed "this slice consumes only" header and now reads as the whole contract). Fix: one clause.

3. NON-BLOCKING - docs/ai/overview-data.json, docs/ai/overview.html. Suite runs regenerated both tracked files (generatedAt). Discard before the PR; I did not restore them.

## Hidden behaviour changes
None beyond the disclosed ones: no path line for a docs/ path, refusal text of mode auto, CI order of aai-state unchanged (92 on both sides).

## cannot_verify
- RFC-0012 and RFC-0017 measured figures (private local records, GitHub history); only their internal arithmetic was checked.
- Cause of the USER_GUIDE section reordering (generator not run).
- Full sweep, hosted CI, Windows legs.
