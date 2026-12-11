# Code review: pr-fast-lane-existing-commit (CHANGE-0296, GitHub issue 669)

- Reviewer: independent subagent, model claude-sonnet-5-5 (implementer claude-opus-5-5)
- Prompt: .aai/SKILL_CODE_REVIEW.prompt.md
- Diff: branch feat/pr-fast-lane-existing-commit against origin/main f32ab4cd (uncommitted candidate after validation round 1 remediation)

## Verdict

spec_compliance: PASS. code_quality: PASS. BLOCKING: none.

## spec_compliance

- Spec-AC-01..03: predicate order base, commits_ahead, clean_tree, protected_l3, full_run, changed_files, diff_surface, tested_tree matches D2; every error path prints DOES-NOT-QUALIFY with exit 0; --files-from is ignored for the changed-path list.
- Spec-AC-04: the justification prefix is one constant shared by printer and source reader.
- Spec-AC-05: ceremony_source=<src> level=<n> line, --json predicates.ceremony_source, ## Lane template.
- Spec-AC-06: recordLaneDecision writes through append-event.mjs; lane_decision validates all four fields; failures print NOT-RECORDED, exit 0.
- Spec-AC-07: SKILL_PR carries the qualification command, lean spec, Validation re-run and single review; step 5 carries --record --ref.
- Spec-AC-08: run_tree_json reads --tree-if-clean before the results dir exists; null fallback.

## code_quality NON-BLOCKING findings and disposition

1. A partial (--skill) run can satisfy tested_tree. Validation still re-runs tests on the PR head. Disposition: follow-up fu-tested-tree-full-run-marker.
2. readProtectedL3 fail-open on non-canonical YAML (unindented items, trailing comments, column-0 comments). Disposition: FIXED in-tree; non-matching item shape makes the list unknown (fail-closed); comment lines are skipped. Evidence: docs/ai/tdd/pr-fast-lane-existing-commit/red-6691-r2.log, green-6691-r2.log.
3. Step 5 LANE bullet said "once the branch is pushed" while the new text amends before the push. Disposition: FIXED in-tree; it now reads "after the content commit and before the push". SKILL_PR growth pins moved to +753 B.
4. Re-running --record appends a second lane_decision line. Disposition: accepted; each line is a separate classification, recorded in the product doc residuals.
5. Missing-STATE precondition order wording. Disposition: accepted as is; the qualification runs on the pre-spec commit by design (reviewer: "it is correct").

## cannot_verify

Reviewer ran no suites (validation runs them), did not read mutation records or tdd artifacts, did not run gateFile on a generated justification, did not exercise the detached-HEAD run ledger path, did not check CHANGELOG format against aai-release.
