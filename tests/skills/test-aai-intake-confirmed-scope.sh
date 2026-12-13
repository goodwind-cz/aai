#!/usr/bin/env bash
#
# Test: every intake ends with a scope the user confirms, and delivery is held
# to it (CHANGE intake-confirmed-scope / spec-intake-confirmed-scope).
# TEST-7700..TEST-7709 pin the canon wording (shared block, router step, seven
# templates, ship defaults, planning carry, validation and review comparison,
# mid-ride parking, user docs, governance) and cross three real seams: the
# strict intake audit (7703), the unattended gate's HITL-1 class (7707) and the
# prompt-diet ledger (7709).
#
# Usage: test-aai-intake-confirmed-scope.sh [test_function]
# Exit codes: 0 pass, 1 fail, 42 skip.

set -uo pipefail

TEST_NAME="aai-intake-confirmed-scope"
TEST_DIR=""
# Resolve the checkout root without a cd inside a command substitution.
read -r PROJECT_ROOT < <(cd "${BASH_SOURCE[0]%/*}/../.." && pwd)
[[ -n "$PROJECT_ROOT" && "$PROJECT_ROOT" == /* ]] || { echo "FAIL: cannot resolve project root" >&2; exit 1; }
SCRIPT_DIR="$PROJECT_ROOT/tests/skills"
AAI="$PROJECT_ROOT/.aai"

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then echo "INFO: keeping fixture at $TEST_DIR"; return 0; fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then rm -rf "${TEST_DIR:?}"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

setup() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  if [[ -z "${TEST_DIR:-}" ]]; then
    TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-confirmed-scope.XXXXXX")"
  fi
}

# need <test-id> <file> <literal>... — each literal must appear on one line.
need() {
  local id="$1" f="$2" lit
  shift 2
  [[ -f "$f" ]] || log_fail "$id: missing file $f"
  for lit in "$@"; do
    grep -qF -- "$lit" "$f" || log_fail "$id: $f lacks: $lit"
  done
}

# lineno <file> <literal> — first line number holding the literal, 0 when absent.
lineno() {
  local n
  n="$(awk -v lit="$2" 'index($0, lit) {print NR; exit}' "$1")" || true
  echo "${n:-0}"
}

# ordered <test-id> <file> <literal>... — each literal present, line numbers strictly increasing.
ordered() {
  local id="$1" f="$2" lit prev=0 cur
  shift 2
  for lit in "$@"; do
    cur="$(lineno "$f" "$lit")"
    [[ "$cur" -gt 0 ]] || log_fail "$id: $f lacks: $lit"
    [[ "$cur" -gt "$prev" ]] || log_fail "$id: $f order broken at: $lit (line $cur after $prev)"
    prev="$cur"
  done
}

# TEST-7700 — the shared block in INTAKE_COMMON.
test_7700_common_block() {
  log_info "TEST-7700: INTAKE_COMMON carries the SCOPE CONFIRMATION block before METRICS..."
  local f="$AAI/INTAKE_COMMON.md" head='## SCOPE CONFIRMATION (end of every intake, every type)'
  need TEST-7700 "$f" "$head"
  local start; start="$(lineno "$f" "$head")"
  # The block runs from its heading to the next level-2 heading.
  local block="$TEST_DIR/t7700.block"
  awk -v s="$start" 'NR==s {print; next} NR>s && /^## / {exit} NR>s {print}' "$f" > "$block"
  need TEST-7700 "$block" '### Will do' "### Won't do" '### Behaviour changes' \
    'Confirmed by: pending' 'plain language' 'never auto-answer it' 'dispatch nothing' 'next:planning'
  ordered TEST-7700 "$f" "$head" '## METRICS (after saving the document)'
  log_pass "TEST-7700 shared block present, complete and ordered before METRICS"
}

# TEST-7701 — the router step.
test_7701_router_step() {
  log_info "TEST-7701: SKILL_INTAKE has STEP 2.55 between STEP 2.5 and STEP 2.65..."
  local f="$AAI/SKILL_INTAKE.prompt.md"
  need TEST-7701 "$f" 'STEP 2.55 — SCOPE CONFIRMATION' \
    'Do not run STEP 2.65 or STEP 3 until the user confirms the scope.'
  ordered TEST-7701 "$f" 'STEP 2.5 —' 'STEP 2.55 — SCOPE CONFIRMATION' 'STEP 2.65 —' 'STEP 3 —'
  log_pass "TEST-7701 STEP 2.55 present and ordered"
}

# TEST-7702 — the seven intake templates.
test_7702_intake_templates() {
  log_info "TEST-7702: seven intake templates carry the Confirmed Scope section in order..."
  local t f
  for t in CHANGE ISSUE REQUIREMENT RFC RESEARCH RELEASE TECHDEBT; do
    f="$AAI/templates/${t}_TEMPLATE.md"
    [[ -f "$f" ]] || log_fail "TEST-7702: missing $f"
    ordered TEST-7702 "$f" '## Confirmed Scope' 'Confirmed by: pending' '### Will do' "### Won't do" '### Behaviour changes'
  done
  log_pass "TEST-7702 all seven templates carry the section"
}

# TEST-7703 — the strict post-save audit accepts pending, confirmed and section-less intakes.
test_7703_strict_audit_seam() {
  log_info "TEST-7703: strict intake audit passes pending, confirmed and grandfathered docs..."
  local d="$TEST_DIR/t7703"
  [[ -n "$d" && "$d" == /* ]] || log_fail "TEST-7703: fixture path not absolute"
  rm -rf "${d:?}"
  mkdir -p "$d/.aai/scripts/lib" "$d/.aai/system" "$d/.aai/templates" "$d/docs/ai" "$d/docs/issues"
  cp "$AAI/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$AAI"/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  cp "$AAI/INTAKE_COMMON.md" "$d/.aai/INTAKE_COMMON.md"
  cp "$PROJECT_ROOT/docs/ai/docs-audit.yaml" "$d/docs/ai/docs-audit.yaml"
  cp "$AAI/system/DOCS_AI_CANON.list" "$d/.aai/system/DOCS_AI_CANON.list"
  cp "$AAI/templates/CHANGE_TEMPLATE.md" "$d/.aai/templates/CHANGE_TEMPLATE.md"
  (cd "$d" && git init -q -b main && git config user.email test@example.com && git config user.name "AAI Test") \
    || log_fail "TEST-7703: fixture git init failed"

  local tpl="$d/.aai/templates/CHANGE_TEMPLATE.md"
  grep -qxF '## Confirmed Scope' "$tpl" || log_fail "TEST-7703: the CHANGE template has no ## Confirmed Scope section to build the fixtures from"
  grep -qxF 'Confirmed by: pending' "$tpl" || log_fail "TEST-7703: the CHANGE template has no pending line"

  local pend="docs/issues/CHANGE-DRAFT-scope-pending.md" conf="docs/issues/CHANGE-DRAFT-scope-confirmed.md" none="docs/issues/CHANGE-DRAFT-scope-none.md"
  sed -e 's/^id: .*/id: scope-pending/' -e 's/^# .*/# Scope pending fixture/' "$tpl" > "$d/$pend"
  sed -e 's/^id: .*/id: scope-confirmed/' -e 's/^# .*/# Scope confirmed fixture/' \
      -e 's/^Confirmed by: pending$/Confirmed by: owner, 2026-12-13/' "$tpl" > "$d/$conf"
  # Grandfathered: the same template with the whole section removed (up to the next level-2 heading).
  awk '/^## Confirmed Scope$/ {skip=1; next} skip && /^## / {skip=0} !skip {print}' "$tpl" \
    | sed -e 's/^id: .*/id: scope-none/' -e 's/^# .*/# Scope none fixture/' > "$d/$none"
  grep -qxF 'Confirmed by: owner, 2026-12-13' "$d/$conf" || log_fail "TEST-7703: confirmed fixture not built"
  if grep -qF '## Confirmed Scope' "$d/$none"; then log_fail "TEST-7703: section-less fixture still has the section"; fi

  local rel rc
  for rel in "$pend" "$conf" "$none"; do
    rc=0
    (cd "$d" && env -u AAI_ROLE node .aai/scripts/docs-audit.mjs --check --strict --no-event --path "$rel" > "$TEST_DIR/t7703.strict.log" 2>&1) || rc=$?
    [[ "$rc" -eq 0 ]] || log_fail "TEST-7703: --check --strict must exit 0 for $rel (rc=$rc): $(head -c 600 "$TEST_DIR/t7703.strict.log")"
    rc=0
    (cd "$d" && env -u AAI_ROLE node .aai/scripts/docs-audit.mjs --intake-file "$rel" > "$TEST_DIR/t7703.intake.log" 2>&1) || rc=$?
    [[ "$rc" -eq 0 ]] || log_fail "TEST-7703: --intake-file must exit 0 for $rel (rc=$rc): $(head -c 600 "$TEST_DIR/t7703.intake.log")"
  done
  log_pass "TEST-7703 pending, confirmed and section-less docs all pass both audit commands"
}

# TEST-7704 — ship defaults.
test_7704_ship_defaults() {
  log_info "TEST-7704: SKILL_SHIP asks the scope question and keeps the default lines..."
  local f="$AAI/SKILL_SHIP.prompt.md"
  need TEST-7704 "$f" 'The scope confirmation of .aai/INTAKE_COMMON.md is still asked' \
    'unattended refuses it' 'A deliverable beyond the confirmed scope is not an amendment' \
    '1. Intake metrics question: do not ask; record human_time_minutes null.' \
    '5. Post-freeze spec amendment: '
  log_pass "TEST-7704 ship literals present, existing defaults intact"
}

# TEST-7705 — planning carries the scope into the spec.
test_7705_planning_carries_scope() {
  log_info "TEST-7705: PLANNING and SPEC_TEMPLATE carry the Confirmed Scope..."
  need TEST-7705 "$AAI/PLANNING.prompt.md" \
    'Copy the intake'"'"'s `## Confirmed Scope` into the spec verbatim' \
    'return BLOCKED with the question for the user' '(grandfathered)'
  need TEST-7705 "$AAI/templates/SPEC_TEMPLATE.md" '## Confirmed Scope' \
    'Omit this section when the intake has none (grandfathered).'
  log_pass "TEST-7705 planning and spec template wording present"
}

# TEST-7706 — validation and review compare the delivery to the scope.
test_7706_validation_review_compare() {
  log_info "TEST-7706: VALIDATION step 3b and the review ac_walk row..."
  local v="$AAI/VALIDATION.prompt.md" r="$AAI/SKILL_CODE_REVIEW.prompt.md"
  need TEST-7706 "$v" '3b) CONFIRMED SCOPE:' 'unannounced extra' 'backed-by: repro' 'grandfathered'
  need TEST-7706 "$r" 'ac_walk row' 'confirmed-scope' 'blocks the PR' 'grandfathered'
  # fu-review-scope-generated-paths: the review row carries step 3b's allowance in
  # the same words, so a test, evidence, ledger or generated file is no extra.
  local same='a test, evidence or generated file maps to'
  need TEST-7706 "$v" "$same"
  need TEST-7706 "$r" "$same"
  local n; n="$(wc -l < "$r" | tr -d ' ')"
  [[ "$n" -le 250 ]] || log_fail "TEST-7706: SKILL_CODE_REVIEW is $n lines, at most 250 allowed"
  log_pass "TEST-7706 step 3b and review row present, review prompt $n lines"
}

# TEST-7707 — a mid-ride extra parks on HITL-1, which the real gate classifies as scope.
test_7707_mid_ride_extra_parks() {
  log_info "TEST-7707: role wording parks on HITL-1 and the unattended gate parks it..."
  need TEST-7707 "$AAI/ROLE_COMMON.md" '[HITL-1] scope beyond the confirmed scope' 'never add it on your own'
  need TEST-7707 "$AAI/IMPLEMENTATION.prompt.md" "- Deliver only the spec's Confirmed Scope."
  need TEST-7707 "$AAI/REMEDIATION.prompt.md" "beyond the spec's Confirmed Scope"
  # PR #705 Codex P2: grandfathered specs (no Confirmed Scope section) are exempt in every role.
  need TEST-7707 "$AAI/ROLE_COMMON.md" 'A spec without that section is grandfathered'
  need TEST-7707 "$AAI/IMPLEMENTATION.prompt.md" 'A spec without that section is grandfathered'
  need TEST-7707 "$AAI/REMEDIATION.prompt.md" 'A spec without that section is grandfathered'
  need TEST-7707 "$AAI/system/AUTONOMOUS_LOOP.md" "never covers a deliverable beyond the intake's Confirmed Scope"

  local real="$PROJECT_ROOT/docs/ai/decisions.jsonl" snap="$TEST_DIR/t7707.decisions.before"
  local led="$TEST_DIR/t7707/decisions.jsonl" out rc=0 before_sum after_sum
  mkdir -p "$TEST_DIR/t7707"
  if [[ -f "$real" ]]; then cp "$real" "$snap"; else : > "$snap"; fi
  before_sum="$(cksum < "$snap")"
  out="$(env -u AAI_ROLE node "$AAI/scripts/unattended-gate.mjs" classify --trigger HITL-1 --ref t7707 --ledger "$led" 2>&1)" || rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "TEST-7707: gate classify HITL-1 must exit 3 (rc=$rc): $out"
  [[ "$out" == *'decision=park class=scope'* ]] || log_fail "TEST-7707: gate output lacks decision=park class=scope: $out"
  [[ -f "$led" && "$(wc -l < "$led" | tr -d ' ')" -eq 1 ]] || log_fail "TEST-7707: the temporary ledger must gain exactly one line"
  if [[ -f "$real" ]]; then after_sum="$(cksum < "$real")"; else after_sum="$(cksum < /dev/null)"; fi
  if [[ ! -f "$real" ]]; then before_sum="$(cksum < /dev/null)"; fi
  [[ "$before_sum" == "$after_sum" ]] || log_fail "TEST-7707: the real docs/ai/decisions.jsonl changed"
  log_pass "TEST-7707 role wording present; gate parks HITL-1 as scope, real ledger untouched"
}

# TEST-7708 — user docs and changelog.
test_7708_user_docs_changelog() {
  log_info "TEST-7708: USER_GUIDE, README and CHANGELOG describe the confirmed scope..."
  local ug="$PROJECT_ROOT/docs/USER_GUIDE.md" c n
  c="$(grep -cF 'confirm its scope' "$ug")" || true
  [[ "${c:-0}" -ge 2 ]] || log_fail "TEST-7708: USER_GUIDE needs 'confirm its scope' at least twice (found ${c:-0})"
  need TEST-7708 "$ug" 'unannounced'
  need TEST-7708 "$PROJECT_ROOT/README.md" 'confirm its scope'
  # Release-tolerant: a release roll turns '## [unreleased] — ' into '## [vYYYY.MM.DD] — ' (release dry-run rehearsal).
  n="$(grep -cxE '## \[(unreleased|v[0-9][^]]*)\] — feat: every intake ends with a scope you confirm, and delivery is held to it' "$PROJECT_ROOT/CHANGELOG.md")" || true
  [[ "${n:-0}" -eq 1 ]] || log_fail "TEST-7708: CHANGELOG heading count is ${n:-0}, want exactly 1"
  log_pass "TEST-7708 user docs and changelog heading present"
}

# TEST-7709 — governance: ledger entry, TEST-012 comment, suite-map row.
test_7709_governance() {
  log_info "TEST-7709: ledger entry, TEST-012 comment and suite-map row..."
  local lib="$PROJECT_ROOT/tests/skills/lib/prompt-diet-ledger.sh" ref=intake-confirmed-scope
  [[ -f "$lib" ]] || log_fail "TEST-7709: missing $lib"
  local cnt lead e
  # shellcheck disable=SC1090
  source "$lib"
  cnt=0; lead=""
  for e in "${JUSTIFIED_ADDITIONS[@]}"; do
    local rest="${e#* }"
    if [[ "${rest%% *}" == "$ref" ]]; then cnt=$((cnt + 1)); lead="${e%% *}"; fi
  done
  [[ "$cnt" -eq 1 ]] || log_fail "TEST-7709: want exactly one JUSTIFIED_ADDITIONS entry for $ref, found $cnt"
  [[ "$lead" =~ ^[0-9]+$ && "$lead" -ge 1 && "$lead" -le 4000 ]] || log_fail "TEST-7709: ledger lead '$lead' not within 1..4000"
  grep -qE '^[[:space:]]*# Then [0-9]+ -> [0-9]+: intake-confirmed-scope' "$PROJECT_ROOT/tests/skills/test-aai-prompt-diet.sh" \
    || log_fail "TEST-7709: TEST-012 comment line naming $ref is missing"
  grep -qxF '  aai-intake-confirmed-scope:' "$PROJECT_ROOT/tests/skills/suite-map.yaml" \
    || log_fail "TEST-7709: suite-map row '  aai-intake-confirmed-scope:' is missing"
  log_pass "TEST-7709 governance entries present (ledger +$lead B)"
}

main() {
  echo "Testing $TEST_NAME (confirmed scope at the end of every intake)"
  setup
  test_7700_common_block
  test_7701_router_step
  test_7702_intake_templates
  test_7703_strict_audit_seam
  test_7704_ship_defaults
  test_7705_planning_carries_scope
  test_7706_validation_review_compare
  test_7707_mid_ride_extra_parks
  test_7708_user_docs_changelog
  test_7709_governance
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

# Each function exits on its first failure, so a RED run of the whole suite is
# driven per function: the dispatch below runs one named function, or all.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -gt 0 ]]; then
    setup
    declare -F "$1" >/dev/null || log_fail "unknown test function: $1"
    "$1"
  else
    main
  fi
fi
