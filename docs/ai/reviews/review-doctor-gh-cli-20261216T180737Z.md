```yaml
review:
  scope: "round 2 re-check. Remediation delta git diff 73ecdb79..c5ddd2cd -- .aai/scripts/aai-doctor.mjs tests/skills/test-aai-doctor.sh docs/specs/SPEC-0384-spec-doctor-gh-cli.md; merge check git diff c5ddd2cd b638aa78 over the scope files; full-scope view git diff origin/main...HEAD (HEAD b638aa78) over the eleven round-1 scope files"
  spec: docs/specs/SPEC-0384-spec-doctor-gh-cli.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-doctor.mjs:856-857; TEST-9120 rc 0 (re-run by reviewer at b638aa78)" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/aai-doctor.mjs:845-855; TEST-9121 rc 0" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/aai-doctor.mjs:837; TEST-9122 rc 0" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/aai-doctor.mjs:809,822-832 (amended AC: an adapter missing exports gives SKIP, other categories reported); TEST-9123 rc 0 incl. stale-adapter arm; reviewer repro with the real origin/main adapter gives CAT-23 SKIP 'older copy without hostCliLine, HOST_CLI_FEATURES' and 19 categories" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs unchanged since round 1; TEST-9124 rc 0" }
      - { ac: Spec-AC-06, call: compliant, citation: "CHANGELOG.md keeps exactly one heading after the merge (grep -c = 1); TEST-9125 rc 0" }
      - { ac: confirmed-scope, call: compliant, citation: "the delta touches only aai-doctor.mjs (Will do 2), the doctor suite (Will do 4), the spec (the item itself) and ride telemetry; the merge brings only main's own paths" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/ai/tdd/spec-doctor-gh-cli/mutation-TEST-9125.txt, line: 1,
          issue: "the merge of origin/main changed CHANGELOG.md (main's translations entry), so the TEST-9125 mutation record is stale and mutation-gate --spec reports GATE FAIL",
          failure_scenario: "close-work-item.mjs runs the real mutation-gate.mjs (mutationGateArgs, :1233) at SKILL_PR step 4c and refuses the close on this STALE row until mutation-run.mjs --replay re-stamps it" }
  cannot_verify:
    - { claim: "Windows: Azure with az absent is reported as cli_missing (carried from round 1)", closes_with: "a Windows run" }
    - { claim: "Windows: the 5 s timeout ends a hung az grandchild (carried from round 1)", closes_with: "a Windows run with a hanging az.cmd" }
    - { claim: "real gh exit codes across versions and multi-account setups (carried from round 1)", closes_with: "manual run against real gh" }
    - { claim: "aai-live rendering of the new refusal text (carried from round 1)", closes_with: "aai-live UI check" }
  overall: pass
```

# Code review round 2: doctor-gh-cli (B1 remediation re-check)

security_relevant: false

- Worktree `/Users/ales/Projects/aai-worktrees/doctor-gh-cli`, branch `fix/doctor-gh-cli`, HEAD `b638aa78` (merge of origin/main `b25c8a49`). STATE `worktree.user_decision: worktree`, base `main`.
- Spec: `docs/specs/SPEC-0384-spec-doctor-gh-cli.md`. D2, Spec-AC-04 and TEST-9123 were amended for the stale-adapter case. `spec-amend list --strict` shows that amendment as `unsigned-tracked`, tracked by `fu-amend-spec-doctor-gh-cli` (open). That is the disclosed path, not an undisclosed edit.
- Round-1 report: `docs/ai/reviews/review-doctor-gh-cli-20261216T171334Z.md`. N1 (accepted residual) and N2 (`fu-doctor-suite-real-gh-probe`) are not re-raised.
- Dispatch coaching: the dispatch named B1 as the thing to judge. That is the re-check's purpose, not pre-rating. The full scope was still reviewed.

## B1: resolved

- The fix has two layers:
  - **Export check.** `catHostCli` (aai-doctor.mjs:822-826) checks every export the check reads (`HOST_CLI_EXPORTS`, :809). An adapter that loads but lacks any of them gives SKIP: "older copy without ...; run /aai-update".
  - **try/catch.** The rest of the probe moved into `probeHostCli` (:834) behind a try/catch (:827-831). A throw anywhere in the probe gives SKIP instead of ending `runDoctor`.
- **Reviewer repro.** I copied the branch `.aai/scripts/` to a scratch dir and swapped in the real `origin/main` `lib/platform-adapter.mjs` (0 occurrences of `hostCliLine`). Then I ran with a github.com origin and a PATH holding only node and git. Result: `CAT-23 SKIP ... unavailable (older copy without hostCliLine, HOST_CLI_FEATURES); run /aai-update`, all 19 categories in `--json`, and no TypeError. rc 1 comes from CAT-01 FAIL in the bare scratch fixture, not from a crash. In round 1 the same setup gave `TypeError`. With the branch adapter put back: `CAT-23 WARN github: ... gh auth login ...`.
- **TEST-9123 arm.** The new arm's `sed` really exercises the export-check path, not the load-error path: the reason reads "older copy without hostCliLine, HOST_CLI_FEATURES". It asserts CAT-23 SKIP, a CAT-01 line still present, and rc 0. Since round 3 it reads the output through `dr_line_hit` (a here-doc), with no pipe, so it is safe under pipefail.
- Each layer is enough on its own for the stale-adapter case, so the test cannot tell which one does the work. That is defence in depth, not a defect.

No new defects in the delta:
- Detail on SKIP stays `{ platform: null }`, as before.
- The catch-all message adds "run /aai-update". That fits the main cause (a partial layer). For a `resolvePlatform` throw on a broken git config it is a weaker hint, but there is no wrong record and the status is SKIP.
- Real WARN, PASS and timeout-SKIP regressions inside `probeHostCli` would still surface in TEST-9120..9122, which assert exact statuses. So the broader catch cannot hide a regression from the suite.

## Merge b638aa78: no conflict in the scope files

- `git diff c5ddd2cd b638aa78` over the five code and test scope files, plus the intake-doc-pr runner, suite-map, product doc, intake and spec: empty.
- `CHANGELOG.md` is the only scope file the merge touched. It added main's translations heading below ours. There are no conflict markers, and our heading is still present exactly once.
- `lib/project-config.mjs` changed on main. The doctor imports `loadProjectConfig, loadCostPricing, describeOverride, unpricedOverrides, overrideVendor, projectPriceRows, PROJECT_CONFIG_REL` (aai-doctor.mjs:67). The module still loads: a dynamic import of aai-doctor.mjs gives `catHostCli` as a function, and the scratch doctor run above completes.

## Verdict 1: spec_compliance = pass

| AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | aai-doctor.mjs:856-857; TEST-9120 rc 0 at b638aa78 |
| Spec-AC-02 | compliant | :845-855; TEST-9121 rc 0 |
| Spec-AC-03 | compliant | :837; TEST-9122 rc 0 |
| Spec-AC-04 | compliant | :809, :822-832; TEST-9123 rc 0 (hung gh SKIP in 5 s, missing adapter SKIP, stale adapter SKIP with CAT-01 present, rc 0); reviewer repro with the real old adapter |
| Spec-AC-05 | compliant | intake-doc-submit.mjs unchanged; TEST-9124 rc 0 |
| Spec-AC-06 | compliant | one CHANGELOG heading after the merge; TEST-9125 rc 0 |
| confirmed-scope | compliant | the delta maps to Will do 2 and 4 plus the spec itself and ride telemetry (EVENTS, decisions); the merge brings only main's paths |

Reviewer checks:
- `spec-lint --path <spec>`: LINT PASS.
- The doctor suite: `env -u AAI_ROLE bash tests/skills/test-aai-doctor.sh`, rc 0, 75 PASS, "All tests passed!" (3m52s).
- `mutation-gate --spec`: GATE FAIL on TEST-9125 STALE (see N3 below).

Deviations from the frozen spec: none. The amendment is the disclosed, tracked one.

## Verdict 2: code_quality = pass

### N3 (NON-BLOCKING): the merge made the TEST-9125 mutation record stale
- Evidence: `node .aai/scripts/mutation-gate.mjs --spec docs/specs/SPEC-0384-spec-doctor-gh-cli.md` gives `GATE FAIL ... STALE TEST-9125: target CHANGELOG.md changed since the record`. The record's target was re-hashed against a CHANGELOG that now also carries main's translations entry.
- Failure scenario: `close-work-item.mjs` runs the real mutation gate (`mutationGateArgs`, :1233) at SKILL_PR step 4c, so the close refuses until the row is replayed.
- It is not a code defect: the mutation still targets our heading, which is unchanged.
- Recommended disposition: (a) remediate in tree. Before the close, run `node .aai/scripts/mutation-run.mjs --replay` for TEST-9125. A replay that still reddens re-stamps `target_sha256`. Then re-run `mutation-gate --spec`.

### Housekeeping (INFO)
- The round-1 report `docs/ai/reviews/review-doctor-gh-cli-20261216T171334Z.md` is untracked in the worktree. Per report staging (SPEC-0013 H4), stage it, and this report, with the next commit.

## cannot_verify
Carried unchanged from round 1. The delta does not touch these paths.
1. Windows: Azure with az absent reads as `cli_missing`. Closes with: a Windows run.
2. Windows: the 5 s timeout ends a hung az grandchild. Closes with: a Windows run with a hanging az.cmd.
3. Real gh exit-code mapping across versions and multi-account setups. Closes with: a manual run against real gh.
4. aai-live rendering of the refusal text. Closes with: a UI check.

Everything else claimed in the delta was verifiable from the diff, the reviewer's repro and the re-run tests.

## Warning dispositions (H6)
- N1 (round 1): accepted residual. Already recorded; not re-raised.
- N2 (round 1): `fu-doctor-suite-real-gh-probe`. Already dispositioned; not re-raised.
- N3: recommended (a) remediate in tree by replaying the TEST-9125 mutation before the close.

## Next steps
1. Replay the TEST-9125 mutation, then confirm `mutation-gate --spec` gives GATE PASS.
2. Stage both review reports with the next commit.
3. Proceed to the PR.
