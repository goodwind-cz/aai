#!/usr/bin/env bash
#
# Test: deterministic PR fast-lane gate (CHANGE lightweight-e2e-lane /
# SPEC spec-lightweight-e2e-lane, TEST-001..016).
#
# Verifies .aai/scripts/lane-gate.mjs — the deterministic, zero-dep,
# always-exit-0 gate that decides whether a ride takes the PR FAST LANE
# (narrowed CI + on-demand sweep) or the unchanged HEAVY lane. The gate is a
# conjunction of FOUR machine-read predicates:
#   1. ceremony_level in {0,1}          (frozen spec frontmatter)
#   2. strategy in {direct,untested,loop} (STATE implementation_strategy)
#   3. select-suites.mjs != FULL_RUN    (no protected-l3/shared-lib/unmapped)
#   4. changed-file count < N AND diff surface classes subset of
#      {docs, prose, <=1 test, <=1 script}
# ANY predicate false, unknown, or degenerate -> HEAVY (fail-closed,
# anti-gaming: a mis-declaration can only ever ADD ceremony).
#
# All fixtures use scratch temp-dir trees carrying their OWN tiny spec,
# STATE, suite-map.yaml and docs-audit.yaml — the real repo is never touched.
# The script under test is overridable via LANE_GATE_SCRIPT.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-lightweight-lane"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"

# assert_payload_line_not_matches <payload> <ere> [message] — the NEGATIVE
# twin assert_payload_line_matches has no ready-made counterpart for (Spec-
# AC-11's "seven negated control-flow sites are restructured, not
# substituted"): fails if ANY line matches <ere>, per-line so `^`/`$` and `.`
# behave exactly as grep's own per-line anchors do (not the whole-string
# `[[ =~ ]]` trap the sibling helper's own header names).
assert_payload_line_not_matches() {
  local _apn_payload="$1" _apn_ere="$2" _apn_msg="${3:-}" _apn_line
  while IFS= read -r _apn_line; do
    if [[ "$_apn_line" =~ $_apn_ere ]]; then
      _assert_payload_report "${_apn_msg:-a line of the payload unexpectedly matches the pattern} (pattern: '$_apn_ere'), got: $(payload_preview "$_apn_payload")"
      return 1
    fi
  done <<EOF
$_apn_payload
EOF
  return 0
}
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
GATE="${LANE_GATE_SCRIPT:-$PROJECT_ROOT/.aai/scripts/lane-gate.mjs}"

TEST_DIR=""
cleanup() {
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then
    rm -rf "$TEST_DIR"
  fi
}
. "$SCRIPT_DIR/lib/suite-tmp.sh"
trap 'cleanup || true; suite_tmp_remove' EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  [[ -f "$GATE" ]] || log_fail "Gate script not found: $GATE"
  log_pass "Dependencies checked"
}

# ---- fixture helpers -------------------------------------------------

# fixture <dir> <ceremony_level|-> <strategy|-> — builds a fixture repo-root
# with a suite-map, a docs-audit.yaml (protected_paths_l3), a spec (unless
# level is '-'), and a STATE (unless strategy is '-'). Classes exercised by
# the map: docs/** (docs), .aai/*.prompt.md (prose), tests/** (test),
# .aai/scripts/*.mjs (script), plus config/*.yml (a MAPPED but unclassified
# surface -> proves predicate 4 is stricter than predicate 3).
fixture() {
  local dir="$1" level="$2" strategy="$3"
  mkdir -p "$dir/tests/skills" "$dir/docs/specs" "$dir/docs/ai"
  cat > "$dir/tests/skills/suite-map.yaml" <<'YAML'
core:
  - aai-core-a

full_run_triggers:
  shared_lib_globs:
    - .aai/scripts/lib/**

suites:
  aai-core-a:
    globs:
      - docs/**
      - .aai/*.prompt.md
      - tests/**
      - .aai/scripts/*.mjs
      - config/*.yml
YAML
  cat > "$dir/docs/ai/docs-audit.yaml" <<'YAML'
protected_paths_l3:
  - .aai/scripts/state.mjs
  - docs/CONSTITUTION.md
YAML
  # minimal PROFILES: close-work-item is a CORE workflow engine (never fast);
  # any other .aai/scripts path is non-core -> script class fast-eligible.
  mkdir -p "$dir/.aai/system"
  cat > "$dir/.aai/system/PROFILES.yaml" <<'YAML'
core:
  - .aai/scripts/close-work-item.mjs
extended:
  - .aai/scripts/one.mjs
YAML
  if [[ "$level" != "-" ]]; then
    printf -- '---\nid: fx\nstatus: implementing\nceremony_level: %s\n---\n\nbody\n' "$level" \
      > "$dir/docs/specs/SPEC-DRAFT-fx.md"
  fi
  if [[ "$strategy" != "-" ]]; then
    printf 'implementation_strategy:\n  selected: %s\n  source: intake\n' "$strategy" \
      > "$dir/docs/ai/STATE.yaml"
  fi
}

# run_gate <dir> <files...> — invoke the gate via --files-from on a newline
# list; captures stdout+stderr to $OUT and exit code to $CODE.
run_gate() {
  local dir="$1"; shift
  local list="$dir/files.txt"
  printf '%s\n' "$@" > "$list"
  OUT="$(node "$GATE" --repo-root "$dir" --spec "$dir/docs/specs/SPEC-DRAFT-fx.md" \
    --state "$dir/docs/ai/STATE.yaml" --files-from "$list" --max-files 5 2>&1)"
  CODE=$?
}

# run_gate_empty <dir> — invoke with an empty diff.
run_gate_empty() {
  local dir="$1"
  : > "$dir/files.txt"
  OUT="$(node "$GATE" --repo-root "$dir" --spec "$dir/docs/specs/SPEC-DRAFT-fx.md" \
    --state "$dir/docs/ai/STATE.yaml" --files-from "$dir/files.txt" --max-files 5 2>&1)"
  CODE=$?
}

mk() { TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-lightweight-lane.XXXXXX")"; }

# ---- tests -----------------------------------------------------------

test_001_all_true_fast() {  # Spec-AC-01
  log_info "Test: all four predicates true -> LANE fast (TEST-001)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" "docs/x.md" "tests/skills/test-x.sh"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_has_line "$OUT" "LANE fast" "expected LANE fast"
  log_pass "All predicates true -> fast lane (TEST-001)"
}

test_002_ceremony_l2_heavy() {  # Spec-AC-02
  log_info "Test: ceremony_level 2 -> HEAVY (TEST-002)..."
  mk; fixture "$TEST_DIR" 2 direct
  run_gate "$TEST_DIR" "docs/x.md"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=ceremony_level' "expected heavy reason=ceremony_level"
  log_pass "L2 -> heavy (TEST-002)"
}

test_003_ceremony_absent_heavy() {  # Spec-AC-02 (fail-closed / degenerate)
  log_info "Test: absent/garbage ceremony_level -> HEAVY (TEST-003)..."
  mk; fixture "$TEST_DIR" 1 direct
  # overwrite the spec with a garbage ceremony token
  printf -- '---\nid: fx\nstatus: implementing\nceremony_level: banana\n---\nbody\n' \
    > "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md"
  run_gate "$TEST_DIR" "docs/x.md"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=ceremony_level' "garbage ceremony must be heavy"
  log_pass "Garbage ceremony_level -> heavy (TEST-003)"
}

test_004_strategy_tdd_heavy() {  # Spec-AC-02
  log_info "Test: strategy tdd (not in fast set) -> HEAVY (TEST-004)..."
  mk; fixture "$TEST_DIR" 1 tdd
  run_gate "$TEST_DIR" "docs/x.md"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=strategy' "expected heavy reason=strategy"
  log_pass "strategy tdd -> heavy (TEST-004)"
}

test_005_strategy_absent_heavy() {  # Spec-AC-02 (fail-closed)
  log_info "Test: absent STATE strategy -> HEAVY (TEST-005)..."
  mk; fixture "$TEST_DIR" 1 -
  run_gate "$TEST_DIR" "docs/x.md"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=strategy' "missing strategy must be heavy"
  log_pass "absent strategy -> heavy (TEST-005)"
}

test_006_protected_l3_heavy() {  # Spec-AC-02 (reuses select-suites FULL_RUN triad)
  log_info "Test: a protected_paths_l3 path -> HEAVY reason=full_run (TEST-006)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" "docs/CONSTITUTION.md"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=full_run' "protected-l3 must be heavy full_run"
  log_pass "protected-l3 -> heavy full_run (TEST-006)"
}

test_007_unmapped_heavy() {  # Spec-AC-02
  log_info "Test: an unmapped path -> HEAVY reason=full_run (TEST-007)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" "totally/unmapped/file.txt"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=full_run' "unmapped must be heavy full_run"
  log_pass "unmapped -> heavy full_run (TEST-007)"
}

test_008_too_many_files_heavy() {  # Spec-AC-02
  log_info "Test: changed-file count >= N -> HEAVY reason=diff_surface (TEST-008)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" "docs/a.md" "docs/b.md" "docs/c.md" "docs/d.md" "docs/e.md"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=diff_surface' "over-count must be heavy diff_surface"
  log_pass "count >= N -> heavy (TEST-008)"
}

test_009_two_test_files_heavy() {  # Spec-AC-02
  log_info "Test: two test files -> HEAVY (single-test-only) (TEST-009)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" "tests/skills/test-a.sh" "tests/skills/test-b.sh"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=diff_surface' "two tests must be heavy"
  log_pass "two test files -> heavy (TEST-009)"
}

test_010_two_scripts_heavy() {  # Spec-AC-02
  log_info "Test: two script files -> HEAVY (single-script-only) (TEST-010)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" ".aai/scripts/a.mjs" ".aai/scripts/b.mjs"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=diff_surface' "two scripts must be heavy"
  log_pass "two script files -> heavy (TEST-010)"
}

test_011_mapped_but_unclassified_heavy() {  # Spec-AC-02 (predicate 4 stricter than 3)
  log_info "Test: a MAPPED but unclassified surface (config/*.yml) -> HEAVY (TEST-011)..."
  mk; fixture "$TEST_DIR" 1 direct
  # config/app.yml is mapped (no FULL_RUN) yet is neither docs/prose/test/script.
  run_gate "$TEST_DIR" "config/app.yml"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=diff_surface' \
    "mapped-but-unclassified must be heavy diff_surface (not fast)"
  log_pass "mapped-but-unclassified -> heavy (TEST-011)"
}

test_012_missing_spec_heavy() {  # Spec-AC-02 (fail-closed)
  log_info "Test: missing spec file -> HEAVY (TEST-012)..."
  mk; fixture "$TEST_DIR" - direct
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --spec "$TEST_DIR/docs/specs/does-not-exist.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from <(echo "docs/x.md") --max-files 5 2>&1)"; CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=ceremony_level' "missing spec must be heavy"
  log_pass "missing spec -> heavy (TEST-012)"
}

test_013_auditable_predicate_lines() {  # Spec-AC-07
  log_info "Test: fast verdict emits every predicate value (auditable) (TEST-013)..."
  mk; fixture "$TEST_DIR" 0 loop
  run_gate "$TEST_DIR" "docs/x.md" ".aai/scripts/one.mjs"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_has_line "$OUT" "LANE fast" "expected fast"
  assert_payload_line_matches "$OUT" '^ceremony_level=0' "must emit ceremony_level value"
  assert_payload_line_matches "$OUT" '^strategy=loop' "must emit strategy value"
  assert_payload_line_matches "$OUT" '^changed_files=2' "must emit changed_files value"
  assert_payload_line_matches "$OUT" '^suite_selection=' "must emit suite_selection value"
  assert_payload_line_matches "$OUT" '^diff_classes=' "must emit diff_classes value"
  log_pass "predicate values are auditable (TEST-013)"
}

test_014_always_exit_zero() {  # Spec-AC-01 (never fails the ceremony)
  log_info "Test: degenerate inputs still exit 0, defaulting to HEAVY (TEST-014)..."
  mk
  # no --spec, no --state, no --files-from: everything missing -> heavy, exit 0
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" 2>&1)"; CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "missing-everything must still exit 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy' "missing-everything must be heavy"
  log_pass "always exit 0, degenerate -> heavy (TEST-014)"
}

test_015_ceremony_l0_fast() {  # Spec-AC-01 (boundary: L0 also fast)
  log_info "Test: ceremony_level 0 is also fast-eligible (TEST-015)..."
  mk; fixture "$TEST_DIR" 0 untested
  run_gate "$TEST_DIR" "docs/x.md"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_has_line "$OUT" "LANE fast" "L0 + untested must be fast"
  log_pass "L0 boundary -> fast (TEST-015)"
}

test_016_empty_diff_fast() {  # Spec-AC-01 (degenerate empty diff, gate-metadata still ok)
  log_info "Test: empty diff with ok ceremony/strategy -> fast (TEST-016)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate_empty "$TEST_DIR"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_has_line "$OUT" "LANE fast" "empty diff must be fast"
  assert_payload_line_matches "$OUT" '^changed_files=0' "empty diff must report changed_files=0"
  log_pass "empty diff -> fast (TEST-016)"
}

test_017_docs_only_close_diff_never_full() {  # Spec-AC-04 (EFFECT 1/2)
  log_info "Test: a docs-only close-commit diff routes to CORE via the REAL select-suites, never FULL_RUN (TEST-017)..."
  local selector="$PROJECT_ROOT/.aai/scripts/select-suites.mjs"
  [[ -f "$selector" ]] || log_skip "select-suites.mjs not found: $selector"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  # The exact surfaces a close-work-item.mjs commit touches: doc frontmatter
  # (docs/issues|specs/**), the append-only events log, and the regen'd INDEX.
  local diff="docs/issues/CHANGE-0095-contract-headroom.md
docs/specs/SPEC-0053-spec-deterministic-close-ceremony.md
docs/ai/EVENTS.jsonl
docs/INDEX.md"
  local out
  out="$(printf '%s\n' "$diff" | node "$selector" --repo-root "$PROJECT_ROOT" --files-from - 2>&1)"
  assert_payload_line_not_matches "$out" '^FULL_RUN' "docs-only close diff must NOT trigger FULL_RUN: $out"
  assert_payload_has_line "$out" "CORE aai-docs-content reason=core" \
    "TEST-2303: docs-only close diff must route to the CORE aai-docs-content suite"
  assert_payload_line_not_matches "$out" 'aai-docs-audit' \
    "TEST-2303: docs-only close diff must not select the engine suite aai-docs-audit: $out"
  log_pass "docs-only close-commit diff stays CORE-only, never FULL_RUN (TEST-017)"
}

test_018_skill_pr_fast_lane_contract() {  # Spec-AC-03/AC-07 (grep-contract)
  log_info "Test: SKILL_PR wires the fast-lane gate, on-demand sweep, and the mandatory internal review compensating control (TEST-018)..."
  local pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  [[ -f "$pr" ]] || log_fail "SKILL_PR.prompt.md not found: $pr"
  local ok=1
  grep -qF "lane-gate.mjs" "$pr" || { log_info "TEST-018: SKILL_PR must invoke lane-gate.mjs"; ok=0; }
  grep -qF "LANE fast" "$pr" || { log_info "TEST-018: SKILL_PR must name the LANE fast verdict"; ok=0; }
  grep -qiF "optional-on-demand" "$pr" || { log_info "TEST-018: 5d fast-lane sweep must be optional-on-demand"; ok=0; }
  grep -qiF "sweep skipped (fast" "$pr" || { log_info "TEST-018: fast-lane sweep-skip note missing"; ok=0; }
  grep -qiF "internal dual-verdict" "$pr" || { log_info "TEST-018: mandatory internal dual-verdict review (compensating control) missing"; ok=0; }
  grep -qiF "re-arm" "$pr" || { log_info "TEST-018: sweep re-arm path missing"; ok=0; }
  grep -qiF "## Lane" "$pr" || { log_info "TEST-018: PR body ## Lane auditability section missing"; ok=0; }
  # HEAVY lane stays the default (byte-for-byte) — the prose must say so.
  grep -qiF "HEAVY lane" "$pr" || { log_info "TEST-018: HEAVY lane default not named"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "SKILL_PR fast-lane gate + on-demand sweep + mandatory internal review pinned (TEST-018)" \
    || log_fail "TEST-018 SKILL_PR fast-lane contract"
}

# --- TEST-019 — rename-blindness closed: a renamed protected file -> heavy ----
# (validation RR-rename-blindness) --no-renames surfaces delete+add, so the
# protected SOURCE path reaches the predicates even when git would report R100.
test_019_rename_blindness() {
  log_info "Test: renamed protected file (delete+add via --no-renames) -> heavy (TEST-019)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" ".aai/scripts/state.mjs" "docs/renamed-state.md"
  [[ "$CODE" -eq 0 ]] || log_fail "exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy' "TEST-019: protected rename slipped through"
  # both diff readers must pass --no-renames so the source path stays visible
  grep -qF -- "--no-renames" "$GATE" || log_fail "TEST-019: lane-gate diff reader missing --no-renames"
  grep -qF -- "--no-renames" "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" \
    || log_fail "TEST-019: select-suites diff reader missing --no-renames"
  log_pass "Renamed protected source stays visible -> heavy (TEST-019)"
}

# --- TEST-020 — prose (prompt corpus) capped at 1 -----------------------------
# (validation RR-prose-uncapped) a multi-prompt ride keeps the external sweep.
test_020_prose_cap() {
  log_info "Test: 2 prompt-corpus files -> heavy (prose max 1); 1 -> fast (TEST-020)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" ".aai/SKILL_DEBUG.prompt.md" ".aai/SKILL_SCOUT.prompt.md"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=diff_surface' "TEST-020: 2 prompts must be heavy"
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" ".aai/SKILL_DEBUG.prompt.md"
  assert_payload_has_line "$OUT" "LANE fast" "TEST-020: single prompt unexpectedly heavy"
  log_pass "Prose cap: 2 prompts heavy, 1 prompt fast (TEST-020)"
}

# --- TEST-021 — core workflow script never fast (bot P1) ----------------------
test_021_core_script_heavy() {
  log_info "Test: PROFILES-core workflow script (close-work-item.mjs) -> heavy (TEST-021)..."
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" ".aai/scripts/close-work-item.mjs"
  assert_payload_line_matches "$OUT" '^LANE heavy' "TEST-021: core engine slipped into fast lane"
  # a genuinely non-core script stays fast-eligible (negative control)
  mk; fixture "$TEST_DIR" 1 direct
  run_gate "$TEST_DIR" "docs/x.md"
  assert_payload_has_line "$OUT" "LANE fast" "TEST-021: docs-only control unexpectedly heavy"
  log_pass "Core workflow engine -> heavy; control fast (TEST-021)"
}

# --- TEST-022 — missing protected-path config -> heavy (bot P2) ----------------
test_022_missing_protected_config_heavy() {
  log_info "Test: absent docs/ai/docs-audit.yaml -> heavy reason=protected_config_missing (TEST-022)..."
  mk; fixture "$TEST_DIR" 1 direct
  rm -f "$TEST_DIR/docs/ai/docs-audit.yaml"
  run_gate "$TEST_DIR" "docs/x.md"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=protected_config_missing' \
    "TEST-022: missing protected config must fail closed"
  log_pass "Missing protected-path config -> heavy fail-closed (TEST-022)"
}

test_023_intake_ceremony_fallback() {  # CHANGE lane-intake-ceremony
  log_info "Test: spec-less ride reads ceremony from intake frontmatter; source labeled (TEST-023)..."
  mk; fixture "$TEST_DIR" 1 direct
  rm -f "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md"
  mkdir -p "$TEST_DIR/docs/issues"
  printf -- '---\nid: fx\nceremony_level: 1\n---\n' > "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md"
  local list="$TEST_DIR/files.txt"; printf 'docs/x.md\n' > "$list"
  # spec-less invocation = NO --spec flag at all (SKILL_PR passes --spec only
  # when a spec exists; an explicit-but-missing path is the TEST-023d arm)
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" \
    --intake "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from "$list" --max-files 5 2>&1)"; CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-023: exit must be 0, got $CODE: $OUT"
  assert_payload_has_line "$OUT" "LANE fast" "TEST-023: spec-less + intake L1 must be fast"
  assert_payload_contains "$OUT" "source=intake" "TEST-023: predicate line must label source=intake: $OUT"
  # garbage intake level -> heavy (fail-closed unchanged)
  printf -- '---\nid: fx\nceremony_level: banana\n---\n' > "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md"
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --intake "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from "$list" --max-files 5 2>&1)"
  assert_payload_has_line "$OUT" "LANE heavy reason=ceremony_level" \
    "TEST-023: garbage intake level must stay fail-closed heavy"
  # EXPLICIT --spec pointing at a missing file -> heavy, NO intake fallback
  # (bot P2: a stale/misspelled spec path must not silently downgrade)
  printf -- '---\nid: fx\nceremony_level: 1\n---\n' > "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md"
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --spec "$TEST_DIR/docs/specs/NO-SUCH-SPEC.md" \
    --intake "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from "$list" --max-files 5 2>&1)"
  assert_payload_has_line "$OUT" "LANE heavy reason=ceremony_level" \
    "TEST-023: explicit missing --spec must fail closed, not fall back to intake"
  assert_payload_contains "$OUT" "source=spec-missing" "TEST-023: predicate line must label source=spec-missing: $OUT"
  # both absent -> heavy (today's default preserved)
  rm -f "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md"
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --intake "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from "$list" --max-files 5 2>&1)"
  assert_payload_has_line "$OUT" "LANE heavy reason=ceremony_level" \
    "TEST-023: no spec + no intake must stay heavy"
  log_pass "Intake-frontmatter ceremony fallback: fast when L0/1, fail-closed otherwise (TEST-023)"
}

test_024_spec_wins_over_intake() {  # CHANGE lane-intake-ceremony (anti-downgrade)
  log_info "Test: a present spec ALWAYS wins — intake cannot downgrade a spec'd ride (TEST-024)..."
  mk; fixture "$TEST_DIR" 2 direct
  mkdir -p "$TEST_DIR/docs/issues"
  printf -- '---\nid: fx\nceremony_level: 1\n---\n' > "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md"
  local list="$TEST_DIR/files.txt"; printf 'docs/x.md\n' > "$list"
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" \
    --intake "$TEST_DIR/docs/issues/CHANGE-DRAFT-fx.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from "$list" --max-files 5 2>&1)"
  assert_payload_has_line "$OUT" "LANE heavy reason=ceremony_level" \
    "TEST-024: spec L2 must beat intake L1 (no downgrade shopping)"
  assert_payload_contains "$OUT" "source=spec" "TEST-024: source must be spec: $OUT"
  log_pass "Spec precedence pinned — intake can never downgrade (TEST-024)"
}

# mk_git_lane_fixture <dir> <level> <strategy> -> prints the base commit sha.
# Builds the SAME fixture() layout, then git-inits it and fakes a
# refs/remotes/origin/main pointer at the base commit -- resolveUpstreamDefaultRef
# (lane-gate.mjs --sweep-check's new auto-base-ref recovery, Amendment 27)
# only needs that REF to resolve; no reachable network remote is required.
mk_git_lane_fixture() {
  local dir="$1" level="$2" strategy="$3"
  fixture "$dir" "$level" "$strategy"
  (
    cd "$dir" \
      && git init -q \
      && git config user.email test@example.com \
      && git config user.name "AAI Test" \
      && git symbolic-ref HEAD refs/heads/main \
      && git add -A \
      && git commit -q -m base
  ) >/dev/null 2>&1
  local base
  base="$(cd "$dir" && git rev-parse HEAD)"
  git -C "$dir" update-ref refs/remotes/origin/main "$base" >/dev/null 2>&1
  printf '%s' "$base"
}

# --- TEST-598 (Spec-AC-34, P1 Codex / PR #385 bot review, Amendment 27) -----
test_598_sweep_check_recovers_diff_without_flags() {
  log_info "Test: --sweep-check with NO --base-ref/--files-from recovers the diff from the upstream default branch, so a real fast-lane record actually passes its own gate (TEST-598)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null

  # One more commit on top of base -- a single docs-only file, fast-eligible
  # under every OTHER predicate (level 1, strategy direct) -- simulating the
  # ride's own delivered diff, the shape .aai/SKILL_PR.prompt.md step 6 and
  # claude-hook-gate.sh's merge gate actually invoke --sweep-check against.
  echo "docs change" > "$TEST_DIR/docs/x.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "deliver docs change (#601)") >/dev/null 2>&1

  (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t598-ride \
     --pr 601 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome skipped_fast_lane >/dev/null 2>&1)

  OUT="$(node "$GATE" --sweep-check --pr 601 --repo-root "$TEST_DIR" \
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml" 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-598: --sweep-check with no explicit diff flags must ALLOW a real, consistent fast-lane record, got $CODE: $OUT"
  assert_payload_contains "$OUT" "allowed" "TEST-598: expected an 'allowed' verdict line: $OUT"
  assert_payload_contains "$OUT" "lane=fast" "TEST-598: expected the recomputed lane to be fast (diff recovered), not heavy: $OUT"

  log_pass "TEST-598: --sweep-check auto-recovers the diff from the upstream default branch, so a legitimate fast-lane record passes its own gate"
}

# --- TEST-599 (Spec-AC-34, P1 Codex / PR #385 bot review, Amendment 27) -----
test_599_sweep_check_denies_stale_head() {
  log_info "Test: --sweep-check DENIES reason=stale-head when the recorded pr_sweep no longer names the current HEAD -- a later push after the sweep was recorded (TEST-599)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  echo "docs change" > "$TEST_DIR/docs/x.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "deliver docs change (#602)") >/dev/null 2>&1
  local head_a
  head_a="$(cd "$TEST_DIR" && git rev-parse HEAD)"

  (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t599-ride \
     --pr 602 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome skipped_fast_lane >/dev/null 2>&1)
  grep -qF "\"head_sha\":\"$head_a\"" "$TEST_DIR/docs/ai/EVENTS.jsonl" \
    || log_fail "TEST-599: append-event.mjs did not stamp head_sha=$head_a on the pr_sweep record: $(cat "$TEST_DIR/docs/ai/EVENTS.jsonl")"

  # A later push: one more commit AFTER the sweep was recorded, moving HEAD.
  echo "one more line" >> "$TEST_DIR/docs/x.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "a later push after the sweep") >/dev/null 2>&1
  local head_b
  head_b="$(cd "$TEST_DIR" && git rev-parse HEAD)"

  OUT="$(node "$GATE" --sweep-check --pr 602 --repo-root "$TEST_DIR" \
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml" 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 5 ]] || log_fail "TEST-599: a stale-head record must DENY (exit 5), got $CODE: $OUT"
  assert_payload_has_line "$OUT" "SWEEP-CHECK denied reason=stale-head pr=602 record_head=$head_a current_head=$head_b" \
    "TEST-599: missing/incorrect stale-head deny line: $OUT"

  log_pass "TEST-599: --sweep-check denies reason=stale-head when the record's head no longer matches the current HEAD"
}

# --- TEST-600 (Spec-AC-34, Amendment 28) ------------------------------------
test_600_sweep_check_allows_telemetry_only_delta() {
  log_info "Test: --sweep-check ALLOWS when the record-carrying commit is the ONLY delta since the recorded head -- the real ceremony shape: recording the sweep and committing it MOVES head_sha out from under its own record (TEST-600)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  echo "docs change" > "$TEST_DIR/docs/x.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "deliver docs change (#600)") >/dev/null 2>&1

  # append-event.mjs stamps head_sha from THIS process's own git rev-parse
  # HEAD, BEFORE the caller commits that write -- so the commit that carries
  # the record always names a head_sha one commit behind itself.
  (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t600-ride \
     --pr 600 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome skipped_fast_lane >/dev/null 2>&1)
  (cd "$TEST_DIR" && git add docs/ai/EVENTS.jsonl && git commit -q -m "record the sweep") >/dev/null 2>&1

  OUT="$(node "$GATE" --sweep-check --pr 600 --repo-root "$TEST_DIR" \
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml" 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-600: recording the sweep and committing that SAME record must still ALLOW, got $CODE: $OUT"
  assert_payload_contains "$OUT" "allowed" "TEST-600: expected an 'allowed' verdict line: $OUT"

  log_pass "TEST-600: --sweep-check allows a telemetry-ledger-only delta since the recorded head"
}

# --- TEST-601 (Spec-AC-34, Amendment 28) ------------------------------------
test_601_sweep_check_denies_rewritten_ledger() {
  log_info "Test: --sweep-check still DENIES stale-head when the ledger's EARLIER content was rewritten, not merely appended to (TEST-601)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  mkdir -p "$TEST_DIR/docs/ai"
  printf '{"event":"baseline","payload":{}}\n' > "$TEST_DIR/docs/ai/EVENTS.jsonl"
  echo "docs change" > "$TEST_DIR/docs/x.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "deliver docs change (#611) with a baseline ledger line") >/dev/null 2>&1
  # append-event.mjs stamps head_sha from HEAD as of THIS commit -- the same
  # one about to carry the record -- not the record-carrying commit itself.
  local head_a
  head_a="$(cd "$TEST_DIR" && git rev-parse HEAD)"

  (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t601-ride \
     --pr 611 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome skipped_fast_lane >/dev/null 2>&1)
  (cd "$TEST_DIR" && git add docs/ai/EVENTS.jsonl && git commit -q -m "record the sweep") >/dev/null 2>&1

  # Rewrite the FIRST line in place (not an append) while leaving the
  # pr_sweep record's own line, the LAST line, byte-identical -- so the
  # record is still found unchanged, but the ledger's recordHead content is
  # no longer a strict PREFIX of its currentHead content.
  local rest
  rest="$(tail -n +2 "$TEST_DIR/docs/ai/EVENTS.jsonl")"
  { printf '{"event":"baseline-edited-in-place","payload":{}}\n'; printf '%s\n' "$rest"; } > "$TEST_DIR/docs/ai/EVENTS.jsonl"
  (cd "$TEST_DIR" && git add docs/ai/EVENTS.jsonl && git commit -q -m "rewrite the ledger's earlier content, not append") >/dev/null 2>&1
  local head_b
  head_b="$(cd "$TEST_DIR" && git rev-parse HEAD)"

  OUT="$(node "$GATE" --sweep-check --pr 611 --repo-root "$TEST_DIR" \
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml" 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 5 ]] || log_fail "TEST-601: a rewritten (non-append) ledger must still DENY stale-head, got $CODE: $OUT"
  assert_payload_has_line "$OUT" "SWEEP-CHECK denied reason=stale-head pr=611 record_head=$head_a current_head=$head_b" \
    "TEST-601: missing/incorrect stale-head deny line: $OUT"

  log_pass "TEST-601: --sweep-check denies a rewritten (non-append) telemetry ledger"
}

# --- TEST-602 (Spec-AC-34, Amendment 28) ------------------------------------
test_602_sweep_check_allows_index_md_regen_only() {
  log_info "Test: --sweep-check ALLOWS when docs/INDEX.md ALSO differs but ONLY its own regeneration-timestamp line changed -- the AAI:INDEX-AUTOGEN pre-commit hook re-stages it on every docs/ commit, including the one that carries the sweep record (TEST-602)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  echo "docs change" > "$TEST_DIR/docs/x.md"
  printf 'Docs Index\n\nGenerated: 2020-01-01T00:00:00.000Z\nSource: x\n' > "$TEST_DIR/docs/INDEX.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "deliver docs change (#622)") >/dev/null 2>&1

  (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t602-ride \
     --pr 622 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome skipped_fast_lane >/dev/null 2>&1)
  (cd "$TEST_DIR" && git add docs/ai/EVENTS.jsonl && git commit -q -m "record the sweep") >/dev/null 2>&1

  # simulate the hook's own mechanical regen: ONLY the Generated line moves.
  printf 'Docs Index\n\nGenerated: 2020-01-01T00:00:05.000Z\nSource: x\n' > "$TEST_DIR/docs/INDEX.md"
  (cd "$TEST_DIR" && git add docs/INDEX.md && git commit -q -m "regenerate docs/INDEX.md (hook)") >/dev/null 2>&1

  OUT="$(node "$GATE" --sweep-check --pr 622 --repo-root "$TEST_DIR" \
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml" 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-602: a docs/INDEX.md timestamp-only regen alongside the record must still ALLOW, got $CODE: $OUT"
  assert_payload_contains "$OUT" "allowed" "TEST-602: expected an 'allowed' verdict line: $OUT"

  log_pass "TEST-602: --sweep-check allows a docs/INDEX.md regeneration-timestamp-only delta"
}

# --- TEST-605 (Spec-AC-34, Amendment 29) ------------------------------------
# The date-rollover half of the same exception: the hook rewrites BOTH clock
# lines, and `Today (UTC):` only moves when the date rolls, so a ride inside one
# day can never see it. PR #386 crossed midnight and denied its own merge.
test_605_sweep_check_allows_index_md_date_rollover() {
  log_info "Test: --sweep-check ALLOWS when docs/INDEX.md's Today (UTC) line ALSO moved, which happens when the ride crosses midnight (TEST-605)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  echo "docs change" > "$TEST_DIR/docs/x.md"
  printf 'Docs Index\n\nGenerated: 2020-01-01T23:59:00.000Z\nToday (UTC): 2020-01-01 — counts above use this date.\nSource: x\n' > "$TEST_DIR/docs/INDEX.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "deliver docs change (#625)") >/dev/null 2>&1

  (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t605-ride \
     --pr 625 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome skipped_fast_lane >/dev/null 2>&1)
  (cd "$TEST_DIR" && git add docs/ai/EVENTS.jsonl && git commit -q -m "record the sweep") >/dev/null 2>&1

  # the hook regenerates after midnight: BOTH clock lines move, nothing else.
  printf 'Docs Index\n\nGenerated: 2020-01-02T00:00:05.000Z\nToday (UTC): 2020-01-02 — counts above use this date.\nSource: x\n' > "$TEST_DIR/docs/INDEX.md"
  (cd "$TEST_DIR" && git add docs/INDEX.md && git commit -q -m "regenerate docs/INDEX.md (hook, after midnight)") >/dev/null 2>&1

  OUT="$(node "$GATE" --sweep-check --pr 625 --repo-root "$TEST_DIR" \
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml" 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-605: a docs/INDEX.md clock-lines-only regen across midnight must still ALLOW, got exit $CODE: $OUT"
  assert_payload_contains "$OUT" "allowed" "TEST-605: expected an 'allowed' verdict line: $OUT"

  log_pass "TEST-605: --sweep-check allows a docs/INDEX.md regen whose Today (UTC) line moved with the date"
}

# --- TEST-603 (Spec-AC-34, Amendment 28) ------------------------------------
test_603_sweep_check_denies_index_md_content_change() {
  log_info "Test: --sweep-check still DENIES stale-head when docs/INDEX.md's delta is MORE than its regeneration timestamp -- a real corpus change, not just the hook's mechanical re-stage (TEST-603)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  echo "docs change" > "$TEST_DIR/docs/x.md"
  printf 'Docs Index\n\nGenerated: 2020-01-01T00:00:00.000Z\nSource: x\n' > "$TEST_DIR/docs/INDEX.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "deliver docs change (#633)") >/dev/null 2>&1
  local head_a
  head_a="$(cd "$TEST_DIR" && git rev-parse HEAD)"

  (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t603-ride \
     --pr 633 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome skipped_fast_lane >/dev/null 2>&1)
  (cd "$TEST_DIR" && git add docs/ai/EVENTS.jsonl && git commit -q -m "record the sweep") >/dev/null 2>&1

  # the timestamp moves AND a real entry is added -- a genuine corpus change,
  # not the hook's mechanical no-op regen.
  printf 'Docs Index\n\nGenerated: 2020-01-01T00:00:05.000Z\nSource: x\n- new-doc.md\n' > "$TEST_DIR/docs/INDEX.md"
  (cd "$TEST_DIR" && git add docs/INDEX.md && git commit -q -m "regenerate docs/INDEX.md with a real corpus change") >/dev/null 2>&1
  local head_b
  head_b="$(cd "$TEST_DIR" && git rev-parse HEAD)"

  OUT="$(node "$GATE" --sweep-check --pr 633 --repo-root "$TEST_DIR" \
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml" 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 5 ]] || log_fail "TEST-603: a docs/INDEX.md content change beyond its timestamp must still DENY stale-head, got $CODE: $OUT"
  assert_payload_has_line "$OUT" "SWEEP-CHECK denied reason=stale-head pr=633 record_head=$head_a current_head=$head_b" \
    "TEST-603: missing/incorrect stale-head deny line: $OUT"

  log_pass "TEST-603: --sweep-check denies a docs/INDEX.md delta beyond its own regeneration timestamp"
}

# --- TEST-604 (Spec-AC-34, Amendment 28) ------------------------------------
test_604_sweep_check_degrades_missing_head_sha() {
  log_info "Test: an old-format record with no head_sha field degrades to 'cannot verify' -- NEVER a stale-head false deny, even across a later push (TEST-604)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  echo "docs change" > "$TEST_DIR/docs/x.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "deliver docs change (#644)") >/dev/null 2>&1

  mkdir -p "$TEST_DIR/docs/ai"
  # hand-crafted OLD-FORMAT record: no head_sha at all (predates Amendment 27).
  printf '{"event":"pr_sweep","payload":{"pr":644,"lane":"fast","reviewer_bots":"none","threads_seen":0,"threads_unresolved":0,"outcome":"skipped_fast_lane"}}\n' \
    >> "$TEST_DIR/docs/ai/EVENTS.jsonl"
  (cd "$TEST_DIR" && git add docs/ai/EVENTS.jsonl && git commit -q -m "record the sweep (old format, no head_sha)") >/dev/null 2>&1

  # a later push after the record -- WITH head_sha present this would be a
  # legitimate stale-head deny; absent, the comparison cannot be made at all.
  echo "one more line" >> "$TEST_DIR/docs/x.md"
  (cd "$TEST_DIR" && git add -A && git commit -q -m "a later push") >/dev/null 2>&1

  OUT="$(node "$GATE" --sweep-check --pr 644 --repo-root "$TEST_DIR" \
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml" 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-604: a missing head_sha must degrade, never produce a false stale-head deny, got $CODE: $OUT"
  assert_payload_line_not_matches "$OUT" 'reason=stale-head' "TEST-604: a missing head_sha must never produce a stale-head deny: $OUT"

  log_pass "TEST-604: --sweep-check degrades to cannot-verify (never a false deny) when the record carries no head_sha"
}

test_192_stale_untested_leftover_heavy() {  # SPEC-0192 TEST-004 / Spec-AC-04
  log_info "Test: leftover untested with disagreeing ref_id is HEAVY, not fast (SPEC-0192 TEST-004)..."
  mk; fixture "$TEST_DIR" 0 untested
  cat > "$TEST_DIR/docs/ai/STATE.yaml" <<'YAML'
current_focus:
  type: intake_issue
  ref_id: ITEM-B
implementation_strategy:
  selected: untested
  source: intake
  rationale: leftover from ITEM-A
  ref_id: ITEM-A
YAML
  run_gate "$TEST_DIR" "docs/x.md"
  [[ "$CODE" -eq 0 ]] || log_fail "SPEC-0192 TEST-004: exit must be 0, got $CODE: $OUT"
  assert_payload_line_matches "$OUT" '^LANE heavy' "SPEC-0192 TEST-004: leftover untested must be HEAVY: $OUT"
  assert_payload_line_not_matches "$OUT" '^LANE fast' "SPEC-0192 TEST-004: leftover untested must not be fast: $OUT"
  assert_payload_line_not_matches "$OUT" '^strategy=untested ok$' "SPEC-0192 TEST-004: must not treat leftover untested as ok: $OUT"
  log_pass "leftover untested with disagreeing ref_id is HEAVY, not fast (SPEC-0192 TEST-004)"
}

# ---- CHANGE pr-fast-lane-existing-commit (SPEC-0369-spec-pr-fast-lane-existing-commit,
# TEST-6690..6696). `lane-gate.mjs --existing-commit` decides whether ONE
# existing, tested commit qualifies for ceremony level 1; the lane mode names
# the level's source and can record a `lane_decision` EVENTS line.

# ec_fixture <dir> — the fixture() layout with no spec and no STATE, git-inited
# on main with one base commit and refs/remotes/origin/main pointing at it.
# Every git step's status is checked: a half-built fixture must fail loudly.
ec_fixture() {
  local dir="$1"
  fixture "$dir" - -
  (
    cd "$dir" \
      && git init -q \
      && git config user.email test@example.com \
      && git config user.name "AAI Test" \
      && git symbolic-ref HEAD refs/heads/main \
      && git add -A \
      && git commit -q -m base
  ) >/dev/null 2>&1 || log_fail "ec_fixture: git setup failed in $dir"
  git -C "$dir" update-ref refs/remotes/origin/main "$(git -C "$dir" rev-parse HEAD)" \
    || log_fail "ec_fixture: could not point origin/main at the base commit"
}

# ec_commit <dir> <msg> <path...> — appends a line to each path and commits.
ec_commit() {
  local dir="$1" msg="$2" p
  shift 2
  for p in "$@"; do
    mkdir -p "$dir/$(dirname "$p")"
    printf 'change %s\n' "$msg" >> "$dir/$p"
  done
  (cd "$dir" && git add -A && git commit -q -m "$msg") >/dev/null 2>&1 \
    || log_fail "ec_commit: commit '$msg' failed in $dir"
}

# ec_tree <dir> — HEAD's tree hash.
ec_tree() { git -C "$1" rev-parse 'HEAD^{tree}'; }

# ec_record <dir> <tree> <failed> — appends one run-ledger record (3 tests).
ec_record() {
  mkdir -p "$1/docs/ai/tests"
  printf '{"timestamp":"2026-12-11T00:00:00Z","type":"skill_test","run_id":"test-fx","total":3,"passed":%s,"failed":%s,"skipped":0,"tree":"%s"}\n' \
    "$(( 3 - $3 ))" "$3" "$2" >> "$1/docs/ai/tests/test-runs.jsonl"
}

# run_ec <dir> [args...] — the qualification mode; $OUT and $CODE.
run_ec() {
  local dir="$1"
  shift
  OUT="$(node "$GATE" --existing-commit --repo-root "$dir" "$@" 2>&1)" && CODE=0 || CODE=$?
}

# ec_first_line_is <want> <label>
ec_first_line_is() {
  local first="${OUT%%$'\n'*}"
  [[ "$first" == "$1" ]] || log_fail "$2: first line must be [$1], got [$first]: $(payload_preview "$OUT")"
}

test_6690_existing_commit_qualifies() {  # Spec-AC-01
  log_info "Test: one commit ahead, clean tree, two non-core paths and a passing run for its tree -> QUALIFIES level=1 (TEST-6690)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk; ec_fixture "$TEST_DIR"
  ec_commit "$TEST_DIR" fix docs/x.md tests/skills/test-x.sh
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0
  run_ec "$TEST_DIR" --base-ref origin/main
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6690: exit must be 0, got $CODE: $OUT"
  ec_first_line_is "QUALIFIES level=1" "TEST-6690"
  local p
  for p in base commits_ahead clean_tree protected_l3 suite_selection changed_files diff_classes tested_tree; do
    assert_payload_line_matches "$OUT" "^$p=.* ok\$" "TEST-6690: predicate $p must print a line ending ok"
  done
  local last="${OUT##*$'\n'}"
  [[ "$last" == "Ceremony justification: existing-commit qualification"* ]] \
    || log_fail "TEST-6690: the last line must be the generated Ceremony justification, got [$last]"
  log_pass "TEST-6690: a qualifying existing commit prints QUALIFIES level=1, eight ok predicate lines and the justification"
}

test_6691_existing_commit_names_failing_predicate() {  # Spec-AC-02
  log_info "Test: each failing predicate is named as the DOES-NOT-QUALIFY reason (TEST-6691)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"

  mk; ec_fixture "$TEST_DIR"
  ec_commit "$TEST_DIR" one docs/x.md
  ec_commit "$TEST_DIR" two docs/y.md
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0
  run_ec "$TEST_DIR" --base-ref origin/main
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6691: exit must be 0, got $CODE"
  ec_first_line_is "DOES-NOT-QUALIFY reason=commits_ahead" "TEST-6691 two commits"
  cleanup

  mk; ec_fixture "$TEST_DIR"
  ec_commit "$TEST_DIR" fix docs/x.md
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0
  printf 'uncommitted\n' >> "$TEST_DIR/docs/x.md"
  run_ec "$TEST_DIR" --base-ref origin/main
  ec_first_line_is "DOES-NOT-QUALIFY reason=clean_tree" "TEST-6691 dirty tree"
  cleanup

  mk; ec_fixture "$TEST_DIR"
  ec_commit "$TEST_DIR" fix .aai/scripts/state.mjs docs/x.md
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0
  run_ec "$TEST_DIR" --base-ref origin/main
  ec_first_line_is "DOES-NOT-QUALIFY reason=protected_l3" "TEST-6691 protected path"
  # The changed paths come from git, never from a caller's list: a docs-only
  # --files-from must not hide the protected path (validation round 1, N1).
  # (The list lives under .git so the work tree stays clean.)
  printf 'docs/x.md\n' > "$TEST_DIR/.git/files.txt"
  run_ec "$TEST_DIR" --base-ref origin/main --files-from "$TEST_DIR/.git/files.txt"
  ec_first_line_is "DOES-NOT-QUALIFY reason=protected_l3" "TEST-6691 protected path behind --files-from"
  cleanup

  # A docs-audit.yaml without a protected_paths_l3 key is not "nothing is
  # protected": the predicate fails closed (validation round 1, N3).
  mk; ec_fixture "$TEST_DIR"
  printf 'close_gate: report\n' > "$TEST_DIR/docs/ai/docs-audit.yaml"
  (cd "$TEST_DIR" && git add -A && git commit -q --amend -m base) >/dev/null 2>&1 \
    || log_fail "TEST-6691: could not rewrite the base docs-audit.yaml"
  git -C "$TEST_DIR" update-ref refs/remotes/origin/main "$(git -C "$TEST_DIR" rev-parse HEAD)"
  ec_commit "$TEST_DIR" fix docs/x.md
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0
  run_ec "$TEST_DIR" --base-ref origin/main
  ec_first_line_is "DOES-NOT-QUALIFY reason=protected_l3" "TEST-6691 no protected_paths_l3 key"
  cleanup

  # A list the strict shape cannot read (unindented items, a trailing
  # comment) is unknown, never a shorter list (code review round 1, NB2).
  local shape
  for shape in 'protected_paths_l3:\n- .aai/scripts/state.mjs\n' \
               'protected_paths_l3:\n  - .aai/scripts/state.mjs # the engine\n'; do
    mk; ec_fixture "$TEST_DIR"
    printf "$shape" > "$TEST_DIR/docs/ai/docs-audit.yaml"
    (cd "$TEST_DIR" && git add -A && git commit -q --amend -m base) >/dev/null 2>&1 \
      || log_fail "TEST-6691: could not rewrite the base docs-audit.yaml"
    git -C "$TEST_DIR" update-ref refs/remotes/origin/main "$(git -C "$TEST_DIR" rev-parse HEAD)"
    ec_commit "$TEST_DIR" fix .aai/scripts/state.mjs
    ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0
    run_ec "$TEST_DIR" --base-ref origin/main
    ec_first_line_is "DOES-NOT-QUALIFY reason=protected_l3" "TEST-6691 non-canonical protected list"
    cleanup
  done

  mk; ec_fixture "$TEST_DIR"
  ec_commit "$TEST_DIR" fix docs/a.md docs/b.md docs/c.md docs/d.md docs/e.md
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0
  run_ec "$TEST_DIR" --base-ref origin/main
  ec_first_line_is "DOES-NOT-QUALIFY reason=changed_files" "TEST-6691 five paths"
  cleanup

  mk; ec_fixture "$TEST_DIR"
  ec_commit "$TEST_DIR" fix docs/x.md
  run_ec "$TEST_DIR" --base-ref origin/main
  ec_first_line_is "DOES-NOT-QUALIFY reason=tested_tree" "TEST-6691 no record"
  ec_record "$TEST_DIR" "0123456789abcdef0123456789abcdef01234567" 0
  run_ec "$TEST_DIR" --base-ref origin/main
  ec_first_line_is "DOES-NOT-QUALIFY reason=tested_tree" "TEST-6691 record for another tree"
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 1
  run_ec "$TEST_DIR" --base-ref origin/main
  ec_first_line_is "DOES-NOT-QUALIFY reason=tested_tree" "TEST-6691 record with a failure"
  # Loose shapes are not a passing run (validation round 1, N2): the counts
  # must be JSON integers.
  printf '{"run_id":"test-loose","passed":3,"failed":null,"tree":"%s"}\n{"run_id":"test-str","passed":"3","failed":"0","tree":"%s"}\n' \
    "$(ec_tree "$TEST_DIR")" "$(ec_tree "$TEST_DIR")" >> "$TEST_DIR/docs/ai/tests/test-runs.jsonl"
  run_ec "$TEST_DIR" --base-ref origin/main
  ec_first_line_is "DOES-NOT-QUALIFY reason=tested_tree" "TEST-6691 null or string counts"
  log_pass "TEST-6691: two commits, a dirty tree, a protected path, five paths and a missing, foreign or failing run each name their predicate"
}

test_6692_existing_commit_errors_never_qualify() {  # Spec-AC-03
  log_info "Test: unknown base, no base, unreadable ledger and a non-git root never qualify (TEST-6692)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk; ec_fixture "$TEST_DIR"
  ec_commit "$TEST_DIR" fix docs/x.md
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0

  run_ec "$TEST_DIR" --base-ref origin/no-such-branch
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6692 unknown base: exit must be 0, got $CODE"
  assert_payload_line_matches "$OUT" '^DOES-NOT-QUALIFY reason=' "TEST-6692 unknown base must not qualify"
  assert_payload_line_not_matches "$OUT" '^QUALIFIES' "TEST-6692 unknown base printed QUALIFIES"

  run_ec "$TEST_DIR"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6692 no base: exit must be 0, got $CODE"
  assert_payload_line_matches "$OUT" '^DOES-NOT-QUALIFY reason=' "TEST-6692 no base must not qualify"
  assert_payload_line_not_matches "$OUT" '^QUALIFIES' "TEST-6692 no base printed QUALIFIES"

  rm -f "$TEST_DIR/docs/ai/tests/test-runs.jsonl"
  mkdir -p "$TEST_DIR/docs/ai/tests/test-runs.jsonl"
  run_ec "$TEST_DIR" --base-ref origin/main
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6692 unreadable ledger: exit must be 0, got $CODE"
  assert_payload_line_matches "$OUT" '^DOES-NOT-QUALIFY reason=' "TEST-6692 unreadable ledger must not qualify"
  assert_payload_line_not_matches "$OUT" '^QUALIFIES' "TEST-6692 unreadable ledger printed QUALIFIES"
  cleanup

  mk; fixture "$TEST_DIR" - -
  run_ec "$TEST_DIR" --base-ref origin/main
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6692 non-git root: exit must be 0, got $CODE"
  assert_payload_line_matches "$OUT" '^DOES-NOT-QUALIFY reason=' "TEST-6692 non-git root must not qualify"
  assert_payload_line_not_matches "$OUT" '^QUALIFIES' "TEST-6692 non-git root printed QUALIFIES"
  log_pass "TEST-6692: every error answers DOES-NOT-QUALIFY with exit 0"
}

# ec_gate_ceremony_reasons <root> <spec> — the ceremony-justification reasons
# the real docs-audit close gate (gateFile) reports for one spec file.
ec_gate_ceremony_reasons() {
  node --input-type=module -e "
    const { gateFile } = await import(process.argv[1]);
    const r = gateFile(process.argv[2], process.argv[3]);
    if (!r.found) { console.log('NOT-FOUND'); process.exit(3); }
    for (const why of r.reasons) if (/Ceremony justification/.test(why)) console.log(why);
  " "$PROJECT_ROOT/.aai/scripts/lib/docs-audit-core.mjs" "$1" "$2"
}

test_6693_justification_satisfies_close_gate() {  # Spec-AC-04
  log_info "Test: the printed Ceremony justification satisfies the docs-audit close gate for a level-1 spec (TEST-6693)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk; ec_fixture "$TEST_DIR"
  ec_commit "$TEST_DIR" fix docs/x.md
  ec_record "$TEST_DIR" "$(ec_tree "$TEST_DIR")" 0
  run_ec "$TEST_DIR" --base-ref origin/main
  local line
  line="$(grep -E '^Ceremony justification: ' <<<"$OUT" || true)"
  [[ -n "$line" ]] || log_fail "TEST-6693: the qualification printed no Ceremony justification line: $(payload_preview "$OUT")"
  local spec="$TEST_DIR/docs/specs/SPEC-DRAFT-lean.md" control="$TEST_DIR/docs/specs/SPEC-DRAFT-control.md"
  printf -- '---\nid: spec-lean\ntype: spec\nnumber: null\nstatus: implementing\nceremony_level: 1\n---\n\n# Lean\n\n%s\n' "$line" > "$spec"
  printf -- '---\nid: spec-control\ntype: spec\nnumber: null\nstatus: implementing\nceremony_level: 1\n---\n\n# Lean\n\nNo justification here.\n' > "$control"
  local got
  got="$(ec_gate_ceremony_reasons "$TEST_DIR" "$spec")" || log_fail "TEST-6693: gateFile could not read the lean spec: $got"
  [[ -z "$got" ]] || log_fail "TEST-6693: the close gate rejected the generated justification: $got"
  got="$(ec_gate_ceremony_reasons "$TEST_DIR" "$control")" || log_fail "TEST-6693: gateFile could not read the control spec: $got"
  [[ -n "$got" ]] || log_fail "TEST-6693: control without a justification line passed the gate, so the arm proves nothing"
  log_pass "TEST-6693: the generated justification line satisfies gateFile; the control without it does not"
}

# ec_spec_body <file> <level|-> <body line> — rewrites the lane fixture spec.
ec_spec_body() {
  if [[ "$2" == "-" ]]; then
    printf -- '---\nid: fx\nstatus: implementing\n---\n\n%s\n' "$3" > "$1"
  else
    printf -- '---\nid: fx\nstatus: implementing\nceremony_level: %s\n---\n\n%s\n' "$2" "$3" > "$1"
  fi
}

test_6694_lane_names_level_source() {  # Spec-AC-05
  log_info "Test: the lane mode names the ceremony level and its source; SKILL_PR ## Lane carries them (TEST-6694)..."
  mk; fixture "$TEST_DIR" 1 direct
  local spec="$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md"
  ec_spec_body "$spec" 1 "Ceremony justification: existing-commit qualification (lane-gate.mjs --existing-commit against origin/main): one commit."
  run_gate "$TEST_DIR" "docs/x.md"
  assert_payload_has_line "$OUT" "ceremony_source=existing-commit level=1" "TEST-6694: a qualified spec must report source existing-commit"
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --spec "$spec" --state "$TEST_DIR/docs/ai/STATE.yaml" \
    --files-from "$TEST_DIR/files.txt" --json 2>&1)" || log_fail "TEST-6694: --json exited non-zero: $OUT"
  node -e '
    const o = JSON.parse(process.argv[1]);
    const s = o.predicates && o.predicates.ceremony_source;
    if (!s || s.value !== "existing-commit" || s.level !== 1) { console.error(JSON.stringify(s)); process.exit(1); }
  ' "$OUT" || log_fail "TEST-6694: --json must carry predicates.ceremony_source {value: existing-commit, level: 1}: $(payload_preview "$OUT")"

  ec_spec_body "$spec" 1 "Ceremony justification: a one-line docs typo."
  run_gate "$TEST_DIR" "docs/x.md"
  assert_payload_has_line "$OUT" "ceremony_source=declared level=1" "TEST-6694: another justification is a declared level"

  ec_spec_body "$spec" - "No level declared."
  run_gate "$TEST_DIR" "docs/x.md"
  assert_payload_has_line "$OUT" "ceremony_source=fail-closed-default level=2" "TEST-6694: an absent level is the fail-closed default 2"
  assert_payload_line_matches "$OUT" '^LANE heavy reason=ceremony_level' "TEST-6694: the verdict must stay unchanged for an absent level"

  local pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  grep -qF 'ceremony_source=<declared|existing-commit|fail-closed-default> level=<n>' "$pr" \
    || log_fail "TEST-6694: SKILL_PR ## Lane must name the lane, the ceremony level and its source"
  log_pass "TEST-6694: ceremony_source names existing-commit, declared and fail-closed-default with the effective level; --json and SKILL_PR agree"
}

# ec_count_lane_decisions <dir> <ref> — lane_decision lines for one ref.
ec_count_lane_decisions() {
  local f="$1/docs/ai/EVENTS.jsonl"
  [[ -f "$f" ]] || { echo 0; return; }
  grep -F '"event":"lane_decision"' "$f" | grep -cF "\"ref\":\"$2\"" || true
}

test_6695_lane_decision_recorded() {  # Spec-AC-06
  log_info "Test: --record --ref appends exactly one lane_decision EVENTS line; malformed records are refused (TEST-6695)..."
  mk; fixture "$TEST_DIR" 1 direct
  printf 'docs/x.md\n' > "$TEST_DIR/files.txt"
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from "$TEST_DIR/files.txt" --record --ref t6695-fast 2>&1)" \
    && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6695: exit must be 0, got $CODE: $OUT"
  assert_payload_has_line "$OUT" "lane_decision=recorded" "TEST-6695: the lane mode must report the record"
  [[ "$(ec_count_lane_decisions "$TEST_DIR" t6695-fast)" == 1 ]] \
    || log_fail "TEST-6695: want exactly one lane_decision line for t6695-fast: $(cat "$TEST_DIR/docs/ai/EVENTS.jsonl" 2>/dev/null)"
  local rec
  rec="$(grep -F '"ref":"t6695-fast"' "$TEST_DIR/docs/ai/EVENTS.jsonl")"
  assert_payload_contains "$rec" '"payload":{"lane":"fast","level":1,"level_source":"declared","first_failing":"none"}' \
    "TEST-6695: fast record payload"

  ec_spec_body "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" 2 "A full-ceremony spec."
  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from "$TEST_DIR/files.txt" --record --ref t6695-heavy 2>&1)" \
    || log_fail "TEST-6695: heavy record exited non-zero: $OUT"
  rec="$(grep -F '"ref":"t6695-heavy"' "$TEST_DIR/docs/ai/EVENTS.jsonl" || true)"
  assert_payload_contains "$rec" '"payload":{"lane":"heavy","level":2,"level_source":"declared","first_failing":"ceremony_level"}' \
    "TEST-6695: heavy record payload"

  local before after args
  before="$(wc -l < "$TEST_DIR/docs/ai/EVENTS.jsonl" | tr -d ' ')"
  for args in \
    "--lane slow --level 1 --level-source declared --first-failing none" \
    "--lane fast --level 7 --level-source declared --first-failing none" \
    "--lane fast --level 1 --level-source guessed --first-failing none" \
    "--lane fast --level 1 --level-source declared --first-failing Bad!Reason"; do
    # shellcheck disable=SC2086 # word-splitting the flag list is the point
    if (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event lane_decision --ref t6695-bad $args) >/dev/null 2>&1; then
      log_fail "TEST-6695: append-event accepted a malformed lane_decision: $args"
    fi
  done
  after="$(wc -l < "$TEST_DIR/docs/ai/EVENTS.jsonl" | tr -d ' ')"
  [[ "$before" == "$after" ]] || log_fail "TEST-6695: a refused lane_decision still wrote a line ($before -> $after)"

  OUT="$(node "$GATE" --repo-root "$TEST_DIR" --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" \
    --state "$TEST_DIR/docs/ai/STATE.yaml" --files-from "$TEST_DIR/files.txt" --record 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6695: --record without --ref must still exit 0, got $CODE"
  assert_payload_line_matches "$OUT" '^lane_decision=NOT-RECORDED reason=' "TEST-6695: a record that cannot be written must say so"
  after="$(wc -l < "$TEST_DIR/docs/ai/EVENTS.jsonl" | tr -d ' ')"
  [[ "$before" == "$after" ]] || log_fail "TEST-6695: --record without --ref wrote a line"
  log_pass "TEST-6695: one lane_decision line per --record with lane, level, source and first failing predicate; malformed records refused; a failed write is reported with exit 0"
}

test_6696_skill_pr_existing_commit_path() {  # Spec-AC-07
  log_info "Test: SKILL_PR runs the qualification and keeps validation and review on the level-1 path (TEST-6696)..."
  local pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md" ok=1 needle
  for needle in \
    'lane-gate.mjs --existing-commit --base-ref origin/<base>' \
    'ceremony_level: 1' \
    'Ceremony justification:' \
    'Validation still re-runs the tests on the PR head' \
    'one review' \
    '`DOES-NOT-QUALIFY`: nothing changes' \
    '--record --ref <slug>'; do
    grep -qF -- "$needle" "$pr" || { log_info "TEST-6696: SKILL_PR lacks: $needle"; ok=0; }
  done
  [[ $ok -eq 1 ]] || log_fail "TEST-6696 SKILL_PR existing-commit path"
  log_pass "TEST-6696: SKILL_PR qualifies an existing commit, keeps the validation re-run and one review, and records the lane decision"
}

# --- spec-five-old-follow-ups D3 --------------------------------------------
# sweep_record <pr> <append-event outcome flags...>: one pr_sweep record.
sweep_record() {
  local pr="$1"
  shift
  (cd "$TEST_DIR" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t338x-ride \
     --pr "$pr" --threads-unresolved 0 "$@" > /dev/null) \
    || log_fail "precondition: the pr_sweep record of PR $pr was not written"
}

test_3381_sweep_check_says_it_looked_nothing_up() {  # Spec-AC-04
  log_info "Test: --sweep-check without a pr_sweep record allows, and says that nothing was looked up (TEST-3381)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  local first
  local -a check=(node "$GATE" --sweep-check --repo-root "$TEST_DIR"
    --spec "$TEST_DIR/docs/specs/SPEC-DRAFT-fx.md" --state "$TEST_DIR/docs/ai/STATE.yaml")
  OUT="$("${check[@]}" --pr 999 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-3381: a missing record must stay allowed (exit 0), got $CODE: $OUT"
  first="${OUT%%$'\n'*}"
  [[ "$first" == "SWEEP-CHECK allowed pr=999 lane="*" outcome=no-record" ]] \
    || log_fail "TEST-3381: the first line must read allowed with outcome=no-record: $OUT"
  assert_payload_contains "$OUT" "no pr_sweep record for PR 999" "TEST-3381: the output must name the missing record: $OUT"
  assert_payload_contains "$OUT" "nothing was looked up" "TEST-3381: the output must say that nothing was looked up: $OUT"
  # The record of another PR is none for this one; its own PR keeps its one line.
  sweep_record 997 --lane fast --reviewer-bots none --threads-seen 0 --outcome skipped_fast_lane
  OUT="$("${check[@]}" --pr 999 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-3381: the record of another PR must not matter, got $CODE: $OUT"
  assert_payload_contains "$OUT" "outcome=no-record" "TEST-3381: the record of another PR is no record: $OUT"
  OUT="$("${check[@]}" --pr 997 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 0 && "$OUT" == "SWEEP-CHECK allowed pr=997 lane=fast outcome=skipped_fast_lane" ]] \
    || log_fail "TEST-3381: a consistent record keeps its one line, got $CODE: $OUT"
  echo more > "$TEST_DIR/docs/later.md"
  (cd "$TEST_DIR" && git add docs/later.md && git commit -q -m "a later push") >/dev/null 2>&1
  OUT="$("${check[@]}" --pr 997 2>&1)" && CODE=0 || CODE=$?
  [[ "$CODE" -eq 5 ]] || log_fail "TEST-3381: a stale record must still be denied (exit 5), got $CODE: $OUT"
  log_pass "TEST-3381: a missing record is allowed and named as missing; records keep their verdicts"
}

test_3382_ci_job_claims_only_what_was_found() {  # Spec-AC-05
  log_info "Test: the sweep-check step of docs-numbering.yml prints a true text for each verdict and always exits 0 (TEST-3382)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  mk
  mk_git_lane_fixture "$TEST_DIR" 1 direct >/dev/null
  mkdir -p "$TEST_DIR/.aai"
  cp -R "$PROJECT_ROOT/.aai/scripts" "$TEST_DIR/.aai/scripts"
  # The job passes no spec: the gate finds it through STATE.
  printf 'current_focus:\n  spec_path: docs/specs/SPEC-DRAFT-fx.md\n' >> "$TEST_DIR/docs/ai/STATE.yaml"
  sweep_record 997 --lane fast --reviewer-bots none --threads-seen 0 --outcome skipped_fast_lane
  sweep_record 996 --lane heavy --reviewer-bots expected --threads-seen 2 --outcome swept
  # The run block of the step, with the PR number left as a word to replace.
  node -e '
    const fs = require("fs");
    const lines = fs.readFileSync(process.argv[1], "utf8").split(/\r?\n/);
    const at = lines.findIndex((l) => l.includes("- name:") && l.includes("lane-gate.mjs --sweep-check"));
    const run = lines.findIndex((l, i) => i > at && /^\s+run: \|$/.test(l));
    if (at < 0 || run < 0) { console.error("the sweep-check step was not found"); process.exit(1); }
    const pad = lines[run].search(/\S/) + 2;
    const body = [];
    for (let i = run + 1; i < lines.length && (lines[i].trim() === "" || lines[i].search(/\S/) >= pad); i += 1) body.push(lines[i].slice(pad));
    const text = body.join("\n").replaceAll("${{ github.event.pull_request.number }}", "PRNUM");
    if (text.includes("${{")) { console.error("the step holds an expression this test does not know"); process.exit(1); }
    fs.writeFileSync(process.argv[2], text + "\n");
  ' "$PROJECT_ROOT/.github/workflows/docs-numbering.yml" "$TEST_DIR/step.tpl" || log_fail "TEST-3382: the step could not be read"
  local arm pr want
  for arm in none good refused broken; do
    case "$arm" in
      none) pr=999; want="no pr_sweep record for this PR" ;;
      good) pr=997; want="consistent pr_sweep record found" ;;
      refused) pr=996; want="::warning::Spec-AC-34 sweep-check: the pr_sweep record of this PR was refused" ;;
      broken) pr=997; want="::warning::Spec-AC-34 sweep-check: no verdict" ;;
    esac
    if [[ "$arm" == broken ]]; then
      # An unreadable ledger: lane-gate fails open without a verdict line.
      mv "$TEST_DIR/docs/ai/EVENTS.jsonl" "$TEST_DIR/events.bak"
      mkdir "$TEST_DIR/docs/ai/EVENTS.jsonl"
    fi
    sed "s/PRNUM/$pr/" "$TEST_DIR/step.tpl" > "$TEST_DIR/step.sh"
    CODE=0; (cd "$TEST_DIR" && bash -e step.sh) > "$TEST_DIR/step.log" 2>&1 || CODE=$?
    OUT="$(cat "$TEST_DIR/step.log")"
    [[ "$CODE" -eq 0 ]] || log_fail "TEST-3382: ($arm) the step must exit 0, got $CODE: $OUT"
    assert_payload_contains "$OUT" "$want" "TEST-3382: ($arm) want \"$want\", got: $OUT"
    [[ "$arm" == good ]] || assert_payload_not_contains "$OUT" "consistent pr_sweep record found" \
      "TEST-3382: ($arm) there is no consistent record: $OUT"
  done
  log_pass "TEST-3382: the CI step claims a consistent record only when there is one"
}

main() {
  echo "Testing $TEST_NAME (lightweight-e2e-lane / spec-lightweight-e2e-lane)"
  check_deps
  test_001_all_true_fast
  test_002_ceremony_l2_heavy
  test_003_ceremony_absent_heavy
  test_004_strategy_tdd_heavy
  test_005_strategy_absent_heavy
  test_006_protected_l3_heavy
  test_007_unmapped_heavy
  test_008_too_many_files_heavy
  test_009_two_test_files_heavy
  test_010_two_scripts_heavy
  test_011_mapped_but_unclassified_heavy
  test_012_missing_spec_heavy
  test_013_auditable_predicate_lines
  test_014_always_exit_zero
  test_015_ceremony_l0_fast
  test_016_empty_diff_fast
  test_017_docs_only_close_diff_never_full
  test_018_skill_pr_fast_lane_contract
  test_019_rename_blindness
  test_020_prose_cap
  test_021_core_script_heavy
  test_022_missing_protected_config_heavy
  test_023_intake_ceremony_fallback
  test_024_spec_wins_over_intake
  test_598_sweep_check_recovers_diff_without_flags
  test_599_sweep_check_denies_stale_head
  test_600_sweep_check_allows_telemetry_only_delta
  test_601_sweep_check_denies_rewritten_ledger
  test_602_sweep_check_allows_index_md_regen_only
  test_603_sweep_check_denies_index_md_content_change
  test_604_sweep_check_degrades_missing_head_sha
  test_605_sweep_check_allows_index_md_date_rollover
  test_3381_sweep_check_says_it_looked_nothing_up
  test_3382_ci_job_claims_only_what_was_found
  test_192_stale_untested_leftover_heavy
  test_6690_existing_commit_qualifies
  test_6691_existing_commit_names_failing_predicate
  test_6692_existing_commit_errors_never_qualify
  test_6693_justification_satisfies_close_gate
  test_6694_lane_names_level_source
  test_6695_lane_decision_recorded
  test_6696_skill_pr_existing_commit_path
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then
    check_deps
    "$1"
  else
    main
  fi
fi
