#!/usr/bin/env bash
# Invoke from repository root through .aai/scripts/aai-run-tests.sh.
test_winner() {
  node --test --test-name-pattern=TEST-001 prototypes/decision-panel/broker.test.mjs || {
    echo 'FAIL: TEST-001 canonical winner changed or binding failed'
    return 1
  }
}
test_crash() {
  node --test --test-name-pattern=TEST-004 prototypes/decision-panel/broker.test.mjs || {
    echo 'FAIL: TEST-004 crash recovery or unique sample effect failed'
    return 1
  }
}
test_codex_session() {
  node --test --test-name-pattern='resuming a saved chat decision' prototypes/decision-panel/codex.test.mjs || {
    echo 'FAIL: TEST-002 Codex adapter routed to another thread'
    return 1
  }
}
test_claude_session() {
  node --test --test-name-pattern='Claude launcher routes' prototypes/decision-panel/routing.test.mjs || {
    echo 'FAIL: TEST-003 Claude adapter routed to another native session'
    return 1
  }
}
case "${1:-all}" in
  test_winner|test_crash|test_codex_session|test_claude_session)
    "$1"
    ;;
  all) node --test prototypes/decision-panel/broker.test.mjs ;;
  *) echo 'Unknown test selector' >&2; exit 2 ;;
esac
