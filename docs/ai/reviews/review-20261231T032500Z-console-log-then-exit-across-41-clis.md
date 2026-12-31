```yaml
review:
  scope: "git diff 47be210d (uncommitted, branch chore/console-log-then-exit-across-41-clis) plus untracked docs/specs/SPEC-DRAFT-spec-pipe-safe-cli-output.md"
  spec: docs/specs/SPEC-DRAFT-spec-pipe-safe-cli-output.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-9981 tests/skills/test-aai-pipe-safe.sh:test_9981; seven scripts now use exit()/runMain() (lib/cli-pipe-guard.mjs) or process.exitCode (tracked-ignored.mjs:206-264); green in reviewer clone; RED under 3 mutations (guard exitCode->exit, tracked-ignored exitCode->exit, ride-sweep exit->process.exit)" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-9982 same file; green; RED when EPIPE match is broken in tracked-ignored.mjs:212 and in cli-pipe-guard.mjs (both mutations run in clone)" }
      - { ac: Spec-AC-03, call: compliant, citation: "tests/skills/test-aai-repo-tripwire.sh:524-526 sets AAI_RESIDUE_IN_TEST=1; direct bash run of test_007 passes in the change and FAILS on 47be210d with the lib/test-residue.sh NOTE" }
      - { ac: confirmed-scope, call: compliant, citation: "Will do 1: 7 scripts, test-aai-pipe-safe.sh, suite-map.yaml, test-aai-hygiene-pack.sh (test_108/109 copy the guard lib into their lone-script fixtures), test-aai-ride-sweep.sh (same), CHANGELOG.md. Will do 2: the eight intakes, decisions.jsonl, EVENTS/test-runs ledgers. Will do 3: test-aai-repo-tripwire.sh. No unmapped path." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: "docs/specs/SPEC-0213 (TEST-1700 mutation cell)", line: 0, issue: "frozen spec SPEC-0213 mutates process.exit(1) in tracked-ignored.mjs, which no longer exists there; mutation-run --replay of that spec changes nothing", failure_scenario: "a later replay of SPEC-0213 reports an unmutated file as a survived/no-op mutation; the test itself still fails on a wrong exit code (validation NB-1)" }
    note: "D1 claim (no try block in the six guard-library scripts holds a call that reaches exit()) re-verified by reading every try/catch in the six files: all bodies are fs reads, execFileSync, JSON.parse or pure functions; exit()/usage()/refuse()/fail() are called only outside try bodies (or from a catch clause, which is safe). ride-sweep main() catches only e.refused and calls exit(code) after the try. No residual process.exit remains in the six; tracked-ignored keeps one in usage() (usage text only, no preceding large output) and in the EPIPE handler (by design)."
  cannot_verify:
    - { claim: "Linux/CI behaviour of the seven scripts and of TEST-9981/9982 (the spec itself names this residual)", closes_with: "the CI run of the PR on ubuntu" }
    - { claim: "Windows behaviour of the seven scripts", closes_with: "the Pester/Windows CI leg or a manual run" }
    - { claim: "mutation cell of TEST-007 (sed with an escaped pipe in a Test Plan table cell) bites on aai-run-tests.sh", closes_with: "mutation-run --replay by the close step (validation reports 3/3 reddened; not re-run by this review)" }
    - { claim: "the 45 closure-evidence rows across the eight intakes; spot-checked 6 (append-only grep, restore-from-git grep, test-runs.jsonl tracked and not ignored, pipe-grep-q baseline, follow-up ledger entries, TEST-436 mention) and all matched; the rest rest on the validation report's closure-evidence-checks", closes_with: "validation's closure-evidence-checks.txt plus docs-audit --check --strict after the close" }
    - { claim: "observation O2 (other scripts print only small output before exit) was read, not measured", closes_with: "a corpus sweep of all .aai/scripts print-then-exit paths; NB-4 of validation" }
    - { claim: "full sweep, pre-commit-checks and merge-cleanup suites", closes_with: "the full sweep owed by the close step" }
  overall: pass
```

# Code review: console-log-then-exit-across-41-clis

Scope: uncommitted diff over 47be210d plus the untracked spec. Spec: SPEC-DRAFT-spec-pipe-safe-cli-output. Reviewer ran in a local clone with the changed files copied over; the shipping checkout was only read.

## Evidence run (reviewer clone)

- test-aai-pipe-safe.sh: all five tests pass (TEST-9981, TEST-9982 included).
- Mutations, each restored byte-identical afterwards: tracked-ignored EPIPE match broken -> TEST-9982 FAIL (EPIPE on stderr); guard EPIPE match broken -> TEST-9982 FAIL (six scripts); guard `process.exitCode = err.code` -> `process.exit(err.code)` -> TEST-9981 FAIL (cut at 65536 bytes); tracked-ignored `process.exitCode = 1` -> `process.exit(1)` -> TEST-9981 FAIL (65460 of 91490); ride-sweep `exit(code)` -> `process.exit(code)` -> TEST-9981 FAIL (65536 of 163249).
- test-aai-repo-tripwire.sh test_007 run directly with bash: PASS on the change, FAIL on 47be210d.
- test-aai-ride-sweep.sh, test-aai-tracked-ignored.sh, test-aai-unattended.sh, test-aai-roadmap.sh: pass. test-aai-hygiene-pack.sh test_105 to test_109: pass.
- spec-lint on the spec: pass.
- No other suite copies one of the six guard-library scripts alone into a fixture (whole-directory copies carry lib/); tracked-ignored is copied alone by three suites and has no lib import, as the spec's O3 states.

## Findings

1. NON-BLOCKING (P3), SPEC-0213 TEST-1700 mutation cell is stale after the change. Disposition: promoted, already filed in docs/ai/decisions.jsonl as `fu-spec-0213-test1700-mutation-stale`; changing a frozen spec's cell needs an amendment, outside this scope. The review reproduced the root fact (tracked-ignored.mjs no longer contains `process.exit(1)`).

No BLOCKING findings. Warning disposition: finding 1 is filed (decision id above); STATE code_review.notes should quote it.

security_relevant: false

## Next steps

Close step: status flip, AC table flip (Spec-AC-01..03 to done with TEST-9981, TEST-9982, TEST-007), spec numbering, regenerated pages, full sweep, commit with this report staged.
