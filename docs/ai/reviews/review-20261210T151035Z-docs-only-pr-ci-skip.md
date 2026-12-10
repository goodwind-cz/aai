# Code review: docs-only-pr-ci-skip

```yaml
review:
  scope: "git diff 2814cad37b5ec5d4eafb4be4a77dafdb18b30c9a..2516457997fc9732df314baf7177f8d015e85496 (branch fix/docs-only-pr-ci-skip)"
  spec: docs/specs/SPEC-DRAFT-spec-docs-only-pr-ci-skip.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/select-suites.mjs docsOnlyMain (+778-792); tests/fixtures/select-suites/pr-658.txt; TEST-6590 rc 0 (re-run by reviewer)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "select-suites.mjs +786-790 (protected-l3 via classifyPaths priority 1, then not-docs per path in diff order); TEST-6591 rc 0" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "select-suites.mjs getChangedFiles fail callback (+531-561), loadContext fail (+780), empty-diff (+784), no-docs-only-globs (+782), onError branch (+830); TEST-6592 rc 0; reviewer probe --map /nonexistent -> one false line rc 0" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "tests/skills/suite-map.yaml docs_only_globs (17 entries, all under docs/, no CHANGELOG.md); TEST-6593 rc 0 (readers=48 globs=17)" }
      - { ac: Spec-AC-05, call: compliant,
          citation: ".github/workflows/skill-suite.yml step docs-only (+230-253), output docs_only (+165); TEST-6594 rc 0" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "skill-suite.yml release-dry-run needs/if (+423-424), self-hosting-smoke if (+597), gate lines (+550, +560-571); TEST-6595 rc 0" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .github/workflows/skill-suite.yml, line: 597,
          issue: "A docs-only run skips self-hosting-smoke, and ci-select.mjs proveBodyRun (line 236-238) requires SMOKE_JOB to have concluded success in the anchor run, so a docs-only run can never anchor body reuse. The spec scopes body reuse out, but its behaviour changes indirectly and nothing discloses it.",
          failure_scenario: "Docs-only PR, first run docs_only=true (smoke skipped). The author edits the PR title or body (pull_request type edited). ci-select prints CARRY_FORWARD none reason=body-reuse:job-required. The run falls back to mode=selected and runs core + selected suites, the Windows seed, release-notes and tracked-ignored, where before this change it reused the body. Fails closed (no safety loss), but costs more runner time per edit and is undisclosed." }
      - { rank: NON-BLOCKING, file: .github/workflows/skill-suite.yml, line: 59,
          issue: "The workflow header says a docs-only PR 'cannot break the release dry-run or the self-hosting smoke', and docs/product/ci-test-impact-selection.md calls them 'the two longest jobs it cannot break'. Both jobs read docs-only paths. TEST-6593 proves that no reader FILE is a docs path. It does not prove that no reader reads a docs path.",
          failure_scenario: "tests/skills/lib/release-notes-docs.test.mjs (a CHANGELOG reader the dry-run executes; TEST-2710 at line 145-158) asserts on docs/product/release-notes-gate.md and docs/product/release-command-finish.md. The smoke job's Node 22 lane runs every tests/skills/lib/*.test.mjs, including ci-body-recheck.test.mjs TEST-005, which reads docs/product/ci-test-impact-selection.md and docs/analysis/ci-body-only-rechecks.md. So a docs-only edit can break either job. The Node 24 equivalents are still selected on the PR (verified with the selector: these product docs select aai-release-notes, aai-current-head-ci and others, and the analysis doc is FULL_RUN unmapped). The residual is a Node-22-only or rolled-CHANGELOG-only break. For the smoke job that break surfaces on the push-to-main run, which the tradeoff text does not mention." }
  cannot_verify:
    - { claim: "GitHub evaluates the job-level if on needs.select.outputs.docs_only as intended: an empty or missing output is not 'true', and a failed select skips release-dry-run through the implicit success()",
        closes_with: "The PR's own CI log (select prints docs_only=false and both jobs run), then the first docs-only PR after merge (both jobs Skipped, gate green)" }
    - { claim: "Branch protection does not list 'release dry-run' or 'self-hosting smoke' as separately required checks that could treat Skipped differently from the gate",
        closes_with: "gh api repos/<owner>/<repo>/branches/main/protection, required_status_checks contexts" }
    - { claim: "D7: the PR body carries a no-notes: line (CHANGELOG.md is untouched in the diff, which is verified)",
        closes_with: "The PR body when the PR is opened, and the release-notes job result" }
    - { claim: "The true branch of the docs-only step under a real pull_request event (merge-ref checkout, origin/<base> merge-base)",
        closes_with: "The select job log of the first docs-only PR after merge" }
  overall: pass
```

security_relevant: false

## Scope

- Diff: `2814cad37b5ec5d4eafb4be4a77dafdb18b30c9a..2516457997fc9732df314baf7177f8d015e85496` in worktree `/Users/ales/Projects/aai-worktrees/docs-only-pr-ci-skip`.
- Frozen spec: `docs/specs/SPEC-DRAFT-spec-docs-only-pr-ci-skip.md`. Intake: `docs/issues/CHANGE-DRAFT-docs-only-pr-ci-skip.md`.
- Also in the diff, outside the named review scope: `docs/ai/EVENTS.jsonl` (two appended ceremony lines, base kept as a prefix), `docs/ai/roadmap.yaml` (ride entry `active`), `docs/INDEX.md` (regenerated). This is ride bookkeeping, not a scope deviation.
- Dispatch note (anti-gaming): the dispatch named focus questions (fail-open inputs, non-PR events, gate consistency, the `needs: select` effect) and relayed the validator's one finding. It did not pre-rate severity or exclude any area. It is recorded here, and the full scope was reviewed.

## AC table walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | `docsOnlyMain` returns `docsVerdict(true,'all-docs',…,n)` only after the protected-L3 check and the per-path glob check; TEST-6590 PASS (re-run) |
| Spec-AC-02 | compliant | The protected-L3 check uses `classifyPaths` priority 1, which scans every path before any other class, so no earlier non-L3 trigger can mask it; `not-docs` names the first failing path in diff order; TEST-6591 PASS |
| Spec-AC-03 | compliant | Each error path goes through `docsVerdict(false, …)`, and so does an uncaught exception through the onError branch; the default mode is untouched (the flag is checked after the order, shard and delta modes and before the default); TEST-6592 PASS |
| Spec-AC-04 | compliant | 17 globs, all under `docs/`, CHANGELOG.md absent; TEST-6593 PASS (48 readers) |
| Spec-AC-05 | compliant | The step runs with `set +e`; `true` requires event `pull_request`, no `ci-full` label, rc 0, and a single line starting with the true prefix; inputs arrive through `env:`; TEST-6594 PASS |
| Spec-AC-06 | compliant | Both `if:` lines and `needs: select` are present; the gate truth table covers true/false/empty/TRUE/yes against skipped/failure/success; TEST-6595 PASS |

The TEST-xxx entries exist and pass. Reviewer re-ran TEST-6590..6595 (each rc 0), release-first TEST-006 (pass 2/2), ci-body-recheck TEST-005 (pass), carry-forward TEST-1726 (pass, so the `select` step is byte-identical on the non-PR and ci-full branches) and hygiene test_139 (pass, Node 22 pin).

Deviations from the frozen spec: none found.

## Focus questions (adversarial read)

- **Can `docs_only` be true when it should not be?** No reachable path was found. The selector exits 0 with a true line only for a non-empty list with every path in the list and none protected. The step also requires rc 0 and a single line. Probes: a non-ASCII path (git-quoted), a `./` prefix and a `.bak` suffix all answer false; a missing map answers one internal-error false line. `docs/specs/../../.aai/x.mjs` answers true. This is the validator's non-blocking finding, and git diff never emits such a path. The decision runs PR-head code (selector, suite map, workflow). Any PR that edits those files is not docs-only by the same list, and a PR could already rewrite the gate itself, so no new trust boundary appears.
- **Push to main, nightly, workflow_dispatch, ci-full:** the step answers false before it calls the selector. On non-PR events release-dry-run is still excluded by its own `github.event_name == 'pull_request'` condition, and the smoke job runs as before. The gate also refuses `docs_only=true` outside a pull_request. Unchanged.
- **Gate consistency:** with `docs_only=true` both jobs must be `skipped` (a run, failure or cancellation fails). Otherwise the old success requirements stand byte-for-byte, with only a `docs_only != true` conjunct added. With docs_only true and mode body-reuse, the existing body-reuse branch also demands that smoke is skipped, so the two branches agree. No existing guarantee is weakened.
- **`needs: select` on release-dry-run:** with no status function, the job-level `if` implies `success()`. A failed or cancelled select therefore skips the dry-run, and the gate already fails first on `select.result != success`. No weakening. The cost (INFO): on every non-docs PR the dry-run (~16 min, likely the critical path) now starts only after select finishes. The spec mandates this (D4).

## Findings

### NB-1 (NON-BLOCKING, P3): docs-only runs can no longer anchor body reuse
`.github/workflows/skill-suite.yml:597` together with `.aai/scripts/ci-select.mjs:236-238` (`exactlyOne(jobs, SMOKE_JOB, 'success')`). Scenario: see the YAML above. This fails closed. The effect is undisclosed extra runner time on each title or body edit of a docs-only PR.
Recommended disposition: **remediate-in-tree** with one disclosure sentence in `docs/product/ci-test-impact-selection.md`. If letting proveBodyRun accept a docs-only-skipped smoke is wanted, **promote to a follow-up** (suggested: `fu-docs-only-run-not-body-anchor`).

### NB-2 (NON-BLOCKING, P3): "cannot break" overclaims what TEST-6593 proves
`.github/workflows/skill-suite.yml:59-60` and `docs/product/ci-test-impact-selection.md` (new section, first paragraph). Scenario: see the YAML above. The sentence is a false statement in a shipped document, so disposition (d) does not apply.
Recommended disposition: **remediate-in-tree**. Reword it to say these jobs only rarely catch a documentation-only break, and add that a smoke break surfaces on the push-to-main run.

### INFO
- `..` is not normalized in a `--files-from` path. This agrees with the validator and is unreachable from `git diff --name-only`.
- `needs: select` adds select's runtime to the dry-run's path on non-docs PRs (spec D4).

## cannot_verify
See the YAML block: GitHub's live `if:` evaluation, the branch-protection required-check list, the D7 PR-body `no-notes:` line, and the live true branch of the step.

## Next steps
Both verdicts pass. Before closeout, the orchestrator records a disposition for NB-1 and NB-2 (both recommended remediate-in-tree as doc-only wording).
