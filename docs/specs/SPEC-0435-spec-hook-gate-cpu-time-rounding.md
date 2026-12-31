---
id: spec-hook-gate-cpu-time-rounding
type: spec
number: 435
status: done
mutation_gate: v1
frozen_sha256: 27c1795450c2850a7b838f46d60683ef9c215664f5f6af4218b1797d2a3ef33d
ceremony_level: 1
user_visible: false
product_doc: skip — a test helper changes; nothing a user sees or does changes
links:
  requirement: hook-gate-cpu-time-rounding
  intake: docs/issues/ISSUE-0194-hook-gate-cpu-time-rounding.md
  rfc: null
  pr:
    - 848
  commits: []
---

# The hook gate suite reads every CPU time bash prints

SPEC-FROZEN: true

Ceremony justification: one test helper and one new test case in the suite `aai-hook-gate`; no shipped file, no protected L3 path, no CI job and no limit changes.

## Links

- Requirement: `docs/issues/ISSUE-0194-hook-gate-cpu-time-rounding.md` (id `hook-gate-cpu-time-rounding`).
- Code: `runBounded` and `BOUNDED_RUNNER` in `tests/skills/lib/hook-gate.test.mjs`.
- Earlier fix of the 17 red main runs: `docs/specs/SPEC-0404-spec-load-flaky-tests.md` (PR 783).
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: none.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-31

### Will do
- Find the cause or causes of the intermittent `aai-hook-gate` failures and fix them in the suite or in the script under test.
- Add a test that fails without the fix.

### Won't do
- Drop or skip tests, add blind retries, or loosen what the hook gate refuses.
- Change branch protection or the CI job layout.

### Behaviour changes
- None for users.

## Implementation strategy

- Strategy: tdd
- Rationale: the defect has an exact input, the text bash 5.3 prints for a time just below a full second. The test is written first and seen failing on the unchanged helper.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree on branch `fix/hook-gate-cpu-time-rounding`.
- Base ref: origin/main
- Inline review scope: `tests/skills/lib/hook-gate.test.mjs`, `tests/skills/test-aai-hook-gate.sh`, the intake and this spec, against origin/main.
- Code review required: true

## Findings

| Cause | Evidence | State |
|-------|----------|-------|
| A limit of 8000 ms of elapsed time on a 32 MiB command | 17 of 17 failed main runs from 2026-12-11 to 2026-12-24, all TEST-3520, `no decision within 8000 ms` | Fixed by PR 783 on 2026-12-25. Since then 62 of 62 main runs and 7 of 7 nightly runs pass. |
| `TIMEFORMAT="%3U %3S"` under bash 5.3: 999500 to 999999 microseconds print as `0.:00` | Run 52187387475 (2026-12-27), `merge, LANG: no CPU time was recorded`. With the children user time set to end in .999700, bash 5.3.9 of Ubuntu 26.04 prints `0.:00`, and the unchanged TEST-3520 fails with the same text. Bash 5.2.21 prints `1.000`. | Fixed here |

The rounding is in `mkfmt` of `execute_cmd.c`: below six digits the fraction is rounded up to 1000 and the carry into the seconds is missing, so the first digit becomes the character after `9`. None of the upstream patches 001 to 020 of bash 5.3 changes it. With a precision of 6 nothing is rounded.

## Scope

D1. The bounded runner asks bash for six digits (`TIMEFORMAT="%6U %6S"`). Bash 5.3 then rounds nothing. An older bash caps the precision at three and prints three digits with a correct carry.

D2. The reader accepts three to six digits and computes in microseconds. A line that is not a time still gives null, so the assertions that ask for a CPU time still fail when there is none.

D3. No limit changes: `BUDGET_UNITS`, `UTF8_FACTOR` and `KILL_MS` stay. No CHANGELOG entry: only tests change.

## Acceptance Criteria Mapping

- Maps to: Will do 1
- Spec-AC-01: verified by `bash tests/skills/test-aai-hook-gate.sh test_8991_cpu_time_is_read`, exit 0; before the change exit 1 with `actual: null, expected: 1249.7`.
- Maps to: Will do 2
- Spec-AC-02: verified by the same command and by the mutation of TEST-8991; the whole suite stays green.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN bash 5.3 reports a CPU time whose fraction is 0.9995 s or more THEN the bounded runner SHALL return that time as a number. | done | TEST-8991 green, RED on the old helper, mutation reddens; `docs/ai/tdd/red-hook-gate-cpu-time-rounding.log`, `docs/ai/tdd/linux-hook-gate-cpu-time-rounding.log`; `docs/ai/reports/VALIDATION-hookgate-cpu-time-rounding.md` | — | D1, D2 |
| Spec-AC-02 | WHEN bash prints three digits, with a point or a comma, THEN the bounded runner SHALL return the time as before, and WHEN the line is no time THEN it SHALL return null. | done | TEST-8991 green; `docs/ai/tdd/green-hook-gate-cpu-time-rounding.log`; `docs/ai/reports/VALIDATION-hookgate-cpu-time-rounding.md` | — | D2 |

## Implementation plan

- `tests/skills/lib/hook-gate.test.mjs`: the format string and the reader in `BOUNDED_RUNNER`; a describe block TEST-8991 with a stub `bash` that prints what bash 5.3.9 prints for the asked precision.
- `tests/skills/test-aai-hook-gate.sh`: `test_8991_cpu_time_is_read`, called from `main` before the CPU cases.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-8991 | Spec-AC-01, Spec-AC-02 | integration | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_8991_cpu_time_is_read`: 0.9997 s of user and 0.25 s of system time under bash 5.3 read as 1249.7 ms; `1.000 0.250` reads as 1250 and `0,050 0,007` as 57; `0.:00 0.250` gives null | target tests/skills/lib/hook-gate.test.mjs; `sed:s/TIMEFORMAT="%6U %6S"/TIMEFORMAT="%3U %3S"/` asks for three digits again and the first case must fail | green |

Residual risks:
- The stub states what bash 5.3.9 prints; it does not run that bash. The real output and the real TEST-3520 were checked once in an Ubuntu 26.04 container, before and after the change. The hosted Linux runners use that version.
- Why the elapsed-time failures began on 2026-12-11 is not established. That limit no longer exists.

## Verification

- `bash tests/skills/test-aai-hook-gate.sh`
- One full sweep before close.
- PASS: TEST-8991 green and both Spec-AC terminal.

## Evidence contract

RED and GREEN logs and the mutation record under `docs/ai/tdd/` (local, not committed); the validation report under `docs/ai/reports/` (local).
