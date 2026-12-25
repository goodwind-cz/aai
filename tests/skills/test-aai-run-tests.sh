#!/usr/bin/env bash
#
# Test: aai-run-tests wrapper + aai-reap-tests reaper (SPEC-0009 / ISSUE-0002)
# Verifies the process-group test wrapper and the workspace+etime scoped reaper
# against isolated fixtures, plus the loop/validation/dynamic-skills/bootstrap/
# docs wiring. Implements TEST-001..011 from the frozen spec.
#
# The scripts under test are overridable so the two SAFETY tests can be
# RED-proofed against deliberately-naive stubs:
#   AAI_RUN_TESTS_SCRIPT  wrapper under test (default .aai/scripts/aai-run-tests.sh)
#   AAI_REAP_SCRIPT       reaper under test  (default .aai/scripts/aai-reap-tests.sh)
# TEST-002 RED-proofs the wrapper against a no-group-kill stub (a leaky child
# survives). TEST-005 RED-proofs the reaper against a bare global `pkill -f
# vitest` stub (a non-matching sibling is over-reaped).
#
# No real vitest/esbuild is needed: uniquely-marked `sleep` processes (argv[0]
# rewritten via `exec -a` to embed the `vitest` token + a workspace path) stand
# in for hung test trees, and `ps ... etime` drives the age guard.
#
# Usage:
#   bash tests/skills/test-aai-run-tests.sh            # run all (TEST-001..011)
#   bash tests/skills/test-aai-run-tests.sh 002 005    # run only selected tests
#
# Exit codes:
#   0  - All selected tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -uo pipefail

TEST_NAME="aai-run-tests"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib/assert-payload.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

RUN_TESTS_SCRIPT="${AAI_RUN_TESTS_SCRIPT:-$PROJECT_ROOT/.aai/scripts/aai-run-tests.sh}"
REAP_SCRIPT="${AAI_REAP_SCRIPT:-$PROJECT_ROOT/.aai/scripts/aai-reap-tests.sh}"
REAP_MJS="$PROJECT_ROOT/.aai/scripts/aai-reap-tests.mjs"   # the reaper logic (the sh file is a thin launcher)

# This suite drives the REAL wrapper with deliberately-failing / timing-out
# commands from the repo-root cwd (where docs/ai/friction exists), so the
# wrapper's CAPTURE POINT 1 (CHANGE deterministic-friction-capture) would
# otherwise append junk observations to the real spool on every run. Switch
# capture off for the whole suite — the capture point's own behavior is pinned
# by tests/skills/test-aai-friction-capture-points.sh.
export AAI_FRICTION_CAPTURE=0

# Wiring targets (grep asserts).
SKILL_LOOP_DOC="$PROJECT_ROOT/.aai/SKILL_LOOP.prompt.md"
VALIDATION_DOC="$PROJECT_ROOT/.aai/VALIDATION.prompt.md"
DYNAMIC_SKILLS_DOC="$PROJECT_ROOT/.aai/system/DYNAMIC_SKILLS.md"
BOOTSTRAP_SCRIPT="$PROJECT_ROOT/.aai/scripts/aai-bootstrap.sh"
USER_GUIDE_DOC="$PROJECT_ROOT/docs/USER_GUIDE.md"
SKILL_BOOTSTRAP_DOC="$PROJECT_ROOT/.aai/SKILL_BOOTSTRAP.prompt.md"

TMP_ROOT=""
SPAWNED_PIDS_FILE=""

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

# _payload_line_matches_i <payload> <ere> — pure boolean predicate (no
# log_fail side effect): per-line, case-INSENSITIVE ERE match, for call sites
# that branch on the result instead of asserting it (DEBT-0006 drain; see
# tests/skills/lib/assert-payload.sh). nocasematch is saved/restored so it
# never leaks into the caller's shell.
_payload_line_matches_i() {
  local _p="$1" _e="$2" _l _rc=1 _nc
  _nc="$(shopt -p nocasematch 2>/dev/null || printf 'shopt -u nocasematch')"
  shopt -s nocasematch
  while IFS= read -r _l; do
    if [[ "$_l" =~ $_e ]]; then _rc=0; break; fi
  done <<EOF
$_p
EOF
  eval "$_nc"
  return $_rc
}

# assert_payload_line_matches_i <payload> <ere> [message] — assertion wrapper
# around _payload_line_matches_i, same contract as assert_payload_line_matches
# (tests/skills/lib/assert-payload.sh) but case-INSENSITIVE (the `grep -qiE`
# sites carrying a genuine regex metacharacter; not one of the library's five
# helpers, which stop at case-insensitive SUBSTRING).
assert_payload_line_matches_i() {
  local _p="$1" _e="$2" _m="${3:-}"
  _payload_line_matches_i "$_p" "$_e" && return 0
  _assert_payload_report "${_m:-no line of the payload matches the pattern (case-insensitive)} (pattern: '$_e'), got: $(payload_preview "$_p")"
}

# assert_payload_line_not_matches <payload> <ere> [message] — negative
# counterpart to assert_payload_line_matches: fails if ANY line matches.
# Prescribed verbatim by the DEBT-0006 drain plan for a NEGATIVE, genuine-regex
# (no -i) `grep -qE ... && log_fail` site.
assert_payload_line_not_matches() {
  local _p="$1" _e="$2" _m="$3" _l
  while IFS= read -r _l; do
    if [[ "$_l" =~ $_e ]]; then log_fail "$_m"; return; fi
  done <<EOF
$_p
EOF
  return 0
}

# Appends to a FILE, not a shell variable: most callers invoke the spawn_*
# helpers via command substitution ($(...)), which runs in a SUBSHELL — a
# variable mutated there is invisible to this script's own trap. A file write
# is a real filesystem effect and survives the subshell exiting, so cleanup()
# below reliably reaps every throwaway marked sleep proc this suite spawns,
# including the ones a test deliberately leaves alive (spared-by-design
# fixtures like an other-workspace or fresh sibling).
track() { [[ -n "$SPAWNED_PIDS_FILE" ]] && echo "$1" >> "$SPAWNED_PIDS_FILE"; }

cleanup() {
  local p
  if [[ -n "${SPAWNED_PIDS_FILE:-}" && -f "$SPAWNED_PIDS_FILE" ]]; then
    while IFS= read -r p; do
      [[ -n "$p" ]] && kill -9 "$p" >/dev/null 2>&1 || true
    done < "$SPAWNED_PIDS_FILE"
  fi
  if [[ -n "${TMP_ROOT:-}" && -d "$TMP_ROOT" ]]; then
    rm -rf "$TMP_ROOT"
  fi
}
trap cleanup EXIT

# Spawn a long-lived process whose command line embeds $1 as argv[0] (so the
# reaper's `vitest`+workspace substring match and `pgrep -f` can find it) and
# print its pid. The process is a plain `sleep` — no real test runner needed.
spawn_marked() {
  local argv0="$1"
  bash -c 'exec -a "$0" sleep 600' "$argv0" >/dev/null 2>&1 &
  local pid=$!
  track "$pid"
  echo "$pid"
}

# Spawn a MATCHED launcher whose argv[0] embeds $1 (the vitest token + a workspace
# path) which FIRST backgrounds a token-less `sleep` child (its argv is plain
# "sleep 600" — NO token) and THEN execs into a marked sleep. The launcher matches
# the reaper's guards while its LIVE descendant does not — the SPEC-0009 P2 fixture
# (a child whose argv dropped the token must still be reaped via the tree walk).
# The child's ppid == the launcher pid (exec keeps the pid). Prints the launcher pid.
spawn_parent_with_child() {
  local argv0="$1"
  bash -c 'sleep 600 & exec -a "$0" sleep 600' "$argv0" >/dev/null 2>&1 &
  local pid=$!
  track "$pid"
  echo "$pid"
}

# alive <pid> - true while the process exists and has not terminated. A
# zombie (ps state Z) has terminated: in a container whose PID 1 never reaps
# orphans, a killed fixture member stays defunct with PPID 1 forever, and
# kill -0 alone would report it alive.
alive() {
  local st
  kill -0 "$1" >/dev/null 2>&1 || return 1
  st="$(ps -o stat= -p "$1" 2>/dev/null)" || st=""
  [[ "$st" != *Z* ]]
}

# wait_marker_gone <marker> <deadline-seconds> - same poll for processes known
# only by a unique argv marker (pgrep -f). Returns when none is left or the
# deadline passes; the caller's own survivor check then reports and fails.
wait_marker_gone() {
  local marker="$1" deadline="$2" i=0
  [[ "$deadline" =~ ^[0-9]+$ && "$deadline" -ge 5 ]] || log_fail "wait_marker_gone: deadline must be an integer >= 5 seconds (got '$deadline')"
  while (( i < deadline * 10 )); do
    pgrep -f "$marker" >/dev/null 2>&1 || return 0
    sleep 0.1
    i=$(( i + 1 ))
  done
  return 0
}

# wait_gone <pid>... <deadline-seconds> - poll (0.1s) until every pid is dead,
# replacing a fixed settle `sleep` that precedes an EXPECTED death. Returns at
# once when they are all gone; fails the test naming the survivor when the
# deadline passes. The deadline is at least 5s, so it tolerates CI load better
# than the 1s settle it replaces. A caller may set WAIT_LABEL (local) so the
# FAIL line names its own test and plan row. Survival checks keep a fixed settle: a poll
# cannot prove that something does NOT happen.
wait_gone() {
  local deadline="${!#}" n=$(( $# - 1 )) i=0 ticks p
  [[ "$deadline" =~ ^[0-9]+$ && "$deadline" -ge 5 ]] || log_fail "wait_gone: deadline must be an integer >= 5 seconds (got '$deadline')"
  ticks=$(( deadline * 10 ))
  while (( i < ticks )); do
    local live=0
    for p in "${@:1:$n}"; do alive "$p" && live=1; done
    [[ "$live" -eq 0 ]] && return 0
    sleep 0.1
    i=$(( i + 1 ))
  done
  for p in "${@:1:$n}"; do alive "$p" && log_fail "${WAIT_LABEL:-wait_gone}: wait_gone found pid $p still alive after ${deadline}s"; done
  return 0
}

# Parse the reaper's OWN reported reaped-pids list from its stdout — the
# `reaped pids:<space-list>` line the reaper prints alongside `reaped: N`
# (empty tail when it reaped nothing). This is what lets test_018 ATTRIBUTE a
# reap to the reaper itself instead of inferring it from a proc's liveness
# (which an external kill would mis-attribute). SPEC test-018-legacy-spare-attribution.
reaped_pids_of() { printf '%s\n' "$1" | sed -n 's/^reaped pids://p'; }

# True iff <pid> ($1) appears as a token in the reaper's reported reaped-pids
# list parsed from the reaper stdout ($2).
reaper_reaped_pid() {
  local want="$1" tok
  for tok in $(reaped_pids_of "$2"); do
    [[ "$tok" == "$want" ]] && return 0
  done
  return 1
}

check_deps() {
  log_info "Checking dependencies..."
  command -v bash >/dev/null 2>&1 || log_skip "bash not found"
  command -v ps >/dev/null 2>&1 || log_skip "ps not found"
  command -v pgrep >/dev/null 2>&1 || log_skip "pgrep not found"
  command -v mktemp >/dev/null 2>&1 || log_skip "mktemp not found"
  TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aai-run-tests-test.XXXXXX")"
  SPAWNED_PIDS_FILE="$TMP_ROOT/.spawned_pids"
  : > "$SPAWNED_PIDS_FILE"
  log_pass "Dependencies checked"
}

# --- TEST-001 — real exit-code passthrough (Spec-AC-01) -----------------------
test_001() {
  log_info "TEST-001: wrapper exists; runs cmd in own group; returns REAL exit code..."
  [[ -f "$RUN_TESTS_SCRIPT" ]] || log_fail "wrapper script not found: $RUN_TESTS_SCRIPT"
  local rc
  sh "$RUN_TESTS_SCRIPT" sh -c 'exit 0' >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "a succeeding command must yield exit 0 (got $rc)"
  sh "$RUN_TESTS_SCRIPT" sh -c 'exit 7' >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 7 ]] || log_fail "a failing command must pass through its real exit code 7 (got $rc)"
  log_pass "wrapper returns the command's real exit code (0 and 7)"
}

# --- TEST-002 — SAFETY: leaky child leaves NO survivor (Spec-AC-02) -----------
# RED-proofed: against a no-group-kill stub wrapper the backgrounded sleep
# survives, so "no descendant survives" fails RED.
test_002() {
  log_info "TEST-002: leaky child (backgrounds sleep, exits 0) -> prompt return, exit 0, NO survivor..."
  local marker="aai_leak_${$}_${RANDOM}_vitest"
  local start end rc
  start="$(date +%s)"
  # Leaky child: backgrounds a long-lived marked sleep, then exits 0.
  sh "$RUN_TESTS_SCRIPT" bash -c "( exec -a $marker sleep 600 ) & exit 0" >/dev/null 2>&1; rc=$?
  end="$(date +%s)"
  [[ "$rc" -eq 0 ]] || log_fail "a leaky child that exits 0 must yield exit 0 (got $rc)"
  [[ $((end - start)) -lt 30 ]] || log_fail "wrapper must return promptly, took $((end - start))s"
  # Give any straggler a moment, then assert the marker is gone.
  wait_marker_gone "$marker" 5
  if pgrep -f "$marker" >/dev/null 2>&1; then
    local survivors
    survivors="$(pgrep -f "$marker" | tr '\n' ' ')"
    kill -9 $survivors >/dev/null 2>&1 || true
    log_fail "leaky descendant survived the wrapper (pids: $survivors) — no group-kill"
  fi
  log_pass "leaky child reaped: no descendant of the spawned group survives"
}

# --- TEST-003 — timeout kill -> exit 124, no survivors (Spec-AC-03) -----------
test_003() {
  log_info "TEST-003: never-exiting cmd killed at AAI_TEST_TIMEOUT -> ~timeout return, exit 124, no survivors..."
  local marker="aai_timeout_${$}_${RANDOM}_vitest"
  local start end rc
  start="$(date +%s)"
  AAI_TEST_TIMEOUT=2 sh "$RUN_TESTS_SCRIPT" bash -c "exec -a $marker sleep 600" >/dev/null 2>&1; rc=$?
  end="$(date +%s)"
  [[ "$rc" -eq 124 ]] || log_fail "a timed-out command must exit 124 (got $rc)"
  [[ $((end - start)) -lt 15 ]] || log_fail "wrapper must return within ~timeout, took $((end - start))s"
  wait_marker_gone "$marker" 5
  if pgrep -f "$marker" >/dev/null 2>&1; then
    local survivors
    survivors="$(pgrep -f "$marker" | tr '\n' ' ')"
    kill -9 $survivors >/dev/null 2>&1 || true
    log_fail "timed-out command left a survivor (pids: $survivors)"
  fi
  log_pass "timeout kills the tree, exits 124, leaves no survivors"
}

# --- TEST-004 — exit-code fidelity: 0 / N / 124 (Spec-AC-04) ------------------
test_004() {
  log_info "TEST-004: exit fidelity — success->0, fail->N, timeout->124 (hung distinguishable from failed)..."
  local rc
  sh "$RUN_TESTS_SCRIPT" sh -c 'exit 0' >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "success must map to 0 (got $rc)"
  sh "$RUN_TESTS_SCRIPT" sh -c 'exit 5' >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 5 ]] || log_fail "a command exiting N must map to N=5 (got $rc)"
  local marker="aai_fidelity_${$}_${RANDOM}_vitest"
  AAI_TEST_TIMEOUT=2 sh "$RUN_TESTS_SCRIPT" bash -c "exec -a $marker sleep 600" >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 124 ]] || log_fail "a timeout must map to 124, distinct from an ordinary failure (got $rc)"
  # 124 must be distinguishable from an ordinary failing exit code.
  [[ "$rc" -ne 5 ]] || log_fail "timeout code must differ from the ordinary-failure code"
  pkill -f "$marker" >/dev/null 2>&1 || true
  log_pass "exit codes: success=0, failure=N, timeout=124 (all distinct)"
}

# --- TEST-005 — SAFETY: reaper is workspace-scoped, never global (Spec-AC-05) --
# RED-proofed: against a bare `pkill -f vitest` stub the NON-matching sibling in
# a different workspace is also killed, so "non-matching survives" fails RED.
test_005() {
  log_info "TEST-005: reaper kills only vitest+THIS-workspace; a non-matching (other workspace) sibling SURVIVES..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws other match_pid other_pid out
  local WAIT_LABEL="TEST-005 (plan row TEST-014)"
  ws="$(mktemp -d "$TMP_ROOT/ws.XXXXXX")"
  other="$(mktemp -d "$TMP_ROOT/other.XXXXXX")"
  # Matching: cmd line contains vitest + THIS workspace as a proper path component
  # (the '/' after ${ws} ensures *"${WORKSPACE}/"* matches).
  match_pid="$(spawn_marked "vitest_run_${ws}/worker")"
  # Non-matching: contains vitest but a DIFFERENT workspace path (other.XXXX ≠ ws.XXXX).
  other_pid="$(spawn_marked "vitest_run_${other}/worker")"
  sleep 1
  alive "$match_pid" || log_fail "fixture setup: matching proc $match_pid not alive"
  alive "$other_pid" || log_fail "fixture setup: non-matching proc $other_pid not alive"
  out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH= AAI_REAP_MIN_AGE_SECS=0 sh "$REAP_SCRIPT" 2>&1)"  # legacy mode: strip any ambient AAI_REAP_STEP_START_EPOCH (fu-reaper-epoch-export-fails-test005)
  wait_gone "$match_pid" 5
  alive "$match_pid" && log_fail "reaper failed to kill the in-workspace vitest proc $match_pid"
  alive "$other_pid" || log_fail "reaper over-reached: killed a NON-matching (other-workspace) sibling $other_pid — never-global invariant violated"
  assert_payload_line_matches_i "$out" "reaped: *[1-9]" "reaper must report a non-zero reaped count (got: $out)"
  log_pass "reaper kills only the in-workspace match; the other-workspace sibling survives"
}

# --- TEST-006 — epoch guard: post-step sibling spared, pre-step reaped (Spec-AC-01/02, migrated) ----
# MIGRATED off the fixed-threshold margin-hope (etime >= MIN_AGE=5 with wide
# sleeps) onto the deterministic STEP-START-EPOCH contract: the decision is by
# CONSTRUCTION (relative to a captured step boundary), not by hoping reaper
# overhead stays under a constant.
test_006() {
  log_info "TEST-006: epoch guard — a post-step-boundary matching proc is NOT reaped; a pre-step one IS..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws old_pid step_start fresh_pid out
  ws="$(mktemp -d "$TMP_ROOT/ws6.XXXXXX")"
  # Old matching process predates the step boundary.
  old_pid="$(spawn_marked "vitest_old_${ws}/worker")"
  # SAME zero-slack boundary defect TEST-017 had (see its comment): the reaper
  # reaps iff start_epoch < STEP_START - GRACE(2), and `start_epoch` is derived
  # from a FLOOR-truncated etime, so the minimum reliably-reapable gap is
  # GRACE(2) + 1s truncation = 3s (4s counting the `date +%s` quantization of
  # step_start). The former `sleep 3` sat EXACTLY on that boundary with ZERO
  # slack and flaked under CI load ("reaper failed to reap the pre-step matching
  # proc", observed on PR #131). `sleep 6` leaves 3s of slack under the lenient
  # model and 2s under the conservative one. DO NOT NARROW this back toward 3s:
  # re-derive the slack from GRACE first. Only the PRE-step side needs the
  # margin — the fresh sibling below is spawned after step_start, so it is
  # unambiguously post-boundary.
  sleep 6   # AGE-WAIT min=6
  # Step boundary captured HERE — everything spawned at/after this instant is
  # this step's own work and must be spared regardless of reaper overhead.
  step_start="$(date +%s)"
  fresh_pid="$(spawn_marked "vitest_fresh_${ws}/worker")"
  alive "$old_pid" || log_fail "fixture setup: old proc $old_pid not alive"
  alive "$fresh_pid" || log_fail "fixture setup: fresh proc $fresh_pid not alive"
  out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH="$step_start" sh "$REAP_SCRIPT" 2>&1)"
  wait_gone "$old_pid" 5
  alive "$old_pid" && log_fail "reaper failed to reap the pre-step matching proc $old_pid"
  alive "$fresh_pid" || log_fail "reaper killed a FRESH sibling $fresh_pid spawned at/after the step boundary — epoch guard violated"
  log_pass "epoch guard reaps the pre-step tree and spares the post-step-boundary sibling, deterministically"
}

# --- TEST-007 — SKILL_LOOP routing + preflight + tick accounting (Spec-AC-07) --
test_007() {
  log_info "TEST-007: grep SKILL_LOOP — wrapper routing, preflight count+warn+reap, tick-log lingering_procs/free_memory..."
  [[ -f "$SKILL_LOOP_DOC" ]] || log_fail "missing $SKILL_LOOP_DOC"
  grep -qF "aai-run-tests.sh" "$SKILL_LOOP_DOC" \
    || log_fail "SKILL_LOOP must route test commands through aai-run-tests.sh"
  grep -qF "aai-reap-tests.sh" "$SKILL_LOOP_DOC" \
    || log_fail "SKILL_LOOP must run the scoped reaper aai-reap-tests.sh"
  grep -qiE "pre-?flight" "$SKILL_LOOP_DOC" \
    || log_fail "SKILL_LOOP must describe a pre-flight workspace proc count"
  grep -qF "lingering_procs" "$SKILL_LOOP_DOC" \
    || log_fail "SKILL_LOOP must record lingering_procs in the tick log"
  grep -qF "free_memory" "$SKILL_LOOP_DOC" \
    || log_fail "SKILL_LOOP must record free_memory in the tick log"
  log_pass "SKILL_LOOP wires wrapper routing + preflight/reap + tick-log accounting"
}

# --- TEST-008 — VALIDATION routes via wrapper + reaps (Spec-AC-08) ------------
test_008() {
  log_info "TEST-008: grep VALIDATION — discovered tests via aai-run-tests.sh + reap on step boundary..."
  [[ -f "$VALIDATION_DOC" ]] || log_fail "missing $VALIDATION_DOC"
  grep -qF "aai-run-tests.sh" "$VALIDATION_DOC" \
    || log_fail "VALIDATION must run discovered test commands through aai-run-tests.sh"
  grep -qF "aai-reap-tests.sh" "$VALIDATION_DOC" \
    || log_fail "VALIDATION must reap workspace survivors via aai-reap-tests.sh on the step boundary"
  log_pass "VALIDATION routes discovered tests through the wrapper and reaps on the boundary"
}

# --- TEST-009 — DYNAMIC_SKILLS documents wrapper routing (Spec-AC-09) ---------
test_009() {
  log_info "TEST-009: grep DYNAMIC_SKILLS — generated aai-test-* skills route through the wrapper..."
  [[ -f "$DYNAMIC_SKILLS_DOC" ]] || log_fail "missing $DYNAMIC_SKILLS_DOC"
  grep -qF "aai-run-tests.sh" "$DYNAMIC_SKILLS_DOC" \
    || log_fail "DYNAMIC_SKILLS must document that generated aai-test-* skills route through aai-run-tests.sh"
  log_pass "DYNAMIC_SKILLS documents wrapper routing for generated test skills"
}

# --- TEST-010 — bootstrap emits wrapped cmd + leak-safe vitest guidance (Spec-AC-10)
# RED-proofed: the pre-change generator emits a BARE `npm exec vitest run` and no
# leak-safe guidance.
test_010() {
  log_info "TEST-010: bootstrap on a vitest fixture -> generated unit cmd wrapped + leak-safe vitest guidance; no config overwrite..."
  [[ -f "$BOOTSTRAP_SCRIPT" ]] || log_fail "missing $BOOTSTRAP_SCRIPT"
  local fx unit marker existing_before existing_after
  fx="$(mktemp -d "$TMP_ROOT/bootstrap.XXXXXX")"
  cat > "$fx/package.json" <<'JSON'
{
  "name": "vitest-fixture",
  "version": "1.0.0",
  "devDependencies": { "vitest": "^1.0.0" }
}
JSON
  cat > "$fx/vitest.config.ts" <<'TS'
import { defineConfig } from "vitest/config";
export default defineConfig({ test: { pool: "threads" } });
TS
  existing_before="$(cat "$fx/vitest.config.ts")"

  bash "$BOOTSTRAP_SCRIPT" "$fx" >/dev/null 2>&1 || log_fail "bootstrap run failed on the vitest fixture"

  unit="$fx/.claude/skills/aai-test-unit/SKILL.md"
  marker="$fx/.claude/skills/AAI_DYNAMIC_SKILLS.md"
  [[ -f "$unit" ]] || log_fail "bootstrap did not generate the aai-test-unit skill"

  # Wrapped, not bare: the detected vitest command must be prefixed by BOTH
  # platform wrappers (SPEC-0191 — bash-only generated skills are the Windows
  # WSL E_ACCESSDENIED footgun).
  grep -qF ".aai/scripts/aai-run-tests.sh" "$unit" \
    || log_fail "generated unit-test command must be WRAPPED via .aai/scripts/aai-run-tests.sh (bare command is the RED state)"
  grep -Eq "aai-run-tests\.sh.*vitest" "$unit" \
    || log_fail "the POSIX wrapper must prefix the detected vitest command in the generated skill"
  grep -qF "powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1" "$unit" \
    || log_fail "generated unit-test command must also name the Windows .ps1 wrapper"
  grep -Eq "aai-run-tests\.ps1.*vitest" "$unit" \
    || log_fail "the Windows wrapper must prefix the detected vitest command in the generated skill"

  # Leak-safe vitest guidance emitted somewhere in the generated outputs.
  grep -rqF "maxForks" "$fx/.claude/skills/" \
    || log_fail "bootstrap must emit leak-safe vitest guidance (maxForks) when vitest is detected"
  grep -rqiE "pool['\": ]+.*forks|pool.*forks" "$fx/.claude/skills/" \
    || log_fail "bootstrap must emit leak-safe vitest guidance (pool: 'forks')"
  grep -rqF "teardownTimeout" "$fx/.claude/skills/" \
    || log_fail "bootstrap must emit leak-safe vitest guidance (teardownTimeout)"

  # Must NOT overwrite the user's existing vitest config.
  existing_after="$(cat "$fx/vitest.config.ts")"
  [[ "$existing_before" == "$existing_after" ]] \
    || log_fail "bootstrap must NOT overwrite an existing user vitest config"

  log_pass "bootstrap wraps the generated vitest command + emits leak-safe guidance without overwriting user config"
}

# --- TEST-011 — user docs describe the 4-part leak-safe contract (Spec-AC-11) --
test_011() {
  log_info "TEST-011: grep USER_GUIDE / SKILL_BOOTSTRAP — 4-part leak-safe test contract documented..."
  # AC-11 is USER_GUIDE and/or SKILL_BOOTSTRAP: at least ONE doc must carry the
  # COMPLETE four-part contract (killable group + timeout, bounded forks, scoped
  # reaper never global, tick-log accounting) with both scripts named.
  local doc complete=0
  for doc in "$USER_GUIDE_DOC" "$SKILL_BOOTSTRAP_DOC"; do
    [[ -f "$doc" ]] || continue
    grep -qF "aai-run-tests.sh" "$doc" || continue
    grep -qF "aai-reap-tests.sh" "$doc" || continue
    grep -qiE "process group|killable group|group-kill" "$doc" || continue
    grep -qiE "maxForks|bounded fork|pool.*forks" "$doc" || continue
    grep -qiE "workspace|etime|never global|scoped reap" "$doc" || continue
    grep -qiE "lingering_procs|tick[- ]log|accounting|free_memory" "$doc" || continue
    complete=1
  done
  [[ "$complete" -eq 1 ]] \
    || log_fail "USER_GUIDE or SKILL_BOOTSTRAP must document the FULL 4-part leak-safe test contract (killable group + timeout, bounded forks, scoped reaper never-global, tick-log accounting)"
  log_pass "user docs describe the 4-part leak-safe test contract"
}

# --- TEST-012 — SAFETY: reaper does NOT over-kill a prefix-sibling workspace (E1 fix) -----
# RED-proofed: against the original substring guard (*"$WORKSPACE"*) the prefix-sibling
# process — whose argv[0] embeds ${ws}-fork (WORKSPACE is a string prefix of that path) —
# is also killed (over-kill E1, live-confirmed by reviewer). The path-separator guard
# *"${WORKSPACE}/"* fixes this by requiring a literal '/' after the workspace path, so
# /x/myproject does NOT match /x/myproject-fork.
test_012() {
  log_info "TEST-012: prefix-sibling safety — reaper scoped to WORKSPACE must NOT kill a process in WORKSPACE-fork..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws ws_fork match_pid prefix_pid out
  ws="$(mktemp -d "$TMP_ROOT/myproject.XXXXXX")"
  # The fork workspace is a PATH whose name begins with the base workspace name.
  # Its path is a string-prefix sibling (e.g. /tmp/.../myproject.XXXX-fork).
  # This does NOT need to be a real directory — the reaper only inspects argv[0].
  ws_fork="${ws}-fork"
  # In-workspace: cmd line contains vitest + THIS workspace as a proper path component.
  match_pid="$(spawn_marked "vitest_run_${ws}/worker")"
  # Prefix-sibling: contains vitest + the FORK workspace (WORKSPACE is a string prefix
  # of this path). Must NOT be killed when reaping for ws.
  prefix_pid="$(spawn_marked "vitest_run_${ws_fork}/worker")"
  sleep 1
  alive "$match_pid" || log_fail "fixture setup: match proc $match_pid not alive"
  alive "$prefix_pid" || log_fail "fixture setup: prefix-sibling proc $prefix_pid not alive"
  out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH= AAI_REAP_MIN_AGE_SECS=0 sh "$REAP_SCRIPT" 2>&1)"  # legacy mode: strip any ambient AAI_REAP_STEP_START_EPOCH (fu-reaper-epoch-export-fails-test005)
  wait_gone "$match_pid" 5
  alive "$match_pid" && log_fail "reaper failed to kill the in-workspace vitest proc $match_pid"
  alive "$prefix_pid" \
    || log_fail "reaper over-killed: killed prefix-sibling proc $prefix_pid in ${ws_fork} — pre-fix substring match (E1)"
  assert_payload_line_matches_i "$out" "reaped: *[1-9]" "reaper must report a non-zero reaped count (got: $out)"
  log_pass "prefix-sibling workspace process survives; in-workspace process reaped (E1 fixed)"
}

test_013() {
  log_info "TEST-013: reaper runs under POSIX sh (dash), not bash-only [[ ]] (W1)..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  # Static guard: a #!/bin/sh script must not use bash-only [[ ]] in CODE
  # (comments are stripped so a mention of the construct doesn't false-positive).
  ! sed 's/#.*$//' "$REAP_SCRIPT" | qgrep -qE '\[\[' || log_fail "reaper (#!/bin/sh) must not use bash-only [[ ]] in code (W1)"
  # Dynamic guard: under a strict POSIX shell (dash) the reaper must (a) run with
  # NO shell errors on stderr and (b) actually reap an in-workspace match whose age
  # exceeds the threshold. bash-only constructs no-op or error under dash: [[ ]] →
  # 'not found' (guard skips every proc → reaped 0); 10# base-notation in the etime
  # arithmetic → 'expecting EOF' errors → age falls back to 0 → old leaks spared
  # (silent under-reap on Linux). This exercises BOTH the guard and the etime path.
  if command -v dash >/dev/null 2>&1; then
    local ws match_pid out err
    ws="$(mktemp -d "$TMP_ROOT/posix.XXXXXX")"
    match_pid="$(spawn_marked "vitest_run_${ws}/worker")"
    sleep 2   # let the match age past the 1s threshold below (exercises etime parsing)
    alive "$match_pid" || log_fail "fixture setup: match proc $match_pid not alive"
    err="$TMP_ROOT/dash-stderr.$$"
    out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH= AAI_REAP_MIN_AGE_SECS=1 dash "$REAP_SCRIPT" 2>"$err")"  # legacy mode: strip any ambient AAI_REAP_STEP_START_EPOCH
    wait_gone "$match_pid" 5
    if grep -qiE 'not found|expecting EOF|arithmetic|[Ss]yntax error|unexpected' "$err"; then
      log_fail "reaper emitted shell errors under dash (bashism) — $(tr '\n' ';' < "$err")"
    fi
    alive "$match_pid" && log_fail "reaper under dash did not reap the aged in-workspace proc $match_pid — bashism no-op/under-reap under POSIX sh (W1)"
    assert_payload_line_matches_i "$out" "reaped: *[1-9]" "reaper under dash must report a non-zero reaped count (got: $out)"

    # Extend W1 to the EPOCH path (Spec-AC-04): the STEP-START-relative
    # decision must also be bashism-free under dash — spare a post-step
    # sibling, reap a pre-step survivor, in the SAME dash invocation contract.
    local ws2 old_pid step_start fresh_pid out2 err2
    ws2="$(mktemp -d "$TMP_ROOT/posix-epoch.XXXXXX")"
    old_pid="$(spawn_marked "vitest_epoch_old_${ws2}/worker")"
    # SAME zero-slack boundary defect as TEST-006/TEST-017 (see their comments):
    # the minimum reliably-reapable pre-step gap is GRACE(2) + 1s etime
    # floor-truncation = 3s (4s counting step_start's own `date +%s`
    # quantization), so `sleep 3` sat EXACTLY on the boundary. It survived local
    # runs only because this branch needs `dash` (absent on many macOS hosts) and
    # so effectively ran on CI alone. DO NOT NARROW back toward 3s: re-derive the
    # slack from GRACE first.
    sleep 6   # AGE-WAIT min=6
    step_start="$(date +%s)"
    fresh_pid="$(spawn_marked "vitest_epoch_fresh_${ws2}/worker")"
    alive "$old_pid" || log_fail "fixture setup: epoch-old proc $old_pid not alive"
    alive "$fresh_pid" || log_fail "fixture setup: epoch-fresh proc $fresh_pid not alive"
    err2="$TMP_ROOT/dash-epoch-stderr.$$"
    out2="$(AAI_REAP_WORKSPACE="$ws2" AAI_REAP_STEP_START_EPOCH="$step_start" dash "$REAP_SCRIPT" 2>"$err2")"
    wait_gone "$old_pid" 5
    if grep -qiE 'not found|expecting EOF|arithmetic|[Ss]yntax error|unexpected' "$err2"; then
      log_fail "epoch mode emitted shell errors under dash (bashism) — $(tr '\n' ';' < "$err2")"
    fi
    alive "$old_pid" && log_fail "epoch mode under dash failed to reap the pre-step survivor $old_pid"
    alive "$fresh_pid" || log_fail "epoch mode under dash killed the post-step-boundary sibling $fresh_pid"
    assert_payload_line_matches_i "$out2" "reaped: *[1-9]" "epoch mode under dash must report a non-zero reaped count (got: $out2)"

    log_pass "reaper runs clean under POSIX sh (dash): no bashisms in legacy OR epoch path (W1 fixed + extended)"
  else
    log_pass "reaper contains no bash-only [[ ]] in code (W1); dash absent, dynamic check skipped"
  fi
}

# --- TEST-014 — P1: wrapper under dash reaps a REPARENTED leaky child (SPEC-0009 P1)
# RED-proofed: the `set -m` wrapper under NON-interactive dash (the Linux /bin/sh)
# never creates the process group, so a reparented sleeper survives `kill -$PGID`.
# The setsid/perl session-leader fix turns it GREEN. The original miss was that ALL
# tests ran under macOS bash (where `set -m` DOES create the group), hiding the
# Linux break — so this test runs the wrapper EXPLICITLY under `dash`.
test_014() {
  log_info "TEST-014: wrapper under dash — reparented leaky child leaves NO survivor (P1)..."
  command -v dash >/dev/null 2>&1 || { log_pass "dash absent; P1 dash test skipped"; return 0; }
  local marker="aai_p1dash_${$}_${RANDOM}_vitest"
  local start end rc
  start="$(date +%s)"
  # The leaky child REPARENTS its worker: a subshell backgrounds a marked sleep,
  # then the parent exits 0, orphaning the sleeper to init — only a real
  # session/process-group (NOT `set -m` under dash) keeps it killable.
  dash "$RUN_TESTS_SCRIPT" bash -c "( exec -a $marker sleep 300 ) & exit 0" >/dev/null 2>&1; rc=$?
  end="$(date +%s)"
  [[ "$rc" -eq 0 ]] || log_fail "a leaky child that exits 0 must yield exit 0 under dash (got $rc)"
  [[ $((end - start)) -lt 30 ]] || log_fail "wrapper under dash must return promptly, took $((end - start))s"
  wait_marker_gone "$marker" 5
  if pgrep -f "$marker" >/dev/null 2>&1; then
    local survivors
    survivors="$(pgrep -f "$marker" | tr '\n' ' ')"
    kill -9 $survivors >/dev/null 2>&1 || true
    log_fail "reparented leaky descendant SURVIVED the wrapper under dash (pids: $survivors) — set -m does not create a group under dash (P1)"
  fi
  # Regression: the new group mechanism must NOT break exit-code / timeout fidelity
  # under dash (setsid/perl exec keeps the pid, so wait sees the real status).
  dash "$RUN_TESTS_SCRIPT" sh -c 'exit 7' >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 7 ]] || log_fail "exit-code fidelity broke under dash: exit 7 -> $rc"
  AAI_TEST_TIMEOUT=2 dash "$RUN_TESTS_SCRIPT" sh -c 'sleep 300' >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 124 ]] || log_fail "timeout must still map to 124 under dash (got $rc)"
  log_pass "wrapper under dash reaps the reparented child AND keeps exit/timeout fidelity (P1 fixed)"
}

# --- TEST-015 — P2: reaper kills the WHOLE matched tree incl. a token-less child --
# RED-proofed: the pre-fix reaper TERMs only the matched launcher pid, so a
# descendant whose argv dropped the vitest token survives. The tree/group kill turns
# it GREEN. Regression: a DIFFERENT-workspace tree and a FRESH sibling MUST still
# survive — the fix widens completeness for the matched target only, never the E1
# workspace scope or the etime guard.
test_015() {
  log_info "TEST-015: reaper kills the matched launcher AND its token-less descendant; other-ws + post-step-boundary fresh survive (P2, migrated)..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws other p_pid p_child o_pid o_child step_start fresh_pid out
  ws="$(mktemp -d "$TMP_ROOT/p2ws.XXXXXX")"
  other="$(mktemp -d "$TMP_ROOT/p2other.XXXXXX")"
  p_pid="$(spawn_parent_with_child "vitest_run_${ws}/worker")"
  o_pid="$(spawn_parent_with_child "vitest_run_${other}/worker")"
  # FOURTH site of the same zero-slack defect as TEST-006/013/017 — and a
  # REPEAT: commit eedea6d once widened this to `sleep 8` for exactly this
  # CI-load race, and the epoch-mode migration (d45fe4e) narrowed it back to 4 on
  # the reasoning the old comment here used ("comfortably beyond GRACE(2)").
  # That reasoning is WRONG: the pre-step gap must exceed
  # GRACE(2) + 1s etime floor-truncation + 1s `date +%s` quantization = 4s, so
  # `sleep 4` sat AT the conservative minimum — measured real slack was ~60ms,
  # supplied only by the pgrep/ps calls below. Restored to `sleep 8` (4s slack).
  # DO NOT NARROW: re-derive from GRACE first. The deterministic spare/reap
  # boundary itself is pinned by TEST-021, not by this margin.
  sleep 8   # AGE-WAIT min=8 - let the forked child come up AND clear the epoch boundary band
  p_child="$(pgrep -P "$p_pid" | qhead -1)"
  o_child="$(pgrep -P "$o_pid" | qhead -1)"
  [[ -n "$p_child" ]] || log_fail "fixture: matched launcher $p_pid has no live child"
  track "$p_child"; [[ -n "$o_child" ]] && track "$o_child"
  # The descendant must NOT carry the token — that is the whole point of P2.
  if ps -o args= -p "$p_child" 2>/dev/null | qgrep -q "vitest"; then
    log_fail "fixture invalid: the descendant argv still carries the vitest token"
  fi
  # Step boundary captured HERE — both matched trees predate it; the fresh
  # sibling below is spawned at/after it and must survive DETERMINISTICALLY
  # (epoch guard by construction, not a margin-hope on ps etime granularity).
  step_start="$(date +%s)"
  fresh_pid="$(spawn_marked "vitest_fresh_${ws}/worker")"
  alive "$p_pid"   || log_fail "fixture: matched launcher $p_pid not alive"
  alive "$p_child" || log_fail "fixture: token-less child $p_child not alive"
  alive "$o_pid"   || log_fail "fixture: other-ws launcher $o_pid not alive"
  out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH="$step_start" sh "$REAP_SCRIPT" 2>&1)"
  wait_gone "$p_pid" "$p_child" 5
  alive "$p_pid"   && log_fail "reaper failed to kill the matched launcher $p_pid"
  alive "$p_child" && log_fail "reaper left the token-less descendant $p_child resident — matched tree not fully reaped (P2)"
  alive "$o_pid"   || log_fail "reaper over-reached: killed the DIFFERENT-workspace launcher $o_pid — E1 workspace scope broadened"
  if [[ -n "$o_child" ]]; then
    alive "$o_child" || log_fail "reaper over-reached: killed the DIFFERENT-workspace child $o_child — E1 workspace scope broadened"
  fi
  alive "$fresh_pid" || log_fail "reaper over-reached: killed a FRESH sibling $fresh_pid spawned at/after the step boundary — epoch guard broadened"
  assert_payload_line_matches_i "$out" "reaped: *[1-9]" "reaper must report a non-zero reaped count (got: $out)"
  log_pass "reaper reaps the matched launcher + its token-less descendant; other-ws tree and post-step-boundary sibling survive (P2 fixed; E1+epoch intact)"
}

# --- TEST-016 — epoch mode is invariant to injected reaper delay (Spec-AC-01/02) --
# RED-proofed: against a pre-change (fixed-threshold) reaper, the SAME scenario
# spares at delay=0 but FLIPS to reap at delay>=MIN_AGE+GRACE — the exact flake
# (PR #118/#119). The fixed reaper spares at BOTH delays because SNAP_NOW and the
# sampled etime grow together (overhead cancels out): start_epoch stays constant.
# AAI_REAP_MIN_AGE_SECS=5 is passed alongside STEP_START purely so the SAME
# invocation RED-proofs a pre-change reaper (which ignores STEP_START and falls
# back to its only guard, the fixed MIN_AGE); the fixed reaper's epoch mode
# ignores MIN_AGE entirely once STEP_START is valid.
test_016() {
  log_info "TEST-016: epoch mode — fresh sibling SPARED regardless of injected reaper delay (overhead-independent; RED-proofs the pre-change flake)..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws step_start fresh_pid out delay
  ws="$(mktemp -d "$TMP_ROOT/ws16.XXXXXX")"
  for delay in 0 7; do
    step_start="$(date +%s)"
    fresh_pid="$(spawn_marked "vitest_fresh16_${delay}_${ws}/worker")"
    alive "$fresh_pid" || log_fail "fixture setup: fresh proc $fresh_pid not alive (delay=$delay)"
    sleep "$delay"   # AGE-WAIT min=7 - simulate reaper overhead / host load between step-start and the reap sweep
    out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH="$step_start" AAI_REAP_MIN_AGE_SECS=5 sh "$REAP_SCRIPT" 2>&1)"
    sleep 1
    if ! alive "$fresh_pid"; then
      log_fail "reaper killed a FRESH sibling $fresh_pid at injected delay=${delay}s — overhead not cancelled (reaper output: $out)"
    fi
    kill -9 "$fresh_pid" >/dev/null 2>&1 || true
  done
  log_pass "epoch mode spares the fresh sibling identically at delay=0 and delay=7s (overhead-independent, deterministic)"
}

# --- TEST-017 — epoch mode reaps a genuine pre-step survivor regardless of MIN_AGE (Spec-AC-01) --
test_017() {
  log_info "TEST-017: epoch mode — a genuine PRE-STEP survivor is REAPED even at a MIN_AGE the legacy fixed threshold would have used to spare it..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws survivor_pid step_start out
  ws="$(mktemp -d "$TMP_ROOT/ws17.XXXXXX")"
  # Survivor predates the step: spawn it, wait, THEN capture step_start — so
  # survivor's start_epoch is strictly before STEP_START-GRACE.
  survivor_pid="$(spawn_marked "vitest_survivor17_${ws}/worker")"
  # MARGIN — DO NOT NARROW. Epoch mode reaps iff
  #   start_epoch < STEP_START - GRACE,   start_epoch = SNAP_NOW - age
  # with GRACE(2) the reaper's production default and `age` derived from
  # `ps etime`, which is FLOOR-truncated to whole seconds — so the computed
  # start_epoch can read up to ~1s LATER than the true spawn instant. The
  # minimum theoretically-clearing gap is therefore GRACE(2) + 1s(truncation)
  # = 3s, and counting the additional 1s quantization of the `date +%s` that
  # captures step_start below it is GRACE(2) + 1 + 1 = 4s. The former `sleep 3`
  # sat EXACTLY ON that boundary with ZERO slack, and flaked under CI load
  # ("reaped: 0", observed on PR #129). `sleep 6` leaves 3s of slack under the
  # lenient model and 2s under the conservative one. DO NOT NARROW this back
  # toward 3s: re-derive the slack from GRACE first — the deterministic
  # spare/reap boundary itself is pinned by TEST-021, not by this margin.
  sleep 6   # AGE-WAIT min=6
  step_start="$(date +%s)"
  alive "$survivor_pid" || log_fail "fixture setup: survivor proc $survivor_pid not alive"
  # MIN_AGE=999 is IRRELEVANT to epoch mode; if the reaper wrongly fell back to
  # legacy behavior here it would SPARE this (~6s old) survivor instead.
  out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH="$step_start" AAI_REAP_MIN_AGE_SECS=999 sh "$REAP_SCRIPT" 2>&1)"
  wait_gone "$survivor_pid" 5
  alive "$survivor_pid" && log_fail "epoch mode failed to reap a genuine pre-step survivor $survivor_pid (reaper output: $out)"
  assert_payload_line_matches_i "$out" "reaped: *[1-9]" "reaper must report a non-zero reaped count (got: $out)"
  log_pass "epoch mode reaps a genuine pre-step survivor regardless of a high legacy MIN_AGE"
}

# --- TEST-018 — fail-safe: invalid/unset/future STEP_START -> exact legacy MIN_AGE behavior (Spec-AC-03) --
test_018() {
  log_info "TEST-018: fail-safe — unset/empty/non-integer/negative/non-positive/future AAI_REAP_STEP_START_EPOCH falls back to EXACT legacy MIN_AGE behavior; never global..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws invalid old_pid fresh_pid out future
  local WAIT_LABEL="TEST-018 (plan row TEST-013)"
  future=$(( $(date +%s) + 100000 ))
  # LOAD-IMMUNE MARGINS (do not "widen" a single threshold — that is what flaked).
  # Legacy mode is the UNCHANGED pre-epoch fixed-threshold path, so it still
  # carries the whole-second `ps etime` rounding + reaper-overhead race that epoch
  # mode exists to fix. One MIN_AGE cannot thread BOTH needles under CI load, so
  # each DIRECTION gets a threshold where load pushes it AWAY from failure:
  #   - reap-old   : MIN_AGE=1 vs a ~3s-old proc — overhead only ages it further
  #                  (more reapable), so this direction cannot flip.
  #   - spare-fresh: MIN_AGE=60 vs a ~0s proc — flipping needs a 60s stall between
  #                  spawn and the reaper's ps sample, which is not plausible.
  # Both directions still prove the LEGACY path was taken (invalid STEP_START).
  reap_run() {  # reap_run <invalid-case> <min-age>
    case "$1" in
      UNSET) AAI_REAP_WORKSPACE="$ws" AAI_REAP_MIN_AGE_SECS="$2" env -u AAI_REAP_STEP_START_EPOCH sh "$REAP_SCRIPT" 2>&1 ;;  # truly absent, immune to an ambient export
      EMPTY) AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH="" AAI_REAP_MIN_AGE_SECS="$2" sh "$REAP_SCRIPT" 2>&1 ;;
      *)     AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH="$1" AAI_REAP_MIN_AGE_SECS="$2" sh "$REAP_SCRIPT" 2>&1 ;;
    esac
  }
  local cases=(UNSET EMPTY "abc" "-5" "0" "$future") ws_list=() old_list=() idx
  # SHARED AGING: spawn all six reap-old fixtures first (each with its OWN
  # workspace and its OWN process, so no case can see another's), age them in
  # ONE wait, then run the six reaps and the six spare-fresh attributions.
  for invalid in "${cases[@]}"; do
    ws="$(mktemp -d "$TMP_ROOT/ws18.XXXXXX")"
    ws_list+=("$ws")
    old_list+=("$(spawn_marked "vitest_old18_${ws}/worker")")
  done
  # The wait is asserted, not inferred from the reaps: on a loaded machine the spawns above alone age the
  # fixtures past MIN_AGE=1, so a lost wait stayed green there and went red only on an idle one.
  local aged_from; aged_from="$(date +%s)"
  sleep 3   # AGE-WAIT min=3
  [[ $(( $(date +%s) - aged_from )) -ge 3 ]] \
    || log_fail "TEST-018 (plan row TEST-013): the youngest reap-old fixture was not aged 3s before the reaps"
  for idx in "${!cases[@]}"; do
    invalid="${cases[$idx]}"
    # STATE ISOLATION: a FRESH workspace per case so the reaper (which matches by
    # AAI_REAP_WORKSPACE) can NEVER match a marker process spawned by an earlier
    # case or the other direction — the shared-workspace pollution that flaked
    # the spare-fresh assertion under CI load (reaped a leaked cross-iteration
    # proc). The split-direction margins below are unchanged.
    ws="${ws_list[$idx]}"
    old_pid="${old_list[$idx]}"
    # Direction 1 — legacy still REAPS a genuine pre-threshold survivor.
    alive "$old_pid" || log_fail "fixture setup: old proc $old_pid not alive (case='$invalid')"
    out="$(reap_run "$invalid" 1)"
    wait_gone "$old_pid" 5
    if alive "$old_pid"; then
      kill -9 "$old_pid" >/dev/null 2>&1 || true
      log_fail "fail-safe broken (case='$invalid'): legacy MIN_AGE=1 should have reaped the ~3s-old match (reaper output: $out)"
    fi

    # Direction 2 — legacy still SPARES a genuine fresh sibling. ATTRIBUTION,
    # not a liveness proxy (SPEC test-018-legacy-spare-attribution / Spec-AC-03):
    # assert fresh_pid is NOT in the reaper's OWN reported reaped-pids list, so
    # an EXTERNAL death of fresh_pid (a Linux ps-etime read race, an unrelated
    # runner kill) is no longer mis-attributed to the reaper. Only the reaper
    # actually reaping fresh_pid fails this direction — fresh_pid dying for a
    # non-reaper reason no longer flakes the test.
    fresh_pid="$(spawn_marked "vitest_fresh18_${ws}/worker")"
    alive "$fresh_pid" || log_fail "fixture setup: fresh proc $fresh_pid not alive (case='$invalid')"
    out="$(reap_run "$invalid" 60)"
    sleep 1
    # On ANY reaped>0 in this spare-fresh direction (suspicious under this
    # ~0s-fresh / MIN_AGE=60 fixture), DUMP evidence (Spec-AC-04): the
    # workspace-scoped `ps` snapshot + each reported pid's parsed etime — so a
    # Linux `ps etime` read-race that recurs in CI is captured with the data
    # needed to root-cause it. Silent on the normal `reaped: 0` path (no noise).
    if _payload_line_matches_i "$out" "reaped: *[1-9]"; then
      {
        echo "DIAG(test_018 spare-fresh case='$invalid'): reaper reported reaped>0 — evidence follows"
        echo "DIAG reaper output: $out"
        # Authoritative: the snapshot-time age the reaper computed per matched pid
        # (its own `reaped ages:` line) — root-causes a mis-reap at DECISION time.
        echo "DIAG reaper-computed ages:$(printf '%s\n' "$out" | sed -n 's/^reaped ages://p')"
        echo "DIAG workspace ps snapshot (pid ppid etime args, scoped to $ws):"
        ps axo pid=,ppid=,etime=,args= 2>/dev/null | grep -F "$ws" || true
        for _rp in $(reaped_pids_of "$out"); do
          echo "DIAG reported-pid $_rp parsed etime: $(ps -o etime= -p "$_rp" 2>/dev/null | tr -d ' ')"
        done
      } >&2
    fi
    if reaper_reaped_pid "$fresh_pid" "$out"; then
      log_fail "fail-safe broken (case='$invalid'): legacy MIN_AGE=60 reaper's OWN reaped-pids list claims the fresh match $fresh_pid (reaper output: $out)"
    fi
    # Guaranteed teardown of BOTH marker processes before the next case — a
    # reap-old that missed under load must not leak old_pid into a later case
    # (the fresh workspace above already isolates, but leave nothing running).
    kill -9 "$old_pid" "$fresh_pid" >/dev/null 2>&1 || true
  done
  log_pass "invalid/unset/future STEP_START falls back to EXACT legacy MIN_AGE behavior for every case (never global)"
}

# --- TEST-019 — portability: epoch mode is ps etime + date +%s ONLY (Spec-AC-04) --
test_019() {
  log_info "TEST-019: portability — epoch mode uses ONLY ps etime + the snapshot second; no ps -o lstart, no date -d/-j string parsing (aai-reap-tests.mjs)..."
  [[ -f "$REAP_MJS" ]] || log_fail "reaper module not found: $REAP_MJS"
  # Static guard on CODE only (comments legitimately name the forbidden constructs to document why they're avoided).
  local code
  code="$(sed 's#//.*$##' "$REAP_MJS")"
  assert_payload_not_contains "$code" 'lstart' "reaper must not parse ps -o lstart (BSD/GNU epoch-parsing minefield, LEARNED 2026-07-19)"
  assert_payload_line_not_matches "$code" 'date -d|date -j' "reaper must not use date -d/-j string parsing (BSD/GNU minefield, LEARNED 2026-07-19)"
  grep -qF 'AAI_REAP_STEP_START_EPOCH' "$REAP_MJS" \
    || log_fail "reaper must support AAI_REAP_STEP_START_EPOCH (epoch mode not implemented)"
  grep -qE "PS_MATCH_ARGS = \\[.*etime=" "$REAP_MJS" \
    || log_fail "reaper must list processes with ps etime= (PS_MATCH_ARGS)"
  grep -qF 'Date.now()' "$REAP_MJS" \
    || log_fail "reaper must capture the snapshot instant via Date.now()"
  log_pass "reaper source uses only ps etime + the snapshot second (no lstart, no date -d/-j string parsing)"
}

# --- TEST-020 — producer wiring documented in SKILL_LOOP + VALIDATION (Spec-AC-06) --
test_020() {
  log_info "TEST-020: grep SKILL_LOOP + VALIDATION — step owner captures AAI_REAP_STEP_START_EPOCH=\$(date +%s) at the step boundary and hands it to the reaper..."
  [[ -f "$SKILL_LOOP_DOC" ]] || log_fail "missing $SKILL_LOOP_DOC"
  [[ -f "$VALIDATION_DOC" ]] || log_fail "missing $VALIDATION_DOC"
  local doc
  for doc in "$SKILL_LOOP_DOC" "$VALIDATION_DOC"; do
    grep -qF "AAI_REAP_STEP_START_EPOCH" "$doc" \
      || log_fail "$doc must document capturing/passing AAI_REAP_STEP_START_EPOCH"
    grep -qE 'date \+%s' "$doc" \
      || log_fail "$doc must document capturing the step-start epoch via date +%s"
  done
  log_pass "SKILL_LOOP and VALIDATION document the step-start-epoch capture + handoff to the reaper"
}

# --- TEST-021 — deterministic epoch-boundary probe: SPARE at it, REAP past it (Spec-AC-02) --
# Companion to TEST-017, not a duplicate. TEST-017 positions its survivor with a
# real wall-clock gap (proving the end-to-end ps/date sampling path against a
# realistic pre-step leak); this test instead pins the spare-vs-reap DECISION by
# INJECTING AAI_REAP_STEP_START_EPOCH computed with integer arithmetic from a
# reference epoch captured immediately BEFORE the spawn — so the outcome cannot
# drift with host load at all. Both step_start values stay in the PAST, so epoch
# mode really is active (a FUTURE value would trip the legacy fail-safe, which is
# TEST-018's job, not this one's).
#
# Arithmetic. With ref_epoch = floor(T0) captured just before the spawn, the
# reaper computes start_epoch = SNAP_NOW - age = ref_epoch - floor(g - f - d),
# where f = frac(T0), g = frac(the reaper's own snapshot instant) and d = the
# spawn delay. floor(g - f - d) <= 0 always (g < 1), and is >= -1 whenever
# d < 1s, so start_epoch lands in {ref_epoch, ref_epoch+1} — NEVER below
# ref_epoch. Hence:
#   Case A  step_start = ref_epoch + GRACE      -> threshold = ref_epoch
#           start_epoch < ref_epoch is impossible          => SPARE by construction
#   Case B  step_start = ref_epoch + GRACE + 2  -> threshold = ref_epoch + 2
#           start_epoch <= ref_epoch+1 < ref_epoch+2       => REAP  by construction
# The +2 in Case B clears the WHOLE {ref_epoch, ref_epoch+1} band. Measured
# (macOS, 20 samples over offsets GRACE+0..GRACE+3): start_epoch - ref_epoch was
# 0 every time, so GRACE+1 already reaped and GRACE+2 carries a full extra second
# of margin over the observed reading while still covering the theoretical
# ref_epoch+1 case. DO NOT NARROW +2 to +1: that puts the ref_epoch+1 reading
# exactly ON the threshold — the same zero-slack mistake TEST-017 above documents.
#
# GRACE below MUST track aai-reap-tests.sh's own AAI_REAP_GRACE_SECS default (2).
# The test deliberately does NOT override that env var, so it exercises the
# PRODUCTION default; if the reaper's default ever changes, this constant must
# change with it.
test_021() {
  log_info "TEST-021: epoch mode — injected STEP_START pins the boundary deterministically: SPARE at ref+GRACE, REAP at ref+GRACE+2..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws grace ref_epoch survivor_pid step_start out
  grace=2
  ws="$(mktemp -d "$TMP_ROOT/ws21.XXXXXX")"
  # ref_epoch BEFORE the spawn: a `date +%s` taken earlier can only floor to the
  # same or an earlier second than the true spawn instant.
  ref_epoch="$(date +%s)"
  survivor_pid="$(spawn_marked "vitest_boundary21_${ws}/worker")"
  sleep 4   # AGE-WAIT min=4 - clear of the etime 0-1s rounding edge (same idiom as TEST-015), and
            # enough that both injected step_start values are already in the past
  alive "$survivor_pid" || log_fail "fixture setup: survivor proc $survivor_pid not alive"

  # Case A — AT the boundary: threshold == ref_epoch => must SPARE.
  step_start=$(( ref_epoch + grace ))
  out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH="$step_start" sh "$REAP_SCRIPT" 2>&1)"
  sleep 1
  alive "$survivor_pid" || log_fail "Case A: reaper killed the survivor $survivor_pid AT the boundary (ref_epoch=$ref_epoch step_start=$step_start threshold=$(( step_start - grace )); reaper output: $out)"
  assert_payload_line_matches "$out" '^reaped: *0$' "Case A: reaper must report 'reaped: 0' at the boundary (got: $out)"

  # Case B — 2s PAST the boundary: threshold == ref_epoch+2 => must REAP.
  step_start=$(( ref_epoch + grace + 2 ))
  out="$(AAI_REAP_WORKSPACE="$ws" AAI_REAP_STEP_START_EPOCH="$step_start" sh "$REAP_SCRIPT" 2>&1)"
  wait_gone "$survivor_pid" 5
  alive "$survivor_pid" && log_fail "Case B: reaper failed to reap the survivor $survivor_pid past the boundary (ref_epoch=$ref_epoch step_start=$step_start threshold=$(( step_start - grace )); reaper output: $out)"
  assert_payload_line_matches_i "$out" "reaped: *[1-9]" "Case B: reaper must report a non-zero reaped count past the boundary (got: $out)"
  log_pass "epoch boundary pinned by arithmetic: SPARE at ref+GRACE, REAP at ref+GRACE+2 (no wall-clock race)"
}

# --- TEST-022 — etime SHAPE guard: a non-etime-shaped elapsed field -> age 0 -----
# DEFENSIVE parse hardening (not the confirmed root-cause fix). Rationale: a
# just-forked process can momentarily present an EMPTY etime to `ps`, shifting the
# `pid etime args` column read so an argv WORD lands in the etime field. Parsing
# that word yielded a nondeterministic non-zero age that could cross MIN_AGE and
# reap a FRESH sibling. The reaper's etime_to_secs now fails safe: anything not
# etime-shaped (only [0-9:-]) is age 0 (spare). This is a DETERMINISTIC unit test
# of that guard (no CI-load timing dependency) — it sources the pure function out
# of the reaper and drives it with the exact garbage shapes the race produces.
test_022() {
  log_info "TEST-022: etime_to_secs fail-safe — non-etime / out-of-range / impossible age -> sentinel -1 (spare); valid etimes parse exactly..."
  [[ -f "$REAP_MJS" ]] || log_fail "reaper module not found: $REAP_MJS"
  local ets ets2
  # The pure function is imported from aai-reap-tests.mjs (the sh file is a thin launcher); the path travels in the environment because the module's main guard compares argv[1] with itself.
  ets() { REAP_MJS="$REAP_MJS" node --input-type=module -e 'import { pathToFileURL } from "node:url"; const m = await import(pathToFileURL(process.env.REAP_MJS).href); process.stdout.write(String(m.etimeToSecs(process.argv[1])))' "$1"; }
  # 2-arg form: pass SNAP_NOW so the pre-epoch plausibility clamp is exercised.
  ets2() { REAP_MJS="$REAP_MJS" node --input-type=module -e 'import { pathToFileURL } from "node:url"; const m = await import(pathToFileURL(process.env.REAP_MJS).href); process.stdout.write(String(m.etimeToSecs(process.argv[1], Number(process.argv[2]))))' "$1" "$2"; }
  # Valid etimes must still parse exactly (no regression to the reap-old direction).
  [ "$(ets '00:00')" = "0" ]        || log_fail "TEST-022: 00:00 must be 0 (got $(ets '00:00'))"
  [ "$(ets '00:03')" = "3" ]        || log_fail "TEST-022: 00:03 must be 3"
  [ "$(ets '01:00')" = "60" ]       || log_fail "TEST-022: 01:00 must be 60"
  [ "$(ets '1-00:00:00')" = "86400" ] || log_fail "TEST-022: 1-00:00:00 must be 86400"
  # Non-etime-shaped fields (the column-shift race) must ALL fail safe to the
  # sentinel -1 (spare). NOT 0: under the documented default MIN_AGE=0 a folded-to-0
  # age satisfies the legacy `0 >= 0` and would REAP a fresh match (Codex P1). The
  # caller skips any age < 0 before either threshold, regardless of MIN_AGE.
  local g
  for g in '' 'vitest_fresh18' 'worker' 'high' 'abc:def' '1.2.3' '/tmp/ws/x' 'node'; do
    [ "$(ets "$g")" = "-1" ] || log_fail "TEST-022: non-etime field [$g] must fail safe to sentinel -1 (got $(ets "$g")) — a fresh process must never be reaped by a shifted column"
  done
  # RANGE guard: a bare multi-digit number or an out-of-range component is NOT a
  # valid ps etime -> -1. RED-proofs the bare-integer column-shift vector (the old
  # parser returned the number verbatim).
  [ "$(ets '38109073018720')" = "-1" ] || log_fail "TEST-022: a bare 14-digit number must be rejected as out-of-range -> -1 (got $(ets '38109073018720'))"
  [ "$(ets '99:99')" = "-1" ]  || log_fail "TEST-022: 99:99 (mm/ss > 59) must be rejected -> -1 (got $(ets '99:99'))"
  [ "$(ets '77')" = "-1" ]     || log_fail "TEST-022: bare 77 (ss > 59) must be rejected -> -1 (got $(ets '77'))"
  # PRE-EPOCH PLAUSIBILITY CLAMP (the exact CI-load flake): a grammar-VALID but
  # physically-impossible huge-day etime (a mid-fork /proc start_time race renders
  # 441077234-00:18:40 -> 38109073018720 s) must resolve to the -1 sentinel when
  # SNAP_NOW is supplied. Without it (1-arg) the raw seconds pass through — proving
  # the clamp, not grammar, closes this vector. NOW is a representative SNAP_NOW
  # (epoch seconds, ~2025); any real process age is orders of magnitude below it.
  local NOW=1753000000
  [ "$(ets '441077234-00:18:40')" = "38109073018720" ] || log_fail "TEST-022: 1-arg (no clamp) must return raw grammar seconds for the huge-day form (got $(ets '441077234-00:18:40')) — proves the RED baseline"
  [ "$(ets2 '441077234-00:18:40' "$NOW")" = "-1" ] || log_fail "TEST-022: an age >= SNAP_NOW (pre-epoch start) must resolve to -1 — the reaper must SPARE a fresh match whose etime the kernel garbled (got $(ets2 '441077234-00:18:40' "$NOW"))"
  # The clamp must NOT reject a genuinely-old-but-plausible age (never spares a real leak).
  [ "$(ets2 '10-00:00:00' "$NOW")" = "864000" ] || log_fail "TEST-022: a real 10-day age (864000 s, well under SNAP_NOW) must NOT be clamped (got $(ets2 '10-00:00:00' "$NOW"))"
  # Codex P1: the spare sentinel MUST be strictly negative so the caller's
  # `[ age -lt 0 ] && continue` fires BEFORE the legacy `age >= MIN_AGE` check —
  # otherwise MIN_AGE=0 (the documented default) would reap it via `0 >= 0`.
  [ "$(ets2 '441077234-00:18:40' "$NOW")" -lt 0 ] 2>/dev/null || log_fail "TEST-022: the impossible-age sentinel must be < 0 so it is skipped even under MIN_AGE=0 (Codex P1)"
  log_pass "etimeToSecs fails safe on non-etime + out-of-range + impossible-age input (sentinel -1 < 0, spared under any MIN_AGE); valid etimes parse exactly, real large ages survive the clamp (TEST-022)"
}

# --- TEST-023 — `reaped raw:` diagnostic: verbatim ps snapshot lines ----------
# SPEC-0083 AC-04 follow-up (PR #150 data: a reaped pid showed age
# 38109073018720 s — a 14-digit integer that is NOT a plausible ps etime; the
# next flake must show WHICH COLUMN produced it). The reaper now records the
# ORIGINAL snapshot line for every reaped pid. Deterministic: drives the
# reaper with an empty workspace (no matches) and asserts the header is
# present on the no-op path, keeping the output shape stable for parsers.
test_023() {
  log_info "TEST-023: reaper emits a stable 'reaped raw:' diagnostic header on the no-op path..."
  [[ -f "$REAP_SCRIPT" ]] || log_fail "reaper script not found: $REAP_SCRIPT"
  local ws out
  ws="$(mktemp -d "$TMP_ROOT/aai-reap-raw.XXXXXX")"
  out="$(AAI_REAP_WORKSPACE="$ws" sh "$REAP_SCRIPT" 2>&1)" || log_fail "TEST-023: reaper exited non-zero on a no-match run: $out"
  assert_payload_line_matches "$out" '^reaped: 0' "TEST-023: expected 'reaped: 0' on an empty workspace: $out"
  assert_payload_line_matches "$out" '^reaped raw:' "TEST-023: the 'reaped raw:' diagnostic header must be present on EVERY exit path (stable shape): $out"
  log_pass "reaper 'reaped raw:' diagnostic header stable on the no-op path (TEST-023)"
}

# --- TEST-024 — SAFETY: no failure-masquerade class in aai-run-tests.sh (CHANGE-0133 Spec-AC-06) --
# RED-proofed / mutation-proofed: against a deliberately-naive stub wrapper
# that ALWAYS exits 124 unconditionally, the SAME case list must FAIL to
# reproduce the real codes -- proving this guard actually bites rather than
# being vacuously true. Runs the REAL .aai/scripts/aai-run-tests.sh directly
# (ignores any AAI_RUN_TESTS_SCRIPT override) because the point is to pin the
# shipped file's own behavior, not whatever the suite is currently overridden
# to test.
test_024() {
  log_info "TEST-024: real wrapper never masquerades a spawn failure as 124 -- missing cmd->127, non-exec file->126, real hang->124; mutation-proofed against an always-124 stub..."
  local real_wrapper="$PROJECT_ROOT/.aai/scripts/aai-run-tests.sh"
  [[ -f "$real_wrapper" ]] || log_fail "wrapper script not found: $real_wrapper"

  local rc

  # Real wrapper: a non-existent command must exit the shell's REAL 127.
  sh "$real_wrapper" /nonexistent/aai-test-024-nope-cmd >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 127 ]] || log_fail "real wrapper: a missing command must exit 127 (got $rc)"

  # Real wrapper: a non-executable fixture file must exit the shell's REAL 126.
  local nonexec="$TMP_ROOT/aai-test-024-nonexec.sh"
  printf '#!/bin/sh\nexit 0\n' > "$nonexec"
  chmod -x "$nonexec"
  sh "$real_wrapper" "$nonexec" >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 126 ]] || log_fail "real wrapper: a non-executable file must exit 126 (got $rc)"

  # Real wrapper: a genuinely hung command must still exit 124 (a real
  # timeout of a process that RAN) -- never confused with a spawn-failure code.
  local marker="aai_024_${$}_${RANDOM}_vitest"
  AAI_TEST_TIMEOUT=1 sh "$real_wrapper" bash -c "exec -a $marker sleep 300" >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 124 ]] || log_fail "real wrapper: a genuine hang must still exit 124 (got $rc)"
  wait_marker_gone "$marker" 5
  if pgrep -f "$marker" >/dev/null 2>&1; then
    local survivors
    survivors="$(pgrep -f "$marker" | tr '\n' ' ')"
    kill -9 $survivors >/dev/null 2>&1 || true
    log_fail "real wrapper: hung-command fixture left a survivor (pids: $survivors)"
  fi

  # Mutation proof: a deliberately-naive stub that ALWAYS returns 124
  # unconditionally must FAIL to reproduce the missing-cmd/non-exec codes --
  # proving the assertions above actually bite rather than being vacuous.
  # Injected through AAI_RUN_TESTS_SCRIPT (the seam the Test Plan names,
  # matching the override convention $RUN_TESTS_SCRIPT itself already uses
  # at suite startup, line ~35) rather than invoked directly, so the proof
  # exercises the real override machinery, not just a second hardcoded path.
  local stub="$TMP_ROOT/aai-test-024-stub-always-124.sh"
  cat > "$stub" <<'STUB'
#!/bin/sh
exit 124
STUB
  chmod +x "$stub"

  local stub_missing_rc stub_nonexec_rc
  AAI_RUN_TESTS_SCRIPT="$stub" sh -c 'sh "$AAI_RUN_TESTS_SCRIPT" "$@"' _ /nonexistent/aai-test-024-nope-cmd >/dev/null 2>&1; stub_missing_rc=$?
  AAI_RUN_TESTS_SCRIPT="$stub" sh -c 'sh "$AAI_RUN_TESTS_SCRIPT" "$@"' _ "$nonexec" >/dev/null 2>&1; stub_nonexec_rc=$?

  if [[ "$stub_missing_rc" -eq 127 && "$stub_nonexec_rc" -eq 126 ]]; then
    log_fail "TEST-024 mutation proof failed: the always-124 stub reproduced the SAME correct codes as the real wrapper -- this guard would be vacuous"
  fi

  log_pass "real wrapper: no failure-masquerade class (127/126/124 all correct); guard mutation-proofed against an always-124 stub"
}

# --- TEST-025 (Spec-AC-08 / global TEST-415) — wrapper default timeout raised
#     above 300s (fu-sweep-dies-at-wrapper-default); a real timeout names the
#     elapsed limit and the override in exactly one line -----------------------
test_025() {
  log_info "TEST-025: no AAI_TEST_TIMEOUT set -> the wrapper's default ceiling is no longer 300s and a short command still succeeds; a real timeout prints ONE line naming the elapsed limit and the override (TEST-415/Spec-AC-08)..."

  # Read the default straight off the line the RUNNING script resolves
  # TIMEOUT from (not a second, independently-typed pin) -- reverting the
  # default back to 300 reddens this directly, matching this scope's own
  # prescribed mutation ("Restoring the 300 s wrapper default must redden
  # TEST-415").
  local default_line default_val
  default_line="$(grep -E '^TIMEOUT="\$\{AAI_TEST_TIMEOUT:-[0-9]+\}"' "$RUN_TESTS_SCRIPT")"
  [[ -n "$default_line" ]] || log_fail "TEST-025: could not find the TIMEOUT default-resolution line in $RUN_TESTS_SCRIPT"
  default_val="$(printf '%s' "$default_line" | grep -oE ':-[0-9]+' | tr -d ':-')"
  [[ -n "$default_val" ]] || log_fail "TEST-025: could not parse a numeric default out of: $default_line"
  [[ "$default_val" -gt 300 ]] \
    || log_fail "TEST-025: the wrapper's no-override default is still <= 300s (got ${default_val}s) -- a full sweep will exit 124 again (fu-sweep-dies-at-wrapper-default)"

  # Sanity: a short command with NO override still succeeds through the REAL
  # wrapper -- the raised default has not broken the ordinary path.
  local rc
  ( unset AAI_TEST_TIMEOUT; sh "$RUN_TESTS_SCRIPT" sh -c 'exit 0' >/dev/null 2>&1 ); rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-025: a short command with no AAI_TEST_TIMEOUT set must still exit 0 (got $rc)"

  # A real timeout (AAI_TEST_TIMEOUT=2, a genuinely hung command) must print
  # exactly one line naming the elapsed limit (2) and the override
  # (AAI_TEST_TIMEOUT) -- Spec-AC-08's second clause, exercised through the
  # real wrapper end to end, kept fast via the same AAI_TEST_TIMEOUT=2 idiom
  # TEST-003/004 already use.
  local marker="aai_test025_${$}_${RANDOM}_vitest" err match_count
  err="$(AAI_TEST_TIMEOUT=2 sh "$RUN_TESTS_SCRIPT" bash -c "exec -a $marker sleep 600" 2>&1 >/dev/null)"
  # A pipe-free boundary check on the already-captured variable: character
  # classes match a newline like any other non-digit, so this needs none of
  # assert_payload_line_matches' per-line care (Spec-AC-11) -- there is no `^`
  # or `$` here for bash's whole-string `[[ =~ ]]` to bind wrong.
  [[ "$err" =~ (^|[^0-9])2([^0-9]|$) ]] \
    || log_fail "TEST-025: a timed-out run must print a line naming the elapsed limit (2) -- got: [$err]"
  match_count="$(printf '%s\n' "$err" | grep -c 'AAI_TEST_TIMEOUT')"
  [[ "$match_count" -eq 1 ]] \
    || log_fail "TEST-025: exactly ONE line must name the override AAI_TEST_TIMEOUT, got $match_count occurrence(s) -- [$err]"
  pkill -f "$marker" >/dev/null 2>&1 || true

  log_pass "TEST-025: no-override default raised to ${default_val}s (> 300), a short command is unaffected, and a real timeout names the limit and AAI_TEST_TIMEOUT in exactly one line"
}

# --- TEST-026 (global TEST-432 / Spec-AC-17) — fu-iso-wrapper-traps-dont-reap-
# group: the wrapper's INT/TERM/HUP traps used to call aai_iso_cleanup and exit
# WITHOUT reaping the wrapped command's process group first, so a Ctrl-C
# deleted the disposable checkout out from under a suite that was still
# running in it. Driven through the REAL wrapper, isolating a real suite
# (checkout genuinely made): the wrapper is launched as its OWN session
# leader (perl setsid, same technique test-aai-suite-isolation.sh's TEST-004(d)
# uses) so an INT delivered to ITS group does not also reach the wrapped
# command, which gets its own separate session a moment later inside the
# wrapper -- exactly the shape a real Ctrl-C produces once a command has
# detached. Fixed wrapper: the command is confirmed dead before the trap
# returns. Buggy wrapper (this test's own mutation control): nothing ever
# signals the group, so the command is still alive after the wrapper exits.
test_026() {
  log_info "TEST-026: an INT delivered to the wrapper reaps the wrapped command's process group before the trap returns (TEST-432/Spec-AC-17)..."
  if ! command -v perl >/dev/null 2>&1; then
    log_info "TEST-026: perl not found -- needed to put the wrapper in its own process group for a clean INT delivery; SKIPPING"
    return 0
  fi
  local fx evid
  fx="$(mktemp -d "$TMP_ROOT/iso-int.XXXXXX")"
  mkdir -p "$fx/.aai/scripts" "$fx/tests/skills"
  cp "$RUN_TESTS_SCRIPT" "$fx/.aai/scripts/aai-run-tests.sh"
  cat > "$fx/tests/skills/test-aai-sleepy.sh" <<'SUITE'
#!/usr/bin/env bash
echo $$ > "$1/cmdpid"
: > "$1/started"
sleep 30
: > "$1/finished"
SUITE
  chmod +x "$fx/tests/skills/test-aai-sleepy.sh"
  git -C "$fx" init -q -b main >/dev/null && git -C "$fx" config user.email t@example.com \
      && git -C "$fx" config user.name t && git -C "$fx" add -A && git -C "$fx" commit -q -m base >/dev/null \
    || log_fail "TEST-026: fixture repo init failed"

  evid="$(mktemp -d "$TMP_ROOT/iso-int-evid.XXXXXX")"

  TMPDIR="$TMP_ROOT" AAI_FRICTION_CAPTURE=0 perl -e '$SIG{INT} = "DEFAULT"; use POSIX qw(setsid); setsid(); exec @ARGV' \
    -- bash "$fx/.aai/scripts/aai-run-tests.sh" bash "$fx/tests/skills/test-aai-sleepy.sh" "$evid" >/dev/null 2>&1 &
  local wpid=$!

  local i
  for i in $(seq 1 100); do
    [[ -f "$evid/started" ]] && break
    sleep 0.1
  done
  [[ -f "$evid/started" ]] || log_fail "TEST-026: the wrapped suite never started (mark absent) -- the arm proves nothing"

  local cmd_pid
  cmd_pid="$(cat "$evid/cmdpid" 2>/dev/null)"
  [[ -n "$cmd_pid" ]] || log_fail "TEST-026: never captured the wrapped command's own pid"

  kill -INT -"$wpid" >/dev/null 2>&1
  wait "$wpid" >/dev/null 2>&1
  local wrc=$?

  [[ "$wrc" -eq 130 ]] || log_fail "TEST-026: the wrapper's own exit code was $wrc (want 130 -- INT must still be distinguishable)"
  if kill -0 "$cmd_pid" 2>/dev/null; then
    kill -9 "$cmd_pid" 2>/dev/null || true
    log_fail "TEST-026: the wrapped command (pid $cmd_pid) was still alive after the wrapper's own INT trap returned -- its process group was never reaped before the checkout was removed"
  fi
  [[ ! -f "$evid/finished" ]] \
    || log_fail "TEST-026: the wrapped suite ran to completion -- it was not actually interrupted mid-run, so the arm proves nothing"

  log_pass "TEST-026: an INT delivered to the wrapper reaps the wrapped command's process group (confirmed dead) before the trap returns, and the wrapper's own exit code (130) still distinguishes the signal"
}

# --- TEST-027 (global TEST-435 / Spec-AC-19) — fu-wrapper-hidden-suite-run-
# unreported: `sh -c "bash tests/skills/test-x.sh"` buries the real suite path
# inside ONE opaque argv element, so `aai_iso_is_suite_run` never sees it, the
# run falls through to `ad-hoc`, and AAI_ISO_STATUS stays `not-applicable` --
# which used to print NOTHING, indistinguishable from an ordinary build.
test_027() {
  log_info "TEST-027: a suite run whose command shape hides its suite path gets one AAI-ISOLATION NOTE, not silence (TEST-435/Spec-AC-19)..."
  local fx
  fx="$(mktemp -d "$TMP_ROOT/iso-hidden.XXXXXX")"
  mkdir -p "$fx/.aai/scripts" "$fx/tests/skills"
  cp "$RUN_TESTS_SCRIPT" "$fx/.aai/scripts/aai-run-tests.sh"
  cat > "$fx/tests/skills/test-aai-quick.sh" <<'SUITE'
#!/usr/bin/env bash
echo quick
exit 0
SUITE
  chmod +x "$fx/tests/skills/test-aai-quick.sh"
  git -C "$fx" init -q -b main >/dev/null && git -C "$fx" config user.email t@example.com \
      && git -C "$fx" config user.name t && git -C "$fx" add -A && git -C "$fx" commit -q -m base >/dev/null \
    || log_fail "TEST-027: fixture repo init failed"

  local out rc=0
  out="$(AAI_FRICTION_CAPTURE=0 bash "$fx/.aai/scripts/aai-run-tests.sh" sh -c "bash '$fx/tests/skills/test-aai-quick.sh'" 2>&1 >/dev/null)" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-027: exit=$rc (want the command's own 0)"
  grep -qF 'AAI-ISOLATION:' <<<"$out" \
    || log_fail "TEST-027: the wrapper was silent -- the suite path was hidden inside sh -c and nothing said so: [$out]"
  grep -qF 'NOTE' <<<"$out" \
    || log_fail "TEST-027: an AAI-ISOLATION line printed but was not the NOTE this hidden shape must produce: [$out]"
  grep -qF 'isolated -' <<<"$out" \
    && log_fail "TEST-027: the hidden-shape run was reported as genuinely isolated, which it was not -- it ran unisolated against the real fixture tree: [$out]"

  log_pass "TEST-027: a suite run wrapped in sh -c (its path hidden from the classifier) gets one AAI-ISOLATION NOTE line naming what could not be classified, instead of complete silence"
}

# --- TEST-028 (plan row TEST-010, Spec-AC-07) — an empty group skips the grace -
# Observe the wrapper's own sleep calls; the watchdog runs in a separate
# process, so its polling sleep must not count as a reap grace.
test_028() {
  log_info "TEST-028: an empty process group makes no wrapper-process 1s grace sleep..."
  [[ -f "$RUN_TESTS_SCRIPT" ]] || log_fail "wrapper script not found: $RUN_TESTS_SCRIPT"
  local d real_sleep wrapper_pid rc parent args probe_seen=0
  d="$(mktemp -d "$TMP_ROOT/grace28.XXXXXX")"
  real_sleep="$(command -v sleep)"
  mkdir "$d/bin"
  : > "$d/sleeps"
  cat > "$d/bin/sleep" <<'SHIM'
#!/bin/sh
parent=$(ps -o ppid= -p "$$") || {
  printf 'ERROR parent-lookup-failed\n' >> "$AAI_TEST_028_SLEEP_LOG"
  exit 1
}
printf '%s %s\n' "$parent" "$*" >> "$AAI_TEST_028_SLEEP_LOG"
exec "$AAI_TEST_028_REAL_SLEEP" "$@"
SHIM
  chmod +x "$d/bin/sleep"
  # Prove the shim records the real parent before trusting an absent grace.
  AAI_TEST_028_SLEEP_LOG="$d/sleeps" AAI_TEST_028_REAL_SLEEP="$real_sleep" \
    "$d/bin/sleep" 0 || log_fail "TEST-028: sleep observation probe failed"
  PATH="$d/bin:$PATH" AAI_TEST_028_SLEEP_LOG="$d/sleeps" \
    AAI_TEST_028_REAL_SLEEP="$real_sleep" \
    sh "$RUN_TESTS_SCRIPT" true >"$d/wrapper.out" 2>&1 &
  wrapper_pid=$!
  wait "$wrapper_pid"; rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-028 (plan row TEST-010): wrapper run of true did not exit 0 (got $rc; output: $(cat "$d/wrapper.out"))"
  while read -r parent args; do
    [[ "$parent" =~ ^[0-9]+$ ]] || log_fail "TEST-028: sleep parent lookup failed (record: $parent $args)"
    [[ "$parent" == "$$" && "$args" == "0" ]] && probe_seen=1
    if [[ "$parent" == "$wrapper_pid" && "$args" == "1" ]]; then
      log_fail "TEST-028 (plan row TEST-010): observed wrapper-process grace sleep 1 (parent PID $parent) for an empty process group"
    fi
  done < "$d/sleeps"
  [[ "$probe_seen" -eq 1 ]] || log_fail "TEST-028: sleep observation probe did not record the suite parent PID $$"
  log_pass "TEST-028: an empty process group makes zero wrapper-process 1s grace sleeps (wrapper exit 0)"
}

# --- TEST-029 (plan row TEST-011, Spec-AC-07) — a survivor still gets grace + KILL
# Both arms: a member that traps TERM and finishes its work 0.3s later must be
# allowed to (the grace), and a member that IGNORES TERM must still die (the
# KILL after the grace).
test_029() {
  log_info "TEST-029: a group member surviving the TERM still gets the grace (trapper finishes) and then the KILL (TERM-ignorer dies)..."
  [[ -f "$RUN_TESTS_SCRIPT" ]] || log_fail "wrapper script not found: $RUN_TESTS_SCRIPT"
  local d rc ignorer_pid trapper_pid
  d="$(mktemp -d "$TMP_ROOT/grace29.XXXXXX")"
  # Leader: starts both members, waits until both are READY (so the TERM cannot
  # arrive before a trap is installed), then exits 0 leaving them in the group.
  sh "$RUN_TESTS_SCRIPT" bash -c '
    d="$1"
    bash -c "trap \"sleep 0.3; echo done > \\\"\$1/marker\\\"; exit 0\" TERM
      echo \$\$ > \"\$1/trapper.pid\"; echo ready > \"\$1/trapper.ready\"
      while :; do sleep 0.05; done" _ "$d" &
    sh -c "trap \"\" TERM; echo \$\$ > \"$d/ignorer.pid\"; echo ready > \"$d/ignorer.ready\"; exec sleep 600" &
    n=0
    while [ ! -f "$d/trapper.ready" ] || [ ! -f "$d/ignorer.ready" ]; do
      sleep 0.05; n=$((n + 1)); [ "$n" -lt 400 ] || exit 3
    done
    exit 0
  ' _ "$d" >/dev/null 2>&1; rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-029 (plan row TEST-011): fixture leader must exit 0 (got $rc)"
  trapper_pid="$(cat "$d/trapper.pid" 2>/dev/null)"
  ignorer_pid="$(cat "$d/ignorer.pid" 2>/dev/null)"
  [[ -n "$trapper_pid" && -n "$ignorer_pid" ]] || log_fail "TEST-029 (plan row TEST-011): fixture members did not record their pids"
  track "$trapper_pid"; track "$ignorer_pid"
  [[ -f "$d/marker" ]] || log_fail "TEST-029 (plan row TEST-011): the TERM-trapping member never finished - the grace after the TERM was skipped although a member survived"
  WAIT_LABEL="TEST-029 (plan row TEST-011): trapping member $trapper_pid is still alive after the wrapper returned" wait_gone "$trapper_pid" 5
  WAIT_LABEL="TEST-029 (plan row TEST-011): TERM-ignoring member $ignorer_pid survived the wrapper - the KILL after the grace is gone" wait_gone "$ignorer_pid" 5
  log_pass "a surviving member gets the grace (trapper wrote its marker) and the KILL (ignorer is dead)"
}

# --- TEST-030 (plan row TEST-012, Spec-AC-08) — age waits are tagged and not narrowed
# Every sleep that ages a process across a GRACE-derived or MIN_AGE boundary
# carries `# AGE-WAIT min=<n>`; a tagged sleep must stay at or above its min.
# Tag lines are recognised by a LEADING sleep, so this checker's own text
# cannot count itself.
test_030() {
  log_info "TEST-030: the suite carries exactly 7 AGE-WAIT tags and none is narrowed below its documented minimum..."
  local self="${BASH_SOURCE[0]}" count=0 line min dur list
  while IFS= read -r line; do
    count=$((count + 1))
    min="$(printf '%s\n' "$line" | sed -n 's/.*# AGE-WAIT min=\([0-9][0-9]*\).*/\1/p')"
    [[ -n "$min" ]] || log_fail "TEST-030 (plan row TEST-012): malformed AGE-WAIT tag: $line"
    dur="$(printf '%s\n' "$line" | sed -n 's/^[[:space:]]*sleep \([0-9][0-9]*\)[[:space:]].*/\1/p')"
    if [[ -z "$dur" ]]; then
      # sleep "$delay" - the largest delay the surrounding loop feeds it.
      list="$(sed -n 's/^[[:space:]]*for delay in \([0-9 ][0-9 ]*\); do.*/\1/p' "$self" | qhead -1)"
      dur=0
      for d in $list; do [[ "$d" -gt "$dur" ]] && dur="$d"; done
    fi
    [[ "$dur" -ge "$min" ]] || log_fail "TEST-030 (plan row TEST-012): an age wait was narrowed to ${dur}s, below its min=${min}: $line"
  done < <(/usr/bin/grep -E '^[[:space:]]*sleep [^#]*# AGE-WAIT min=' "$self")
  [[ "$count" -eq 7 ]] || log_fail "TEST-030 (plan row TEST-012): expected 7 AGE-WAIT tags, found $count"
  log_pass "7 AGE-WAIT tags, each sleep at or above its documented minimum"
}

# --- TEST-4130 (Spec-AC-01 / D1, test-infra-p2-fixes) — the wrapper gives the
# wrapped command a private XDG_CACHE_HOME, never the caller's -----------------
# A fake HOME and a fake XDG_CACHE_HOME live under ONE mktemp root; the owner's
# real ~/.cache/powershell is never read, listed or written. The wrapped sh
# records the XDG_CACHE_HOME it sees and writes the pwsh startup-profile entry
# under it (the fallback is $HOME/.cache, exactly as pwsh resolves it).
test_4130_private_xdg_cache() {
  log_info "TEST-4130: the wrapped command sees a private XDG_CACHE_HOME (not the caller's, not under HOME), removed afterwards, and no powershell entry reaches the fakes (Spec-AC-01)..."
  local root fh fx tmpd mode seen rc entries
  root="$(mktemp -d "${TMPDIR:-/tmp}/aai-t4130.XXXXXX")" || log_fail "TEST-4130: no scratch root could be made"
  [[ -n "$root" && "$root" == /* && -d "$root" ]] || log_fail "TEST-4130: unsafe scratch root '$root'"
  fh="$root/home"; fx="$root/xdg"; tmpd="$root/tmp"
  mkdir -p "$fh" "$fx" "$tmpd" || log_fail "TEST-4130: fixture dirs could not be made"
  # The probe: record what the command sees, then do what pwsh does with it.
  local probe='printf "%s\n" "${XDG_CACHE_HOME-UNSET}" > "$AAI_T4130_OUT"
printf "%s\n" "${PLAYWRIGHT_BROWSERS_PATH-UNSET}" > "$AAI_T4130_OUT.pw"
c="${XDG_CACHE_HOME:-$HOME/.cache}/powershell"
mkdir -p "$c" && : > "$c/StartupProfileData-NonInteractive"'
  # owned / ownedkeep: the nested wrapper must OWN a temp root, which is the
  # branch every outermost invocation takes. Inside a suite the inherited
  # AAI_TEST_OWNER makes tree mode off, so the owner is unset and a sandbox
  # directory (the fake TMPDIR) is named: tree mode is then sandbox, the root
  # is made under it, and the cache lives inside that root. AAI_RESIDUE_IN_TEST
  # is set explicitly so the arm behaves the same inside and outside a suite.
  for mode in set unset keep owned ownedkeep; do
    rm -f "$root/seen" "$root/seen.pw"
    rc=0
    case "$mode" in
      set)   env HOME="$fh" XDG_CACHE_HOME="$fx" TMPDIR="$tmpd" AAI_T4130_OUT="$root/seen" \
               sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$? ;;
      unset) env -u XDG_CACHE_HOME HOME="$fh" TMPDIR="$tmpd" AAI_T4130_OUT="$root/seen" \
               sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$? ;;
      keep)  env HOME="$fh" XDG_CACHE_HOME="$fx" TMPDIR="$tmpd" AAI_TEST_TMPDIR=keep AAI_T4130_OUT="$root/seen" \
               sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$? ;;
      owned) env -u AAI_TEST_OWNER AAI_RESIDUE_IN_TEST=1 AAI_RESIDUE_SANDBOX="$tmpd" HOME="$fh" XDG_CACHE_HOME="$fx" TMPDIR="$tmpd" AAI_T4130_OUT="$root/seen" \
               sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$? ;;
      ownedkeep) env -u AAI_TEST_OWNER AAI_RESIDUE_IN_TEST=1 AAI_RESIDUE_SANDBOX="$tmpd" HOME="$fh" XDG_CACHE_HOME="$fx" TMPDIR="$tmpd" AAI_TEST_TMPDIR=keep AAI_T4130_OUT="$root/seen" \
               sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$? ;;
    esac
    [[ "$rc" -eq 0 ]] || { rm -rf "$root"; log_fail "TEST-4130 ($mode): the wrapped probe must exit 0 (got $rc)"; }
    seen="$(cat "$root/seen" 2>/dev/null || true)"
    [[ -n "$seen" && "$seen" == /* ]] \
      || { rm -rf "$root"; log_fail "TEST-4130 ($mode): the command saw no absolute XDG_CACHE_HOME (got '$seen')"; }
    [[ "$seen" != "$fx" && "$seen" != "$fx"/* ]] \
      || { rm -rf "$root"; log_fail "TEST-4130 ($mode): the command saw the caller's XDG_CACHE_HOME ($seen)"; }
    [[ "$seen" != "$fh" && "$seen" != "$fh"/* ]] \
      || { rm -rf "$root"; log_fail "TEST-4130 ($mode): the command's XDG_CACHE_HOME lies under the fake HOME ($seen)"; }
    case "$mode" in
      owned | ownedkeep)
        # Owned: the cache is exactly <sandbox>/aai-tr-*/xdg-cache, and the whole
        # owned root is gone afterwards.
        case "$seen" in
          */aai-tr-*/xdg-cache) ;;
          *) rm -rf "$root"; log_fail "TEST-4130 ($mode): the owned run's cache is not <root>/aai-tr-*/xdg-cache (got $seen)" ;;
        esac
        entries="$(find "$tmpd" -mindepth 1 -maxdepth 1 2>/dev/null || true)"
        [[ -z "$entries" ]] \
          || { rm -rf "$root"; log_fail "TEST-4130 ($mode): the owned root or the cache survived the wrapper: $entries"; } ;;
    esac
    [[ ! -e "$seen" ]] \
      || { rm -rf "$root"; log_fail "TEST-4130 ($mode): the private cache $seen survived the wrapper"; }
    entries="$(find "$fx" "$fh" -iname 'powershell*' 2>/dev/null || true)"
    [[ -z "$entries" ]] \
      || { rm -rf "$root"; log_fail "TEST-4130 ($mode): a powershell entry reached the fakes: $entries"; }
  done

  # Tool paths that follow XDG_CACHE_HOME (NB-1): on Linux Playwright resolves
  # its browsers under $XDG_CACHE_HOME/ms-playwright, so the private cache
  # would hide installed browsers. With PLAYWRIGHT_BROWSERS_PATH unset the
  # wrapper exports the caller's own location (never created or changed); a
  # caller value is kept; off Linux nothing is exported (macOS and Windows
  # do not use XDG for it). AAI_UNAME is the wrapper's own uname override.
  local want pw
  for mode in pw_xdg pw_home pw_caller pw_darwin; do
    rm -f "$root/seen" "$root/seen.pw"
    rc=0
    case "$mode" in
      pw_xdg)    env -u PLAYWRIGHT_BROWSERS_PATH AAI_UNAME=Linux HOME="$fh" XDG_CACHE_HOME="$fx" TMPDIR="$tmpd" AAI_T4130_OUT="$root/seen" \
                   sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$?; want="$fx/ms-playwright" ;;
      pw_home)   env -u XDG_CACHE_HOME -u PLAYWRIGHT_BROWSERS_PATH AAI_UNAME=Linux HOME="$fh" TMPDIR="$tmpd" AAI_T4130_OUT="$root/seen" \
                   sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$?; want="$fh/.cache/ms-playwright" ;;
      pw_caller) env AAI_UNAME=Linux PLAYWRIGHT_BROWSERS_PATH="$root/own-browsers" HOME="$fh" XDG_CACHE_HOME="$fx" TMPDIR="$tmpd" AAI_T4130_OUT="$root/seen" \
                   sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$?; want="$root/own-browsers" ;;
      pw_darwin) env -u PLAYWRIGHT_BROWSERS_PATH AAI_UNAME=Darwin HOME="$fh" XDG_CACHE_HOME="$fx" TMPDIR="$tmpd" AAI_T4130_OUT="$root/seen" \
                   sh "$RUN_TESTS_SCRIPT" sh -c "$probe" >/dev/null 2>&1 || rc=$?; want=UNSET ;;
    esac
    [[ "$rc" -eq 0 ]] || { rm -rf "$root"; log_fail "TEST-4130 ($mode): the wrapped probe must exit 0 (got $rc)"; }
    pw="$(cat "$root/seen.pw" 2>/dev/null || true)"
    [[ "$pw" == "$want" ]] \
      || { rm -rf "$root"; log_fail "TEST-4130 ($mode): PLAYWRIGHT_BROWSERS_PATH was '$pw', expected '$want'"; }
    [[ ! -e "$fx/ms-playwright" && ! -e "$fh/.cache/ms-playwright" ]] \
      || { rm -rf "$root"; log_fail "TEST-4130 ($mode): the wrapper created a ms-playwright directory in the caller's cache"; }
  done

  # Real pwsh arm: only where pwsh is installed. pwsh creates its own data
  # dir under the fake HOME (.local/share/powershell); that is not the cache.
  # The follow-up is about the cache (StartupProfileData under
  # $XDG_CACHE_HOME/powershell or $HOME/.cache/powershell), so the assertion
  # is scoped to exactly those two locations.
  if command -v pwsh >/dev/null 2>&1; then
    rc=0
    env HOME="$fh" XDG_CACHE_HOME="$fx" TMPDIR="$tmpd" \
      sh "$RUN_TESTS_SCRIPT" pwsh -NoLogo -Command 'exit 0' >/dev/null 2>&1 || rc=$?
    [[ "$rc" -eq 0 ]] || { rm -rf "$root"; log_fail "TEST-4130 (pwsh): a real pwsh start through the wrapper must exit 0 (got $rc)"; }
    entries="$(find "$fx" -iname 'powershell*' 2>/dev/null || true)$(find "$fh/.cache" -iname 'powershell*' 2>/dev/null || true)"
    [[ -z "$entries" ]] \
      || { rm -rf "$root"; log_fail "TEST-4130 (pwsh): a real pwsh start left a powershell cache entry in the fakes: $entries"; }
  else
    log_info "NOTE: TEST-4130 skipped the real pwsh arm: pwsh is not on PATH"
  fi
  rm -rf "$root"
  log_pass "TEST-4130: XDG_CACHE_HOME is private per wrapper run (set, unset and keep modes, plus the owned-root branch with and without TMPDIR=keep), gone afterwards, PLAYWRIGHT_BROWSERS_PATH points at the caller's own cache on Linux only and is never created, and no powershell cache entry (XDG_CACHE_HOME/powershell, HOME/.cache/powershell) reached the fake XDG or fake HOME"
}

# test-infra-p2-fixes D-AMEND / D-WIRE: the consumer-visible record of the change.
test_4141_changelog_amendments_and_ledger() {
  log_info "TEST-4141: the CHANGELOG heading, the TECHNOLOGY.md sentence, the three amendment headings and the closed ledger"
  local cl="$PROJECT_ROOT/CHANGELOG.md" tech="$PROJECT_ROOT/docs/TECHNOLOGY.md" f rc out ids id open_json
  [[ -f "$cl" && -f "$tech" ]] || log_fail "TEST-4141: CHANGELOG.md or docs/TECHNOLOGY.md missing"
  /usr/bin/grep -qE '^## \[(unreleased|v[0-9]{4}\.[0-9]{2}\.[0-9]{2})\] — Test infrastructure: the nine P2 follow-ups$' "$cl" \
    || log_fail "TEST-4141: CHANGELOG.md lacks the D-WIRE heading"
  /usr/bin/grep -qF 'always overrides `XDG_CACHE_HOME`' "$tech" \
    || log_fail "TEST-4141: docs/TECHNOLOGY.md does not name the XDG_CACHE_HOME override"
  for f in docs/issues/CHANGE-0099-deterministic-friction-capture.md docs/specs/SPEC-0185-spec-friction-channel-sweep.md docs/specs/SPEC-0231-spec-docs-index-broken-refs-scope.md; do
    /usr/bin/grep -qxF '## Amendment 2026-11-25 (test-infra-p2-fixes)' "$PROJECT_ROOT/$f" \
      || log_fail "TEST-4141: $f lacks the D-AMEND heading line"
  done
  rc=0
  open_json="$(mktemp "${TMPDIR:-/tmp}/aai-t4141.XXXXXX")" || log_fail "TEST-4141: no scratch file"
  (cd "$PROJECT_ROOT" && node .aai/scripts/spec-amend.mjs list --strict) > "$open_json" 2>&1 || rc=$?
  out="$(<"$open_json")"
  rm -f "$open_json"
  [[ "$rc" -eq 0 ]] || log_fail "TEST-4141: spec-amend.mjs list --strict exited $rc: ${out:0:400}"
  ids="fu-prompt-diet-fixture-real-root-race fu-suite-fail-text-blocks-attribution fu-docs-audit-suite-has-no-selector fu-runtests-capture-is-unscored-noise fu-framework-discover-exit-swallowed fu-lib-graph-narrowing-after-sharding fu-assertions-pinned-to-one-world fu-reuse-docs-closure-suites fu-tests-share-real-pwsh-cache"
  open_json="$(mktemp "${TMPDIR:-/tmp}/aai-t4141.XXXXXX")" || log_fail "TEST-4141: no scratch file"
  rc=0
  (cd "$PROJECT_ROOT" && node .aai/scripts/follow-ups.mjs list --status all --json) > "$open_json" 2>/dev/null || rc=$?
  [[ "$rc" -eq 0 ]] || { rm -f "$open_json"; log_fail "TEST-4141: follow-ups.mjs list exited $rc"; }
  rc=0
  out="$(T4141_IDS="$ids" node -e '
const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
const want = process.env.T4141_IDS.split(" ");
const bad = [];
for (const id of want) {
  const it = j.items.find((x) => x.id === id);
  if (!it) bad.push(id + ": absent from the ledger");
  else if (it.status === "open") bad.push(id + ": still open");
  else if (it.resolved_by !== "test-infra-p2-fixes") bad.push(id + ": resolved_by " + it.resolved_by);
}
if (bad.length) { console.log(bad.join("; ")); process.exit(1); }
' "$open_json" 2>&1)" || rc=$?
  rm -f "$open_json"
  [[ "$rc" -eq 0 ]] || log_fail "TEST-4141: ledger: $out"
  log_pass "TEST-4141: the D-WIRE heading, the TECHNOLOGY.md override sentence, three D-AMEND headings, spec-amend list --strict and nine closed follow-ups"
}

# --- TEST-4161 (ci-flake-root-causes Spec-AC-05) — no private cache, no run.
# When neither the owned temp root nor a mktemp directory can hold a private
# XDG_CACHE_HOME, the wrapper used to point the command at the fixed path
# /nonexistent/aai-test-no-xdg-cache, which a root-run tool can create and every
# later run then shares (fu-xdg-fallback-path-is-shared). It now refuses with
# exit 125 before the command starts, in both the owned and the inherited mode.
test_4161_no_private_cache_refuses() {
  log_info "TEST-4161: with no private XDG_CACHE_HOME possible the wrapper refuses with 125 and never starts the command..."
  local root fh missing mode rc err
  root="$(mktemp -d "${TMPDIR:-/tmp}/aai-t4161.XXXXXX")" || log_fail "TEST-4161: no scratch root could be made"
  [[ -n "$root" && "$root" == /* && -d "$root" ]] || log_fail "TEST-4161: unsafe scratch root '$root'"
  # A regular FILE as TMPDIR: nothing can be created under it (ENOTDIR), so
  # neither the owned temp root nor mktemp -d can make the private cache.
  fh="$root/home"; missing="$root/tmpdir-is-a-file"
  mkdir -p "$fh" && : > "$missing" || { rm -rf "${root:?}"; log_fail "TEST-4161: fixture dirs could not be made"; }
  for mode in inherited owned; do
    rm -f "$root/ran" "$root/err"
    rc=0
    case "$mode" in
      inherited) env HOME="$fh" TMPDIR="$missing" AAI_T4161_OUT="$root/ran" \
                   sh "$RUN_TESTS_SCRIPT" sh -c ': > "$AAI_T4161_OUT"' >/dev/null 2>"$root/err" || rc=$? ;;
      owned)     env -u AAI_TEST_OWNER AAI_RESIDUE_IN_TEST=1 AAI_RESIDUE_SANDBOX="$missing" HOME="$fh" TMPDIR="$missing" AAI_T4161_OUT="$root/ran" \
                   sh "$RUN_TESTS_SCRIPT" sh -c ': > "$AAI_T4161_OUT"' >/dev/null 2>"$root/err" || rc=$? ;;
    esac
    err="$(cat "$root/err" 2>/dev/null || true)"
    [[ "$rc" -eq 125 ]] || { rm -rf "${root:?}"; log_fail "TEST-4161 ($mode): want exit 125 when no private cache can be made, got $rc: $err"; }
    [[ ! -e "$root/ran" ]] || { rm -rf "${root:?}"; log_fail "TEST-4161 ($mode): the command ran without a private XDG_CACHE_HOME"; }
    [[ "$err" == *"AAI-XDG: REFUSED"* ]] || { rm -rf "${root:?}"; log_fail "TEST-4161 ($mode): stderr does not name the refusal: $err"; }
    [[ "$err" != *"/nonexistent/aai-test-no-xdg-cache"* ]] || { rm -rf "${root:?}"; log_fail "TEST-4161 ($mode): the fixed shared path is still named: $err"; }
  done
  [[ -z "$(find "$fh" -mindepth 1 2>/dev/null)" ]] || { rm -rf "${root:?}"; log_fail "TEST-4161: something was written under the fake HOME"; }
  # The wrapper's not-armed layout (review round 2): a copy of the scripts
  # without lib/repo-tripwire.sh must refuse the same way under `set -u`.
  local lay="$root/no-tripwire"
  mkdir -p "$lay" && cp -R "$(dirname "$RUN_TESTS_SCRIPT")/." "$lay/" && rm -f "$lay/lib/repo-tripwire.sh" \
    || { rm -rf "${root:?}"; log_fail "TEST-4161: the no-tripwire layout could not be made"; }
  rm -f "$root/ran"; rc=0
  env HOME="$fh" TMPDIR="$missing" AAI_T4161_OUT="$root/ran" \
    sh "$lay/$(basename "$RUN_TESTS_SCRIPT")" sh -c ': > "$AAI_T4161_OUT"' >/dev/null 2>"$root/err" || rc=$?
  err="$(cat "$root/err" 2>/dev/null || true)"
  [[ "$rc" -eq 125 && ! -e "$root/ran" && "$err" == *"AAI-XDG: REFUSED"* && "$err" != *"unbound variable"* ]] \
    || { rm -rf "${root:?}"; log_fail "TEST-4161 (no tripwire lib): want exit 125 and the refusal without an unbound variable, got $rc: $err"; }
  rm -rf "${root:?}"
  log_pass "TEST-4161: with no private XDG_CACHE_HOME possible (inherited and owned mode, and without the tripwire library) the wrapper refused with exit 125, named the refusal and never started the command"
}

# --- TEST-4170 — stopping the watchdog: no bash 3.2 trap warning, no orphaned sleep
# The wrapper used to TERM its watchdog subshell right after a fast command exited. On
# bash 3.2 that TERM can land before the subshell has reset the TERM trap it inherited,
# and bash prints "run_pending_traps: bad value in trap_list[15]" / "resending 15";
# the watchdog's `sleep 1` child also outlived it. A sleep shim on PATH tags each
# watchdog sleep with a per-run marker so pgrep sees only this run's sleeps.
test_4170_watchdog_stop_clean() {
  log_info "TEST-4170: 20 wrapper runs of sh -c 'exit 0' print no trap warning and leave no watchdog sleep..."
  [[ -f "$RUN_TESTS_SCRIPT" ]] || log_fail "wrapper script not found: $RUN_TESTS_SCRIPT"
  command -v pgrep >/dev/null 2>&1 || log_fail "TEST-4170: pgrep is required"
  local d real_sleep marker i rc out left warned=0 orphans=0
  d="$(mktemp -d "$TMP_ROOT/wd4170.XXXXXX")"
  real_sleep="$(command -v sleep)"
  marker="aai-wd4170-sleep-$$-$RANDOM"
  mkdir "$d/bin" "$d/tmp"
  # A private TMPDIR: the wrapper's residue check notes foreign changes in a shared temp dir, which would
  # break the empty-output assertions below for reasons outside this test.
  printf '#!/usr/bin/env bash\nexec -a %s %s "$@"\n' "$marker" "$real_sleep" > "$d/bin/sleep"
  chmod +x "$d/bin/sleep"
  # Prove the marker is visible to pgrep before trusting an absent match.
  "$d/bin/sleep" 3 &
  local probe=$! seen=0
  for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "$marker" >/dev/null && { seen=1; break; }; "$real_sleep" 0.1; done
  [[ "$seen" -eq 1 ]] || { kill "$probe" 2>/dev/null; log_fail "TEST-4170: the sleep marker is not visible to pgrep"; }
  kill "$probe" 2>/dev/null; wait "$probe" 2>/dev/null
  for i in $(seq 1 20); do
    rc=0
    out="$(PATH="$d/bin:$PATH" TMPDIR="$d/tmp" sh "$RUN_TESTS_SCRIPT" sh -c 'exit 0' 2>&1)" || rc=$?
    [[ "$rc" -eq 0 ]] || log_fail "TEST-4170: run $i exited $rc, want 0: $out"
    if grep -qE 'run_pending_traps|resending 15' <<<"$out"; then warned=$((warned + 1)); fi
    left="$(pgrep -f "$marker" || true)"
    if [[ -n "$left" ]]; then orphans=$((orphans + 1)); kill $left 2>/dev/null || true; fi
  done
  [[ "$warned" -eq 0 && "$orphans" -eq 0 ]] \
    || log_fail "TEST-4170: of 20 runs, $warned printed the bash trap warning when the watchdog was stopped and $orphans left the watchdog's sleep running after the wrapper returned"
  # A command that ends while the watchdog sleeps: stopping the watchdog prints nothing, keeps the command's own
  # exit code even inside the last second of the ceiling (never a false timeout), and ends the watchdog's sleep
  # (it receives TERM; no watchdog sleep finishes after the wrapper returned). A recording shim logs each
  # sleep's end; it runs under sh and, when present, dash (the Linux /bin/sh, where `jobs -p` is empty in a trap).
  # The shim is also the watchdog's clock, so no margin depends on the machine: the first `sleep 1` of a run is short,
  # the second one (the last second of the 2s ceiling) lasts until it is signalled, and the command ends only once
  # that second one has begun.
  local r="$d/rec" shells="sh" shx tick wait_s=0
  mkdir "$r" "$r/bin"
  printf '%s\n' '#!/usr/bin/env bash' 'c=""; n=0; s="$1"' \
    'trap '"'"'[ -n "$c" ] && kill "$c" 2>/dev/null; echo "term $n" >> "$AAI_TEST_4170_LOG"; exit 143'"'"' TERM' \
    'if [ "$1" = 1 ]; then' \
    '  n=1; mkdir "$AAI_TEST_4170_LOG.tick1" 2>/dev/null || { mkdir "$AAI_TEST_4170_LOG.tick2" 2>/dev/null && n=2; }' \
    '  case "$n" in 2) s=120 ;; *) [ -e "$AAI_TEST_4170_LOG.pid" ] || s=0.1 ;; esac' 'fi' \
    "$real_sleep"' "$s" & c=$!' \
    '[ "$n" != 2 ] || { echo "$$ $c" > "$AAI_TEST_4170_LOG.pid.tmp"; mv "$AAI_TEST_4170_LOG.pid.tmp" "$AAI_TEST_4170_LOG.pid"; }' \
    'wait "$c"' 'echo "done $n" >> "$AAI_TEST_4170_LOG"' > "$r/bin/sleep"
  chmod +x "$r/bin/sleep"
  # The command: ends with 3 once the watchdog's last sleep has begun, with 4 when that never happens.
  printf '%s\n' 'i=0' 'while [ ! -e "$AAI_TEST_4170_LOG.pid" ]; do' '  i=$((i + 1)); [ "$i" -le 1200 ] || exit 4' \
    "  $real_sleep 0.05" 'done' 'exit 3' > "$r/cmd.sh"
  command -v dash >/dev/null 2>&1 && shells="sh dash"
  for shx in $shells; do
    for i in 1 2 3; do
      rm -rf "${r:?}/log" "${r:?}/log.tick1" "${r:?}/log.tick2" "${r:?}/log.pid"
      : > "$r/log"
      rc=0
      out="$(PATH="$r/bin:$PATH" TMPDIR="$d/tmp" AAI_TEST_4170_LOG="$r/log" AAI_TEST_TIMEOUT=2 "$shx" "$RUN_TESTS_SCRIPT" sh "$r/cmd.sh" 2>&1)" || rc=$?
      # Both processes of the last sleep must go; an orphan would live 120s; a zombie (PID 1 that does not reap) has gone. Kill them before any failure is reported.
      tick="$(cat "$r/log.pid" 2>/dev/null || true)"
      wait_s=0
      if [[ -n "$tick" ]]; then
        while alive "${tick% *}" || alive "${tick#* }"; do
          [[ "$wait_s" -lt 300 ]] || { kill -9 $tick 2>/dev/null || true; break; }
          wait_s=$((wait_s + 1)); "$real_sleep" 0.1
        done
      fi
      [[ "$rc" -eq 3 ]] || log_fail "TEST-4170 ($shx): a command ending inside the last second of a 2s ceiling exited $rc, want its own 3 (4: the watchdog never reached its last second): $out"
      [[ "$wait_s" -lt 300 ]] || log_fail "TEST-4170 ($shx): the watchdog's last sleep still ran 30s after the wrapper returned: $(cat "$r/log")"
      grep -qx 'term 2' "$r/log" || log_fail "TEST-4170 ($shx): the sleeping watchdog's sleep was never signalled when the wrapper stopped it: $(cat "$r/log")"
      if grep -qx 'done 2' "$r/log"; then log_fail "TEST-4170 ($shx): the watchdog's last sleep finished instead of being stopped: $(cat "$r/log")"; fi
      [[ -z "$out" ]] || log_fail "TEST-4170 ($shx): stopping a sleeping watchdog wrote to the wrapper's output: $out"
    done
  done
  log_pass "TEST-4170: 20 wrapper runs of sh -c 'exit 0' exited 0 with no bash trap warning and no surviving watchdog sleep; under $shells a command ending inside the last second of a 2s ceiling kept its exit code 3 with no output, and the sleeping watchdog's sleep was signalled and none finished after the wrapper returned"
}

ALL_TESTS="001 002 003 004 005 006 007 008 009 010 011 012 013 014 015 016 017 018 019 020 021 022 023 024 025 026 027 028 029 030 4130_private_xdg_cache 4141_changelog_amendments_and_ledger 4161_no_private_cache_refuses 4170_watchdog_stop_clean"

main() {
  echo "Testing $TEST_NAME (process-group wrapper + workspace/etime-scoped reaper + wiring)"
  check_deps
  local selected="$*"
  [[ -n "$selected" ]] || selected="$ALL_TESTS"
  local t
  for t in $selected; do
    t="${t#TEST-}"; t="${t#test_}"
    declare -F "test_${t}" >/dev/null || { echo "Unknown test: $t" >&2; exit 2; }
    "test_${t}"
  done
  echo ""
  log_pass "All selected $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
