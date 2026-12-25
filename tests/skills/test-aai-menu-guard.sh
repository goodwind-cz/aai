#!/usr/bin/env bash
#
# Test: menu-guard.mjs and the rule it backs (spec-question-is-a-menu-guard).
# TEST-9601 is shell-native; TEST-9602 to TEST-9607 are node:test cases in
# tests/skills/lib/menu-guard.test.mjs, each run by its id.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

_src="${BASH_SOURCE[0]}"
[[ "$_src" == */* ]] || _src="./$_src"
SCRIPT_DIR="${_src%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$PWD/$SCRIPT_DIR"
SCRIPT_DIR="${SCRIPT_DIR%/.}"
PROJECT_ROOT="${SCRIPT_DIR%/tests/skills}"
NODE_TEST="$PROJECT_ROOT/tests/skills/lib/menu-guard.test.mjs"

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
}

# node_cases <TEST-id>: a pattern that matches nothing would pass vacuously, so
# the TAP tally must show a passing case and no failing one.
node_cases() {
  local id="$1" out="" rc=0 passed failed
  out="$(env -u AAI_ROLE node --test --test-reporter=tap --test-name-pattern="^$id " "$NODE_TEST" 2>&1)" || rc=$?
  passed="$(printf '%s\n' "$out" | sed -n 's/^# pass \([0-9][0-9]*\)$/\1/p')"
  failed="$(printf '%s\n' "$out" | sed -n 's/^# fail \([0-9][0-9]*\)$/\1/p')"
  if [[ "$rc" -ne 0 || "${failed:-1}" != 0 || "${passed:-0}" -lt 1 ]]; then
    printf '%s\n' "$out" | sed -n '1,60p' >&2
    log_fail "$id (rc=$rc pass=${passed:-?} fail=${failed:-?})"
  fi
  log_pass "$id ($passed node case(s))"
}

# has <file> <text>: the file holds the text, line breaks counted as spaces.
has() {
  local flat
  flat="$(tr '\n' ' ' < "$PROJECT_ROOT/$1" | tr -s ' ')"
  [[ "$flat" == *"$2"* ]] || log_fail "TEST-9601: $1 must say: $2"
}

test_9601_rule() {
  has .aai/AGENTS.md 'text options only without a menu tool.'
  has .aai/AGENTS.md 'A dismissed or interrupted menu postpones only that question.'
  has .aai/ROLE_COMMON.md 'Use `AskUserQuestion` (Claude Code) or `request_user_input_async` when available'
  has .aai/ROLE_COMMON.md 'Only without a menu tool show identical numbered options in text and wait.'
  has .aai/ROLE_COMMON.md 'A dismissed or interrupted menu postpones only that one question; ask the next one with a menu again.'
  log_pass "TEST-9601 the rule covers a dismissed menu and options in text"
}
test_9602_samples() { node_cases TEST-9602; }
test_9603_claude_once() { node_cases TEST-9603; }
test_9604_claude_not_active() { node_cases TEST-9604; }
test_9605_codex() { node_cases TEST-9605; }
test_9606_overlay() { node_cases TEST-9606; }
test_9607_cost() { node_cases TEST-9607; }

main() {
  check_deps
  if [[ $# -ge 1 ]]; then
    [[ "$(type -t "$1" 2>/dev/null || true)" == "function" ]] || { echo "unknown test: $1" >&2; exit 2; }
    "$1"
    exit 0
  fi
  test_9601_rule
  test_9602_samples
  test_9603_claude_once
  test_9604_claude_not_active
  test_9605_codex
  test_9606_overlay
  test_9607_cost
  echo "All tests passed!"
}

main "$@"
