#!/usr/bin/env bash
#
# Test: typed writes of the review scope and the validation waiver
# (spec-typed-scope-and-waiver-writes).
#
# TEST-001..TEST-011 run as node:test cases in tests/skills/lib/typed-writes.test.mjs,
# each selected by its TEST id prefix so mutation-run.mjs can target one row.
# TEST-010 also runs tests/skills/typed-writes.Tests.ps1 where pwsh and Pester exist;
# the windows-5_1 CI job runs it under both engines.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

TEST_NAME="aai-typed-writes"
_src="${BASH_SOURCE[0]}"
[[ "$_src" == */* ]] || _src="./$_src"
SCRIPT_DIR="${_src%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$PWD/$SCRIPT_DIR"
SCRIPT_DIR="${SCRIPT_DIR%/.}"
PROJECT_ROOT="${SCRIPT_DIR%/tests/skills}"
NODE_TEST="$PROJECT_ROOT/tests/skills/lib/typed-writes.test.mjs"
PESTER_TEST="$PROJECT_ROOT/tests/skills/typed-writes.Tests.ps1"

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
    printf '%s\n' "$out" | sed -n '1,80p' >&2
    log_fail "$id node cases failed (rc=$rc pass=${passed:-?} fail=${failed:-?})"
  fi
  log_pass "$id ($passed node case(s))"
}

test_001_list_round_trip() { node_cases TEST-001; }
test_002_list_survives_other_writers() { node_cases TEST-002; }
test_003_text_scope_one_reading() { node_cases TEST-003; }
test_004_unreadable_list_is_named() { node_cases TEST-004; }
test_005_ambiguous_scope_refused() { node_cases TEST-005; }
test_006_waiver_write_opens_gate() { node_cases TEST-006; }
test_007_waiver_write_refusals() { node_cases TEST-007; }
test_008_unattended_gate_parks() { node_cases TEST-008; }
test_009_rfc_phase_b_row() { node_cases TEST-009; }

test_010_powershell_round_trip() {
  node_cases TEST-010
  local rc=0 out=""
  if ! command -v pwsh >/dev/null 2>&1; then
    log_info "TEST-010 local Pester run not possible (pwsh not found); the windows-5_1 CI job runs it"
    return 0
  fi
  out="$(TYPED_WRITES_PESTER="$PESTER_TEST" pwsh -NoProfile -NonInteractive -Command 'if (-not (Get-Module -ListAvailable Pester | Where-Object { $_.Version.Major -ge 5 })) { exit 42 }; $r = Invoke-Pester -Path $env:TYPED_WRITES_PESTER -PassThru -Output Detailed; if ($r.FailedCount -gt 0 -or $r.FailedContainersCount -gt 0 -or $r.PassedCount -lt 1 -or $r.SkippedCount -gt 0) { exit 1 }; exit 0' 2>&1 </dev/null)" || rc=$?
  if [[ "$rc" -eq 42 ]]; then
    log_info "TEST-010 local Pester run not possible (Pester 5 not installed); the windows-5_1 CI job runs it"
    return 0
  fi
  if [[ "$rc" -ne 0 ]]; then
    printf '%s\n' "$out" | sed -n '1,80p' >&2
    log_fail "TEST-010 typed-writes.Tests.ps1 failed under pwsh (rc=$rc)"
  fi
  log_pass "TEST-010 typed-writes.Tests.ps1 passes under pwsh"
}

test_011_prompts_name_typed_writes() { node_cases TEST-011; }

ALL_TESTS="test_001_list_round_trip test_002_list_survives_other_writers test_003_text_scope_one_reading test_004_unreadable_list_is_named test_005_ambiguous_scope_refused test_006_waiver_write_opens_gate test_007_waiver_write_refusals test_008_unattended_gate_parks test_009_rfc_phase_b_row test_010_powershell_round_trip test_011_prompts_name_typed_writes"

main() {
  check_deps
  local want="${1:-}" t ran=0
  for t in $ALL_TESTS; do
    if [[ -n "$want" && "$t" != "$want" && "$t" != "test_${want}"* ]]; then continue; fi
    "$t"
    ran=$((ran + 1))
  done
  [[ "$ran" -gt 0 ]] || log_fail "no test matches '$want'"
  echo "ALL TESTS PASSED: $TEST_NAME ($ran)"
}

main "$@"
