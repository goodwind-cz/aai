#!/usr/bin/env bash
#
# Test: aai-live-intake-queue
# The dashboard's "Waits on you" intake items (spec-live-intake-panel, TEST-7720..7726): stranded
# intakes, intake PRs waiting to merge and intakes waiting for scope confirmation; the idle line beside
# them (intake-followups, TEST-7743). The node file
# uses a local bare origin and a stub gh (an explicit path, or first on PATH for the server); no
# case reaches GitHub, and its servers listen on free ports, never on 7331/7332.
#
# Usage:
#   bash tests/skills/test-aai-live-intake-queue.sh               # every selector
#   bash tests/skills/test-aai-live-intake-queue.sh test_7720     # one selector (mutation-run.mjs)
#
# Exit codes: 0 pass | 1 fail
set -euo pipefail
SUITE_DIR="$(dirname "${BASH_SOURCE[0]}")"
QUEUE_TEST="$SUITE_DIR/lib/live-intake-queue.test.mjs"

log_fail() { echo "FAIL: $*" >&2; exit 1; }

# run_node_tests <TEST id>: the cases named with the id must pass; zero passing tests fails.
run_node_tests() {
  local id="$1" out rc=0
  out="$(env -u AAI_ROLE node --test --test-name-pattern "$id" "$QUEUE_TEST" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test exited $rc"; }
  [[ "$out" =~ pass\ [1-9] ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test reported zero passing tests for the pattern"; }
  echo "PASS: $id"
}

test_7720() { run_node_tests TEST-7720; }
test_7721() { run_node_tests TEST-7721; }
test_7722() { run_node_tests TEST-7722; }
test_7723() { run_node_tests TEST-7723; }
test_7724() { run_node_tests TEST-7724; }
test_7725() { run_node_tests TEST-7725; }
test_7726() { run_node_tests TEST-7726; }
test_7743() { run_node_tests TEST-7743; }
test_9825() { run_node_tests 'live-reliability TEST-006'; }  # spec-live-reliability

main() {
  test_7720; test_7721; test_7722; test_7723; test_7724; test_7725; test_7726; test_7743
  test_9825
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then "$1"; else main; fi
fi
