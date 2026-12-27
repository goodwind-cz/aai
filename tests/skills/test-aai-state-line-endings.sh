#!/usr/bin/env bash
#
# Test: aai-state-line-endings
# Every reader of docs/ai/STATE.yaml gives the same answer for LF, CRLF and mixed line endings, and
# every script that names STATE has a probe or a reason (spec-state-file-crlf). The writes are
# covered by test_094 of test-aai-state.sh.
#
# Usage:
#   bash tests/skills/test-aai-state-line-endings.sh               # every selector
#   bash tests/skills/test-aai-state-line-endings.sh test_001_...  # one selector (mutation-run.mjs)
#
# Exit codes: 0 pass | 1 fail
set -euo pipefail
SUITE_DIR="$(dirname "${BASH_SOURCE[0]}")"
READER_TEST="$SUITE_DIR/lib/state-line-endings.test.mjs"

log_fail() { echo "FAIL: $*" >&2; exit 1; }

# run_node_tests <TEST id>: the cases named with the id must pass; zero passing tests fails.
run_node_tests() {
  local id="$1" out rc=0
  out="$(env -u AAI_ROLE node --test --test-name-pattern "^$id:" "$READER_TEST" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test exited $rc"; }
  [[ "$out" =~ pass\ [1-9] ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test reported zero passing tests for the pattern"; }
  echo "PASS: $id"
}

test_001_readers_agree() { run_node_tests TEST-001; }
test_002_every_reader_is_listed() { run_node_tests TEST-002; }

main() {
  test_001_readers_agree
  test_002_every_reader_is_listed
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then "$1"; else main; fi
fi
