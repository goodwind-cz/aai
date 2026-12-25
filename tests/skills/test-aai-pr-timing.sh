#!/usr/bin/env bash
#
# Test: the step record of the PR ceremony (spec-pr-phase-timing).
#
# TEST-8101..TEST-8107, TEST-8109 and TEST-8110 run as node:test cases in tests/skills/lib/pr-timing.test.mjs,
# each selected by its TEST id prefix.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

TEST_NAME="aai-pr-timing"
# Path math without a cd inside a command substitution (cd-subshell-leak gate).
_src="${BASH_SOURCE[0]}"
[[ "$_src" == */* ]] || _src="./$_src"
SCRIPT_DIR="${_src%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$PWD/$SCRIPT_DIR"
SCRIPT_DIR="${SCRIPT_DIR%/.}"
PROJECT_ROOT="${SCRIPT_DIR%/tests/skills}"
NODE_TEST="$PROJECT_ROOT/tests/skills/lib/pr-timing.test.mjs"

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
}

# node_cases <TEST-id>: run the node:test cases whose name starts with the id.
# A pattern that matches nothing would pass vacuously, so the TAP tally must
# show at least one passing case and no failing one.
node_cases() {
  local id="$1" out="" rc=0 passed failed
  out="$(env -u AAI_ROLE node --test --test-reporter=tap --test-name-pattern="^$id " "$NODE_TEST" 2>&1)" || rc=$?
  passed="$(printf '%s\n' "$out" | sed -n 's/^# pass \([0-9][0-9]*\)$/\1/p')"
  failed="$(printf '%s\n' "$out" | sed -n 's/^# fail \([0-9][0-9]*\)$/\1/p')"
  if [[ "$rc" -ne 0 || "${failed:-1}" != 0 || "${passed:-0}" -lt 1 ]]; then
    printf '%s\n' "$out" | sed -n '1,60p' >&2
    log_fail "$id node cases failed (rc=$rc pass=${passed:-?} fail=${failed:-?})"
  fi
  log_pass "$id ($passed node case(s))"
}

test_8101_complete_ceremony() { node_cases TEST-8101; }
test_8102_refused_and_failed() { node_cases TEST-8102; }
test_8103_interrupted_and_resumed() { node_cases TEST-8103; }
test_8104_runs_stay_apart() { node_cases TEST-8104; }
test_8105_unknown_is_unknown() { node_cases TEST-8105; }
test_8106_unwritable_record() { node_cases TEST-8106; }
test_8107_outside_a_ceremony_and_wiring() { node_cases TEST-8107; }
test_8109_marked_runs_record_nothing() { node_cases TEST-8109; }
test_8110_powershell_exit_value() { node_cases TEST-8110; }

main() {
  echo "Testing $TEST_NAME (spec-pr-phase-timing)"
  check_deps
  test_8101_complete_ceremony
  test_8102_refused_and_failed
  test_8103_interrupted_and_resumed
  test_8104_runs_stay_apart
  test_8105_unknown_is_unknown
  test_8106_unwritable_record
  test_8107_outside_a_ceremony_and_wiring
  test_8109_marked_runs_record_nothing
  test_8110_powershell_exit_value
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  # Single-function invocation mode (mutation-run.mjs positional dispatch).
  if [[ -n "${1:-}" ]]; then
    "$1"
  else
    main "$@"
  fi
fi
