---
id: detached-sweep-test-runs
type: issue
number: null
status: draft
links:
  pr: []
  commits: []
---

# A full sweep in a detached proof dirties the tree it must leave clean; TEST-443 parses unchecked output 78 times

## Summary

Two open follow-ups from the detached-proof-uninitialized-gitlink ride (ISSUE-0139 / SPEC-0349), fixed together:

1. `fu-detached-sweep-test-runs-dirty` (P1). The full skills sweep that Validation runs inside its detached proof checkout appends one record to the tracked `docs/ai/tests/test-runs.jsonl`. The proof handoff (`check-role-output.mjs --proof-root/--proof-head/--proof-base`) requires the proof to be clean after its immutable commit, apart from `docs/ai/EVENTS.jsonl`, so it refuses every detached Validation PASS after the very sweep it demands. Every validation round has needed a manual workaround.
2. `fu-follow-ups-test443-empty-json` (P2). `tests/skills/test-aai-follow-ups.sh` TEST-443 runs `follow-ups.mjs list --status all --json 2>/dev/null` once per frozen bucket id (78 times) and pipes each stdout straight into `JSON.parse`. Under 8-wide sweep load one call produced empty stdout and the suite died with `SyntaxError: Unexpected end of JSON input`, turning a green ride's full sweep red.

## Type

- bug

## Impact

- (1) Blocks the detached full-sweep Validation path deterministically in every repository that tracks the run ledger (this one). Severity high.
- (2) A load-only flake that turns a green full sweep red and hides its cause. Severity medium.

## Current Behavior

(1) `tests/skills/test-framework.sh` ends every run with `aai_locked_append "$PROJECT_ROOT/docs/ai/tests/test-runs.jsonl" ...`, whatever the checkout's state. In the proof checkout of 2026-12-08 (df353fb9, sweep test-20261208-210403) the handoff then failed with:

```text
ROLE-OUTPUT-VIOLATION: E-VALIDATION-PROOF proof has changes after its immutable commit: " M docs/ai/tests/test-runs.jsonl"
```

`verifyValidationProof` excludes only `docs/ai/EVENTS.jsonl` from its clean-status pathspec.

(2) Evidence: `tests/skills/results/test-20261208-224504/aai-follow-ups.log` in the proof checkout of that ride. The run was fully isolated (`suites_isolated` 148 of 148), so no other suite shared the checkout. The suite's last lines are the TEST-443 info line and the parse error; V8 prints an empty source line, so the reader received zero bytes. The writer's stderr was discarded by `2>/dev/null` and its exit status was never read, so the cause of the empty output was not recorded. A rerun of the suite alone passed.

Investigation for this intake:

- No writer races the reader. Within the suite, nothing writes, moves, truncates or removes `docs/ai/decisions.jsonl` (every `add`/`close`/`reopen` call targets a fixture ledger through `--ledger`). The suite ran in its own disposable clone. No stub sits on `PATH`.
- The writer is sound in isolation. `follow-ups.mjs` reads the ledger with one `readFileSync` and leaves through `cli-pipe-guard.mjs`, which drains stdout before exit (TEST-018..022 already prove the >64 KB pipe case). A bounded stress run (12 parallel workers, 25 calls each, 300-second cap) produced no empty or unparseable output.
- So the one empty stdout was a failed `node` process whose reason the test threw away. The structural defects are in the test: the exit status is unchecked, stderr is discarded, and the same read is repeated 78 times. Each repeat is another chance for a process failure under load.

## Expected Behavior

(1) A framework run whose checkout has a detached `HEAD` records its run line outside the tracked tree, in the gitignored `tests/skills/results/detached-runs.jsonl`, and says so in its output. An attached checkout keeps appending to `docs/ai/tests/test-runs.jsonl` exactly as today. The proof handoff stays unchanged and accepts no new dirt. The merge protocol in `.aai/SUBAGENT_PROTOCOL.md` already copies the report and evidence from the proof to publication. It also carries that run line from the proof into publication's `docs/ai/tests/test-runs.jsonl`, so the committed ledger still records the sweep.

(2) TEST-443 reads the ledger once, through the suite's `run_fu` helper, which captures the exit status and stderr. If the status is non-zero or the output does not parse, the test fails with one message that names both. It then checks all 78 ids against that single document in one `node` process. There is no retry.

## Steps to Reproduce

1. (1) In a detached checkout of this repository (`git worktree add --detach <dir> HEAD`), run `bash tests/skills/test-framework.sh --skill <any suite>`. `git status --porcelain` then shows ` M docs/ai/tests/test-runs.jsonl`.
2. (2) Not reproducible on demand: the failure needs an unexplained process failure under load. A stub `follow-ups.mjs` that prints nothing and exits 2 shows the reporting defect deterministically. The current loop reports `Unexpected end of JSON input` instead of the exit status and stderr.

## Verification

- (1) A new framework case runs the framework in a detached fixture checkout and asserts: a clean `git status --porcelain`, one new line in `tests/skills/results/detached-runs.jsonl` carrying the run's `run_id`, and no new line in `docs/ai/tests/test-runs.jsonl`. A twin case in an attached checkout asserts the tracked ledger still grows. The existing ledger assertions (`test-aai-suite-reuse.sh` TEST-3272, `test-aai-sweep-parallel.sh`, `test-aai-suite-isolation.sh`) stay green.
- (1) The checker side: the TEST-5109 handoff fixture plus a dirty `docs/ai/tests/test-runs.jsonl` in the proof still refuses with `E-VALIDATION-PROOF`.
- (2) TEST-443 passes. A probe that points TEST-443's reader at a stub printing nothing with exit 2 fails with the exit status and stderr named, not a `SyntaxError`. A bounded stress loop that runs TEST-443 several times in parallel under load stays green.

## Constraints / Risks

- The handoff must never accept arbitrary dirt. This scope does not widen the checker's exclusions.
- Detecting a detached `HEAD` also covers CI, whose pull-request checkouts are detached. CI checkouts are discarded and nothing in CI reads the tracked run ledger, so this loses nothing. CI now leaves its tracked ledger untouched.
- The redirect file must not start with `test-`. `suite-reuse.mjs` and `aai-live-serve.mjs` pick the latest run directory by sorting `tests/skills/results/test-*`, and a `test-runs.jsonl` there would sort after every run directory.
- The merge protocol text is in `.aai/SUBAGENT_PROTOCOL.md`, which is outside the `.aai/*.prompt.md` byte glob (TEST-010/TEST-3278).
- No secret is referenced.

## Notes

- Prior art: ISSUE-0139 / SPEC-0349 (same handoff), SPEC-0137 D2 / AC-02 (the tracked append-only run ledger).
- Assumption: a detached `HEAD` is the signal for "a commit from this checkout cannot carry the ledger line". A detached checkout has no branch to commit the append to, so writing to the tracked file there can only produce dirt.
- Human intake time: null (autopilot default).
