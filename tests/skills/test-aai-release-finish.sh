#!/usr/bin/env bash
#
# Test: aai-release-finish
# (docs/specs/SPEC-0342-spec-release-azure-remote-finish.md and
#  docs/specs/SPEC-0351-spec-azure-release-merge-subject.md, TEST-5401..5405 and TEST-5411..5417;
#  docs/specs/SPEC-0353-spec-release-promote-target.md and
#  docs/specs/SPEC-0355-spec-promo-target-side-pin.md, TEST-6457 and TEST-6459..6462;
#  docs/specs/SPEC-0359-spec-release-cut-suite-split.md, TEST-6482;
#  spec-release-promotion-followups, TEST-6560..6562 and TEST-6564;
#  spec-azure-pr-write-transport, TEST-6590..6593)
#
# The release-finish cases split out of tests/skills/test-aai-release-cut.sh so that each release
# dry-run reader stays under its per-reader bound. Moved cases keep their names, TEST ids and bodies.
# Each one runs the aai-release node:test cases named with its id in fresh mktemp fixtures; no case
# runs a real gh, pushes to a network remote, tags or publishes.
#
# bash 3.2 compatible (no ${var^^}, no declare -A).
#
# Usage:
#   bash tests/skills/test-aai-release-finish.sh                    # run all
#   bash tests/skills/test-aai-release-finish.sh test_5401_azure_dry_run
#
# Exit codes: 0 pass | 1 fail | 42 skipped (missing deps)

set -euo pipefail

TEST_NAME="aai-release-finish"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
AR_TEST="${RCUT_AR_TEST:-$PROJECT_ROOT/tests/skills/lib/aai-release.test.mjs}"

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then echo "INFO: keeping fixture at $TEST_DIR"; return 0; fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then rm -rf "$TEST_DIR"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  log_pass "Dependencies checked"
}

setup_fixture() {
  TEST_DIR="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/aai-release-finish-suite.XXXXXX")" && pwd -P)"
}

# run_ar_tests <TEST id>: the aai-release node:test cases named with the id must pass; zero passing tests is a failure.
run_ar_tests() {
  local id="$1" out rc=0
  [[ -f "$AR_TEST" ]] || log_fail "$id: tests/skills/lib/aai-release.test.mjs does not exist"
  out="$(env -u AAI_ROLE node --test --test-name-pattern "$id" "$AR_TEST" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test exited $rc"; }
  [[ "$out" =~ pass\ [1-9] ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test reported zero passing tests for the pattern"; }
}

test_5401_azure_dry_run() { run_ar_tests TEST-5401; log_pass "TEST-5401: the Azure plan describes publication and writes nothing"; }
test_5402_azure_exact_head() { run_ar_tests TEST-5402; log_pass "TEST-5402: the Azure PR is bound and squash completion respects branch policies"; }
test_5403_azure_relative_pin() { run_ar_tests TEST-5403; log_pass "TEST-5403: the Azure release checks relative submodule pins from the merge tree"; }
test_5404_azure_missing_pin() { run_ar_tests TEST-5404; log_pass "TEST-5404: unavailable nested and top-level pins leave the tag absent"; }
test_5405_azure_resume() { run_ar_tests TEST-5405; log_pass "TEST-5405: Azure resumes the bound PR and preserves conflicting tags"; }
test_5411_azure_merge_subject() { run_ar_tests TEST-5411; log_pass "TEST-5411: the Azure merge-commit subject names its PR in the plan"; }
test_5412_non_azure_merge_subject() { run_ar_tests TEST-5412; log_pass "TEST-5412: off Azure the hashless subject stays unnumbered and GitHub merges keep their PR"; }
test_5413_since_narrows() { run_ar_tests TEST-5413; log_pass "TEST-5413: --since narrows the audit and a newer tag still bounds it"; }
test_5414_since_refuses() { run_ar_tests TEST-5414; log_pass "TEST-5414: an unresolvable or unrelated --since refuses and creates no branch"; }
test_5415_since_journal_resume() { run_ar_tests TEST-5415; log_pass "TEST-5415: the Azure finish journals the baseline, resumes with it and refuses a different one"; }
test_5416_since_parse_forward() { run_ar_tests TEST-5416; log_pass "TEST-5416: --since parses in every launcher spelling and reaches plan, check and finish"; }
# TEST-5417 (spec-azure-release-merge-subject): the existing Azure Merged PR audit case must survive the change; reported under its own id.
test_5417_azure_regression() {
  local out
  out="$( (run_ar_tests TEST-5402) 2>&1 )" || { printf '%s\n' "$out" | sed 's/^FAIL: /  inner: /' >&2; log_fail "TEST-5417: the existing Azure Merged PR audit case (TEST-5402) regressed"; }
  log_pass "TEST-5417: the existing Azure Merged PR audit case still passes"
}

# TEST-6457 (spec-release-promote-target Spec-AC-08): the promotion setting is documented, classified and needs no launcher change.
test_6457_promotion_docs() {
  local g=/usr/bin/grep product="$PROJECT_ROOT/docs/product/release-command-finish.md" key cause
  [[ -x "$g" ]] || g=grep
  for key in 'promote:' 'promote_target:' 'promote_source:' 'promote_submodules:' 'docs/ai/release-config.yaml' 'nothing to promote'; do
    "$g" -qF -- "$key" "$product" || log_fail "TEST-6457: the product doc lacks $key"
  done
  for cause in promotion-config promotion-target-missing promotion-conflict promotion-pin-off-source promotion-pin-unreachable promotion-push; do
    "$g" -qF -- "$cause" "$product" || log_fail "TEST-6457: the product doc lacks the refusal $cause"
  done
  for key in 'docs/ai/release-config.yaml' 'promote:' 'promote_target' 'promote_source' 'promote_submodules' promotion-config promotion-target-missing promotion-conflict promotion-pin-off-source promotion-pin-unreachable promotion-push; do
    "$g" -qF -- "$key" "$PROJECT_ROOT/.aai/SKILL_RELEASE.prompt.md" || log_fail "TEST-6457: SKILL_RELEASE lacks $key"
  done
  "$g" -qxF -- '  - .aai/scripts/lib/release-promotion.mjs' "$PROJECT_ROOT/.aai/system/PROFILES.yaml" || log_fail "TEST-6457: PROFILES does not classify lib/release-promotion.mjs"
  ! "$g" -qi 'promot' "$PROJECT_ROOT/.aai/scripts/aai-release.sh" "$PROJECT_ROOT/.aai/scripts/aai-release.ps1" || log_fail "TEST-6457: a launcher grew a promotion flag (the setting is config-only)"
  log_pass "TEST-6457: promotion keys, refusals and pointers are documented; launchers unchanged"
}

# TEST-6459..6462 (spec-promo-target-side-pin): a submodule pin that only the target branch introduced is verified, not refused.
test_6459_target_side_pin() { run_ar_tests TEST-6459; log_pass "TEST-6459: a target-side submodule pin is verify-only (up-to-date, no submodule push), with promote_submodules on and off"; }
test_6460_off_both_refuses() { run_ar_tests TEST-6460; log_pass "TEST-6460: a pin on neither the submodule source nor its target still refuses promotion-pin-off-source before any push"; }
test_6461_promotion_regression() {
  local id out
  for id in TEST-6450 TEST-6451 TEST-6452 TEST-6453 TEST-6454 TEST-6455 TEST-6456 TEST-6458; do
    out="$( (run_ar_tests "$id") 2>&1 )" || { printf '%s\n' "$out" | sed 's/^FAIL: /  inner: /' >&2; log_fail "TEST-6461: the existing promotion case $id regressed"; }
  done
  log_pass "TEST-6461: the existing promotion cases TEST-6450..6456 and TEST-6458 still pass"
}
test_6462_off_source_doc() {
  local g=/usr/bin/grep
  [[ -x "$g" ]] || g=grep
  "$g" -qF -- "- \`promotion-pin-off-source\`: a pin is on neither its submodule's source nor its target branch" "$PROJECT_ROOT/docs/product/release-command-finish.md" || log_fail "TEST-6462: the product doc does not say promotion-pin-off-source means neither the source nor the target branch"
  log_pass "TEST-6462: the product doc names both branches for promotion-pin-off-source"
}

# TEST-6560..6565 (spec-release-promotion-followups): the preview says unknown when it cannot tell, three paths are pinned,
# and the docs and SPEC-0353 D7 match the code. TEST-6563 is a GitHub case in tests/skills/test-aai-release.sh; TEST-6565
# reads the release notes, so it lives in tests/skills/test-aai-release-cut.sh (this suite is no dry-run reader).
# One statement per line: the degenerate-pass ratchet (tests/skills/lib/degenerate-pass-ratchet.sh) reads a log_pass line
# that also holds this function's name as a pass message saying "skipped".
test_6560_preview_unknown_not_skipped() {
  run_ar_tests TEST-6560
  log_pass "TEST-6560: a submodule checkout without a local tracking ref reads unknown in the preview and --confirm decides"
}
test_6561_verify_only_without_objects() { run_ar_tests TEST-6561; log_pass "TEST-6561: a verify-only submodule without local objects reads unknown with the verify-only note"; }
test_6562_identity_refusal() { run_ar_tests TEST-6562; log_pass "TEST-6562: no configured identity refuses promotion-identity before any push; config or the committer pair succeed"; }
test_6564_promotion_docs_reconciled() {
  local g=/usr/bin/grep product="$PROJECT_ROOT/docs/product/release-command-finish.md" skill="$PROJECT_ROOT/.aai/SKILL_RELEASE.prompt.md" spec cause phrase
  [[ -x "$g" ]] || g=grep
  for cause in promotion-config promotion-target-missing promotion-conflict promotion-pin-off-source promotion-pin-unreachable promotion-push promotion-identity promotion-submodule-config promotion-git promotion-verify; do
    "$g" -qF -- "- \`$cause\`:" "$product" || log_fail "TEST-6564: the product doc has no refusal bullet for $cause"
    "$g" -qF -- "\`$cause\`" "$skill" || log_fail "TEST-6564: SKILL_RELEASE does not name $cause"
  done
  for phrase in 'git ls-remote' 'unknown until --confirm' 'auto-detected'; do
    "$g" -qF -- "$phrase" "$product" || log_fail "TEST-6564: the product doc lacks '$phrase'"
  done
  ! "$g" -qF -- 'It uses only local refs and objects.' "$product" || log_fail "TEST-6564: the product doc still says the dry-run uses only local refs and objects"
  spec="$(ls "$PROJECT_ROOT"/docs/specs/SPEC-0353-*.md)"
  "$g" -qF -- 'git ls-remote --heads origin refs/heads/<target>' "$spec" || log_fail "TEST-6564: SPEC-0353 D7 does not name the read-only target probe"
  log_pass "TEST-6564: the product doc and SKILL_RELEASE name all ten refusals; the dry-run's reads are documented in both the doc and SPEC-0353"
}

# TEST-6590..6594 (spec-azure-pr-write-transport): Azure PR writes go through az rest to the repository-scoped URL, because
# `az devops invoke --resource pullRequests` can land on the GET-only project-level location. TEST-6594 reads the
# release notes, so it lives in tests/skills/test-aai-release-cut.sh.
test_6590_adapter_write_contract() { run_ar_tests TEST-6590; log_pass "TEST-6590: the adapter's exact write argv reaches the repository-scoped URL through az rest on both launchers, head-bound"; }
test_6591_azure_release_rest_writes() { run_ar_tests TEST-6591; log_pass "TEST-6591: a confirmed Azure release creates and completes its PR through az rest, bound to the branch head"; }
test_6592_intake_doc_azure_rest() {
  local out rc=0
  out="$(env -u AAI_ROLE node --test --test-name-pattern TEST-6592 "$PROJECT_ROOT/tests/skills/lib/intake-doc-pr.test.mjs" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "TEST-6592: node --test exited $rc"; }
  [[ "$out" =~ pass\ [1-9] ]] || { printf '%s\n' "$out" >&2; log_fail "TEST-6592: node --test reported zero passing tests for the pattern"; }
  log_pass "TEST-6592: the intake documentation PR on Azure is created through az rest"
}
test_6593_azure_transport_doc() {
  local g=/usr/bin/grep product="$PROJECT_ROOT/docs/product/release-command-finish.md" key
  [[ -x "$g" ]] || g=grep
  for key in 'through `az rest`' '_apis/git/repositories/' '`az login`' '`az devops login`'; do
    "$g" -qF -- "$key" "$product" || log_fail "TEST-6593: the product doc's Azure section lacks $key"
  done
  log_pass "TEST-6593: the product doc names the az rest transport, the repository-scoped path and the az login need"
}

# TEST-6482 (spec-release-cut-suite-split Spec-AC-03): this suite is wired like the suite it split from.
test_6482_finish_wiring() {
  local f out n tsv="$PROJECT_ROOT/tests/skills/suite-weights.tsv" nsl="$PROJECT_ROOT/tests/skills/lib/nested-suite-lint.mjs" g=/usr/bin/grep
  [[ -x "$g" ]] || g=grep
  for f in .aai/scripts/aai-release.sh .aai/scripts/aai-release.ps1 .aai/system/PROFILES.yaml .aai/scripts/release-finish.mjs .aai/scripts/lib/release-promotion.mjs .aai/scripts/lib/release-submodule-pins.mjs tests/skills/lib/aai-release.test.mjs tests/skills/test-aai-release-finish.sh docs/product/release-command-finish.md; do
    out="$(printf '%s\n' "$f" | node "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" --files-from - --repo-root "$PROJECT_ROOT")"
    [[ "$out" == *'SELECTED aai-release-finish '* || "$out" == FULL_RUN* ]] || log_fail "TEST-6482: $f selects neither aai-release-finish nor the full run: $out"
  done
  out="$(printf '%s\n' tests/skills/test-aai-release-finish.sh | node "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" --files-from - --repo-root "$PROJECT_ROOT")"
  [[ "$out" == *'SELECTED aai-release-finish '* && "$out" == *'SELECTED aai-release-cut '* ]] || log_fail "TEST-6482: the suite file does not select both aai-release-finish and aai-release-cut: $out"
  n="$(awk -F'\t' '$1=="aai-release-finish" && $2 ~ /^[1-9][0-9]*$/{c++} END{print c+0}' "$tsv")"
  [[ "$n" == 1 ]] || log_fail "TEST-6482: suite-weights holds $n aai-release-finish positive-integer rows, expected 1"
  "$g" -qE '^# sample aai-release-finish (measured|fallback unsampled)' "$tsv" || log_fail "TEST-6482: suite-weights lacks the aai-release-finish sample line"
  out="$(node "$PROJECT_ROOT/.aai/scripts/release-dry-run.mjs" --list --root "$PROJECT_ROOT" 2>&1)" || log_fail "TEST-6482: release-dry-run.mjs --list failed: $out"
  # Captured variables and bash patterns, not a pipe into grep -q: an early-closing reader flips the status under pipefail.
  # This suite reads no release-notes file and its text never names one, so it is no dry-run reader; the node cases it runs are read through aai-release.test.mjs.
  for f in tests/skills/test-aai-release-cut.sh tests/skills/lib/aai-release.test.mjs; do
    [[ $'\n'"$out"$'\n' == *$'\n'"READER $f"$'\n'* ]] || log_fail "TEST-6482: release-dry-run.mjs --list does not name $f as a reader"
  done
  [[ $'\n'"$out"$'\n' != *$'\n'"READER tests/skills/test-aai-release-finish.sh"$'\n'* ]] || log_fail "TEST-6482: release-dry-run.mjs --list names test-aai-release-finish.sh as a reader although its text names no release-notes file"
  node "$nsl" --allowlist "$PROJECT_ROOT/tests/skills/lib/nested-suite-allowlist.tsv" "$PROJECT_ROOT/tests/skills" >/dev/null 2>&1 || log_fail "TEST-6482: nested-suite-lint failed"
  node "$PROJECT_ROOT/.aai/scripts/check-cd-subshell-leak.mjs" >/dev/null 2>&1 || log_fail "TEST-6482: check-cd-subshell-leak.mjs failed"
  node "$PROJECT_ROOT/.aai/scripts/check-test-registration.mjs" "$PROJECT_ROOT/tests/skills" >/dev/null 2>&1 || log_fail "TEST-6482: check-test-registration.mjs failed"
  log_pass "TEST-6482: select-suites and the weight row include aai-release-finish, the dry-run keeps its readers, and the lints pass"
}

main() {
  echo "Testing $TEST_NAME (release-finish cases split from aai-release-cut)"
  check_deps
  setup_fixture
  test_5401_azure_dry_run
  test_5402_azure_exact_head
  test_5403_azure_relative_pin
  test_5404_azure_missing_pin
  test_5405_azure_resume
  test_5411_azure_merge_subject
  test_5412_non_azure_merge_subject
  test_5413_since_narrows
  test_5414_since_refuses
  test_5415_since_journal_resume
  test_5416_since_parse_forward
  test_5417_azure_regression
  test_6457_promotion_docs
  test_6459_target_side_pin
  test_6460_off_both_refuses
  test_6461_promotion_regression
  test_6462_off_source_doc
  test_6560_preview_unknown_not_skipped
  test_6561_verify_only_without_objects
  test_6562_identity_refusal
  test_6564_promotion_docs_reconciled
  test_6590_adapter_write_contract
  test_6591_azure_release_rest_writes
  test_6592_intake_doc_azure_rest
  test_6593_azure_transport_doc
  test_6482_finish_wiring
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then check_deps; setup_fixture; "$1"; else main; fi
fi
