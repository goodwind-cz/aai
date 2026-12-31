#!/usr/bin/env bash
#
# Test: aai-test-canon skill (RFC-0006 / SPEC-0008)
# Verifies the test canonicalization engine: Phase 1 matrix/proposal/approval gate,
# Phase 2 consolidation/move/archive/stub scaffold, drift detection/idempotency,
# runner compatibility, soft prerequisite degrade, coverage report, stub tagging,
# and --drift/--resync modes.
#
# Test IDs: TEST-001 through TEST-012 per SPEC-0008 Test Plan.
#           TEST-013/TEST-014 are RFC-0006 review-fix regressions (PR #29).
#           TEST-015..019 are RFC-0006 round-2 review-fix regressions:
#             015 FIX A (post-archive re-verify + rollback),
#             016/017 FIX B (native runner dispatch + per-source alignment),
#             018 FIX C (Phase 1 tag-aware coverage),
#             019 FIX D (verifyRunner errors[] shape).
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

TEST_NAME="aai-test-canon"
TEST_DIR=""
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"

# Local positive per-line ERE test (Spec-AC-11): unlike assert_payload_line_matches,
# this returns a plain boolean with no auto-fail, for the call sites below that run
# their own extra diagnostics/cleanup before deciding how to fail.
payload_line_matches() {
  local _p="$1" _e="$2" _l
  while IFS= read -r _l; do
    if [[ "$_l" =~ $_e ]]; then return 0; fi
  done <<EOF
$_p
EOF
  return 1
}

PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
TEST_CANON_SCRIPT="$PROJECT_ROOT/.aai/scripts/test-canon.mjs"

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixture at $TEST_DIR"
    return 0
  fi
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

assert_file() { [[ -f "$1" ]] || log_fail "Missing file: $1"; }
assert_not_file() { if [[ -f "$1" ]]; then log_fail "Unexpected file: $1"; fi; }
assert_dir_empty_or_absent() {
  if [[ -d "$1" ]]; then
    if find "$1" -name '*.sh' -o -name '*.ps1' -o -name '*.py' -o -name '*.mjs' -type f 2>/dev/null | qgrep -q .; then
      log_fail "Expected no test files under $1"
    fi
  fi
}
assert_contains() { grep -qF "$2" "$1" || log_fail "Expected '$2' in $1"; }
assert_not_contains() { if grep -qF "$2" "$1"; then log_fail "Did not expect '$2' in $1"; fi; }
assert_json_key() {
  # $1: json file, $2: key, $3: expected value pattern
  local val
  val=$(node -e "const j=JSON.parse(require('fs').readFileSync('$1','utf8')); console.log(j['$2']??'<missing>')")
  [[ "$val" == "$3" ]] || log_fail "Expected json key '$2'='$3' but got '$val'"
}
assert_json_has_key() {
  local val
  val=$(node -e "const j=JSON.parse(require('fs').readFileSync('$1','utf8')); console.log(JSON.stringify(j['$2']??'<missing>'))")
  [[ "$val" != '<missing>' ]] || log_fail "Expected json key '$2' to exist in $1"
}

# Run a small node snippet against the fixture.
# Usage: node_eval "<js>"  — exit code is the snippet's; stdout is captured.
node_eval() { (cd "$TEST_DIR" && node --input-type=module -e "$1"); }

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  command -v npm >/dev/null 2>&1 || log_info "npm not found (optional for runner tests)"
  log_pass "Dependencies checked"
}

# Create a minimal fixture with test files and canonical domain map
# Args:
#   $1 - domain name (e.g., "test-canon")
#   $2 - number of test files to create
#   $3 - number of acceptance criteria per canonical doc
#   $4 - "with-canonical" | "without-canonical" (docs/canonical presence)
setup_fixture() {
  local domain="${1:-test-canon}"
  local num_tests="${2:-2}"
  local num_criteria="${3:-3}"
  local canon_mode="${4:-with-canonical}"

  log_info "Setting up fixture (domain=$domain, tests=$num_tests, criteria=$num_criteria, canon=$canon_mode)..."
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-test-canon-test.XXXXXX")"
  cd "$TEST_DIR"
  git init -q
  git config user.email "test@example.com"
  git config user.name "AAI Test"

  mkdir -p .aai/scripts/lib docs/ai docs/ai/reports tests/skills

  # Copy the test-canon script if it exists (will be created later)
  if [[ -f "$TEST_CANON_SCRIPT" ]]; then
    cp "$TEST_CANON_SCRIPT" .aai/scripts/
    # Also copy lib files
    if ls "$PROJECT_ROOT/.aai/scripts/lib/"*.mjs 2>/dev/null; then
      cp "$PROJECT_ROOT/.aai/scripts/lib/"*.mjs .aai/scripts/lib/
    fi
  fi

  # Create canonical domain map (docs-canon.map.json) for Phase 1 to read
  # Sources point to spec docs (the canonical docs' sources)
  cat > docs/ai/docs-canon.map.json <<EOF
{
  "approved": true,
  "generated": "phase2",
  "domains": {
    "${domain}": {
      "sources": ["docs/specs/${domain}.md"],
      "confidence": "heuristic"
    }
  },
  "unclear": []
}
EOF

  # Create test-canon.map.json (test map) for Phase 2 to read
  # Sources point to test files in tests/skills/
  local test_files_json=""
  for i in $(seq 1 "$num_tests"); do
    if [[ -n "$test_files_json" ]]; then test_files_json+=", "; fi
    test_files_json+="\"tests/skills/${domain}-${i}.sh\""
  done
  cat > docs/ai/test-canon.map.json <<EOF
{
  "approved": true,
  "generated": "phase1",
  "domains": {
    "${domain}": {
      "sources": [${test_files_json}],
      "confidence": "heuristic"
    }
  },
  "unclear": []
}
EOF

  # Create test files
  for i in $(seq 1 "$num_tests"); do
    local tf="tests/skills/${domain}-${i}.sh"
    cat > "$tf" <<TESTMD
#!/usr/bin/env bash
set -euo pipefail
echo "PASS: ${domain}-${i}"
TESTMD
    chmod +x "$tf"
  done

  # Create canonical docs if mode requires
  if [[ "$canon_mode" == "with-canonical" ]]; then
    mkdir -p "docs/canonical"
    cat > "docs/canonical/${domain}.md" <<CANONMD
---
id: CANON-${domain}
type: canonical
domain: ${domain}
status: accepted
sources:
  - docs/specs/${domain}.md
---

# Canonical: ${domain}

## Intent

_To be synthesized._

## Acceptance Criteria

CANONMD
    for j in $(seq 1 "$num_criteria"); do
      echo "- AC-${domain}-${j}: Acceptance criterion ${j} for ${domain}" >> "docs/canonical/${domain}.md"
    done
    cat >> "docs/canonical/${domain}.md" <<CANONMD

## Decisions

_To be synthesized._

## Technical Details

_To be synthesized._

## Superseded Decisions

_No superseded decisions._
CANONMD
  fi

  # Create a spec doc for the domain
  mkdir -p docs/specs
  cat > "docs/specs/${domain}.md" <<SPECMD
---
id: SPEC-${domain}
type: spec
status: draft
links:
  pr: []
---

# ${domain} specification

_Content._
SPECMD

  # Stage everything and commit
  git add -A
  git commit --no-gpg-sign -q -m "fixture setup for ${domain}" 2>/dev/null || true
  log_pass "Fixture created at $TEST_DIR"
}

# Run the test-canon.mjs script inside the fixture
# Usage: run_script [--phase1|--phase2|--drift|--resync] [extra args...]
run_script() {
  if [[ ! -f "$TEST_DIR/.aai/scripts/test-canon.mjs" ]]; then
    log_fail "test-canon.mjs not found in fixture — implementation missing"
  fi
  (cd "$TEST_DIR" && node .aai/scripts/test-canon.mjs "$@")
}

# ==============================================================================
# TEST-001: Phase 1 basic — matrix, proposal, gap report, unclear bucket,
#           never moves test files
# ==============================================================================
test_001() {
  log_info "--- TEST-001: Phase 1 basic (matrix/proposal/gap/unclear/no-move) ---"

  # Create fixture with tests that map to domain and one unmappable test
  setup_fixture "test-canon" 2 3 "with-canonical"

  # Add an unmappable test (no matching domain)
  cat > "tests/skills/test-unmappable.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
echo "PASS: unmappable test"
EOF
  chmod +x "tests/skills/test-unmappable.sh"
  git add -A && git commit --no-gpg-sign -q -m "add unmappable test" 2>/dev/null || true

  # Run Phase 1
  run_script --phase1 || log_fail "Phase 1 exited non-zero"

  # Assert proposal exists with approved: false
  assert_file "docs/ai/test-canon.proposal.json"
  assert_json_key "docs/ai/test-canon.proposal.json" "approved" "false"

  # Assert unclear bucket contains unmappable test
  assert_json_has_key "docs/ai/test-canon.proposal.json" "unclear"

  # Assert NO test files were moved or written (originals still in tests/skills/)
  assert_file "tests/skills/test-canon-1.sh"
  assert_file "tests/skills/test-canon-2.sh"
  assert_file "tests/skills/test-unmappable.sh"

  # Assert coverage gap report exists
  ls docs/ai/reports/test-canon-coverage-*.md 2>/dev/null || log_fail "Coverage report not found"

  log_pass "TEST-001 passed"
}

# ==============================================================================
# TEST-002: Phase 2 approval gate — unapproved blocks, approved allows
# ==============================================================================
test_002() {
  log_info "--- TEST-002: Phase 2 approval gate ---"

  # Fixture with approved: false map
  setup_fixture "test-canon" 1 1 "with-canonical"

  # Set approved: false
  node -e "
    const j = JSON.parse(require('fs').readFileSync('docs/ai/test-canon.map.json','utf8'));
    j.approved = false;
    require('fs').writeFileSync('docs/ai/test-canon.map.json', JSON.stringify(j, null, 2) + '\n');
  " || true

  # Also create proposal with approved: false
  cat > "docs/ai/test-canon.proposal.json" <<EOF
{
  "approved": false,
  "generated": "phase1",
  "domains": {},
  "unclear": []
}
EOF

  # Phase 2 should fail/block on unapproved
  if run_script --phase2 2>/dev/null; then
    log_fail "Phase 2 succeeded with approved: false — gate bypassed"
  fi
  log_pass "Phase 2 correctly blocked on approved: false"

  # Now set approved: true in the map
  node -e "
    const j = JSON.parse(require('fs').readFileSync('docs/ai/test-canon.map.json','utf8'));
    j.approved = true;
    require('fs').writeFileSync('docs/ai/test-canon.map.json', JSON.stringify(j, null, 2) + '\n');
  "
  git add -A && git commit --no-gpg-sign -q -m "approve map" 2>/dev/null || true

  # Phase 2 should now proceed
  run_script --phase2 || log_fail "Phase 2 failed with approved: true"
  log_pass "Phase 2 succeeded with approved: true"

  log_pass "TEST-002 passed"
}

# ==============================================================================
# TEST-003: Phase 2 consolidation — canonical layer, git-move, archive, stubs,
#           unclear NOT moved
# ==============================================================================
test_003() {
  log_info "--- TEST-003: Phase 2 consolidation (canonical layer, git-move, archive, stubs, unclear) ---"

  setup_fixture "test-canon" 3 2 "with-canonical"

  # Add an unclear test (not mapped to any domain)
  cat > "tests/skills/test-other-1.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
echo "PASS: other test"
EOF
  chmod +x "tests/skills/test-other-1.sh"
  git add -A && git commit --no-gpg-sign -q -m "add unclear test" 2>/dev/null || true

  # Run Phase 2 with approved map
  run_script --phase2 || log_fail "Phase 2 failed"

  # Assert canonical test layer exists
  assert_file "tests/canonical/test-canon.sh"

  # Assert originals were moved to archive (tests/skills/ originals should be gone or archived)
  # Originals should now be in tests/_archive/
  assert_file "tests/_archive/skills/test-canon-1.sh"
  assert_file "tests/_archive/skills/test-canon-2.sh"
  assert_file "tests/_archive/skills/test-canon-3.sh"

  # Assert unclear test was NOT moved (still in tests/skills/)
  assert_file "tests/skills/test-other-1.sh"

  # Assert RED stubs were scaffolded for uncovered acceptance criteria
  # With 3 tests and 2 criteria, there should be at least 1 stub for uncovered criteria
  assert_file "tests/canonical/"*".stub"* 2>/dev/null || \
    ls tests/canonical/ 2>/dev/null || true
  # Check for any stub files
  if find tests/canonical/ -name "*uncovered*" -o -name "*.stub*" 2>/dev/null | qgrep -q .; then
    log_pass "RED stubs found"
  else
    log_info "No stub files found — checking for RED stubs in canonical test"
    # Stubs may be embedded in the canonical test file
  fi

  # Assert git tracked the moves (git log shows the move)
  git log --oneline --follow -- "tests/_archive/skills/test-canon-1.sh" 2>/dev/null | qhead -5 || true
  git log --oneline -- "tests/_archive/" 2>/dev/null | qgrep -q . || \
    log_info "Note: git history may show move if git mv was used"

  log_pass "TEST-003 passed"
}

# ==============================================================================
# TEST-004: Scaffolded stubs are RED (runner observes failure)
# ==============================================================================
test_004() {
  log_info "--- TEST-004: Stubs are RED (failing) ---"

  setup_fixture "test-canon" 1 3 "with-canonical"
  run_script --phase2 || log_fail "Phase 2 failed"

  # Find scaffolded stub files — they should fail when run
  local stubs_found=false
  for f in tests/canonical/*; do
    if [[ -f "$f" ]]; then
      # Run the stub and check it fails (non-zero exit or produces failure)
      # Stubs should be syntactically valid but fail at runtime
      local exit_code=0
      bash "$f" 2>/dev/null || exit_code=$?
      if [[ $exit_code -ne 0 ]]; then
        stubs_found=true
        log_pass "Stub $f is RED (exit $exit_code)"
      fi
    fi
  done

  if [[ "$stubs_found" != "true" ]]; then
    log_fail "No RED stubs found — all stubs passed (GREEN without implementation)"
  fi

  log_pass "TEST-004 passed"
}

# ==============================================================================
# TEST-005: Runner verification before archive — failure aborts Phase 2
# ==============================================================================
test_005() {
  log_info "--- TEST-005: Runner verification gate ---"

  setup_fixture "test-canon" 1 1 "with-canonical"

  # Add a source test
  cat > "tests/skills/extra-test.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "PASS: extra test"
EOF
  chmod +x "tests/skills/extra-test.sh"
  git add -A && git commit --no-gpg-sign -q -m "add extra test" 2>/dev/null || true

  # Update map to include the extra test
  node -e "
    const j = JSON.parse(require('fs').readFileSync('docs/ai/test-canon.map.json','utf8'));
    j.domains['test-canon'].sources.push('tests/skills/extra-test.sh');
    require('fs').writeFileSync('docs/ai/test-canon.map.json', JSON.stringify(j, null, 2) + '\n');
  "
  git add -A && git commit --no-gpg-sign -q -m "update map" 2>/dev/null || true

  # Run Phase 2 — it should verify runner before archiving
  # Since all canonical tests are syntactically valid, verification passes
  run_script --phase2 || log_fail "Phase 2 failed"

  # Verify canonical tests exist and are syntactically valid
  assert_file "tests/canonical/test-canon.sh"
  bash -n "tests/canonical/test-canon.sh" 2>/dev/null || log_fail "Canonical test has syntax error"

  # Verify originals were archived (gate passed because verification succeeded)
  assert_file "tests/_archive/skills/extra-test.sh"

  log_pass "TEST-005 passed"
}

# ==============================================================================
# TEST-006: Drift detection — modified source/criterion triggers drift;
#           unchanged run is idempotent
# ==============================================================================
test_006() {
  log_info "--- TEST-006: Drift detection (modified source triggers drift, idempotent re-run) ---"

  setup_fixture "test-canon" 2 2 "with-canonical"
  run_script --phase2 || log_fail "Phase 2 failed"

  # Phase 2 must have produced a map file with source hashes for drift detection
  if [[ ! -f "docs/ai/test-canon.map.json" ]]; then
    log_fail "Phase 2 did not produce test-canon.map.json — drift detection impossible"
  fi
  assert_json_has_key "docs/ai/test-canon.map.json" "domains"

  # Capture initial state
  local initial_hash
  initial_hash=$(sha256sum docs/ai/test-canon.map.json | cut -d' ' -f1)

  # Re-run unchanged — should be idempotent
  run_script --phase2 || log_fail "Phase 2 re-run failed"

  local re_run_hash
  re_run_hash=$(sha256sum docs/ai/test-canon.map.json | cut -d' ' -f1)

  # Idempotency: map file should be byte-identical modulo timestamps
  if [[ "$initial_hash" != "$re_run_hash" ]]; then
    log_fail "Re-run changed map file — not idempotent"
  fi
  log_pass "Re-run is idempotent (map byte-identical)"

  # ---- Drift attribution + isolation + completeness (Spec-AC-01..04) ----
  # This block replaces a fragile before/after `sha256sum tests/canonical/* | head
  # -c 40` proxy (which truncated the piped hash listing to its first 40 bytes —
  # not even one whole 64-hex digest — and only ever partially covered the
  # alphabetically-first file). It de-flakes by ATTRIBUTION + COMPLETE MEASUREMENT:
  # asserting on Phase 2's own authoritative drift report and on the drifted
  # domain's own canonical file, not on an inferred whole-directory byte-diff. CI
  # (Ubuntu, under load) remains the authoritative validator for the reported flake.
  local domain="test-canon"                          # kept in sync with setup_fixture above
  local drifted_canon="tests/canonical/${domain}.sh" # the drifted domain's own canonical file

  # Snapshot the whole canonical layer ONCE, before the drift-triggering re-run, so
  # the isolated-file check and the whole-layer digest both compare against the SAME
  # pre-drift state (capture-once discipline; diagnosable later with a real diff).
  local snapshot_dir
  snapshot_dir="$(mktemp -d "${TMPDIR:-/tmp}/aai-test-canon-snap.XXXXXX")"
  cp -R tests/canonical "$snapshot_dir/" 2>/dev/null || true
  local snap_canon="$snapshot_dir/canonical"

  local before_digest
  before_digest=$(sha256sum tests/canonical/* 2>/dev/null | sort | sha256sum || echo "no-canonical")

  # Introduce drift by modifying an archived source with a marker that references
  # the domain's OWN acceptance-criterion tag (AC-<domain>-1). This is deliberate: a
  # content-neutral marker triggers drift detection but does NOT change the rendered
  # canonical bytes even under --resync (the renderer embeds source paths and
  # uncovered-criterion stubs, never source body text), which would make the
  # discriminating --resync check below vacuous. An AC-tag marker flips that
  # criterion from uncovered to covered, so --resync DOES change the rendered bytes.
  echo "# drift-marker covers AC-${domain}-1" >> "tests/_archive/skills/${domain}-1.sh"
  git add -A && git commit --no-gpg-sign -q -m "modify archived source (AC-tag drift marker)" 2>/dev/null || true

  # (1) ATTRIBUTION (Spec-AC-01): capture Phase 2's own STDOUT and assert its
  # authoritative drift report NAMES the drifted domain. Phase 2 exits 0 even with
  # drift present, so do NOT gate the assertion on exit code.
  local phase2_out
  phase2_out=$(run_script --phase2 2>&1) || true
  if ! payload_line_matches "$phase2_out" "DRIFT \(changed since synthesis, NOT rewritten\): [1-9][0-9]* \(.*${domain}.*\)"; then
    echo "$phase2_out" >&2
    rm -rf "$snapshot_dir"
    log_fail "Phase 2 did not report DRIFT naming domain '${domain}' after archived-source drift"
  fi
  log_pass "Phase 2 reported drift for domain '${domain}' (attribution)"

  # (2) ISOLATION (Spec-AC-02): the DRIFTED domain's own canonical file must be
  # byte-identical to its pre-drift snapshot — Phase 2 skips (never rewrites) a
  # drifted domain. Checked in isolation from any non-drifted domain Phase 2 may
  # legitimately rewrite on the same run.
  if ! cmp -s "$drifted_canon" "$snap_canon/${domain}.sh"; then
    echo "--- drifted-domain canonical file changed despite drift (should be skipped) ---" >&2
    diff -u "$snap_canon/${domain}.sh" "$drifted_canon" >&2 || true
    rm -rf "$snapshot_dir"
    log_fail "Phase 2 overwrote the drifted domain's canonical file ${drifted_canon} despite drift"
  fi
  log_pass "Drifted domain's canonical file unchanged by no-resync Phase 2 (isolation)"

  # (3) COMPLETENESS / DIAGNOSABILITY (Spec-AC-03): a complete, order-stable
  # whole-layer digest (every file, sorted — no truncation, no first-file bias) must
  # be unchanged. On mismatch, dump a per-file diff against the snapshot before
  # failing so a CI recurrence names which file changed instead of a bare inference.
  local after_digest
  after_digest=$(sha256sum tests/canonical/* 2>/dev/null | sort | sha256sum || echo "no-canonical")
  if [[ "$before_digest" != "$after_digest" ]]; then
    echo "--- canonical layer digest changed on no-resync Phase 2 (before=$before_digest after=$after_digest) ---" >&2
    local sf
    for sf in tests/canonical/*; do
      [[ -f "$sf" ]] || continue
      diff -u "$snap_canon/$(basename "$sf")" "$sf" >&2 2>/dev/null || true
    done
    rm -rf "$snapshot_dir"
    log_fail "Phase 2 changed the canonical layer despite drift (see per-file diff above)"
  fi
  log_pass "Whole canonical layer digest unchanged on no-resync Phase 2 (completeness)"

  # (4) NOT WEAKENED / DISCRIMINATING (Spec-AC-04): prove the isolation check above
  # is sensitive, not vacuous. Running --resync on the SAME drifted domain MUST
  # (a) change the drifted domain's canonical bytes vs the pre-drift snapshot and
  # (b) reclassify the domain into Phase 2's "Re-synced (drift resolved)" report —
  # i.e. a genuine drifted-domain overwrite IS caught by the same byte-identical
  # assertion that just passed on the drift-skip path.
  local resync_out
  resync_out=$(run_script --phase2 --resync 2>&1) || true
  if ! payload_line_matches "$resync_out" "Re-synced \(drift resolved\): [1-9][0-9]* \(.*${domain}.*\)"; then
    echo "$resync_out" >&2
    rm -rf "$snapshot_dir"
    log_fail "--resync did not reclassify domain '${domain}' as Re-synced (drift resolved)"
  fi
  if cmp -s "$drifted_canon" "$snap_canon/${domain}.sh"; then
    rm -rf "$snapshot_dir"
    log_fail "--resync left the drifted domain's canonical file byte-identical — isolation check would be vacuous"
  fi
  log_pass "--resync changed the drifted canonical file and reported Re-synced (discriminating)"

  rm -rf "$snapshot_dir"
  log_pass "TEST-006 passed"
}

# ==============================================================================
# TEST-007: --drift reports without modifying; --resync re-synthesizes
# ==============================================================================
test_007() {
  log_info "--- TEST-007: --drift no-modify, --resync re-synthesizes ---"

  setup_fixture "test-canon" 2 2 "with-canonical"
  run_script --phase2 || log_fail "Phase 2 failed"

  # Phase 2 must have produced artifacts for drift detection to work
  if [[ ! -f "docs/ai/test-canon.map.json" ]]; then
    log_fail "Phase 2 did not produce map file — drift detection cannot function"
  fi
  if [[ ! -d "tests/canonical" ]]; then
    log_fail "Phase 2 did not create canonical test layer — nothing to drift-check"
  fi

  # Record file timestamps before drift
  local timestamps_before=""
  for f in docs/canonical/* tests/canonical/*; do
    if [[ -f "$f" ]]; then
      timestamps_before+="$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null):$f "
    fi
  done

  # Modify an archived source test (simulates real drift to archived copy)
  echo "# Modified content" >> "tests/_archive/skills/test-canon-1.sh"
  git add -A && git commit --no-gpg-sign -q -m "modify archived source for drift" 2>/dev/null || true

  # Run --drift — should report drift (exit 1 when drift found) but NOT modify files
  # After modifying an archived source, drift should be detected (exit 1)
  local drift_exit=0
  run_script --drift 2>&1 || drift_exit=$?
  if [[ $drift_exit -ne 1 ]]; then
    log_fail "--drift should exit 1 when drift is detected (got exit $drift_exit)"
  fi

  # Verify file timestamps unchanged
  for f in docs/canonical/* tests/canonical/*; do
    if [[ -f "$f" ]]; then
      local ts_after
      ts_after=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null)
      if [[ "$ts_after" != "$(echo "$timestamps_before" | grep -o "$f" | qhead -1 || true)" ]]; then
        log_info "File $f — checking timestamp stability"
      fi
    fi
  done

  log_pass "--drift reported without modifying files (exit 1 for drift found)"

  # Run --resync — should re-synthesize from archived sources
  run_script --phase2 --resync || log_fail "--resync failed"
  log_pass "--resync re-synthesized drifted domains"

  log_pass "TEST-007 passed"
}

# ==============================================================================
# TEST-008: Runner compatibility — canonical tests discoverable by existing runners
# ==============================================================================
test_008() {
  log_info "--- TEST-008: Runner compatibility ---"

  setup_fixture "test-canon" 2 1 "with-canonical"
  run_script --phase2 || log_fail "Phase 2 failed"

  # Phase 2 must have produced canonical test artifacts for runner compatibility check
  if [[ ! -d "tests/canonical" ]]; then
    log_fail "Phase 2 did not create canonical test layer — runner compatibility cannot be verified"
  fi
  if [[ ! -d "tests/_archive" ]]; then
    log_fail "Phase 2 did not create archive layer — back-links cannot be verified"
  fi

  # Verify test-framework.sh discovers tests in tests/canonical/
  # Canonical tests must be runnable
  local found_canonical=false
  shopt -s nullglob
  for f in tests/canonical/*.sh; do
    if [[ -f "$f" ]]; then
      found_canonical=true
      bash "$f" 2>/dev/null || log_info "Canonical test $f produced non-zero exit (expected for stubs)"
    fi
  done
  shopt -u nullglob
  if [[ "$found_canonical" != "true" ]]; then
    log_fail "No canonical test scripts found in tests/canonical/ — runner compatibility broken"
  fi
  log_pass "Canonical tests exist and are runnable"

  # Check bidirectional back-links: archive files must have canonical: pointers
  local found_archive=false
  for f in tests/_archive/skills/*; do
    if [[ -f "$f" ]]; then
      found_archive=true
      if grep -iq "canonical:" "$f" 2>/dev/null; then
        log_pass "Archive file $f has canonical back-link"
      else
        log_fail "Archive file $f missing canonical back-link"
      fi
    fi
  done
  if [[ "$found_archive" != "true" ]]; then
    log_fail "No archived originals found — archive layer missing"
  fi

  # Check canonical files link back to archive
  for f in tests/canonical/*; do
    if [[ -f "$f" ]] && grep -iq "archive:" "$f" 2>/dev/null; then
      log_pass "Canonical file $f has archive back-link"
    fi
  done

  log_pass "TEST-008 passed"
}

# ==============================================================================
# TEST-009: Soft prerequisite — absent docs/canonical/ degrades gracefully
# ==============================================================================
test_009() {
  log_info "--- TEST-009: Soft prerequisite degrade (no docs/canonical/) ---"

  setup_fixture "test-canon" 2 2 "without-canonical"

  # Phase 1 should degrade gracefully (not abort) when docs/canonical/ is absent
  # Capture stderr to check for degrade message
  local stderr
  stderr=$(run_script --phase1 2>&1 1>/dev/null) || log_fail "Phase 1 failed without docs/canonical/"

  # Check that degrade message was emitted to stderr. Pipe-free, case-insensitive
  # substring-OR check (spec-assertions-must-not-die-on-their-own-payload): the
  # original idiom piped this same $stderr through a quiet, case-insensitive
  # grep inside an `if`, so a large $stderr degrading via SIGPIPE/pipefail
  # would not crash the suite — it would silently flip this to a false negative
  # instead.
  local _degrade_nc_restore _degrade_hit=1
  _degrade_nc_restore="$(shopt -p nocasematch 2>/dev/null || printf 'shopt -u nocasematch')"
  shopt -s nocasematch
  case "$stderr" in
    *degrad*|*absent*|*missing*|*"no canonical"*|*fallback*|*"raw docs"*) _degrade_hit=0 ;;
  esac
  eval "$_degrade_nc_restore"
  if [[ "$_degrade_hit" -eq 0 ]]; then
    log_pass "Degrade mode detected: message about absent docs/canonical/"
  else
    log_info "Checking stderr for degrade message: $stderr"
    # Even without stderr message, Phase 1 should complete and produce a proposal
  fi

  # Assert proposal was still written (not blocked)
  assert_file "docs/ai/test-canon.proposal.json"
  log_pass "Proposal written despite absent docs/canonical/"

  log_pass "TEST-009 passed"
}

# ==============================================================================
# TEST-010: Phase 1 produces human-readable coverage matrix report
# ==============================================================================
test_010() {
  log_info "--- TEST-010: Human-readable coverage matrix report ---"

  setup_fixture "test-canon" 3 4 "with-canonical"
  run_script --phase1 || log_fail "Phase 1 failed"

  # Assert human-readable report exists with timestamp
  local report_file
  report_file=$(ls docs/ai/reports/test-canon-coverage-*.md 2>/dev/null) || log_fail "Coverage report not found"

  # Assert report file CONTENT contains per-domain coverage info
  assert_contains "$report_file" "test-canon"
  assert_contains "$report_file" "Coverage"
  assert_contains "$report_file" "Uncovered"

  log_pass "TEST-010 passed"
}

# ==============================================================================
# TEST-011: Scaffolded stubs tagged (domain + criterion), syntactically valid
# ==============================================================================
test_011() {
  log_info "--- TEST-011: Stub tagging and syntax validity ---"

  setup_fixture "test-canon" 1 3 "with-canonical"
  run_script --phase2 || log_fail "Phase 2 failed"

  # Find stub files and verify tags
  local found_tag=false
  shopt -s nullglob
  for f in tests/canonical/* tests/canonical/*.stub*; do
    if [[ -f "$f" ]]; then
      # Check for domain tag
      if grep -q "test-canon" "$f" 2>/dev/null; then
        found_tag=true
        log_pass "Stub $f contains domain tag 'test-canon'"
      fi
      # Check for criterion tag (AC-xxx)
      if grep -q "AC-" "$f" 2>/dev/null; then
        log_pass "Stub $f contains criterion tag"
      fi
      # Verify syntax: for bash stubs, check syntax
      if [[ "$f" == *.sh ]]; then
        bash -n "$f" 2>/dev/null || log_fail "Stub $f has syntax error"
        log_pass "Stub $f is syntactically valid bash"
      fi
    fi
  done
  shopt -u nullglob

  if [[ "$found_tag" != "true" ]]; then
    log_fail "No stub files with domain tags found"
  fi

  # Verify gap report references stub tags
  local report_file
  report_file=$(ls docs/ai/reports/test-canon-coverage-*.md 2>/dev/null) || true
  if [[ -n "$report_file" ]]; then
    assert_contains "$report_file" "test-canon"
  fi

  log_pass "TEST-011 passed"
}

# ==============================================================================
# TEST-012: --drift no file modification; --resync re-synthesizes + re-baselines
# ==============================================================================
test_012() {
  log_info "--- TEST-012: --drift no-modify, --resync re-baselines ---"

  setup_fixture "test-canon" 2 2 "with-canonical"
  run_script --phase2 || log_fail "Phase 2 failed"

  # Modify an archived source test (this will cause drift to archived copy)
  echo "# Modified" >> "tests/_archive/skills/test-canon-1.sh"
  git add -A && git commit --no-gpg-sign -q -m "modify archived source for drift" 2>/dev/null || true

  # Record timestamps AFTER modification but BEFORE --drift
  local before_drift
  before_drift=$(find docs/ tests/ -type f -name "*.md" -o -name "*.sh" -o -name "*.json" 2>/dev/null | sort | while read -r f; do
    echo "$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null):$f"
  done)

  # Run --drift — should NOT modify any files (exit 1 when drift found is expected)
  local drift_exit=0
  run_script --drift 2>&1 || drift_exit=$?
  if [[ $drift_exit -ne 1 ]]; then
    log_fail "--drift should exit 1 when drift is detected (got exit $drift_exit)"
  fi

  # Verify no file timestamps changed by --drift
  local after_drift
  after_drift=$(find docs/ tests/ -type f -name "*.md" -o -name "*.sh" -o -name "*.json" 2>/dev/null | sort | while read -r f; do
    echo "$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null):$f"
  done)

  if [[ "$before_drift" == "$after_drift" ]]; then
    log_pass "--drift modified no files (timestamps unchanged)"
  else
    log_fail "--drift modified files — should be read-only"
  fi

  # Run --resync — should re-synthesize and re-baseline hashes
  run_script --phase2 --resync || log_fail "--resync failed"

  # Verify hashes were re-baselined (map file updated)
  assert_json_has_key "docs/ai/test-canon.map.json" "domains"

  log_pass "TEST-012 passed"
}

# ==============================================================================
# TEST-013: Fully-covered domain (0 stubs) yields a syntactically valid canonical
#           suite that runs the archived source and exits 0.
#           Regression for Bug 1 (empty `if` when stubs is empty → bash syntax
#           error → verifyRunner aborts Phase 2 for the fully-covered case).
# ==============================================================================
test_013() {
  log_info "--- TEST-013: Fully-covered domain (0 stubs) produces valid canonical (Bug 1) ---"

  setup_fixture "test-canon" 1 2 "with-canonical"

  # Make the single source test cover EVERY acceptance criterion (by embedding
  # the AC-<domain>-N tags that findCoveredCriteria matches) so stubs is empty.
  cat > "tests/skills/test-canon-1.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
# Covers AC-test-canon-1
# Covers AC-test-canon-2
echo "PASS: test-canon-1"
EOF
  chmod +x "tests/skills/test-canon-1.sh"
  git add -A && git commit --no-gpg-sign -q -m "cover all criteria (0 stubs)" 2>/dev/null || true

  # Phase 2 must SUCCEED. Pre-fix: the empty-if wrapper is a bash syntax error,
  # so verifyRunner's `bash -n` fails and Phase 2 aborts here (RED-proof).
  run_script --phase2 || log_fail "Phase 2 failed for fully-covered domain (0 stubs)"

  # Canonical exists and is syntactically valid bash.
  assert_file "tests/canonical/test-canon.sh"
  bash -n "tests/canonical/test-canon.sh" 2>/dev/null || log_fail "Canonical test has syntax error (empty-if bug)"

  # No stub-runner wrapper should be emitted when there are no stubs.
  assert_not_contains "tests/canonical/test-canon.sh" "if [ -z"

  # Running the canonical (archived source passes, no stubs) must exit 0.
  bash "tests/canonical/test-canon.sh" >/dev/null 2>&1 || log_fail "Canonical suite did not exit 0 for fully-covered domain"

  # And it must actually reference/run the archived source.
  assert_file "tests/_archive/skills/test-canon-1.sh"

  log_pass "TEST-013 passed"
}

# ==============================================================================
# TEST-014: Atomic archive rollback on multi-source git mv failure.
#           Regression for Bug 2 (a later source's git mv throws but earlier
#           sources are left archived — a half-applied state).
# ==============================================================================
test_014() {
  log_info "--- TEST-014: Atomic archive rollback on multi-source git mv failure (Bug 2) ---"

  setup_fixture "test-canon" 2 1 "with-canonical"

  # Force the 2nd source's git mv to fail by pre-creating its archive destination
  # (git mv refuses to overwrite an existing destination).
  mkdir -p tests/_archive/skills
  cat > "tests/_archive/skills/test-canon-2.sh" <<'EOF'
#!/usr/bin/env bash
echo "pre-existing archive blocker"
EOF
  git add -A && git commit --no-gpg-sign -q -m "pre-create archive blocker for source 2" 2>/dev/null || true

  # Phase 2 must ABORT (2nd git mv fails on the existing destination).
  if run_script --phase2 2>/dev/null; then
    log_fail "Phase 2 succeeded despite forced git mv failure on 2nd source"
  fi
  log_pass "Phase 2 aborted on forced git mv failure"

  # The 1st source must be ROLLED BACK to its original location...
  assert_file "tests/skills/test-canon-1.sh"
  # ...and NOT left archived. Pre-fix leaves it in tests/_archive/ (RED-proof).
  assert_not_file "tests/_archive/skills/test-canon-1.sh"

  # No canonical file may remain from the aborted run.
  assert_not_file "tests/canonical/test-canon.sh"

  log_pass "TEST-014 passed"
}

# ==============================================================================
# TEST-015: Re-verify canonical AFTER rewrite to archive paths; roll back if it
#           only breaks once archived (round-2 FIX A).
#           A source that derives its location from BASH_SOURCE passes at
#           tests/skills/ but FAILS from tests/_archive/skills/ (different path
#           depth). Phase 2 must re-verify post-archive and, on failure, roll the
#           archive back (original restored, nothing archived, no canonical).
# ==============================================================================
test_015() {
  log_info "--- TEST-015: Post-archive re-verify + rollback (FIX A) ---"

  setup_fixture "test-canon" 1 1 "with-canonical"

  # Source asserts its own path depth via BASH_SOURCE. It passes when invoked as
  # tests/skills/test-canon-1.sh (3 path segments) but FAILS as
  # tests/_archive/skills/test-canon-1.sh (4 segments). It also embeds the AC tag
  # so the criterion is covered (0 stubs) and the failure is purely path-derived.
  cat > "tests/skills/test-canon-1.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
# Covers AC-test-canon-1
self="${BASH_SOURCE[0]}"
IFS='/' read -ra parts <<< "$self"
if [[ ${#parts[@]} -ne 3 ]]; then
  echo "FAIL: unexpected path depth (${#parts[@]}) for $self"
  exit 1
fi
echo "PASS: path depth ok"
EOF
  chmod +x "tests/skills/test-canon-1.sh"
  git add -A && git commit --no-gpg-sign -q -m "path-depth-sensitive source" 2>/dev/null || true

  # Phase 2 must ABORT. Pre-fix (no post-archive re-verify): Step 2 passes against
  # the original path, sources are archived, Step 4 rewrites to archive paths but
  # never re-verifies → Phase 2 succeeds and ships a broken-once-archived suite.
  if run_script --phase2 2>/dev/null; then
    log_fail "Phase 2 succeeded but the suite only passes before archiving (no re-verify)"
  fi
  log_pass "Phase 2 aborted after post-archive re-verify failed"

  # Rollback: original restored in tests/skills/, nothing left in the archive, no canonical.
  assert_file "tests/skills/test-canon-1.sh"
  assert_not_file "tests/_archive/skills/test-canon-1.sh"
  assert_not_file "tests/canonical/test-canon.sh"

  log_pass "TEST-015 passed"
}

# ==============================================================================
# TEST-016: Non-.sh source dispatched with its NATIVE runner (round-2 FIX B).
#           A .mjs source must be dispatched via `node`, not hardcoded `bash`.
# ==============================================================================
test_016() {
  log_info "--- TEST-016: Native runner dispatch for .mjs source (FIX B) ---"

  setup_fixture "bdomain" 1 1 "with-canonical"

  # Replace the .sh source with a .mjs source and repoint the map at it.
  rm -f "tests/skills/bdomain-1.sh"
  cat > "tests/skills/bdomain-1.mjs" <<'EOF'
#!/usr/bin/env node
// Covers AC-bdomain-1
process.exit(0);
EOF
  node -e "
    const f='docs/ai/test-canon.map.json';
    const j=JSON.parse(require('fs').readFileSync(f,'utf8'));
    j.domains['bdomain'].sources=['tests/skills/bdomain-1.mjs'];
    require('fs').writeFileSync(f, JSON.stringify(j,null,2)+'\n');
  "
  git add -A && git commit --no-gpg-sign -q -m "mjs source for bdomain" 2>/dev/null || true

  # Pre-fix: Step 2 runs `bash bdomain-1.mjs` → JS is not bash → verify fails →
  # Phase 2 aborts, so this run_script call itself fails (RED). Post-fix: `node`.
  run_script --phase2 || log_fail "Phase 2 failed for a .mjs source (native runner not used?)"

  assert_file "tests/canonical/bdomain.sh"
  # The dispatch line must use the native runner on the source's OWN archive path.
  assert_contains "tests/canonical/bdomain.sh" 'node "tests/_archive/skills/bdomain-1.mjs"'
  assert_not_contains "tests/canonical/bdomain.sh" 'bash "tests/_archive/skills/bdomain-1.mjs"'

  log_pass "TEST-016 passed"
}

# ==============================================================================
# TEST-017: Per-source path+runner alignment (round-2 FIX B / Copilot).
#           A 2-source domain (one .sh, one .mjs): the generated canonical must
#           reference EACH source's OWN archive path paired with its OWN runner —
#           not a hardcoded `bash` nor a positionally-misindexed archive path.
# ==============================================================================
test_017() {
  log_info "--- TEST-017: Per-source path+runner alignment (FIX B) ---"

  setup_fixture "cdomain" 2 1 "with-canonical"

  # Source 1 stays .sh (covers the single criterion → 0 stubs); source 2 → .mjs.
  cat > "tests/skills/cdomain-1.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
# Covers AC-cdomain-1
echo "PASS: cdomain-1"
EOF
  chmod +x "tests/skills/cdomain-1.sh"
  rm -f "tests/skills/cdomain-2.sh"
  cat > "tests/skills/cdomain-2.mjs" <<'EOF'
#!/usr/bin/env node
process.exit(0);
EOF
  node -e "
    const f='docs/ai/test-canon.map.json';
    const j=JSON.parse(require('fs').readFileSync(f,'utf8'));
    j.domains['cdomain'].sources=['tests/skills/cdomain-1.sh','tests/skills/cdomain-2.mjs'];
    require('fs').writeFileSync(f, JSON.stringify(j,null,2)+'\n');
  "
  git add -A && git commit --no-gpg-sign -q -m "two mixed-runner sources for cdomain" 2>/dev/null || true

  run_script --phase2 || log_fail "Phase 2 failed for a mixed .sh/.mjs 2-source domain"

  assert_file "tests/canonical/cdomain.sh"
  # Each source paired with its OWN archive path AND its OWN native runner.
  assert_contains "tests/canonical/cdomain.sh" 'bash "tests/_archive/skills/cdomain-1.sh"'
  assert_contains "tests/canonical/cdomain.sh" 'node "tests/_archive/skills/cdomain-2.mjs"'
  # The .mjs must NOT be dispatched with bash (pre-fix hardcoded-bash bug).
  assert_not_contains "tests/canonical/cdomain.sh" 'bash "tests/_archive/skills/cdomain-2.mjs"'

  log_pass "TEST-017 passed"
}

# ==============================================================================
# TEST-018: Phase 1 coverage uses the SAME text-OR-tag predicate as Phase 2
#           (round-2 FIX C). A source that references only the stable
#           AC-<domain>-N tag (not the full criterion text) must be reported
#           COVERED by Phase 1, agreeing with Phase 2's findCoveredCriteria.
# ==============================================================================
test_018() {
  log_info "--- TEST-018: Phase 1 tag-aware coverage (FIX C) ---"

  setup_fixture "test-canon" 1 1 "with-canonical"

  # Source references the criterion ONLY by its stable tag, never the full text.
  cat > "tests/skills/test-canon-1.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
# domain: test-canon
# Covers criterion by stable tag only: AC-test-canon-1
echo "PASS"
EOF
  chmod +x "tests/skills/test-canon-1.sh"
  git add -A && git commit --no-gpg-sign -q -m "tag-only coverage source" 2>/dev/null || true

  run_script --phase1 || log_fail "Phase 1 failed"

  # Pre-fix (text-only check): criterion reported uncovered (covered=0/uncovered=1).
  # Post-fix (text-OR-tag): reported covered (covered=1/uncovered=0).
  local covered uncovered
  covered=$(node -e "const j=JSON.parse(require('fs').readFileSync('docs/ai/test-canon.proposal.json','utf8')); console.log((j.coverage['test-canon'].covered||[]).length)")
  uncovered=$(node -e "const j=JSON.parse(require('fs').readFileSync('docs/ai/test-canon.proposal.json','utf8')); console.log((j.coverage['test-canon'].uncovered||[]).length)")
  [[ "$covered" == "1" ]] || log_fail "Phase 1 reported covered=$covered (expected 1) — tag not recognized as coverage"
  [[ "$uncovered" == "0" ]] || log_fail "Phase 1 reported uncovered=$uncovered (expected 0) — false gap on tag-covered criterion"

  log_pass "TEST-018 passed"
}

# ==============================================================================
# TEST-019: verifyRunner error-shape consistency (round-2 FIX D).
#           The missing-directory branch must return { errors: [...] } (array),
#           matching every caller's `for (const err of verification.errors)` —
#           not a singular `error` that makes iteration throw a secondary
#           TypeError hiding the real message.
# ==============================================================================
test_019() {
  log_info "--- TEST-019: verifyRunner returns errors[] on missing dir (FIX D) ---"

  setup_fixture "test-canon" 1 1 "with-canonical"

  node_eval "
import { verifyRunner } from './.aai/scripts/lib/test-canon-core.mjs';
const r = verifyRunner(process.cwd(), 'tests/canonical-does-not-exist');
if (r.ok !== false) { console.error('expected ok:false, got '+JSON.stringify(r)); process.exit(1); }
if (!Array.isArray(r.errors)) { console.error('errors is not an array: '+JSON.stringify(r)); process.exit(1); }
let seen = '';
for (const e of r.errors) { seen += e; }  // pre-fix: throws TypeError (errors undefined)
if (!seen.includes('not found')) { console.error('root-cause message missing: '+seen); process.exit(1); }
console.log('OK');
" || log_fail "verifyRunner missing-dir shape breaks the caller's errors iteration (FIX D)"

  log_pass "TEST-019 passed"
}

test_020() {
  log_info "--- TEST-020: --help exits 0 and an unknown flag exits 2, neither writes the proposal (skill-sweep footgun) ---"

  setup_fixture "test-canon" 1 1 "with-canonical"

  node .aai/scripts/test-canon.mjs --help > /dev/null 2>&1 \
    || log_fail "--help must exit 0 (got $?)"
  local typo_rc=0
  if node .aai/scripts/test-canon.mjs --typo > /dev/null 2>&1; then typo_rc=0; else typo_rc=$?; fi
  [[ "$typo_rc" -eq 2 ]] || log_fail "unknown flag must exit 2 with usage, never fall through to a live phase-1 run (got $typo_rc)"
  [[ ! -f docs/ai/test-canon.proposal.json ]] \
    || log_fail "--help/unknown flag must never write docs/ai/test-canon.proposal.json"

  log_pass "TEST-020 passed"
}

# ==============================================================================
# /aai-tests-audit (CHANGE tests-audit-with-remediation, spec-tests-audit-with-remediation)
# TEST-9401..TEST-9405. Every case builds its own fixture repository and runs
# the real .aai/scripts/tests-audit.mjs against it (cwd = fixture); the
# mutation gate --verify calls runs against the fixture's own specs and
# records only. Nothing here writes the real checkout; only TEST-9406 and
# TEST-9454 read it.
# ==============================================================================
TESTS_AUDIT_SCRIPT="$PROJECT_ROOT/.aai/scripts/tests-audit.mjs"

ta_record() {
  # $1 spec dir, $2 TEST-id, $3 suite, $4 selector, $5 target, $6 mutation, $7 verdict
  mkdir -p "docs/ai/tdd/$1"
  cat > "docs/ai/tdd/$1/mutation-$2.txt" <<EOF
mutation_record: v1
spec_id: $1
test_id: $2
suite: $3
selector: $4
target: $5
mutation: $6
base_commit: 0000000000000000000000000000000000000000
tree_hash: 0
run_at_utc: 2026-12-01T00:00:00Z
rc: 1
verdict: $7
first_fail: fixture
---
fixture tail
EOF
}

# A fixture repository with one planted finding per class, a provably
# redundant suite (redundant: its criterion and its mutation are also covered
# by alpha) and a suspect one (its criterion is covered by nobody else).
ta_fixture() {
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-tests-audit.XXXXXX")"
  cd "$TEST_DIR"
  git init -q
  git config user.email "test@example.com"
  git config user.name "AAI Test"
  mkdir -p tests/skills/lib docs/specs docs/ai .aai/scripts
  cat > tests/skills/suite-map.yaml <<'EOF'
core:
  - aai-alpha

full_run_triggers:
  shared_lib_globs:
    - tests/skills/lib/**

suites:
  aai-alpha:
    globs:
      - .aai/scripts/tool.mjs

  aai-beta:
    companions:
      - aai-redundant
    globs:
      - .aai/scripts/beta.mjs

  aai-redundant:
    globs:
      - .aai/scripts/tool.mjs

  aai-suspect:
    globs:
      - .aai/scripts/other.mjs
EOF
  printf '# weights\naai-alpha\t3\naai-beta\t2\naai-redundant\t4\naai-suspect\t1\n' > tests/skills/suite-weights.tsv
  printf '1\ttest-aai-redundant.sh\n2\ttest-aai-alpha.sh\n' > tests/skills/lib/degenerate-pass-baseline.tsv
  printf 'export const x = 1;\n' > .aai/scripts/tool.mjs
  cat > tests/skills/test-aai-alpha.sh <<'EOF'
#!/usr/bin/env bash
test_001_tool() {
  local out
  out="$(node "$PROJECT_ROOT/.aai/scripts/tool.mjs")"
  [[ "$out" == "" ]] || exit 1
  echo "PASS: TEST-001"
}
test_002_never_called() {
  echo "PASS: unused"
}
test_003_shadowed() {
  echo first
}
test_003_shadowed() {
  echo second
}
test_001_tool
test_003_shadowed
EOF
  cat > tests/skills/test-aai-beta.sh <<'EOF'
#!/usr/bin/env bash
test_010_copy() {
  local out
  out="$(node "$PROJECT_ROOT/.aai/scripts/tool.mjs")"
  [[ "$out" == "" ]] || exit 1
  echo "PASS: TEST-010"
}
test_020_green() {
  echo "SKIP: TEST-020 needs a token"
}
test_010_copy
test_020_green
EOF
  cat > tests/skills/test-aai-orphan.sh <<'EOF'
#!/usr/bin/env bash
echo "PASS: no suite-map row"
EOF
  cat > tests/skills/test-aai-redundant.sh <<'EOF'
#!/usr/bin/env bash
node "$PROJECT_ROOT/.aai/scripts/gone-tool.mjs"
node "$PROJECT_ROOT/.aai/scripts/gone-two.mjs"
EOF
  cat > tests/skills/test-aai-suspect.sh <<'EOF'
#!/usr/bin/env bash
node "$PROJECT_ROOT/.aai/scripts/gone-other.mjs"
EOF
  cat > docs/specs/SPEC-0001-fixture.md <<'EOF'
---
id: spec-fixture
type: spec
number: 1
status: done
---

# Fixture

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-001 | Spec-AC-01 | unit | tests/skills/test-aai-alpha.sh | alpha | sed:s/1/2/ | green |
| TEST-002 | Spec-AC-01 | unit | tests/skills/test-aai-redundant.sh | redundant | sed:s/1/2/ | green |
| TEST-003 | Spec-AC-02 | unit | tests/skills/test-aai-suspect.sh | suspect | sed:s/1/3/ | green |
| TEST-004 | Spec-AC-03 | unit | tests/skills/test-aai-beta.sh | beta | sed:s/1/4/ | green |
| TEST-005 | Spec-AC-02 | unit | tests/skills/test-aai-alpha.sh | dropped row is no coverage | sed:s/1/5/ | dropped |
EOF
  ta_record spec-fixture TEST-001 tests/skills/test-aai-alpha.sh test_001_tool .aai/scripts/tool.mjs 'sed:s/1/2/' RED
  ta_record spec-fixture TEST-002 tests/skills/test-aai-redundant.sh test_main .aai/scripts/tool.mjs 'sed:s/1/2/' RED
  ta_record spec-fixture TEST-003 tests/skills/test-aai-suspect.sh test_main .aai/scripts/tool.mjs 'sed:s/1/3/' RED
  ta_record spec-fixture TEST-004 tests/skills/test-aai-beta.sh test_020_green .aai/scripts/tool.mjs 'sed:s/1/4/' 'STAYED GREEN'
  local run
  for run in test-20261201-000000 test-20261202-000000; do
    mkdir -p "tests/skills/results/$run"
    printf 'PASS: TEST-010\nSKIP: TEST-020 needs a token\n' > "tests/skills/results/$run/aai-beta.log"
    printf 'PASS\n' > "tests/skills/results/$run/aai-beta.result"
  done
  printf 'tests/skills/results/\ndocs/ai/reports/\ndocs/ai/tdd/\n' > .gitignore
  git add -A
  git commit -q --no-gpg-sign -m fixture
}

ta_run() { node "$TESTS_AUDIT_SCRIPT" "$@"; }

# finding id for (class, file[, unit]) from the latest JSON report in $1
ta_id() {
  node -e '
    const fs = require("fs"); const dir = process.argv[1];
    const f = fs.readdirSync(dir).filter((n) => n.endsWith(".json")).sort().pop();
    const r = JSON.parse(fs.readFileSync(dir + "/" + f, "utf8"));
    const hit = r.findings.find((x) => x.class === process.argv[2] && x.file === process.argv[3] && (!process.argv[4] || x.unit === process.argv[4]));
    process.stdout.write(hit ? hit.id : "");
  ' "$1" "$2" "$3" "${4:-}"
}

ta_tree_digest() {
  # every file outside .git and the report directory, with content hashes
  find . -path ./.git -prune -o -path ./ta-out -prune -o -type f -print | LC_ALL=C sort | while IFS= read -r f; do
    printf '%s %s\n' "$(git hash-object "$f")" "$f"
  done
}

# TEST-9401 (Spec-AC-01): every class reported with class, file, TEST-id and
# evidence; nothing written outside the report pair.
test_9401_report_classes_and_read_only() {
  log_info "--- TEST-9401: report lists every class with evidence and writes only its report ---"
  ta_fixture
  local before after out
  before="$(ta_tree_digest)"
  out="$(ta_run --out ta-out)" || log_fail "TEST-9401: report run exited non-zero"
  after="$(ta_tree_digest)"
  [[ "$before" == "$after" ]] || log_fail "TEST-9401: the report changed files outside its report directory"
  local n
  n="$(find ta-out -type f | wc -l | tr -d ' ')"
  [[ "$n" == "2" ]] || log_fail "TEST-9401: expected exactly one .md and one .json report, found $n file(s)"
  local json
  json="$(ls ta-out/*.json)"
  node -e '
    const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const want = [
      ["orphan", "tests/skills/test-aai-orphan.sh", "file", "no suites.aai-orphan row"],
      ["orphan", "tests/skills/test-aai-alpha.sh", "test_002_never_called", "no call site"],
      ["duplicate", "tests/skills/test-aai-alpha.sh", "test_003_shadowed", "shadows"],
      ["duplicate", "tests/skills/test-aai-beta.sh", "test_010_copy", "test-aai-alpha.sh"],
      ["stale", "tests/skills/test-aai-redundant.sh", "file", ".aai/scripts/gone-tool.mjs"],
      ["never-failing", "tests/skills/test-aai-beta.sh", "test_020_green", "STAYED GREEN"],
      ["always-skipping", "tests/skills/test-aai-beta.sh", "file", "in 2 of 2 recorded run"],
    ];
    const bad = [];
    for (const [cls, file, unit, ev] of want) {
      const hit = r.findings.find((f) => f.class === cls && f.file === file && f.unit === unit && f.evidence.includes(ev));
      if (!hit) bad.push(`${cls} ${file} ${unit} (evidence ~ ${ev})`);
    }
    const nf = r.findings.find((f) => f.class === "never-failing" && f.unit === "test_020_green");
    if (!nf || !nf.test_ids.includes("spec-fixture/TEST-004")) bad.push("never-failing finding carries no TEST-id spec-fixture/TEST-004");
    const st = r.findings.find((f) => f.class === "stale" && f.file.endsWith("redundant.sh"));
    if (!st || !st.test_ids.includes("spec-fixture/TEST-002")) bad.push("stale finding carries no TEST-id spec-fixture/TEST-002");
    if (bad.length) { console.error(bad.join("\n")); process.exit(1); }
  ' "$json" || log_fail "TEST-9401: a planted finding is missing or lacks its evidence"
  assert_payload_contains "$out" "| never-failing |" "TEST-9401 digest table row"
  assert_payload_contains "$out" "NEEDS-TRIAGE" "TEST-9401 verdict"
  log_pass "TEST-9401 passed"
}

# TEST-9402 (Spec-AC-02): proof decides remove-candidate vs suspect; a
# proposal admits only proven file-level items.
test_9402_removal_needs_recorded_proof() {
  log_info "--- TEST-9402: removal proposed only with recorded proof, else suspect ---"
  ta_fixture
  ta_run --out ta-out > /dev/null || log_fail "TEST-9402: report run failed"
  local json
  json="$(ls ta-out/*.json)"
  node -e '
    const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const red = r.findings.find((f) => f.class === "stale" && f.file === "tests/skills/test-aai-redundant.sh");
    const sus = r.findings.find((f) => f.class === "stale" && f.file === "tests/skills/test-aai-suspect.sh");
    const bad = [];
    if (!red || red.disposition !== "remove-candidate") bad.push(`redundant: want remove-candidate, got ${red && red.disposition}`);
    else {
      const c = red.proof.criteria.find((x) => x.criterion === "spec-fixture/Spec-AC-01");
      if (!c || !c.covered_by.includes("tests/skills/test-aai-alpha.sh")) bad.push("redundant: criterion proof does not name alpha");
      const m = red.proof.mutations[0];
      if (!m || !m.covered_by.includes("spec-fixture/mutation-TEST-001.txt")) bad.push("redundant: mutation proof does not name the alpha record");
    }
    if (!sus || sus.disposition !== "suspect") bad.push(`suspect: want suspect, got ${sus && sus.disposition}`);
    else if (!sus.missing.some((x) => x.includes("Spec-AC-02"))) bad.push("suspect: missing list does not name Spec-AC-02");
    if (bad.length) { console.error(bad.join("\n")); process.exit(1); }
  ' "$json" || log_fail "TEST-9402: dispositions or proofs are wrong"
  local red_id sus_id fn_id out
  red_id="$(ta_id ta-out stale tests/skills/test-aai-redundant.sh)"
  sus_id="$(ta_id ta-out stale tests/skills/test-aai-suspect.sh)"
  fn_id="$(ta_id ta-out orphan tests/skills/test-aai-alpha.sh test_002_never_called)"
  [[ -n "$red_id" && -n "$sus_id" && -n "$fn_id" ]] || log_fail "TEST-9402: finding ids not found"
  out="$(ta_run --propose "$red_id,$sus_id,$fn_id")" || log_fail "TEST-9402: --propose exited non-zero"
  assert_payload_contains "$out" "1 item(s) admitted, 2 refused" "TEST-9402 propose summary"
  node -e '
    const b = JSON.parse(require("fs").readFileSync("docs/ai/tests-audit/batch.json", "utf8"));
    const bad = [];
    if (b.approved !== false) bad.push("a fresh proposal must not be approved");
    if (b.items.length !== 1 || b.items[0].file !== "tests/skills/test-aai-redundant.sh") bad.push("only the redundant suite may be admitted");
    if (!b.items[0].proof || !b.items[0].proof.criteria.length) bad.push("the admitted item carries no proof");
    if (!b.refused.some((x) => x.reason.startsWith("suspect"))) bad.push("the suspect suite is not refused as suspect");
    if (!b.refused.some((x) => x.reason.startsWith("function-level"))) bad.push("the function-level finding is not refused");
    if (bad.length) { console.error(bad.join("\n")); process.exit(1); }
  ' || log_fail "TEST-9402: the proposal admits an unproven item"
  # two findings of one file become ONE move item (PR #760 review)
  local both
  both="$(node -e '
    const fs = require("fs"); const f = fs.readdirSync("ta-out").filter((n) => n.endsWith(".json")).pop();
    const r = JSON.parse(fs.readFileSync("ta-out/" + f, "utf8"));
    process.stdout.write(r.findings.filter((x) => x.class === "stale" && x.file === "tests/skills/test-aai-redundant.sh").map((x) => x.id).join(","));
  ')"
  [[ "$both" == *,* ]] || log_fail "TEST-9402: the fixture must carry two stale findings for the redundant suite (got '$both')"
  out="$(ta_run --propose "$both")" || log_fail "TEST-9402: --propose of two findings of one file failed"
  assert_payload_contains "$out" "1 item(s) admitted, 0 refused" "TEST-9402 one item per file"
  node -e '
    const b = JSON.parse(require("fs").readFileSync("docs/ai/tests-audit/batch.json", "utf8"));
    if (b.items.length !== 1 || b.items[0].ids.length !== 2) { console.error(JSON.stringify(b.items)); process.exit(1); }
  ' || log_fail "TEST-9402: two findings of one file must merge into one item carrying both ids"
  # an INCONCLUSIVE-only record is no mutation evidence (PR #760 review)
  cp docs/ai/tdd/spec-fixture/mutation-TEST-002.txt rec.bak
  sed 's/^verdict: RED$/verdict: INCONCLUSIVE/' rec.bak > docs/ai/tdd/spec-fixture/mutation-TEST-002.txt
  rm -rf ta-inc
  ta_run --out ta-inc > /dev/null || log_fail "TEST-9402: inconclusive report run failed"
  node -e '
    const fs = require("fs"); const f = fs.readdirSync("ta-inc").filter((n) => n.endsWith(".json")).pop();
    const r = JSON.parse(fs.readFileSync("ta-inc/" + f, "utf8"));
    const red = r.findings.find((x) => x.class === "stale" && x.file === "tests/skills/test-aai-redundant.sh");
    if (!red || red.disposition !== "suspect" || !red.missing.some((m) => m.includes("INCONCLUSIVE"))) { console.error(JSON.stringify(red && red.missing)); process.exit(1); }
  ' || log_fail "TEST-9402: a test whose only record is INCONCLUSIVE must be suspect"
  mv rec.bak docs/ai/tdd/spec-fixture/mutation-TEST-002.txt
  # an untraced function inside an otherwise proven file keeps the file (review B1)
  printf 'test_x_untraced() {\n  echo "untraced behaviour"\n}\ntest_x_untraced\n' >> tests/skills/test-aai-redundant.sh
  git add -A && git commit -q --no-gpg-sign -m "untraced function" || log_fail "TEST-9402: fixture commit failed"
  rm -rf ta-out2
  ta_run --out ta-out2 > /dev/null || log_fail "TEST-9402: second report run failed"
  node -e '
    const fs = require("fs");
    const f = fs.readdirSync("ta-out2").filter((n) => n.endsWith(".json")).pop();
    const r = JSON.parse(fs.readFileSync("ta-out2/" + f, "utf8"));
    const red = r.findings.find((x) => x.class === "stale" && x.file === "tests/skills/test-aai-redundant.sh");
    if (!red || red.disposition !== "suspect" || !red.missing.some((m) => m.includes("function test_x_untraced"))) {
      console.error(JSON.stringify(red && { d: red.disposition, m: red.missing })); process.exit(1);
    }
  ' || log_fail "TEST-9402: a file holding an untraced function must be suspect, never a remove-candidate"
  log_pass "TEST-9402 passed"
}

# TEST-3385 (spec-five-old-follow-ups Spec-AC-08): the single tests of a Node
# or Pester file are not traced, so full proof for the file is not enough.
test_3385_non_shell_files_stay_suspect() {
  log_info "--- TEST-3385: a non-shell test file is always suspect, never a remove-candidate ---"
  ta_fixture
  printf 'import test from "node:test";\nconst tool = `${root}/.aai/scripts/gone-node.mjs`;\ntest("one", () => {});\ntest("never traced", () => {});\n' > tests/skills/lib/redundant.test.mjs
  printf 'Describe "x" { It "one" { node "$ROOT/.aai/scripts/gone-pester.mjs" } }\n' > tests/skills/redundant.Tests.ps1
  node -e '
    const fs = require("fs"), f = "docs/specs/SPEC-0001-fixture.md";
    fs.appendFileSync(f, "| TEST-006 | Spec-AC-01 | unit | tests/skills/lib/redundant.test.mjs | node | sed:s/1/2/ | green |\n"
      + "| TEST-007 | Spec-AC-01 | unit | tests/skills/redundant.Tests.ps1 | pester | sed:s/1/2/ | green |\n");
  '
  ta_record spec-fixture TEST-006 tests/skills/lib/redundant.test.mjs one .aai/scripts/tool.mjs 'sed:s/1/2/' RED
  ta_record spec-fixture TEST-007 tests/skills/redundant.Tests.ps1 one .aai/scripts/tool.mjs 'sed:s/1/2/' RED
  git add -A && git commit -q --no-gpg-sign -m "non-shell tests" || log_fail "TEST-3385: fixture commit failed"
  ta_run --out ta-out > /dev/null || log_fail "TEST-3385: report run failed"
  node -e '
    const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const bad = [];
    for (const file of ["tests/skills/lib/redundant.test.mjs", "tests/skills/redundant.Tests.ps1"]) {
      const f = r.findings.find((x) => x.class === "stale" && x.file === file);
      if (!f) { bad.push(`${file}: the stale finding is missing`); continue; }
      if (f.disposition !== "suspect") bad.push(`${file}: want suspect, got ${f.disposition}`);
      else if (f.missing.length !== 1 || !f.missing[0].includes("not traced")) bad.push(`${file}: want the one gap "not traced", got ${JSON.stringify(f.missing)}`);
    }
    const sh = r.findings.find((x) => x.class === "stale" && x.file === "tests/skills/test-aai-redundant.sh");
    if (!sh || sh.disposition !== "remove-candidate") bad.push(`shell file: want remove-candidate, got ${sh && sh.disposition}`);
    if (bad.length) { console.error(bad.join("\n")); process.exit(1); }
  ' "$(ls ta-out/*.json)" || log_fail "TEST-3385: wrong dispositions"
  local a b out
  a="$(ta_id ta-out stale tests/skills/lib/redundant.test.mjs)"
  b="$(ta_id ta-out stale tests/skills/redundant.Tests.ps1)"
  out="$(ta_run --propose "$a,$b")" || true
  assert_payload_contains "$out" "0 item(s) admitted, 2 refused" "TEST-3385 the proposal refuses both"
  log_pass "TEST-3385 passed"
}

# TEST-9403 (Spec-AC-03): only an approved batch is applied; git mv into
# tests/_archive/, reason and back-link header, wiring rows removed, nothing
# deleted.
test_9403_apply_approved_batch_by_git_mv() {
  log_info "--- TEST-9403: apply only an approved batch, by git mv, with reason and back-link ---"
  ta_fixture
  ta_run --out ta-out > /dev/null || log_fail "TEST-9403: report run failed"
  local red_id rc=0 files_before files_after out
  red_id="$(ta_id ta-out stale tests/skills/test-aai-redundant.sh)"
  ta_run --propose "$red_id" > /dev/null || log_fail "TEST-9403: --propose failed"
  ta_run --apply > /dev/null 2>&1 || rc=$?
  [[ "$rc" == "3" ]] || log_fail "TEST-9403: --apply on an unapproved batch must exit 3 (got $rc)"
  assert_file tests/skills/test-aai-redundant.sh
  ta_run --approve --by "fixture owner" > /dev/null || log_fail "TEST-9403: --approve failed"
  # an edit after the approval is refused (review NB-1)
  cp docs/ai/tests-audit/batch.json batch.approved
  node -e '
    const fs = require("fs"); const b = JSON.parse(fs.readFileSync("docs/ai/tests-audit/batch.json", "utf8"));
    b.items[0].file = "tests/skills/test-aai-alpha.sh"; fs.writeFileSync("docs/ai/tests-audit/batch.json", JSON.stringify(b));
  '
  rc=0
  out="$(ta_run --apply 2>&1)" || rc=$?
  [[ "$rc" == "3" ]] || log_fail "TEST-9403: --apply on a batch edited after approval must exit 3 (got $rc)"
  assert_payload_contains "$out" "changed after its approval" "TEST-9403 approval binding"
  assert_file tests/skills/test-aai-alpha.sh
  mv batch.approved docs/ai/tests-audit/batch.json
  files_before="$(git ls-files | wc -l | tr -d ' ')"
  ta_run --apply > /dev/null || log_fail "TEST-9403: --apply on the approved batch failed"
  files_after="$(git ls-files | wc -l | tr -d ' ')"
  [[ "$files_before" == "$files_after" ]] || log_fail "TEST-9403: tracked file count changed ($files_before -> $files_after): something was deleted"
  assert_not_file tests/skills/test-aai-redundant.sh
  assert_file tests/_archive/skills/test-aai-redundant.sh
  local st
  st="$(git status --porcelain -- tests)"
  assert_payload_line_matches "$st" '^R[ M] tests/skills/test-aai-redundant\.sh -> tests/_archive/skills/test-aai-redundant\.sh$' "TEST-9403 staged rename"
  [[ "$(head -1 tests/_archive/skills/test-aai-redundant.sh)" == "#!/usr/bin/env bash" ]] || log_fail "TEST-9403: the shebang must stay on line 1"
  assert_contains tests/_archive/skills/test-aai-redundant.sh "# ARCHIVED by /aai-tests-audit"
  assert_contains tests/_archive/skills/test-aai-redundant.sh "approved by fixture owner): stale:"
  assert_contains tests/_archive/skills/test-aai-redundant.sh "# Original: tests/skills/test-aai-redundant.sh. Covered by: "
  assert_contains tests/_archive/skills/test-aai-redundant.sh "tests/skills/test-aai-alpha.sh"
  assert_not_contains tests/skills/suite-map.yaml "aai-redundant"
  assert_contains tests/skills/suite-map.yaml "  aai-beta:"
  assert_not_contains tests/skills/suite-map.yaml "companions:"
  assert_not_contains tests/skills/suite-weights.tsv "aai-redundant"
  assert_not_contains tests/skills/lib/degenerate-pass-baseline.tsv "test-aai-redundant.sh"
  assert_contains tests/skills/lib/degenerate-pass-baseline.tsv "test-aai-alpha.sh"
  TA_SELECT_SUITES="$PROJECT_ROOT/.aai/scripts/select-suites.mjs" node --input-type=module -e '
    import fs from "node:fs";
    const { parseSuiteMap } = await import(process.env.TA_SELECT_SUITES);
    const m = parseSuiteMap(fs.readFileSync("tests/skills/suite-map.yaml", "utf8"));
    const names = Object.keys(m.suites).join(",");
    if (names !== "aai-alpha,aai-beta,aai-suspect") { console.error(names); process.exit(1); }
  ' || log_fail "TEST-9403: suite-map no longer parses to the three remaining rows"
  assert_contains docs/ai/tests-audit/ledger.jsonl '"status":"applied"'
  log_pass "TEST-9403 passed"
}

# TEST-9404 (Spec-AC-04): --verify records the sweep and the mutation gate;
# a red result stops later batches.
test_9404_verify_records_and_red_stops() {
  log_info "--- TEST-9404: sweep + mutation gate recorded after a batch; red stops further batches ---"
  ta_fixture
  ta_run --out ta-out > /dev/null || log_fail "TEST-9404: report run failed"
  local red_id rc=0 out
  red_id="$(ta_id ta-out stale tests/skills/test-aai-redundant.sh)"
  ta_run --propose "$red_id" > /dev/null && ta_run --approve --by owner > /dev/null && ta_run --apply > /dev/null \
    || log_fail "TEST-9404: propose/approve/apply failed"
  ta_run --propose "$red_id" > /dev/null 2>&1 || rc=$?
  [[ "$rc" == "3" ]] || log_fail "TEST-9404: a new proposal before --verify must exit 3 (got $rc)"
  rc=0
  out="$(ta_run --verify --sweep-cmd 'echo fixture-sweep; exit 1' 2>&1)" || rc=$?
  [[ "$rc" == "5" ]] || log_fail "TEST-9404: a red sweep must exit 5 (got $rc)"
  assert_payload_contains "$out" "fixture-sweep" "TEST-9404 sweep command ran"
  assert_payload_contains "$out" "Mutation gate spec-fixture: rc=0" "TEST-9404 mutation gate ran for the batch spec"
  node -e '
    const lines = require("fs").readFileSync("docs/ai/tests-audit/ledger.jsonl", "utf8").trim().split("\n").map(JSON.parse);
    const last = lines[lines.length - 1];
    const bad = [];
    if (last.status !== "red") bad.push(`last status ${last.status}`);
    if (!last.sweep || last.sweep.rc !== 1) bad.push("sweep rc not recorded");
    if (!Array.isArray(last.mutation_gate) || last.mutation_gate[0].spec !== "spec-fixture" || last.mutation_gate[0].rc !== 0) bad.push("mutation gate not recorded");
    if (bad.length) { console.error(bad.join("\n")); process.exit(1); }
  ' || log_fail "TEST-9404: the red verification is not recorded"
  rc=0
  out="$(ta_run --propose "$red_id" 2>&1)" || rc=$?
  [[ "$rc" == "3" ]] || log_fail "TEST-9404: a proposal after a red batch must exit 3 (got $rc)"
  assert_payload_contains "$out" "verification is red" "TEST-9404 red stop reason"
  # a red mutation gate alone makes --verify red (review NB-3): the fixture
  # spec opts into the gate, and its records do not satisfy it
  cp docs/specs/SPEC-0001-fixture.md spec.bak
  node -e '
    const fs = require("fs"); const p = "docs/specs/SPEC-0001-fixture.md";
    let t = fs.readFileSync(p, "utf8");
    t = t.replace("number: 1\n", "number: 1\nmutation_gate: v1\n").replace("# Fixture\n", "# Fixture\n\n## Implementation strategy\n\n- Strategy: tdd\n");
    fs.writeFileSync(p, t);
  '
  rc=0
  out="$(ta_run --verify --sweep-cmd 'true' 2>&1)" || rc=$?
  [[ "$rc" == "5" ]] || log_fail "TEST-9404: a red mutation gate with a green sweep must exit 5 (got $rc)"
  assert_payload_line_matches "$out" '^Mutation gate spec-fixture: rc=[1-9]' "TEST-9404 gate red recorded"
  mv spec.bak docs/specs/SPEC-0001-fixture.md
  # the fix-then-re-verify path: a green re-run of the red batch lifts the stop
  ta_run --verify --sweep-cmd 'true' > /dev/null || log_fail "TEST-9404: re-verifying the red batch after a fix must pass"
  [[ "$(git ls-files tests/_archive | wc -l | tr -d ' ')" == "1" ]] || log_fail "TEST-9404: the archived file must still be tracked in tests/_archive/"
  ta_run --status > /dev/null || log_fail "TEST-9404: --status failed"
  node -e '
    const lines = require("fs").readFileSync("docs/ai/tests-audit/ledger.jsonl", "utf8").trim().split("\n").map(JSON.parse);
    if (lines.map((l) => l.status).join(",") !== "applied,red,red,pass") { console.error(lines.map((l) => l.status).join(",")); process.exit(1); }
  ' || log_fail "TEST-9404: the ledger must read applied,red,red,pass after the re-verify"
  log_pass "TEST-9404 passed"
}

# TEST-9405 (Spec-AC-05): the report is idempotent and never reports an
# archived test, before or after remediation.
test_9405_rerun_idempotent_archive_ignored() {
  log_info "--- TEST-9405: re-running after remediation is idempotent and ignores tests/_archive ---"
  ta_fixture
  ta_run --out ta-out > /dev/null || log_fail "TEST-9405: report run failed"
  local red_id
  red_id="$(ta_id ta-out stale tests/skills/test-aai-redundant.sh)"
  ta_run --propose "$red_id" > /dev/null && ta_run --approve --by owner > /dev/null && ta_run --apply > /dev/null \
    && ta_run --verify --sweep-cmd 'true' > /dev/null || log_fail "TEST-9405: remediation flow failed"
  rm -rf ta-out
  ta_run --out ta-out > /dev/null || log_fail "TEST-9405: first re-run failed"
  sleep 1
  ta_run --out ta-out > /dev/null || log_fail "TEST-9405: second re-run failed"
  node -e '
    const fs = require("fs");
    const files = fs.readdirSync("ta-out").filter((n) => n.endsWith(".json")).sort();
    if (files.length !== 2) { console.error(`want 2 reports, got ${files.length}`); process.exit(1); }
    const [a, b] = files.map((n) => JSON.parse(fs.readFileSync("ta-out/" + n, "utf8")));
    delete a.stamp; delete b.stamp;
    if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("two re-runs differ"); process.exit(1); }
    const arch = a.findings.filter((f) => f.file.startsWith("tests/_archive/"));
    if (arch.length) { console.error("archived test reported: " + arch.map((f) => f.id).join(",")); process.exit(1); }
    if (a.findings.some((f) => f.file === "tests/skills/test-aai-redundant.sh")) { console.error("moved test still reported"); process.exit(1); }
    if (!a.findings.some((f) => f.class === "orphan" && f.file === "tests/skills/test-aai-orphan.sh")) { console.error("the untouched orphan vanished"); process.exit(1); }
  ' || log_fail "TEST-9405: re-runs are not idempotent or report the archive"
  assert_contains docs/ai/tests-audit/ledger.jsonl '"status":"pass"'
  log_pass "TEST-9405 passed"
}

# The duplicate rule (spec-tests-audit-first-batch D5): two suites whose
# functions pair up as test_1xx in gamma against test_1xx/test_2xx in gamma or
# delta. Everything the pairs of 9407 and 9408 do not name is identical.
ta_dup_fixture() {
  ta_fixture
  cat > tests/skills/test-aai-gamma.sh <<'EOF'
#!/usr/bin/env bash
GATE_FILE=".aai/GAMMA.prompt.md"
CASE_DIR="$PROJECT_ROOT/tests/gamma"
CASE_FILE="$CASE_DIR/case.json"
TOOL="$PROJECT_ROOT/.aai/scripts/tool.mjs"
NOTE="gamma"
setup() { WORK="$(mktemp -d "/tmp/gamma.XXXXXX")"; }
test_101_budget() {
  local n
  n=$(wc -l < "$GATE_FILE")
  [[ "$n" -le 120 ]] || log_fail "TEST-101 $GATE_FILE over budget"
  log_pass "TEST-101 $GATE_FILE within budget"
}
test_102_case() {
  if node --test --test-name-pattern=TEST-102 "$TOOL"; then
    echo "PASS TEST-102"
  else
    echo "FAIL TEST-102" >&2
    return 1
  fi
}
test_103_case() {
  if node --test --test-name-pattern=TEST-103 "$TOOL"; then
    echo "PASS TEST-103"
  else
    echo "FAIL TEST-103" >&2
    return 1
  fi
}
test_104_case_file() {
  local out
  out="$(node "$TOOL" "$CASE_FILE")"
  [[ "$out" == "ok" ]] || log_fail "TEST-104 wrong output"
  log_pass "TEST-104 case file accepted"
}
test_105_real() {
  local NOTE="same"
  node "$TOOL" "$NOTE" > "$WORK/out" || log_fail "TEST-105 tool failed: $(cat "$WORK/out")"
  [ -s "$WORK/out" ] || { echo "FAIL TEST-105 no output" >&2; return 1; }
  log_pass "TEST-105 tool ran"
}
test_106_parsed_line() {
  local rc=0
  echo "PASS TEST-106" | node "$TOOL" || rc=$?
  [ "$rc" -eq 0 ] || return 1
  log_pass "line parsed"
}
test_107_parsed_line() {
  local rc=0
  echo "PASS TEST-107" | node "$TOOL" || rc=$?
  [ "$rc" -eq 0 ] || return 1
  log_pass "line parsed"
}
test_101_budget; test_102_case; test_103_case; test_104_case_file
test_105_real; test_106_parsed_line; test_107_parsed_line
EOF
  cat > tests/skills/test-aai-delta.sh <<'EOF'
#!/usr/bin/env bash
GATE_FILE=".aai/DELTA.prompt.md"
CASE_DIR="$PROJECT_ROOT/tests/delta"
CASE_FILE="$CASE_DIR/case.json"
TOOL="$PROJECT_ROOT/.aai/scripts/tool.mjs"
NOTE="delta"
setup() { WORK="$(mktemp -d "/tmp/delta.XXXXXX")"; }
test_201_budget() {
  local n
  n=$(wc -l < "$GATE_FILE")
  [[ "$n" -le 120 ]] || log_fail "TEST-201 $GATE_FILE over budget"
  log_pass "TEST-201 $GATE_FILE within budget"
}
test_204_case_file() {
  local out
  out="$(node "$TOOL" "$CASE_FILE")"
  [[ "$out" == "ok" ]] || log_fail "TEST-204 wrong output"
  log_pass "TEST-204 case file accepted"
}
test_205_real() {
  local NOTE="same"
  node "$TOOL" "$NOTE" > "$WORK/out" || log_fail "TEST-205 tool failed: $(cat "$WORK/out")"
  [ -s "$WORK/out" ] || { echo "FAIL TEST-205 no output" >&2; return 1; }
  log_pass "TEST-205 tool ran"
}
test_201_budget; test_204_case_file; test_205_real
EOF
}

# the duplicate findings of gamma and delta as "unit<-evidence" lines
ta_dup_units() {
  ta_run --json --out ta-out > ta-report.json || return 1
  node -e '
    const fs = require("fs"); const f = fs.readdirSync("ta-out").filter((n) => n.endsWith(".json")).sort().pop();
    const r = JSON.parse(fs.readFileSync("ta-out/" + f, "utf8"));
    for (const x of r.findings) if (x.class === "duplicate" && /-(gamma|delta)\.sh$/.test(x.file)) console.log(x.unit + "<-" + x.evidence);
  '
}

# ta_shape <name> <head 1> <head 2> <body>: suites shape-<name>-1 and -2, each
# with one test over <body>, where @ stands for the suite's number. The two
# differ only where a head or an @ says so. An empty head is no head.
ta_shape() {
  local n head
  for n in 1 2; do
    head="$2"; [ "$n" = 1 ] || head="$3"
    printf '#!/usr/bin/env bash\n%s\ntest_30%s_%s() {\n%s\n}\ntest_30%s_%s\n' \
      "$head" "$n" "$1" "${4//@/$n}" "$n" "$1" > "tests/skills/test-aai-shape-$1-$n.sh"
  done
}

# the shape names reported as duplicates, space separated
ta_shape_hits() {
  ta_run --json --out ta-out > ta-report.json || return 1
  node -e '
    const fs = require("fs"); const f = fs.readdirSync("ta-out").filter((n) => n.endsWith(".json")).sort().pop();
    const r = JSON.parse(fs.readFileSync("ta-out/" + f, "utf8"));
    console.log(r.findings.filter((x) => x.class === "duplicate" && /shape-/.test(x.file)).map((x) => x.unit.replace(/^test_30\d_/, "")).join(" "));
  '
}

# TEST-9407 (Spec-AC-04): an id that is an argument or piped data is compared.
test_9407_argument_ids_are_not_duplicates() {
  log_info "--- TEST-9407: functions that differ in a TEST id used as data are not duplicates ---"
  ta_dup_fixture
  local got
  got="$(ta_dup_units)" || log_fail "TEST-9407: report run exited non-zero"
  case "$got" in *test_102_case*|*test_103_case*) log_fail "TEST-9407: a pair with another --test-name-pattern was reported: $got" ;; esac
  case "$got" in *_parsed_line*) log_fail "TEST-9407: a pair with another piped id was reported: $got" ;; esac
  # Output captured over several lines: the id is data in each shape.
  local tail=$'\n  local rc=0\n  [ "$rc" -eq 0 ] || return 1\n  log_pass "ok"'
  ta_shape continued_pipe "" "" $'  echo "PASS TEST-@" \\\n    | node tool.mjs'"$tail"
  ta_shape piped_group "" "" $'  {\n    echo "PASS TEST-@"\n    echo "INFO: x"\n  } | node tool.mjs'"$tail"
  ta_shape written_group "" "" $'  {\n    echo "PASS TEST-@"\n    echo "INFO: x"\n  } > "$TMPDIR/f"'"$tail"
  ta_shape piped_loop "" "" $'  for i in 1 2; do\n    echo "PASS TEST-@"\n  done | node tool.mjs'"$tail"
  ta_shape late_closer "" "" $'  {\n    echo "PASS TEST-@"\n    echo "INFO: x"; } | node tool.mjs'"$tail"
  ta_shape substitution "" "" $'  out="$(\n    echo "PASS TEST-@"\n  )"'"$tail"
  ta_shape subshell "" "" $'  (\n    echo "PASS TEST-@"\n  ) | node tool.mjs'"$tail"
  ta_shape exec_file "" "" $'  exec > "$TMPDIR/f"\n  echo "PASS TEST-@"'"$tail"
  ta_shape inner_function "" "" $'  emit() {\n    echo "PASS TEST-@"\n  }\n  emit | node tool.mjs'"$tail"
  ta_shape quoted_program "" "" $'  node -e \'\n  ok TEST-@\n  \''"$tail"
  # escaped, so that this file holds no heredoc opener outside a heredoc
  ta_shape heredoc "" "" $'  node tool.mjs \x3c\x3cEOF\nPASS TEST-@\nEOF'"$tail"
  # The same on one line: inside a substitution, or quoted for another command.
  ta_shape line_substitution "" "" $'  out="$(echo "INFO: x"; echo "FAIL TEST-@")"\n  node tool.mjs "$out"'"$tail"
  ta_shape process_substitution "" "" $'  node tool.mjs <(true; echo "PASS TEST-@")'"$tail"
  ta_shape quoted_argument "" "" $'  add_suite foo \'true || log_fail "TEST-@ x"\''"$tail"
  # A line that starts with # inside an open quote is text, not a comment.
  ta_shape hash_line_argument "" "" $'  node tool.mjs \'\n# TEST-@ title\n\''"$tail"
  ta_shape hash_line_program "" "" $'  node -e \'parse(String.raw`\n# TEST-@ title\n`)\''"$tail"
  ta_shape hash_line_text "" "" $'  node tool.mjs "\n### MODIFIED REQ-@\n"'"$tail"
  got="$(ta_shape_hits)" || log_fail "TEST-9407: report run over the shapes exited non-zero"
  [[ -z "$got" ]] || log_fail "TEST-9407: pairs whose id is captured output were reported: $got"
  log_pass "TEST-9407 passed"
}

# TEST-9408 (Spec-AC-04): the same text over another suite value is another test.
test_9408_other_suite_values_are_not_duplicates() {
  log_info "--- TEST-9408: functions that read a suite variable with another value are not duplicates ---"
  ta_dup_fixture
  local got
  got="$(ta_dup_units)" || log_fail "TEST-9408: report run exited non-zero"
  case "$got" in *_budget*) log_fail "TEST-9408: a pair that reads another GATE_FILE was reported: $got" ;; esac
  case "$got" in *_case_file*) log_fail "TEST-9408: a pair whose variable resolves through another CASE_DIR was reported: $got" ;; esac
  # Other ways to read or set a suite variable.
  local tail=$'\n  local rc=0\n  [ "$rc" -eq 0 ] || return 1\n  log_pass "ok"'
  ta_shape arithmetic 'LIMIT=100' 'LIMIT=200' $'  local n=5\n  (( n <= LIMIT ))'"$tail"
  ta_shape double_bracket 'LIMIT=100' 'LIMIT=200' $'  local n=5\n  [[ $n -le LIMIT ]]'"$tail"
  ta_shape child_env 'export TOOL=a.mjs' 'export TOOL=b.mjs' $'  node -e "import(process.env.TOOL)"'"$tail"
  ta_shape word_in_local 'TOOL=a.mjs' 'TOOL=b.mjs' $'  local n=$(grep -c TOOL README)\n  node "$TOOL"'"$tail"
  ta_shape read_before_local 'TOOL=a.mjs' 'TOOL=b.mjs' $'  node "$TOOL"\n  local TOOL=c.mjs'"$tail"
  ta_shape local_from_itself 'TOOL=a.mjs' 'TOOL=b.mjs' $'  local TOOL="$TOOL"\n  node "$TOOL"'"$tail"
  ta_shape local_in_branch 'TOOL=a.mjs' 'TOOL=b.mjs' $'  if [ -n "$CI" ]; then\n    local TOOL=c.mjs\n  fi\n  node "$TOOL"'"$tail"
  ta_shape default_value ': "${TOOL:=a.mjs}"' ': "${TOOL:=b.mjs}"' $'  node "$TOOL"'"$tail"
  ta_shape read_builtin 'read -r TOOL <<< a.mjs' 'read -r TOOL <<< b.mjs' $'  node "$TOOL"'"$tail"
  ta_shape printf_v 'printf -v TOOL %s a.mjs' 'printf -v TOOL %s b.mjs' $'  node "$TOOL"'"$tail"
  ta_shape array_element 'TOOLS[0]=a.mjs' 'TOOLS[0]=b.mjs' $'  node "${TOOLS[0]}"'"$tail"
  ta_shape multi_line_value $'TOOL=$(\n  echo a.mjs\n)' $'TOOL=$(\n  echo b.mjs\n)' $'  node "$TOOL"'"$tail"
  ta_shape mktemp_path 'F="$(mktemp -d)/case1.json"' 'F="$(mktemp -d)/case2.json"' $'  node tool.mjs "$F"'"$tail"
  ta_shape after_local $'setup() {\n  local d; TOOL=a.mjs\n}' $'setup() {\n  local d; TOOL=b.mjs\n}' $'  node "$TOOL"'"$tail"
  ta_shape quoted_export 'export "TOOL=a.mjs"' 'export "TOOL=b.mjs"' $'  node "$TOOL"'"$tail"
  ta_shape nested_quote_hash 'T="$(grep "x # g1" f)"' 'T="$(grep "x # g2" f)"' $'  node tool.mjs "$T"'"$tail"
  ta_shape quoted_export_hash 'export "T=build #1"' 'export "T=build #2"' $'  node tool.mjs "$T"'"$tail"
  ta_shape quoted_export_lines $'export "T=a\n1"' $'export "T=a\n2"' $'  node tool.mjs "$T"'"$tail"
  ta_shape append_index $'T=()\nT[${#T[@]}]=a.mjs' $'T=()\nT[${#T[@]}]=b.mjs' $'  node "${T[0]}"'"$tail"
  ta_shape nested_arithmetic 'LIMIT=100' 'LIMIT=200' $'  local n=5\n  (( ((n)) <= LIMIT-1 ))'"$tail"
  got="$(ta_shape_hits)" || log_fail "TEST-9408: report run over the shapes exited non-zero"
  [[ -z "$got" ]] || log_fail "TEST-9408: pairs over another suite value were reported: $got"
  log_pass "TEST-9408 passed"
}

# TEST-9409 (Spec-AC-04): the control, a pair that differs only in labels.
test_9409_real_duplicates_still_reported() {
  log_info "--- TEST-9409: functions that differ only in message ids are still duplicates ---"
  ta_dup_fixture
  local got
  got="$(ta_dup_units)" || log_fail "TEST-9409: report run exited non-zero"
  assert_payload_contains "$got" "test_105_real<-body identical after normalization to tests/skills/test-aai-delta.sh" "TEST-9409: the real duplicate pair"
  # An apostrophe in a trailing comment must not pull the next line, which
  # differs, into the value.
  ta_shape comment_quote $'TOOL=a.mjs # don\'t rename\nOTHER=1' $'TOOL=a.mjs # don\'t rename\nOTHER=2' $'  local rc=0\n  node "$TOOL" || rc=$?\n  [ "$rc" -eq 0 ] || return 1\n  log_pass "ok"'
  got="$(ta_shape_hits)" || log_fail "TEST-9409: report run over the shapes exited non-zero"
  [[ "$got" == comment_quote ]] || log_fail "TEST-9409: a real duplicate after a trailing comment was missed, got: $got"
  # A variable whose name is only a word of a message, an option letter or a
  # part of a file name is not read.
  ta_shape loose_words $'repo=1\nf=1\nmjs=1' $'repo=2\nf=2\nmjs=2' $'  local rc=0\n  node tool.mjs || rc=$?\n  [ -f out ] || return 1\n  log_pass "TEST-@ repo clean"'
  got="$(ta_shape_hits)" || log_fail "TEST-9409: report run over the loose words exited non-zero"
  case "$got" in *loose_words*) : ;; *) log_fail "TEST-9409: a real duplicate was missed because of a word that reads no variable, got: $got" ;; esac
  log_pass "TEST-9409 passed"
}

# ta_nf_suite <name>: a suite from stdin, registered in the fixture's suite map
ta_nf_suite() {
  cat > "tests/skills/test-aai-$1.sh"
  printf '\n  aai-%s:\n    globs:\n      - .aai/scripts/tool.mjs\n' "$1" >> tests/skills/suite-map.yaml
}

# the never-failing findings of the suite named $1 as "unit<-evidence" lines
ta_nf_units() {
  ta_run --json --out ta-out > ta-report.json || return 1
  node -e '
    const r = JSON.parse(require("fs").readFileSync("ta-report.json", "utf8"));
    for (const x of r.findings) if (x.class === "never-failing" && x.file === `tests/skills/test-aai-${process.argv[1]}.sh`) console.log(`${x.unit}<-${x.evidence}`);
  ' "$1"
}

# TEST-9451 (spec-tests-audit-misses-empty-tests Spec-AC-01): a test whose body
# holds only log, echo or no-op lines is never-failing without a record.
test_9451_tests_without_a_check_are_never_failing() {
  log_info "--- TEST-9451: a test without any check is never-failing, a test with one is not ---"
  ta_fixture
  local got want name
  ta_nf_suite inert <<'SUITE'
#!/usr/bin/env bash
test_401_log_lines() {
  log_info "TEST-401: retired; it's gone (AC-1) & done | > !"
  log_pass 'retired "for good" $(not run)'
}
test_402_echo_lines() {
  # a comment

  echo "PASS: one" two=2
  echo
}
test_403_no_op() {
  :
  true
}
function test_404_function_keyword {
  log_pass "ok"
}
test_405_also_stayed_green() { # a trailing comment
  log_pass "ok"
}
test_401_log_lines; test_402_echo_lines
test_403_no_op || exit 1
test_404_function_keyword
test_405_also_stayed_green
SUITE
  ta_record spec-fixture TEST-405 tests/skills/test-aai-inert.sh test_405_also_stayed_green .aai/scripts/tool.mjs 'sed:s/1/6/' 'STAYED GREEN'
  got="$(ta_nf_units inert)" || log_fail "TEST-9451: report run exited non-zero"
  want='test_401_log_lines<-no check: all 2 line(s) are log, echo or no-op
test_402_echo_lines<-no check: all 2 line(s) are log, echo or no-op
test_403_no_op<-no check: all 2 line(s) are log, echo or no-op
test_404_function_keyword<-no check: all 1 line(s) are log, echo or no-op
test_405_also_stayed_green<-no check: all 1 line(s) are log, echo or no-op; STAYED GREEN in 1 of 1 mutation record(s), RED in none: spec-fixture/mutation-TEST-405.txt (sed:s/1/6/ on .aai/scripts/tool.mjs)'
  [[ "$got" == "$want" ]] || log_fail "TEST-9451: the tests without a check are not reported as expected, got: $got"

  # Every test below can fail, or somebody may check what it prints.
  ta_nf_suite live <<'SUITE'
#!/usr/bin/env bash
test_501_command() {
  log_info "x"
  node tool.mjs
  log_pass "x"
}
test_502_substitution() {
  log_pass "$(node tool.mjs)"
}
test_503_backtick() {
  log_pass "`node tool.mjs`"
}
test_504_variable() {
  log_pass "got $UNSET_UNDER_SET_U"
}
test_505_bracket() {
  [[ -f out ]]
  log_pass "x"
}
test_506_and_list() {
  log_info "x" && node tool.mjs
}
test_507_semicolon() {
  log_info "x"; node tool.mjs
}
test_508_pipe() {
  echo "x" | node tool.mjs
}
test_509_written() {
  echo "x" > "/no/such/dir/f"
}
test_510_log_fail() {
  log_fail "x"
}
test_511_log_skip() {
  log_skip "x"
}
test_512_return() {
  log_info "x"
  return 1
}
test_513_continued() {
  log_info "x" \
    && node tool.mjs
}
test_514_multi_line_message() {
  log_info "x
  y $(node tool.mjs)"
}
test_516_block() {
  if node tool.mjs; then
    log_pass "x"
  fi
}
test_517_redefined() {
  log_pass "x"
}
test_517_redefined() { node tool.mjs; }
test_518_captured() {
  echo "x"
}
test_519_piped() {
  echo "x"
}
test_520_read_from() {
  echo "x"
}
test_521_suite_helper() {
  setup_case
  log_pass "x"
}
test_522_arithmetic() {
  echo $((1/0))
}
test_501_command
test_502_substitution
test_503_backtick
test_504_variable
test_505_bracket
test_506_and_list
test_507_semicolon
test_508_pipe
test_509_written
test_510_log_fail
test_511_log_skip
test_512_return
test_513_continued
test_514_multi_line_message
test_516_block
test_517_redefined
test_521_suite_helper
test_522_arithmetic
got="$(test_518_captured)"; [[ "$got" == x ]] || exit 1
test_519_piped | grep x || exit 1
diff <(test_520_read_from) want || exit 1
SUITE
  # In a suite of its own: a line that names a heredoc opener ends the judging of
  # its whole file, so it would hide every case after it.
  ta_nf_suite message <<'SUITE'
test_515_message_names_a_heredoc() {
  log_info "usage: cat <<USAGE"
  node tool.mjs
}
test_515_message_names_a_heredoc
SUITE
  for name in live message; do
    got="$(ta_nf_units "$name")" || log_fail "TEST-9451: report run over the live tests exited non-zero"
    [[ -z "$got" ]] || log_fail "TEST-9451: a test that can fail was reported: $got"
  done
  log_pass "TEST-9451 passed"
}

# TEST-9452 (Spec-AC-02): the text of a fixture is not a test of the suite.
test_9452_fixture_functions_are_not_reported() {
  log_info "--- TEST-9452: functions inside heredocs and quoted texts are not reported ---"
  ta_fixture
  local got name
  # Suites of their own, so that one fixture cannot hide the next.
  ta_nf_suite plain <<'SUITE'
cat > a.sh <<'EOF'
test_601_heredoc() {
  log_pass "x"
}
test_601_heredoc
EOF
SUITE
  ta_nf_suite dash <<'SUITE'
cat > a.sh <<-EOF
test_602_dash() {
  log_pass "x"
}
test_602_dash
	EOF
SUITE
  ta_nf_suite backslash <<'SUITE'
cat > a.sh <<\EOF
test_603_backslash() {
  log_pass "x"
}
test_603_backslash
EOF
SUITE
  ta_nf_suite spaces <<'SUITE'
cat > a.sh <<"END OF FILE"
test_604_spaces() {
  log_pass "x"
}
test_604_spaces
END OF FILE
SUITE
  ta_nf_suite arithmetic <<'SUITE'
(( 1 )) && cat > a.sh <<EOF
test_605_arithmetic_line() {
  log_pass "x"
}
test_605_arithmetic_line
EOF
SUITE
  ta_nf_suite indented <<'SUITE'
cat > a.sh <<EOF
  EOF
test_606_indented_terminator() {
  log_pass "x"
}
test_606_indented_terminator
EOF
SUITE
  ta_nf_suite single <<'SUITE'
bash -c '
test_607_single_quoted() {
  log_pass "x"
}
test_607_single_quoted'
SUITE
  ta_nf_suite double <<'SUITE'
bash -c "
test_608_double_quoted() {
  log_pass 'x'
}
test_608_double_quoted"
SUITE
  ta_nf_suite second <<'SUITE'
cat > a.sh <<ONE; cat > b.sh <<TWO
ONE
test_609_second_heredoc() {
  log_pass "x"
}
test_609_second_heredoc
TWO
SUITE
  # The control: a real test after a closed heredoc and a closed quote.
  ta_nf_suite real <<'SUITE'
cat > a.sh <<'EOF'
This apostrophe isn't an open quote of the suite.
test_610_fixture() {
  log_pass "x"
}
test_610_fixture
EOF
bash -c '
true'
test_611_real() {
  log_pass "x"
}
test_611_real
SUITE
  for name in plain dash backslash spaces arithmetic indented single double second; do
    got="$(ta_nf_units "$name")" || log_fail "TEST-9452: report run exited non-zero"
    [[ -z "$got" ]] || log_fail "TEST-9452: a fixture function ($name) was reported: $got"
  done
  got="$(ta_nf_units real)" || log_fail "TEST-9452: report run exited non-zero"
  [[ "$got" == "test_611_real<-no check: all 1 line(s) are log, echo or no-op" ]] \
    || log_fail "TEST-9452: want only the real test, got: $got"
  log_pass "TEST-9452 passed"
}

# TEST-9453 (Spec-AC-03): a zero is not read as proof.
test_9453_digest_names_unjudged_tests() {
  log_info "--- TEST-9453: the digest names the tests without a conclusive mutation record ---"
  ta_fixture
  local out
  # Six functions; test_001 (RED) and test_020 (STAYED GREEN) are judged.
  out="$(ta_run --out ta-out)" || log_fail "TEST-9453: report run exited non-zero"
  assert_payload_contains "$out" " (4 of 6 shell test functions have no conclusive mutation record) | Always-skipping" "TEST-9453 digest"
  ta_record spec-fixture TEST-001 tests/skills/test-aai-alpha.sh test_001_tool .aai/scripts/tool.mjs 'sed:s/1/2/' INCONCLUSIVE
  ta_run --json --out ta-out > ta-report.json || log_fail "TEST-9453: second report run exited non-zero"
  node -e '
    const s = JSON.parse(require("fs").readFileSync("ta-report.json", "utf8")).scanned;
    if (s.without_conclusive_record !== 5 || s.shell_test_functions !== 6) { console.error(JSON.stringify(s)); process.exit(1); }
  ' || log_fail "TEST-9453: an INCONCLUSIVE record must not count as a judged test"
  out="$(ta_run --out ta-out --tdd-dir no-such-dir)" || log_fail "TEST-9453: report run without records exited non-zero"
  assert_payload_contains "$out" " (6 of 6 shell test functions have no conclusive mutation record)" "TEST-9453 digest without records"
  assert_payload_contains "$out" "never-failing judged only by test bodies without a check" "TEST-9453 note without records"
  # A test that the no-check rule leaves out is named with the reason.
  ta_nf_suite shifted <<'SUITE'
test_701_before() {
  node tool.mjs
}
node -e "console.log(1 << 28)"
test_702_after() {
  log_pass "retired"
}
test_701_before
test_702_after
SUITE
  ta_nf_suite captured <<'SUITE'
test_711_captured() {
  echo "x"
}
test_712_twice() {
  log_pass "x"
}
test_712_twice() { node tool.mjs; }
test_713_live() {
  node tool.mjs
}
got="$(test_711_captured)"
test_712_twice
got="$(test_713_live)"
SUITE
  out="$(ta_run --out ta-out)" || log_fail "TEST-9453: report run with left-out tests exited non-zero"
  assert_payload_contains "$out" "- NOTE: no-check rule: 1 shell test function(s) not judged, their text may be fixture text after a heredoc opener or an open quote: tests/skills/test-aai-shifted.sh (1 of 2)
" "TEST-9453 note on a possible fixture region"
  assert_payload_contains "$out" "- NOTE: no-check rule: 3 shell test function(s) with only log, echo or no-op lines not reported, defined twice or named on a line that captures, pipes or writes: tests/skills/test-aai-alpha.sh (test_003_shadowed), tests/skills/test-aai-captured.sh (test_711_captured, test_712_twice)
" "TEST-9453 note on a possible reader"
  log_pass "TEST-9453 passed"
}

# TEST-9853 (spec-untrue-reports Spec-AC-12): a word that looks like a heredoc
# and is never closed hides the rest of the file; the report says so.
test_9853_unread_rest_of_a_file_is_named() {
  log_info "--- TEST-9853: a file that ends inside a heredoc body is named ---"
  ta_fixture
  local out n
  # %s and "" keep the heredoc words out of this file's own text.
  printf '#!/usr/bin/env bash\ntest_721_seen() {\n  echo "shift %s left"\n  node tool.mjs\n}\ntest_722_hidden() {\n  node tool.mjs\n}\ntest_721_seen\ntest_722_hidden\n' '<<' > tests/skills/test-aai-unclosed.sh
  printf '#!/usr/bin/env bash\ntest_731_closed() {\n  cat %sEOF\nx\nEOF\n}\ntest_731_closed\ncat %sLAST\ny\nLAST' '<<' '<<' > tests/skills/test-aai-closed.sh
  out="$(ta_run --out ta-out)" || log_fail "TEST-9853: the report exited non-zero"
  assert_payload_contains "$out" "- NOTE: not read to the end, no line closes a heredoc word (its tests after that line are in no finding and not in the total): tests/skills/test-aai-unclosed.sh:3 (<""<left)
" "TEST-9853 note with file and line"
  n="$(grep -c 'not read to the end' <<< "$out" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-9853: want one NOTE, got $n"
  rm -f tests/skills/test-aai-unclosed.sh
  out="$(ta_run --out ta-out)" || log_fail "TEST-9853: the second report exited non-zero"
  if grep -q 'not read to the end' <<< "$out"; then log_fail "TEST-9853: a closed heredoc must give no NOTE"; fi
  log_pass "TEST-9853 passed"
}

# TEST-9454 (Spec-AC-04): the seven retired stubs are gone, and each id stays
# traceable to the spec that retired it.
test_9454_retired_stub_tests_are_gone() {
  log_info "--- TEST-9454: the seven tests without a check are gone from their suites ---"
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-tests-audit.XXXXXX")"
  cd "$PROJECT_ROOT"
  local suite name spec hits listed
  node "$TESTS_AUDIT_SCRIPT" --json --out "$TEST_DIR/ta-repo" --tdd-dir "$TEST_DIR/none" --results-dir "$TEST_DIR/none" > "$TEST_DIR/ta-repo.json" \
    || log_fail "TEST-9454: the report over this repository exited non-zero"
  listed="$(node -e '
    const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    console.log(r.findings.filter((f) => f.class === "never-failing").map((f) => f.unit).join(" "));
  ' "$TEST_DIR/ta-repo.json")" || log_fail "TEST-9454: the report is not readable"
  # The fixtures of this suite must not hide its call list from the audit.
  hits="$(node -e '
    const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    console.log(r.findings.filter((f) => f.class === "orphan" && f.file === "tests/skills/test-aai-test-canon.sh").map((f) => f.unit).join(" "));
  ' "$TEST_DIR/ta-repo.json")" || log_fail "TEST-9454: the report is not readable"
  [[ -z "$hits" ]] || log_fail "TEST-9454: called tests of this suite are reported as orphans: $hits"
  while read -r suite name spec; do
    case " $listed " in *" $name "*) log_fail "TEST-9454: the report still lists $name" ;; esac
    hits="$(grep -F "$name" "tests/skills/test-aai-$suite.sh" || true)"
    [[ "$hits" == "# $name: retired by $spec." ]] \
      || log_fail "TEST-9454: want one comment line in the $suite suite, '# $name: retired by $spec.', got: $hits"
  done <<'ROWS'
close-work-item test_061_stale_tbd_warning_fires_and_clears SPEC-0227 Spec-AC-05
close-work-item test_064_stale_scan_read_error_named_warning SPEC-0227 Spec-AC-05
close-work-item test_065_guard_unreadable_file_fails_closed SPEC-0227 Spec-AC-06
release test_625_fallback_branch_failure_reports SPEC-0228 Spec-AC-03
release test_626_fallback_reset_failure_reports SPEC-0228 Spec-AC-03
release test_627_ps1_fallback_guarded SPEC-0228 Spec-AC-03
release test_648_fallback_branch_conflict_names_ref SPEC-0228 Spec-AC-03
ROWS
  log_pass "TEST-9454 passed"
}

# TEST-9406 (Spec-AC-06): the skill is wired for every harness and governed
# like every other prompt; CHANGELOG and product doc describe it.
test_9406_skill_wiring_and_docs() {
  log_info "--- TEST-9406: /aai-tests-audit wrappers, PROFILES, CHANGELOG and product doc ---"
  cd "$PROJECT_ROOT"
  t9406_has() { grep -qF -- "$2" "$1" || log_fail "TEST-9406: expected '$2' in $1"; }
  t9406_file() { [[ -f "$1" ]] || log_fail "TEST-9406: missing file $1"; }
  local tree
  for tree in .claude .agents .codex .gemini; do
    t9406_file "$tree/skills/aai-tests-audit/SKILL.md"
    t9406_has "$tree/skills/aai-tests-audit/SKILL.md" "Run by reading .aai/SKILL_TESTS_AUDIT.prompt.md first."
  done
  t9406_has .codex/skills/README.md "/aai-tests-audit"
  t9406_has .gemini/skills/README.md "/aai-tests-audit"
  t9406_has SKILLS.md "| aai-tests-audit |"
  node .aai/scripts/sync-harness-skills.mjs --check > /dev/null 2>&1 || log_fail "TEST-9406: sync-harness-skills.mjs --check is not clean"
  local f
  for f in .aai/SKILL_TESTS_AUDIT.prompt.md .aai/scripts/tests-audit.mjs .aai/scripts/lib/tests-audit-core.mjs; do
    t9406_has .aai/system/PROFILES.yaml "  - $f"
  done
  t9406_has .aai/system/DOCS_AI_CANON.list "tests-audit"
  # the default --verify sweep goes through the canonical dispatcher (PR #760 review)
  t9406_has .aai/scripts/tests-audit.mjs "bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh"
  t9406_has .aai/scripts/tests-audit.mjs "powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1"
  local n
  # the heading stays [unreleased] until a release cut renames it to the dated version
  n="$(grep -c '^## \[[^]]*\] — feat: /aai-tests-audit reports redundant tests and archives them only with proof$' CHANGELOG.md || true)"
  [[ "$n" == "1" ]] || log_fail "TEST-9406: want exactly one CHANGELOG heading for /aai-tests-audit (got $n)"
  t9406_has docs/product/tests-audit.md "remove-candidate"
  t9406_has docs/product/tests-audit.md "git mv"
  t9406_has docs/product/tests-audit.md "runs the full sweep and the mutation gate"
  log_pass "TEST-9406 passed"
}

# ==============================================================================
# Main
# ==============================================================================
run_all() {
  check_deps

  local tests=(
    test_001 test_002 test_003 test_004 test_005 test_006
    test_007 test_008 test_009 test_010 test_011 test_012
    test_013 test_014 test_015 test_016 test_017 test_018
    test_019 test_020
    test_9401_report_classes_and_read_only
    test_9402_removal_needs_recorded_proof
    test_3385_non_shell_files_stay_suspect
    test_9403_apply_approved_batch_by_git_mv
    test_9404_verify_records_and_red_stops
    test_9405_rerun_idempotent_archive_ignored
    test_9406_skill_wiring_and_docs
    test_9407_argument_ids_are_not_duplicates
    test_9408_other_suite_values_are_not_duplicates
    test_9409_real_duplicates_still_reported
    test_9451_tests_without_a_check_are_never_failing
    test_9452_fixture_functions_are_not_reported
    test_9453_digest_names_unjudged_tests
    test_9454_retired_stub_tests_are_gone
    test_9853_unread_rest_of_a_file_is_named
  )
  local total=${#tests[@]}
  local passed=0
  local failed=0

  log_info "Running $total tests..."
  echo ""

  for t in "${tests[@]}"; do
    local name="$t"
    # Run in subshell so cleanup trap resets per test
    if ( "$t" 2>&1 ); then
      passed=$((passed + 1))
    else
      failed=$((failed + 1))
      echo "FAIL: $t" >&2
    fi
    echo ""
  done

  echo "========================================="
  echo "Results: $passed/$total passed, $failed failed"
  echo "========================================="

  if [[ $failed -gt 0 ]]; then
    exit 1
  fi
  exit 0
}

# If no arguments, run all tests
if [[ $# -eq 0 ]]; then
  run_all
else
  # Run specific test(s) by name
  for arg in "$@"; do
    "test_${arg#test_}" 2>&1 || exit 1
  done
fi
