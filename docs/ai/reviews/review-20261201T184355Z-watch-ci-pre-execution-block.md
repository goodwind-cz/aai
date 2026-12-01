```yaml
review:
  scope: "working diff versus be13eea3aaae83332de1adb5fae215fcf64a1a1d plus untracked issue and frozen spec"
  spec: docs/specs/SPEC-0328-spec-watch-ci-pre-execution-block.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/github-checks.mjs:263; .aai/scripts/watch-ci.mjs:191; TEST-6091" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/github-checks.mjs:275; .aai/scripts/watch-ci.mjs:192; TEST-6092" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/github-checks.mjs:280; tests/skills/lib/current-head-ci.test.mjs:659; TEST-6093" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/github-checks.mjs:259; tests/skills/lib/current-head-ci.test.mjs:680; TEST-6094" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "A real GitHub Actions billing-blocked job returns the documented annotation and a corresponding zero-step job with the same numeric job/check-run ID and conclusion.", closes_with: "A redacted live billing incident fixture or read-only trace of the two GitHub REST responses, including the selected PR head and check-run identity." }
  overall: pass
```

security_relevant: true

# Code review: watch-ci pre-execution billing block

## Scope and evidence

Reviewed the working implementation diff against `be13eea3aaae83332de1adb5fae215fcf64a1a1d`, the untracked issue and frozen spec, and independent validation report `docs/ai/reports/VALIDATION-20261201T183737Z-watch-ci-pre-execution-block.md`. The dispatched scope is explicit despite `worktree.inline_review_scope: null` in STATE; the status showed only this ride's source, test, document, and event changes. `git diff --check be13eea3` exited 0.

The focused command `PATH=/private/tmp/aai-node24-cli/node_modules/.bin:/private/tmp/aai-validation-native-git:$PATH bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-current-head-ci.sh test_609` exited 0 with Node 24.23.0 and direct Command Line Tools Git. All four TEST-609 cases passed. The independent validation report records the full existing current-head suite as exit 0, with all 16 registered selectors passing. Synthetic tests do not establish a live billing incident.

## Acceptance criteria

| Criterion | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | Compliant | The reader requires the exact annotation and a same-head, same-check, completed zero-step job (`.aai/scripts/lib/github-checks.mjs:263-274`); the watcher names the block and remedy and exits 5 (`.aai/scripts/watch-ci.mjs:189-195`). TEST-6091 passed. |
| Spec-AC-02 | Compliant | Inconclusive optional reads leave the original failure bucket and name (`.aai/scripts/lib/github-checks.mjs:275-285`); ordinary and confirmed failed names render separately (`.aai/scripts/watch-ci.mjs:191-194`). TEST-6092 passed, including mixed failures, malformed/403 responses, altered phrases, nonzero steps, and the ten-second total optional budget. |
| Spec-AC-03 | Compliant | Only selected GitHub Actions checks are enriched, and the second PR-head read remains after enrichment (`.aai/scripts/lib/github-checks.mjs:259-281`). TEST-6093 passed for moving heads, wrong job identity, foreign apps, stale observations, and required-only selection. |
| Spec-AC-04 | Compliant | `diagnoseFailures` defaults to false and pending selected checks bypass optional reads (`.aai/scripts/lib/github-checks.mjs:45,259`); only the watcher opts in (`.aai/scripts/watch-ci.mjs:128`). TEST-6094 passed for passing/pending watcher polls and the default release read. The check bucket map and release call were not changed. |

All TEST-6091 through TEST-6094 exist in `tests/skills/lib/current-head-ci.test.mjs` and are registered by `test_609` in `tests/skills/test-aai-current-head-ci.sh`. The product guidance at `docs/product/release-command-finish.md:91` explains the remedy, failure settlement, fallback, and optional-read budget. The changelog follows the existing rollup entry format. The diff changes no merge or release policy code or prompt corpus. There are no deviations from the frozen spec.

## Code quality and gaps

No blocking or non-blocking findings. The optional GitHub REST reads fail back to named ordinary failures; they neither change settlement nor mask a PR-head movement. The check-run ID to workflow-job ID relationship and actual billing annotation/job response were exercised only in the synthetic transport. GitHub's [workflow-job REST example](https://docs.github.com/en/rest/actions/workflow-jobs) shows matching job and check-run IDs, but a live redacted trace would close the remaining integration gap. No live GitHub billing account or remote merge was exercised.

## Next step

Both review verdicts pass. The orchestrator may record the code-review verdict and proceed through its close gates.
