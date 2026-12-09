# Code Review: detached-sweep-test-runs (round 1)

security_relevant: true

```yaml
review:
  scope: "git diff origin/main...HEAD (base 87042ff3, head c2edfbe06876a40df87794142cb8c78b05c21078, branch fix/detached-sweep-test-runs)"
  spec: docs/specs/SPEC-DRAFT-spec-detached-sweep-test-runs.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "tests/skills/test-framework.sh:2213-2217,2229-2232; TEST-5480 re-run exit 0 under /bin/bash 3.2.57; mutation-TEST-5480.txt RED" }
      - { ac: Spec-AC-02, call: compliant, citation: "tests/skills/test-framework.sh:2213; TEST-5481 re-run exit 0; mutation-TEST-5481.txt RED" }
      - { ac: Spec-AC-03, call: compliant, citation: "check-role-output.mjs:874-876 status pathspec unchanged; TEST-5482 re-run exit 0; mutation-TEST-5482.txt RED (patch per amendment 1)" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/SUBAGENT_PROTOCOL.md:353-357; TEST-5485 re-run exit 0; mutation-TEST-5485.txt RED" }
      - { ac: Spec-AC-05, call: compliant, citation: "tests/skills/test-aai-follow-ups.sh:2201 single fu_read_registry_json call; TEST-5483 re-run exit 0; mutation-TEST-5483.txt RED" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/test-aai-follow-ups.sh:102-115; TEST-5484 re-run exit 0; mutation-TEST-5484.txt RED" }
      - { ac: Spec-AC-07, call: compliant, citation: "TEST-443 selector re-run exit 0; stress-443-20261209T190759Z.log passes=12 fails=0 (the earlier 0/12 log is marked void with cause)" }
      - { ac: Spec-AC-08, call: compliant, citation: "No single stored run of the exact five-suite command. The parts are: selected-core-r2-20261209T195541Z.log, run after ff42b099, has suite-reuse, sweep-parallel, role-output and suite-isolation PASS. selected-r3-20261209T200619Z.log, run after merge 556fc98d, has follow-ups, role-output and suite-isolation PASS. TEST-5109 re-run exit 0. See NB-3." }
      - { ac: Spec-AC-09, call: compliant, citation: "check-role-output.mjs:778-787,907; TEST-5486 re-run exit 0; mutation-TEST-5486.txt RED; red/green-5486 logs" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-role-output.sh, line: 1453,
          issue: "TEST-5486 does not test the D5 clauses 'mode must match' (tested.mode === candidate.mode) or 'symlinks excluded' (tested.mode !== 'link') on the tolerance branch",
          failure_scenario: "Delete `tested.mode === candidate.mode &&` from check-role-output.mjs:907. Then add a whole line to publication's ledger and run chmod +x on it. The handoff is accepted, and every TEST-5486 case still gives the same result, because none of them changes the mode." }
      - { rank: NON-BLOCKING, file: CHANGELOG.md, line: 40,
          issue: "'the checker still refuses any other change to a tracked file in the proof' overstates the rule. The proof status check still excludes docs/ai/EVENTS.jsonl, where a prefix-preserving append is accepted.",
          failure_scenario: "A reader appends to EVENTS.jsonl in a proof and, from the release note, expects a refusal. It is accepted, as it was before this change." }
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-DRAFT-spec-detached-sweep-test-runs.md, line: 99,
          issue: "The Spec-AC-08 Evidence cell cites only mutation-TEST-5109.txt. The exit-0 run of the named five-suite command is not stored as one log; the evidence is spread over two selected-run logs.",
          failure_scenario: "A closeout auditor follows the evidence cell and finds no run of the five suites together that exits 0." }
  cannot_verify:
    - { claim: "Orchestrator carry of the run line (D3) actually happens on a live detached ride", closes_with: "The first live detached ride: publication's docs/ai/tests/test-runs.jsonl holds the proof's run_id line, and the --proof-root checker exits 0." }
    - { claim: "CI pull-request checkouts (actions/checkout detached merge ref) now write detached-runs.jsonl and nothing in CI expects tracked-ledger growth on the real checkout", closes_with: "A green CI run on this PR. A grep of .github/ found no consumer, and fixture repos are fresh `git init -b main`, so they stay attached." }
    - { claim: "Spec-AC-08 five-suite command exits 0 as one invocation at HEAD c2edfbe0", closes_with: "Validation's independent re-run of the Spec-AC-08 command." }
    - { claim: "GNU/Linux bash behaviour of the new code (only bash 3.2 on macOS was exercised here)", closes_with: "CI Ubuntu run of the five suites." }
  overall: pass
```

## Scope and preflight

- Checkout `/Users/ales/Projects/aai-worktrees/detached-sweep-test-runs`, branch `fix/detached-sweep-test-runs`, HEAD `c2edfbe0`, matching the dispatch. Scope: `git diff origin/main...HEAD`.
- `git status --porcelain` shows only ` M docs/ai/tests/test-runs.jsonl`. That is uncommitted run telemetry and outside the reviewed diff, as the dispatch says.
- Ledgers in the diff: EVENTS +9/-0, decisions +6/-0, test-runs +6/-0. All are append-only (HAZ-LEDGER).
- Report location: the dispatch said `docs/ai/reports/…`. The binding prompt (`SKILL_CODE_REVIEW.prompt.md`) says `docs/ai/reviews/`, and the prompt is followed.
- Coaching check: the dispatch listed focus areas (a)–(e) without rating severity in advance or excluding any code. I reviewed the full scope.

## AC walk

See the YAML block. I re-ran every Test Plan selector except the Spec-AC-08 aggregate. TEST-5480 and TEST-5481 ran under `/bin/bash` 3.2.57. TEST-5482, 5485, 5486 and 5109 ran through `test-aai-role-output.sh`. TEST-5483, 5484 and 443 ran through `test-aai-follow-ups.sh`. All exited 0. Every mutation record shows verdict RED. The record that stayed GREEN for 5482 is the reason for amendment 1, and it is disclosed there. The changelog heading grep prints 1, and `spec-lint` passes.

The three amendments are in-scope disclosures. Amendment 3 (D5) is a real scope growth that was signed off as `none`. Under the project convention it is additive-with-disclosure. Note for the orchestrator: the canon assigns scope changes to the owner.

## Focus-area findings

(a) **Can the D5 tolerance be abused?** Code: `check-role-output.mjs:907`. I extracted `isLineAppend` and probed it with 11 cases: CRLF lines, CR-only tails, an empty proof file, an equal file, a truncated file, a rewritten first byte, a partial tail, and an appended empty line. Every result matched D5.
- Mode: the candidate's executable bits must equal the proof's.
- Symlinks: a publication symlink has mode `'link'`, so it never matches a numeric mode and falls through to the strict equality check. A proof symlink is excluded explicitly.
- Empty proof file: any whole lines are accepted. This is correct, because the proof's bytes are verified clean against HEAD first.
- Missing proof file: tracked and deleted in the proof gives a status refusal. Missing in publication makes `lstat` throw ENOENT, which is wrapped as `E-VALIDATION-PROOF` at line 1183. Untracked on one side gives `input set differs`.
- What remains open is the content of the appended lines, which can be anything. Grepping `.aai/scripts` for `skill_test` and `test-runs` found no gate that decides on ledger content: suite-reuse, pr-sweep and recheck treat the file as append-only telemetry. The tolerance is limited to one path and to the publication-versus-proof comparison only. Gap: the mode and link clauses have no test (NB-1).

(b) **Can detached detection misfire?** `run_ledger_is_detached` is at `test-framework.sh:2229-2232`.
- Unborn repo: `rev-parse --verify` fails, so the tracked ledger is used.
- Bare repo: HEAD is symbolic, so not detached.
- Not a Git checkout: the tracked ledger is used.
- `PROJECT_ROOT` in a subdirectory: `git -C` resolves the enclosing repository, which is the tree that would get dirty, so the answer is correct.
- Linked worktrees: HEAD is per worktree, so the answer is correct.
- CI pull-request checkouts are detached and now record to the ignored file. The spec decides this explicitly. No `.github/` step reads the ledger or checks for a clean tree. Fixture repos are fresh `git init -b main`, so the TEST-3272/3180/006 growth assertions stay attached.
- `suite-reuse` `scratchRepo` clones a detached root as detached, so the `ledgerWas` restore becomes a no-op. The `test-*` run-directory sort is protected by the file name.
- Edge cases accepted by the spec's residual 3: `git rebase -x` and bisect also detach HEAD. A `safe.directory` refusal makes detection fall back to the tracked path, which is the old behaviour.

(c) **Bash 3.2 and `set -euo pipefail`.**
- The predicate is only used in an `if`.
- `!` disables errexit for its own command.
- `local rows` is declared on its own line, so the assignment's exit status is not masked.
- `rows=$(printf | node …) || log_fail` checks the pipeline.
- `log_fail` exits (`test-aai-follow-ups.sh:68`).
- I tested bash 3.2 directly: `FU=x fn` scopes the variable to the function call (`after=1`), so TEST-5484's stub never leaks into later tests.
- Every reader is node, which reads to EOF, so there is no early-closing reader under pipefail.
- `printf` is a builtin, so the 1.3 MB registry document never reaches argv. Only 78 ids go through argv.
- INFO: `${#OUT}` counts characters, not bytes, under a UTF-8 locale. It is exact for the empty case the AC names.

(d) **Can the TEST-443 rewrite pass vacuously?** No.
- `union_count == 78` is asserted before the read.
- An empty registry (`[]` or `{items:[]}`) makes every id print `MISSING`, which fails through `bad_status`.
- An unknown document shape gives `items=[]` and the same failure.
- A node crash fails through `|| log_fail`.
- A missing `status` becomes `"undefined"`, which also fails.
- The `-` sentinel for `resolved_by` keeps the tab-separated `read` from collapsing an empty field.

(e) **CHANGELOG.** The entry is accurate about behaviour and written for consumers: it covers the detached proof, CI checkouts, publication's whole-line tolerance, the carry, and that runs on a branch are unchanged. It has one overstatement (NB-2). The TEST-443 sentences describe this repository's own suite; they do no harm.

## Warning dispositions (H6). The orchestrator records these.

- NB-1 (P3, assurance strength, no bite observed, no false record): recommended **(a) remediate in tree**. Add a mode-mismatch case (`chmod +x` on publication's ledger plus a whole-line append → exit 1) and a symlink case to TEST-5486. Fallback: `accepted residual: D5 mode/link clauses untested; the strict branch still refuses link-vs-file mismatches by construction`.
- NB-2 (P3, documentation precision): recommended **(a) remediate in tree**. Reword it to "still refuses any other change to a tracked file in the proof (apart from the existing EVENTS.jsonl append rule)".
- NB-3 (P3, evidence completeness): recommended **(a) remediate in tree**. Validation's independent run of the Spec-AC-08 command closes it. Cite that log in the Evidence cell.

## Next steps

Overall PASS with three NON-BLOCKING warnings. Each warning needs a disposition before closeout. Validation should run the exact Spec-AC-08 command and the independent probe of a detached clone.

## Orchestrator dispositions (2026-12-09)

- NB-1: remediated in tree. TEST-5486 now covers a mode change (chmod +x) and a symlink swap on publication's ledger. A scratch mutation that drops the mode and symlink clauses reddens it (`docs/ai/tdd/detached-sweep-test-runs/nb1-mode-mutation-*.log`).
- NB-2: remediated in tree. The CHANGELOG entry now names the long-standing `docs/ai/EVENTS.jsonl` append exemption.
- NB-3: remediated in tree. The exact Spec-AC-08 command ran once with exit 0 (`docs/ai/tdd/detached-sweep-test-runs/ac08-*.log`), and the AC-08 evidence cell cites it.
- Spec changes were disclosed as a measurement-class amendment. The delta touches only `tests/**`, `CHANGELOG.md` and `docs/**`, so the green detached full sweep `test-20261209-212250` at c2edfbe0 is reused (`round-budget sweep-plan`).
