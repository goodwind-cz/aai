#!/usr/bin/env bash
#
# Test: aai-intake-doc-pr
# The intake documentation PR (SPEC-0344) and its default auto-merge plus the stranded-intake
# detector (spec-intake-lands-on-main, TEST-7330..7341), and the wait-and-merge fallback with the
# intake.merge setting (spec-intake-merge-fallback, TEST-7360..7369), and the aai-live submit's timeout and
# exit-4 reasons (intake-followups, TEST-7740..7742), and the intake creation event (spec-open-work-age, TEST-7805), and the named host-CLI refusal (spec-doctor-gh-cli, TEST-9124), and push to main first with a non-blocking PR fallback and the intake-only ref-guard exception (spec-intake-push-to-main, TEST-8301..8310), and the identity refusal text, the header-refusal marker and an intake already on main (spec-intake-identity-refusal-names-field, TEST-8401..8406). Both node files use a stubbed gh and a
# local bare origin; nothing reaches GitHub.
#
# Usage:
#   bash tests/skills/test-aai-intake-doc-pr.sh               # every selector, then the rest of the SPEC-0344 file
#   bash tests/skills/test-aai-intake-doc-pr.sh test_7330     # one selector (mutation-run.mjs)
#
# Exit codes: 0 pass | 1 fail
set -euo pipefail
SUITE_DIR="$(dirname "${BASH_SOURCE[0]}")"
DOC_PR_TEST="$SUITE_DIR/lib/intake-doc-pr.test.mjs"
STRANDED_TEST="$SUITE_DIR/lib/intake-stranded.test.mjs"

log_fail() { echo "FAIL: $*" >&2; exit 1; }

# run_node_tests <TEST id> <file>: the cases named with the id must pass; zero passing tests fails.
run_node_tests() {
  local id="$1" file="$2" out rc=0
  out="$(env -u AAI_ROLE node --test --test-name-pattern "$id" "$file" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test exited $rc"; }
  [[ "$out" =~ pass\ [1-9] ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test reported zero passing tests for the pattern"; }
  echo "PASS: $id"
}

test_7330() { run_node_tests TEST-7330 "$DOC_PR_TEST"; }
test_7331() { run_node_tests TEST-7331 "$DOC_PR_TEST"; }
test_7332() { run_node_tests TEST-7332 "$DOC_PR_TEST"; run_node_tests TEST-006 "$DOC_PR_TEST"; }
test_7333() { run_node_tests TEST-7333 "$DOC_PR_TEST"; }
test_7334() { run_node_tests TEST-7334 "$DOC_PR_TEST"; }
test_7335() { run_node_tests TEST-7335 "$DOC_PR_TEST"; }
test_7336() { run_node_tests TEST-7336 "$STRANDED_TEST"; }
test_7338() { run_node_tests TEST-7338 "$STRANDED_TEST"; }
test_7339() { run_node_tests TEST-7339 "$STRANDED_TEST"; }
test_7340() { run_node_tests TEST-7340 "$STRANDED_TEST"; }
test_7360() { run_node_tests TEST-7360 "$DOC_PR_TEST"; }
test_7361() { run_node_tests TEST-7361 "$DOC_PR_TEST"; }
test_7362() { run_node_tests TEST-7362 "$DOC_PR_TEST"; }
test_7363() { run_node_tests TEST-7363 "$DOC_PR_TEST"; }
test_7364() { run_node_tests TEST-7364 "$DOC_PR_TEST"; }
test_7365() { run_node_tests TEST-7365 "$DOC_PR_TEST"; }
test_7366() { run_node_tests TEST-7366 "$DOC_PR_TEST"; }
test_7367() { run_node_tests TEST-7367 "$DOC_PR_TEST"; }
test_7368() { run_node_tests TEST-7368 "$DOC_PR_TEST"; }
test_7369() { run_node_tests TEST-7369 "$DOC_PR_TEST"; }
test_7341() { run_node_tests TEST-7341 "$DOC_PR_TEST"; run_node_tests TEST-001 "$DOC_PR_TEST"; }
test_7740() { run_node_tests TEST-7740 "$DOC_PR_TEST"; }
test_7741() { run_node_tests TEST-7741 "$DOC_PR_TEST"; }
test_7742() { run_node_tests TEST-7742 "$DOC_PR_TEST"; }
test_7744() { run_node_tests TEST-7744 "$STRANDED_TEST"; }
test_7745() { run_node_tests TEST-7745 "$STRANDED_TEST"; }
test_7746() { run_node_tests TEST-7746 "$STRANDED_TEST"; }
test_7805() { run_node_tests TEST-7805 "$DOC_PR_TEST"; }
test_9124() { run_node_tests TEST-9124 "$DOC_PR_TEST"; }
test_8301() { run_node_tests TEST-8301 "$DOC_PR_TEST"; }
test_8302() { run_node_tests TEST-8302 "$DOC_PR_TEST"; }
test_8303() { run_node_tests TEST-8303 "$DOC_PR_TEST"; }
test_8304() { run_node_tests TEST-8304 "$DOC_PR_TEST"; }
test_8305() { run_node_tests TEST-8305 "$DOC_PR_TEST"; }
test_8306() { run_node_tests TEST-8306 "$DOC_PR_TEST"; }
test_8307() { run_node_tests TEST-8307 "$DOC_PR_TEST"; }
test_8308() { run_node_tests TEST-8308 "$DOC_PR_TEST"; }
test_8309() { run_node_tests TEST-8309 "$DOC_PR_TEST"; }
test_8310() { run_node_tests TEST-8310 "$DOC_PR_TEST"; }
test_8401() { run_node_tests TEST-8401 "$DOC_PR_TEST"; }
test_8402() { run_node_tests TEST-8402 "$DOC_PR_TEST"; }
test_8403() { run_node_tests TEST-8403 "$DOC_PR_TEST"; }
test_8404() { run_node_tests TEST-8404 "$DOC_PR_TEST"; }
test_8405() { run_node_tests TEST-8405 "$DOC_PR_TEST"; }
test_8406() { run_node_tests TEST-8406 "$DOC_PR_TEST"; }

main() {
  test_7330; test_7331; test_7332; test_7333; test_7334; test_7335
  test_7336; test_7338; test_7339; test_7340; test_7341
  test_7360; test_7361; test_7362; test_7363; test_7364
  test_7365; test_7366; test_7367; test_7368; test_7369
  test_7740; test_7741; test_7742
  test_7744; test_7745; test_7746; test_7805; test_9124
  test_8301; test_8302; test_8303; test_8304; test_8305
  test_8306; test_8307; test_8308; test_8309; test_8310
  test_8401; test_8402; test_8403; test_8404; test_8405; test_8406
  # Every other case of the SPEC-0344 file (the selectors above already ran the TEST-73xx and TEST-774x ones).
  env -u AAI_ROLE node --test --test-skip-pattern 'TEST-(7(3[0-9][0-9]|74[0-2]|805)|9124|83(0[1-9]|10)|840[1-6]) ' "$DOC_PR_TEST"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then "$1"; else main; fi
fi
