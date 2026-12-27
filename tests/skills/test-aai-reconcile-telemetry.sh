#!/usr/bin/env bash
#
# Test: worktree-stranded committed telemetry reconciliation
# (CHANGE-0039 / docs/specs/SPEC-0055-spec-worktree-telemetry-reconciliation.md,
# TEST-001..008).
#
# Covers .aai/scripts/reconcile-telemetry.mjs — the deterministic PR-time
# helper that carries a scope's uncommitted-added METRICS.jsonl/EVENTS.jsonl
# lines from a sibling (main) checkout onto the current scope tree (a linked
# git worktree), append-only union deduped, staged, then scrubs the exact
# carried lines from the source (carry-before-clean) — plus its wiring into
# .aai/SKILL_PR.prompt.md.
#
#   - TEST-001 (Spec-AC-01): two-checkout fixture; a stranded scope-ref METRICS
#     record uncommitted-added in main; reconcile from the linked worktree;
#     assert the record lands in the worktree's METRICS.jsonl (created fresh —
#     it did not exist there) AND is staged.
#   - TEST-002 (Spec-AC-02): same fixture; a stranded scope-ref EVENTS.jsonl
#     line in main; reconcile; assert carried (union) + staged in the worktree.
#   - TEST-003 (Spec-AC-03): single-checkout (no `git worktree add` at all)
#     fixture; reconcile; assert exit 0, zero writes, nothing staged, and a
#     "nothing to carry" report line.
#   - TEST-004 (Spec-AC-04): run reconcile twice; assert the 2nd run makes
#     zero writes (byte-identical destination, same staged set) and the
#     source no longer strands the carried lines after the 1st run.
#   - TEST-005 (Spec-AC-05): main strands lines for scopeA + scopeB + one
#     unparseable garbage line; `--ref scopeA` carries ONLY scopeA's lines;
#     scopeB + the garbage line are untouched in BOTH trees; the run stages
#     EXACTLY the files it modified (nothing else).
#   - TEST-006 (Spec-AC-06, SEAM-1): strand a scope-ref `ac_evidence` EVENTS
#     line in main; reconcile; run the REAL docs-audit.mjs on the worktree
#     scope tree and assert it parses the carried line with no new violation;
#     also assert default cleanup leaves main's `git diff` free of the
#     carried line, while `--no-source-cleanup` leaves it in place.
#   - TEST-007 (Spec-AC-04): the worktree destination already carries an
#     identical committed line; reconcile does not duplicate it (full-line
#     dedupe). Plus `--dry-run` writes nothing and prints the plan JSON.
#   - TEST-008 (Spec-AC-06, SEAM-2): grep-guard — SKILL_PR.prompt.md wires
#     reconcile-telemetry.mjs as a PR-ceremony step AND lists
#     METRICS.jsonl/EVENTS.jsonl as expected companions in the staged-vs-scope
#     audit.
#
#   - TEST-7951..7954, TEST-7959 (spec-large-ledger-loses-committed-lines):
#     ledgers over 1 MiB, unreadable against absent, the committed prefix proof,
#     a merge in progress, and the wiring.
#
# Bonus (not a Spec-AC-gating test; fixture-diversity "mid-operation failure"
# item): a destination path that cannot be written (a directory in place of
# the file) makes the write step fail closed — exit 1, source untouched.
#
# Fixture diversity checklist (SPEC-0013 H7), mapped:
#   - degenerate/empty            -> TEST-001: destination METRICS.jsonl absent
#                                      entirely before the carry (created fresh)
#   - zero-remainder                -> TEST-004: 2nd run, zero writes
#   - multi-source/multi-writer      -> TEST-005: two refs' lines stranded in the
#                                      SAME source file by two different writers
#   - mid-operation failure           -> bonus test: write-time failure fails
#                                      closed, source untouched
#   - negative control                 -> TEST-005: unparseable garbage line
#                                      never carried nor removed
#
# ALL fixtures are throwaway git repos (a "main" checkout + a REAL linked
# `git worktree add` scope tree) under a mktemp dir, cleaned on EXIT — the
# pattern proven in tests/skills/test-aai-worktree.sh. The real repo's
# docs/ai/METRICS.jsonl and docs/ai/EVENTS.jsonl are NEVER touched — the
# script under test always runs with cwd = a fixture tree.
#
# bash 3.2 compatible (no ${var^^}, no declare -A). Run via
# .aai/scripts/aai-run-tests.sh per the LEARNED wrapper rule.
#
# Usage:
#   bash tests/skills/test-aai-reconcile-telemetry.sh
#   bash tests/skills/test-aai-reconcile-telemetry.sh test_002_events_carry_union_staged
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

TEST_NAME="aai-reconcile-telemetry"
TEST_DIR=""
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_ROOT"

RECONCILE="$PROJECT_ROOT/.aai/scripts/reconcile-telemetry.mjs"
DOCS_AUDIT="$PROJECT_ROOT/.aai/scripts/docs-audit.mjs"
SKILL_PR="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixture at $TEST_DIR"
    return
  fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then
    for m in "$TEST_DIR"/*-main "$TEST_DIR"/*-main2; do
      [[ -d "$m/.git" ]] || continue
      git -C "$m" worktree list --porcelain 2>/dev/null | grep '^worktree ' | cut -d' ' -f2- | while read -r wt; do
        [[ "$wt" != "$m" ]] && git -C "$m" worktree remove --force "$wt" 2>/dev/null || true
      done
    done
    rm -rf "$TEST_DIR"
  fi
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
  [[ -f "$DOCS_AUDIT" ]] || log_fail "docs-audit.mjs not found: $DOCS_AUDIT"
  [[ -f "$SKILL_PR" ]] || log_fail "SKILL_PR.prompt.md not found: $SKILL_PR"
  # NOTE: RECONCILE is intentionally NOT required here — TEST-001..007 (and
  # the bonus test) RED naturally (node fails to load the absent module)
  # while the script does not yet exist, per the spec's RED-proof note.
  log_pass "Dependencies checked"
}

setup_fixture() {
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-reconcile-telemetry-test.XXXXXX")"
}

# --- fixture repo builders ---------------------------------------------------

metrics_header() {
  cat <<'EOF'
# AAI Metrics Ledger — append-only, one JSON object per line (JSONL format)
#
# Each line represents one completed work item flushed from STATE.yaml.
EOF
}

# new_main_repo <name> -> prints the fixture main checkout's absolute path.
new_main_repo() {
  local name="$1"
  local dir="$TEST_DIR/$name"
  mkdir -p "$dir/docs/ai"
  metrics_header > "$dir/docs/ai/METRICS.jsonl"
  : > "$dir/docs/ai/EVENTS.jsonl"
  git init -q "$dir"
  git -C "$dir" config user.email test@example.com
  git -C "$dir" config user.name test
  git -C "$dir" add -A
  git -C "$dir" commit -q -m init
  git -C "$dir" branch -M main
  echo "$dir"
}

# add_worktree <main_dir> <name> <branch> -> prints the linked worktree's path.
add_worktree() {
  local main_dir="$1" name="$2" branch="$3"
  local wt_dir="$TEST_DIR/$name"
  git -C "$main_dir" worktree add -q "$wt_dir" -b "$branch" main
  echo "$wt_dir"
}

# strand_line <dir> <relfile> <content> — append an UNCOMMITTED line to an
# already-tracked file (simulates flush/an agent writing in main and never
# committing it).
strand_line() {
  local dir="$1" relfile="$2" content="$3"
  printf '%s\n' "$content" >> "$dir/$relfile"
}

metrics_line() {
  local ref="$1" tag="${2:-x}"
  printf '{"date_utc":"2026-07-18","ref_id":"%s","title":"fixture %s","human_time_minutes":{"intake":null,"reviews":null},"agent_runs":[],"totals":{"human_time_minutes":0,"agent_duration_seconds":0,"total_cost_usd":null},"strategy":"tdd","reliability":{"validation_fails":0,"review_fails":0,"remediation_runs":0,"first_pass_clean":true},"verdict":"PASS"}' "$ref" "$tag"
}

events_line() {
  local ref="$1" event="${2:-ac_status}" tag="${3:-t}"
  printf '{"v":1,"ts":"2026-07-18T10:00:00.%s00Z","actor":"test","event":"%s","ref":"%s","payload":{"from":"implementing","to":"done"}}' "$tag" "$event" "$ref"
}

# --- invocation + assertion helpers ------------------------------------------

# run_reconcile <dir> <outfile> <errfile> <args...> — echoes the exit code.
run_reconcile() {
  local dir="$1" outfile="$2" errfile="$3"
  shift 3
  local code=0
  ( cd "$dir" && node "$RECONCILE" "$@" > "$outfile" 2> "$errfile" ) || code=$?
  echo "$code"
}

assert_exit() {
  local desc="$1" expected="$2" actual="$3"
  [[ "$actual" == "$expected" ]] \
    || log_fail "$desc: expected exit $expected, got $actual"
}

file_size() { wc -c < "$1" 2>/dev/null | tr -d ' '; }

staged_names() {
  git -C "$1" diff --cached --name-only
}

# --- TEST-001 -----------------------------------------------------------------

test_001_metrics_carry_created_fresh() {
  log_info "TEST-001: stranded METRICS record carried onto scope tree + staged (destination absent -> created fresh)"
  local main; main=$(new_main_repo t001-main)
  local wt; wt=$(add_worktree "$main" t001-wt scope-t001)

  # Destination starts with NO METRICS.jsonl at all (degenerate/empty case).
  git -C "$wt" rm -q docs/ai/METRICS.jsonl
  git -C "$wt" commit -q -m "remove metrics for fixture"
  [[ ! -f "$wt/docs/ai/METRICS.jsonl" ]] || log_fail "t001 setup: destination METRICS.jsonl should be absent"

  local line; line=$(metrics_line "scope-t001" "m1")
  strand_line "$main" docs/ai/METRICS.jsonl "$line"

  local out="$TEST_DIR/t001.out" err="$TEST_DIR/t001.err" code
  code=$(run_reconcile "$wt" "$out" "$err" --ref scope-t001)
  assert_exit "t001 reconcile" 0 "$code"

  [[ -f "$wt/docs/ai/METRICS.jsonl" ]] || log_fail "t001: destination METRICS.jsonl not created"
  grep -qF "$line" "$wt/docs/ai/METRICS.jsonl" \
    || log_fail "t001: carried record not present in destination METRICS.jsonl"
  staged_names "$wt" | qgrep -qF "docs/ai/METRICS.jsonl" \
    || log_fail "t001: docs/ai/METRICS.jsonl not staged"

  log_pass "Stranded METRICS record carried onto fresh destination + staged (TEST-001)"
}

# --- TEST-002 -----------------------------------------------------------------

test_002_events_carry_union_staged() {
  log_info "TEST-002: stranded scope-ref EVENTS line carried (union) + staged"
  local main; main=$(new_main_repo t002-main)
  local wt; wt=$(add_worktree "$main" t002-wt scope-t002)

  local eline; eline=$(events_line "scope-t002" "ac_status" "a")
  strand_line "$main" docs/ai/EVENTS.jsonl "$eline"

  local out="$TEST_DIR/t002.out" err="$TEST_DIR/t002.err" code
  code=$(run_reconcile "$wt" "$out" "$err" --ref scope-t002)
  assert_exit "t002 reconcile" 0 "$code"

  grep -qF "$eline" "$wt/docs/ai/EVENTS.jsonl" \
    || log_fail "t002: carried EVENTS line not present in destination"
  staged_names "$wt" | qgrep -qF "docs/ai/EVENTS.jsonl" \
    || log_fail "t002: docs/ai/EVENTS.jsonl not staged"

  log_pass "Stranded EVENTS line carried (union) + staged (TEST-002)"
}

# --- TEST-003 -----------------------------------------------------------------

test_003_inline_verified_noop() {
  log_info "TEST-003: single-checkout (no sibling worktree) -> verified no-op"
  local main; main=$(new_main_repo t003-main)

  local before before_e
  before=$(file_size "$main/docs/ai/METRICS.jsonl")
  before_e=$(file_size "$main/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t003.out" err="$TEST_DIR/t003.err" code
  code=$(run_reconcile "$main" "$out" "$err" --ref anything)
  assert_exit "t003 reconcile" 0 "$code"

  [[ "$(file_size "$main/docs/ai/METRICS.jsonl")" == "$before" ]] \
    || log_fail "t003: METRICS.jsonl changed on inline no-op"
  [[ "$(file_size "$main/docs/ai/EVENTS.jsonl")" == "$before_e" ]] \
    || log_fail "t003: EVENTS.jsonl changed on inline no-op"
  [[ -z "$(staged_names "$main")" ]] \
    || log_fail "t003: something got staged on inline no-op"
  grep -qi "nothing to carry" "$out" \
    || log_fail "t003: expected a 'nothing to carry' report line, got: $(cat "$out")"

  log_pass "Inline single-checkout scope is a verified no-op (TEST-003)"
}

# --- TEST-004 -----------------------------------------------------------------

test_004_idempotent_rerun() {
  log_info "TEST-004: re-running carries nothing new; byte-identical destination; source no longer strands"
  local main; main=$(new_main_repo t004-main)
  local wt; wt=$(add_worktree "$main" t004-wt scope-t004)

  local line eline
  line=$(metrics_line "scope-t004" "m1")
  strand_line "$main" docs/ai/METRICS.jsonl "$line"
  eline=$(events_line "scope-t004" "ac_status" "a")
  strand_line "$main" docs/ai/EVENTS.jsonl "$eline"

  local out1="$TEST_DIR/t004-1.out" err1="$TEST_DIR/t004-1.err" code1
  code1=$(run_reconcile "$wt" "$out1" "$err1" --ref scope-t004)
  assert_exit "t004 first run" 0 "$code1"

  local m_after1 e_after1 staged_before
  m_after1=$(cat "$wt/docs/ai/METRICS.jsonl")
  e_after1=$(cat "$wt/docs/ai/EVENTS.jsonl")
  staged_before=$(staged_names "$wt")

  # Source no longer strands the carried lines after the first (default) run.
  if git -C "$main" diff -- docs/ai/METRICS.jsonl | qgrep -qF "$line"; then
    log_fail "t004: source still strands the METRICS line after default cleanup"
  fi
  if git -C "$main" diff -- docs/ai/EVENTS.jsonl | qgrep -qF "$eline"; then
    log_fail "t004: source still strands the EVENTS line after default cleanup"
  fi

  local out2="$TEST_DIR/t004-2.out" err2="$TEST_DIR/t004-2.err" code2
  code2=$(run_reconcile "$wt" "$out2" "$err2" --ref scope-t004)
  assert_exit "t004 second run" 0 "$code2"

  [[ "$(cat "$wt/docs/ai/METRICS.jsonl")" == "$m_after1" ]] \
    || log_fail "t004: METRICS.jsonl not byte-identical after 2nd run"
  [[ "$(cat "$wt/docs/ai/EVENTS.jsonl")" == "$e_after1" ]] \
    || log_fail "t004: EVENTS.jsonl not byte-identical after 2nd run"
  [[ "$(staged_names "$wt")" == "$staged_before" ]] \
    || log_fail "t004: 2nd run changed the staged file set (should be zero writes)"
  grep -qi "nothing to carry" "$out2" \
    || log_fail "t004: 2nd run expected a 'nothing to carry' report line, got: $(cat "$out2")"

  log_pass "Idempotent re-run: zero writes, source stays clean (TEST-004)"
}

# --- TEST-005 -----------------------------------------------------------------

test_005_ref_isolation_and_garbage_skip() {
  log_info "TEST-005: --ref filters to scopeA only; scopeB + garbage line untouched; exact staged set"
  local main; main=$(new_main_repo t005-main)
  local wt; wt=$(add_worktree "$main" t005-wt scope-t005a)

  local lineA lineB elineA elineB
  lineA=$(metrics_line "scope-t005a" "a")
  lineB=$(metrics_line "scope-t005b" "b")
  strand_line "$main" docs/ai/METRICS.jsonl "$lineA"
  strand_line "$main" docs/ai/METRICS.jsonl "$lineB"
  strand_line "$main" docs/ai/METRICS.jsonl '{not valid json'
  elineA=$(events_line "scope-t005a" "ac_status" "a")
  elineB=$(events_line "scope-t005b" "ac_status" "b")
  strand_line "$main" docs/ai/EVENTS.jsonl "$elineA"
  strand_line "$main" docs/ai/EVENTS.jsonl "$elineB"

  local out="$TEST_DIR/t005.out" err="$TEST_DIR/t005.err" code
  code=$(run_reconcile "$wt" "$out" "$err" --ref scope-t005a)
  assert_exit "t005 reconcile" 0 "$code"

  grep -qF "$lineA" "$wt/docs/ai/METRICS.jsonl" || log_fail "t005: scopeA METRICS line not carried"
  if grep -qF "$lineB" "$wt/docs/ai/METRICS.jsonl"; then
    log_fail "t005: scopeB METRICS line WAS carried (ref isolation violated)"
  fi
  grep -qF "$elineA" "$wt/docs/ai/EVENTS.jsonl" || log_fail "t005: scopeA EVENTS line not carried"
  if grep -qF "$elineB" "$wt/docs/ai/EVENTS.jsonl"; then
    log_fail "t005: scopeB EVENTS line WAS carried (ref isolation violated)"
  fi

  # scopeB + garbage line are still present, untouched, in the source.
  grep -qF "$lineB" "$main/docs/ai/METRICS.jsonl" \
    || log_fail "t005: scopeB METRICS line removed from source (must stay untouched)"
  grep -qF '{not valid json' "$main/docs/ai/METRICS.jsonl" \
    || log_fail "t005: garbage line removed from source (must never be touched)"
  grep -qF "$elineB" "$main/docs/ai/EVENTS.jsonl" \
    || log_fail "t005: scopeB EVENTS line removed from source (must stay untouched)"

  # scopeA lines are gone from source (default cleanup).
  if git -C "$main" diff -- docs/ai/METRICS.jsonl | qgrep -qF "$lineA"; then
    log_fail "t005: scopeA METRICS line still stranded in source after cleanup"
  fi

  # Exactly the touched files are staged — nothing else.
  local staged expected
  staged=$(staged_names "$wt" | sort)
  expected=$(printf 'docs/ai/EVENTS.jsonl\ndocs/ai/METRICS.jsonl')
  [[ "$staged" == "$expected" ]] \
    || log_fail "t005: staged set mismatch — expected exactly METRICS.jsonl+EVENTS.jsonl, got: $staged"

  log_pass "Ref isolation + garbage-line skip + exact staged set (TEST-005)"
}

# --- TEST-006 -----------------------------------------------------------------

test_006_seam1_real_audit_and_cleanup_toggle() {
  log_info "TEST-006: SEAM-1 real docs-audit on carried EVENTS line; cleanup on/off"
  local main; main=$(new_main_repo t006-main)
  local wt; wt=$(add_worktree "$main" t006-wt scope-t006)

  local eline; eline=$(events_line "scope-t006" "ac_evidence" "a")
  strand_line "$main" docs/ai/EVENTS.jsonl "$eline"

  local out="$TEST_DIR/t006.out" err="$TEST_DIR/t006.err" code
  code=$(run_reconcile "$wt" "$out" "$err" --ref scope-t006)
  assert_exit "t006 reconcile" 0 "$code"
  grep -qF "$eline" "$wt/docs/ai/EVENTS.jsonl" || log_fail "t006: carried ac_evidence line missing from destination"

  # Default cleanup: source no longer strands it.
  if git -C "$main" diff -- docs/ai/EVENTS.jsonl | qgrep -qF "$eline"; then
    log_fail "t006: source still strands the carried line after default cleanup"
  fi

  # SEAM-1: the REAL docs-audit.mjs runs on the scope tree and parses/attributes
  # the carried line with no new finding (no crash, clean exit).
  local aout="$TEST_DIR/t006-audit.out" aerr="$TEST_DIR/t006-audit.err" acode=0
  ( cd "$wt" && node "$DOCS_AUDIT" --check --no-event > "$aout" 2> "$aerr" ) || acode=$?
  [[ "$acode" == "0" ]] || log_fail "t006: real docs-audit.mjs did not exit 0 on the carried line: $(cat "$aerr")"
  if grep -qi "schema violation" "$aout"; then
    log_fail "t006: docs-audit reported a schema violation for the carried line"
  fi

  # --no-source-cleanup leaves the source edit in place.
  local main2; main2=$(new_main_repo t006b-main)
  local wt2; wt2=$(add_worktree "$main2" t006b-wt scope-t006b)
  local eline2; eline2=$(events_line "scope-t006b" "ac_evidence" "b")
  strand_line "$main2" docs/ai/EVENTS.jsonl "$eline2"
  local out2="$TEST_DIR/t006b.out" err2="$TEST_DIR/t006b.err" code2
  code2=$(run_reconcile "$wt2" "$out2" "$err2" --ref scope-t006b --no-source-cleanup)
  assert_exit "t006b reconcile --no-source-cleanup" 0 "$code2"
  grep -qF "$eline2" "$wt2/docs/ai/EVENTS.jsonl" || log_fail "t006b: line not carried with --no-source-cleanup"
  git -C "$main2" diff -- docs/ai/EVENTS.jsonl | qgrep -qF "$eline2" \
    || log_fail "t006b: --no-source-cleanup should leave the source edit in place"

  log_pass "SEAM-1 real docs-audit clean + carry-before-clean toggle verified (TEST-006)"
}

# --- TEST-007 -----------------------------------------------------------------

test_007_dedupe_and_dry_run() {
  log_info "TEST-007: destination already has an identical line -> no duplicate; --dry-run writes nothing"
  local main; main=$(new_main_repo t007-main)
  local wt; wt=$(add_worktree "$main" t007-wt scope-t007)

  local line; line=$(metrics_line "scope-t007" "m1")
  # Pre-seed the destination with the identical line, committed.
  strand_line "$wt" docs/ai/METRICS.jsonl "$line"
  git -C "$wt" add docs/ai/METRICS.jsonl
  git -C "$wt" commit -q -m "pre-existing identical metrics line"

  strand_line "$main" docs/ai/METRICS.jsonl "$line"

  local out="$TEST_DIR/t007.out" err="$TEST_DIR/t007.err" code
  code=$(run_reconcile "$wt" "$out" "$err" --ref scope-t007)
  assert_exit "t007 reconcile" 0 "$code"

  local count
  count=$(grep -cF "$line" "$wt/docs/ai/METRICS.jsonl")
  [[ "$count" == "1" ]] || log_fail "t007: expected exactly 1 occurrence of the line (dedup), got $count"

  # --dry-run on a fresh pair: writes nothing, prints plan JSON.
  local main2; main2=$(new_main_repo t007b-main)
  local wt2; wt2=$(add_worktree "$main2" t007b-wt scope-t007b)
  local line2; line2=$(metrics_line "scope-t007b" "m2")
  strand_line "$main2" docs/ai/METRICS.jsonl "$line2"
  local before; before=$(cat "$wt2/docs/ai/METRICS.jsonl")

  local out2="$TEST_DIR/t007b.out" err2="$TEST_DIR/t007b.err" code2
  code2=$(run_reconcile "$wt2" "$out2" "$err2" --ref scope-t007b --dry-run)
  assert_exit "t007b dry-run" 0 "$code2"
  [[ "$(cat "$wt2/docs/ai/METRICS.jsonl")" == "$before" ]] \
    || log_fail "t007b: --dry-run wrote to the destination"
  [[ -z "$(staged_names "$wt2")" ]] \
    || log_fail "t007b: --dry-run staged something"
  node -e "JSON.parse(require('fs').readFileSync(process.argv[1],'utf8'))" "$out2" \
    || log_fail "t007b: --dry-run stdout is not valid JSON"
  grep -qF "scope-t007b" "$out2" || log_fail "t007b: dry-run plan JSON does not mention the ref"

  log_pass "Full-line dedupe + --dry-run writes nothing (TEST-007)"
}

# --- TEST-008 -----------------------------------------------------------------

test_008_skill_pr_grep_guard() {
  log_info "TEST-008: SKILL_PR.prompt.md wires the reconcile step + lists METRICS/EVENTS as expected companions"
  grep -q "reconcile-telemetry.mjs" "$SKILL_PR" \
    || log_fail "t008: SKILL_PR.prompt.md does not mention reconcile-telemetry.mjs"
  grep -qi "RECONCILE" "$SKILL_PR" \
    || log_fail "t008: SKILL_PR.prompt.md has no RECONCILE-named step"
  grep -q "docs/ai/METRICS.jsonl" "$SKILL_PR" \
    || log_fail "t008: SKILL_PR.prompt.md does not list docs/ai/METRICS.jsonl as an expected companion"
  grep -q "docs/ai/EVENTS.jsonl" "$SKILL_PR" \
    || log_fail "t008: SKILL_PR.prompt.md does not list docs/ai/EVENTS.jsonl as an expected companion"
  log_pass "SKILL_PR.prompt.md reconcile wiring + expected-companions grep-guard (TEST-008)"
}

# --- BONUS ---------------------------------------------------------------------

test_009_bonus_write_failure_fails_closed() {
  log_info "BONUS: destination write failure (mid-operation) fails closed, source untouched"
  local main; main=$(new_main_repo t009-main)
  local wt; wt=$(add_worktree "$main" t009-wt scope-t009)

  local line; line=$(metrics_line "scope-t009" "m1")
  strand_line "$main" docs/ai/METRICS.jsonl "$line"

  # Rig the destination: replace the tracked file with a directory so the
  # write step fails (EISDIR) instead of succeeding.
  rm -f "$wt/docs/ai/METRICS.jsonl"
  mkdir -p "$wt/docs/ai/METRICS.jsonl"

  local out="$TEST_DIR/t009.out" err="$TEST_DIR/t009.err" code
  code=$(run_reconcile "$wt" "$out" "$err" --ref scope-t009)
  assert_exit "t009 write failure fails closed" 1 "$code"
  # Must be OUR diagnosed failure (the script ran, attempted the write, and
  # reported cleanly) — not a Node module-resolution crash, which would also
  # exit 1 but prove nothing about fail-closed behavior.
  grep -q "reconcile-telemetry:" "$err" \
    || log_fail "t009: expected a reconcile-telemetry diagnostic on stderr, got: $(cat "$err")"
  if grep -qi "Cannot find module\|MODULE_NOT_FOUND" "$err"; then
    log_fail "t009: failure is a module-resolution crash, not a diagnosed write failure: $(cat "$err")"
  fi

  git -C "$main" diff -- docs/ai/METRICS.jsonl | qgrep -qF "$line" \
    || log_fail "t009: source line was removed despite the destination write failure (must fail closed)"

  log_pass "Mid-operation write failure fails closed; source untouched (BONUS)"
}

# --- spec-large-ledger-loses-committed-lines: TEST-7951..7954, TEST-7959 ----------

# grow_ledger <file> <ref>: append committed-style lines past 1 MiB. One line of
# <ref> sits early in the block, one line ends in CRLF.
grow_ledger() {
  node -e '
    const fs = require("fs");
    const [file, ref] = process.argv.slice(1);
    const pad = "x".repeat(220);
    let out = "";
    for (let i = 0; i < 5000; i += 1) {
      const r = i === 7 ? ref : "filler-" + i;
      out += JSON.stringify({ v: 1, ref: r, ref_id: r, event: "ac_status", n: i, pad }) + (i === 9 ? "\r\n" : "\n");
    }
    fs.appendFileSync(file, out);
    if (fs.statSync(file).size <= 1024 * 1024) process.exit(1);
  ' "$1" "$2"
}

# new_large_repo <name> <ref>: a main checkout whose two committed ledgers are over 1 MiB.
new_large_repo() {
  local dir; dir=$(new_main_repo "$1")
  grow_ledger "$dir/docs/ai/EVENTS.jsonl" "$2" || log_fail "$1 setup: EVENTS.jsonl is not over 1 MiB"
  grow_ledger "$dir/docs/ai/METRICS.jsonl" "$2" || log_fail "$1 setup: METRICS.jsonl is not over 1 MiB"
  git -C "$dir" config core.autocrlf false
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "large ledgers"
  echo "$dir"
}

# blob_is <repo> <rev:path> <file>: the file holds exactly the committed bytes.
blob_is() { git -C "$1" cat-file blob "$2" | cmp -s - "$3"; }

# drop_object <repo> <spec>: remove one loose object from the shared store.
drop_object() {
  local oid store
  oid=$(git -C "$1" rev-parse "$2")
  store=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)
  rm -f "$store/objects/${oid:0:2}/${oid:2}"
  if git -C "$1" cat-file -e "$oid" 2>/dev/null; then log_fail "fixture: object $oid is still readable"; fi
}

test_7951_large_ledger_moves_only_uncommitted() {
  log_info "TEST-7951: ledgers over 1 MiB -> only uncommitted lines of the ride move"
  local main; main=$(new_large_repo t7951-main ride-x)
  local wt; wt=$(add_worktree "$main" t7951-wt ride-x)
  local other; other=$(add_worktree "$main" t7951-other other)
  local bare; bare=$(add_worktree "$main" t7951-noeol noeol)
  local f line foreign last
  foreign=$(events_line "someone-else" "ac_status" "f")
  for f in EVENTS METRICS; do
    line="{\"v\":1,\"ref\":\"ride-x\",\"ref_id\":\"ride-x\",\"stranded\":\"$f\"}"
    last="{\"v\":1,\"ref\":\"ride-x\",\"ref_id\":\"ride-x\",\"noeol\":\"$f\"}"
    printf '%s\n%s\n' "$foreign" "$line" >> "$main/docs/ai/$f.jsonl"
    printf '%s' "$last" >> "$bare/docs/ai/$f.jsonl"
  done

  local out="$TEST_DIR/t7951.out" err="$TEST_DIR/t7951.err" code
  code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x)
  assert_exit "TEST-7951 reconcile" 0 "$code"
  for f in EVENTS METRICS; do
    line="{\"v\":1,\"ref\":\"ride-x\",\"ref_id\":\"ride-x\",\"stranded\":\"$f\"}"
    last="{\"v\":1,\"ref\":\"ride-x\",\"ref_id\":\"ride-x\",\"noeol\":\"$f\"}"
    { git -C "$main" cat-file blob "HEAD:docs/ai/$f.jsonl"; printf '%s\n' "$foreign"; } | cmp -s - "$main/docs/ai/$f.jsonl" \
      || log_fail "TEST-7951: main $f.jsonl is not the committed bytes plus the foreign line"
    blob_is "$other" "HEAD:docs/ai/$f.jsonl" "$other/docs/ai/$f.jsonl" \
      || log_fail "TEST-7951: a sibling with nothing stranded had $f.jsonl changed"
    blob_is "$bare" "HEAD:docs/ai/$f.jsonl" "$bare/docs/ai/$f.jsonl" \
      || log_fail "TEST-7951: $f.jsonl of the sibling with an unterminated last line is not its committed bytes"
    { git -C "$wt" cat-file blob "HEAD:docs/ai/$f.jsonl"; printf '%s\n%s\n' "$line" "$last"; } | cmp -s - "$wt/docs/ai/$f.jsonl" \
      || log_fail "TEST-7951: the destination $f.jsonl is not its committed bytes plus the stranded lines"
  done
  grep -qF "carried metrics=2 events=2" "$out" || log_fail "TEST-7951: wrong carry counts: $(cat "$out")"

  # A second run finds nothing, and changes nothing.
  code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x)
  assert_exit "TEST-7951 second run" 0 "$code"
  grep -qF "nothing to carry" "$out" || log_fail "TEST-7951: the second run is not a no-op: $(cat "$out")"
  log_pass "Large ledgers: committed bytes stay everywhere, stranded lines move (TEST-7951)"
}

# refused_unchanged <id> <desc> <exit> <wt> <victim> [args...]: the run exits <exit>,
# names <victim> as REFUSED for EVENTS.jsonl and leaves its ledger byte for byte.
refused_unchanged() {
  local id="$1" desc="$2" want="$3" wt="$4" victim="$5"; shift 5
  local before="$TEST_DIR/refused.before" out="$TEST_DIR/refused.out" err="$TEST_DIR/refused.err" code
  cp "$victim/docs/ai/EVENTS.jsonl" "$before"
  code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x "$@")
  cmp -s "$before" "$victim/docs/ai/EVENTS.jsonl" || log_fail "$id: $desc: the ledger of $victim was changed"
  assert_exit "$id: $desc" "$want" "$code"
  grep "REFUSED" "$err" | qgrep -qF "$(node -p 'require("fs").realpathSync(process.argv[1])' "$victim"): docs/ai/EVENTS.jsonl" \
    || log_fail "$id: $desc: $victim is not named as REFUSED: $(cat "$err")"
}

test_7952_unreadable_is_not_absent() {
  log_info "TEST-7952: an unreadable ledger is refused by name, an absent one is not"
  local line='{"v":1,"ref":"ride-x","stranded":1}' main wt sick kind
  for kind in blob tree; do
    main=$(new_main_repo "t7952-$kind-main")
    wt=$(add_worktree "$main" "t7952-$kind-wt" ride-x)
    sick=$(add_worktree "$main" "t7952-$kind-sick" sick)
    # The sibling commits its own version, so only its objects go missing.
    strand_line "$sick" docs/ai/EVENTS.jsonl '{"v":1,"ref":"ride-x","committed":1}'
    git -C "$sick" commit -qam "sibling ledger"
    strand_line "$sick" docs/ai/EVENTS.jsonl "$line"
    strand_line "$main" docs/ai/EVENTS.jsonl '{"v":1,"ref":"ride-x","healthy":1}'
    if [[ "$kind" == blob ]]; then drop_object "$sick" HEAD:docs/ai/EVENTS.jsonl; else drop_object "$sick" HEAD:docs/ai; fi

    refused_unchanged TEST-7952 "missing $kind, dry run" 3 "$wt" "$sick" --dry-run
    node -e '
      const p = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
      if (p.refused.length !== 1 || p.carry.events.length !== 1) process.exit(1);
    ' "$TEST_DIR/refused.out" || log_fail "TEST-7952: the dry-run plan does not list the refusal: $(cat "$TEST_DIR/refused.out")"
    refused_unchanged TEST-7952 "missing $kind" 3 "$wt" "$sick"
    if grep -qF "$line" "$wt/docs/ai/EVENTS.jsonl"; then log_fail "TEST-7952: a line was carried from the refused sibling"; fi
    grep -qF '"healthy":1' "$wt/docs/ai/EVENTS.jsonl" || log_fail "TEST-7952: the healthy sibling was not processed"
    blob_is "$main" HEAD:docs/ai/EVENTS.jsonl "$main/docs/ai/EVENTS.jsonl" || log_fail "TEST-7952: the healthy sibling was not cleaned"
    refused_unchanged TEST-7952 "missing $kind, only the refusal left" 3 "$wt" "$sick" --no-source-cleanup
  done

  # Absent at a readable HEAD: every line is uncommitted and moves.
  main=$(new_main_repo t7952-absent-main)
  git -C "$main" rm -q docs/ai/EVENTS.jsonl
  git -C "$main" commit -q -m "no ledger"
  wt=$(add_worktree "$main" t7952-absent-wt ride-x)
  strand_line "$main" docs/ai/EVENTS.jsonl "$line"
  local out="$TEST_DIR/t7952.out" err="$TEST_DIR/t7952.err" code
  code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x)
  assert_exit "TEST-7952 absent at HEAD" 0 "$code"
  grep -qxF "$line" "$wt/docs/ai/EVENTS.jsonl" || log_fail "TEST-7952: the line of an uncommitted ledger was not carried"
  [[ ! -s "$main/docs/ai/EVENTS.jsonl" ]] || log_fail "TEST-7952: the line of an uncommitted ledger was not cleaned"

  # One destination cannot be read: the other ledger is neither written nor cleaned.
  main=$(new_main_repo t7952-dest-main)
  wt=$(add_worktree "$main" t7952-dest-wt ride-x)
  strand_line "$main" docs/ai/METRICS.jsonl '{"ref_id":"ride-x","stranded":1}'
  strand_line "$main" docs/ai/EVENTS.jsonl "$line"
  cp "$main/docs/ai/METRICS.jsonl" "$TEST_DIR/t7952.source"
  rm -f "$wt/docs/ai/EVENTS.jsonl"
  mkdir "$wt/docs/ai/EVENTS.jsonl"
  code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x)
  assert_exit "TEST-7952 one unreadable destination" 1 "$code"
  blob_is "$wt" HEAD:docs/ai/METRICS.jsonl "$wt/docs/ai/METRICS.jsonl" \
    || log_fail "TEST-7952: METRICS.jsonl was written although the EVENTS.jsonl destination cannot be read"
  cmp -s "$TEST_DIR/t7952.source" "$main/docs/ai/METRICS.jsonl" \
    || log_fail "TEST-7952: the METRICS.jsonl source was cleaned although the run stopped"

  # git cannot list the worktrees: not an inline scope.
  local shim="$TEST_DIR/t7952-shim" real; real=$(command -v git)
  mkdir -p "$shim"
  printf '#!/bin/sh\n[ "$1" = worktree ] && exit 128\nexec "%s" "$@"\n' "$real" > "$shim/git"
  chmod +x "$shim/git"
  code=0
  ( cd "$wt" && PATH="$shim:$PATH" node "$RECONCILE" --ref ride-x > "$out" 2> "$err" ) || code=$?
  assert_exit "TEST-7952 worktree list fails" 1 "$code"
  grep -qF "worktree" "$err" || log_fail "TEST-7952: the failed worktree list is not named: $(cat "$err")"

  # Files on disk without read permission (root reads them anyway).
  if [[ "$(id -u)" != 0 ]]; then
    main=$(new_main_repo t7952-mode-main)
    wt=$(add_worktree "$main" t7952-mode-wt ride-x)
    strand_line "$main" docs/ai/EVENTS.jsonl "$line"
    chmod 000 "$main/docs/ai/EVENTS.jsonl"
    code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x)
    chmod 644 "$main/docs/ai/EVENTS.jsonl"
    assert_exit "TEST-7952 unreadable source file" 3 "$code"
    grep -qF "REFUSED" "$err" || log_fail "TEST-7952: the unreadable source file is not named: $(cat "$err")"
    cp "$wt/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7952.dest"
    chmod 200 "$wt/docs/ai/EVENTS.jsonl"
    code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x)
    chmod 644 "$wt/docs/ai/EVENTS.jsonl"
    assert_exit "TEST-7952 unreadable destination" 1 "$code"
    cmp -s "$TEST_DIR/t7952.dest" "$wt/docs/ai/EVENTS.jsonl" || log_fail "TEST-7952: an unreadable destination was written"
    grep -qxF "$line" "$main/docs/ai/EVENTS.jsonl" || log_fail "TEST-7952: the source was cleaned although the destination was unreadable"
  fi
  log_pass "Unreadable ledgers are refused by name; an absent one is carried (TEST-7952)"
}

test_7953_prefix_proof_before_rewrite() {
  log_info "TEST-7953: a source whose committed bytes changed is refused"
  local line='{"v":1,"ref":"ride-x","stranded":1}' arm main wt ledger
  for arm in edited removed inserted glued; do
    main=$(new_main_repo "t7953-$arm-main")
    ledger="$main/docs/ai/EVENTS.jsonl"
    printf '{"ref":"a","n":1}\n{"ref":"ride-x","n":2}\n{"ref":"c","n":3}\n' > "$ledger"
    git -C "$main" commit -qam "three lines"
    wt=$(add_worktree "$main" "t7953-$arm-wt" ride-x)
    case "$arm" in
      edited)   printf '{"ref":"a","n":1}\n{"ref":"ride-x","n":99}\n{"ref":"c","n":3}\n%s\n' "$line" > "$ledger" ;;
      removed)  printf '{"ref":"ride-x","n":2}\n{"ref":"c","n":3}\n%s\n' "$line" > "$ledger" ;;
      inserted) printf '{"ref":"a","n":1}\n%s\n{"ref":"ride-x","n":2}\n{"ref":"c","n":3}\n' "$line" > "$ledger" ;;
      glued)
        printf '{"ref":"a","n":1}\n{"ref":"c","n":3}' > "$ledger"
        git -C "$main" commit -qam "no final newline"
        printf ' \n%s\n' "$line" >> "$ledger" ;;
    esac
    refused_unchanged TEST-7953 "$arm" 3 "$wt" "$main"
    [[ -z "$(git -C "$wt" status --porcelain)" ]] || log_fail "TEST-7953: $arm: the destination changed"
  done

  # Nearest valid case: the committed last line has no newline and is intact.
  main=$(new_main_repo t7953-ok-main)
  printf '{"ref":"ride-x","n":1}' > "$main/docs/ai/EVENTS.jsonl"
  git -C "$main" commit -qam "no final newline"
  wt=$(add_worktree "$main" t7953-ok-wt ride-x)
  printf '\n%s\n' "$line" >> "$main/docs/ai/EVENTS.jsonl"
  local code; code=$(run_reconcile "$wt" "$TEST_DIR/t7953.out" "$TEST_DIR/t7953.err" --ref ride-x)
  assert_exit "TEST-7953 intact unterminated line" 0 "$code"
  [[ "$(cat "$main/docs/ai/EVENTS.jsonl")" == '{"ref":"ride-x","n":1}' ]] || log_fail "TEST-7953: the intact committed line was not kept"
  [[ "$(cat "$wt/docs/ai/EVENTS.jsonl")" == '{"ref":"ride-x","n":1}'$'\n'"$line" ]] \
    || log_fail "TEST-7953: the destination is not its committed line plus the carried one: $(cat "$wt/docs/ai/EVENTS.jsonl")"
  log_pass "Changed committed bytes are refused before any rewrite (TEST-7953)"
}

test_7954_merge_in_progress_is_refused() {
  log_info "TEST-7954: a sibling in the middle of a merge keeps the lines the merge brings"
  local main; main=$(new_main_repo t7954-main)
  local wt; wt=$(add_worktree "$main" t7954-wt ride-x)
  local sib; sib=$(add_worktree "$main" t7954-sib sib)
  strand_line "$main" docs/ai/EVENTS.jsonl '{"v":1,"ref":"ride-x","committed_on_main":1}'
  git -C "$main" commit -qam "ride line on main"
  echo x > "$sib/own.txt"
  git -C "$sib" add own.txt
  git -C "$sib" commit -q -m "own work"
  git -C "$sib" merge -q --no-commit main > /dev/null 2>&1 || log_fail "TEST-7954 setup: the merge failed"
  grep -qF committed_on_main "$sib/docs/ai/EVENTS.jsonl" || log_fail "TEST-7954 setup: the merge brought no line"
  refused_unchanged TEST-7954 "merge in progress" 3 "$wt" "$sib"
  git -C "$sib" commit -q --no-edit
  blob_is "$main" main:docs/ai/EVENTS.jsonl "$sib/docs/ai/EVENTS.jsonl" || log_fail "TEST-7954: the finished merge lost a line"
  log_pass "A merge in progress is left alone (TEST-7954)"
}

test_7959_wiring() {
  log_info "TEST-7959: the new module and exit 3 are wired"
  local map="$PROJECT_ROOT/tests/skills/suite-map.yaml" suite block
  grep -qxF '  - .aai/scripts/lib/git-blob.mjs' "$PROJECT_ROOT/.aai/system/PROFILES.yaml" \
    || log_fail "TEST-7959: PROFILES.yaml does not list lib/git-blob.mjs"
  for suite in aai-reconcile-telemetry aai-metrics aai-ride-status aai-recheck aai-intake-doc-pr; do
    block=$(awk -v s="  $suite:" '$0 == s { on = 1; next } on && /^  [a-z]/ { exit } on' "$map")
    [[ "$block" == *'- .aai/scripts/lib/git-blob.mjs'* ]] || log_fail "TEST-7959: suite-map row $suite does not list lib/git-blob.mjs"
  done
  block=$(awk '/^2b\. /{ on = 1 } /^3\. AUDIT/{ exit } on' "$SKILL_PR")
  [[ "$block" == *'Exit 3'*'REFUSED'* ]] || log_fail "TEST-7959: SKILL_PR step 2b does not explain exit 3"
  log_pass "Profile, suite map and SKILL_PR exit 3 (TEST-7959)"
}

# --- spec-state-commands-silent-harm: TEST-001 -------------------------------------

# committed_plus <dir> <file> <line>...: the ledger is its committed bytes plus the lines.
committed_plus() {
  local dir="$1" file="$2"; shift 2
  { git -C "$dir" cat-file blob "HEAD:$file"; [[ $# -eq 0 ]] || printf '%s\n' "$@"; } | cmp -s - "$dir/$file"
}

test_7961_ledger_named_another_way() {
  log_info "TEST-001: a ledger named another way than it is committed keeps its committed lines"
  local main wt f out="$TEST_DIR/t7961.out" err="$TEST_DIR/t7961.err" code kind e m kinds="link"
  local done_line='{"v":1,"ref":"ride-x","ref_id":"ride-x","committed":1}' new_line='{"v":1,"ref":"ride-x","ref_id":"ride-x","stranded":1}'
  : > "$TEST_DIR/Case-Probe"
  if [[ -e "$TEST_DIR/case-probe" ]]; then kinds="name folder link"; else log_info "TEST-001: letter case matters here; the letter-case spellings are tested as separate files"; fi

  # pair <kind>: committed lines of the ride in both ledgers, one stranded line each.
  pair() {
    main=$(new_main_repo "t7961-$1-main")
    for f in EVENTS METRICS; do printf '%s\n' "$done_line" >> "$main/docs/ai/$f.jsonl"; done
    git -C "$main" commit -qam "ledgers with committed lines"
    wt=$(add_worktree "$main" "t7961-$1-wt" "ride-$1")
    for f in EVENTS METRICS; do strand_line "$main" "docs/ai/$f.jsonl" "$new_line"; done
  }
  for kind in $kinds; do
    pair "$kind"
    case "$kind" in
      link) e=events-link; m=metrics-link
        for f in "$main" "$wt"; do ln -s docs/ai/EVENTS.jsonl "$f/$e"; ln -s docs/ai/METRICS.jsonl "$f/$m"; done ;;
      name) e=docs/ai/events.jsonl; m=docs/ai/Metrics.jsonl ;;
      folder) e=docs/AI/EVENTS.jsonl; m=Docs/ai/METRICS.jsonl ;;
    esac
    code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x --events "$e" --metrics "$m")
    assert_exit "TEST-001: $kind: $(cat "$err")" 0 "$code"
    for f in EVENTS METRICS; do
      committed_plus "$main" "docs/ai/$f.jsonl" || log_fail "TEST-001: $kind: the source $f.jsonl is not its committed bytes: $(cat "$main/docs/ai/$f.jsonl")"
      committed_plus "$wt" "docs/ai/$f.jsonl" "$new_line" || log_fail "TEST-001: $kind: the destination $f.jsonl is not its committed bytes plus the stranded line"
    done
    [[ "$(staged_names "$wt")" == $'docs/ai/EVENTS.jsonl\ndocs/ai/METRICS.jsonl' ]] || log_fail "TEST-001: $kind: the committed paths must be staged, got: $(staged_names "$wt")"
  done

  # A staged change under the committed name refuses the ledger under the other name too.
  pair staged
  for f in "$main" "$wt"; do ln -s docs/ai/EVENTS.jsonl "$f/events-link"; done
  git -C "$main" add docs/ai/EVENTS.jsonl
  strand_line "$main" docs/ai/EVENTS.jsonl '{"v":1,"ref":"ride-x","stranded":2}'
  cp "$main/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7961.before"
  code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x --events events-link --metrics none.jsonl)
  assert_exit "TEST-001: staged change" 3 "$code"
  cmp -s "$TEST_DIR/t7961.before" "$main/docs/ai/EVENTS.jsonl" || log_fail "TEST-001: a refused ledger was changed"

  # A ledger Git does not track is uncommitted as a whole and moves whole.
  pair untracked
  printf '%s\n%s\n' "$done_line" "$new_line" > "$main/docs/ai/own.jsonl"
  code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x --events docs/ai/own.jsonl --metrics none.jsonl)
  assert_exit "TEST-001: untracked" 0 "$code"
  [[ "$(cat "$wt/docs/ai/own.jsonl")" == "$done_line"$'\n'"$new_line" && ! -s "$main/docs/ai/own.jsonl" ]] || log_fail "TEST-001: an untracked ledger must move whole"

  # Without file numbers nobody can tell whether Git tracks the file under another name: refused, nothing written.
  pair nonumber
  printf '%s\n' "$new_line" > "$main/docs/ai/own.jsonl"; cp "$main/docs/ai/own.jsonl" "$TEST_DIR/t7961.before"
  printf '%s\n' "import fs from 'node:fs'; const s = fs.statSync; fs.statSync = (...a) => { const r = s(...a); if (typeof r.ino === 'bigint') r.ino = 0n; return r; };" > "$TEST_DIR/t7961-nonumber.mjs"
  code=$(NODE_OPTIONS="--import file://$TEST_DIR/t7961-nonumber.mjs" run_reconcile "$wt" "$out" "$err" --ref ride-x --events docs/ai/own.jsonl --metrics none.jsonl)
  assert_exit "TEST-001: no file number" 3 "$code"
  grep -qF 'pass the name Git uses' "$err" || log_fail "TEST-001: no file number: the refusal must say what to do: $(cat "$err")"
  cmp -s "$TEST_DIR/t7961.before" "$main/docs/ai/own.jsonl" && [[ ! -e "$wt/docs/ai/own.jsonl" ]] || log_fail "TEST-001: no file number: a refused ledger was changed"
  code=$(NODE_OPTIONS="--import file://$TEST_DIR/t7961-nonumber.mjs" run_reconcile "$wt" "$out" "$err" --ref ride-x)
  assert_exit "TEST-001: no file number, the names Git uses: $(cat "$err")" 0 "$code"

  # Where letter case matters, a name in another case is another file.
  if [[ "$kinds" == link ]]; then
    pair cased
    printf '%s\n' "$new_line" > "$main/docs/ai/events.jsonl"
    cp "$main/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7961.before"
    code=$(run_reconcile "$wt" "$out" "$err" --ref ride-x --events docs/ai/events.jsonl --metrics none.jsonl)
    assert_exit "TEST-001: cased" 0 "$code"
    [[ "$(cat "$wt/docs/ai/events.jsonl")" == "$new_line" && "$(staged_names "$wt")" == docs/ai/events.jsonl ]] || log_fail "TEST-001: the second file must move under its own name"
    cmp -s "$TEST_DIR/t7961.before" "$main/docs/ai/EVENTS.jsonl" || log_fail "TEST-001: the other file was touched"
  fi
  log_pass "committed lines stay whatever name the ledger is given by ($kinds) (TEST-001)"
}

main() {
  echo "=== $TEST_NAME ==="
  check_deps
  setup_fixture

  if [[ $# -gt 0 ]]; then
    "$1"
    echo "=== $TEST_NAME: SELECTED TEST PASSED ($1) ==="
    return
  fi

  test_001_metrics_carry_created_fresh
  test_002_events_carry_union_staged
  test_003_inline_verified_noop
  test_004_idempotent_rerun
  test_005_ref_isolation_and_garbage_skip
  test_006_seam1_real_audit_and_cleanup_toggle
  test_007_dedupe_and_dry_run
  test_008_skill_pr_grep_guard
  test_009_bonus_write_failure_fails_closed
  test_7951_large_ledger_moves_only_uncommitted
  test_7952_unreadable_is_not_absent
  test_7953_prefix_proof_before_rewrite
  test_7954_merge_in_progress_is_refused
  test_7959_wiring
  test_7961_ledger_named_another_way

  echo "=== $TEST_NAME: ALL TESTS PASSED ==="
}

main "$@"
