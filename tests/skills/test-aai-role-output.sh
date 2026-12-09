#!/usr/bin/env bash
#
# Test: role-output-contracts — deterministic EXPECT validation of dispatched-
# role result blocks (docs/specs/SPEC-0094-spec-role-output-contracts.md).
#
# Verifies .aai/scripts/check-role-output.mjs (LAST subagent_result fence
# extraction, six EXPECT postconditions, machine-parseable
# ROLE-OUTPUT-VIOLATION lines, exit 0 clean / 1 on any violation),
# determinism + zero-dep (Spec-AC-02), the duration/timestamp/future-started
# timing rules (Spec-AC-03), and the CONTRACT/PROTOCOL canon wiring
# (Spec-AC-04). Implements TEST-001..010, TEST-013, TEST-014 from the frozen
# spec (TEST-011/012/015 are covered by other suites/CI, see spec Test Plan).
#
# Bash-3.2 safe (no associative arrays, no `mapfile`) — macOS default shell.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

TEST_NAME="aai-role-output"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CHECKER="$PROJECT_ROOT/.aai/scripts/check-role-output.mjs"
FIXTURES_DIR="$PROJECT_ROOT/tests/fixtures/role-outputs"
CONTRACT_DOC="$PROJECT_ROOT/.aai/SUBAGENT_CONTRACT.md"
PROTOCOL_DOC="$PROJECT_ROOT/.aai/SUBAGENT_PROTOCOL.md"

TMP_ROOT=""
CHECK_CWD=""

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixtures under $TMP_ROOT"
    return 0
  fi
  if [[ -n "${TMP_ROOT:-}" && -d "$TMP_ROOT" ]]; then
    rm -rf "$TMP_ROOT"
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
  [[ -f "$CHECKER" ]] || log_fail "checker script not found: $CHECKER"
  [[ -d "$FIXTURES_DIR" ]] || log_fail "fixtures dir not found: $FIXTURES_DIR"
  TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aai-role-output-test.XXXXXX")"
  log_pass "Dependencies checked"
}

# Run the checker; never aborts the suite on non-zero exit (callers inspect
# $? and $out deliberately).
runcheck() {
  # The outcome checker binds a PASS report's intake/spec to the scope it
  # claims (TEST-013 in aai-outcome-backcheck). These fixtures deliberately
  # cite fixture documents rather than the live CHANGE-0068/SPEC-0094 pair,
  # so the suite names that pair explicitly; a real Validation leaves both
  # unset and the checker reads STATE's focus instead.
  local arg has_binding=0
  for arg in "$@"; do
    [[ "$arg" == '--outcome-intake' || "$arg" == '--outcome-spec' ]] && { has_binding=1; break; }
  done
  # factory-round-cap D-SWEEP: a Validation PASS is refused while the repository's full sweep is owed, and
  # the shipping repository's EVENTS say so for every fixture scope. The checker therefore runs in a scratch
  # working directory that holds the fixtures and no tests/skills/test-framework.sh (sweep not applicable).
  if [[ -z "$CHECK_CWD" ]]; then
    CHECK_CWD="$TMP_ROOT/check-cwd"
    mkdir -p "$CHECK_CWD/tests/fixtures"
    cp -R "$FIXTURES_DIR" "$CHECK_CWD/tests/fixtures/role-outputs"
  fi
  if [[ "$has_binding" -eq 1 ]]; then
    (cd "$CHECK_CWD" && node "$CHECKER" "$@")
  else
    (cd "$CHECK_CWD" && node "$CHECKER" "$@" \
      --outcome-intake tests/fixtures/role-outputs/outcome-intake.md \
      --outcome-spec tests/fixtures/role-outputs/outcome-spec.md)
  fi
}

# --- TEST-001 — every VALID fixture -> exit 0, zero violation lines ----------
test_001_valid_fixtures() {
  log_info "TEST-001: every VALID fixture (4 role classes) -> exit 0, no violation lines..."
  local f out rc
  for f in "$FIXTURES_DIR"/*-valid.md; do
    grep -qF 'subagent_result:' "$f" || continue
    set +e
    out="$(runcheck --file "$f" --now 2026-06-01T00:00:00Z)"; rc=$?
    set -e
    [[ "$rc" -eq 0 ]] || log_fail "$(basename "$f") expected exit 0, got $rc; output: $out"
    [[ -z "$out" ]] || log_fail "$(basename "$f") expected zero output on a clean run, got: $out"
  done
  log_pass "TEST-001 all valid fixtures accepted"
}

# --- TEST-002 — every VIOLATING fixture -> exit 1 with its expected code -----
test_002_violating_fixtures() {
  log_info "TEST-002: every VIOLATING fixture -> exit 1 with the expected ROLE-OUTPUT-VIOLATION code..."
  local out rc
  set +e
  out="$(runcheck --file "$FIXTURES_DIR/implementation-violating.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "implementation-violating.md expected exit 1, got $rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-MISSING-FIELD" "implementation-violating.md expected E-MISSING-FIELD, got: $out"

  set +e
  out="$(runcheck --file "$FIXTURES_DIR/validation-violating.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "validation-violating.md expected exit 1, got $rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-BAD-STATUS" "validation-violating.md expected E-BAD-STATUS, got: $out"

  set +e
  out="$(runcheck --file "$FIXTURES_DIR/review-violating.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "review-violating.md expected exit 1, got $rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-NO-EVIDENCE" "review-violating.md expected E-NO-EVIDENCE, got: $out"

  set +e
  out="$(runcheck --file "$FIXTURES_DIR/planning-violating.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "planning-violating.md expected exit 1, got $rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-BAD-TIMESTAMP" "planning-violating.md expected E-BAD-TIMESTAMP, got: $out"

  log_pass "TEST-002 all violating fixtures rejected with their expected code"
}

# --- TEST-003 — valid block + EXTRA unknown fields still passes (core-only) --
test_003_extra_fields_ignored() {
  log_info "TEST-003: a valid block carrying EXTRA unknown fields still passes..."
  local msg="$TMP_ROOT/extra-fields.md"
  cat > "$msg" <<'EOF'
Done.

```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-01-05T00:00:00Z
  ended_utc: 2026-01-05T00:01:00Z
  duration_seconds: 60
  retry_count: 2
  model_id: claude-opus-4-8
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
      latency_ms: 12
  files_changed: []
  blockers: []
  notes: >-
    a multi-line extension field the checker must never choke on
```
EOF
  local out rc
  set +e
  out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "extra-field block expected exit 0, got $rc; output: $out"
  [[ -z "$out" ]] || log_fail "extra-field block expected zero output, got: $out"
  log_pass "TEST-003 extra extension fields ignored (required core validated only)"
}

# --- TEST-004 — two fences: only the LAST is validated -----------------------
test_004_last_fence_wins() {
  log_info "TEST-004: two subagent_result fences present -> only the LAST is validated..."
  local bad_then_good="$TMP_ROOT/last-valid.md"
  cat > "$bad_then_good" <<'EOF'
Template skeleton echoed earlier in the message (invalid, missing fields):

```yaml
subagent_result:
  role: Implementation
  status: PASS
```

Actual result block:

```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-01-06T00:00:00Z
  ended_utc: 2026-01-06T00:01:00Z
  duration_seconds: 60
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
  files_changed: []
  blockers: []
```
EOF
  local out rc
  set +e
  out="$(runcheck --file "$bad_then_good" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "last-valid case expected exit 0 (last fence wins), got $rc; output: $out"

  local good_then_bad="$TMP_ROOT/last-invalid.md"
  cat > "$good_then_bad" <<'EOF'
Draft (valid, discarded):

```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-01-06T00:00:00Z
  ended_utc: 2026-01-06T00:01:00Z
  duration_seconds: 60
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
  files_changed: []
  blockers: []
```

Final (invalid, bad status):

```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: DONE
  started_utc: 2026-01-06T00:00:00Z
  ended_utc: 2026-01-06T00:01:00Z
  duration_seconds: 60
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
  files_changed: []
  blockers: []
```
EOF
  set +e
  out="$(runcheck --file "$good_then_bad" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "last-invalid case expected exit 1 (last fence wins), got $rc"
  assert_payload_contains "$out" "E-BAD-STATUS" "last-invalid case expected E-BAD-STATUS, got: $out"
  log_pass "TEST-004 LAST fence wins in both directions"
}

# --- TEST-005 — two consecutive runs -> byte-identical stdout + exit ---------
test_005_determinism() {
  log_info "TEST-005: two consecutive runs on the same input -> byte-identical stdout + exit code..."
  local f="$FIXTURES_DIR/implementation-valid.md"
  local out1 out2 rc1 rc2
  set +e
  out1="$(runcheck --file "$f" --now 2026-06-01T00:00:00Z)"; rc1=$?
  out2="$(runcheck --file "$f" --now 2026-06-01T00:00:00Z)"; rc2=$?
  set -e
  [[ "$rc1" -eq "$rc2" ]] || log_fail "exit codes differ across runs: $rc1 vs $rc2"
  [[ "$out1" == "$out2" ]] || log_fail "stdout differs across runs"

  # Same probe against a violating fixture (non-empty output path).
  f="$FIXTURES_DIR/validation-violating.md"
  set +e
  out1="$(runcheck --file "$f" --now 2026-06-01T00:00:00Z)"; rc1=$?
  out2="$(runcheck --file "$f" --now 2026-06-01T00:00:00Z)"; rc2=$?
  set -e
  [[ "$rc1" -eq "$rc2" ]] || log_fail "violating-fixture exit codes differ across runs: $rc1 vs $rc2"
  [[ "$out1" == "$out2" ]] || log_fail "violating-fixture stdout differs across runs"
  log_pass "TEST-005 byte-identical stdout + exit code across two runs"
}

# --- TEST-006 — no network/model import; no package.json; plain node --------
test_006_zero_dep() {
  log_info "TEST-006: no network/model import in checker; no package.json added; runs on plain node..."
  if grep -nE "require\(['\"](https?|http|net|dgram|tls)['\"]\)|from ['\"](https?|http|net|dgram|tls)['\"]|fetch\(|XMLHttpRequest|anthropic|openai" "$CHECKER" >/dev/null 2>&1; then
    log_fail "checker references a network/model API"
  fi
  local import_lines non_stdlib
  import_lines="$(grep -E "^import .* from ['\"]" "$CHECKER" || true)"
  [[ -n "$import_lines" ]] || log_fail "checker has no import statements to verify (unexpected)"
  non_stdlib="$(echo "$import_lines" | grep -vE "from ['\"]node:|from ['\"]\./(validation-outcome-check|round-budget|lib/check-binding)\.mjs['\"]" || true)"
  [[ -z "$non_stdlib" ]] || log_fail "checker imports an unapproved module: $non_stdlib"
  [[ "$(echo "$import_lines" | grep -c "from './validation-outcome-check.mjs'" || true)" -eq 1 ]] \
    || log_fail "checker must import exactly the shared local outcome checker"
  [[ ! -f "$PROJECT_ROOT/.aai/scripts/package.json" ]] \
    || log_fail "no package.json/manifest may be added for the checker"
  [[ ! -f "$PROJECT_ROOT/package.json" ]] \
    || log_fail "repo root package.json unexpectedly present"
  # Plain node invocation (no env, no flags beyond the CLI's own args) works.
  local out rc
  set +e
  out="$(env -i PATH="$PATH" node "$CHECKER" --file "$FIXTURES_DIR/implementation-valid.md" --now 2026-06-01T00:00:00Z 2>&1)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "plain env-stripped node run failed: $out"
  log_pass "TEST-006 zero-dep, LLM-free, plain-node confirmed"
}

# --- TEST-007 — duration tolerance accepted / rejected -----------------------
test_007_duration_tolerance() {
  log_info "TEST-007: duration within +/-1s accepted; beyond tolerance -> E-BAD-DURATION..."
  local within="$TMP_ROOT/duration-within.md" beyond="$TMP_ROOT/duration-beyond.md"
  cat > "$within" <<'EOF'
```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-01-07T00:00:00Z
  ended_utc: 2026-01-07T00:01:00Z
  duration_seconds: 61
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
  files_changed: []
  blockers: []
```
EOF
  cat > "$beyond" <<'EOF'
```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-01-07T00:00:00Z
  ended_utc: 2026-01-07T00:01:00Z
  duration_seconds: 65
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
  files_changed: []
  blockers: []
```
EOF
  local out rc
  set +e
  out="$(runcheck --file "$within" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "duration off by exactly 1s must be accepted, got rc=$rc output: $out"

  set +e
  out="$(runcheck --file "$beyond" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "duration off by 5s must be rejected, got rc=$rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-BAD-DURATION" "expected E-BAD-DURATION, got: $out"
  log_pass "TEST-007 duration +/-1s tolerance enforced"
}

# --- TEST-008 — malformed (non-ISO-8601) timestamp -> E-BAD-TIMESTAMP --------
test_008_bad_timestamp() {
  log_info "TEST-008: malformed timestamp -> E-BAD-TIMESTAMP..."
  local out rc
  set +e
  out="$(runcheck --file "$FIXTURES_DIR/planning-violating.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "expected exit 1, got $rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-BAD-TIMESTAMP" "expected E-BAD-TIMESTAMP, got: $out"

  # A non-UTC offset (missing explicit Z/+00:00) must also be rejected.
  local offset="$TMP_ROOT/offset-timestamp.md"
  cat > "$offset" <<'EOF'
```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-01-07T02:00:00+02:00
  ended_utc: 2026-01-07T00:01:00Z
  duration_seconds: 60
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
  files_changed: []
  blockers: []
```
EOF
  set +e
  out="$(runcheck --file "$offset" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "non-UTC offset timestamp must be rejected, got rc=$rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-BAD-TIMESTAMP" "expected E-BAD-TIMESTAMP for non-UTC offset, got: $out"
  log_pass "TEST-008 malformed / non-UTC timestamps rejected"
}

# --- TEST-009 — missing field / bad status / no-integer-evidence bundle -----
test_009_field_bundle() {
  log_info "TEST-009: missing field -> E-MISSING-FIELD; bad status -> E-BAD-STATUS; no integer exit_code -> E-NO-EVIDENCE..."
  local out rc

  set +e
  out="$(runcheck --file "$FIXTURES_DIR/implementation-violating.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "missing-field fixture expected exit 1, got $rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-MISSING-FIELD" "expected E-MISSING-FIELD, got: $out"

  set +e
  out="$(runcheck --file "$FIXTURES_DIR/validation-violating.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "bad-status fixture expected exit 1, got $rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-BAD-STATUS" "expected E-BAD-STATUS, got: $out"

  # Empty evidence list (no entries at all) -> E-NO-EVIDENCE.
  local empty_ev="$TMP_ROOT/empty-evidence.md"
  cat > "$empty_ev" <<'EOF'
```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-01-08T00:00:00Z
  ended_utc: 2026-01-08T00:01:00Z
  duration_seconds: 60
  evidence: []
  files_changed: []
  blockers: []
```
EOF
  set +e
  out="$(runcheck --file "$empty_ev" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "empty-evidence fixture expected exit 1, got $rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-NO-EVIDENCE" "expected E-NO-EVIDENCE for empty evidence list, got: $out"

  log_pass "TEST-009 missing-field / bad-status / no-evidence bundle"
}

# --- TEST-010 — CONTRACT EXPECT pointer (<=90 lines); PROTOCOL step 1 --------
# Hard cap re-based 60 -> 90 by spec-the-subagent-contract-omits-the-hazards D1
# (the Standing hazards section is subagent-binding payload that was previously
# retyped per dispatch; moving it here lowers the per-spawn cost the cap exists
# to control). TEST-020's >=6-line headroom guard re-bases with it, to 84.
test_010_canon_wiring() {
  log_info "TEST-010: CONTRACT <=90 lines + EXPECT pointer; PROTOCOL step 1 names the mandatory checker invocation + reject-and-re-prompt-once..."
  [[ -f "$CONTRACT_DOC" ]] || log_fail "missing .aai/SUBAGENT_CONTRACT.md"
  [[ -f "$PROTOCOL_DOC" ]] || log_fail "missing .aai/SUBAGENT_PROTOCOL.md"

  local n
  n="$(wc -l < "$CONTRACT_DOC" | tr -d ' ')"
  [[ "$n" -le 90 ]] || log_fail "SUBAGENT_CONTRACT.md must stay <=90 lines (got $n)"
  grep -qF "check-role-output.mjs" "$CONTRACT_DOC" \
    || log_fail "SUBAGENT_CONTRACT.md must name check-role-output.mjs"
  grep -qiF "EXPECT" "$CONTRACT_DOC" \
    || log_fail "SUBAGENT_CONTRACT.md must carry a grep-able EXPECT pointer"

  grep -qF "check-role-output.mjs" "$PROTOCOL_DOC" \
    || log_fail "SUBAGENT_PROTOCOL.md must name check-role-output.mjs"
  grep -qiE "reject.and.re.prompt" "$PROTOCOL_DOC" \
    || log_fail "SUBAGENT_PROTOCOL.md must document the reject-and-re-prompt-once rule"
  local step1
  step1="$(awk '/^## Merge protocol/{f=1} f && /^2\. Evaluate overall status/{exit} f' "$PROTOCOL_DOC")"
  assert_payload_contains "$step1" "check-role-output.mjs" "the mandatory checker invocation must live in merge-protocol STEP 1 (before step 2), got step-1 text:"$'\n'"$step1"
  local flag
  for flag in --proof-root --proof-head --proof-base --outcome-intake --outcome-spec; do
    assert_payload_contains "$step1" "$flag" "mandatory checker STEP 1 does not bind $flag"
  done
  grep -qF "300 seconds in the future" "$PROTOCOL_DOC" \
    || log_fail "SEAM-2: PROTOCOL must still document the 300s future-timestamp rule"
  log_pass "TEST-010 canon wiring: CONTRACT $n lines + EXPECT pointer; PROTOCOL step 1 mandatory invocation"
}

# --- TEST-020 — CONTRACT headroom guard (<=84 lines, >=6 below the 90 cap) ----
# Guards against the zero-headroom trap where the CONTRACT sits exactly at the
# hard line cap and the next clause addition silently breaches it. This is a
# stricter sibling of TEST-010's hard cap (which stays intact).
#
# Re-based 54 -> 84 alongside the hard cap's 60 -> 90
# (spec-the-subagent-contract-omits-the-hazards D1). The GUARD, not just the
# number, is what matters: the >=6-line relation to the hard cap is preserved
# exactly, so the trap this arm was written for stays closed at the new base.
test_020_contract_headroom() {
  log_info "TEST-020: CONTRACT <=84 lines (>=6-line headroom below the 90 cap)..."
  [[ -f "$CONTRACT_DOC" ]] || log_fail "missing .aai/SUBAGENT_CONTRACT.md"
  local n
  n="$(wc -l < "$CONTRACT_DOC" | tr -d ' ')"
  [[ "$n" -le 84 ]] \
    || log_fail "SUBAGENT_CONTRACT.md must stay <=84 lines for >=6-line headroom below the 90 cap (got $n)"
  log_pass "TEST-020 CONTRACT headroom: $n lines (<=84, >=6 below the 90 cap)"
}

# --- TEST-013 — started_utc >300s ahead of --now -> E-FUTURE-STARTED ---------
test_013_future_started() {
  log_info "TEST-013: started_utc >300s ahead of --now -> E-FUTURE-STARTED; PROTOCOL still documents 300s (SEAM-2)..."
  local future="$TMP_ROOT/future-started.md"
  cat > "$future" <<'EOF'
```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-06-01T00:10:01Z
  ended_utc: 2026-06-01T00:15:01Z
  duration_seconds: 300
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
  files_changed: []
  blockers: []
```
EOF
  local out rc
  set +e
  out="$(runcheck --file "$future" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "started_utc 601s ahead of --now must be rejected, got rc=$rc"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-FUTURE-STARTED" "expected E-FUTURE-STARTED, got: $out"

  # Exactly at the 300s boundary must still be accepted (>300s rejects, not >=).
  local boundary="$TMP_ROOT/boundary-started.md"
  cat > "$boundary" <<'EOF'
```yaml
subagent_result:
  scope: role-output-contracts
  role: Implementation
  status: PASS
  started_utc: 2026-06-01T00:05:00Z
  ended_utc: 2026-06-01T00:10:00Z
  duration_seconds: 300
  evidence:
    - command: echo ok
      exit_code: 0
      output_snippet: "ok"
  files_changed: []
  blockers: []
```
EOF
  set +e
  out="$(runcheck --file "$boundary" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "started_utc exactly 300s ahead must be accepted (boundary), got rc=$rc output: $out"

  grep -qF "300 seconds in the future" "$PROTOCOL_DOC" \
    || log_fail "SEAM-2: PROTOCOL must document the SAME 300s future-timestamp threshold"
  log_pass "TEST-013 future-started rejection at >300s; SEAM-2 threshold match confirmed"
}

# --- TEST-014 — SEAM-1: canonical CONTRACT skeleton, filled, passes ----------
test_014_seam1_contract_skeleton() {
  log_info "TEST-014: SEAM-1 — canonical subagent_result skeleton from SUBAGENT_CONTRACT.md, filled with valid values, passes the checker..."
  local body="$TMP_ROOT/seam1-body.yaml"
  awk '/^```yaml$/{f=1;next} /^```$/{if(f){exit}} f' "$CONTRACT_DOC" > "$body"
  [[ -s "$body" ]] || log_fail "could not extract the fenced yaml block from SUBAGENT_CONTRACT.md"
  grep -qF "subagent_result:" "$body" || log_fail "extracted CONTRACT skeleton does not start with subagent_result:"

  # Anchored on the KEY prefix (not the placeholder text) so the two
  # identically-worded started_utc/ended_utc placeholders resolve to distinct
  # values instead of colliding — plain text substitution would give both
  # fields the same timestamp and manufacture a spurious E-BAD-DURATION.
  sed -i.bak \
    -e 's/^  scope: .*/  scope: seam1-test/' \
    -e 's/^  role: .*/  role: Implementation/' \
    -e 's/^  status: .*/  status: PASS/' \
    -e 's/^  started_utc: .*/  started_utc: 2026-01-09T00:00:00Z/' \
    -e 's/^  ended_utc: .*/  ended_utc: 2026-01-09T00:01:00Z/' \
    -e 's/^  duration_seconds: .*/  duration_seconds: 60/' \
    -e 's/^    - command: .*/    - command: echo ok/' \
    -e 's/^      exit_code: .*/      exit_code: 0/' \
    -e 's/^      output_snippet: .*/      output_snippet: ok/' \
    -e 's/^    - <relative path>/    - some\/file.txt/' \
    -e 's/^    - <description of any blocker.*/    - none/' \
    -e 's|^    - <fully-substituted node .aai/scripts/state.mjs.*|    - node .aai/scripts/state.mjs set-phase --ref seam1-test --phase validation --status in_progress|' \
    "$body"
  rm -f "$body.bak"

  local msg="$TMP_ROOT/seam1-msg.md"
  {
    echo "SEAM-1 probe: canonical CONTRACT skeleton filled with valid sample values."
    echo ""
    echo '```yaml'
    cat "$body"
    echo '```'
  } > "$msg"

  local out rc
  set +e
  out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "SEAM-1 filled CONTRACT skeleton expected exit 0, got $rc; output: $out; body:"$'\n'"$(cat "$body")"
  log_pass "TEST-014 SEAM-1: filled CONTRACT skeleton passes the checker"
}

# === R05 (CHANGE-0113 D2 probe) — Planning may not claim a VALIDATION verdict ==
#
# The disposition row R05 reads "Do not claim PASS." Taken literally that is
# unimplementable: `status: PASS` is the CONTRACT's own role-run outcome and
# every Planning block in this repo (see planning-valid.md) legitimately uses
# it — it means "my run completed", not "the work is validated". The honest,
# checkable rule is the one the prose was actually written against: a Planning
# block must not record a VALIDATION VERDICT — `last_validation`, `validation`,
# `validation_status`, `validation_verdict`, `verdict`. Those belong to
# Validation, on evidence Planning does not yet have.

# --- TEST-021 — a Planning block carrying a validation verdict is rejected ----
test_021_planning_verdict_rejected() {
  log_info "TEST-021: a Planning result block claiming a VALIDATION verdict -> E-PLANNING-VERDICT..."
  local out rc
  set +e
  out="$(runcheck --file "$FIXTURES_DIR/planning-verdict-violating.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "planning-verdict-violating.md expected exit 1, got $rc; output: $out"
  assert_payload_contains "$out" "ROLE-OUTPUT-VIOLATION: E-PLANNING-VERDICT" "expected E-PLANNING-VERDICT, got: $out"
  assert_payload_contains "$out" "last_validation" "the violation line must name the offending field, got: $out"

  # every reserved verdict field, and a lowercase role spelling
  local key msg
  for key in validation validation_status validation_verdict verdict; do
    msg="$TMP_ROOT/planning-$key.md"
    {
      echo '```yaml'
      echo 'subagent_result:'
      echo '  scope: s'
      echo '  role: planning'
      echo '  status: PASS'
      echo '  started_utc: 2026-01-07T00:00:00Z'
      echo '  ended_utc: 2026-01-07T00:01:00Z'
      echo '  duration_seconds: 60'
      echo "  $key: pass"
      echo '  evidence:'
      echo '    - command: echo ok'
      echo '      exit_code: 0'
      echo '  files_changed: []'
      echo '  blockers: []'
      echo '```'
    } > "$msg"
    set +e
    out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
    set -e
    [[ "$rc" -eq 1 ]] || log_fail "Planning block with '$key' expected exit 1, got $rc"
    assert_payload_contains "$out" "E-PLANNING-VERDICT" "Planning block with '$key' expected E-PLANNING-VERDICT, got: $out"
  done
  log_pass "TEST-021 Planning blocks claiming a validation verdict are rejected (5 field spellings, case-insensitive role)"
}

# --- TEST-022 — negative controls: what must STILL pass ----------------------
test_022_planning_verdict_controls() {
  log_info "TEST-022: status PASS in Planning stays legal; verdict fields stay legal for Validation..."
  local out rc
  # (a) the shipped planning-valid.md (status: PASS, no verdict field) passes.
  set +e
  out="$(runcheck --file "$FIXTURES_DIR/planning-valid.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "planning-valid.md (status: PASS, no verdict field) must still pass, got $rc: $out"

  # (b) the SAME verdict field in a VALIDATION block is legitimate.
  local msg="$TMP_ROOT/validation-verdict-ok.md"
  cat > "$msg" <<'EOF'
```yaml
subagent_result:
  scope: role-output-contracts
  role: Validation
  status: PASS
  started_utc: 2026-01-07T00:00:00Z
  ended_utc: 2026-01-07T00:01:00Z
  duration_seconds: 60
  last_validation: pass
  evidence:
    - command: echo ok
      exit_code: 0
  files_changed: []
  blockers: []
  outcome_report: tests/fixtures/role-outputs/outcome-report-valid.md
  state_update_commands:
    - node .aai/scripts/state.mjs set-validation --status pass --ref role-output-contracts --evidence tests/fixtures/role-outputs/outcome-report-valid.md
    - node .aai/scripts/orchestration-dispatch.mjs --human --confirm
```
EOF
  set +e
  out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "a Validation block recording last_validation must pass, got $rc: $out"

  # (c) a Planning block with an unrelated extension field still passes
  # (E-PLANNING-VERDICT must not become a whitelist on Planning).
  msg="$TMP_ROOT/planning-extension-ok.md"
  cat > "$msg" <<'EOF'
```yaml
subagent_result:
  scope: s
  role: Planning
  status: PASS
  started_utc: 2026-01-07T00:00:00Z
  ended_utc: 2026-01-07T00:01:00Z
  duration_seconds: 60
  spec_path: docs/specs/SPEC-DRAFT-x.md
  freeze_status: frozen
  evidence:
    - command: echo ok
      exit_code: 0
  files_changed: []
  blockers: []
```
EOF
  set +e
  out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "a Planning block with unrelated extension fields must pass, got $rc: $out"
  log_pass "TEST-022 negative controls: Planning status PASS, Validation verdicts, and Planning extension fields all still pass"
}

# --- TEST-023 — Validation PASS requires an admissible outcome report --------
test_023_validation_pass_requires_outcome_report() {
  log_info "TEST-023: Validation PASS without outcome_report is refused at the real handoff..."
  local msg="$TMP_ROOT/validation-pass-no-outcome.md" out rc sentinel="$TMP_ROOT/state-command-ran"
  cat > "$msg" <<'EOF'
```yaml
subagent_result:
  scope: original-request-outcome-backcheck
  role: Validation
  status: PASS
  started_utc: 2026-01-07T00:00:00Z
  ended_utc: 2026-01-07T00:01:00Z
  duration_seconds: 60
  evidence:
    - command: echo validated
      exit_code: 0
  files_changed: []
  blockers: []
  state_update_commands:
    - touch STATE_COMMAND_SENTINEL
```
EOF
  replace_fixture_token() {
    local file=$1 token=$2 replacement=$3
    node - "$file" "$token" "$replacement" <<'NODE'
const fs = require('node:fs');
const [file, token, replacement] = process.argv.slice(2);
const source = fs.readFileSync(file, 'utf8');
if (!source.includes(token)) {
  console.error(`fixture token not found: ${token}`);
  process.exit(1);
}
fs.writeFileSync(file, source.replace(token, replacement));
NODE
  }
  local missing_token_probe="$TMP_ROOT/missing-token-probe.txt"
  printf 'token absent\n' > "$missing_token_probe"
  set +e
  replace_fixture_token "$missing_token_probe" MISSING_TOKEN replacement >/dev/null 2>&1; rc=$?
  set -e
  [[ "$rc" -ne 0 ]] || log_fail "fixture token replacement must fail when the token is absent"
  replace_fixture_token "$msg" STATE_COMMAND_SENTINEL "$sentinel"
  set +e
  out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "Validation PASS without outcome_report expected exit 1, got $rc; output: $out"
  assert_payload_contains "$out" "E-OUTCOME-REPORT" \
    "Validation PASS without outcome_report expected E-OUTCOME-REPORT, got: $out"
  [[ ! -e "$sentinel" ]] || log_fail "role-output checker executed a returned state command"

  # The shipped real report is the positive control.
  set +e
  out="$(runcheck --file "$FIXTURES_DIR/validation-valid.md" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "Validation PASS with admissible outcome_report expected exit 0, got $rc: $out"

  # A present report whose bytes no longer match its evidence is rejected at
  # E-OUTCOME-REPORT, after the enclosing result is otherwise valid.
  local poisoned_report="$TMP_ROOT/poisoned-outcome.md" poisoned_result="$TMP_ROOT/poisoned-result.md" undefined_ac_report="$TMP_ROOT/undefined-ac-outcome.md" undefined_ac_result="$TMP_ROOT/undefined-ac-result.md" example_report="$TMP_ROOT/example-outcome.md" example_result="$TMP_ROOT/example-result.md" unclosed_report="$TMP_ROOT/unclosed-outcome.md" unclosed_result="$TMP_ROOT/unclosed-result.md"
  cp "$FIXTURES_DIR/outcome-report-valid.md" "$poisoned_report"
  replace_fixture_token "$poisoned_report" \
    '984bc58aed2fd7c5669bae60fec4dcdbbab73b06545e25f216ae136c630ec667' \
    'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff'
  cp "$FIXTURES_DIR/validation-valid.md" "$poisoned_result"
  replace_fixture_token "$poisoned_result" 'tests/fixtures/role-outputs/outcome-report-valid.md' "$poisoned_report"
  set +e
  out="$(runcheck --file "$poisoned_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "poisoned outcome report expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-OUTCOME-REPORT" "poisoned report expected E-OUTCOME-REPORT, got: $out"

  cp "$FIXTURES_DIR/outcome-report-valid.md" "$undefined_ac_report"
  replace_fixture_token "$undefined_ac_report" '"Spec-AC-01"' '"Spec-AC-999"'
  cp "$FIXTURES_DIR/validation-valid.md" "$undefined_ac_result"
  replace_fixture_token "$undefined_ac_result" 'tests/fixtures/role-outputs/outcome-report-valid.md' "$undefined_ac_report"
  set +e
  out="$(runcheck --file "$undefined_ac_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "undefined Spec-AC outcome report expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-OUTCOME-REPORT" "undefined Spec-AC report expected E-OUTCOME-REPORT, got: $out"
  assert_payload_contains "$out" "references undefined Spec-AC: Spec-AC-999" "undefined Spec-AC reason missing: $out"

  # The actual Validation handoff must not treat an outer Markdown example as
  # authority, and must reject a second unfinished outcome fence.
  node - "$FIXTURES_DIR/outcome-report-valid.md" "$example_report" "$unclosed_report" <<'NODE'
const fs = require('node:fs');
const [source, example, unclosed] = process.argv.slice(2);
const report = fs.readFileSync(source, 'utf8');
fs.writeFileSync(example, `\`\`\`\`markdown\n${report}\`\`\`\`\n`);
fs.writeFileSync(unclosed, `${report}\n\`\`\`aai-outcome-v1\n{"version":1}\n`);
NODE
  cp "$FIXTURES_DIR/validation-valid.md" "$example_result"
  cp "$FIXTURES_DIR/validation-valid.md" "$unclosed_result"
  replace_fixture_token "$example_result" 'tests/fixtures/role-outputs/outcome-report-valid.md' "$example_report"
  replace_fixture_token "$unclosed_result" 'tests/fixtures/role-outputs/outcome-report-valid.md' "$unclosed_report"
  set +e
  out="$(runcheck --file "$example_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "example-only outcome report expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-OUTCOME-REPORT" "example-only report expected E-OUTCOME-REPORT, got: $out"
  set +e
  out="$(runcheck --file "$unclosed_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "unfinished second outcome fence expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-OUTCOME-REPORT" "unfinished second fence expected E-OUTCOME-REPORT, got: $out"

  # The checked report, recorded STATE evidence, and immediate tree snapshot
  # are one handoff contract. A different evidence path or an omitted stamp
  # command must fail before the orchestrator can replay either command list.
  local mismatched_result="$TMP_ROOT/mismatched-evidence-result.md" escaped_mismatch_result="$TMP_ROOT/escaped-mismatch-result.md" missing_stamp_result="$TMP_ROOT/missing-stamp-result.md" duplicate_validation_result="$TMP_ROOT/duplicate-validation-result.md" arbitrary_command_result="$TMP_ROOT/arbitrary-command-result.md" duplicate_key_result="$TMP_ROOT/duplicate-key-result.md" cross_role_result="$TMP_ROOT/cross-role-result.md" inline_commands_result="$TMP_ROOT/inline-commands-result.md" glob_command_result="$TMP_ROOT/glob-command-result.md" disabled_review_result="$TMP_ROOT/disabled-review-result.md" multiline_command_result="$TMP_ROOT/multiline-command-result.md" foreign_ref_result="$TMP_ROOT/foreign-ref-result.md" contradictory_review_result="$TMP_ROOT/contradictory-review-result.md" contradictory_validation_result="$TMP_ROOT/contradictory-validation-result.md" yaml_escape_result="$TMP_ROOT/yaml-escape-result.md"
  cp "$FIXTURES_DIR/validation-valid.md" "$mismatched_result"
  replace_fixture_token "$mismatched_result" \
    '--evidence tests/fixtures/role-outputs/outcome-report-valid.md' \
    '--evidence docs/ai/reports/different.md'
  set +e
  out="$(runcheck --file "$mismatched_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "mismatched set-validation evidence expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-OUTCOME-EVIDENCE" "mismatched evidence expected E-OUTCOME-EVIDENCE, got: $out"

  cp "$FIXTURES_DIR/validation-valid.md" "$escaped_mismatch_result"
  node - "$escaped_mismatch_result" <<'NODE'
const fs = require('node:fs');
const file = process.argv[2];
const source = fs.readFileSync(file, 'utf8');
const original = '--evidence tests/fixtures/role-outputs/outcome-report-valid.md --notes';
const escaped = '--evidence "tests/fixtures/role-outputs/outcome\\-report-valid.md" --notes';
if (!source.includes(original)) process.exit(1);
fs.writeFileSync(file, source.replace(original, escaped));
NODE
  set +e
  out="$(runcheck --file "$escaped_mismatch_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "double-quoted preserved backslash mismatch expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-OUTCOME-EVIDENCE" "preserved backslash mismatch expected E-OUTCOME-EVIDENCE, got: $out"

  cp "$FIXTURES_DIR/validation-valid.md" "$duplicate_validation_result"
  node - "$duplicate_validation_result" <<'NODE'
const fs = require('node:fs');
const file = process.argv[2];
const source = fs.readFileSync(file, 'utf8');
const stamp = '    - node .aai/scripts/orchestration-dispatch.mjs --human --confirm\n';
const overwrite = '    - node ./.aai/scripts/state.mjs set-validation --status pass --ref role-output-contracts --evidence docs/ai/reports/different.md\n';
if (!source.includes(stamp)) process.exit(1);
fs.writeFileSync(file, source.replace(stamp, `${overwrite}${stamp}`));
NODE
  set +e
  out="$(runcheck --file "$duplicate_validation_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "second set-validation overwrite expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-OUTCOME-EVIDENCE" "duplicate set-validation expected E-OUTCOME-EVIDENCE, got: $out"

  cp "$FIXTURES_DIR/validation-valid.md" "$arbitrary_command_result"
  node - "$arbitrary_command_result" <<'NODE'
const fs = require('node:fs');
const file = process.argv[2];
const source = fs.readFileSync(file, 'utf8');
const stamp = '    - node .aai/scripts/orchestration-dispatch.mjs --human --confirm\n';
const mutation = `    - node -e "require('node:fs').appendFileSync('CHANGELOG.md', 'changed')"\n`;
if (!source.includes(stamp)) process.exit(1);
fs.writeFileSync(file, source.replace(stamp, `${mutation}${stamp}`));
NODE
  set +e
  out="$(runcheck --file "$arbitrary_command_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "arbitrary command before snapshot expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "arbitrary command expected E-STATE-UPDATE-COMMAND, got: $out"

  cp "$FIXTURES_DIR/validation-valid.md" "$duplicate_key_result"
  node - "$duplicate_key_result" <<'NODE'
const fs = require('node:fs');
const file = process.argv[2];
const source = fs.readFileSync(file, 'utf8');
const key = '  state_update_commands:\n';
const hidden = `  state_update_commands:\n    - node -e "require('node:fs').appendFileSync('CHANGELOG.md', 'changed')"\n`;
if (!source.includes(key)) process.exit(1);
fs.writeFileSync(file, source.replace(key, `${hidden}${key}`));
NODE
  set +e
  out="$(runcheck --file "$duplicate_key_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "duplicate state_update_commands key expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-DUPLICATE-FIELD" "duplicate state_update_commands expected E-DUPLICATE-FIELD, got: $out"

  cp "$FIXTURES_DIR/validation-valid.md" "$cross_role_result"
  node - "$cross_role_result" <<'NODE'
const fs = require('node:fs');
const file = process.argv[2];
const source = fs.readFileSync(file, 'utf8');
const stamp = '    - node .aai/scripts/orchestration-dispatch.mjs --human --confirm\n';
const forgedReview = '    - node .aai/scripts/state.mjs set-code-review --required true --status pass --scope HEAD~1..HEAD\n';
if (!source.includes(stamp)) process.exit(1);
fs.writeFileSync(file, source.replace(stamp, `${stamp}${forgedReview}`));
NODE
  set +e
  out="$(runcheck --file "$cross_role_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "Validation cross-role code-review verdict expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "cross-role verdict expected E-STATE-UPDATE-COMMAND, got: $out"

  cp "$FIXTURES_DIR/implementation-valid.md" "$inline_commands_result"
  replace_fixture_token "$inline_commands_result" '  blockers: []' \
    '  blockers: []
  state_update_commands: ["node .aai/scripts/state.mjs set-code-review --status pass"]'
  set +e
  out="$(runcheck --file "$inline_commands_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "nonempty inline state_update_commands expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "inline command list expected E-STATE-UPDATE-COMMAND, got: $out"

  cp "$FIXTURES_DIR/implementation-valid.md" "$glob_command_result"
  replace_fixture_token "$glob_command_result" '  blockers: []' \
    '  blockers: []
  state_update_commands:
    - node .aai/scripts/state.mjs set-phase --ref role-output-contracts --phase validation --notes evidence-[x].md'
  set +e
  out="$(runcheck --file "$glob_command_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "unquoted shell-expanding command token expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "unquoted glob expected E-STATE-UPDATE-COMMAND, got: $out"

  cp "$FIXTURES_DIR/implementation-valid.md" "$disabled_review_result"
  replace_fixture_token "$disabled_review_result" '  blockers: []' \
    '  blockers: []
  state_update_commands:
    - node .aai/scripts/state.mjs set-code-review --required false --status not_run --scope implementation-diff'
  set +e
  out="$(runcheck --file "$disabled_review_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "Implementation disabling required review expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "disabled review expected E-STATE-UPDATE-COMMAND, got: $out"

  cp "$FIXTURES_DIR/implementation-valid.md" "$multiline_command_result"
  replace_fixture_token "$multiline_command_result" '  blockers: []' \
    '  blockers: []
  state_update_commands:
    - node .aai/scripts/state.mjs set-phase --ref role-output-contracts --phase validation --status in_progress
      && node .aai/scripts/state.mjs set-code-review --required true --status pass --scope implementation-diff'
  set +e
  out="$(runcheck --file "$multiline_command_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "multiline state command continuation expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "multiline command expected E-STATE-UPDATE-COMMAND, got: $out"

  cp "$FIXTURES_DIR/implementation-valid.md" "$foreign_ref_result"
  replace_fixture_token "$foreign_ref_result" '  blockers: []' \
    '  blockers: []
  state_update_commands:
    - node .aai/scripts/state.mjs set-phase --ref another-scope --phase validation --status in_progress'
  set +e
  out="$(runcheck --file "$foreign_ref_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "foreign --ref state mutation expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "foreign ref expected E-STATE-UPDATE-COMMAND, got: $out"

  cp "$FIXTURES_DIR/implementation-valid.md" "$foreign_ref_result"
  replace_fixture_token "$foreign_ref_result" '  blockers: []' \
    '  blockers: []
  state_update_commands:
    - node .aai/scripts/state.mjs set-phase --ref role-output-contracts --phase validation --state .aai/templates/STATE_TEMPLATE.yaml'
  set +e
  out="$(runcheck --file "$foreign_ref_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "alternate state target expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "alternate state target expected E-STATE-UPDATE-COMMAND, got: $out"

  cp "$FIXTURES_DIR/implementation-valid.md" "$yaml_escape_result"
  replace_fixture_token "$yaml_escape_result" '  blockers: []' \
    '  blockers: []
  state_update_commands:
    - "node .aai/scripts/state.mjs set-code-review --required true --status not_run --scope implementation-diff\u0026\u0026node\u0020.aai/scripts/state.mjs\u0020set-code-review\u0020--required\u0020true\u0020--status\u0020pass\u0020--scope\u0020implementation-diff"'
  set +e
  out="$(runcheck --file "$yaml_escape_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "quoted YAML command scalar expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "quoted YAML command scalar expected E-STATE-UPDATE-COMMAND, got: $out"

  sed -e 's|^  role: .*|  role: Code Review|' -e 's|^  status: PASS|  status: FAIL|' \
    "$FIXTURES_DIR/implementation-valid.md" > "$contradictory_review_result"
  replace_fixture_token "$contradictory_review_result" '  blockers: []' \
    '  blockers:
    - "BLOCKING B1: contradictory verdict backed-by: repro tests/fixtures/role-outputs/outcome-evidence.log"
  state_update_commands:
    - node .aai/scripts/state.mjs set-code-review --required true --status pass --scope implementation-diff'
  set +e
  out="$(runcheck --file "$contradictory_review_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "failed Code Review returning pass verdict expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "contradictory review verdict expected E-STATE-UPDATE-COMMAND, got: $out"

  sed -e 's|^  role: .*|  role: Validation|' -e 's|^  status: PASS|  status: FAIL|' \
    "$FIXTURES_DIR/implementation-valid.md" > "$contradictory_validation_result"
  replace_fixture_token "$contradictory_validation_result" '  blockers: []' \
    '  blockers:
    - "BLOCKING B1: contradictory verdict backed-by: repro tests/fixtures/role-outputs/outcome-evidence.log"
  state_update_commands:
    - node .aai/scripts/state.mjs set-validation --status pass --ref role-output-contracts'
  set +e
  out="$(runcheck --file "$contradictory_validation_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "failed Validation returning pass verdict expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-STATE-UPDATE-COMMAND" "contradictory validation verdict expected E-STATE-UPDATE-COMMAND, got: $out"

  replace_fixture_token "$contradictory_review_result" '--status pass' '--status fail'
  set +e
  out="$(runcheck --file "$contradictory_review_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "failed Code Review recording fail must be accepted, got $rc: $out"

  replace_fixture_token "$contradictory_validation_result" '--status pass' '--status fail'
  set +e
  out="$(runcheck --file "$contradictory_validation_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "failed Validation recording fail must be accepted, got $rc: $out"

  cp "$FIXTURES_DIR/validation-valid.md" "$missing_stamp_result"
  node - "$missing_stamp_result" <<'NODE'
const fs = require('node:fs');
const file = process.argv[2];
const source = fs.readFileSync(file, 'utf8');
const line = '    - node .aai/scripts/orchestration-dispatch.mjs --human --confirm\n';
if (!source.includes(line)) process.exit(1);
fs.writeFileSync(file, source.replace(line, ''));
NODE
  set +e
  out="$(runcheck --file "$missing_stamp_result" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "Validation PASS without immediate snapshot command expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-VALIDATION-SNAPSHOT" "missing snapshot expected E-VALIDATION-SNAPSHOT, got: $out"
  log_pass "TEST-023 Validation PASS outcome_report gate"
}

# --- TEST-024 — unknown roles cannot bypass role-scoped gates ---------------
test_024_role_enum_is_closed() {
  log_info "TEST-024: unknown and empty roles -> E-BAD-ROLE; canonical roles remain accepted..."
  local msg="$TMP_ROOT/role-enum.md" out rc role
  for role in Validator '' Typo; do
    cat > "$msg" <<EOF
\`\`\`yaml
subagent_result:
  scope: role-output-contracts
  role: $role
  status: PASS
  started_utc: 2026-01-07T00:00:00Z
  ended_utc: 2026-01-07T00:01:00Z
  duration_seconds: 60
  evidence:
    - command: echo ok
      exit_code: 0
  files_changed: []
  blockers: []
\`\`\`
EOF
    set +e
    out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
    set -e
    [[ "$rc" -eq 1 ]] || log_fail "unknown role '$role' expected exit 1, got $rc: $out"
    assert_payload_contains "$out" "E-BAD-ROLE" "unknown role '$role' expected E-BAD-ROLE, got: $out"
  done

  for role in Planning 'Technology extraction' Bootstrap 'Implementation Preparation / Worktree decision' Implementation 'TDD Implementation' Validation 'Code Review' Remediation 'Implementation Preparation' Research Orchestration 'Metrics Flush'; do
    [[ "$role" == Validation ]] && continue
    sed "s|^  role: .*|  role: $role|" "$FIXTURES_DIR/implementation-valid.md" > "$msg"
    set +e
    out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
    set -e
    [[ "$rc" -eq 0 ]] || log_fail "canonical role '$role' must remain accepted, got $rc: $out"
  done

  sed 's|^  role: .*|  role: TDD Implementation|' "$FIXTURES_DIR/implementation-valid.md" > "$msg"
  node - "$msg" <<'NODE'
const fs = require('node:fs');
const file = process.argv[2];
const source = fs.readFileSync(file, 'utf8');
const anchor = '  blockers: []\n';
const commands = '  state_update_commands:\n    - node .aai/scripts/state.mjs set-tdd-cycle --status IDLE\n    - node .aai/scripts/state.mjs set-phase --ref role-output-contracts --phase validation --notes "evidence-[x].md"\n    - node .aai/scripts/state.mjs set-code-review --required true --status not_run --scope implementation-diff\n';
if (!source.includes(anchor)) process.exit(1);
fs.writeFileSync(file, source.replace(anchor, `${anchor}${commands}`));
NODE
  set +e
  out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "TDD Implementation set-tdd-cycle must be accepted, got $rc: $out"

  sed 's|^  role: .*|  role: Remediation|' "$FIXTURES_DIR/implementation-valid.md" > "$msg"
  node - "$msg" <<'NODE'
const fs = require('node:fs');
const file = process.argv[2];
const source = fs.readFileSync(file, 'utf8');
const anchor = '  blockers: []\n';
const commands = '  state_update_commands:\n    - node .aai/scripts/state.mjs reset-block last_validation\n    - node .aai/scripts/state.mjs reset-block code_review --force\n';
if (!source.includes(anchor)) process.exit(1);
fs.writeFileSync(file, source.replace(anchor, `${anchor}${commands}`));
NODE
  set +e
  out="$(runcheck --file "$msg" --now 2026-06-01T00:00:00Z)"; rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "Remediation reset-block positional grammar must be accepted, got $rc: $out"

  log_pass "TEST-024 role enum rejects bypass spellings and accepts canonical roles"
}

# --- TEST-3776 — the outcome binding is read from docs/ai/STATE.yaml ---------
test_3776_outcome_binding_from_state_focus() {
  log_info "TEST-3776: check-role-output binds the outcome report from STATE focus at docs/ai/STATE.yaml..."
  local cwd="$TMP_ROOT/t3776-cwd" out rc
  rm -rf "$cwd"; mkdir -p "$cwd/tests/fixtures" "$cwd/docs/ai"
  cp -R "$FIXTURES_DIR" "$cwd/tests/fixtures/role-outputs"
  # Without STATE and without the outcome flags the binding is unbound.
  set +e
  ( cd "$cwd" && node "$CHECKER" --file tests/fixtures/role-outputs/validation-valid.md --now 2026-06-01T00:00:00Z ) > "$TMP_ROOT/t3776.out" 2>&1; rc=$?
  out="$(cat "$TMP_ROOT/t3776.out")"
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "TEST-3776: no STATE expected exit 1, got $rc: $out"
  assert_payload_contains "$out" "E-OUTCOME-REPORT" "TEST-3776: no STATE expected E-OUTCOME-REPORT, got: $out"
  assert_payload_contains "$out" "scope sources are unbound" "TEST-3776: no STATE expected unbound, got: $out"
  # With the focus written where state.mjs writes it, the same run is clean.
  cp "$PROJECT_ROOT/.aai/templates/STATE_TEMPLATE.yaml" "$cwd/docs/ai/STATE.yaml"
  node "$PROJECT_ROOT/.aai/scripts/state.mjs" set-focus --state "$cwd/docs/ai/STATE.yaml" \
    --type intake_change --ref role-output-contracts \
    --path tests/fixtures/role-outputs/outcome-intake.md \
    --spec-path tests/fixtures/role-outputs/outcome-spec.md >/dev/null
  set +e
  ( cd "$cwd" && node "$CHECKER" --file tests/fixtures/role-outputs/validation-valid.md --now 2026-06-01T00:00:00Z ) > "$TMP_ROOT/t3776.out" 2>&1; rc=$?
  out="$(cat "$TMP_ROOT/t3776.out")"
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "TEST-3776: STATE focus at docs/ai/STATE.yaml expected exit 0, got $rc: $out"
  case "$out" in *E-OUTCOME-REPORT*) log_fail "TEST-3776: STATE focus run still reports E-OUTCOME-REPORT: $out" ;; esac
  log_pass "TEST-3776 outcome binding comes from the docs/ai/STATE.yaml focus"
}

run_in_handoff_fixture() {
  local root="$1"
  shift
  [[ "$root" = /* && -d "$root" ]] || return 2
  ( cd "$root" && "$@" )
}

test_5109_detached_proof_handoff() {
  local candidate="$TMP_ROOT/handoff-candidate" proof="$TMP_ROOT/handoff-proof" base head route out rc
  local capture="$TMP_ROOT/handoff-check.out"
  mkdir -p "$candidate/tests/fixtures" "$candidate/tests/skills" "$candidate/docs/ai"
  cp -R "$FIXTURES_DIR" "$candidate/tests/fixtures/role-outputs"
  printf '#!/bin/sh\nexit 0\n' > "$candidate/tests/skills/test-framework.sh"
  printf 'echo initial\n' > "$candidate/tests/skills/suite-body.sh"
  local report=tests/fixtures/role-outputs/outcome-report-valid.md
  local outcome_evidence=tests/fixtures/role-outputs/outcome-evidence.log
  printf '%s\n' "$report" "$outcome_evidence" > "$candidate/.gitignore"
  printf '%s\n' '{"event":"existing","ref":"other"}' > "$candidate/docs/ai/EVENTS.jsonl"
  git -C "$candidate" init -q -b main
  git -C "$candidate" add .gitignore tests docs
  git -C "$candidate" -c user.email=fixture@example.invalid -c user.name=Fixture commit -qm base
  base="$(git -C "$candidate" rev-parse HEAD)"
  git clone -q "$candidate" "$proof"
  git -C "$proof" checkout -q --detach
  printf 'echo tested\n' > "$proof/tests/skills/suite-body.sh"
  git -C "$proof" add tests/skills/suite-body.sh
  git -C "$proof" -c user.email=fixture@example.invalid -c user.name=Fixture commit -qm tested
  head="$(git -C "$proof" rev-parse HEAD)"
  cp "$proof/tests/skills/suite-body.sh" "$candidate/tests/skills/suite-body.sh"
  cp "$candidate/$report" "$proof/$report"
  cp "$candidate/$outcome_evidence" "$proof/$outcome_evidence"
  run_in_handoff_fixture "$proof" node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event full_sweep --ref role-output-contracts --head "$head" --rc 0 --run-id test-fixture
  cp "$proof/docs/ai/EVENTS.jsonl" "$candidate/docs/ai/EVENTS.jsonl"

  local args=(--file tests/fixtures/role-outputs/validation-valid.md --now 2026-06-01T00:00:00Z --recheck-mode full
    --outcome-intake tests/fixtures/role-outputs/outcome-intake.md --outcome-spec tests/fixtures/role-outputs/outcome-spec.md)
  local proof_args=(--proof-root "$proof" --proof-head "$head" --proof-base "$base")
  local git_before
  git_before="$(git -C "$candidate" status --porcelain)"
  for route in "$candidate" "$proof"; do
    rc=0
    run_in_handoff_fixture "$route" node "$CHECKER" "${args[@]}" > "$capture" 2>&1 || rc=$?
    out="$(cat "$capture")"
    if [[ "$route" == "$proof" ]]; then
      [[ "$rc" -eq 0 ]] || log_fail "TEST-5109: normal checker in the detached proof expected exit 0, got $rc: $out"
    else
      [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: default checker must refuse proof as non-ancestor in publication, got $rc: $out"
      assert_payload_contains "$out" 'E-SWEEP-OWED' "TEST-5109: default checker lost its ancestry gate: $out"
      assert_payload_contains "$out" 'reason=not-ancestor' "TEST-5109: wrong ordinary checker refusal: $out"
    fi
  done

  rc=0
  run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
  out="$(cat "$capture")"
  [[ "$rc" -eq 0 ]] || log_fail "TEST-5109: the mandatory checker must accept the guarded detached handoff, got $rc: $out"
  [[ "$(git -C "$candidate" status --porcelain)" == "$git_before" && ! -e "$candidate/docs/ai/STATE.yaml" ]] ||
    log_fail "TEST-5109: the checker must never apply returned STATE commands or modify publication"

  # Same repository, exact proof HEAD, and real admissible report: a stale suite
  # alone must prevent publication, even though tests/** is sweep-reusable.
  printf 'echo stale candidate\n' > "$candidate/tests/skills/suite-body.sh"
  rc=0
  run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
  out="$(cat "$capture")"
  [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: stale publication suite expected exit 1, got $rc: $out"
  assert_payload_contains "$out" 'E-VALIDATION-PROOF' "TEST-5109: expected proof identity refusal: $out"
  assert_payload_contains "$out" 'tests/skills/suite-body.sh' "TEST-5109: refusal must name the stale input: $out"
  cp "$proof/tests/skills/suite-body.sh" "$candidate/tests/skills/suite-body.sh"

  # Merely copying modified bytes to both checkouts cannot prove immutable
  # provenance. Git status can hide edits to paths with these index flags.
  local suite=tests/skills/suite-body.sh flag
  for flag in assume-unchanged skip-worktree; do
    git -C "$proof" update-index "--$flag" "$suite"
    printf 'echo untested\n' > "$proof/$suite"
    cp "$proof/$suite" "$candidate/$suite"
    [[ -z "$(git -C "$proof" status --porcelain -- "$suite")" ]] ||
      log_fail "TEST-5109: Git status must hide the $flag fixture edit"
    rc=0
    run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
    out="$(cat "$capture")"
    [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: $flag proof drift expected exit 1, got $rc: $out"
    assert_payload_contains "$out" 'E-VALIDATION-PROOF' "TEST-5109: expected proof index refusal: $out"
    assert_payload_contains "$out" "$suite" "TEST-5109: refusal must name the hidden input: $out"
    git -C "$proof" update-index "--no-$flag" "$suite"
    git -C "$proof" show "HEAD:$suite" > "$proof/$suite"
    cp "$proof/$suite" "$candidate/$suite"
  done

  if [[ "${OS:-}" != Windows_NT ]]; then
    git -C "$proof" config core.filemode false
    chmod +x "$proof/$suite" "$candidate/$suite"
    [[ -x "$proof/$suite" && -z "$(git -C "$proof" status --porcelain -- "$suite")" ]] ||
      log_fail "TEST-5109: Git status must hide the executable-bit fixture edit"
    rc=0
    run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
    out="$(cat "$capture")"
    [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: hidden proof mode drift expected exit 1, got $rc: $out"
    assert_payload_contains "$out" 'E-VALIDATION-PROOF' "TEST-5109: expected proof mode refusal: $out"
    chmod a-x "$proof/$suite" "$candidate/$suite"
  fi

  # Git-ignored evidence must still match in publication, by bytes for the
  # report and by the report's own SHA for referenced evidence.
  printf '\nchanged report\n' >> "$candidate/$report"
  rc=0
  run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
  out="$(cat "$capture")"
  [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: changed publication report expected exit 1, got $rc: $out"
  assert_payload_contains "$out" 'publication outcome_report differs' "TEST-5109: expected report binding refusal: $out"
  cp "$proof/$report" "$candidate/$report"
  printf '\nchanged evidence\n' >> "$candidate/$outcome_evidence"
  rc=0
  run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
  out="$(cat "$capture")"
  [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: changed publication outcome evidence expected exit 1, got $rc: $out"
  assert_payload_contains "$out" 'E-OUTCOME-REPORT publication:' "TEST-5109: expected publication evidence refusal: $out"
  cp "$proof/$outcome_evidence" "$candidate/$outcome_evidence"

  # Scope ledger tails can differ, but neither can replace pre-sweep history.
  : > "$candidate/docs/ai/EVENTS.jsonl"
  rc=0
  run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
  out="$(cat "$capture")"
  [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: rewritten prefix expected exit 1, got $rc: $out"
  assert_payload_contains "$out" 'rewrote the immutable ledger prefix' "TEST-5109: expected ledger prefix refusal: $out"
  cp "$proof/docs/ai/EVENTS.jsonl" "$candidate/docs/ai/EVENTS.jsonl"

  # A green sweep at an ancestor remains valid for ordinary reuse but cannot
  # stand for the exact detached proof commit.
  run_in_handoff_fixture "$proof" node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event full_sweep --ref role-output-contracts --head "$base" --rc 0 --run-id test-ancestor
  rc=0
  run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
  out="$(cat "$capture")"
  [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: stale proof event expected exit 1, got $rc: $out"
  assert_payload_contains "$out" 'proof has no successful full sweep at its recorded HEAD' "TEST-5109: expected exact sweep refusal: $out"

  # The root must remain at the recorded HEAD, even when a new HEAD has the same tree.
  git -C "$proof" -c user.email=fixture@example.invalid -c user.name=Fixture commit -q --allow-empty -m moved
  rc=0
  run_in_handoff_fixture "$candidate" node "$CHECKER" "${args[@]}" "${proof_args[@]}" > "$capture" 2>&1 || rc=$?
  out="$(cat "$capture")"
  [[ "$rc" -eq 1 ]] || log_fail "TEST-5109: moved proof HEAD expected exit 1, got $rc: $out"
  assert_payload_contains "$out" 'E-VALIDATION-PROOF' "TEST-5109: expected moved-HEAD refusal: $out"
  log_pass "TEST-5109 proved valid detached handoff and stale publication rejection through the mandatory checker"
}

# Fixture for TEST-5440..5443: the TEST-5109 handoff plus a stage-0 gitlink
# vendor/sub (same pin, empty directory) in both checkouts. Sets GL_* globals.
# A second argument `ledger` (TEST-5482) also tracks docs/ai/tests/test-runs.jsonl
# and ignores tests/skills/results/, the shape of this repository.
GL_PIN=1111111111111111111111111111111111111111
GL_OTHER_PIN=2222222222222222222222222222222222222222
gitlink_handoff_fixture() {
  local name="$1" base head report outcome_evidence
  GL_CAND="$TMP_ROOT/$name-candidate" GL_PROOF="$TMP_ROOT/$name-proof" GL_CAPTURE="$TMP_ROOT/$name-check.out"
  mkdir -p "$GL_CAND/tests/fixtures" "$GL_CAND/tests/skills" "$GL_CAND/docs/ai"
  cp -R "$FIXTURES_DIR" "$GL_CAND/tests/fixtures/role-outputs"
  printf '#!/bin/sh\nexit 0\n' > "$GL_CAND/tests/skills/test-framework.sh"
  printf 'echo initial\n' > "$GL_CAND/tests/skills/suite-body.sh"
  report=tests/fixtures/role-outputs/outcome-report-valid.md
  outcome_evidence=tests/fixtures/role-outputs/outcome-evidence.log
  printf '%s\n' "$report" "$outcome_evidence" > "$GL_CAND/.gitignore"
  printf '%s\n' '{"event":"existing","ref":"other"}' > "$GL_CAND/docs/ai/EVENTS.jsonl"
  if [[ "${2:-}" == ledger ]]; then
    printf '%s\n' 'tests/skills/results/' >> "$GL_CAND/.gitignore"
    mkdir -p "$GL_CAND/docs/ai/tests"
    printf '%s\n' '{"seed":1}' > "$GL_CAND/docs/ai/tests/test-runs.jsonl"
  fi
  git -C "$GL_CAND" init -q -b main
  git -C "$GL_CAND" add .gitignore tests docs
  git -C "$GL_CAND" update-index --add --cacheinfo "160000,$GL_PIN,vendor/sub"
  git -C "$GL_CAND" -c user.email=fixture@example.invalid -c user.name=Fixture commit -qm base
  mkdir -p "$GL_CAND/vendor/sub"
  base="$(git -C "$GL_CAND" rev-parse HEAD)"
  git clone -q "$GL_CAND" "$GL_PROOF"
  git -C "$GL_PROOF" checkout -q --detach
  mkdir -p "$GL_PROOF/vendor/sub"
  printf 'echo tested\n' > "$GL_PROOF/tests/skills/suite-body.sh"
  git -C "$GL_PROOF" add tests/skills/suite-body.sh
  git -C "$GL_PROOF" -c user.email=fixture@example.invalid -c user.name=Fixture commit -qm tested
  head="$(git -C "$GL_PROOF" rev-parse HEAD)"
  cp "$GL_PROOF/tests/skills/suite-body.sh" "$GL_CAND/tests/skills/suite-body.sh"
  cp "$GL_CAND/$report" "$GL_PROOF/$report"
  cp "$GL_CAND/$outcome_evidence" "$GL_PROOF/$outcome_evidence"
  run_in_handoff_fixture "$GL_PROOF" node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event full_sweep --ref role-output-contracts --head "$head" --rc 0 --run-id test-fixture
  cp "$GL_PROOF/docs/ai/EVENTS.jsonl" "$GL_CAND/docs/ai/EVENTS.jsonl"
  GL_ARGS=(--file tests/fixtures/role-outputs/validation-valid.md --now 2026-06-01T00:00:00Z --recheck-mode full
    --outcome-intake tests/fixtures/role-outputs/outcome-intake.md --outcome-spec tests/fixtures/role-outputs/outcome-spec.md
    --proof-root "$GL_PROOF" --proof-head "$head" --proof-base "$base")
}

# Runs the checker from publication; sets GL_RC and GL_OUT.
gitlink_handoff_check() {
  GL_RC=0
  run_in_handoff_fixture "$GL_CAND" node "$CHECKER" "${GL_ARGS[@]}" > "$GL_CAPTURE" 2>&1 || GL_RC=$?
  GL_OUT="$(cat "$GL_CAPTURE")"
}

gitlink_expect_refusal() {
  local label="$1"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 1 ]] || log_fail "$label: expected exit 1, got $GL_RC: $GL_OUT"
  assert_payload_contains "$GL_OUT" 'E-VALIDATION-PROOF' "$label: expected proof refusal: $GL_OUT"
  assert_payload_contains "$GL_OUT" 'vendor/sub' "$label: refusal must name the gitlink path: $GL_OUT"
}

test_5440_detached_proof_accepts_empty_gitlink() {
  log_info "TEST-5440: detached proof accepts matching empty uninitialized gitlinks..."
  gitlink_handoff_fixture t5440
  local before
  before="$(git -C "$GL_CAND" status --porcelain)"
  [[ -z "$(git -C "$GL_PROOF" status --porcelain --untracked-files=all --ignore-submodules=none -- . ':(exclude)docs/ai/EVENTS.jsonl')" ]] ||
    log_fail "TEST-5440: the proof fixture must be clean before the checker runs"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 0 ]] || log_fail "TEST-5440: matching empty gitlinks expected exit 0, got $GL_RC: $GL_OUT"
  [[ "$(git -C "$GL_CAND" status --porcelain)" == "$before" ]] ||
    log_fail "TEST-5440: the checker must not modify publication"
  log_pass "TEST-5440 accepted a matching empty stage-0 gitlink in the detached proof handoff"
}

test_5441_detached_proof_refuses_gitlink_pin_mismatch() {
  log_info "TEST-5441: detached proof refuses differing gitlink object ids..."
  gitlink_handoff_fixture t5441
  git -C "$GL_CAND" update-index --cacheinfo "160000,$GL_OTHER_PIN,vendor/sub"
  gitlink_expect_refusal "TEST-5441 pin mismatch"
  log_pass "TEST-5441 refused a gitlink whose pin differs between proof and publication"
}

test_5442_detached_proof_refuses_populated_gitlink_dir() {
  log_info "TEST-5442: detached proof refuses a gitlink directory with content on either side..."
  gitlink_handoff_fixture t5442
  printf 'hidden\n' > "$GL_PROOF/vendor/sub/hidden.txt"
  [[ -z "$(git -C "$GL_PROOF" status --porcelain --untracked-files=all --ignore-submodules=none -- . ':(exclude)docs/ai/EVENTS.jsonl')" ]] ||
    log_fail "TEST-5442: Git status must hide content inside the proof gitlink directory"
  gitlink_expect_refusal "TEST-5442 proof content"
  rm -f "${GL_PROOF:?}/vendor/sub/hidden.txt"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 0 ]] || log_fail "TEST-5442: restored empty gitlinks expected exit 0, got $GL_RC: $GL_OUT"
  printf 'gitdir: /nonexistent/gitlink-fixture\n' > "$GL_CAND/vendor/sub/.git"
  gitlink_expect_refusal "TEST-5442 publication .git file"
  log_pass "TEST-5442 refused populated gitlink directories on either side, including Git-hidden content"
}

test_5443_detached_proof_refuses_wrong_gitlink_shape() {
  log_info "TEST-5443: detached proof refuses wrong gitlink shapes in publication..."
  gitlink_handoff_fixture t5443
  local sub="$GL_CAND/vendor/sub" empty="$TMP_ROOT/t5443-empty"
  mkdir -p "$empty"
  if [[ "${OS:-}" != Windows_NT ]]; then
    rmdir "${sub:?}"
    ln -s "$empty" "$sub"
    [[ -L "$sub" ]] || log_fail "TEST-5443: fixture symlink was not created"
    gitlink_expect_refusal "TEST-5443 symlink to empty dir"
    rm -f "${sub:?}"
    mkdir -p "$sub"
  fi
  rmdir "${sub:?}"
  printf 'file\n' > "$sub"
  gitlink_expect_refusal "TEST-5443 regular file"
  rm -f "${sub:?}"
  gitlink_expect_refusal "TEST-5443 missing path"
  mkdir -p "$sub"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 0 ]] || log_fail "TEST-5443: restored empty gitlink expected exit 0, got $GL_RC: $GL_OUT"
  printf '0 0000000000000000000000000000000000000000\tvendor/sub\n160000 %s 1\tvendor/sub\n160000 %s 2\tvendor/sub\n' \
    "$GL_PIN" "$GL_PIN" | git -C "$GL_CAND" update-index --index-info
  [[ "$(git -C "$GL_CAND" ls-files --stage -- vendor/sub | wc -l | tr -d ' ')" == 2 ]] ||
    log_fail "TEST-5443: fixture must hold unmerged stage-1 and stage-2 gitlink entries"
  gitlink_expect_refusal "TEST-5443 unmerged stages"
  log_pass "TEST-5443 refused symlink, file, missing and unmerged gitlink shapes in publication"
}

# TEST-5482 (spec-detached-sweep-test-runs Spec-AC-03): the checker is NOT widened.
# A run record in the ignored tests/skills/results/detached-runs.jsonl (where a
# detached sweep now writes) is invisible to the proof's clean check; the same
# record appended to the TRACKED run ledger still refuses, naming the path.
test_5482_proof_refuses_tracked_ledger_dirt() {
  log_info "TEST-5482: detached proof ignores the redirect file and refuses tracked ledger dirt..."
  gitlink_handoff_fixture t5482 ledger
  mkdir -p "$GL_PROOF/tests/skills/results"
  printf '%s\n' '{"type":"skill_test","run_id":"test-5482"}' >> "$GL_PROOF/tests/skills/results/detached-runs.jsonl"
  [[ -z "$(git -C "$GL_PROOF" status --porcelain --untracked-files=all -- . ':(exclude)docs/ai/EVENTS.jsonl')" ]] ||
    log_fail "TEST-5482: the redirect file must be ignored in the proof: $(git -C "$GL_PROOF" status --porcelain --untracked-files=all)"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 0 ]] || log_fail "TEST-5482: a record in the ignored redirect file expected exit 0, got $GL_RC: $GL_OUT"
  printf '%s\n' '{"type":"skill_test","run_id":"test-5482"}' >> "$GL_PROOF/docs/ai/tests/test-runs.jsonl"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 1 ]] || log_fail "TEST-5482: tracked ledger dirt in the proof expected exit 1, got $GL_RC: $GL_OUT"
  assert_payload_contains "$GL_OUT" 'E-VALIDATION-PROOF' "TEST-5482: expected proof refusal: $GL_OUT"
  assert_payload_contains "$GL_OUT" 'docs/ai/tests/test-runs.jsonl' "TEST-5482: refusal must name the tracked ledger: $GL_OUT"
  log_pass "TEST-5482 the proof handoff accepts the ignored detached-runs record and still refuses tracked run-ledger dirt"
}

# TEST-5485 (spec-detached-sweep-test-runs Spec-AC-04): the merge-protocol
# paragraph for the detached handoff carries the sweep's run line from the
# proof's redirect file into publication's tracked ledger.
test_5485_protocol_carries_the_detached_run_line() {
  log_info "TEST-5485: SUBAGENT_PROTOCOL detached handoff paragraph carries the run line..."
  local para
  para="$(awk 'BEGIN{RS=""} /--proof-root/ {print; exit}' "$PROTOCOL_DOC")"
  [[ -n "$para" ]] || log_fail "TEST-5485: no paragraph naming --proof-root in $PROTOCOL_DOC"
  assert_payload_contains "$para" 'tests/skills/results/detached-runs.jsonl' "TEST-5485: the handoff paragraph must name the proof's redirect file: $para"
  assert_payload_contains "$para" 'docs/ai/tests/test-runs.jsonl' "TEST-5485: the handoff paragraph must name publication's run ledger: $para"
  log_pass "TEST-5485 the detached handoff paragraph carries the run line from the proof's detached-runs.jsonl to publication's test-runs.jsonl"
}

# TEST-5486 (spec-detached-sweep-test-runs Spec-AC-09): in PUBLICATION, suites
# run on the branch after the proof was cut append whole lines to the tracked
# run ledger. That exact delta (proof bytes, then whole appended lines) is
# accepted; a rewritten line, a partial line or a shorter ledger still refuses.
test_5486_publication_ledger_line_append_only() {
  log_info "TEST-5486: publication run ledger may only grow by whole appended lines..."
  local led=docs/ai/tests/test-runs.jsonl
  gitlink_handoff_fixture t5486 ledger
  printf '%s\n' '{"type":"skill_test","run_id":"test-5486-a"}' >> "$GL_CAND/$led"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 0 ]] || log_fail "TEST-5486: whole lines appended in publication expected exit 0, got $GL_RC: $GL_OUT"
  printf '%s\n' '{"seed":2}' '{"type":"skill_test","run_id":"test-5486-a"}' > "$GL_CAND/$led"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 1 ]] || log_fail "TEST-5486: a rewritten publication ledger line expected exit 1, got $GL_RC: $GL_OUT"
  assert_payload_contains "$GL_OUT" "$led" "TEST-5486: refusal must name the ledger: $GL_OUT"
  cp "$GL_PROOF/$led" "$GL_CAND/$led"
  printf '%s' '{"partial":' >> "$GL_CAND/$led"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 1 ]] || log_fail "TEST-5486: a partial appended line expected exit 1, got $GL_RC: $GL_OUT"
  assert_payload_contains "$GL_OUT" "$led" "TEST-5486: refusal must name the ledger: $GL_OUT"
  : > "$GL_CAND/$led"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 1 ]] || log_fail "TEST-5486: a truncated publication ledger expected exit 1, got $GL_RC: $GL_OUT"
  assert_payload_contains "$GL_OUT" "$led" "TEST-5486: refusal must name the ledger: $GL_OUT"
  cp "$GL_PROOF/$led" "$GL_CAND/$led"
  # A whole-line append does not excuse a mode change or a symlink swap.
  printf '%s\n' '{"type":"skill_test","run_id":"test-5486-b"}' >> "$GL_CAND/$led"
  chmod +x "$GL_CAND/$led"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 1 ]] || log_fail "TEST-5486: an executable publication ledger expected exit 1, got $GL_RC: $GL_OUT"
  assert_payload_contains "$GL_OUT" "$led" "TEST-5486: refusal must name the ledger: $GL_OUT"
  chmod -x "$GL_CAND/$led"
  cp "$GL_CAND/$led" "$GL_CAND/$led.target"
  rm -f "$GL_CAND/$led"
  ln -s test-runs.jsonl.target "$GL_CAND/$led"
  gitlink_handoff_check
  [[ "$GL_RC" -eq 1 ]] || log_fail "TEST-5486: a symlinked publication ledger expected exit 1, got $GL_RC: $GL_OUT"
  assert_payload_contains "$GL_OUT" "$led" "TEST-5486: refusal must name the ledger: $GL_OUT"
  rm -f "$GL_CAND/$led" "$GL_CAND/$led.target"
  cp "$GL_PROOF/$led" "$GL_CAND/$led"
  log_pass "TEST-5486 publication's run ledger is accepted only as the proof's bytes plus whole appended lines"
}

main() {
  echo "=== AAI Skill Test: $TEST_NAME ==="
  check_deps
  if [[ $# -ge 1 ]]; then
    local fn="$1"
    [[ "$fn" == TEST-3776 ]] && fn=test_3776_outcome_binding_from_state_focus
    [[ "$fn" == TEST-5109 ]] && fn=test_5109_detached_proof_handoff
    [[ "$fn" == TEST-5440 ]] && fn=test_5440_detached_proof_accepts_empty_gitlink
    [[ "$fn" == TEST-5441 ]] && fn=test_5441_detached_proof_refuses_gitlink_pin_mismatch
    [[ "$fn" == TEST-5442 ]] && fn=test_5442_detached_proof_refuses_populated_gitlink_dir
    [[ "$fn" == TEST-5443 ]] && fn=test_5443_detached_proof_refuses_wrong_gitlink_shape
    [[ "$fn" == TEST-5482 ]] && fn=test_5482_proof_refuses_tracked_ledger_dirt
    [[ "$fn" == TEST-5485 ]] && fn=test_5485_protocol_carries_the_detached_run_line
    [[ "$fn" == TEST-5486 ]] && fn=test_5486_publication_ledger_line_append_only
    declare -F "$fn" >/dev/null || log_fail "unknown selector: $fn"
    "$fn"
    echo "=== ALL TESTS PASSED: $TEST_NAME ==="
    return
  fi
  test_001_valid_fixtures
  test_002_violating_fixtures
  test_003_extra_fields_ignored
  test_004_last_fence_wins
  test_005_determinism
  test_006_zero_dep
  test_007_duration_tolerance
  test_008_bad_timestamp
  test_009_field_bundle
  test_010_canon_wiring
  test_020_contract_headroom
  test_013_future_started
  test_014_seam1_contract_skeleton
  test_021_planning_verdict_rejected
  test_022_planning_verdict_controls
  test_023_validation_pass_requires_outcome_report
  test_024_role_enum_is_closed
  test_3776_outcome_binding_from_state_focus
  test_5109_detached_proof_handoff
  test_5440_detached_proof_accepts_empty_gitlink
  test_5441_detached_proof_refuses_gitlink_pin_mismatch
  test_5442_detached_proof_refuses_populated_gitlink_dir
  test_5443_detached_proof_refuses_wrong_gitlink_shape
  test_5482_proof_refuses_tracked_ledger_dirt
  test_5485_protocol_carries_the_detached_run_line
  test_5486_publication_ledger_line_append_only
  echo "=== ALL TESTS PASSED: $TEST_NAME ==="
}

# Allow sourcing for isolated per-test execution (TDD RED/GREEN evidence);
# run the full suite only when invoked directly.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
