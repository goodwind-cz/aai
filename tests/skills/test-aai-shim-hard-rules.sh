#!/usr/bin/env bash
#
# Test: aai-shim-hard-rules — the project-owned hard-rules file
# (docs/ai/project-overrides/hard-rules.md) rendered by aai-sync into a marked
# region near the top of every agent instruction shim, preserved on every sync
# and capped at 3072 bytes (spec-shim-hard-rules, TEST-6640..6646).
# The cases live in tests/skills/lib/shim-hard-rules.test.mjs (node:test); each
# function below runs the cases named with its TEST id and fails when none ran.
# Scratch directories are created and removed by tests/skills/lib/sync-reference.mjs
# (own prefix and ownership marker). bash 3.2 compatible.
#
# Usage:
#   bash tests/skills/test-aai-shim-hard-rules.sh                  # run all
#   bash tests/skills/test-aai-shim-hard-rules.sh test_6641_render
#
# Exit codes: 0 pass, 1 fail, 42 skip.

set -euo pipefail

TEST_NAME="aai-shim-hard-rules"
SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" != "${BASH_SOURCE[0]}" ]] || SCRIPT_DIR="."
case "$SCRIPT_DIR" in /*) ;; *) SCRIPT_DIR="$PWD/$SCRIPT_DIR" ;; esac
PROJECT_ROOT="${SCRIPT_DIR%/tests/skills}"
NODE_TEST="$PROJECT_ROOT/tests/skills/lib/shim-hard-rules.test.mjs"

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  [[ -f "$NODE_TEST" ]] || log_fail "tests/skills/lib/shim-hard-rules.test.mjs does not exist"
}

# run_node_tests <TEST id>: the cases named with the id must pass; zero passing cases is a failure.
run_node_tests() {
  local id="$1" out rc=0
  out="$(env -u AAI_ROLE node --test --test-reporter=tap --test-name-pattern "$id" "$NODE_TEST" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test exited $rc"; }
  local named="ok [0-9]+ - $id "
  [[ "$out" =~ pass\ [1-9] && "$out" =~ $named ]] || { printf '%s\n' "$out" >&2; log_fail "$id: no passing case named $id"; }
  log_pass "$id"
}

test_6640_absent_unchanged() { run_node_tests TEST-6640; }
test_6641_render() { run_node_tests TEST-6641; }
test_6642_preserved() { run_node_tests TEST-6642; }
test_6643_cap_and_refusals() { run_node_tests TEST-6643; }
test_6644_size_budget() { run_node_tests TEST-6644; }
test_6645_helpers() { run_node_tests TEST-6645; }
test_6646_canon() { run_node_tests TEST-6646; }

main() {
  check_deps
  test_6640_absent_unchanged
  test_6641_render
  test_6642_preserved
  test_6643_cap_and_refusals
  test_6644_size_budget
  test_6645_helpers
  test_6646_canon
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then check_deps; "$1"; else main; fi
fi
