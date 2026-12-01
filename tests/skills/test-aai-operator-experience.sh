#!/usr/bin/env bash
# Codex operator experience; prompt tests do not attest client UI delivery.
set -euo pipefail
operator_case() {
  local id="$1" out rc=0
  out="$(node --test --test-reporter=tap --test-name-pattern="^$id " tests/skills/lib/ride-status.test.mjs 2>&1)" || rc=$?
  printf '%s\n' "$out"
  if [[ "$rc" -ne 0 ]]; then echo "FAIL: $id operator case" >&2; return 1; fi
  echo "PASS: $id operator case"
}
test_5101_native_choice() { operator_case TEST-5101; }
test_5102_bound_answer() { operator_case TEST-5102; }
test_5107_milestones() { operator_case TEST-5107; }
test_5108_codex_stop() { operator_case TEST-5108; }
test_5109_scoped_sweep() { operator_case TEST-5109; }
test_5110_prompt_ledger() { operator_case TEST-5110; }
main() {
  if [[ $# -gt 0 ]]; then
    declare -F "$1" >/dev/null || { echo "Unknown test: $1" >&2; return 2; }
    case "$1" in
      test_5101_native_choice|test_5102_bound_answer|test_5107_milestones|test_5108_codex_stop|test_5109_scoped_sweep|test_5110_prompt_ledger) "$1" ;;
      *) echo "Unknown test: $1" >&2; return 2 ;;
    esac
    return
  fi
  test_5101_native_choice
  test_5102_bound_answer
  test_5107_milestones
  test_5108_codex_stop
  test_5109_scoped_sweep
  test_5110_prompt_ledger
}
main "$@"
