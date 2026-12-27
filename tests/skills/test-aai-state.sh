#!/usr/bin/env bash
#
# Test: aai-state transactional STATE CLI (CHANGE-0006 / SPEC-0012)
# Verifies .aai/scripts/state.mjs — the structural line-edit STATE.yaml engine
# (atomic tmp+rename write, duplicate-key refusal, closed-set enums, reset-block
# guards, log-tick JSONL append) — plus the nine-prompt migration wiring and the
# implementer AC-table reconciliation gate (D8). TEST-001..020 per SPEC-0012;
# TEST-021..025 per the review-20260704T093742Z W1-W5 hardening remediation.
# test_026..033 per CHANGE-0008 / SPEC-0014 (spec-local ids TEST-001..007 +
# TEST-009): --clear field clearing (F1) + set-phase spec_path placement (F2).
# test_034..036 per the review-20260707T081303Z E1/W1/W2 remediation (spec-local
# ids TEST-010..012): prototype-chain clear names refused, repeated --clear
# accumulates, blank-line block-scalar span cleared whole.
# test_042..051 per CHANGE-0010 / spec-model-tiering-with-teeth (spec-local ids
# TEST-001..005, TEST-007..011): set-validation --model independence check,
# append-run token warning, MODEL dispatch wiring, wrapper model: frontmatter.
#
# ALL fixtures are scratch temp-dir copies (--state/--ticks overrides); the real
# gitignored runtime files are NEVER touched (CHANGE-0006 constraint).
# bash 3.2 compatible (no ${var^^}, no declare -A, no mapfile).
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-state"
TEST_DIR=""
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# Companion suites are declared in suite-map.yaml, not run nested
# (nested-suite-reruns-duplicate-sweep-time).
# shellcheck source=lib/companion-assert.sh
. "$SCRIPT_DIR/lib/companion-assert.sh"
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
STATE_SCRIPT="$PROJECT_ROOT/.aai/scripts/state.mjs"
CORE_LIB="$PROJECT_ROOT/.aai/scripts/lib/state-core.mjs"
CHECK_SCRIPT="$PROJECT_ROOT/.aai/scripts/check-state.mjs"
AUDIT_SCRIPT="$PROJECT_ROOT/.aai/scripts/docs-audit.mjs"

# spec-close-ceremony-sweep Spec-AC-11: generate-docs-index.mjs now writes
# docs/INDEX.violations.md (an untracked companion) whenever the near-miss
# shape check has a live finding, which it now legitimately does (M9's 8
# column-set docs) -- test_019_regression_anchor regenerates the REAL index
# against PROJECT_ROOT, so without this floor it would leave that new file
# behind. Armed by test_019 itself (before either generate-docs-index call);
# empty means "did not exist before" (remove it), non-empty means "restore
# this backup".
INDEX_VIOLATIONS_REAL_BACKUP=""
INDEX_VIOLATIONS_REAL_ARMED=""
INDEX_VIOLATIONS_REAL_EXISTED=0

cleanup() {
  if [[ -n "$INDEX_VIOLATIONS_REAL_ARMED" ]]; then
    local viol="$PROJECT_ROOT/docs/INDEX.violations.md"
    if [[ "$INDEX_VIOLATIONS_REAL_EXISTED" == "1" && -n "$INDEX_VIOLATIONS_REAL_BACKUP" && -f "$INDEX_VIOLATIONS_REAL_BACKUP" ]]; then
      cp "$INDEX_VIOLATIONS_REAL_BACKUP" "$viol" \
        || echo "NOTE: could not restore docs/INDEX.violations.md — the untracked companion may be left dirty" >&2
      # Copilot (PR #385 bot review, Amendment 27): the mktemp backup itself
      # was never removed after restoring from it, leaking one file into
      # /tmp per run (or per CI job) forever. Removed unconditionally once
      # its job (the restore above) is done, whether the restore succeeded
      # or not — nothing else in this suite reads it afterward.
      rm -f "$INDEX_VIOLATIONS_REAL_BACKUP"
    elif [[ "$INDEX_VIOLATIONS_REAL_EXISTED" == "0" && -f "$viol" ]]; then
      rm -f "$viol"
    fi
  fi
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixture at $TEST_DIR"
    return 0
  fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then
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
  [[ -f "$STATE_SCRIPT" ]] || log_fail "state CLI not found: $STATE_SCRIPT"
  [[ -f "$CORE_LIB" ]] || log_fail "shared core lib not found: $CORE_LIB"
  [[ -f "$CHECK_SCRIPT" ]] || log_fail "check-state script not found: $CHECK_SCRIPT"
  log_pass "Dependencies checked"
}

setup_fixture() {
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-state-test.XXXXXX")"
}

NOW_UTC=""
capture_now() { NOW_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; }

# st <state-file> <logfile> <cli-args...>  — run state.mjs against a fixture.
st() {
  local s="$1" lg="$2"
  shift 2
  # The round cap counts reset-block calls per ref in the EVENTS beside the STATE file, and the fixtures here
  # share TEST_DIR and one ref: empty that ledger first so these cases test the block guards, not the cap
  # (the cap itself is tested in test-aai-round-budget.sh).
  if [[ "${1:-}" == reset-block ]]; then rm -f "$(dirname "$s")/EVENTS.jsonl"; fi
  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$s" "$@" > "$lg" 2>&1)
}

# ck <state-file> <logfile> — check-state must exit 0.
ck() {
  (cd "$PROJECT_ROOT" && node .aai/scripts/check-state.mjs "$1" > "$2" 2>&1)
}

# st_sub <state-file> <logfile> <cli-args...> — run state.mjs with the R-GUARD
# subagent marker set (AAI_ROLE=subagent). Mirrors st() exactly otherwise.
st_sub() {
  local s="$1" lg="$2"
  shift 2
  (cd "$PROJECT_ROOT" && AAI_ROLE=subagent node .aai/scripts/state.mjs --state "$s" "$@" > "$lg" 2>&1)
}

# Canonical full fixture STATE mirroring the real schema (incl. the commented
# schema header whose `#   updated_at_utc:` line is the CHANGE-0005 regex trap).
# Args: $1 = path, $2 = last_validation.status (default not_run),
#       $3 = code_review.status (default not_run)
write_state_fixture() {
  local f="$1" vstatus="${2:-not_run}" rstatus="${3:-not_run}"
  cat > "$f" <<YAML
# docs/ai/STATE.yaml - AAI runtime state (managed by orchestration; humans need not edit)
#
# CANONICAL SCHEMA / INVARIANTS (authoritative; see .aai/SKILL_CHECK_STATE.prompt.md)
#   project_status:            active | paused
#   current_focus.type:        intake_change | intake_issue | ... | none
#   active_work_items[].status: planned | in_progress | blocked | done
#   active_work_items[].phase:  planning | preparation | implementation | validation |
#                              code_review | remediation
#   implementation_strategy.selected: loop | tdd | hybrid | undecided
#   worktree.recommendation:   not_needed | optional | recommended | required
#   worktree.user_decision:    undecided | worktree | inline | waived
#   code_review.status:        not_run | pass | fail | waived
#   last_validation.status:    pass | fail | not_run
#   updated_at_utc:            ISO 8601 UTC
project_status: active

current_focus:
  type: intake_change
  ref_id: CHANGE-0001
  primary_path: docs/issues/CHANGE-0001-fixture.md
  spec_path: docs/specs/SPEC-0001-fixture.md

active_work_items:
  - ref_id: CHANGE-0001
    status: in_progress
    phase: implementation
    primary_path: docs/issues/CHANGE-0001-fixture.md
    spec_path: docs/specs/SPEC-0001-fixture.md

implementation_strategy:
  selected: hybrid
  source: docs/specs/SPEC-0001-fixture.md
  rationale: >-
    Fixture strategy rationale.

worktree:
  recommendation: recommended
  user_decision: worktree
  base_ref: main
  branch: feat/fixture
  path: /tmp/fixture-worktree
  inline_review_scope: null
  rationale: >-
    Fixture worktree rationale.

code_review:
  required: true
  status: $rstatus
  scope: >-
    fixture review scope
  base_ref: main
  head_ref: null
  pr: null
  report_paths: []
  notes: null

last_validation:
  status: $vstatus
  run_at_utc: 2026-07-01T00:00:00Z
  ref_id: CHANGE-0001/SPEC-0001
  evidence_paths:
    - docs/ai/tdd/green-fixture.log
  notes: >-
    Fixture validation notes.

human_input:
  required: false
  question: null

locks:
  implementation: false

orchestration:
  mode: single
  k: 1

metrics:
  work_items:
    CHANGE-0001:
      human_time_minutes:
        intake: null
        reviews: null
      agent_runs:
        - role: Planning
          model_id: claude-test
          note: fixture-run-1
          started_utc: 2026-07-01T00:00:00Z
          ended_utc: 2026-07-01T00:01:00Z
          duration_seconds: 60
          tokens_in: null
          tokens_out: null
          cost_usd: null

tdd_cycle:
  status: IDLE
  test_id: null
  spec_path: null
  test_path: null
  evidence:
    red: null
    green: null
    refactor: null

updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

# Minimal init-less STATE (full-happy-path e2e fixture — LEARNED/RFC-0006
# fixture diversity: the CLI must scaffold every missing block itself).
write_minimal_state() {
  cat > "$1" <<'YAML'
project_status: active
updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

# STATE that is ALREADY corrupt: duplicate top-level `metrics:` key.
write_dup_metrics_state() {
  cat > "$1" <<'YAML'
project_status: active
current_focus:
  type: none
  ref_id: null
last_validation:
  status: not_run
metrics:
  work_items:
    ISSUE-X:
      human_time_minutes:
        intake: null
        reviews: null
      agent_runs:
        - role: Planning
          model_id: claude-test
          note: run-r1
metrics:
  work_items:
    ISSUE-X:
      agent_runs:
        - role: Implementation
          model_id: claude-test
          note: run-r2
updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

# STATE with an entry auto-initialized as inline `agent_runs: []` (ISSUE-0004 /
# Codex P2 degenerate shape).
write_inline_runs_state() {
  cat > "$1" <<'YAML'
project_status: active
current_focus:
  type: intake_change
  ref_id: CHANGE-0003
  primary_path: docs/issues/CHANGE-0003.md
last_validation:
  status: not_run
metrics:
  work_items:
    CHANGE-0003:
      human_time_minutes:
        intake: null
        reviews: null
      agent_runs: []
updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

# Print a file without one top-level block and without the top-level
# updated_at_utc line (comment lines outside blocks are preserved) — used to
# assert a mutation touched ONLY its target block + updated_at_utc (TEST-020).
strip_block() {
  awk -v key="$2" '
    /^[A-Za-z_][A-Za-z0-9_-]*:/ {
      if (index($0, key ":") == 1) { inblk = 1 } else { inblk = 0 }
    }
    inblk { next }
    /^updated_at_utc:/ { next }
    { print }
  ' "$1"
}

# ---------------------------------------------------------------------------

test_001_happy_focus_phase() {  # TEST-001 / Spec-AC-01
  log_info "Test: set-focus + set-phase happy path; header comments intact; REAL updated_at_utc bumped (TEST-001)..."
  local s="$TEST_DIR/t1-state.yaml"
  write_state_fixture "$s"
  grep '^#' "$s" > "$TEST_DIR/t1-header-before.txt"

  st "$s" "$TEST_DIR/t1a.log" set-focus --type intake_issue --ref ISSUE-0042 --path docs/issues/ISSUE-0042.md \
    || log_fail "set-focus happy path must exit 0: $(cat "$TEST_DIR/t1a.log")"
  ck "$s" "$TEST_DIR/t1a-ck.log" || log_fail "check-state must exit 0 after set-focus: $(cat "$TEST_DIR/t1a-ck.log")"

  st "$s" "$TEST_DIR/t1b.log" set-phase --ref ISSUE-0042 --phase planning --status in_progress --path docs/issues/ISSUE-0042.md \
    || log_fail "set-phase happy path must exit 0: $(cat "$TEST_DIR/t1b.log")"
  ck "$s" "$TEST_DIR/t1b-ck.log" || log_fail "check-state must exit 0 after set-phase: $(cat "$TEST_DIR/t1b-ck.log")"

  grep -qE '^  ref_id: ISSUE-0042$' "$s" || log_fail "current_focus.ref_id must be ISSUE-0042"
  grep -qE '^  - ref_id: ISSUE-0042$' "$s" || log_fail "active_work_items must carry the upserted ISSUE-0042 entry"
  grep -qE '^    phase: planning$' "$s" || log_fail "upserted item must carry phase: planning"

  # Commented schema header byte-identical (incl. the `#   updated_at_utc:` trap line).
  grep '^#' "$s" > "$TEST_DIR/t1-header-after.txt"
  cmp -s "$TEST_DIR/t1-header-before.txt" "$TEST_DIR/t1-header-after.txt" \
    || log_fail "commented schema header must stay byte-identical (CHANGE-0005 regex-mishap class)"
  grep -qF '#   updated_at_utc:            ISO 8601 UTC' "$s" \
    || log_fail "the commented updated_at_utc schema line must survive untouched"

  # The REAL top-level field was bumped (no longer the fixture timestamp).
  grep -qE '^updated_at_utc: 2026-07-01T00:00:00Z$' "$s" \
    && log_fail "real top-level updated_at_utc must be bumped by the mutation"
  grep -cE '^updated_at_utc: ' "$s" | qgrep -qx '1' || log_fail "exactly one real updated_at_utc line"
  log_pass "set-focus/set-phase mutate cleanly; header intact; real updated_at_utc bumped (TEST-001)"
}

test_002_table_driven_happy() {  # TEST-002 / Spec-AC-01
  log_info "Test: table-driven happy path over the remaining set-* subcommands + init-less e2e (TEST-002)..."
  local s="$TEST_DIR/t2-state.yaml"
  write_state_fixture "$s"

  # Each command: exit 0 and check-state exit 0 afterwards.
  st "$s" "$TEST_DIR/t2-1.log" set-validation --status pass --ref CHANGE-0001/SPEC-0001 --evidence tests/a.log --evidence tests/b.log --notes "fixture validation pass" \
    || log_fail "set-validation must exit 0: $(cat "$TEST_DIR/t2-1.log")"
  ck "$s" "$TEST_DIR/t2-1c.log" || log_fail "check-state after set-validation: $(cat "$TEST_DIR/t2-1c.log")"
  st "$s" "$TEST_DIR/t2-2.log" set-code-review --status not_run --required true --scope "src/ and tests/" --base-ref main --report docs/ai/reviews/r1.md --notes "queued" \
    || log_fail "set-code-review must exit 0: $(cat "$TEST_DIR/t2-2.log")"
  ck "$s" "$TEST_DIR/t2-2c.log" || log_fail "check-state after set-code-review: $(cat "$TEST_DIR/t2-2c.log")"
  st "$s" "$TEST_DIR/t2-3.log" set-strategy --selected tdd --source docs/specs/SPEC-0001-fixture.md --rationale "risky engine core" \
    || log_fail "set-strategy must exit 0: $(cat "$TEST_DIR/t2-3.log")"
  ck "$s" "$TEST_DIR/t2-3c.log" || log_fail "check-state after set-strategy: $(cat "$TEST_DIR/t2-3c.log")"
  st "$s" "$TEST_DIR/t2-4.log" set-worktree --recommendation optional --user-decision inline --inline-scope "src/a.mjs tests/a.sh" --rationale "small scope" \
    || log_fail "set-worktree must exit 0: $(cat "$TEST_DIR/t2-4.log")"
  ck "$s" "$TEST_DIR/t2-4c.log" || log_fail "check-state after set-worktree: $(cat "$TEST_DIR/t2-4c.log")"
  st "$s" "$TEST_DIR/t2-5.log" set-tdd-cycle --status RED --test-id TEST-001 --spec-path docs/specs/SPEC-0001-fixture.md --test-path tests/skills/test-x.sh --red docs/ai/tdd/red-x.log \
    || log_fail "set-tdd-cycle RED must exit 0: $(cat "$TEST_DIR/t2-5.log")"
  ck "$s" "$TEST_DIR/t2-5c.log" || log_fail "check-state after set-tdd-cycle RED: $(cat "$TEST_DIR/t2-5c.log")"
  grep -qE '^  status: RED$' "$s" || log_fail "tdd_cycle.status must be RED"
  grep -qE '^    red: docs/ai/tdd/red-x.log$' "$s" || log_fail "tdd_cycle.evidence.red must be set"
  st "$s" "$TEST_DIR/t2-6.log" set-tdd-cycle --status IDLE \
    || log_fail "set-tdd-cycle IDLE must exit 0: $(cat "$TEST_DIR/t2-6.log")"
  ck "$s" "$TEST_DIR/t2-6c.log" || log_fail "check-state after set-tdd-cycle IDLE: $(cat "$TEST_DIR/t2-6c.log")"
  grep -qE '^  test_id: null$' "$s" || log_fail "IDLE must null tdd_cycle.test_id"
  grep -qE '^    red: null$' "$s" || log_fail "IDLE must null tdd_cycle.evidence.red"
  st "$s" "$TEST_DIR/t2-7.log" set-human-input --required true --question "Which option, A or B?" --reason "ambiguous AC" \
    || log_fail "set-human-input true must exit 0: $(cat "$TEST_DIR/t2-7.log")"
  ck "$s" "$TEST_DIR/t2-7c.log" || log_fail "check-state after set-human-input: $(cat "$TEST_DIR/t2-7c.log")"
  st "$s" "$TEST_DIR/t2-8.log" set-human-input --required false \
    || log_fail "set-human-input false must exit 0: $(cat "$TEST_DIR/t2-8.log")"
  ck "$s" "$TEST_DIR/t2-8c.log" || log_fail "check-state after set-human-input false: $(cat "$TEST_DIR/t2-8c.log")"

  # set-validation self-stamps run_at_utc from the system clock (not the fixture value).
  grep -qE '^  run_at_utc: 20[0-9]{2}-' "$s" || log_fail "set-validation must write an ISO run_at_utc"
  grep -qE '^  run_at_utc: 2026-07-01T00:00:00Z$' "$s" \
    && log_fail "run_at_utc must be SELF-STAMPED (fixture value must be replaced)"
  grep -qE '^    - tests/a.log$' "$s" || log_fail "evidence_paths must carry tests/a.log"
  grep -qE '^    - docs/ai/reviews/r1.md$' "$s" || log_fail "report_paths must carry the appended report"

  # Init-less full happy path: the CLI scaffolds every missing block itself.
  local m="$TEST_DIR/t2-min.yaml"
  write_minimal_state "$m"
  capture_now
  st "$m" "$TEST_DIR/t2-m1.log" set-focus --type intake_change --ref CHANGE-0002 --path docs/issues/CHANGE-0002.md \
    || log_fail "init-less set-focus must exit 0: $(cat "$TEST_DIR/t2-m1.log")"
  ck "$m" "$TEST_DIR/t2-m1c.log" || log_fail "check-state after init-less set-focus: $(cat "$TEST_DIR/t2-m1c.log")"
  st "$m" "$TEST_DIR/t2-m2.log" set-phase --ref CHANGE-0002 --phase implementation \
    || log_fail "init-less set-phase must exit 0: $(cat "$TEST_DIR/t2-m2.log")"
  ck "$m" "$TEST_DIR/t2-m2c.log" || log_fail "check-state after init-less set-phase: $(cat "$TEST_DIR/t2-m2c.log")"
  st "$m" "$TEST_DIR/t2-m3.log" set-strategy --selected loop \
    || log_fail "init-less set-strategy must exit 0: $(cat "$TEST_DIR/t2-m3.log")"
  ck "$m" "$TEST_DIR/t2-m3c.log" || log_fail "check-state after init-less set-strategy: $(cat "$TEST_DIR/t2-m3c.log")"
  st "$m" "$TEST_DIR/t2-m4.log" set-validation --status not_run \
    || log_fail "init-less set-validation must exit 0: $(cat "$TEST_DIR/t2-m4.log")"
  ck "$m" "$TEST_DIR/t2-m4c.log" || log_fail "check-state after init-less set-validation: $(cat "$TEST_DIR/t2-m4c.log")"
  st "$m" "$TEST_DIR/t2-m5.log" append-run --ref CHANGE-0002 --role Implementation --model claude-test --started "$NOW_UTC" \
    || log_fail "init-less append-run must exit 0: $(cat "$TEST_DIR/t2-m5.log")"
  ck "$m" "$TEST_DIR/t2-m5c.log" || log_fail "check-state after init-less append-run: $(cat "$TEST_DIR/t2-m5c.log")"
  st "$m" "$TEST_DIR/t2-m6.log" reset-block last_validation \
    || log_fail "idempotent reset-block on not_run must exit 0: $(cat "$TEST_DIR/t2-m6.log")"
  log_pass "All set-* subcommands green with check-state clean after each; init-less e2e scaffolds cleanly (TEST-002)"
}

test_003_invalid_enums() {  # TEST-003 / Spec-AC-02
  log_info "Test: invalid enum values exit 2 and leave the fixture byte-identical (TEST-003)..."
  local s="$TEST_DIR/t3-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t3-snapshot.yaml"
  capture_now

  # cmd-args ... => expected exit 2, no write
  set -- \
    "set-validation --status maybe" \
    "set-phase --ref CHANGE-0001 --phase testing" \
    "set-worktree --recommendation always" \
    "set-focus --type bogus --ref CHANGE-0001 --path x.md" \
    "set-strategy --selected yolo" \
    "set-tdd-cycle --status ORANGE" \
    "set-human-input --required perhaps" \
    "set-code-review --status meh"
  local case_args ec
  for case_args in "$@"; do
    ec=0
    # shellcheck disable=SC2086
    st "$s" "$TEST_DIR/t3-case.log" $case_args || ec=$?
    [[ "$ec" == 2 ]] || log_fail "invalid enum ($case_args) must exit 2 (got $ec): $(cat "$TEST_DIR/t3-case.log")"
    cmp -s "$s" "$TEST_DIR/t3-snapshot.yaml" || log_fail "fixture must stay byte-identical after rejected input ($case_args)"
  done

  ec=0
  st "$s" "$TEST_DIR/t3-role.log" append-run --ref CHANGE-0001 --role Wizard --model m --started "$NOW_UTC" || ec=$?
  [[ "$ec" == 2 ]] || log_fail "append-run with unknown role must exit 2 (got $ec)"
  cmp -s "$s" "$TEST_DIR/t3-snapshot.yaml" || log_fail "fixture must stay byte-identical after rejected role"
  log_pass "Closed-set enum validation rejects with exit 2 and never writes (TEST-003)"
}

test_004_degenerate_inputs() {  # TEST-004 / Spec-AC-02
  log_info "Test: unknown block / bad ref shape / missing flag / missing STATE each exit 2, no write (TEST-004)..."
  local s="$TEST_DIR/t4-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t4-snapshot.yaml"
  capture_now
  local ec

  ec=0; st "$s" "$TEST_DIR/t4-1.log" reset-block metrics || ec=$?
  [[ "$ec" == 2 ]] || log_fail "reset-block metrics (unknown block) must exit 2 (got $ec)"
  # CHANGE-0012: lowercase slugs are now a VALID ref shape, so the bad-shape
  # probe uses a value matching NEITHER shape (mixed case, no digits).
  ec=0; st "$s" "$TEST_DIR/t4-2.log" append-run --ref Nope-Ref --role Implementation --model m --started "$NOW_UTC" || ec=$?
  [[ "$ec" == 2 ]] || log_fail "append-run --ref Nope-Ref (bad ref shape) must exit 2 (got $ec)"
  ec=0; st "$s" "$TEST_DIR/t4-3.log" set-validation || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-validation without --status must exit 2 (got $ec)"
  ec=0; st "$s" "$TEST_DIR/t4-4.log" set-code-review || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-code-review without any flag must exit 2 (got $ec)"
  ec=0; st "$s" "$TEST_DIR/t4-5.log" frobnicate --status pass || ec=$?
  [[ "$ec" == 2 ]] || log_fail "unknown subcommand must exit 2 (got $ec)"
  ec=0; st "$s" "$TEST_DIR/t4-6.log" append-run --ref CHANGE-0001 --role Implementation --model m --started "not-a-timestamp" || ec=$?
  [[ "$ec" == 2 ]] || log_fail "append-run with malformed --started must exit 2 (got $ec)"
  ec=0; st "$s" "$TEST_DIR/t4-7.log" append-run --ref CHANGE-0001 --role Implementation --model m --started "2099-01-01T00:00:00Z" || ec=$?
  [[ "$ec" == 2 ]] || log_fail "append-run with far-future --started must exit 2 (got $ec)"
  cmp -s "$s" "$TEST_DIR/t4-snapshot.yaml" || log_fail "fixture must stay byte-identical after all rejected inputs"

  # Missing STATE file.
  ec=0; st "$TEST_DIR/no-such-state.yaml" "$TEST_DIR/t4-8.log" set-validation --status pass || ec=$?
  [[ "$ec" == 2 ]] || log_fail "missing STATE file must exit 2 (got $ec)"
  [[ ! -f "$TEST_DIR/no-such-state.yaml" ]] || log_fail "missing STATE must not be created by a rejected command"

  # reset-block on a STATE with no such block instance.
  local m="$TEST_DIR/t4-min.yaml"
  write_minimal_state "$m"
  ec=0; st "$m" "$TEST_DIR/t4-9.log" reset-block code_review || ec=$?
  [[ "$ec" == 2 ]] || log_fail "reset-block on a missing block instance must exit 2 (got $ec)"
  log_pass "Degenerate inputs all refused with exit 2 and zero writes (TEST-004)"
}

test_005_crash_before_rename() {  # TEST-005 / Spec-AC-03
  log_info "Test: AAI_STATE_INJECT_CRASH=before-rename leaves STATE byte-identical (TEST-005)..."
  local s="$TEST_DIR/t5-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t5-snapshot.yaml"

  local ec=0
  (cd "$PROJECT_ROOT" && AAI_STATE_INJECT_CRASH=before-rename node .aai/scripts/state.mjs --state "$s" set-validation --status pass > "$TEST_DIR/t5.log" 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "injected crash must make the process die non-zero"
  cmp -s "$s" "$TEST_DIR/t5-snapshot.yaml" \
    || log_fail "target STATE must be byte-identical after a crash before rename (atomicity)"
  ck "$s" "$TEST_DIR/t5-ck.log" || log_fail "check-state must still exit 0: $(cat "$TEST_DIR/t5-ck.log")"
  log_pass "Crash before rename: target untouched, validator clean (TEST-005)"
}

test_006_crash_during_write() {  # TEST-006 / Spec-AC-03
  log_info "Test: AAI_STATE_INJECT_CRASH=during-write never truncates the target; clean re-run succeeds (TEST-006)..."
  local s="$TEST_DIR/t6-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t6-snapshot.yaml"

  local ec=0
  (cd "$PROJECT_ROOT" && AAI_STATE_INJECT_CRASH=during-write node .aai/scripts/state.mjs --state "$s" set-validation --status pass > "$TEST_DIR/t6.log" 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "injected crash must make the process die non-zero"
  cmp -s "$s" "$TEST_DIR/t6-snapshot.yaml" \
    || log_fail "target STATE must never be truncated/mutated by a crash during the tmp write"
  ck "$s" "$TEST_DIR/t6-ck.log" || log_fail "check-state must still exit 0: $(cat "$TEST_DIR/t6-ck.log")"

  # Re-run WITHOUT injection: mutation lands.
  st "$s" "$TEST_DIR/t6b.log" set-validation --status pass \
    || log_fail "clean re-run after the crash must exit 0: $(cat "$TEST_DIR/t6b.log")"
  grep -qE '^  status: pass$' "$s" || log_fail "clean re-run must apply the mutation"
  ck "$s" "$TEST_DIR/t6b-ck.log" || log_fail "check-state after clean re-run: $(cat "$TEST_DIR/t6b-ck.log")"
  log_pass "Crash during write: target intact; clean re-run applies the mutation (TEST-006)"
}

test_007_refuse_corrupt_state() {  # TEST-007 / Spec-AC-04
  log_info "Test: mutation on an ALREADY-corrupt STATE (dup metrics) refused exit 1, file untouched (TEST-007)..."
  local s="$TEST_DIR/t7-state.yaml"
  write_dup_metrics_state "$s"
  cp "$s" "$TEST_DIR/t7-snapshot.yaml"
  capture_now

  local ec=0
  st "$s" "$TEST_DIR/t7.log" set-validation --status pass || ec=$?
  [[ "$ec" == 1 ]] || log_fail "mutating an already-corrupt STATE must exit 1 (got $ec): $(cat "$TEST_DIR/t7.log")"
  grep -qF "check-state.mjs --repair" "$TEST_DIR/t7.log" \
    || log_fail "refusal message must point at check-state.mjs --repair: $(cat "$TEST_DIR/t7.log")"
  cmp -s "$s" "$TEST_DIR/t7-snapshot.yaml" || log_fail "corrupt STATE must be left untouched (never compounded)"

  ec=0
  st "$s" "$TEST_DIR/t7b.log" append-run --ref ISSUE-0001 --role Planning --model m --started "$NOW_UTC" || ec=$?
  [[ "$ec" == 1 ]] || log_fail "append-run on corrupt STATE must also exit 1 (got $ec)"
  cmp -s "$s" "$TEST_DIR/t7-snapshot.yaml" || log_fail "corrupt STATE untouched after second refusal"
  log_pass "Integrity refusal: corrupt input never compounded, repair path named (TEST-007)"
}

test_008_lib_extraction_regression() {  # TEST-008 / Spec-AC-04
  log_info "Test: dup-key logic shared via lib/state-core.mjs; check-state suite green after extraction (TEST-008)..."
  grep -qF "lib/state-core.mjs" "$CHECK_SCRIPT" \
    || log_fail "check-state.mjs must import the shared lib/state-core.mjs (no logic fork)"
  grep -qF "lib/state-core.mjs" "$STATE_SCRIPT" \
    || log_fail "state.mjs must import the shared lib/state-core.mjs (no logic fork)"
  assert_companions aai-state aai-check-state \
    || log_fail "TEST-008 (plan row TEST-030): aai-check-state must be selected (core) with aai-state"
  log_pass "Shared duplicate-key definition; validator suite is core and selected with this suite (TEST-008)"
}

test_009_inline_agent_runs_conversion() {  # TEST-009 / Spec-AC-11
  log_info "Test: append-run converts inline 'agent_runs: []' to block form with ONE nested key (TEST-009)..."
  local s="$TEST_DIR/t9-state.yaml"
  write_inline_runs_state "$s"
  capture_now

  st "$s" "$TEST_DIR/t9.log" append-run --ref CHANGE-0003 --role Validation --model claude-test --started "$NOW_UTC" --note "inline conversion run" --verdict none \
    || log_fail "append-run into inline agent_runs: [] must exit 0: $(cat "$TEST_DIR/t9.log")"
  local ar_count
  ar_count="$(grep -cE '^ {6}agent_runs:' "$s" || true)"
  [[ "$ar_count" == "1" ]] || log_fail "exactly ONE nested agent_runs key after conversion (got $ar_count)"
  grep -qE '^ {6}agent_runs: \[\]' "$s" && log_fail "the inline [] form must be gone after conversion"
  grep -qE '^ {8}- role: Validation$' "$s" || log_fail "appended run entry must be present in block form"
  grep -qE '^ {10}model_id: claude-test$' "$s" || log_fail "run entry must carry model_id"
  grep -qE '^ {10}started_utc: ' "$s" || log_fail "run entry must carry started_utc"
  grep -qE '^ {10}ended_utc: ' "$s" || log_fail "run entry must carry ended_utc"
  grep -qE '^ {10}cost_usd: null$' "$s" || log_fail "run entry must carry cost_usd: null"
  ck "$s" "$TEST_DIR/t9-ck.log" || log_fail "check-state after inline conversion: $(cat "$TEST_DIR/t9-ck.log")"
  log_pass "Inline agent_runs: [] converted to block form, single nested key, entry complete (TEST-009)"
}

test_010_append_run_autoinit() {  # TEST-010 / Spec-AC-11
  log_info "Test: append-run auto-inits a missing metrics.work_items entry; self-stamped timing (TEST-010)..."
  local s="$TEST_DIR/t10-state.yaml"
  write_state_fixture "$s"
  capture_now

  st "$s" "$TEST_DIR/t10.log" append-run --ref ISSUE-0007 --role "TDD Implementation" --model claude-test --started "$NOW_UTC" --note "auto-init run" --tdd-tests 3 \
    || log_fail "append-run for an unknown ref must auto-init and exit 0: $(cat "$TEST_DIR/t10.log")"

  local mcount
  mcount="$(grep -cE '^metrics:' "$s" || true)"
  [[ "$mcount" == "1" ]] || log_fail "exactly ONE top-level metrics key (got $mcount)"
  grep -qE '^ {4}ISSUE-0007:$' "$s" || log_fail "missing auto-initialized work_items entry for ISSUE-0007"
  # human_time_minutes nulls scaffolded for the new entry.
  sed -n '/^    ISSUE-0007:$/,/^    [A-Za-z]/p' "$s" | qgrep -qE '^ {8}intake: null$' \
    || log_fail "auto-init must scaffold human_time_minutes.intake: null"
  sed -n '/^    ISSUE-0007:$/,/^    [A-Za-z]/p' "$s" | qgrep -qE '^ {8}reviews: null$' \
    || log_fail "auto-init must scaffold human_time_minutes.reviews: null"

  # Self-stamped ended_utc >= started; computed integer duration; cost null; tdd_tests carried.
  local started ended
  started="$(sed -n '/^    ISSUE-0007:$/,$p' "$s" | qgrep -m1 'started_utc:' | awk '{print $2}')"
  ended="$(sed -n '/^    ISSUE-0007:$/,$p' "$s" | qgrep -m1 'ended_utc:' | awk '{print $2}')"
  [[ "$started" == "$NOW_UTC" ]] || log_fail "started_utc must be the supplied value (got $started)"
  [[ ! "$ended" < "$started" ]] || log_fail "self-stamped ended_utc ($ended) must be >= started_utc ($started)"
  sed -n '/^    ISSUE-0007:$/,$p' "$s" | qgrep -qE '^ {10}duration_seconds: [0-9]+$' \
    || log_fail "duration_seconds must be a computed integer"
  sed -n '/^    ISSUE-0007:$/,$p' "$s" | qgrep -qE '^ {10}cost_usd: null$' \
    || log_fail "cost_usd must be null (auto-capture out of scope)"
  sed -n '/^    ISSUE-0007:$/,$p' "$s" | qgrep -qE '^ {10}tdd_tests: 3$' \
    || log_fail "tdd_tests must be carried when supplied"
  # Pre-existing entry untouched.
  grep -qF "fixture-run-1" "$s" || log_fail "pre-existing CHANGE-0001 run must survive"
  ck "$s" "$TEST_DIR/t10-ck.log" || log_fail "check-state after auto-init append: $(cat "$TEST_DIR/t10-ck.log")"
  log_pass "append-run auto-init + self-stamped clock timing + single metrics key (TEST-010)"
}

test_011_reset_block_guards() {  # TEST-011 / Spec-AC-08
  log_info "Test: reset-block guards — fail resets, not_run idempotent, pass refused without --force (TEST-011)..."
  local s="$TEST_DIR/t11-state.yaml"

  # fail -> not_run, reset marker appended to notes, audit history retained.
  write_state_fixture "$s" fail pass
  st "$s" "$TEST_DIR/t11-1.log" reset-block last_validation \
    || log_fail "reset-block on a fail block must exit 0: $(cat "$TEST_DIR/t11-1.log")"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}status: not_run$' \
    || log_fail "last_validation.status must be not_run after reset"
  grep -qF "reset by remediation" "$s" || log_fail "reset marker must be appended to notes"
  grep -qF "pending independent re-validation" "$s" || log_fail "reset marker must name the pending independent re-validation"
  grep -qE '^ {2}run_at_utc: 2026-07-01T00:00:00Z$' "$s" || log_fail "prior run_at_utc must be left as audit history"
  grep -qE '^    - docs/ai/tdd/green-fixture.log$' "$s" || log_fail "prior evidence_paths must be left as audit history"
  ck "$s" "$TEST_DIR/t11-1c.log" || log_fail "check-state after reset: $(cat "$TEST_DIR/t11-1c.log")"

  # already not_run -> idempotent no-op exit 0, NO file write.
  cp "$s" "$TEST_DIR/t11-snapshot.yaml"
  st "$s" "$TEST_DIR/t11-2.log" reset-block last_validation \
    || log_fail "reset-block on an already-not_run block must exit 0 (idempotent): $(cat "$TEST_DIR/t11-2.log")"
  cmp -s "$s" "$TEST_DIR/t11-snapshot.yaml" || log_fail "idempotent reset must not rewrite the file"

  # pass -> refused exit 2, no write; --force overrides.
  local p="$TEST_DIR/t11-pass.yaml"
  write_state_fixture "$p" pass fail
  cp "$p" "$TEST_DIR/t11-pass-snap.yaml"
  local ec=0
  st "$p" "$TEST_DIR/t11-3.log" reset-block last_validation || ec=$?
  [[ "$ec" == 2 ]] || log_fail "reset-block on a pass block must be REFUSED exit 2 without --force (got $ec)"
  cmp -s "$p" "$TEST_DIR/t11-pass-snap.yaml" || log_fail "refused reset must not write"
  st "$p" "$TEST_DIR/t11-4.log" reset-block last_validation --force \
    || log_fail "reset-block --force on a pass block must exit 0: $(cat "$TEST_DIR/t11-4.log")"
  sed -n '/^last_validation:/,/^[a-z]/p' "$p" | qgrep -qE '^ {2}status: not_run$' \
    || log_fail "--force must reset the pass block"

  # code_review fail -> not_run; required + report_paths untouched.
  st "$p" "$TEST_DIR/t11-5.log" reset-block code_review \
    || log_fail "reset-block code_review on fail must exit 0: $(cat "$TEST_DIR/t11-5.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$p" | qgrep -qE '^ {2}status: not_run$' \
    || log_fail "code_review.status must be not_run after reset"
  sed -n '/^code_review:/,/^[a-z]/p' "$p" | qgrep -qE '^ {2}required: true$' \
    || log_fail "code_review.required must be left untouched by the reset"
  ck "$p" "$TEST_DIR/t11-5c.log" || log_fail "check-state after code_review reset: $(cat "$TEST_DIR/t11-5c.log")"

  # waived -> refused without --force.
  local w="$TEST_DIR/t11-waived.yaml"
  write_state_fixture "$w" not_run waived
  ec=0
  st "$w" "$TEST_DIR/t11-6.log" reset-block code_review || ec=$?
  [[ "$ec" == 2 ]] || log_fail "reset-block on a waived review must be REFUSED exit 2 (got $ec)"
  log_pass "reset-block guard semantics correct across fail/not_run/pass/waived/--force (TEST-011)"
}

test_012_log_tick_schema() {  # TEST-012 / Spec-AC-10
  log_info "Test: log-tick emits schema-compatible LOOP_TICKS lines; append-only; no fabricated cost fields (TEST-012)..."
  local s="$TEST_DIR/t12-state.yaml" tk="$TEST_DIR/t12-ticks.jsonl"
  write_state_fixture "$s"
  capture_now

  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$s" --ticks "$tk" log-tick \
      --tick 3 --role "Validation" --scope "CHANGE-0001/SPEC-0001" --started "$NOW_UTC" \
      --exit-code 0 --focus-before CHANGE-0001 --validation-before fail --harness 2.1.199 \
      > "$TEST_DIR/t12.log" 2>&1) \
    || log_fail "log-tick must exit 0: $(cat "$TEST_DIR/t12.log")"
  [[ -f "$tk" ]] || log_fail "ticks file must be created"

  node -e '
    const fs = require("fs");
    const lines = fs.readFileSync(process.argv[1], "utf8").trim().split("\n");
    if (lines.length !== 1) { console.error("expected exactly 1 line, got " + lines.length); process.exit(1); }
    const o = JSON.parse(lines[0]);
    const expect = (cond, msg) => { if (!cond) { console.error("schema: " + msg + " :: " + lines[0]); process.exit(1); } };
    expect(o.type === "tick", "type must default to tick");
    expect(o.tick === 3, "tick must be numeric 3");
    expect(o.role === "Validation", "role");
    expect(o.scope === "CHANGE-0001/SPEC-0001", "scope");
    expect(typeof o.started_utc === "string" && /Z$/.test(o.started_utc), "started_utc ISO");
    expect(typeof o.ended_utc === "string" && /Z$/.test(o.ended_utc), "ended_utc self-stamped ISO");
    expect(Number.isInteger(o.duration_seconds), "duration_seconds computed integer (never null)");
    expect(o.exit_code === 0, "exit_code");
    expect(o.focus_ref_id_before === "CHANGE-0001", "focus_ref_id_before from caller");
    expect(o.focus_ref_id_after === "CHANGE-0001", "focus_ref_id_after read from STATE");
    expect(o.validation_status_before === "fail", "validation_status_before from caller");
    expect(o.validation_status_after === "not_run", "validation_status_after read from STATE");
    expect(o.orchestration_mode === "single", "orchestration_mode from STATE");
    expect(o.orchestration_k === 1, "orchestration_k from STATE");
    expect(o.harness_version === "2.1.199", "harness_version");
    for (const k of ["input_tokens","output_tokens","cache_read_tokens","est_cost_usd","lingering_procs","free_memory"])
      expect(!(k in o), "must NOT fabricate optional field " + k);
    console.log("ok");
  ' "$tk" > "$TEST_DIR/t12-schema.log" 2>&1 || log_fail "tick line schema: $(cat "$TEST_DIR/t12-schema.log")"

  # Second call appends (never rewrites); --type recovery honored; optional fields only when flagged.
  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$s" --ticks "$tk" log-tick \
      --tick 4 --role "Remediation" --scope "CHANGE-0001" --started "$NOW_UTC" --type recovery \
      --lingering-procs 0 > "$TEST_DIR/t12b.log" 2>&1) \
    || log_fail "second log-tick must exit 0: $(cat "$TEST_DIR/t12b.log")"
  local n
  n="$(wc -l < "$tk" | tr -d ' ')"
  [[ "$n" == "2" ]] || log_fail "two invocations must yield two lines (append-only), got $n"
  node -e '
    const fs = require("fs");
    const lines = fs.readFileSync(process.argv[1], "utf8").trim().split("\n");
    const o = JSON.parse(lines[1]);
    if (o.type !== "recovery") { console.error("--type recovery not honored"); process.exit(1); }
    if (o.lingering_procs !== 0) { console.error("flagged lingering_procs must be emitted"); process.exit(1); }
    if ("input_tokens" in o) { console.error("unflagged token field fabricated"); process.exit(1); }
    console.log("ok");
  ' "$tk" > "$TEST_DIR/t12c.log" 2>&1 || log_fail "recovery line: $(cat "$TEST_DIR/t12c.log")"

  # STATE.yaml itself is NEVER touched by log-tick.
  grep -qE '^updated_at_utc: 2026-07-01T00:00:00Z$' "$s" || log_fail "log-tick must not bump STATE updated_at_utc"
  log_pass "log-tick schema-compatible, append-only, recovery type, clock-stamped, no fabricated usage (TEST-012)"
}

test_013_log_tick_timestamp_guards() {  # TEST-013 / Spec-AC-10
  log_info "Test: log-tick rejects malformed and >300s-future --started with exit 2, no append (TEST-013)..."
  local s="$TEST_DIR/t13-state.yaml" tk="$TEST_DIR/t13-ticks.jsonl"
  write_state_fixture "$s"
  local ec=0
  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$s" --ticks "$tk" log-tick \
      --tick 1 --role r --scope CHANGE-0001 --started "not-a-date" > "$TEST_DIR/t13-1.log" 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "malformed --started must exit 2 (got $ec)"
  [[ ! -f "$tk" ]] || log_fail "nothing may be appended on a rejected timestamp"
  ec=0
  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$s" --ticks "$tk" log-tick \
      --tick 1 --role r --scope CHANGE-0001 --started "2099-01-01T00:00:00Z" > "$TEST_DIR/t13-2.log" 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail ">300s-future --started must exit 2 (got $ec)"
  [[ ! -f "$tk" ]] || log_fail "nothing may be appended on a rejected future timestamp"
  log_pass "log-tick timestamp validation rejects with exit 2, zero appends (TEST-013)"
}

test_014_prompt_migration_wiring() {  # TEST-014 / Spec-AC-05
  log_info "Test: all nine prompts use state.mjs as primary path + grep-stable fallback marker (TEST-014)..."
  local p f
  for p in PLANNING IMPLEMENTATION VALIDATION REMEDIATION SKILL_TDD ORCHESTRATION ORCHESTRATION_PARALLEL METRICS_FLUSH SKILL_LOOP; do
    f="$PROJECT_ROOT/.aai/${p}.prompt.md"
    [[ -f "$f" ]] || log_fail "missing prompt $f"
    grep -qF "node .aai/scripts/state.mjs" "$f" \
      || log_fail "$p.prompt.md must reference node .aai/scripts/state.mjs as the primary STATE-mutation path"
    grep -qF "state.mjs is absent" "$f" \
      || log_fail "$p.prompt.md must carry the canonical fallback marker 'state.mjs is absent'"
    grep -qE 'sed -i[^|]*STATE\.yaml|node -e[^|]*STATE\.yaml' "$f" \
      && log_fail "$p.prompt.md must not instruct a raw sed/node -e STATE edit as primary path"
  done
  log_pass "Nine prompts migrated: state.mjs primary + 'state.mjs is absent' fallback everywhere (TEST-014)"
}

test_015_remediation_reset_wiring() {  # TEST-015 / Spec-AC-06
  log_info "Test: REMEDIATION closes via reset-block, forbids own verdict, drops self-run validation (TEST-015)..."
  local f="$PROJECT_ROOT/.aai/REMEDIATION.prompt.md"
  grep -qF "reset-block last_validation" "$f" \
    || log_fail "REMEDIATION must instruct reset-block last_validation"
  grep -qF "reset-block code_review" "$f" \
    || log_fail "REMEDIATION must instruct reset-block code_review"
  grep -qF "NEVER write your own validation/review verdict" "$f" \
    || log_fail "REMEDIATION must carry the verdict-prohibition sentence"
  grep -qF "Re-run validation" "$f" \
    && log_fail "REMEDIATION must no longer instruct the old self-run 'Re-run validation' closing step"
  log_pass "REMEDIATION reset-block wiring + verdict prohibition present, self-validation step gone (TEST-015)"
}

test_016_reset_routes_to_rule11() {  # TEST-016 / Spec-AC-07
  log_info "Test: reset-block last_validation clears the rule-10 input, leaves code_review untouched; ORCHESTRATION documents the reset routing (TEST-016)..."
  local s="$TEST_DIR/t16-state.yaml"
  write_state_fixture "$s" fail pass

  st "$s" "$TEST_DIR/t16.log" reset-block last_validation \
    || log_fail "reset-block on the fail fixture must exit 0: $(cat "$TEST_DIR/t16.log")"
  # Rule-10 input cleared, rule-11 inputs satisfied: validation not_run + implementation present.
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}status: not_run$' \
    || log_fail "last_validation.status must be not_run (rule-11 decision input)"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}status: fail$' \
    && log_fail "rule-10 input (fail) must be cleared"
  # code_review untouched by the validation reset.
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}status: pass$' \
    || log_fail "code_review must be untouched by reset-block last_validation"
  ck "$s" "$TEST_DIR/t16-ck.log" || log_fail "check-state after reset: $(cat "$TEST_DIR/t16-ck.log")"

  local f="$PROJECT_ROOT/.aai/ORCHESTRATION.prompt.md"
  grep -qF "post-remediation reset" "$f" \
    || log_fail "ORCHESTRATION must document the post-remediation reset routing"
  grep -qF "reset-block" "$f" \
    || log_fail "ORCHESTRATION reset note must name reset-block"
  grep -qF "rule 11" "$f" || log_fail "ORCHESTRATION reset note must route to rule 11 (fresh Validation)"
  grep -qF "rule 13" "$f" || log_fail "ORCHESTRATION reset note must route to rule 13 (fresh Code Review)"
  log_pass "Post-remediation reset produces rule-11 inputs; ORCHESTRATION documents the routing (TEST-016)"
}

test_017_ac_reconciliation_wiring() {  # TEST-017 / Spec-AC-09
  log_info "Test: IMPLEMENTATION step 9b + SKILL_TDD Phase 4 carry the AC-table reconciliation + --gate self-check (TEST-017)..."
  local f
  for f in "$PROJECT_ROOT/.aai/IMPLEMENTATION.prompt.md" "$PROJECT_ROOT/.aai/SKILL_TDD.prompt.md"; do
    grep -qF "Acceptance Criteria Status" "$f" \
      || log_fail "$f must instruct reconciling the Acceptance Criteria Status table"
    grep -qF "docs-audit.mjs --gate" "$f" \
      || log_fail "$f must include the docs-audit.mjs --gate self-check"
    grep -qF "exit 0 before reporting complete" "$f" \
      || log_fail "$f must require fixing until exit 0 before reporting complete"
  done
  log_pass "Pre-handoff AC reconciliation + gate self-check wired in both implementer prompts (TEST-017)"
}

test_018_gate_seam() {  # TEST-018 / Spec-AC-09 (SEAM-3)
  log_info "Test: implementer-side --gate catches an unreconciled AC table (exit 1) and passes a reconciled one (exit 0) (TEST-018)..."
  local d="$TEST_DIR/gate-repo"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/specs" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test")

  cat > "$d/docs/specs/SPEC-8801-unreconciled.md" <<'MD'
---
id: SPEC-8801
type: spec
status: implementing
links:
  pr: []
---
# Fixture spec handed off WITHOUT AC-table reconciliation

## Acceptance Criteria Status

| Spec-AC    | Description | Status  | Evidence | Review-By | Notes |
|------------|-------------|---------|----------|-----------|-------|
| Spec-AC-01 | first       | planned | —        | —         | —     |
| Spec-AC-02 | second      | planned | —        | —         | —     |
MD
  cat > "$d/docs/specs/SPEC-8802-reconciled.md" <<'MD'
---
id: SPEC-8802
type: spec
status: implementing
links:
  pr: []
---
# Fixture spec handed off WITH a reconciled AC table

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
| Spec-AC-02 | second      | done   | run-log  | TDD       | —     |
MD

  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-8801 > gate-fail.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "unreconciled handoff must be caught implementer-side: --gate exit 1 (got $ec): $(cat "$d/gate-fail.log")"
  grep -qF "Spec-AC-01" "$d/gate-fail.log" || log_fail "gate output must name the violating row Spec-AC-01"
  grep -qF "non-terminal" "$d/gate-fail.log" || log_fail "gate output must name the non-terminal status"

  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-8802 > gate-pass.log 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "reconciled sibling fixture must pass: --gate exit 0 (got $ec): $(cat "$d/gate-pass.log")"
  log_pass "Gate seam crossed both directions: unreconciled caught exit 1, reconciled exit 0 (TEST-018)"
}

test_019_regression_anchor() {  # TEST-019 / Spec-AC-12
  log_info "Test: real-repo docs-audit CLEAN + generate-docs-index idempotent (TEST-019)..."
  # Arm the docs/INDEX.violations.md floor (see cleanup()) BEFORE either
  # generate-docs-index call below.
  INDEX_VIOLATIONS_REAL_ARMED=1
  if [[ -f "$PROJECT_ROOT/docs/INDEX.violations.md" ]]; then
    INDEX_VIOLATIONS_REAL_EXISTED=1
    INDEX_VIOLATIONS_REAL_BACKUP="$(mktemp "${TMPDIR:-/tmp}/aai-state-t019-violations.XXXXXX")"
    cp "$PROJECT_ROOT/docs/INDEX.violations.md" "$INDEX_VIOLATIONS_REAL_BACKUP"
  else
    INDEX_VIOLATIONS_REAL_EXISTED=0
  fi
  local ec=0
  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > "$TEST_DIR/t19-audit.log" 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "real-repo docs-audit --check --strict --no-event must exit 0 (got $ec): $(tail -10 "$TEST_DIR/t19-audit.log")"

  (cd "$PROJECT_ROOT" && node .aai/scripts/generate-docs-index.mjs > "$TEST_DIR/t19-idx1.log" 2>&1) \
    || log_fail "generate-docs-index run 1 must exit 0: $(cat "$TEST_DIR/t19-idx1.log")"
  grep -v '^Generated:' "$PROJECT_ROOT/docs/INDEX.md" > "$TEST_DIR/t19-index-1.md"
  (cd "$PROJECT_ROOT" && node .aai/scripts/generate-docs-index.mjs > "$TEST_DIR/t19-idx2.log" 2>&1) \
    || log_fail "generate-docs-index run 2 must exit 0: $(cat "$TEST_DIR/t19-idx2.log")"
  grep -v '^Generated:' "$PROJECT_ROOT/docs/INDEX.md" > "$TEST_DIR/t19-index-2.md"
  cmp -s "$TEST_DIR/t19-index-1.md" "$TEST_DIR/t19-index-2.md" \
    || log_fail "generate-docs-index must be idempotent (two runs byte-identical modulo Generated:)"
  log_pass "Real-repo audit CLEAN and index idempotent (TEST-019)"
}

test_020_diff_locality() {  # TEST-020 / Spec-AC-01
  log_info "Test: each mutation touches ONLY its target block + updated_at_utc; comments/key order preserved (TEST-020)..."
  local s="$TEST_DIR/t20-state.yaml" before="$TEST_DIR/t20-before.yaml"
  capture_now

  # (a) set-validation → only last_validation + updated_at_utc may change.
  write_state_fixture "$s"
  cp "$s" "$before"
  st "$s" "$TEST_DIR/t20-1.log" set-validation --status pass --notes "locality check" \
    || log_fail "set-validation must exit 0"
  strip_block "$before" last_validation > "$TEST_DIR/t20-a-before.txt"
  strip_block "$s" last_validation > "$TEST_DIR/t20-a-after.txt"
  cmp -s "$TEST_DIR/t20-a-before.txt" "$TEST_DIR/t20-a-after.txt" \
    || log_fail "set-validation leaked outside last_validation + updated_at_utc: $(diff "$TEST_DIR/t20-a-before.txt" "$TEST_DIR/t20-a-after.txt" | qhead -5)"

  # (b) set-worktree → only worktree + updated_at_utc.
  write_state_fixture "$s"
  cp "$s" "$before"
  st "$s" "$TEST_DIR/t20-2.log" set-worktree --user-decision inline \
    || log_fail "set-worktree must exit 0"
  strip_block "$before" worktree > "$TEST_DIR/t20-b-before.txt"
  strip_block "$s" worktree > "$TEST_DIR/t20-b-after.txt"
  cmp -s "$TEST_DIR/t20-b-before.txt" "$TEST_DIR/t20-b-after.txt" \
    || log_fail "set-worktree leaked outside worktree + updated_at_utc"

  # (c) append-run → only metrics + updated_at_utc.
  write_state_fixture "$s"
  cp "$s" "$before"
  st "$s" "$TEST_DIR/t20-3.log" append-run --ref CHANGE-0001 --role Remediation --model claude-test --started "$NOW_UTC" \
    || log_fail "append-run must exit 0"
  strip_block "$before" metrics > "$TEST_DIR/t20-c-before.txt"
  strip_block "$s" metrics > "$TEST_DIR/t20-c-after.txt"
  cmp -s "$TEST_DIR/t20-c-before.txt" "$TEST_DIR/t20-c-after.txt" \
    || log_fail "append-run leaked outside metrics + updated_at_utc"

  # Header comment block byte-identical and top-level key ORDER unchanged.
  grep '^#' "$before" > "$TEST_DIR/t20-hdr-before.txt"
  grep '^#' "$s" > "$TEST_DIR/t20-hdr-after.txt"
  cmp -s "$TEST_DIR/t20-hdr-before.txt" "$TEST_DIR/t20-hdr-after.txt" \
    || log_fail "header comment block must stay byte-identical"
  grep -E '^[A-Za-z_][A-Za-z0-9_-]*:' "$before" | sed 's/:.*/:/' > "$TEST_DIR/t20-keys-before.txt"
  grep -E '^[A-Za-z_][A-Za-z0-9_-]*:' "$s" | sed 's/:.*/:/' > "$TEST_DIR/t20-keys-after.txt"
  cmp -s "$TEST_DIR/t20-keys-before.txt" "$TEST_DIR/t20-keys-after.txt" \
    || log_fail "top-level key order must be preserved by construction"
  log_pass "Mutations are block-local; comments and key order preserved by construction (TEST-020)"
}

# Fixture whose last_validation notes use a chomping-variant block scalar
# ($2 = the block-scalar header, e.g. '|-' or '>+') — the W1 data-loss shape.
write_block_notes_state() {
  cat > "$1" <<YAML
project_status: active
current_focus:
  type: intake_change
  ref_id: CHANGE-0001
  primary_path: docs/issues/CHANGE-0001-fixture.md
last_validation:
  status: fail
  run_at_utc: 2026-07-01T00:00:00Z
  ref_id: CHANGE-0001/SPEC-0001
  notes: ${2}
    prior note line one
    prior note line two
updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

# Fixture whose target top-level block header carries an INLINE value
# ($2 = the metrics header line, e.g. 'metrics: {}') — the W2 corruption shape.
write_inline_header_state() {
  cat > "$1" <<YAML
project_status: active
current_focus:
  type: intake_change
  ref_id: CHANGE-0009
  primary_path: docs/issues/CHANGE-0009.md
last_validation:
  status: not_run
${2}
updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

test_021_reset_block_literal_notes() {  # TEST-021 / review W1
  log_info "Test: reset-block preserves prior notes under |- / >+ block-scalar headers (TEST-021)..."
  local hdr s
  for hdr in '|-' '>+' '|'; do
    s="$TEST_DIR/t21-state.yaml"
    write_block_notes_state "$s" "$hdr"
    st "$s" "$TEST_DIR/t21.log" reset-block last_validation \
      || log_fail "reset-block on a 'notes: $hdr' fixture must exit 0: $(cat "$TEST_DIR/t21.log")"
    grep -qF "prior note line one" "$s" \
      || log_fail "reset-block on 'notes: $hdr' must NOT delete prior note line one (audit history)"
    grep -qF "prior note line two" "$s" \
      || log_fail "reset-block on 'notes: $hdr' must NOT delete prior note line two (audit history)"
    grep -qF "reset by remediation" "$s" \
      || log_fail "reset marker must be appended to the 'notes: $hdr' block"
    grep -qF "notes: $hdr" "$s" \
      || log_fail "the existing block-scalar header 'notes: $hdr' must be kept (not rewritten)"
    # The marker must live INSIDE the scalar (indented deeper than the field).
    grep -qE '^    reset by remediation ' "$s" \
      || log_fail "reset marker must be appended as block-scalar content (4-space indent)"
    sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^  status: not_run$' \
      || log_fail "status must still be reset to not_run for 'notes: $hdr'"
    ck "$s" "$TEST_DIR/t21-ck.log" || log_fail "check-state after 'notes: $hdr' reset: $(cat "$TEST_DIR/t21-ck.log")"
  done
  log_pass "reset-block keeps prior |- / >+ / | note lines and appends the marker in-scalar (TEST-021)"
}

test_022_inline_header_refused() {  # TEST-022 / review W2
  log_info "Test: mutating under an inline-valued block header is REFUSED (never corrupts); validator catches the corrupt shape (TEST-022)..."
  local s="$TEST_DIR/t22-state.yaml" ec

  # (a) append-run into `metrics: {}` must refuse exit 1 and leave the file byte-identical.
  write_inline_header_state "$s" 'metrics: {}'
  cp "$s" "$TEST_DIR/t22-snap.yaml"
  capture_now
  ec=0
  st "$s" "$TEST_DIR/t22-1.log" append-run --ref CHANGE-0009 --role Remediation --model claude-test --started "$NOW_UTC" || ec=$?
  [[ "$ec" == 1 ]] || log_fail "append-run under 'metrics: {}' must refuse exit 1, never splice (got $ec): $(cat "$TEST_DIR/t22-1.log")"
  grep -qi "inline" "$TEST_DIR/t22-1.log" || log_fail "refusal must explain the inline-header cause: $(cat "$TEST_DIR/t22-1.log")"
  cmp -s "$s" "$TEST_DIR/t22-snap.yaml" || log_fail "file must stay byte-identical after the inline-header refusal"

  # (b) non-empty inline mapping refused the same way.
  write_inline_header_state "$s" 'metrics: {placeholder: 1}'
  cp "$s" "$TEST_DIR/t22-snap2.yaml"
  ec=0
  st "$s" "$TEST_DIR/t22-2.log" append-run --ref CHANGE-0009 --role Remediation --model claude-test --started "$NOW_UTC" || ec=$?
  [[ "$ec" == 1 ]] || log_fail "append-run under 'metrics: {placeholder: 1}' must refuse exit 1 (got $ec)"
  cmp -s "$s" "$TEST_DIR/t22-snap2.yaml" || log_fail "file must stay byte-identical after the non-empty inline refusal"

  # (c) same seam for a set-* block: current_focus with an inline value.
  cat > "$s" <<'YAML'
project_status: active
current_focus: {}
last_validation:
  status: not_run
updated_at_utc: 2026-07-01T00:00:00Z
YAML
  cp "$s" "$TEST_DIR/t22-snap3.yaml"
  ec=0
  st "$s" "$TEST_DIR/t22-3.log" set-focus --type intake_change --ref CHANGE-0009 --path docs/issues/CHANGE-0009.md || ec=$?
  [[ "$ec" == 1 ]] || log_fail "set-focus under 'current_focus: {}' must refuse exit 1 (got $ec)"
  cmp -s "$s" "$TEST_DIR/t22-snap3.yaml" || log_fail "file must stay byte-identical after the set-focus refusal"

  # (d) the paired validator is no longer blind: a hand-corrupted
  # child-lines-under-inline-header file must FAIL check-state.
  cat > "$s" <<'YAML'
project_status: active
metrics: {}
  work_items:
    CHANGE-0009:
      agent_runs: []
updated_at_utc: 2026-07-01T00:00:00Z
YAML
  ec=0
  ck "$s" "$TEST_DIR/t22-4.log" || ec=$?
  [[ "$ec" == 1 ]] || log_fail "check-state must exit 1 on child lines under an inline-valued header (got $ec): $(cat "$TEST_DIR/t22-4.log")"
  grep -qF "metrics" "$TEST_DIR/t22-4.log" || log_fail "validator must name the conflicting key: $(cat "$TEST_DIR/t22-4.log")"

  # (e) an inline header WITHOUT children stays valid YAML — validator still clean.
  write_inline_header_state "$s" 'metrics: {}'
  ck "$s" "$TEST_DIR/t22-5.log" || log_fail "check-state must stay exit 0 on a childless inline header: $(cat "$TEST_DIR/t22-5.log")"
  log_pass "Inline-valued block headers refused exit 1 by the writer and caught by the validator (TEST-022)"
}

test_023_scalar_quoting() {  # TEST-023 / review W3
  log_info "Test: hostile plain-scalar values are single-quoted (or rejected); safe values stay unquoted (TEST-023)..."
  local s="$TEST_DIR/t23-state.yaml" ec
  write_state_fixture "$s"
  capture_now

  # (a) `: ` inside a value — the reproduced W3 corruption.
  st "$s" "$TEST_DIR/t23-1.log" set-validation --status pass --ref "CHANGE-1: bad" \
    || log_fail "set-validation with a colon-bearing --ref must exit 0: $(cat "$TEST_DIR/t23-1.log")"
  grep -qF "  ref_id: 'CHANGE-1: bad'" "$s" \
    || log_fail "colon-bearing ref must be written single-quoted (got: $(grep '  ref_id:' "$s" | qhead -1))"
  ck "$s" "$TEST_DIR/t23-1c.log" || log_fail "check-state after quoted ref: $(cat "$TEST_DIR/t23-1c.log")"

  # (b) branch with `: ` + leading-quote model value.
  st "$s" "$TEST_DIR/t23-2.log" set-worktree --branch "fix: colon" --base-ref main \
    || log_fail "set-worktree with a colon-bearing --branch must exit 0: $(cat "$TEST_DIR/t23-2.log")"
  grep -qF "  branch: 'fix: colon'" "$s" || log_fail "colon-bearing branch must be single-quoted"
  grep -qE '^  base_ref: main$' "$s" || log_fail "safe values must stay UNQUOTED (minimal diffs)"
  st "$s" "$TEST_DIR/t23-3.log" append-run --ref CHANGE-0001 --role Remediation --model "'weird" --started "$NOW_UTC" \
    || log_fail "append-run with a leading-quote model must exit 0: $(cat "$TEST_DIR/t23-3.log")"
  grep -qF "model_id: '''weird'" "$s" \
    || log_fail "leading single quote must be escaped by doubling inside a quoted scalar"

  # (c) leading '#' and trailing ' #' comment-openers quoted.
  st "$s" "$TEST_DIR/t23-4.log" set-tdd-cycle --status RED --test-id "#5" --red "evidence #1.log" \
    || log_fail "set-tdd-cycle with #-bearing values must exit 0: $(cat "$TEST_DIR/t23-4.log")"
  grep -qF "  test_id: '#5'" "$s" || log_fail "leading-# value must be single-quoted"
  grep -qF "    red: 'evidence #1.log'" "$s" || log_fail "value containing ' #' must be single-quoted"
  ck "$s" "$TEST_DIR/t23-4c.log" || log_fail "check-state after quoted scalars: $(cat "$TEST_DIR/t23-4c.log")"

  # (d) a NEWLINE cannot be represented on a plain-scalar line: reject exit 2, no write.
  cp "$s" "$TEST_DIR/t23-snap.yaml"
  ec=0
  st "$s" "$TEST_DIR/t23-5.log" set-worktree --branch "$(printf 'a\nb')" || ec=$?
  [[ "$ec" == 2 ]] || log_fail "newline-bearing scalar value must be rejected exit 2 (got $ec): $(cat "$TEST_DIR/t23-5.log")"
  cmp -s "$s" "$TEST_DIR/t23-snap.yaml" || log_fail "rejected newline value must not write"
  log_pass "Hostile plain scalars quoted/escaped, newlines rejected, safe values untouched (TEST-023)"
}

test_024_concurrent_guard() {  # TEST-024 / review W4
  log_info "Test: a mid-flight concurrent modification is detected before rename — refuse exit 1, no lost update (TEST-024)..."
  local s="$TEST_DIR/t24-state.yaml" ec=0
  write_state_fixture "$s"

  # Deterministic race: the injection hook appends a foreign line to the TARGET
  # between load and the commit rename (simulating a second writer that won).
  (cd "$PROJECT_ROOT" && AAI_STATE_INJECT_CONCURRENT=before-rename node .aai/scripts/state.mjs --state "$s" set-validation --status pass > "$TEST_DIR/t24.log" 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "a concurrent modification must be refused exit 1 (got $ec): $(cat "$TEST_DIR/t24.log")"
  grep -qi "concurrent modification" "$TEST_DIR/t24.log" \
    || log_fail "refusal must say 'concurrent modification' and advise retry: $(cat "$TEST_DIR/t24.log")"
  # The OTHER writer's line survives (never clobbered by our stale copy)...
  grep -qF "# concurrent-writer" "$s" || log_fail "the concurrent writer's committed line must survive"
  # ...and OUR stale mutation was NOT committed.
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^  status: not_run$' \
    || log_fail "the losing mutation must NOT be committed over the concurrent write"
  # No stale tmp file left behind by the refusal.
  ls "$TEST_DIR"/t24-state.yaml.tmp-* 2>/dev/null && log_fail "refusal must clean up its tmp file"

  # Retry without contention succeeds.
  st "$s" "$TEST_DIR/t24b.log" set-validation --status pass \
    || log_fail "retry without contention must exit 0: $(cat "$TEST_DIR/t24b.log")"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^  status: pass$' \
    || log_fail "retry must apply the mutation"
  ck "$s" "$TEST_DIR/t24-ck.log" || log_fail "check-state after retry: $(cat "$TEST_DIR/t24-ck.log")"

  # The single-writer concurrency posture is DOCUMENTED (state.mjs header + SPEC-0012).
  grep -qi "single-writer" "$STATE_SCRIPT" \
    || log_fail "state.mjs header must document the single-writer concurrency posture"
  grep -qi "single-writer" "$PROJECT_ROOT/docs/specs/SPEC-0012-loop-reliability-transactional-state-cli.md" \
    || log_fail "SPEC-0012 must document the single-writer concurrency posture"
  log_pass "Concurrent modification detected pre-rename: refused exit 1, retry clean, posture documented (TEST-024)"
}

test_025_unknown_flags_rejected() {  # TEST-025 / review W5
  log_info "Test: unknown/misspelled flags exit 2 naming the flag — data is never silently dropped (TEST-025)..."
  local s="$TEST_DIR/t25-state.yaml" ec
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t25-snap.yaml"
  capture_now

  # (a) the reproduced W5 case: --evidnce/--notse silently dropped pre-fix.
  ec=0
  st "$s" "$TEST_DIR/t25-1.log" set-validation --status pass --evidnce tests/a.log --notse "typo" || ec=$?
  [[ "$ec" == 2 ]] || log_fail "misspelled --evidnce must exit 2 (got $ec): $(cat "$TEST_DIR/t25-1.log")"
  grep -qF -- "--evidnce" "$TEST_DIR/t25-1.log" || log_fail "error must NAME the unknown flag: $(cat "$TEST_DIR/t25-1.log")"
  grep -qF -- "--evidence" "$TEST_DIR/t25-1.log" || log_fail "error must list the valid flag set: $(cat "$TEST_DIR/t25-1.log")"
  cmp -s "$s" "$TEST_DIR/t25-snap.yaml" || log_fail "rejected unknown flag must not write"

  # (b) every subcommand rejects a flag belonging to a DIFFERENT subcommand.
  ec=0
  st "$s" "$TEST_DIR/t25-2.log" append-run --ref CHANGE-0001 --role Remediation --model m --started "$NOW_UTC" --evidence x.log || ec=$?
  [[ "$ec" == 2 ]] || log_fail "append-run with set-validation's --evidence must exit 2 (got $ec)"
  ec=0
  st "$s" "$TEST_DIR/t25-3.log" reset-block last_validation --frce || ec=$?
  [[ "$ec" == 2 ]] || log_fail "reset-block --frce (misspelled --force) must exit 2 (got $ec)"
  ec=0
  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$s" --ticks "$TEST_DIR/t25.jsonl" log-tick \
      --tick 1 --role r --scope CHANGE-0001 --started "$NOW_UTC" --hrness 2.1.199 > "$TEST_DIR/t25-4.log" 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "log-tick --hrness must exit 2 (got $ec)"
  [[ ! -f "$TEST_DIR/t25.jsonl" ]] || log_fail "rejected log-tick must not append"
  cmp -s "$s" "$TEST_DIR/t25-snap.yaml" || log_fail "no rejected command may write"

  # (c) the full VALID flag surface still works (global --state/--ticks included).
  st "$s" "$TEST_DIR/t25-5.log" set-validation --status pass --ref CHANGE-0001/SPEC-0001 --evidence tests/a.log --notes ok \
    || log_fail "valid flags must still be accepted after the strict-args fix: $(cat "$TEST_DIR/t25-5.log")"
  st "$s" "$TEST_DIR/t25-6.log" append-run --ref CHANGE-0001 --role Remediation --model claude-test --started "$NOW_UTC" --note n --tokens-in 1 --tokens-out 2 \
    || log_fail "valid append-run flags must still be accepted: $(cat "$TEST_DIR/t25-6.log")"
  log_pass "Unknown flags fail loud with exit 2 + named flag + valid set; valid surface intact (TEST-025)"
}

# ---------------------------------------------------------------------------
# CHANGE-0008 / SPEC-0014 — F1 `--clear <comma-list>` + F2 set-phase placement.
# Fixture diversity (SKILL_TDD checklist): stale-populated (026/027),
# already-null / already-[] and missing-field (030), guard-bypass negative
# control (028), rejected-input atomicity (028/029), blank-line-separated item
# + minimal item without primary_path + upsert control (031/032).

# Fixture whose code_review block MISSES head_ref and notes entirely (clear
# must CREATE `field: null` at end of block — missing-field shape).
write_sparse_review_state() {
  cat > "$1" <<'YAML'
project_status: active
current_focus:
  type: intake_change
  ref_id: CHANGE-0020
  primary_path: docs/issues/CHANGE-0020.md
code_review:
  required: true
  status: not_run
  scope: >-
    fixture review scope
  base_ref: main
  report_paths: []
last_validation:
  status: not_run
updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

# Fixture with a blank-line-separated work item that has NO spec_path yet —
# the reproduced F2 placement-bug shape (D3).
write_blank_separated_item_state() {
  cat > "$1" <<'YAML'
project_status: active

current_focus:
  type: intake_change
  ref_id: CHANGE-0010
  primary_path: docs/issues/CHANGE-0010.md

active_work_items:
  - ref_id: CHANGE-0010
    status: in_progress
    phase: implementation
    primary_path: docs/issues/CHANGE-0010.md

implementation_strategy:
  selected: loop

last_validation:
  status: not_run

updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

test_026_clear_worktree_stale() {  # SPEC-0014 TEST-001 / Spec-AC-01
  log_info "Test: set-worktree --clear branch,path nulls stale fields; block-local diff; check-state clean (SPEC-0014 TEST-001)..."
  local s="$TEST_DIR/t26-state.yaml" before="$TEST_DIR/t26-before.yaml"
  write_state_fixture "$s"
  cp "$s" "$before"

  st "$s" "$TEST_DIR/t26.log" set-worktree --clear branch,path \
    || log_fail "set-worktree --clear branch,path must exit 0: $(cat "$TEST_DIR/t26.log")"
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}branch: null$' \
    || log_fail "worktree.branch must be cleared to null"
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}path: null$' \
    || log_fail "worktree.path must be cleared to null"
  # Locality: ONLY worktree + updated_at_utc changed.
  strip_block "$before" worktree > "$TEST_DIR/t26-b.txt"
  strip_block "$s" worktree > "$TEST_DIR/t26-a.txt"
  cmp -s "$TEST_DIR/t26-b.txt" "$TEST_DIR/t26-a.txt" \
    || log_fail "--clear leaked outside worktree + updated_at_utc: $(diff "$TEST_DIR/t26-b.txt" "$TEST_DIR/t26-a.txt" | qhead -5)"
  # Untouched siblings survive inside the block.
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}recommendation: recommended$' \
    || log_fail "unnamed worktree fields must survive the clear"
  ck "$s" "$TEST_DIR/t26-ck.log" || log_fail "check-state after --clear: $(cat "$TEST_DIR/t26-ck.log")"
  log_pass "Stale worktree.branch/path cleared to null, diff block-local, validator clean (SPEC-0014 TEST-001)"
}

test_027_clear_across_subcommands() {  # SPEC-0014 TEST-002 / Spec-AC-01
  log_info "Test: --clear across set-code-review/set-validation/set-focus; clear+set combo; --type none nulls spec_path (SPEC-0014 TEST-002)..."
  local s="$TEST_DIR/t27-state.yaml"
  write_state_fixture "$s"

  # Populate stale values first (the CHANGE-0007 leak shape).
  st "$s" "$TEST_DIR/t27-0.log" set-code-review --head-ref feat/stale-branch --report docs/ai/reviews/stale.md --notes "stale review notes" \
    || log_fail "populating stale review fields must exit 0: $(cat "$TEST_DIR/t27-0.log")"

  # set-code-review: scalar -> null, list -> [], free-text -> null.
  st "$s" "$TEST_DIR/t27-1.log" set-code-review --clear head_ref,report_paths,notes \
    || log_fail "set-code-review --clear must exit 0: $(cat "$TEST_DIR/t27-1.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}head_ref: null$' \
    || log_fail "code_review.head_ref must be null after clear"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}report_paths: \[\]$' \
    || log_fail "code_review.report_paths must be [] after clear (list semantics)"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}notes: null$' \
    || log_fail "code_review.notes must be null after clear"
  grep -qF "docs/ai/reviews/stale.md" "$s" && log_fail "stale report path must be gone after the list clear"
  ck "$s" "$TEST_DIR/t27-1c.log" || log_fail "check-state after review clear: $(cat "$TEST_DIR/t27-1c.log")"

  # list clear unlocks the replace workflow for the append-only --report flag.
  st "$s" "$TEST_DIR/t27-2.log" set-code-review --report docs/ai/reviews/fresh.md \
    || log_fail "re-append after list clear must exit 0: $(cat "$TEST_DIR/t27-2.log")"
  grep -qE '^    - docs/ai/reviews/fresh.md$' "$s" || log_fail "cleared list must accept a fresh append"

  # set-validation clear-only: no --status needed; run_at_utc NOT re-stamped.
  st "$s" "$TEST_DIR/t27-3.log" set-validation --clear evidence_paths,ref_id,notes \
    || log_fail "set-validation --clear (no --status) must exit 0: $(cat "$TEST_DIR/t27-3.log")"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}evidence_paths: \[\]$' \
    || log_fail "last_validation.evidence_paths must be [] after clear"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}ref_id: null$' \
    || log_fail "last_validation.ref_id must be null after clear"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}notes: null$' \
    || log_fail "last_validation.notes must be null after clear"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}run_at_utc: 2026-07-01T00:00:00Z$' \
    || log_fail "clear-only set-validation must NOT re-stamp run_at_utc (no validation ran)"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}status: not_run$' \
    || log_fail "clear-only set-validation must leave status untouched"
  ck "$s" "$TEST_DIR/t27-3c.log" || log_fail "check-state after validation clear: $(cat "$TEST_DIR/t27-3c.log")"

  # set-focus --clear spec_path (clear-only, no --type).
  st "$s" "$TEST_DIR/t27-4.log" set-focus --clear spec_path \
    || log_fail "set-focus --clear spec_path must exit 0: $(cat "$TEST_DIR/t27-4.log")"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}spec_path: null$' \
    || log_fail "current_focus.spec_path must be null after clear"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}type: intake_change$' \
    || log_fail "clear-only set-focus must not touch type"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}ref_id: CHANGE-0001$' \
    || log_fail "clear-only set-focus must not touch ref_id"
  ck "$s" "$TEST_DIR/t27-4c.log" || log_fail "check-state after focus clear: $(cat "$TEST_DIR/t27-4c.log")"

  # --clear combined with a DISJOINT set flag: both apply in one invocation.
  st "$s" "$TEST_DIR/t27-5.log" set-worktree --clear branch --base-ref develop \
    || log_fail "--clear combined with a disjoint set flag must exit 0: $(cat "$TEST_DIR/t27-5.log")"
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}branch: null$' \
    || log_fail "combined invocation must apply the clear"
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}base_ref: develop$' \
    || log_fail "combined invocation must apply the disjoint set flag"
  ck "$s" "$TEST_DIR/t27-5c.log" || log_fail "check-state after combined clear+set: $(cat "$TEST_DIR/t27-5c.log")"

  # Bonus normalization: set-focus --type none also nulls spec_path (D2).
  st "$s" "$TEST_DIR/t27-6.log" set-focus --type intake_change --ref CHANGE-0001 --path docs/issues/CHANGE-0001-fixture.md --spec-path docs/specs/SPEC-0001-fixture.md \
    || log_fail "re-setting spec_path must exit 0: $(cat "$TEST_DIR/t27-6.log")"
  st "$s" "$TEST_DIR/t27-7.log" set-focus --type none \
    || log_fail "set-focus --type none must exit 0: $(cat "$TEST_DIR/t27-7.log")"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}spec_path: null$' \
    || log_fail "set-focus --type none must null spec_path exactly as it nulls ref_id/primary_path"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}ref_id: null$' \
    || log_fail "set-focus --type none must still null ref_id"
  ck "$s" "$TEST_DIR/t27-7c.log" || log_fail "check-state after --type none: $(cat "$TEST_DIR/t27-7c.log")"
  log_pass "--clear semantics correct across subcommands; combo works; --type none nulls spec_path (SPEC-0014 TEST-002)"
}

test_028_clear_guard_bypass_refused() {  # SPEC-0014 TEST-003 / Spec-AC-02
  log_info "Test: --clear cannot bypass verdict/policy guards — refused exit 2 naming reset-block, zero writes (SPEC-0014 TEST-003)..."
  local s="$TEST_DIR/t28-state.yaml" ec
  write_state_fixture "$s" pass pass
  cp "$s" "$TEST_DIR/t28-snap.yaml"

  ec=0; st "$s" "$TEST_DIR/t28-1.log" set-validation --clear status || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-validation --clear status must be REFUSED exit 2 (got $ec): $(cat "$TEST_DIR/t28-1.log")"
  grep -qF "reset-block" "$TEST_DIR/t28-1.log" \
    || log_fail "refusal must name reset-block as the sanctioned path: $(cat "$TEST_DIR/t28-1.log")"
  cmp -s "$s" "$TEST_DIR/t28-snap.yaml" || log_fail "refused clear must not write"

  ec=0; st "$s" "$TEST_DIR/t28-2.log" set-code-review --clear status || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-code-review --clear status must be REFUSED exit 2 (got $ec): $(cat "$TEST_DIR/t28-2.log")"
  grep -qF "reset-block" "$TEST_DIR/t28-2.log" \
    || log_fail "review refusal must name reset-block: $(cat "$TEST_DIR/t28-2.log")"
  cmp -s "$s" "$TEST_DIR/t28-snap.yaml" || log_fail "refused review clear must not write"

  # Policy fields with closed-set reset values stay flag-only.
  ec=0; st "$s" "$TEST_DIR/t28-3.log" set-worktree --clear recommendation || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-worktree --clear recommendation must exit 2 (got $ec): $(cat "$TEST_DIR/t28-3.log")"
  ec=0; st "$s" "$TEST_DIR/t28-4.log" set-code-review --clear required || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-code-review --clear required must exit 2 (got $ec)"
  ec=0; st "$s" "$TEST_DIR/t28-5.log" set-validation --clear run_at_utc || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-validation --clear run_at_utc must exit 2 (self-stamped field, got $ec)"
  cmp -s "$s" "$TEST_DIR/t28-snap.yaml" || log_fail "no refused clear may write"

  # D6 guard semantics byte-untouched: reset-block on pass still refused sans --force.
  ec=0; st "$s" "$TEST_DIR/t28-6.log" reset-block last_validation || ec=$?
  [[ "$ec" == 2 ]] || log_fail "reset-block pass-guard must still refuse exit 2 after the --clear feature (got $ec)"
  log_pass "Guard ownership preserved: status/policy fields not clearable, reset-block named, D6 intact (SPEC-0014 TEST-003)"
}

test_029_clear_strict_validation() {  # SPEC-0014 TEST-004 / Spec-AC-03
  log_info "Test: unknown clear field / clear+set contradiction / empty list — exit 2, byte-identical file (SPEC-0014 TEST-004)..."
  local s="$TEST_DIR/t29-state.yaml" ec
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t29-snap.yaml"

  # Unknown field: names the offender AND the full valid clearable set (W5 shape).
  ec=0; st "$s" "$TEST_DIR/t29-1.log" set-worktree --clear bogus || ec=$?
  [[ "$ec" == 2 ]] || log_fail "unknown clear field must exit 2 (got $ec): $(cat "$TEST_DIR/t29-1.log")"
  grep -qF "bogus" "$TEST_DIR/t29-1.log" || log_fail "error must name the offending field: $(cat "$TEST_DIR/t29-1.log")"
  grep -qF "branch" "$TEST_DIR/t29-1.log" && grep -qF "inline_review_scope" "$TEST_DIR/t29-1.log" \
    || log_fail "error must list the valid clearable set: $(cat "$TEST_DIR/t29-1.log")"

  # A field from ANOTHER subcommand's whitelist is unknown here.
  ec=0; st "$s" "$TEST_DIR/t29-2.log" set-focus --clear evidence_paths || ec=$?
  [[ "$ec" == 2 ]] || log_fail "cross-subcommand clear field must exit 2 (got $ec)"

  # clear + set of the SAME field in one invocation: contradiction.
  ec=0; st "$s" "$TEST_DIR/t29-3.log" set-worktree --clear branch --branch feat/x || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--clear branch --branch x must exit 2 contradiction (got $ec): $(cat "$TEST_DIR/t29-3.log")"
  # ...including the non-1:1 flag-to-field mappings (report -> report_paths).
  ec=0; st "$s" "$TEST_DIR/t29-4.log" set-code-review --clear report_paths --report docs/ai/reviews/x.md || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--clear report_paths --report x must exit 2 contradiction (got $ec)"
  ec=0; st "$s" "$TEST_DIR/t29-5.log" set-validation --clear ref_id --ref CHANGE-0001 || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--clear ref_id --ref x must exit 2 contradiction (got $ec)"

  # Empty list: --clear without a value, and --clear "".
  ec=0; st "$s" "$TEST_DIR/t29-6.log" set-worktree --clear || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--clear without a value must exit 2 (got $ec)"
  ec=0; st "$s" "$TEST_DIR/t29-7.log" set-worktree --clear "" || ec=$?
  [[ "$ec" == 2 ]] || log_fail '--clear "" must exit 2 (got '"$ec"')'
  ec=0; st "$s" "$TEST_DIR/t29-8.log" set-worktree --clear ", ," || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--clear with only commas/whitespace must exit 2 (got $ec)"

  cmp -s "$s" "$TEST_DIR/t29-snap.yaml" || log_fail "every rejected --clear must leave the file byte-identical"
  log_pass "Strict clear-list validation: unknown/contradiction/empty all exit 2 with zero writes (SPEC-0014 TEST-004)"
}

test_030_clear_idempotent_and_missing() {  # SPEC-0014 TEST-005 / Spec-AC-04
  log_info "Test: clearing already-null/[] fields is an idempotent exit-0 no-op; missing whitelisted field created as null (SPEC-0014 TEST-005)..."
  local s="$TEST_DIR/t30-state.yaml"
  write_state_fixture "$s"   # head_ref already null, report_paths already [], inline_review_scope already null

  st "$s" "$TEST_DIR/t30-1.log" set-code-review --clear head_ref,report_paths \
    || log_fail "clearing already-null/[] fields must exit 0: $(cat "$TEST_DIR/t30-1.log")"
  local n
  n="$(sed -n '/^code_review:/,/^[a-z]/p' "$s" | grep -cE '^ {2}head_ref:' || true)"
  [[ "$n" == "1" ]] || log_fail "exactly one head_ref line after idempotent clear (got $n)"
  n="$(sed -n '/^code_review:/,/^[a-z]/p' "$s" | grep -cE '^ {2}report_paths:' || true)"
  [[ "$n" == "1" ]] || log_fail "exactly one report_paths line after idempotent clear (got $n)"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}report_paths: \[\]$' \
    || log_fail "already-[] list must stay a single [] line"

  # Second run: still exit 0, still single lines (stable under repetition).
  st "$s" "$TEST_DIR/t30-2.log" set-code-review --clear head_ref,report_paths \
    || log_fail "second idempotent clear must exit 0: $(cat "$TEST_DIR/t30-2.log")"
  grep -v '^updated_at_utc:' "$s" > "$TEST_DIR/t30-run1.txt"
  st "$s" "$TEST_DIR/t30-3.log" set-code-review --clear head_ref,report_paths \
    || log_fail "third idempotent clear must exit 0"
  grep -v '^updated_at_utc:' "$s" > "$TEST_DIR/t30-run2.txt"
  cmp -s "$TEST_DIR/t30-run1.txt" "$TEST_DIR/t30-run2.txt" \
    || log_fail "repeated clears must be byte-identical modulo updated_at_utc"
  ck "$s" "$TEST_DIR/t30-ck.log" || log_fail "check-state after idempotent clears: $(cat "$TEST_DIR/t30-ck.log")"

  # Already-null free-text field (`>-` in the fixture becomes null, then stays).
  st "$s" "$TEST_DIR/t30-4.log" set-worktree --clear rationale \
    || log_fail "clearing the >- rationale must exit 0: $(cat "$TEST_DIR/t30-4.log")"
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}rationale: null$' \
    || log_fail "worktree.rationale (>- scalar) must clear to a single null line"
  grep -qF "Fixture worktree rationale." "$s" && log_fail "the >- continuation lines must be removed by the clear"
  st "$s" "$TEST_DIR/t30-5.log" set-worktree --clear rationale \
    || log_fail "re-clearing the already-null rationale must exit 0"

  # A MISSING whitelisted field is created as `field: null` at end of block.
  local m="$TEST_DIR/t30-sparse.yaml"
  write_sparse_review_state "$m"
  grep -qE '^ {2}head_ref:' "$m" && log_fail "sparse fixture must not carry head_ref (fixture guard)"
  st "$m" "$TEST_DIR/t30-6.log" set-code-review --clear head_ref,notes \
    || log_fail "clearing missing fields must exit 0 (create-as-null): $(cat "$TEST_DIR/t30-6.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$m" | qgrep -qE '^ {2}head_ref: null$' \
    || log_fail "missing head_ref must be created as null"
  sed -n '/^code_review:/,/^[a-z]/p' "$m" | qgrep -qE '^ {2}notes: null$' \
    || log_fail "missing notes must be created as null"
  ck "$m" "$TEST_DIR/t30-6c.log" || log_fail "check-state after create-as-null: $(cat "$TEST_DIR/t30-6c.log")"
  log_pass "Idempotent clears exit 0 with single field lines; missing fields created as null (SPEC-0014 TEST-005)"
}

test_031_spec_path_placement() {  # SPEC-0014 TEST-006 / Spec-AC-05
  log_info "Test: set-phase --spec-path lands directly after primary_path INSIDE the item block; double-run byte-idempotent (SPEC-0014 TEST-006)..."
  local s="$TEST_DIR/t31-state.yaml"
  write_blank_separated_item_state "$s"

  st "$s" "$TEST_DIR/t31-1.log" set-phase --ref CHANGE-0010 --phase validation --spec-path docs/specs/SPEC-0010-fixture.md \
    || log_fail "set-phase --spec-path must exit 0: $(cat "$TEST_DIR/t31-1.log")"

  # Byte-level placement assertion: the whole file (modulo updated_at_utc) must
  # equal the expected shape — spec_path directly after primary_path, the blank
  # line still TRAILING the item (the pre-fix bug spliced spec_path after it).
  grep -v '^updated_at_utc:' "$s" > "$TEST_DIR/t31-actual.txt"
  cat > "$TEST_DIR/t31-expected.txt" <<'YAML'
project_status: active

current_focus:
  type: intake_change
  ref_id: CHANGE-0010
  primary_path: docs/issues/CHANGE-0010.md
  spec_path: docs/specs/SPEC-0010-fixture.md

active_work_items:
  - ref_id: CHANGE-0010
    status: in_progress
    phase: validation
    primary_path: docs/issues/CHANGE-0010.md
    spec_path: docs/specs/SPEC-0010-fixture.md

implementation_strategy:
  selected: loop

last_validation:
  status: not_run

YAML
  cmp -s "$TEST_DIR/t31-actual.txt" "$TEST_DIR/t31-expected.txt" \
    || log_fail "spec_path placement wrong (must sit directly after primary_path inside the item): $(diff "$TEST_DIR/t31-expected.txt" "$TEST_DIR/t31-actual.txt" | qhead -8)"
  ck "$s" "$TEST_DIR/t31-ck.log" || log_fail "check-state after placement: $(cat "$TEST_DIR/t31-ck.log")"

  # Double-run idempotence: byte-identical modulo updated_at_utc.
  st "$s" "$TEST_DIR/t31-2.log" set-phase --ref CHANGE-0010 --phase validation --spec-path docs/specs/SPEC-0010-fixture.md \
    || log_fail "second identical set-phase must exit 0: $(cat "$TEST_DIR/t31-2.log")"
  grep -v '^updated_at_utc:' "$s" > "$TEST_DIR/t31-actual2.txt"
  cmp -s "$TEST_DIR/t31-actual.txt" "$TEST_DIR/t31-actual2.txt" \
    || log_fail "double-run must be byte-identical modulo updated_at_utc: $(diff "$TEST_DIR/t31-actual.txt" "$TEST_DIR/t31-actual2.txt" | qhead -5)"
  ck "$s" "$TEST_DIR/t31-2c.log" || log_fail "check-state after double run: $(cat "$TEST_DIR/t31-2c.log")"
  log_pass "spec_path placed inside the item directly after primary_path; double-run stable (SPEC-0014 TEST-006)"
}

test_032_spec_path_fallback_and_upsert() {  # SPEC-0014 TEST-007 / Spec-AC-05
  log_info "Test: item WITHOUT primary_path gets fields at end of contiguous item lines; upsert order control (SPEC-0014 TEST-007)..."
  local s="$TEST_DIR/t32-state.yaml"
  cat > "$s" <<'YAML'
project_status: active

current_focus:
  type: intake_change
  ref_id: CHANGE-0011
  primary_path: docs/issues/CHANGE-0011.md

active_work_items:
  - ref_id: CHANGE-0011
    status: in_progress
    phase: implementation

implementation_strategy:
  selected: loop

last_validation:
  status: not_run

updated_at_utc: 2026-07-01T00:00:00Z
YAML

  # (a) fallback: no primary_path in the item -> spec_path at end of the
  # CONTIGUOUS item lines, never after the trailing blank.
  st "$s" "$TEST_DIR/t32-1.log" set-phase --ref CHANGE-0011 --phase validation --spec-path docs/specs/SPEC-0011-fixture.md \
    || log_fail "set-phase --spec-path on a primary_path-less item must exit 0: $(cat "$TEST_DIR/t32-1.log")"
  grep -v '^updated_at_utc:' "$s" > "$TEST_DIR/t32-actual.txt"
  cat > "$TEST_DIR/t32-expected.txt" <<'YAML'
project_status: active

current_focus:
  type: intake_change
  ref_id: CHANGE-0011
  primary_path: docs/issues/CHANGE-0011.md
  spec_path: docs/specs/SPEC-0011-fixture.md

active_work_items:
  - ref_id: CHANGE-0011
    status: in_progress
    phase: validation
    spec_path: docs/specs/SPEC-0011-fixture.md

implementation_strategy:
  selected: loop

last_validation:
  status: not_run

YAML
  cmp -s "$TEST_DIR/t32-actual.txt" "$TEST_DIR/t32-expected.txt" \
    || log_fail "fallback placement wrong (end of contiguous item lines): $(diff "$TEST_DIR/t32-expected.txt" "$TEST_DIR/t32-actual.txt" | qhead -8)"
  ck "$s" "$TEST_DIR/t32-1c.log" || log_fail "check-state after fallback placement: $(cat "$TEST_DIR/t32-1c.log")"

  # (b) creating primary_path later also lands INSIDE the item; spec_path then
  # updates in place (D3: primary_path never after a blank).
  st "$s" "$TEST_DIR/t32-2.log" set-phase --ref CHANGE-0011 --phase validation --path docs/issues/CHANGE-0011.md \
    || log_fail "set-phase --path must exit 0: $(cat "$TEST_DIR/t32-2.log")"
  sed -n '/^active_work_items:/,/^[a-z]/p' "$s" | sed -n '2,6p' > "$TEST_DIR/t32-item.txt"
  grep -qE '^ {4}primary_path: docs/issues/CHANGE-0011.md$' "$TEST_DIR/t32-item.txt" \
    || log_fail "created primary_path must sit inside the contiguous item lines: $(cat "$TEST_DIR/t32-item.txt")"
  ck "$s" "$TEST_DIR/t32-2c.log" || log_fail "check-state after primary_path creation: $(cat "$TEST_DIR/t32-2c.log")"

  # (c) upsert control: a NEW item keeps the ref_id/status/phase/primary_path/
  # spec_path emission order (unchanged behavior, asserted as a control).
  st "$s" "$TEST_DIR/t32-3.log" set-phase --ref ISSUE-0099 --phase planning --status planned --path docs/issues/ISSUE-0099.md --spec-path docs/specs/SPEC-0099.md \
    || log_fail "upsert set-phase must exit 0: $(cat "$TEST_DIR/t32-3.log")"
  awk '/^  - ref_id: ISSUE-0099$/{found=1} found && n<5 {print; n++}' "$s" > "$TEST_DIR/t32-upsert.txt"
  cat > "$TEST_DIR/t32-upsert-expected.txt" <<'YAML'
  - ref_id: ISSUE-0099
    status: planned
    phase: planning
    primary_path: docs/issues/ISSUE-0099.md
    spec_path: docs/specs/SPEC-0099.md
YAML
  cmp -s "$TEST_DIR/t32-upsert.txt" "$TEST_DIR/t32-upsert-expected.txt" \
    || log_fail "upsert field order must stay ref_id/status/phase/primary_path/spec_path: $(cat "$TEST_DIR/t32-upsert.txt")"
  ck "$s" "$TEST_DIR/t32-3c.log" || log_fail "check-state after upsert: $(cat "$TEST_DIR/t32-3c.log")"
  log_pass "Fallback + created-field placement inside contiguous item lines; upsert order preserved (SPEC-0014 TEST-007)"
}

test_033_spec0014_regression_backstop() {  # SPEC-0014 TEST-009 / Spec-AC-07
  log_info "Test: USER_GUIDE body-lint PASS (repo audit + index idempotence covered by TEST-019 in this same run) (SPEC-0014 TEST-009)..."
  local ec=0
  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --lint-body-file docs/USER_GUIDE.md > "$TEST_DIR/t33-lint.log" 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "docs-audit --lint-body-file docs/USER_GUIDE.md must exit 0 (got $ec): $(tail -10 "$TEST_DIR/t33-lint.log")"
  log_pass "USER_GUIDE body lint clean; suite-level regression anchors green (SPEC-0014 TEST-009)"
}

test_034_clear_prototype_names_refused() {  # SPEC-0014 TEST-010 / Spec-AC-03 (review-20260707T081303Z E1)
  log_info "Test: JS prototype-chain field names are NOT clearable — exit 2 naming the valid set, zero writes, all four subcommands (SPEC-0014 TEST-010)..."
  local s="$TEST_DIR/t34-state.yaml" ec f
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t34-snap.yaml"

  # The whole Object.prototype member family must be refused as unknown fields.
  for f in toString __proto__ constructor valueOf hasOwnProperty isPrototypeOf; do
    ec=0; st "$s" "$TEST_DIR/t34-w.log" set-worktree --clear "$f" || ec=$?
    [[ "$ec" == 2 ]] || log_fail "set-worktree --clear $f must exit 2 (got $ec): $(cat "$TEST_DIR/t34-w.log")"
    grep -qF "not clearable" "$TEST_DIR/t34-w.log" \
      || log_fail "refusal for $f must use the unknown-field message: $(cat "$TEST_DIR/t34-w.log")"
    grep -qF "branch" "$TEST_DIR/t34-w.log" && grep -qF "inline_review_scope" "$TEST_DIR/t34-w.log" \
      || log_fail "refusal for $f must name the valid clearable set: $(cat "$TEST_DIR/t34-w.log")"
  done

  # All four --clear subcommands share the whitelist helper: each must refuse.
  ec=0; st "$s" "$TEST_DIR/t34-r.log" set-code-review --clear toString || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-code-review --clear toString must exit 2 (got $ec): $(cat "$TEST_DIR/t34-r.log")"
  ec=0; st "$s" "$TEST_DIR/t34-v.log" set-validation --clear __proto__ || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-validation --clear __proto__ must exit 2 (got $ec): $(cat "$TEST_DIR/t34-v.log")"
  ec=0; st "$s" "$TEST_DIR/t34-f.log" set-focus --clear valueOf || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-focus --clear valueOf must exit 2 (got $ec): $(cat "$TEST_DIR/t34-f.log")"

  # A prototype name smuggled into an otherwise-valid comma list: refused pre-write.
  ec=0; st "$s" "$TEST_DIR/t34-m.log" set-worktree --clear branch,toString || ec=$?
  [[ "$ec" == 2 ]] || log_fail "set-worktree --clear branch,toString must exit 2 (got $ec): $(cat "$TEST_DIR/t34-m.log")"

  cmp -s "$s" "$TEST_DIR/t34-snap.yaml" \
    || log_fail "refused prototype-name clears must leave the file byte-identical: $(diff "$TEST_DIR/t34-snap.yaml" "$s" | qhead -5)"
  grep -qE '^ {2}(toString|__proto__|constructor|valueOf|hasOwnProperty|isPrototypeOf):' "$s" \
    && log_fail "no prototype-named junk key may be written into STATE"
  log_pass "Prototype-chain clear names refused exit 2 on all four subcommands, zero writes (SPEC-0014 TEST-010)"
}

test_035_clear_repeated_flag_accumulates() {  # SPEC-0014 TEST-011 / review-20260707T081303Z W1
  log_info "Test: repeated --clear flags accumulate (no silent last-wins drop); dedupe; contradiction still caught across occurrences (SPEC-0014 TEST-011)..."
  local s="$TEST_DIR/t35-state.yaml" ec n
  write_state_fixture "$s"

  # Two occurrences: BOTH instructions must apply (pre-fix: first silently dropped).
  st "$s" "$TEST_DIR/t35-1.log" set-worktree --clear branch --clear path \
    || log_fail "set-worktree --clear branch --clear path must exit 0: $(cat "$TEST_DIR/t35-1.log")"
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}branch: null$' \
    || log_fail "first --clear occurrence (branch) must not be dropped"
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}path: null$' \
    || log_fail "second --clear occurrence (path) must apply"
  sed -n '/^worktree:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}recommendation: recommended$' \
    || log_fail "unnamed worktree fields must survive the accumulated clear"
  ck "$s" "$TEST_DIR/t35-1c.log" || log_fail "check-state after accumulated clear: $(cat "$TEST_DIR/t35-1c.log")"

  # Repeat mixed with a comma-list: union of all occurrences.
  st "$s" "$TEST_DIR/t35-2.log" set-code-review --clear head_ref --clear report_paths,notes \
    || log_fail "mixed repeat + comma-list --clear must exit 0: $(cat "$TEST_DIR/t35-2.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}head_ref: null$' \
    || log_fail "head_ref from the first occurrence must be cleared"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}report_paths: \[\]$' \
    || log_fail "report_paths from the second occurrence must be cleared"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}notes: null$' \
    || log_fail "notes from the second occurrence must be cleared"

  # Same field twice across occurrences: dedupe, exactly one field line.
  st "$s" "$TEST_DIR/t35-3.log" set-worktree --clear base_ref --clear base_ref \
    || log_fail "duplicate field across --clear occurrences must exit 0 (dedupe): $(cat "$TEST_DIR/t35-3.log")"
  n="$(sed -n '/^worktree:/,/^[a-z]/p' "$s" | grep -cE '^ {2}base_ref:' || true)"
  [[ "$n" == "1" ]] || log_fail "exactly one base_ref line after deduped clear (got $n)"
  ck "$s" "$TEST_DIR/t35-3c.log" || log_fail "check-state after deduped clear: $(cat "$TEST_DIR/t35-3c.log")"

  # Strict validation still spans ALL occurrences: contradiction + unknown field.
  cp "$s" "$TEST_DIR/t35-snap.yaml"
  ec=0; st "$s" "$TEST_DIR/t35-4.log" set-worktree --clear branch --clear path --path /tmp/x || ec=$?
  [[ "$ec" == 2 ]] || log_fail "clear+set contradiction in a later occurrence must exit 2 (got $ec): $(cat "$TEST_DIR/t35-4.log")"
  ec=0; st "$s" "$TEST_DIR/t35-5.log" set-worktree --clear branch --clear bogus || ec=$?
  [[ "$ec" == 2 ]] || log_fail "unknown field in a later occurrence must exit 2 (got $ec): $(cat "$TEST_DIR/t35-5.log")"
  ec=0; st "$s" "$TEST_DIR/t35-6.log" set-worktree --clear branch --clear || ec=$?
  [[ "$ec" == 2 ]] || log_fail "valueless later --clear occurrence must exit 2 (got $ec): $(cat "$TEST_DIR/t35-6.log")"
  cmp -s "$s" "$TEST_DIR/t35-snap.yaml" \
    || log_fail "every refused repeated --clear must leave the file byte-identical"
  log_pass "Repeated --clear accumulates (union + dedupe); strict validation spans all occurrences (SPEC-0014 TEST-011)"
}

test_036_clear_blankline_folded_scalar() {  # SPEC-0014 TEST-012 / review-20260707T081303Z W2
  log_info "Test: clearing/overwriting a hand-edited >- field containing a BLANK line replaces the whole scalar — no orphaned continuation (SPEC-0014 TEST-012)..."
  local s="$TEST_DIR/t36-state.yaml" n
  write_state_fixture "$s"
  # Hand-edit code_review.notes into a two-paragraph folded scalar (blank line
  # inside the block scalar — legal YAML, never produced by this engine).
  awk '{
    if ($0 == "  notes: null") {
      print "  notes: >-";
      print "    para one line";
      print "";
      print "    para two line";
    } else print
  }' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
  grep -qF "para two line" "$s" || log_fail "fixture guard: blank-line folded notes not installed"
  ck "$s" "$TEST_DIR/t36-0c.log" || log_fail "fixture control: hand-edited state must be valid pre-clear: $(cat "$TEST_DIR/t36-0c.log")"

  # --clear must remove the WHOLE scalar span including the post-blank paragraph.
  st "$s" "$TEST_DIR/t36-1.log" set-code-review --clear notes \
    || log_fail "set-code-review --clear notes must exit 0: $(cat "$TEST_DIR/t36-1.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}notes: null$' \
    || log_fail "code_review.notes must be a single null line after clear"
  grep -qF "para one line" "$s" && log_fail "pre-blank continuation must be removed by the clear"
  grep -qF "para two line" "$s" && log_fail "post-blank continuation must NOT be orphaned by the clear"
  ck "$s" "$TEST_DIR/t36-1c.log" || log_fail "check-state after blank-line-scalar clear: $(cat "$TEST_DIR/t36-1c.log")"
  # YAML-parser ground truth (PyYAML when available): notes must be real null,
  # not the junk 'null\npara two line' string the orphaned span used to produce.
  if command -v python3 >/dev/null 2>&1 && python3 -c "import yaml" >/dev/null 2>&1; then
    python3 -c '
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
v = d["code_review"]["notes"]
assert v is None, "expected notes == null, got %r" % (v,)
' "$s" || log_fail "PyYAML ground truth: code_review.notes must parse as null after clear"
    log_info "PyYAML ground truth confirmed notes == null"
  else
    log_info "PyYAML unavailable — byte-level orphan assertions stand alone"
  fi

  # Same helper class via setField OVERWRITE (--notes): whole span replaced too.
  local o="$TEST_DIR/t36-over.yaml"
  write_state_fixture "$o"
  awk '{
    if ($0 == "  notes: null") {
      print "  notes: >-";
      print "    para one line";
      print "";
      print "    para two line";
    } else print
  }' "$o" > "$o.tmp" && mv "$o.tmp" "$o"
  st "$o" "$TEST_DIR/t36-2.log" set-code-review --notes "fresh notes" \
    || log_fail "set-code-review --notes over a blank-line scalar must exit 0: $(cat "$TEST_DIR/t36-2.log")"
  grep -qF "para two line" "$o" && log_fail "overwrite must not orphan the post-blank continuation"
  sed -n '/^code_review:/,/^[a-z]/p' "$o" | qgrep -qE '^ {4}fresh notes$' \
    || log_fail "overwrite must install the fresh >- content"
  n="$(sed -n '/^code_review:/,/^[a-z]/p' "$o" | grep -cE '^ {2}notes:' || true)"
  [[ "$n" == "1" ]] || log_fail "exactly one notes line after overwrite (got $n)"
  ck "$o" "$TEST_DIR/t36-2c.log" || log_fail "check-state after blank-line-scalar overwrite: $(cat "$TEST_DIR/t36-2c.log")"
  log_pass "Blank-line block scalars cleared/overwritten as one span; parser-true null; no orphans (SPEC-0014 TEST-012)"
}

# --- CHANGE-0012 / spec-slug-refs-across-tooling: slug refs in refFlag --------
# SPEC D1: refFlag accepts EITHER the display shape ^[A-Z]+-\d+$ (REF_RE,
# unchanged) OR the slug shape ^(?=[a-z0-9-]{3,53}$)[a-z0-9]+(?:-[a-z0-9]+)*$
# (SLUG_RE, aligned with SPEC-0015 deriveSlug + optional -xxxx suffix). The two
# shapes are disjoint (case); anything else exits 2 pre-write naming BOTH.

test_037_slug_set_focus() {  # CHANGE-0012 TEST-001 / Spec-AC-01
  log_info "Test: set-focus accepts a slug ref; ref_id written verbatim; check-state clean (CHANGE-0012 TEST-001)..."
  local s="$TEST_DIR/t37-state.yaml"
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t37.log" set-focus --type intake_change --ref slug-refs-across-tooling \
    --path docs/issues/CHANGE-DRAFT-slug-refs-across-tooling.md \
    || log_fail "set-focus with a slug ref must exit 0 (RED today: exit 2): $(cat "$TEST_DIR/t37.log")"
  grep -qE '^  ref_id: slug-refs-across-tooling$' "$s" \
    || log_fail "current_focus.ref_id must carry the slug VERBATIM (unquoted plain scalar)"
  ck "$s" "$TEST_DIR/t37-ck.log" || log_fail "check-state after slug set-focus: $(cat "$TEST_DIR/t37-ck.log")"
  log_pass "set-focus accepts a slug ref verbatim; check-state clean (CHANGE-0012 TEST-001)"
}

test_038_slug_set_phase() {  # CHANGE-0012 TEST-002 / Spec-AC-01
  log_info "Test: set-phase upserts a slug-keyed work item; DRAFT spec-path accepted (CHANGE-0012 TEST-002)..."
  local s="$TEST_DIR/t38-state.yaml"
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t38.log" set-phase --ref slug-refs-across-tooling --phase planning --status in_progress \
    --spec-path docs/specs/SPEC-DRAFT-slug-refs-across-tooling.md \
    || log_fail "set-phase with a slug ref must exit 0 (RED today: exit 2): $(cat "$TEST_DIR/t38.log")"
  grep -qE '^  - ref_id: slug-refs-across-tooling$' "$s" \
    || log_fail "active_work_items must carry the upserted slug-keyed item"
  grep -qE '^    spec_path: docs/specs/SPEC-DRAFT-slug-refs-across-tooling.md$' "$s" \
    || log_fail "the DRAFT spec_path must be written (it is a path, not a ref)"
  ck "$s" "$TEST_DIR/t38-ck.log" || log_fail "check-state after slug set-phase: $(cat "$TEST_DIR/t38-ck.log")"
  # Second call UPDATES the same item in place (no duplicate slug item).
  st "$s" "$TEST_DIR/t38b.log" set-phase --ref slug-refs-across-tooling --phase implementation \
    || log_fail "slug set-phase update must exit 0: $(cat "$TEST_DIR/t38b.log")"
  local n
  n="$(grep -cE '^  - ref_id: slug-refs-across-tooling$' "$s" || true)"
  [[ "$n" == "1" ]] || log_fail "slug item must be updated in place, not duplicated (got $n items)"
  grep -qE '^    phase: implementation$' "$s" || log_fail "slug item phase must update to implementation"
  log_pass "set-phase upserts/updates the slug-keyed work item with DRAFT spec_path (CHANGE-0012 TEST-002)"
}

test_039_slug_append_run_checkstate() {  # CHANGE-0012 TEST-003 / Spec-AC-01 (integration, Seam 1)
  log_info "Test: append-run auto-inits metrics.work_items.<slug> and the REAL check-state passes (CHANGE-0012 TEST-003)..."
  local s="$TEST_DIR/t39-state.yaml"
  write_state_fixture "$s"
  capture_now
  st "$s" "$TEST_DIR/t39.log" append-run --ref slug-refs-across-tooling --role "TDD Implementation" \
    --model claude-test --started "$NOW_UTC" --tdd-tests 3 \
    || log_fail "append-run with a slug ref must exit 0 (RED today: exit 2): $(cat "$TEST_DIR/t39.log")"
  grep -qE '^    slug-refs-across-tooling:$' "$s" \
    || log_fail "metrics.work_items.<slug> entry must be auto-initialized"
  ck "$s" "$TEST_DIR/t39-ck.log" \
    || log_fail "REAL check-state must exit 0 on the slug-keyed STATE (Seam 1): $(cat "$TEST_DIR/t39-ck.log")"
  # Second append lands INSIDE the same slug entry (no duplicate key).
  st "$s" "$TEST_DIR/t39b.log" append-run --ref slug-refs-across-tooling --role Validation \
    --model claude-test --started "$NOW_UTC" --verdict none \
    || log_fail "second slug append-run must exit 0: $(cat "$TEST_DIR/t39b.log")"
  local n
  n="$(grep -cE '^    slug-refs-across-tooling:$' "$s" || true)"
  [[ "$n" == "1" ]] || log_fail "exactly one metrics.work_items slug key after two appends (got $n)"
  ck "$s" "$TEST_DIR/t39b-ck.log" || log_fail "check-state after second slug append-run: $(cat "$TEST_DIR/t39b-ck.log")"
  # Init-less STATE: the slug path must scaffold metrics itself too.
  local m="$TEST_DIR/t39-min.yaml"
  write_minimal_state "$m"
  st "$m" "$TEST_DIR/t39m.log" append-run --ref slug-refs-across-tooling --role Planning \
    --model claude-test --started "$NOW_UTC" \
    || log_fail "init-less slug append-run must exit 0: $(cat "$TEST_DIR/t39m.log")"
  ck "$m" "$TEST_DIR/t39m-ck.log" || log_fail "check-state after init-less slug append-run: $(cat "$TEST_DIR/t39m-ck.log")"
  log_pass "append-run auto-inits + appends under the slug key; real check-state clean (CHANGE-0012 TEST-003)"
}

test_040_ref_shape_validation() {  # CHANGE-0012 TEST-004 / Spec-AC-03
  log_info "Test: refs matching NEITHER shape exit 2 pre-write naming both shapes; boundary slugs accepted (CHANGE-0012 TEST-004)..."
  local s="$TEST_DIR/t40-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t40-snapshot.yaml"
  capture_now
  local slug53 slug54 ec bad
  slug53="$(printf 'a%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48)-b234"
  slug54="a${slug53}"
  [[ "${#slug53}" == 53 && "${#slug54}" == 54 ]] || log_fail "fixture guard: slug53/54 lengths wrong (${#slug53}/${#slug54})"

  # Invalid under BOTH shapes: exit 2, byte-identical, message names both shapes.
  for bad in "Mixed-Case" "has space" "$slug54" "-lead" "trail-" "a--b" "ab" ""; do
    ec=0; st "$s" "$TEST_DIR/t40-case.log" set-focus --type intake_change --ref "$bad" --path docs/x.md || ec=$?
    [[ "$ec" == 2 ]] || log_fail "set-focus --ref '$bad' must exit 2 (got $ec): $(cat "$TEST_DIR/t40-case.log")"
    grep -qF '[A-Z]+-\d+' "$TEST_DIR/t40-case.log" \
      || log_fail "usage message for '$bad' must name the display shape: $(cat "$TEST_DIR/t40-case.log")"
    grep -qF '[a-z0-9-]{3,53}' "$TEST_DIR/t40-case.log" \
      || log_fail "usage message for '$bad' must name the slug shape: $(cat "$TEST_DIR/t40-case.log")"
    ec=0; st "$s" "$TEST_DIR/t40-case.log" set-phase --ref "$bad" --phase planning || ec=$?
    [[ "$ec" == 2 ]] || log_fail "set-phase --ref '$bad' must exit 2 (got $ec)"
    ec=0; st "$s" "$TEST_DIR/t40-case.log" append-run --ref "$bad" --role Planning --model m --started "$NOW_UTC" || ec=$?
    [[ "$ec" == 2 ]] || log_fail "append-run --ref '$bad' must exit 2 (got $ec)"
    cmp -s "$s" "$TEST_DIR/t40-snapshot.yaml" \
      || log_fail "STATE must stay byte-identical after rejected ref '$bad'"
  done

  # Boundary accepts (negative controls for the reject set): 53-char slug with
  # -xxxx suffix, minimum 3-char slug, pure-digit slug (never collides: lowercase).
  for good in "$slug53" "abc" "2026-07"; do
    st "$s" "$TEST_DIR/t40-good.log" set-phase --ref "$good" --phase planning --status planned \
      || log_fail "set-phase --ref '$good' must exit 0 (valid slug): $(cat "$TEST_DIR/t40-good.log")"
  done
  ck "$s" "$TEST_DIR/t40-ck.log" || log_fail "check-state after boundary slugs: $(cat "$TEST_DIR/t40-ck.log")"

  # Review W1 (CHANGE-0012): bare YAML-keyword slugs would be re-typed by YAML
  # parsers when written unquoted (ref_id: null -> None) — refuse them exit 2,
  # byte-identical. Longer slugs CONTAINING a keyword stay valid.
  cp "$TEST_DIR/t40-snapshot.yaml" "$s"
  local kw
  for kw in null true false yes off; do
    ec=0; st "$s" "$TEST_DIR/t40-kw.log" set-focus --type intake_change --ref "$kw" --path docs/x.md || ec=$?
    [[ "$ec" == 2 ]] || log_fail "set-focus --ref '$kw' (YAML keyword) must exit 2 (got $ec)"
    grep -qi 'YAML keyword' "$TEST_DIR/t40-kw.log" \
      || log_fail "rejection for '$kw' must explain the YAML-keyword hazard: $(cat "$TEST_DIR/t40-kw.log")"
    cmp -s "$s" "$TEST_DIR/t40-snapshot.yaml" \
      || log_fail "STATE must stay byte-identical after rejected YAML-keyword ref '$kw'"
  done
  st "$s" "$TEST_DIR/t40-kw-good.log" set-phase --ref null-handling-fix --phase planning --status planned \
    || log_fail "slug CONTAINING a keyword (null-handling-fix) must stay valid: $(cat "$TEST_DIR/t40-kw-good.log")"

  log_pass "Neither-shape refs refused exit 2 naming both shapes, zero writes; boundary slugs accepted; YAML-keyword slugs refused (CHANGE-0012 TEST-004 + review W1)"
}

test_041_display_ref_regression() {  # CHANGE-0012 TEST-005 / Spec-AC-04
  log_info "Test: TYPE-000N display refs still accepted on all three subcommands (REF_RE untouched) (CHANGE-0012 TEST-005)..."
  local s="$TEST_DIR/t41-state.yaml"
  write_state_fixture "$s"
  capture_now
  st "$s" "$TEST_DIR/t41a.log" set-focus --type intake_change --ref CHANGE-0012 --path docs/issues/CHANGE-0012.md \
    || log_fail "set-focus with a display ref must stay exit 0: $(cat "$TEST_DIR/t41a.log")"
  grep -qE '^  ref_id: CHANGE-0012$' "$s" || log_fail "display ref_id must be written verbatim"
  st "$s" "$TEST_DIR/t41b.log" set-phase --ref CHANGE-0012 --phase implementation --status in_progress \
    || log_fail "set-phase with a display ref must stay exit 0: $(cat "$TEST_DIR/t41b.log")"
  st "$s" "$TEST_DIR/t41c.log" append-run --ref CHANGE-0012 --role Implementation --model claude-test --started "$NOW_UTC" \
    || log_fail "append-run with a display ref must stay exit 0: $(cat "$TEST_DIR/t41c.log")"
  ck "$s" "$TEST_DIR/t41-ck.log" || log_fail "check-state after display-ref trio: $(cat "$TEST_DIR/t41-ck.log")"
  log_pass "Display refs behave byte-identically on all three subcommands (CHANGE-0012 TEST-005)"
}

# --- CHANGE-0010 / spec-model-tiering-with-teeth ------------------------------
# test_042..046 = spec-local TEST-001..005 (set-validation --model independence
# check, D2/D3); test_047 = TEST-007 (append-run token warning, D5); test_048 =
# TEST-008 (MODEL dispatch wiring, D1); test_049 = TEST-009 (wrapper model:
# frontmatter, D6); test_050 = TEST-010 (METRICS_FLUSH wiring, D5); test_051 =
# TEST-011 (regression: real-repo audit; full-suite exit 0 is main() itself).
# TEST-006 (pricing lookup_rules) lives in tests/skills/test-aai-pricing.sh.

# Isolated fixture dir: state.mjs resolves the independence config as
# dirname(statePath)/docs-audit.yaml, so a per-test subdir gives config
# isolation for free (SPEC D3).
setup_independence_dir() {  # $1 = subdir name; echoes the dir path
  local d="$TEST_DIR/$1"
  mkdir -p "$d"
  write_state_fixture "$d/STATE.yaml"
  echo "$d"
}

# Sibling guard-policy file carrying close_gate/doc_number_guard AND
# independence together (Seam C: coexistence with the existing dials).
write_enforce_config() {  # $1 = dir
  cat > "$1/docs-audit.yaml" <<'YAML'
# fixture guard-policy file (Seam C: independence coexists with prior dials)
legacy_until_date: 2026-06-12
close_gate: report-only
doc_number_guard: report-only
independence: enforce
YAML
}

test_042_independence_warn_default() {  # CHANGE-0010 TEST-001 / Spec-AC-02
  log_info "Test: same-model verdict warns under report-only default but still writes (CHANGE-0010 TEST-001)..."
  local d s
  d="$(setup_independence_dir t42)"; s="$d/STATE.yaml"
  capture_now
  # Seam A: the implementer run is recorded by actually running append-run.
  st "$s" "$d/ar.log" append-run --ref CHANGE-0001 --role Implementation --model claude-fable-5 --started "$NOW_UTC" \
    || log_fail "fixture append-run must exit 0: $(cat "$d/ar.log")"
  st "$s" "$d/sv.log" set-validation --status pass --ref CHANGE-0001 --model claude-fable-5 \
    || log_fail "report-only violation must still exit 0 (RED today: unknown flag exit 2): $(cat "$d/sv.log")"
  grep -q 'WARNING independence violation' "$d/sv.log" \
    || log_fail "stderr must carry the WARNING independence violation line: $(cat "$d/sv.log")"
  grep -q 'validator model "claude-fable-5"' "$d/sv.log" \
    || log_fail "warning must name the validator model: $(cat "$d/sv.log")"
  grep -q 'implementer model "claude-fable-5"' "$d/sv.log" \
    || log_fail "warning must name the implementer model: $(cat "$d/sv.log")"
  grep -qE '^  status: pass$' "$s" || log_fail "verdict must still be written under report-only"
  ck "$s" "$d/ck.log" || log_fail "check-state after warned write: $(cat "$d/ck.log")"
  log_pass "Same-model verdict: WARNING on stderr, write proceeds, exit 0 (CHANGE-0010 TEST-001)"
}

test_043_independence_enforce_refusal() {  # CHANGE-0010 TEST-002 / Spec-AC-02
  log_info "Test: independence: enforce refuses the write (exit 1, byte-identical STATE) (CHANGE-0010 TEST-002)..."
  local d s ec
  d="$(setup_independence_dir t43)"; s="$d/STATE.yaml"
  capture_now
  st "$s" "$d/ar.log" append-run --ref CHANGE-0001 --role Implementation --model claude-fable-5 --started "$NOW_UTC" \
    || log_fail "fixture append-run must exit 0: $(cat "$d/ar.log")"
  write_enforce_config "$d"
  cp "$s" "$d/snapshot.yaml"
  ec=0; st "$s" "$d/sv.log" set-validation --status pass --ref CHANGE-0001 --model claude-fable-5 || ec=$?
  [[ "$ec" == 1 ]] || log_fail "enforce violation must exit 1 (got $ec): $(cat "$d/sv.log")"
  grep -q 'validator model "claude-fable-5"' "$d/sv.log" \
    || log_fail "refusal must name the validator model: $(cat "$d/sv.log")"
  grep -q 'implementer model "claude-fable-5"' "$d/sv.log" \
    || log_fail "refusal must name the implementer model: $(cat "$d/sv.log")"
  grep -q 'independence' "$d/sv.log" \
    || log_fail "refusal must name the independence config key: $(cat "$d/sv.log")"
  cmp -s "$s" "$d/snapshot.yaml" \
    || log_fail "STATE must stay byte-identical after the enforce refusal (no write)"

  # Review W1 (CHANGE-0010): a present-but-INVALID independence value must fall
  # open to report-only (write proceeds, exit 0) but must SAY SO on stderr.
  printf 'independence: enforced\n' > "$d/docs-audit.yaml"
  ec=0; st "$s" "$d/sv-typo.log" set-validation --status pass --ref CHANGE-0001 --model claude-fable-5 || ec=$?
  [[ "$ec" == 0 ]] || log_fail "invalid config value must fail open (exit 0, got $ec): $(cat "$d/sv-typo.log")"
  grep -q 'WARNING independence value "enforced"' "$d/sv-typo.log" \
    || log_fail "invalid config value must emit a stderr notice (review W1): $(cat "$d/sv-typo.log")"

  log_pass "Enforce violation: exit 1, both models + config key named, zero write; invalid value fails open WITH notice (CHANGE-0010 TEST-002 + review W1)"
}

test_044_independence_different_models() {  # CHANGE-0010 TEST-003 / Spec-AC-02
  log_info "Test: different-weights validator passes silently even under enforce (CHANGE-0010 TEST-003)..."
  local d s
  d="$(setup_independence_dir t44)"; s="$d/STATE.yaml"
  capture_now
  st "$s" "$d/ar.log" append-run --ref CHANGE-0001 --role Implementation --model claude-fable-5 --started "$NOW_UTC" \
    || log_fail "fixture append-run must exit 0: $(cat "$d/ar.log")"
  write_enforce_config "$d"
  st "$s" "$d/sv.log" set-validation --status pass --ref CHANGE-0001 --model claude-sonnet-5 \
    || log_fail "different validator model must exit 0 under enforce: $(cat "$d/sv.log")"
  grep -q 'violation' "$d/sv.log" && log_fail "no violation text expected for independent models: $(cat "$d/sv.log")"
  grep -q 'WARNING' "$d/sv.log" && log_fail "no WARNING expected for independent models: $(cat "$d/sv.log")"
  grep -qE '^  status: pass$' "$s" || log_fail "verdict must be written for the independent validator"
  ck "$s" "$d/ck.log" || log_fail "check-state after independent write: $(cat "$d/ck.log")"
  log_pass "Different weights = independent: silent pass, verdict written (CHANGE-0010 TEST-003)"
}

test_045_independence_suffix_and_case() {  # CHANGE-0010 TEST-004 / Spec-AC-02
  log_info "Test: [1m]-suffixed implementer equals its base id; comparison is case-insensitive (CHANGE-0010 TEST-004)..."
  local d s ec
  d="$(setup_independence_dir t45)"; s="$d/STATE.yaml"
  capture_now
  # Multi-run fixture: an EARLIER Implementation run with a different model —
  # the scan must use the LAST Implementation-role run.
  st "$s" "$d/ar0.log" append-run --ref CHANGE-0001 --role Implementation --model claude-sonnet-5 --started "$NOW_UTC" \
    || log_fail "fixture append-run (earlier impl) must exit 0: $(cat "$d/ar0.log")"
  st "$s" "$d/ar1.log" append-run --ref CHANGE-0001 --role "TDD Implementation" --model 'claude-opus-4-8[1m]' --started "$NOW_UTC" \
    || log_fail "fixture append-run (bracket suffix) must exit 0: $(cat "$d/ar1.log")"
  # Default (report-only): warn + write + exit 0.
  st "$s" "$d/sv1.log" set-validation --status fail --ref CHANGE-0001 --model claude-opus-4-8 \
    || log_fail "suffix-equal violation must exit 0 under default: $(cat "$d/sv1.log")"
  grep -q 'WARNING independence violation' "$d/sv1.log" \
    || log_fail "[1m] suffix must normalize EQUAL to the base id (last impl run wins): $(cat "$d/sv1.log")"
  # Case variant is still the same weights.
  st "$s" "$d/sv2.log" set-validation --status fail --ref CHANGE-0001 --model 'Claude-Opus-4-8' \
    || log_fail "case-variant violation must exit 0 under default: $(cat "$d/sv2.log")"
  grep -q 'WARNING independence violation' "$d/sv2.log" \
    || log_fail "comparison must be case-insensitive: $(cat "$d/sv2.log")"
  # Under enforce: exit 1, no write.
  write_enforce_config "$d"
  cp "$s" "$d/snapshot.yaml"
  ec=0; st "$s" "$d/sv3.log" set-validation --status pass --ref CHANGE-0001 --model claude-opus-4-8 || ec=$?
  [[ "$ec" == 1 ]] || log_fail "suffix-equal violation must exit 1 under enforce (got $ec): $(cat "$d/sv3.log")"
  cmp -s "$s" "$d/snapshot.yaml" || log_fail "STATE must stay byte-identical after enforce refusal"
  log_pass "Bracket suffix + case normalize EQUAL; warn by default, refuse under enforce (CHANGE-0010 TEST-004)"
}

test_046_independence_safe_skips() {  # CHANGE-0010 TEST-005 / Spec-AC-02
  log_info "Test: safe skips never block honest work (CHANGE-0010 TEST-005)..."
  local d s
  d="$(setup_independence_dir t46)"; s="$d/STATE.yaml"
  # (a) verdict + --model but the ref has NO Implementation-role run (fixture
  # only carries a Planning run for CHANGE-0001).
  st "$s" "$d/a.log" set-validation --status pass --ref CHANGE-0001 --model claude-x \
    || log_fail "(a) no-implementer-run skip must exit 0: $(cat "$d/a.log")"
  grep -q 'independence not checked' "$d/a.log" \
    || log_fail "(a) must print the stderr info line: $(cat "$d/a.log")"
  grep -q 'violation' "$d/a.log" && log_fail "(a) must not report a violation: $(cat "$d/a.log")"
  grep -qE '^  status: pass$' "$s" || log_fail "(a) verdict must be written"
  # (b) verdict WITHOUT --model (backward compatible).
  st "$s" "$d/b.log" set-validation --status fail --ref CHANGE-0001 \
    || log_fail "(b) verdict without --model must exit 0: $(cat "$d/b.log")"
  grep -q 'independence not checked' "$d/b.log" \
    || log_fail "(b) must print the stderr info line: $(cat "$d/b.log")"
  # (b2) unresolvable ref via the last_validation.ref_id default (fixture
  # scalar CHANGE-0001/SPEC-0001 is not a work_items key) — reset ref_id first.
  local d2 s2
  d2="$(setup_independence_dir t46b)"; s2="$d2/STATE.yaml"
  st "$s2" "$d2/b2.log" set-validation --status pass --model claude-x \
    || log_fail "(b2) unresolvable default ref must exit 0: $(cat "$d2/b2.log")"
  grep -q 'independence not checked' "$d2/b2.log" \
    || log_fail "(b2) must print the stderr info line: $(cat "$d2/b2.log")"
  # (c) --status not_run --model X never triggers the check.
  st "$s" "$d/c.log" set-validation --status not_run --model claude-x \
    || log_fail "(c) not_run must exit 0: $(cat "$d/c.log")"
  grep -q 'independence' "$d/c.log" && log_fail "(c) not_run must not touch the independence check: $(cat "$d/c.log")"
  # (d) clear-only invocation never triggers the check.
  st "$s" "$d/dd.log" set-validation --clear notes --model claude-x \
    || log_fail "(d) clear-only must exit 0: $(cat "$d/dd.log")"
  grep -q 'independence' "$d/dd.log" && log_fail "(d) clear-only must not touch the independence check: $(cat "$d/dd.log")"
  # (e) degenerate inline `agent_runs: []` — skip, never crash.
  cat > "$d/STATE2.yaml" <<'YAML'
project_status: active
last_validation:
  status: not_run
metrics:
  work_items:
    CHANGE-0002:
      human_time_minutes:
        intake: null
        reviews: null
      agent_runs: []
updated_at_utc: 2026-07-01T00:00:00Z
YAML
  st "$d/STATE2.yaml" "$d/e.log" set-validation --status pass --ref CHANGE-0002 --model claude-x \
    || log_fail "(e) inline empty agent_runs must skip safely exit 0: $(cat "$d/e.log")"
  grep -q 'independence not checked' "$d/e.log" \
    || log_fail "(e) must print the stderr info line: $(cat "$d/e.log")"
  ck "$s" "$d/ck.log" || log_fail "check-state after skip-path writes: $(cat "$d/ck.log")"
  log_pass "Safe skips (no impl run / no --model / bad ref / not_run / clear-only / empty runs) all exit 0 (CHANGE-0010 TEST-005)"
}

test_047_append_run_token_warning() {  # CHANGE-0010 TEST-007 / Spec-AC-04
  log_info "Test: append-run persists integer tokens; omitting them warns ONCE on stderr, exit 0 (CHANGE-0010 TEST-007)..."
  local s="$TEST_DIR/t47-state.yaml" n
  write_state_fixture "$s"
  capture_now
  # Tokens provided: persisted as integers, NO warning.
  st "$s" "$TEST_DIR/t47a.log" append-run --ref CHANGE-0001 --role Implementation --model claude-test \
    --started "$NOW_UTC" --tokens-in 1200 --tokens-out 340 \
    || log_fail "append-run with tokens must exit 0: $(cat "$TEST_DIR/t47a.log")"
  grep -qE '^ {10}tokens_in: 1200$' "$s" || log_fail "tokens_in must persist as integer 1200"
  grep -qE '^ {10}tokens_out: 340$' "$s" || log_fail "tokens_out must persist as integer 340"
  grep -q 'WARNING tokens_in/tokens_out null' "$TEST_DIR/t47a.log" \
    && log_fail "no token warning expected when both tokens are supplied: $(cat "$TEST_DIR/t47a.log")"
  # Tokens omitted: exit 0 AND exactly ONE stderr warning line.
  st "$s" "$TEST_DIR/t47b.log" append-run --ref CHANGE-0001 --role Validation --model claude-test --started "$NOW_UTC" --verdict none \
    || log_fail "append-run without tokens must still exit 0 (warn, never block): $(cat "$TEST_DIR/t47b.log")"
  n="$(grep -c 'WARNING tokens_in/tokens_out null' "$TEST_DIR/t47b.log" || true)"
  [[ "$n" == "1" ]] || log_fail "exactly ONE token warning line expected (got $n): $(cat "$TEST_DIR/t47b.log")"
  grep -q 'role=Validation' "$TEST_DIR/t47b.log" || log_fail "warning must name the role: $(cat "$TEST_DIR/t47b.log")"
  # Partial supply (only --tokens-in) still warns.
  st "$s" "$TEST_DIR/t47c.log" append-run --ref CHANGE-0001 --role Planning --model claude-test \
    --started "$NOW_UTC" --tokens-in 10 \
    || log_fail "partial-token append-run must exit 0: $(cat "$TEST_DIR/t47c.log")"
  grep -q 'WARNING tokens_in/tokens_out null' "$TEST_DIR/t47c.log" \
    || log_fail "partial token supply must still warn: $(cat "$TEST_DIR/t47c.log")"
  ck "$s" "$TEST_DIR/t47-ck.log" || log_fail "check-state after token appends: $(cat "$TEST_DIR/t47-ck.log")"
  log_pass "Integer tokens persisted; omission warns once and exits 0 (CHANGE-0010 TEST-007)"
}

test_048_model_dispatch_wiring() {  # CHANGE-0010 TEST-008 / Spec-AC-01
  log_info "Test: MODEL is a documented required dispatch field (grep wiring) (CHANGE-0010 TEST-008)..."
  grep -qE '^\| .MODEL. \|' "$PROJECT_ROOT/.aai/SUBAGENT_PROTOCOL.md" \
    || log_fail "SUBAGENT_PROTOCOL.md contract table must carry a MODEL row"
  grep -q '^MODEL SELECTION' "$PROJECT_ROOT/.aai/ORCHESTRATION.prompt.md" \
    || log_fail "ORCHESTRATION.prompt.md must keep its MODEL SELECTION section"
  grep -q '^MODEL SELECTION' "$PROJECT_ROOT/.aai/ORCHESTRATION_PARALLEL.prompt.md" \
    || log_fail "ORCHESTRATION_PARALLEL.prompt.md must gain the MODEL SELECTION section"
  grep -q 'VALIDATOR INDEPENDENCE' "$PROJECT_ROOT/.aai/ORCHESTRATION_PARALLEL.prompt.md" \
    || log_fail "ORCHESTRATION_PARALLEL.prompt.md must carry the validator independence rule"
  grep -q 'Scope, Role, Model, Inputs' "$PROJECT_ROOT/.aai/ORCHESTRATION_PARALLEL.prompt.md" \
    || log_fail "PARALLEL OUTPUT FORMAT workstream fields must include Model"
  grep -q 'Model: per MODEL SELECTION' "$PROJECT_ROOT/.aai/ORCHESTRATION_PARALLEL.prompt.md" \
    || log_fail "PARALLEL SUBAGENT EXECUTION dispatch fields must include MODEL"
  log_pass "MODEL dispatch-contract wiring present in protocol + both orchestration prompts (CHANGE-0010 TEST-008)"
}

test_049_wrapper_model_frontmatter() {  # CHANGE-0010 TEST-009 / Spec-AC-05
  log_info "Test: >=3 skill wrappers carry model: frontmatter; the 4 D6 wrappers pin model: haiku (CHANGE-0010 TEST-009)..."
  local count w
  count="$( (grep -l '^model:' "$PROJECT_ROOT"/.claude/skills/*/SKILL.md 2>/dev/null || true) | wc -l | tr -d ' ')"
  [[ "$count" -ge 3 ]] || log_fail "expected >=3 wrappers with model: frontmatter (got $count)"
  for w in aai-intake aai-check-state aai-flush aai-validate-report; do
    sed -n '1,/^---$/p' "$PROJECT_ROOT/.claude/skills/$w/SKILL.md" | tail -n +2 | qgrep -q '^model: haiku$' \
      || log_fail "$w/SKILL.md must carry model: haiku in its YAML frontmatter"
  done
  log_pass "Wrapper model: frontmatter present ($count wrappers; 4 D6 wrappers pinned haiku) (CHANGE-0010 TEST-009)"
}

test_050_flush_prompt_token_wiring() {  # CHANGE-0010 TEST-010 / Spec-AC-04
  log_info "Test: METRICS_FLUSH prompt mandates null-token report warning + lookup_rules pricing resolution (CHANGE-0010 TEST-010)..."
  local f="$PROJECT_ROOT/.aai/METRICS_FLUSH.prompt.md"
  grep -q 'cost unattributable' "$f" \
    || log_fail "flush prompt must mandate the visible 'cost unattributable — tokens not recorded' warning line"
  grep -q 'lookup_rules' "$f" \
    || log_fail "flush prompt pricing step must reference PRICING.yaml lookup_rules"
  grep -qi 'bracket suffix' "$f" \
    || log_fail "flush prompt must call out suffix normalization before lookup"
  log_pass "Flush prompt carries the null-token warning contract and lookup_rules reference (CHANGE-0010 TEST-010)"
}

test_051_change0010_regression() {  # CHANGE-0010 TEST-011 / Spec-AC-05
  log_info "Test: real-repo docs-audit stays CLEAN with the CHANGE-0010 docs; pricing suite present (CHANGE-0010 TEST-011)..."
  local ec=0
  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > "$TEST_DIR/t51-audit.log" 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "docs-audit --check --strict --no-event must exit 0 (got $ec): $(tail -10 "$TEST_DIR/t51-audit.log")"
  [[ -f "$PROJECT_ROOT/tests/skills/test-aai-pricing.sh" ]] \
    || log_fail "tests/skills/test-aai-pricing.sh (CHANGE-0010 TEST-006 suite) must exist"
  log_pass "Docs stay audit-CLEAN; pricing suite wired (CHANGE-0010 TEST-011; full-suite exit 0 = this run)"
}

# --- CHANGE-0009 / spec-mechanize-deterministic-ticks --------------------------
# test_052 = spec-local TEST-017 (Spec-AC-09): lib/guard-config.mjs is the single
# JS parser of docs-audit.yaml; state.mjs is migrated to it with behavior
# identical to the pre-refactor readIndependencePolicy stanzas (absent file /
# absent key / report-only / enforce / invalid value -> stderr WARNING +
# fail-open). The behavior seams themselves stay covered by test_042..046.

test_052_guard_config_reader() {  # CHANGE-0009 TEST-017 / Spec-AC-09
  log_info "Test: lib/guard-config.mjs shared reader semantics + state.mjs migration (CHANGE-0009 TEST-017)..."
  local lib="$PROJECT_ROOT/.aai/scripts/lib/guard-config.mjs"
  [[ -f "$lib" ]] || log_fail "missing shared reader $lib (RED until CHANGE-0009 lands)"
  local d="$TEST_DIR/t52"
  mkdir -p "$d"
  cat > "$d/t52.mjs" <<'EOF'
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert';
import { pathToFileURL } from 'node:url';

const root = process.argv[2];
const dir = process.argv[3];
const { readGuardConfig } = await import(pathToFileURL(path.join(root, '.aai/scripts/lib/guard-config.mjs')).href);
const cfg = p => path.join(dir, 'docs-audit.yaml');
const warns = [];
const opts = { warnPrefix: 'state', warn: m => warns.push(m) };

// (a) absent file -> present:false, all dials fail-open report-only, no warning.
fs.rmSync(cfg(), { force: true });
let g = readGuardConfig(dir, opts);
assert.strictEqual(g.present, false, 'absent file must report present:false');
assert.strictEqual(g.independence, 'report-only', 'absent file: independence fail-open');
assert.strictEqual(g.close_gate, 'report-only', 'absent file: close_gate fail-open');
assert.strictEqual(g.doc_number_guard, 'report-only', 'absent file: doc_number_guard fail-open');
assert.strictEqual(warns.length, 0, 'absent file must not warn');

// (b) present, keys absent -> defaults, no warning.
fs.writeFileSync(cfg(), 'legacy_until_date: 2026-06-12\nstale_after_days: 90\n');
g = readGuardConfig(dir, opts);
assert.strictEqual(g.present, true);
assert.strictEqual(g.independence, 'report-only');
assert.strictEqual(g.close_gate, 'report-only');
assert.strictEqual(warns.length, 0, 'absent keys must not warn');

// (c) explicit values parsed; trailing comments tolerated.
fs.writeFileSync(cfg(), 'independence: enforce\nclose_gate: enforce  # note\ndoc_number_guard: report-only\n');
g = readGuardConfig(dir, opts);
assert.strictEqual(g.independence, 'enforce');
assert.strictEqual(g.close_gate, 'enforce');
assert.strictEqual(g.doc_number_guard, 'report-only');
assert.strictEqual(warns.length, 0);

// (d) commented-out key stays default (column-0 scan).
fs.writeFileSync(cfg(), '# independence: enforce\n#close_gate: enforce\n');
g = readGuardConfig(dir, opts);
assert.strictEqual(g.independence, 'report-only', 'commented-out key must not enforce');
assert.strictEqual(g.close_gate, 'report-only');

// (e) invalid value -> stderr WARNING (same W1 wording as pre-refactor
// state.mjs) + fail-open report-only.
fs.writeFileSync(cfg(), 'independence: enforced\n');
g = readGuardConfig(dir, opts);
assert.strictEqual(g.independence, 'report-only', 'invalid value must fail open');
assert.strictEqual(warns.length, 1, 'exactly one warning for the invalid value');
assert.match(warns[0], /WARNING independence value "enforced"/, 'W1 wording preserved');
assert.match(warns[0], /report-only \(fail-open default\)/, 'W1 fail-open wording preserved');
console.log('ok');
EOF
  (cd "$PROJECT_ROOT" && node "$d/t52.mjs" "$PROJECT_ROOT" "$d") > "$d/t52.log" 2>&1 \
    || log_fail "guard-config reader semantics failed: $(cat "$d/t52.log")"
  # Migration proof: state.mjs consumes the shared reader instead of a private
  # parser fork (SPEC-0018 W2 consolidation).
  grep -qF "lib/guard-config.mjs" "$STATE_SCRIPT" \
    || log_fail "state.mjs must import lib/guard-config.mjs (single JS parser of docs-audit.yaml)"
  grep -qE 'independence:\\\\s|match\(/\^independence' "$STATE_SCRIPT" \
    && log_fail "state.mjs must no longer carry its own independence line-parse fork"
  log_pass "guard-config reader: defaults, enforce, comments, invalid-value WARNING; state.mjs migrated (CHANGE-0009 TEST-017)"
}

# PyYAML whole-file round-trip: $1=state file, $2=log. Returns 0 on parse OK,
# 1 on parse failure, 42 when python3/PyYAML is unavailable (assert skipped).
py_yaml_roundtrip() {
  command -v python3 >/dev/null 2>&1 || return 42
  python3 -c "import yaml" >/dev/null 2>&1 || return 42
  python3 -c "import sys, yaml; yaml.safe_load(open(sys.argv[1]))" "$1" > "$2" 2>&1
}

# STATE whose report_paths/evidence_paths items sit 4 spaces past the key —
# legal YAML a foreign writer or hand repair can produce (ISSUE-0007 shape).
write_deep_list_state() {
  cat > "$1" <<'YAML'
project_status: active

code_review:
  required: true
  status: not_run
  scope: null
  base_ref: main
  head_ref: null
  pr: null
  report_paths:
      - docs/ai/reviews/r1.md
  notes: null

last_validation:
  status: not_run
  run_at_utc: null
  ref_id: ISSUE-0007
  evidence_paths:
      - docs/ai/tdd/green-a.log
  notes: null

updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

test_053_list_append_indent() {  # ISSUE-0007 TEST-001 / Spec-AC-01
  log_info "Test: append to a populated list matches the EXISTING item indent; PyYAML round-trip passes (ISSUE-0007 TEST-001)..."
  local s="$TEST_DIR/state-t53.yaml"
  write_deep_list_state "$s"
  st "$s" "$TEST_DIR/t53-1.log" set-code-review --report docs/ai/reviews/r2.md \
    || log_fail "set-code-review --report append must exit 0: $(cat "$TEST_DIR/t53-1.log")"
  # Both siblings at the list's EXISTING indent (6 spaces: key-indent 2 + 4).
  local indents
  indents="$(sed -n '/^code_review:/,/^[a-z]/p' "$s" | grep -E '^ *- ' | sed -E 's/^( *)- .*/\1/' | awk '{ print length }' | sort -u | tr '\n' ' ')"
  [[ "$indents" == "6 " ]] \
    || log_fail "appended sibling must share the existing 6-space item indent (unique indents: ${indents}); block: $(sed -n '/^code_review:/,/^[a-z]/p' "$s")"
  grep -qE '^      - docs/ai/reviews/r1.md$' "$s" || log_fail "existing item must survive at its own indent"
  grep -qE '^      - docs/ai/reviews/r2.md$' "$s" || log_fail "appended item must land at the existing 6-space indent"
  # Whole-file PyYAML round-trip (the exact reader that rejected the sightings).
  local pyec=0
  py_yaml_roundtrip "$s" "$TEST_DIR/t53-py.log" || pyec=$?
  if [[ "$pyec" == 42 ]]; then
    log_info "python3/PyYAML unavailable — round-trip assert skipped (structural asserts above still bind)"
  else
    [[ "$pyec" == 0 ]] || log_fail "PyYAML must parse the appended file: $(cat "$TEST_DIR/t53-py.log")"
  fi
  # Fallback: empty inline list still converts to the engine convention (key+2).
  local s2="$TEST_DIR/state-t53b.yaml"
  write_state_fixture "$s2"
  st "$s2" "$TEST_DIR/t53-2.log" set-code-review --report docs/ai/reviews/rb.md \
    || log_fail "append onto 'report_paths: []' must exit 0: $(cat "$TEST_DIR/t53-2.log")"
  grep -qE '^    - docs/ai/reviews/rb.md$' "$s2" \
    || log_fail "empty-list fallback must keep the key-indent+2 engine convention"
  log_pass "List append matches existing item indent (deep list) and falls back to key+2 on empty lists; PyYAML round-trip clean (ISSUE-0007 TEST-001)"
}

test_054_list_append_regression() {  # ISSUE-0007 TEST-003 / Spec-AC-03
  log_info "Test: report_paths + evidence_paths regression stanzas; engine-convention append bytes unchanged (ISSUE-0007 TEST-003)..."
  # (a) report_paths: engine-written list (4-space items) appended again — the
  # pre-ISSUE-0007 byte shape must be preserved exactly (no behavior change on
  # the engine's own convention).
  local s="$TEST_DIR/state-t54.yaml"
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t54-1.log" set-code-review --report docs/ai/reviews/a.md \
    || log_fail "(a) first append must exit 0: $(cat "$TEST_DIR/t54-1.log")"
  st "$s" "$TEST_DIR/t54-2.log" set-code-review --report docs/ai/reviews/b.md \
    || log_fail "(a) second append must exit 0: $(cat "$TEST_DIR/t54-2.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | grep -A2 -E '^ {2}report_paths:$' > "$TEST_DIR/t54-got.txt"
  printf '  report_paths:\n    - docs/ai/reviews/a.md\n    - docs/ai/reviews/b.md\n' > "$TEST_DIR/t54-want.txt"
  diff -u "$TEST_DIR/t54-want.txt" "$TEST_DIR/t54-got.txt" > "$TEST_DIR/t54-diff.txt" 2>&1 \
    || log_fail "(a) engine-convention append bytes must be unchanged: $(cat "$TEST_DIR/t54-diff.txt")"
  local pyec=0
  py_yaml_roundtrip "$s" "$TEST_DIR/t54-py1.log" || pyec=$?
  [[ "$pyec" == 1 ]] && log_fail "(a) PyYAML must parse the engine-convention file: $(cat "$TEST_DIR/t54-py1.log")"
  # (b) evidence_paths on a deep (4-space-relative) list: set-validation
  # --evidence rewrites the WHOLE field uniformly — never a mixed-indent block.
  local s2="$TEST_DIR/state-t54b.yaml"
  write_deep_list_state "$s2"
  st "$s2" "$TEST_DIR/t54-3.log" set-validation --status not_run --evidence docs/ai/tdd/green-b.log \
    || log_fail "(b) set-validation --evidence must exit 0: $(cat "$TEST_DIR/t54-3.log")"
  local vindents
  vindents="$(sed -n '/^last_validation:/,/^[a-z]/p' "$s2" | grep -E '^ *- ' | sed -E 's/^( *)- .*/\1/' | awk '{ print length }' | sort -u | wc -l | tr -d ' ')"
  [[ "$vindents" == "1" ]] \
    || log_fail "(b) evidence_paths items must share ONE indent after the write: $(sed -n '/^last_validation:/,/^[a-z]/p' "$s2")"
  pyec=0
  py_yaml_roundtrip "$s2" "$TEST_DIR/t54-py2.log" || pyec=$?
  [[ "$pyec" == 1 ]] && log_fail "(b) PyYAML must parse after the evidence_paths write: $(cat "$TEST_DIR/t54-py2.log")"
  # (b2) appending a report on the SAME deep fixture keeps last_validation's
  # deep list untouched byte-for-byte (diff locality across blocks).
  cp "$s2" "$TEST_DIR/t54-before-b2.yaml"
  st "$s2" "$TEST_DIR/t54-4.log" set-code-review --report docs/ai/reviews/r9.md \
    || log_fail "(b2) report append on the deep fixture must exit 0: $(cat "$TEST_DIR/t54-4.log")"
  sed -n '/^last_validation:/,/^[a-z]/p' "$TEST_DIR/t54-before-b2.yaml" | grep -v '^updated_at_utc:' > "$TEST_DIR/t54-lv-before.txt"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s2" | grep -v '^updated_at_utc:' > "$TEST_DIR/t54-lv-after.txt"
  cmp -s "$TEST_DIR/t54-lv-before.txt" "$TEST_DIR/t54-lv-after.txt" \
    || log_fail "(b2) last_validation block must stay byte-identical when only code_review is appended"
  pyec=0
  py_yaml_roundtrip "$s2" "$TEST_DIR/t54-py3.log" || pyec=$?
  [[ "$pyec" == 1 ]] && log_fail "(b2) PyYAML must still parse the whole file: $(cat "$TEST_DIR/t54-py3.log")"
  log_pass "report_paths/evidence_paths regression stanzas green: engine bytes unchanged, deep lists stay uniform + parseable (ISSUE-0007 TEST-003)"
}

# ZERO-relative-indent lists: items at the SAME column as their key (legal YAML
# block sequence; the shape the metrics suite's own write_flush_state emits).
# validation-ISSUE-0007-20260715T233312Z: fieldSpan excluded these items, so
# every whole-field rewrite orphaned them below the replacement (invalid YAML).
write_zero_list_state() {
  cat > "$1" <<'YAML'
project_status: active

code_review:
  required: true
  status: not_run
  scope: null
  base_ref: main
  head_ref: null
  pr: null
  report_paths:
  - docs/ai/reviews/r1.md
  notes: null

last_validation:
  status: not_run
  run_at_utc: null
  ref_id: ISSUE-0007
  evidence_paths:
  - docs/ai/tdd/green-a.log
  - docs/ai/tdd/green-b.log
  notes: null

updated_at_utc: 2026-07-01T00:00:00Z
YAML
}

test_055_zero_relative_rewrite() {  # ISSUE-0007 TEST-006 / Spec-AC-06 (remediation)
  log_info "Test: whole-field rewrite over a 0-relative-indent list consumes the WHOLE span — no orphaned items (ISSUE-0007 TEST-006)..."
  # (a) set-validation --evidence rewrites evidence_paths (listFieldLines via
  # setField): both 0-relative items must be REPLACED, not orphaned below.
  local s="$TEST_DIR/state-t55.yaml"
  write_zero_list_state "$s"
  st "$s" "$TEST_DIR/t55-1.log" set-validation --status not_run --evidence docs/ai/tdd/green-c.log \
    || log_fail "(a) set-validation --evidence must exit 0: $(cat "$TEST_DIR/t55-1.log")"
  grep -qF -- "- docs/ai/tdd/green-a.log" "$s" && log_fail "(a) old 0-relative item green-a must be consumed by the rewrite (orphan found)"
  grep -qF -- "- docs/ai/tdd/green-b.log" "$s" && log_fail "(a) old 0-relative item green-b must be consumed by the rewrite (orphan found)"
  grep -qE '^    - docs/ai/tdd/green-c.log$' "$s" || log_fail "(a) rewritten list must carry the new item at the engine convention (key+2)"
  local pyec=0
  py_yaml_roundtrip "$s" "$TEST_DIR/t55-py1.log" || pyec=$?
  [[ "$pyec" == 1 ]] && log_fail "(a) PyYAML must parse after the 0-relative rewrite: $(cat "$TEST_DIR/t55-py1.log")"
  ck "$s" "$TEST_DIR/t55-ck1.log" || log_fail "(a) check-state must pass after the rewrite: $(cat "$TEST_DIR/t55-ck1.log")"
  # (b) reset-block last_validation nulls the WHOLE 0-relative span too.
  local s2="$TEST_DIR/state-t55b.yaml"
  write_zero_list_state "$s2"
  st "$s2" "$TEST_DIR/t55-2.log" reset-block last_validation \
    || log_fail "(b) reset-block must exit 0: $(cat "$TEST_DIR/t55-2.log")"
  pyec=0
  py_yaml_roundtrip "$s2" "$TEST_DIR/t55-py2.log" || pyec=$?
  [[ "$pyec" == 1 ]] && log_fail "(b) PyYAML must parse after reset-block on the 0-relative fixture: $(cat "$TEST_DIR/t55-py2.log")"
  ck "$s2" "$TEST_DIR/t55-ck2.log" || log_fail "(b) check-state must pass after reset-block: $(cat "$TEST_DIR/t55-ck2.log")"
  # (c) regression byte-diff: the SAME rewrite over 2-space-relative (engine
  # convention) and 4-space-relative (deep) lists is byte-identical to the
  # expected block — the equal-indent span extension must not change them.
  local s3="$TEST_DIR/state-t55c.yaml"
  write_state_fixture "$s3"
  st "$s3" "$TEST_DIR/t55-3.log" set-validation --status not_run --evidence docs/ai/tdd/green-c.log \
    || log_fail "(c) rewrite on the engine-convention fixture must exit 0: $(cat "$TEST_DIR/t55-3.log")"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s3" | grep -A1 -E '^ {2}evidence_paths:$' > "$TEST_DIR/t55-got2.txt"
  printf '  evidence_paths:\n    - docs/ai/tdd/green-c.log\n' > "$TEST_DIR/t55-want2.txt"
  diff -u "$TEST_DIR/t55-want2.txt" "$TEST_DIR/t55-got2.txt" > "$TEST_DIR/t55-diff2.txt" 2>&1 \
    || log_fail "(c) 2-space-relative rewrite bytes must be unchanged: $(cat "$TEST_DIR/t55-diff2.txt")"
  local s4="$TEST_DIR/state-t55d.yaml"
  write_deep_list_state "$s4"
  st "$s4" "$TEST_DIR/t55-4.log" set-validation --status not_run --evidence docs/ai/tdd/green-c.log \
    || log_fail "(c) rewrite on the deep fixture must exit 0: $(cat "$TEST_DIR/t55-4.log")"
  sed -n '/^last_validation:/,/^[a-z]/p' "$s4" | grep -A1 -E '^ {2}evidence_paths:$' > "$TEST_DIR/t55-got4.txt"
  diff -u "$TEST_DIR/t55-want2.txt" "$TEST_DIR/t55-got4.txt" > "$TEST_DIR/t55-diff4.txt" 2>&1 \
    || log_fail "(c) 4-space-relative rewrite bytes must be unchanged (whole span consumed, engine-convention output): $(cat "$TEST_DIR/t55-diff4.txt")"
  log_pass "0-relative-indent list rewrites consume the whole span (set-validation + reset-block); 2-/4-space-relative bytes unchanged (ISSUE-0007 TEST-006)"
}

test_056_zero_relative_append() {  # ISSUE-0007 TEST-007 / Spec-AC-06 (remediation)
  log_info "Test: append to a 0-relative-indent list lands at the EXISTING item indent, after the existing items (ISSUE-0007 TEST-007)..."
  local s="$TEST_DIR/state-t56.yaml"
  write_zero_list_state "$s"
  st "$s" "$TEST_DIR/t56-1.log" set-code-review --report docs/ai/reviews/r2.md \
    || log_fail "set-code-review --report append must exit 0: $(cat "$TEST_DIR/t56-1.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | grep -A2 -E '^ {2}report_paths:$' > "$TEST_DIR/t56-got.txt"
  printf '  report_paths:\n  - docs/ai/reviews/r1.md\n  - docs/ai/reviews/r2.md\n' > "$TEST_DIR/t56-want.txt"
  diff -u "$TEST_DIR/t56-want.txt" "$TEST_DIR/t56-got.txt" > "$TEST_DIR/t56-diff.txt" 2>&1 \
    || log_fail "appended sibling must land at the existing 0-relative indent, AFTER the existing item: $(cat "$TEST_DIR/t56-diff.txt")"
  local pyec=0
  py_yaml_roundtrip "$s" "$TEST_DIR/t56-py.log" || pyec=$?
  if [[ "$pyec" == 42 ]]; then
    log_info "python3/PyYAML unavailable — round-trip assert skipped (byte asserts above still bind)"
  else
    [[ "$pyec" == 0 ]] || log_fail "PyYAML must parse the appended 0-relative file: $(cat "$TEST_DIR/t56-py.log")"
  fi
  ck "$s" "$TEST_DIR/t56-ck.log" || log_fail "check-state must pass after the 0-relative append: $(cat "$TEST_DIR/t56-ck.log")"
  log_pass "0-relative append: sibling at the existing item indent, order preserved, PyYAML + check-state clean (ISSUE-0007 TEST-007)"
}

test_057_prompt_hash_valid() {  # prompt-hash-telemetry TEST-002 / Spec-AC-02
  log_info "Test: append-run stores a valid --prompt-hash as a prompt_hash scalar (prompt-hash-telemetry TEST-002)..."
  local s="$TEST_DIR/t57-state.yaml"
  write_state_fixture "$s"
  capture_now
  local h64="a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f9"
  st "$s" "$TEST_DIR/t57a.log" append-run --ref CHANGE-0001 --role Implementation --model claude-test \
      --started "$NOW_UTC" --prompt-hash "$h64" \
    || log_fail "append-run with a valid 64-hex --prompt-hash must exit 0: $(cat "$TEST_DIR/t57a.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE "^ {10}prompt_hash: ${h64}\$" \
    || log_fail "prompt_hash must be stored as a scalar on the run entry (64-hex case)"

  # Boundary: minimum 12-hex length also accepted.
  local h12="0123456789ab"
  st "$s" "$TEST_DIR/t57b.log" append-run --ref CHANGE-0001 --role Validation --model claude-test \
      --started "$NOW_UTC" --prompt-hash "$h12" --verdict none \
    || log_fail "append-run with a valid 12-hex --prompt-hash must exit 0: $(cat "$TEST_DIR/t57b.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE "^ {10}prompt_hash: ${h12}\$" \
    || log_fail "prompt_hash must be stored as a scalar on the run entry (12-hex boundary case)"

  ck "$s" "$TEST_DIR/t57-ck.log" || log_fail "check-state after --prompt-hash runs: $(cat "$TEST_DIR/t57-ck.log")"
  log_pass "append-run stores a valid --prompt-hash (12- and 64-hex) as a prompt_hash scalar (prompt-hash-telemetry TEST-002)"
}

test_058_prompt_hash_invalid() {  # prompt-hash-telemetry TEST-003 / Spec-AC-02
  log_info "Test: append-run with non-hex or out-of-range --prompt-hash exits 2, usage error, STATE byte-identical (prompt-hash-telemetry TEST-003)..."
  local s="$TEST_DIR/t58-state.yaml" snap="$TEST_DIR/t58-snapshot.yaml"
  write_state_fixture "$s"
  cp "$s" "$snap"
  capture_now
  local bad ec
  # Too short (11 hex), too long (65 hex), uppercase hex, non-hex chars, empty.
  local too_long
  too_long="$(printf 'a%.0s' $(seq 1 65))"
  for bad in "0123456789a" "$too_long" "A1B2C3D4E5F6" "not-hex-value!" "" "12 34 56 78 90 ab"; do
    ec=0
    st "$s" "$TEST_DIR/t58-case.log" append-run --ref CHANGE-0001 --role Implementation --model claude-test \
        --started "$NOW_UTC" --prompt-hash "$bad" || ec=$?
    [[ "$ec" == 2 ]] || log_fail "append-run --prompt-hash '$bad' must exit 2 (got $ec): $(cat "$TEST_DIR/t58-case.log")"
    # Must be REJECTED BY HEX VALIDATION specifically (not merely "unknown
    # flag" — that would pass for the wrong reason before --prompt-hash even
    # exists as a recognized flag).
    grep -qi 'unknown flag' "$TEST_DIR/t58-case.log" \
      && log_fail "'$bad' rejected as an unrecognized flag, not by hex validation (wrong reason): $(cat "$TEST_DIR/t58-case.log")"
    grep -qiE -- '--prompt-hash.*(hex|12-64|12 to 64)' "$TEST_DIR/t58-case.log" \
      || log_fail "usage error for '$bad' must name --prompt-hash AND the 12-64 lowercase hex rule: $(cat "$TEST_DIR/t58-case.log")"
    cmp -s "$s" "$snap" || log_fail "STATE must stay byte-identical after rejected --prompt-hash '$bad' (no write)"
  done
  log_pass "Malformed --prompt-hash values exit 2 with a usage error and write nothing (prompt-hash-telemetry TEST-003)"
}

test_059_prompt_hash_absent_goldens() {  # prompt-hash-telemetry TEST-004 / Spec-AC-02
  log_info "Test: append-run without --prompt-hash omits the field; existing goldens byte-identical with/without tdd_tests (prompt-hash-telemetry TEST-004)..."
  local s="$TEST_DIR/t59a-state.yaml"
  write_state_fixture "$s"
  capture_now
  st "$s" "$TEST_DIR/t59a.log" append-run --ref CHANGE-0001 --role Implementation --model claude-test --started "$NOW_UTC" \
    || log_fail "append-run without --prompt-hash must exit 0: $(cat "$TEST_DIR/t59a.log")"
  ! grep -q 'prompt_hash:' "$s" || log_fail "prompt_hash key must be entirely omitted when the flag is absent"
  # Golden shape: exactly the known 8 fields, in order, nothing appended after cost_usd.
  sed -n '/^        - role: Implementation$/,$p' "$s" | qhead -8 | sed \
    -e 's/^\( *ended_utc: \).*/\1<NORM>/' -e 's/^\( *duration_seconds: \).*/\1<NORM>/' \
    > "$TEST_DIR/t59a-got.txt"
  cat > "$TEST_DIR/t59a-want.txt" <<EOF
        - role: Implementation
          model_id: claude-test
          started_utc: ${NOW_UTC}
          ended_utc: <NORM>
          duration_seconds: <NORM>
          tokens_in: null
          tokens_out: null
          cost_usd: null
EOF
  diff -u "$TEST_DIR/t59a-want.txt" "$TEST_DIR/t59a-got.txt" \
    || log_fail "golden run entry (no tdd_tests, no prompt_hash) must stay byte-identical: $(diff "$TEST_DIR/t59a-want.txt" "$TEST_DIR/t59a-got.txt")"

  # Same, but WITH --tdd-tests (D1: prompt_hash pushes AFTER tdd_tests; absent
  # flag must leave tdd_tests as the genuine LAST line — zero delta).
  local s2="$TEST_DIR/t59b-state.yaml"
  write_state_fixture "$s2"
  st "$s2" "$TEST_DIR/t59b.log" append-run --ref CHANGE-0001 --role "TDD Implementation" --model claude-test \
      --started "$NOW_UTC" --tdd-tests 4 \
    || log_fail "append-run with --tdd-tests (no --prompt-hash) must exit 0: $(cat "$TEST_DIR/t59b.log")"
  ! grep -q 'prompt_hash:' "$s2" || log_fail "prompt_hash key must be omitted even when --tdd-tests is present"
  sed -n '/^        - role: TDD Implementation$/,$p' "$s2" | qhead -9 | sed \
    -e 's/^\( *ended_utc: \).*/\1<NORM>/' -e 's/^\( *duration_seconds: \).*/\1<NORM>/' \
    > "$TEST_DIR/t59b-got.txt"
  cat > "$TEST_DIR/t59b-want.txt" <<EOF
        - role: TDD Implementation
          model_id: claude-test
          started_utc: ${NOW_UTC}
          ended_utc: <NORM>
          duration_seconds: <NORM>
          tokens_in: null
          tokens_out: null
          cost_usd: null
          tdd_tests: 4
EOF
  diff -u "$TEST_DIR/t59b-want.txt" "$TEST_DIR/t59b-got.txt" \
    || log_fail "golden run entry (with tdd_tests, no prompt_hash) must stay byte-identical, tdd_tests genuinely last: $(diff "$TEST_DIR/t59b-want.txt" "$TEST_DIR/t59b-got.txt")"

  ck "$s" "$TEST_DIR/t59a-ck.log" || log_fail "check-state after absent-flag run: $(cat "$TEST_DIR/t59a-ck.log")"
  ck "$s2" "$TEST_DIR/t59b-ck.log" || log_fail "check-state after absent-flag + tdd_tests run: $(cat "$TEST_DIR/t59b-ck.log")"
  log_pass "Absent --prompt-hash omits the field entirely; goldens byte-identical with and without tdd_tests (prompt-hash-telemetry TEST-004)"
}

# --- implementation-mode-choice (SPEC spec-implementation-mode-choice) --------
# The strategy enum gains two cheap lanes: `direct` (implement + targeted
# regression tests, no RED/GREEN ceremony) and `untested` (implement only, NO
# tests). `untested` is the owner's tuning-script case and MUST record a
# rationale so the cheap lane is a deliberate choice, never a silent downgrade.

test_060_strategy_direct_untested_accept() {  # impl-mode TEST-001 / Spec-AC-01
  log_info "Test: set-strategy accepts direct + untested (with rationale); existing values still work (impl-mode TEST-001)..."
  local s="$TEST_DIR/t60-state.yaml"
  write_state_fixture "$s"

  st "$s" "$TEST_DIR/t60-1.log" set-strategy --selected direct --source intake --rationale "small single-surface change; targeted tests only" \
    || log_fail "set-strategy --selected direct must exit 0: $(cat "$TEST_DIR/t60-1.log")"
  grep -qE '^  selected: direct$' "$s" || log_fail "implementation_strategy.selected must be direct"
  ck "$s" "$TEST_DIR/t60-1c.log" || log_fail "check-state after set-strategy direct: $(cat "$TEST_DIR/t60-1c.log")"

  st "$s" "$TEST_DIR/t60-2.log" set-strategy --selected untested --source intake --rationale "tuning script; no tests needed" \
    || log_fail "set-strategy --selected untested (with rationale) must exit 0: $(cat "$TEST_DIR/t60-2.log")"
  grep -qE '^  selected: untested$' "$s" || log_fail "implementation_strategy.selected must be untested"
  ck "$s" "$TEST_DIR/t60-2c.log" || log_fail "check-state after set-strategy untested: $(cat "$TEST_DIR/t60-2c.log")"

  # Back-compat: every legacy value still accepted.
  local v
  for v in loop tdd hybrid undecided; do
    st "$s" "$TEST_DIR/t60-3.log" set-strategy --selected "$v" \
      || log_fail "legacy set-strategy --selected $v must still exit 0: $(cat "$TEST_DIR/t60-3.log")"
    grep -qE "^  selected: $v\$" "$s" || log_fail "implementation_strategy.selected must be $v"
  done
  log_pass "set-strategy accepts direct/untested + all legacy values, check-state clean (impl-mode TEST-001)"
}

test_061_untested_requires_rationale() {  # impl-mode TEST-002 / Spec-AC-02
  log_info "Test: set-strategy --selected untested WITHOUT a rationale exits 2 and writes nothing (impl-mode TEST-002)..."
  local s="$TEST_DIR/t61-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t61-snapshot.yaml"

  local ec=0
  st "$s" "$TEST_DIR/t61-1.log" set-strategy --selected untested --source intake || ec=$?
  [[ "$ec" == 2 ]] || log_fail "untested without --rationale must exit 2 (got $ec): $(cat "$TEST_DIR/t61-1.log")"
  cmp -s "$s" "$TEST_DIR/t61-snapshot.yaml" || log_fail "fixture must stay byte-identical after rejected untested (no rationale)"

  # A blank/whitespace-only rationale is also rejected (not a real reason).
  ec=0
  st "$s" "$TEST_DIR/t61-2.log" set-strategy --selected untested --rationale "   " || ec=$?
  [[ "$ec" == 2 ]] || log_fail "untested with blank --rationale must exit 2 (got $ec): $(cat "$TEST_DIR/t61-2.log")"
  cmp -s "$s" "$TEST_DIR/t61-snapshot.yaml" || log_fail "fixture must stay byte-identical after rejected untested (blank rationale)"

  # `direct` does NOT require a rationale (targeted tests still prove behavior).
  st "$s" "$TEST_DIR/t61-3.log" set-strategy --selected direct \
    || log_fail "direct without --rationale must still exit 0: $(cat "$TEST_DIR/t61-3.log")"
  log_pass "untested demands a non-empty rationale (exit 2, no write); direct does not (impl-mode TEST-002)"
}

# --- R-GUARD Stage 1: env-marker single-writer refusal (SPEC-0113) ------------

test_062_rguard_subagent_refuses_mutators() {  # r-guard TEST-RG-STATE-01/03/04 / Spec-AC-01/03/04
  log_info "Test: AAI_ROLE=subagent refuses every STATE mutator against a GUARDED path (exit 3, no write); log-tick + append-event stay allowed (r-guard Spec-AC-01/03/04, narrowed by spec-dispatch-state-sweep D12)..."
  local s="$TEST_DIR/t62-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t62-snapshot.yaml"

  # spec-dispatch-state-sweep D12 (Spec-AC-12): the marker refusal is now
  # scoped to a GUARDED --state path (this project's own shipping
  # docs/ai/STATE.yaml, or another AAI project's) — a plain mktemp fixture
  # like `$s` above is EXEMPT and now WRITES under the marker (test_071
  # covers that half). AC-001/AC-004 below are re-pointed at the real
  # (read-only-probed, never mutated — exit 3 opens nothing) shipping STATE
  # to keep exercising "every mutator refuses" for the case the guard still
  # covers.
  local real="$PROJECT_ROOT/docs/ai/STATE.yaml"
  [[ -f "$real" ]] || log_skip "no real docs/ai/STATE.yaml present in this worktree to probe"
  cp "$real" "$TEST_DIR/t62-real-snapshot.yaml"

  # AC-001: all ten STATE-mutating subcommands refuse with exit 3 and write
  # NOTHING (byte-identical fixture). Minimal/no flags are enough — the guard
  # fires after rejectUnknownFlags and before any load/dispatch.
  local cmd ec
  for cmd in set-focus set-phase set-validation set-code-review set-strategy \
             set-worktree set-tdd-cycle set-human-input append-run reset-block; do
    ec=0
    st_sub "$real" "$TEST_DIR/t62-$cmd.log" "$cmd" || ec=$?
    [[ "$ec" == 3 ]] || log_fail "AC-001: $cmd under AAI_ROLE=subagent must exit 3 (got $ec): $(cat "$TEST_DIR/t62-$cmd.log")"
    cmp -s "$real" "$TEST_DIR/t62-real-snapshot.yaml" || log_fail "AC-001: $cmd refusal must leave the shipping STATE byte-identical (write count 0)"
  done

  # AC-004: the refusal message names the single-writer rule + SUBAGENT_CONTRACT.md
  # + the append-event escape.
  grep -qi 'single-writer' "$TEST_DIR/t62-set-focus.log" || log_fail "AC-004: refusal must name the single-writer rule: $(cat "$TEST_DIR/t62-set-focus.log")"
  grep -qF 'SUBAGENT_CONTRACT.md' "$TEST_DIR/t62-set-focus.log" || log_fail "AC-004: refusal must name .aai/SUBAGENT_CONTRACT.md"
  grep -qF 'append-event.mjs' "$TEST_DIR/t62-set-focus.log" || log_fail "AC-004: refusal must name the append-event.mjs escape"

  # AC-004 ordering: an unknown-flag typo still fails LOUD (exit 2) BEFORE the
  # marker check — even under the marker.
  ec=0
  st_sub "$real" "$TEST_DIR/t62-typo.log" set-focus --typexxx foo || ec=$?
  [[ "$ec" == 2 ]] || log_fail "AC-004: a typo flag must exit 2 (before the marker check), got $ec: $(cat "$TEST_DIR/t62-typo.log")"
  cmp -s "$real" "$TEST_DIR/t62-real-snapshot.yaml" || log_fail "AC-004: typo refusal must leave the shipping STATE byte-identical"

  # AC-003: log-tick (LOOP_TICKS, not STATE) STILL succeeds under the marker.
  capture_now
  ec=0
  st_sub "$s" "$TEST_DIR/t62-tick.log" --ticks "$TEST_DIR/t62-ticks.jsonl" \
    log-tick --tick 1 --role Implementation --scope CHANGE-0001 --started "$NOW_UTC" || ec=$?
  [[ "$ec" == 0 ]] || log_fail "AC-003: log-tick under AAI_ROLE=subagent must still exit 0 (got $ec): $(cat "$TEST_DIR/t62-tick.log")"
  [[ -f "$TEST_DIR/t62-ticks.jsonl" ]] || log_fail "AC-003: log-tick must still append to LOOP_TICKS under the marker"

  # AC-003: append-event.mjs (the sanctioned subagent append path, a SEPARATE
  # script) is unaffected by the marker. Run from a temp cwd so the real
  # docs/ai/EVENTS.jsonl is never touched.
  mkdir -p "$TEST_DIR/ae/docs/ai"
  ec=0
  (cd "$TEST_DIR/ae" && AAI_ROLE=subagent node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" \
    --event doc_lifecycle --ref TEST-0001 --from draft --to implementing > "$TEST_DIR/t62-ae.log" 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "AC-003: append-event.mjs under AAI_ROLE=subagent must exit 0 (got $ec): $(cat "$TEST_DIR/t62-ae.log")"
  [[ -s "$TEST_DIR/ae/docs/ai/EVENTS.jsonl" ]] || log_fail "AC-003: append-event.mjs must still append under the marker"

  log_pass "R-GUARD Stage 1: subagent marker refuses all 10 mutators (exit 3, no write); log-tick + append-event allowed (Spec-AC-01/03/04)"
}

test_063_rguard_marker_absent_bytewise() {  # r-guard TEST-RG-STATE-02 / Spec-AC-02
  log_info "Test: with AAI_ROLE unset or != subagent, mutators write exactly as today (r-guard Spec-AC-02)..."
  local base="$TEST_DIR/t63-base.yaml" other="$TEST_DIR/t63-other.yaml"
  write_state_fixture "$base"
  cp "$base" "$other"

  # No marker at all: baseline write.
  st "$base" "$TEST_DIR/t63-base.log" set-strategy --selected tdd --source docs/specs/SPEC-0001-fx.md \
    || log_fail "Spec-AC-02: no-marker set-strategy must exit 0: $(cat "$TEST_DIR/t63-base.log")"

  # Marker present but a NON-subagent value: must behave exactly like no marker.
  ( cd "$PROJECT_ROOT" && AAI_ROLE=orchestrator node .aai/scripts/state.mjs --state "$other" \
      set-strategy --selected tdd --source docs/specs/SPEC-0001-fx.md > "$TEST_DIR/t63-other.log" 2>&1 ) \
    || log_fail "Spec-AC-02: AAI_ROLE=orchestrator set-strategy must exit 0: $(cat "$TEST_DIR/t63-other.log")"

  # The two writes come from two SEPARATE state.mjs invocations, and every
  # mutator self-stamps `updated_at_utc` from the wall clock at 1s resolution
  # (lib/state-engine.mjs nowIso() -> bumpUpdatedAt). When the pair straddles a
  # second boundary the stamps legitimately differ by one digit — that is the
  # mutator working as designed, NOT an AAI_ROLE effect, and it made a raw
  # `cmp` flaky (~1/30 locally, far worse under CI load, where the second cold
  # `node` start is pushed across the boundary). Normalize exactly that one
  # volatile field and nothing else, so any real marker-induced byte
  # difference still fails. Elsewhere the suite EXCLUDES the line for
  # cross-invocation comparisons (SPEC-0014 TEST-005/006, ISSUE-0007
  # TEST-003); normalizing in place is strictly stronger — the line's presence
  # and position stay under comparison, and sed rewrites ONLY a
  # well-formed stamp, so a malformed/missing one still surfaces in the diff,
  # and the assertions below independently prove both runs really bumped it
  # (the normalization therefore cannot mask a suppressed-bump regression).
  local stamp_re='^(updated_at_utc: )[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
  sed -E "s/$stamp_re/\\1<STAMP>/" "$base" > "$TEST_DIR/t63-base-norm.yaml"
  sed -E "s/$stamp_re/\\1<STAMP>/" "$other" > "$TEST_DIR/t63-other-norm.yaml"
  cmp -s "$TEST_DIR/t63-base-norm.yaml" "$TEST_DIR/t63-other-norm.yaml" \
    || log_fail "Spec-AC-02: AAI_ROLE!=subagent must produce a byte-identical write to the no-marker baseline (modulo the self-stamped updated_at_utc): $(diff "$TEST_DIR/t63-base-norm.yaml" "$TEST_DIR/t63-other-norm.yaml" | qhead -5 || true)"

  # Both writes must carry exactly ONE real stamp and must have bumped it off
  # the frozen fixture value — the marker may not suppress the bump either.
  local f
  for f in "$base" "$other"; do
    grep -cE '^updated_at_utc: ' "$f" | qgrep -qx '1' \
      || log_fail "Spec-AC-02: exactly one real updated_at_utc line expected in $f"
    grep -qE '^updated_at_utc: 2026-07-01T00:00:00Z$' "$f" \
      && log_fail "Spec-AC-02: both writes must bump updated_at_utc off the fixture value ($f)"
    grep -qE "$stamp_re" "$f" \
      || log_fail "Spec-AC-02: updated_at_utc must be a well-formed ISO-8601 UTC stamp in $f: $(grep '^updated_at_utc:' "$f")"
  done

  ck "$base" "$TEST_DIR/t63-basec.log" || log_fail "Spec-AC-02: check-state after no-marker write: $(cat "$TEST_DIR/t63-basec.log")"
  log_pass "R-GUARD Stage 1: marker absent/other -> byte-identical write to baseline modulo the self-stamped updated_at_utc, which BOTH runs bumped (Spec-AC-02)"
}

# --- telemetry-fields-not-prose: TEST-026..030 -------------------------------
# The env vars detectHarness's ladder reads, beyond AAI_HARNESS itself — every
# arm below either sets AAI_HARNESS explicitly or scrubs all of these (the
# suite hazard: CLAUDECODE is set in a developer session, absent on CI).
HARNESS_ENV_VARS="CLAUDECODE CLAUDE_CODE_ENTRYPOINT CODEX_HOME CODEX_SANDBOX CURSOR_TRACE_ID CURSOR_AGENT GEMINI_HOME AAI_HARNESS"

test_064_append_run_five_fields() {  # TEST-026 / Spec-AC-01
  log_info "Test: append-run with all five new flags writes five fields + expected indentation; note unchanged; check-state exits 0 (TEST-026)..."
  local s="$TEST_DIR/t64-state.yaml"
  write_state_fixture "$s"
  capture_now
  st "$s" "$TEST_DIR/t64.log" append-run --ref CHANGE-0001 --role "TDD Implementation" --model claude-test \
      --started "$NOW_UTC" --note "five-field run" \
      --harness codex --tokens-total 4242 --verdict pass --requested-model claude-opus-4-8 --actual-model "claude-opus-4-8[1m]" \
    || log_fail "append-run with all five new flags must exit 0: $(cat "$TEST_DIR/t64.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" > "$TEST_DIR/t64-entry.txt"
  grep -qE '^ {10}harness: codex$' "$TEST_DIR/t64-entry.txt" || log_fail "harness field must be written at 10-space indent"
  grep -qE '^ {10}tokens_total: 4242$' "$TEST_DIR/t64-entry.txt" || log_fail "tokens_total field must be written at 10-space indent"
  grep -qE '^ {10}verdict: pass$' "$TEST_DIR/t64-entry.txt" || log_fail "verdict field must be written at 10-space indent"
  grep -qE '^ {10}requested_model: claude-opus-4-8$' "$TEST_DIR/t64-entry.txt" || log_fail "requested_model field must be written at 10-space indent"
  grep -qE '^ {10}actual_model: claude-opus-4-8\[1m\]$' "$TEST_DIR/t64-entry.txt" || log_fail "actual_model field must be written at 10-space indent"
  grep -qF "five-field run" "$s" || log_fail "note text must be written unchanged alongside the five new fields"
  ck "$s" "$TEST_DIR/t64-ck.log" || log_fail "check-state after five-field append-run must exit 0: $(cat "$TEST_DIR/t64-ck.log")"
  log_pass "append-run writes all five new fields at the expected indentation, note unchanged, check-state clean (TEST-026)"
}

test_065_append_run_defaults_and_enum_refusal() {  # TEST-027 / Spec-AC-02
  log_info "Test: --harness default/refusal + --verdict default for a non-gated role (TEST-027)..."
  local s="$TEST_DIR/t65-state.yaml"
  write_state_fixture "$s"
  capture_now

  # (a) AAI_HARNESS=codex with no --harness -> harness codex.
  ( export AAI_HARNESS=codex
    st "$s" "$TEST_DIR/t65a.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$NOW_UTC" ) \
    || log_fail "(a) append-run must exit 0: $(cat "$TEST_DIR/t65a.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {10}harness: codex$' \
    || log_fail "(a) --harness omitted must default to detectHarness(process.env) (AAI_HARNESS=codex)"

  # (b) fully scrubbed env, no --harness -> harness unknown.
  local s2="$TEST_DIR/t65b-state.yaml"
  write_state_fixture "$s2"
  ( unset $HARNESS_ENV_VARS
    st "$s2" "$TEST_DIR/t65b.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$NOW_UTC" ) \
    || log_fail "(b) append-run must exit 0: $(cat "$TEST_DIR/t65b.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s2" | qgrep -qE '^ {10}harness: unknown$' \
    || log_fail "(b) a fully scrubbed environment must default to harness unknown"

  # (c) --harness bogus -> exit 2, STATE byte-identical.
  local s3="$TEST_DIR/t65c-state.yaml" ec=0
  write_state_fixture "$s3"
  cp "$s3" "$TEST_DIR/t65c-snapshot.yaml"
  st "$s3" "$TEST_DIR/t65c.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$NOW_UTC" --harness bogus || ec=$?
  [[ "$ec" == 2 ]] || log_fail "(c) --harness bogus must exit 2 (got $ec): $(cat "$TEST_DIR/t65c.log")"
  cmp -s "$s3" "$TEST_DIR/t65c-snapshot.yaml" || log_fail "(c) STATE must stay byte-identical after the --harness refusal"

  # (d) --verdict omitted for a non-gated role (Planning) -> verdict none.
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {10}verdict: none$' \
    || log_fail "(d) --verdict omitted for Planning must default to none"

  log_pass "--harness default (AAI_HARNESS)/scrub-to-unknown/bogus-refusal + --verdict default none all hold (TEST-027)"
}

test_066_append_run_verdict_refusal() {  # TEST-028 / Spec-AC-03
  log_info "Test: --role Validation/Code Review without --verdict refuse exit 2, byte-identical; --verdict fail writes verdict fail (TEST-028)..."
  local s="$TEST_DIR/t66-state.yaml" ec=0
  write_state_fixture "$s"
  capture_now
  cp "$s" "$TEST_DIR/t66-snapshot.yaml"

  ec=0
  st "$s" "$TEST_DIR/t66a.log" append-run --ref CHANGE-0001 --role Validation --model m --started "$NOW_UTC" || ec=$?
  [[ "$ec" == 2 ]] || log_fail "(a) Validation without --verdict must exit 2 (got $ec): $(cat "$TEST_DIR/t66a.log")"
  grep -qF -- '--verdict' "$TEST_DIR/t66a.log" || log_fail "(a) the refusal message must name --verdict: $(cat "$TEST_DIR/t66a.log")"
  cmp -s "$s" "$TEST_DIR/t66-snapshot.yaml" || log_fail "(a) STATE must stay byte-identical after the Validation refusal"

  ec=0
  st "$s" "$TEST_DIR/t66b.log" append-run --ref CHANGE-0001 --role "Code Review" --model m --started "$NOW_UTC" || ec=$?
  [[ "$ec" == 2 ]] || log_fail "(b) Code Review without --verdict must exit 2 (got $ec): $(cat "$TEST_DIR/t66b.log")"
  grep -qF -- '--verdict' "$TEST_DIR/t66b.log" || log_fail "(b) the refusal message must name --verdict: $(cat "$TEST_DIR/t66b.log")"
  cmp -s "$s" "$TEST_DIR/t66-snapshot.yaml" || log_fail "(b) STATE must stay byte-identical after the Code Review refusal"

  st "$s" "$TEST_DIR/t66c.log" append-run --ref CHANGE-0001 --role Validation --model m --started "$NOW_UTC" --verdict fail \
    || log_fail "(c) Validation WITH --verdict fail must exit 0: $(cat "$TEST_DIR/t66c.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {10}verdict: fail$' \
    || log_fail "(c) the run must carry verdict fail"

  log_pass "Validation/Code Review refuse a missing --verdict exit 2 byte-identical; --verdict fail writes through (TEST-028)"
}

test_067_set_validation_per_ref_stamp() {  # TEST-029 / Spec-AC-07
  log_info "Test: set-validation --ref R stamps validation:{status,at} on an EXISTING entry only; never auto-inits; global block always written (TEST-029)..."
  local s="$TEST_DIR/t67-state.yaml"
  write_state_fixture "$s"
  capture_now

  # (a) CHANGE-0001 already has a metrics.work_items entry (fixture) -> stamped.
  st "$s" "$TEST_DIR/t67a.log" set-validation --status pass --ref CHANGE-0001 \
    || log_fail "(a) set-validation must exit 0: $(cat "$TEST_DIR/t67a.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {6}validation:$' \
    || log_fail "(a) an EXISTING metrics.work_items entry must gain a validation: block"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {8}status: pass$' \
    || log_fail "(a) validation.status must be pass"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {8}at: ' \
    || log_fail "(a) validation.at must be stamped"
  grep -qE '^  status: pass$' "$s" || log_fail "(a) the global last_validation block must still be written"
  ck "$s" "$TEST_DIR/t67a-ck.log" || log_fail "(a) check-state must exit 0: $(cat "$TEST_DIR/t67a-ck.log")"

  # (b) a ref with NO metrics.work_items entry -> no entry created (D7).
  st "$s" "$TEST_DIR/t67b.log" set-validation --status pass --ref no-such-work-item \
    || log_fail "(b) set-validation must exit 0 even for a ref with no metrics entry: $(cat "$TEST_DIR/t67b.log")"
  grep -qE '^    no-such-work-item:$' "$s" && log_fail "(b) D7: a metrics.work_items entry must NEVER be auto-inited by set-validation"
  grep -qE '^  ref_id: no-such-work-item$' "$s" || log_fail "(b) the global last_validation block must still name the ref"
  ck "$s" "$TEST_DIR/t67b-ck.log" || log_fail "(b) check-state must exit 0: $(cat "$TEST_DIR/t67b-ck.log")"

  # (c) NON-BLOCKING-C (review-telemetry-fields-not-prose-20260913T105322Z):
  # the stamped VALUE must track --status, not a hardcoded 'pass' — a mutant
  # that hardcodes the literal 'pass' regardless of --status must go RED here
  # (MX6 in the spec's own Mutation checks survived TEST-029 before this arm).
  st "$s" "$TEST_DIR/t67c.log" set-validation --status fail --ref CHANGE-0001 \
    || log_fail "(c) set-validation --status fail must exit 0: $(cat "$TEST_DIR/t67c.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {8}status: fail$' \
    || log_fail "(c) validation.status must track --status fail, not stay/hardcode pass: $(cat "$s")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {8}status: pass$' \
    && log_fail "(c) validation.status must NOT still read pass after --status fail: $(cat "$s")"
  ck "$s" "$TEST_DIR/t67c-ck.log" || log_fail "(c) check-state must exit 0: $(cat "$TEST_DIR/t67c-ck.log")"

  log_pass "set-validation stamps validation:{status,at} on an existing entry only, never auto-inits, global block always written, and the stamped VALUE tracks --status (TEST-029)"
}

test_068_subagent_protocol_names_flags() {  # TEST-030 / Spec-AC-13
  log_info "Test: SUBAGENT_PROTOCOL.md names all five flags + the refusal sentence; zero corpus bytes added (prompt-diet) (TEST-030)..."
  local protocol="$PROJECT_ROOT/.aai/SUBAGENT_PROTOCOL.md"
  [[ -f "$protocol" ]] || log_fail "SUBAGENT_PROTOCOL.md not found: $protocol"
  for flag in --harness --tokens-total --verdict --requested-model --actual-model; do
    grep -qF -- "$flag" "$protocol" || log_fail "SUBAGENT_PROTOCOL.md must name $flag"
  done
  grep -qiE 'without .?.?--verdict' "$protocol" \
    || log_fail "SUBAGENT_PROTOCOL.md must state the Validation/Code Review --verdict refusal"

  # The prompt-diet corpus (TEST-010's own set): .aai/*.prompt.md plus the
  # three named extras. Zero occurrences of the THREE orchestrator-only flag
  # names below proves D9's claim that THOSE THREE added no corpus bytes for
  # this scope, rather than merely asserting it. `--harness` and `--verdict`
  # are deliberately excluded from this probe — not because `--verdict` is a
  # substring match risk (this is `grep -F -- "--verdict"`, an exact literal
  # match on the two-dash flag, not a match on the prose word "verdict"):
  # `--harness` is a PRE-EXISTING log-tick flag already documented in this
  # corpus (measurement predates this scope), and `--verdict` is, as of
  # round-1 remediation (BLOCKING-3), LEGITIMATELY carried by
  # .aai/ROLE_COMMON.md's own append-run example (the direct-execution
  # callers' PRIMARY PATH) — testing it here would fail on that intentional,
  # ledger-credited occurrence, not catch a regression.
  local corpus_files hits=0
  corpus_files="$(ls "$PROJECT_ROOT"/.aai/*.prompt.md 2>/dev/null) $PROJECT_ROOT/.aai/INTAKE_COMMON.md $PROJECT_ROOT/.aai/STATE_FALLBACK.md $PROJECT_ROOT/.aai/ROLE_COMMON.md"
  for f in $corpus_files; do
    [[ -f "$f" ]] || continue
    for flag in --tokens-total --requested-model --actual-model; do
      if grep -qF -- "$flag" "$f"; then
        hits=$((hits + 1))
        log_info "unexpected corpus hit: $flag in $f"
      fi
    done
  done
  [[ "$hits" == 0 ]] || log_fail "the append-run-only flag names must add ZERO bytes to the prompt-diet corpus (got $hits hits)"
  log_pass "SUBAGENT_PROTOCOL.md names all five flags + the refusal; zero prompt-diet corpus hits (TEST-030)"
}

test_069_scope_ref_id_lifecycle() {  # TEST-031 / Spec-AC-09 (NON-BLOCKING-A, review-telemetry-fields-not-prose-20260913T105322Z)
  log_info "Test: set-code-review --scope REFRESHES code_review.scope_ref_id to current_focus.ref_id, and reset-block code_review CLEARS it (TEST-031)..."
  local s="$TEST_DIR/t69-state.yaml"
  write_state_fixture "$s" pass fail   # code_review status fail -> reset-block succeeds without --force

  # (a) set-code-review --scope stamps scope_ref_id from current_focus.ref_id
  # (CHANGE-0001 in the fixture), never leaving a prior/absent stamp behind.
  st "$s" "$TEST_DIR/t69-1.log" set-code-review --scope "fresh scope text" \
    || log_fail "set-code-review --scope must exit 0: $(cat "$TEST_DIR/t69-1.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}scope_ref_id: CHANGE-0001$' \
    || log_fail "set-code-review --scope must stamp scope_ref_id to current_focus.ref_id (CHANGE-0001): $(cat "$s")"
  ck "$s" "$TEST_DIR/t69-1c.log" || log_fail "check-state after set-code-review --scope: $(cat "$TEST_DIR/t69-1c.log")"

  # (b) a NON-scope set-code-review call must NOT touch scope_ref_id.
  st "$s" "$TEST_DIR/t69-2.log" set-code-review --notes "unrelated note" \
    || log_fail "set-code-review --notes must exit 0: $(cat "$TEST_DIR/t69-2.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}scope_ref_id: CHANGE-0001$' \
    || log_fail "a set-code-review call that does not set --scope must leave scope_ref_id untouched: $(cat "$s")"

  # (c) reset-block code_review CLEARS the stamp (fail -> not_run) — a stale
  # scope_ref_id from BEFORE the reset can never be read as naming the NEXT
  # ride's scope.
  st "$s" "$TEST_DIR/t69-3.log" reset-block code_review \
    || log_fail "reset-block code_review must exit 0: $(cat "$TEST_DIR/t69-3.log")"
  sed -n '/^code_review:/,/^[a-z]/p' "$s" | qgrep -qE '^ {2}scope_ref_id: null$' \
    || log_fail "reset-block code_review must clear scope_ref_id to null: $(cat "$s")"
  ck "$s" "$TEST_DIR/t69-3c.log" || log_fail "check-state after reset-block code_review: $(cat "$TEST_DIR/t69-3c.log")"

  # (d) reset-block code_review on a fixture that never carried scope_ref_id
  # (legacy STATE, back-compat) must still exit 0 and never CREATE the field.
  local s2="$TEST_DIR/t69-state2.yaml"
  write_state_fixture "$s2" pass fail
  grep -qF 'scope_ref_id' "$s2" && log_fail "fixture setup: scope_ref_id must be absent before this arm"
  st "$s2" "$TEST_DIR/t69-4.log" reset-block code_review \
    || log_fail "reset-block code_review on a legacy STATE must exit 0: $(cat "$TEST_DIR/t69-4.log")"
  grep -qF 'scope_ref_id' "$s2" && log_fail "reset-block code_review must never CREATE scope_ref_id on a legacy STATE: $(cat "$s2")"

  log_pass "code_review.scope_ref_id: set-code-review --scope refreshes it, an unrelated set-code-review call leaves it alone, and reset-block code_review clears it without creating it on a legacy STATE (TEST-031)"
}

# --- dispatch-state-sweep: TEST-032..038 --------------------------------------

test_070_one_clock_iso_time() {  # TEST-036 / Spec-AC-07
  log_info "Test: one clock — single nowIso definition, second-precision EVENTS.ts + STATE.updated_at_utc, same-second verdict does not re-stamp (TEST-036)..."
  local sec_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'

  # (a) exactly one nowIso DEFINITION anywhere outside lib/iso-time.mjs —
  # state-engine.mjs must re-export, never redefine. validation-round1 B5:
  # the prior anchor ('^export function nowIso') could not see a PRIVATE,
  # non-exported `function nowIso()` — exactly the shape follow-ups.mjs and
  # spec-amend.mjs each carried, silently, until this remediation (a check
  # that cannot fail is the exact failure mode D7 exists to remove). This
  # pattern has no `^export` anchor, so it catches a definition regardless
  # of export status.
  local defs
  defs="$(/usr/bin/grep -rn 'function nowIso(' "$PROJECT_ROOT/.aai/scripts" | /usr/bin/grep -v '/lib/iso-time.mjs:' || true)"
  [[ -z "$defs" ]] || log_fail "exactly one nowIso definition allowed (in lib/iso-time.mjs); found elsewhere: $defs"
  [[ -f "$PROJECT_ROOT/.aai/scripts/lib/iso-time.mjs" ]] || log_fail "lib/iso-time.mjs must exist"
  /usr/bin/grep -qF 'export function nowIso' "$PROJECT_ROOT/.aai/scripts/lib/iso-time.mjs" \
    || log_fail "lib/iso-time.mjs must define nowIso"
  /usr/bin/grep -qE "^import \{ nowIso \} from '\./iso-time\.mjs';\$" "$PROJECT_ROOT/.aai/scripts/lib/state-engine.mjs" \
    || log_fail "state-engine.mjs must import nowIso from ./iso-time.mjs (re-export, not redefine)"
  /usr/bin/grep -qF 'export { nowIso };' "$PROJECT_ROOT/.aai/scripts/lib/state-engine.mjs" \
    || log_fail "state-engine.mjs must re-export nowIso"

  # (a2) named CONSUMERS actually IMPORT the shared definition — "no OTHER
  # file DEFINES nowIso" (arm a above) does not by itself prove a given file
  # USES the shared one: a call-site revert to a bespoke toISOString() (M16)
  # leaves zero duplicate definitions but still breaks the single clock.
  for consumer in append-event.mjs follow-ups.mjs spec-amend.mjs update-check.mjs; do
    /usr/bin/grep -qF "from './lib/iso-time.mjs'" "$PROJECT_ROOT/.aai/scripts/$consumer" \
      || log_fail "$consumer must import nowIso from lib/iso-time.mjs (single clock, not its own toISOString)"
  done

  # (b) a REAL append-event.mjs run's ts is second precision.
  local d="$TEST_DIR/t70-events"
  mkdir -p "$d/docs/ai"
  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event doc_lifecycle --ref FIX-0001 --from draft --to implementing > "$TEST_DIR/t70b.log" 2>&1) \
    || log_fail "append-event.mjs must exit 0: $(cat "$TEST_DIR/t70b.log")"
  local ts
  ts="$(node -e 'const fs=require("fs");const l=fs.readFileSync(process.argv[1],"utf8").trim().split("\n").pop();console.log(JSON.parse(l).ts)' "$d/docs/ai/EVENTS.jsonl")"
  [[ "$ts" =~ $sec_re ]] || log_fail "append-event.mjs ts must be second-precision (got: $ts)"

  # (c) a REAL state.mjs write's updated_at_utc is second precision.
  local s="$TEST_DIR/t70-state.yaml"
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t70c.log" set-human-input --required false || log_fail "set-human-input must exit 0: $(cat "$TEST_DIR/t70c.log")"
  local uts
  uts="$(/usr/bin/grep '^updated_at_utc:' "$s" | sed 's/^updated_at_utc: //')"
  [[ "$uts" =~ $sec_re ]] || log_fail "state.mjs updated_at_utc must be second-precision (got: $uts)"

  # (d) same-second verdict-and-stamp fixture driven through the REAL dispatch
  # CLI with --confirm: a validation recorded in the SAME wall-clock second as
  # its own stamped EVENTS line must not append a second validation_verdict line.
  local dr="$TEST_DIR/t70-dispatch"
  rm -rf "$dr"
  mkdir -p "$dr/docs/ai" "$dr/docs/specs" "$dr/docs/issues" "$dr/.aai/workflow"
  echo "# Workflow fixture" > "$dr/.aai/workflow/WORKFLOW.md"
  echo "# Technology fixture" > "$dr/docs/TECHNOLOGY.md"
  cat > "$dr/docs/specs/SPEC-0001-fx.md" <<'MD'
---
id: SPEC-0001
type: spec
number: 1
status: draft
links:
  pr: []
---

# Fixture spec

SPEC-FROZEN: true

## Test Plan
MD
  write_state_fixture "$dr/docs/ai/STATE.yaml" pass not_run
  git -C "$dr" init -q -b main
  git -C "$dr" config user.email test@example.com
  git -C "$dr" config user.name test
  git -C "$dr" add -A
  git -C "$dr" commit -q -m init

  (cd "$PROJECT_ROOT" && node .aai/scripts/orchestration-dispatch.mjs --state "$dr/docs/ai/STATE.yaml" --root "$dr" --confirm > "$TEST_DIR/t70d-1.json" 2> "$TEST_DIR/t70d-1.err") || true
  local n1
  n1="$(/usr/bin/grep -c '"event":"validation_verdict"' "$dr/docs/ai/EVENTS.jsonl" 2>/dev/null || true)"
  [[ "$n1" == "1" ]] || log_fail "first --confirm must stamp exactly one validation_verdict event (got $n1): $(cat "$TEST_DIR/t70d-1.err")"

  local stamp_ts
  stamp_ts="$(node -e 'const fs=require("fs");const l=fs.readFileSync(process.argv[1],"utf8").trim().split("\n").pop();console.log(JSON.parse(l).ts)' "$dr/docs/ai/EVENTS.jsonl")"
  [[ "$stamp_ts" =~ $sec_re ]] || log_fail "the stamped event's own ts must already be second-precision (got: $stamp_ts)"
  sed -i.bak "s/^  run_at_utc: .*/  run_at_utc: $stamp_ts/" "$dr/docs/ai/STATE.yaml" && rm -f "$dr/docs/ai/STATE.yaml.bak"

  (cd "$PROJECT_ROOT" && node .aai/scripts/orchestration-dispatch.mjs --state "$dr/docs/ai/STATE.yaml" --root "$dr" --confirm > "$TEST_DIR/t70d-2.json" 2> "$TEST_DIR/t70d-2.err") || true
  local n2
  n2="$(/usr/bin/grep -c '"event":"validation_verdict"' "$dr/docs/ai/EVENTS.jsonl" 2>/dev/null || true)"
  # NOTE: this arm hand-copies stamp_ts into run_at_utc (sed, above) — it
  # proves the two writers AGREE when given the identical string, not that
  # SECOND-PRECISION TRUNCATION is what makes two INDEPENDENTLY-timed
  # instants agree (validation-round1 B5/M17: this arm still passes if
  # nowIso keeps milliseconds, because it never exercises two real, distinct
  # nowIso() calls). Arm (e) below is the direction pin.
  [[ "$n2" == "1" ]] || log_fail "a same-second verdict must NOT append a second validation_verdict line (got $n2): $(cat "$TEST_DIR/t70d-2.err")"

  # (e) DIRECTION probe (validation-round1 B5/M17; validation-round2 B6;
  # validation-round3 N23; review-dispatch-state-sweep-20260913T221903Z
  # NB-7) — three REAL, INDEPENDENT nowIso() calls (a, b, c) each a real
  # GAP_MS apart (never hand-copied) must land on the SAME wall-clock
  # second for at least one ADJACENT pair. A fixed ~60ms gap crossed a
  # second boundary often enough to be a measured 6.3% false red (19/300,
  # validation-round2 B6). Round 2's fix aligned the pair to a wall-clock
  # second BEFORE sampling, which removed the unconditional false-red rate
  # but only guarded the ALIGNMENT: once `a` was sampled there was no
  # re-sample and no tolerance, so an event-loop stall of more than
  # MARGIN_MS between the two calls could still push the pair across a
  # boundary and false-red (round 3 measured 12%/44%/76% at 100/500/930ms
  # stalls). Sampling a THIRD point and requiring only one of the two
  # ADJACENT pairs to agree tolerates a single stall landing in EITHER gap
  # (the other gap's pair still agrees) without weakening what the arm
  # catches: under a millisecond-precision nowIso (M17) every call differs
  # by real elapsed time regardless of where in the second it lands, so
  # NO pair — adjacent or otherwise — is ever equal, and the mutation still
  # reddens deterministically.
  cat > "$TEST_DIR/t70e-probe.mjs" <<MJS
import { nowIso } from '$PROJECT_ROOT/.aai/scripts/lib/iso-time.mjs';
const GAP_MS = 20;
const MARGIN_MS = 50;
for (let attempt = 0; attempt < 5; attempt++) {
  const remaining = 1000 - (Date.now() % 1000);
  if (remaining >= 2 * GAP_MS + MARGIN_MS) break;
  await new Promise((r) => setTimeout(r, remaining));
}
const a = nowIso();
await new Promise((r) => setTimeout(r, GAP_MS));
const b = nowIso();
await new Promise((r) => setTimeout(r, GAP_MS));
const c = nowIso();
const adjacentSame = (a === b) || (b === c);
console.log(adjacentSame ? 'SAME' : \`DIFFERENT \${a} \${b} \${c}\`);
MJS
  local direction_out
  direction_out="$(node "$TEST_DIR/t70e-probe.mjs")"
  [[ "$direction_out" == "SAME" ]] || log_fail "(e) three real, second-aligned nowIso() calls 20ms apart must have at least one ADJACENT pair second-truncated to the SAME string (got: $direction_out)"

  log_pass "one clock — single nowIso definition + real consumers, second-precision EVENTS.ts + STATE.updated_at_utc, same-second verdict does not re-stamp, direction pinned (TEST-036)"
}

test_071_rguard_predicate_which_file() {  # TEST-037 / Spec-AC-12
  log_info "Test: R-GUARD asks WHICH file — a mktemp fixture writes under the marker, the shipping/another-project STATE refuses, CORE suite green with no scrub (TEST-037)..."

  # (a) a mktemp fixture (outside every repo root) under AAI_ROLE=subagent
  # must WRITE and exit 0.
  local s="$TEST_DIR/t71-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t71-before.yaml"
  st_sub "$s" "$TEST_DIR/t71a.log" set-human-input --required false \
    || log_fail "(a) a mktemp fixture must WRITE under the marker (got refusal): $(cat "$TEST_DIR/t71a.log")"
  cmp -s "$s" "$TEST_DIR/t71-before.yaml" && log_fail "(a) the mktemp fixture must actually CHANGE"

  # (b) THIS repo's own shipping docs/ai/STATE.yaml (read-only probe — never
  # mutated; exit 3 means nothing is even opened) must REFUSE exit 3,
  # byte-identical.
  local real="$PROJECT_ROOT/docs/ai/STATE.yaml"
  [[ -f "$real" ]] || log_skip "(b) no real docs/ai/STATE.yaml present in this worktree to probe"
  cp "$real" "$TEST_DIR/t71-real-before.yaml"
  local ec=0
  st_sub "$real" "$TEST_DIR/t71b.log" set-human-input --required false || ec=$?
  [[ "$ec" == 3 ]] || log_fail "(b) the shipping STATE must refuse exit 3 under the marker (got $ec): $(cat "$TEST_DIR/t71b.log")"
  cmp -s "$real" "$TEST_DIR/t71-real-before.yaml" || log_fail "(b) the shipping STATE must stay byte-identical after the refusal"

  # (c) a SYNTHESIZED second AAI project (its own .aai/scripts/state.mjs
  # sibling to a docs/ai/STATE.yaml) must ALSO refuse exit 3, even though it
  # sits outside THIS repo's own root (arm B, independent of arm A).
  local other="$TEST_DIR/t71-other-project"
  mkdir -p "$other/.aai/scripts/lib" "$other/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/state.mjs" "$other/.aai/scripts/state.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$other/.aai/scripts/round-budget.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$other/.aai/scripts/select-suites.mjs"
  # state.mjs's real ./lib/*.mjs imports (check-vendored-script-deps.mjs,
  # Amendment 21). st_sub() always runs the REAL $PROJECT_ROOT/.aai/scripts/
  # state.mjs (never this copy) — this vendored copy exists only so $other
  # LOOKS like a second real project root — but copied anyway so it stays
  # correct if a future arm ever invokes THIS copy directly.
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$other/.aai/scripts/lib/"
  write_state_fixture "$other/docs/ai/STATE.yaml"
  cp "$other/docs/ai/STATE.yaml" "$TEST_DIR/t71-other-before.yaml"
  ec=0
  st_sub "$other/docs/ai/STATE.yaml" "$TEST_DIR/t71c.log" set-human-input --required false || ec=$?
  [[ "$ec" == 3 ]] || log_fail "(c) a synthesized second project's STATE must refuse exit 3 (got $ec): $(cat "$TEST_DIR/t71c.log")"
  cmp -s "$other/docs/ai/STATE.yaml" "$TEST_DIR/t71-other-before.yaml" || log_fail "(c) the other project's STATE must stay byte-identical after the refusal"

  # (d) the friction measurement itself: a REAL CORE suite, under the marker,
  # with NO env scrub, must exit 0 (measurement 2's RED-today claim flips).
  local d_out="$TEST_DIR/t71d.log"
  local d_ec=0
  (cd "$PROJECT_ROOT" && AAI_ROLE=subagent bash tests/skills/test-aai-check-state.sh > "$d_out" 2>&1) || d_ec=$?
  [[ "$d_ec" == 0 ]] || log_fail "(d) test-aai-check-state.sh must exit 0 under AAI_ROLE=subagent with NO scrub (got $d_ec): $(tail -20 "$d_out")"
  ! grep -q '^FAIL:' "$d_out" || log_fail "(d) test-aai-check-state.sh must carry zero FAIL: lines under the marker: $(grep '^FAIL:' "$d_out")"

  log_pass "R-GUARD asks WHICH file — mktemp fixture writes, shipping/other-project STATE refuses exit 3 byte-identical, CORE suite green with no scrub (TEST-037)"
}

test_078_index_violations_backup_removed_after_cleanup() {  # Copilot, PR #385 bot review, Amendment 27
  log_info "Test: cleanup()'s docs/INDEX.violations.md restore removes its OWN mktemp backup afterward, leaking no stray /tmp file (Copilot PR #385 bot review)..."
  local scratch_root backup_file
  scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/aai-state-t078-root.XXXXXX")"
  mkdir -p "$scratch_root/docs"
  echo "pre-existing violations (must be restored)" > "$scratch_root/docs/INDEX.violations.md"
  backup_file="$(mktemp "${TMPDIR:-/tmp}/aai-state-t078-backup.XXXXXX")"
  echo "backed-up content" > "$backup_file"

  # Run cleanup() in a SUBSHELL with PROJECT_ROOT/TEST_DIR/KEEP_TEST_DIR and
  # the INDEX_VIOLATIONS_REAL_* globals overridden locally, so this never
  # touches the real repo's own docs/INDEX.violations.md or TEST_DIR — the
  # same "existed=1, a real backup file present" branch test_019 arms.
  (
    PROJECT_ROOT="$scratch_root"
    TEST_DIR=""
    KEEP_TEST_DIR=""
    INDEX_VIOLATIONS_REAL_ARMED=1
    INDEX_VIOLATIONS_REAL_EXISTED=1
    INDEX_VIOLATIONS_REAL_BACKUP="$backup_file"
    cleanup
  )

  [[ ! -f "$backup_file" ]] \
    || { rm -rf "$scratch_root" "$backup_file"; log_fail "TEST-078: cleanup() left its mktemp backup behind: $backup_file"; }
  grep -q "backed-up content" "$scratch_root/docs/INDEX.violations.md" \
    || { rm -rf "$scratch_root"; log_fail "TEST-078: cleanup() did not restore the backup's content before removing it"; }

  rm -rf "$scratch_root"
  log_pass "TEST-078: cleanup() restores docs/INDEX.violations.md then removes its own mktemp backup, no stray /tmp file left"
}

# --- strategy-unscoped-from-current-focus (SPEC-0192) -------------------------

test_079_strategy_stamps_focus_ref() {  # SPEC-0192 TEST-001 / Spec-AC-01
  log_info "Test: set-strategy without --ref stamps implementation_strategy.ref_id from current_focus.ref_id (TEST-001)..."
  local s="$TEST_DIR/t79-state.yaml"
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t79.log" set-strategy --selected tdd --source intake --rationale "bind to live focus" \
    || log_fail "TEST-001: set-strategy without --ref must exit 0: $(cat "$TEST_DIR/t79.log")"
  sed -n '/^implementation_strategy:/,/^[a-z]/p' "$s" > "$TEST_DIR/t79-block.txt"
  grep -qE '^  selected: tdd$' "$TEST_DIR/t79-block.txt" || log_fail "TEST-001: selected must be tdd: $(cat "$TEST_DIR/t79-block.txt")"
  grep -qE '^  ref_id: CHANGE-0001$' "$TEST_DIR/t79-block.txt" \
    || log_fail "TEST-001: implementation_strategy.ref_id must equal current_focus.ref_id CHANGE-0001: $(cat "$TEST_DIR/t79-block.txt")"
  ck "$s" "$TEST_DIR/t79-ck.log" || log_fail "TEST-001: check-state after stamp: $(cat "$TEST_DIR/t79-ck.log")"
  log_pass "set-strategy without --ref writes ref_id equal to current_focus.ref_id (TEST-001)"
}

test_080_strategy_ref_mismatch_refused() {  # SPEC-0192 TEST-002 / Spec-AC-02
  log_info "Test: set-strategy --ref A while current_focus.ref_id is B exits 2, names disagrees, byte-identical (TEST-002)..."
  local s="$TEST_DIR/t80-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t80-snapshot.yaml"
  local ec=0
  st "$s" "$TEST_DIR/t80.log" set-strategy --selected tdd --ref ISSUE-0099 || ec=$?
  [[ "$ec" == 2 ]] || log_fail "TEST-002: mismatch must exit 2 (got $ec): $(cat "$TEST_DIR/t80.log")"
  grep -q 'disagrees' "$TEST_DIR/t80.log" || log_fail "TEST-002: stderr must contain disagrees: $(cat "$TEST_DIR/t80.log")"
  grep -q 'ISSUE-0099' "$TEST_DIR/t80.log" || log_fail "TEST-002: stderr must name --ref ISSUE-0099: $(cat "$TEST_DIR/t80.log")"
  grep -q 'CHANGE-0001' "$TEST_DIR/t80.log" || log_fail "TEST-002: stderr must name current_focus.ref_id CHANGE-0001: $(cat "$TEST_DIR/t80.log")"
  cmp -s "$s" "$TEST_DIR/t80-snapshot.yaml" || log_fail "TEST-002: STATE must stay byte-identical after mismatch refusal"
  log_pass "set-strategy --ref mismatch exits 2, names disagrees plus both refs, no write (TEST-002)"
}

test_081_strategy_unbound_refused() {  # SPEC-0192 TEST-003 / Spec-AC-03
  log_info "Test: set-strategy with neither --ref nor current_focus.ref_id exits 2 naming --ref, no write (TEST-003)..."
  local s="$TEST_DIR/t81-state.yaml"
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t81-focus.log" set-focus --type none \
    || log_fail "TEST-003: set-focus --type none must exit 0: $(cat "$TEST_DIR/t81-focus.log")"
  cp "$s" "$TEST_DIR/t81-snapshot.yaml"
  local ec=0
  st "$s" "$TEST_DIR/t81.log" set-strategy --selected loop || ec=$?
  [[ "$ec" == 2 ]] || log_fail "TEST-003: unbound set-strategy must exit 2 (got $ec): $(cat "$TEST_DIR/t81.log")"
  grep -q -- '--ref' "$TEST_DIR/t81.log" || log_fail "TEST-003: stderr must name --ref: $(cat "$TEST_DIR/t81.log")"
  grep -q 'current_focus.ref_id is unset' "$TEST_DIR/t81.log" \
    || log_fail "TEST-003: stderr must say current_focus.ref_id is unset: $(cat "$TEST_DIR/t81.log")"
  cmp -s "$s" "$TEST_DIR/t81-snapshot.yaml" || log_fail "TEST-003: STATE must stay byte-identical after unbound refusal"
  log_pass "set-strategy with no --ref and null focus ref exits 2 naming --ref, no write (TEST-003)"
}

test_082_untested_rationale_and_legacy_ref() {  # SPEC-0192 TEST-007 / Spec-AC-05
  log_info "Test: untested without rationale still exit 2; missing strategy ref_id still honored by lane-gate (TEST-007)..."
  local s="$TEST_DIR/t82-state.yaml"
  write_state_fixture "$s"
  cp "$s" "$TEST_DIR/t82-snapshot.yaml"
  local ec=0
  st "$s" "$TEST_DIR/t82.log" set-strategy --selected untested --source intake || ec=$?
  [[ "$ec" == 2 ]] || log_fail "TEST-007: untested without --rationale must exit 2 (got $ec): $(cat "$TEST_DIR/t82.log")"
  grep -qF 'untested requires a non-empty --rationale' "$TEST_DIR/t82.log" \
    || log_fail "TEST-007: stderr must name untested requires a non-empty --rationale: $(cat "$TEST_DIR/t82.log")"
  cmp -s "$s" "$TEST_DIR/t82-snapshot.yaml" || log_fail "TEST-007: STATE must stay byte-identical after untested-without-rationale"

  local fx="$TEST_DIR/t82-lane"
  mkdir -p "$fx/docs/specs" "$fx/docs/ai" "$fx/tests/skills" "$fx/.aai/system" "$fx/.aai/scripts"
  printf -- '---\nid: fx\nstatus: implementing\nceremony_level: 0\n---\n\nbody\n' > "$fx/docs/specs/SPEC-DRAFT-fx.md"
  printf 'implementation_strategy:\n  selected: untested\n  source: intake\n' > "$fx/docs/ai/STATE.yaml"
  cat > "$fx/tests/skills/suite-map.yaml" <<'YAML'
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
YAML
  cat > "$fx/docs/ai/docs-audit.yaml" <<'YAML'
protected_paths_l3:
  - .aai/scripts/state.mjs
YAML
  cat > "$fx/.aai/system/PROFILES.yaml" <<'YAML'
core:
  - .aai/scripts/close-work-item.mjs
extended:
  - .aai/scripts/one.mjs
YAML
  printf 'docs/x.md\n' > "$fx/files.txt"
  local lane_out
  lane_out="$(node "$PROJECT_ROOT/.aai/scripts/lane-gate.mjs" --repo-root "$fx" --spec "$fx/docs/specs/SPEC-DRAFT-fx.md" --state "$fx/docs/ai/STATE.yaml" --files-from "$fx/files.txt" --max-files 5 2>&1)" \
    || log_fail "TEST-007: lane-gate must exit 0: $lane_out"
  assert_payload_has_line "$lane_out" "LANE fast" \
    "TEST-007: missing strategy ref_id must still honor untested as fast"
  assert_payload_line_matches "$lane_out" '^strategy=untested ok$' \
    "TEST-007: missing ref_id must print strategy=untested ok"
  log_pass "untested without rationale still exit 2; missing ref_id still honored by lane-gate (TEST-007)"
}

test_083_intake_ref_binds_when_focus_unset() {  # SPEC-0192 TEST-008 / Spec-AC-07
  log_info "Test: intake set-strategy --ref NEW with unset focus then Planning set-focus NEW keeps matching stamp (TEST-008)..."
  local s="$TEST_DIR/t83-state.yaml"
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t83-clear.log" set-focus --type none \
    || log_fail "TEST-008: set-focus --type none must exit 0: $(cat "$TEST_DIR/t83-clear.log")"
  st "$s" "$TEST_DIR/t83-strat.log" set-strategy --selected tdd --source intake \
    --rationale "intake of NEW before Planning set-focus" --ref ISSUE-0086 \
    || log_fail "TEST-008: intake --ref with unset focus must exit 0: $(cat "$TEST_DIR/t83-strat.log")"
  sed -n '/^implementation_strategy:/,/^[a-z]/p' "$s" > "$TEST_DIR/t83-block1.txt"
  grep -qE '^  selected: tdd$' "$TEST_DIR/t83-block1.txt" \
    || log_fail "TEST-008: selected must be tdd after intake bind: $(cat "$TEST_DIR/t83-block1.txt")"
  grep -qE '^  source: intake$' "$TEST_DIR/t83-block1.txt" \
    || log_fail "TEST-008: source must be intake: $(cat "$TEST_DIR/t83-block1.txt")"
  grep -qE '^  ref_id: ISSUE-0086$' "$TEST_DIR/t83-block1.txt" \
    || log_fail "TEST-008: implementation_strategy.ref_id must equal --ref ISSUE-0086: $(cat "$TEST_DIR/t83-block1.txt")"
  st "$s" "$TEST_DIR/t83-focus.log" set-focus --type intake_issue --ref ISSUE-0086 \
    --path docs/issues/ISSUE-0086.md \
    || log_fail "TEST-008: Planning set-focus to NEW must exit 0: $(cat "$TEST_DIR/t83-focus.log")"
  sed -n '/^implementation_strategy:/,/^[a-z]/p' "$s" > "$TEST_DIR/t83-block2.txt"
  grep -qE '^  ref_id: ISSUE-0086$' "$TEST_DIR/t83-block2.txt" \
    || log_fail "TEST-008: set-focus must not clear the intake stamp: $(cat "$TEST_DIR/t83-block2.txt")"
  grep -qE '^  selected: tdd$' "$TEST_DIR/t83-block2.txt" \
    || log_fail "TEST-008: selected must stay tdd after set-focus: $(cat "$TEST_DIR/t83-block2.txt")"
  ck "$s" "$TEST_DIR/t83-ck.log" || log_fail "TEST-008: check-state after intake-then-focus: $(cat "$TEST_DIR/t83-ck.log")"
  log_pass "intake --ref with unset focus then set-focus NEW keeps matching stamp (TEST-008)"
}

# --- worktree-decision-bound-to-ride -------------------------------------------

# wt_block <state-file>: the worktree block.
wt_block() { sed -n '/^worktree:/,/^[a-z]/p' "$1"; }

test_084_worktree_decision_records_ride() {  # spec-worktree-decision-bound-to-ride TEST-001 / Spec-AC-01
  log_info "Test: set-worktree --user-decision stamps worktree.ref_id (TEST-001)..."
  local s="$TEST_DIR/t84-state.yaml" d
  for d in worktree inline waived; do
    write_state_fixture "$s"
    st "$s" "$TEST_DIR/t84.log" set-worktree --user-decision "$d" || log_fail "TEST-001: $d must exit 0: $(cat "$TEST_DIR/t84.log")"
    wt_block "$s" > "$TEST_DIR/t84-block.txt"
    grep -qxF "  user_decision: $d" "$TEST_DIR/t84-block.txt" || log_fail "TEST-001: $d not recorded: $(cat "$TEST_DIR/t84-block.txt")"
    grep -qxF '  ref_id: CHANGE-0001' "$TEST_DIR/t84-block.txt" || log_fail "TEST-001: $d must record the focused ride: $(cat "$TEST_DIR/t84-block.txt")"
  done
  ck "$s" "$TEST_DIR/t84-ck.log" || log_fail "TEST-001: check-state after the stamp: $(cat "$TEST_DIR/t84-ck.log")"

  # A recommendation-only call for the next ride leaves the decision and its ride alone.
  st "$s" "$TEST_DIR/t84.log" set-focus --type intake_issue --ref ISSUE-0099 --path docs/issues/ISSUE-0099.md || log_fail "TEST-001: set-focus: $(cat "$TEST_DIR/t84.log")"
  st "$s" "$TEST_DIR/t84.log" set-worktree --recommendation required || log_fail "TEST-001: recommendation-only must exit 0: $(cat "$TEST_DIR/t84.log")"
  wt_block "$s" > "$TEST_DIR/t84-block.txt"
  grep -qxF '  user_decision: waived' "$TEST_DIR/t84-block.txt" || log_fail "TEST-001: recommendation-only changed the decision: $(cat "$TEST_DIR/t84-block.txt")"
  grep -qxF '  ref_id: CHANGE-0001' "$TEST_DIR/t84-block.txt" || log_fail "TEST-001: recommendation-only moved the decision to another ride: $(cat "$TEST_DIR/t84-block.txt")"

  # undecided is no decision: it needs no ride and names none.
  st "$s" "$TEST_DIR/t84.log" set-focus --type none || log_fail "TEST-001: clear focus: $(cat "$TEST_DIR/t84.log")"
  st "$s" "$TEST_DIR/t84.log" set-worktree --user-decision undecided || log_fail "TEST-001: undecided with no focus must exit 0: $(cat "$TEST_DIR/t84.log")"
  wt_block "$s" > "$TEST_DIR/t84-block.txt"
  grep -qxF '  ref_id: null' "$TEST_DIR/t84-block.txt" || log_fail "TEST-001: undecided must null the ride: $(cat "$TEST_DIR/t84-block.txt")"

  # An explicit --ref binds when nothing is in focus.
  st "$s" "$TEST_DIR/t84.log" set-worktree --user-decision inline --ref ISSUE-0086 || log_fail "TEST-001: --ref with no focus must exit 0: $(cat "$TEST_DIR/t84.log")"
  wt_block "$s" > "$TEST_DIR/t84-block.txt"
  grep -qxF '  ref_id: ISSUE-0086' "$TEST_DIR/t84-block.txt" || log_fail "TEST-001: --ref must be recorded: $(cat "$TEST_DIR/t84-block.txt")"
  log_pass "every worktree decision records its ride; undecided names none; a recommendation moves nothing (TEST-001)"
}

test_085_worktree_decision_unresolved_ride_refused() {  # TEST-002 / Spec-AC-01
  log_info "Test: set-worktree refuses a decision without a resolvable ride (TEST-002)..."
  local s="$TEST_DIR/t85-state.yaml" snap="$TEST_DIR/t85-snapshot.yaml" lg="$TEST_DIR/t85.log" ec
  write_state_fixture "$s"
  cp "$s" "$snap"
  ec=0; st "$s" "$lg" set-worktree --user-decision inline --ref ISSUE-0099 || ec=$?
  [[ "$ec" == 2 ]] || log_fail "TEST-002: a ref that is not in focus must exit 2 (got $ec): $(cat "$lg")"
  grep -qF -- '--ref ISSUE-0099 disagrees with current_focus.ref_id CHANGE-0001' "$lg" || log_fail "TEST-002: the refusal must name both refs: $(cat "$lg")"
  cmp -s "$s" "$snap" || log_fail "TEST-002: the ref mismatch wrote STATE"
  for args in "--ref CHANGE-0001 --recommendation required" "--ref CHANGE-0001 --user-decision undecided" "--ref CHANGE-0001"; do
    ec=0
    # shellcheck disable=SC2086
    st "$s" "$lg" set-worktree $args || ec=$?
    [[ "$ec" == 2 ]] || log_fail "TEST-002: '$args' must exit 2 (got $ec): $(cat "$lg")"
    grep -qF 'user-decision' "$lg" || log_fail "TEST-002: '$args' must name --user-decision: $(cat "$lg")"
    cmp -s "$s" "$snap" || log_fail "TEST-002: '$args' wrote STATE"
  done
  st "$s" "$lg" set-focus --type none || log_fail "TEST-002: clear focus: $(cat "$lg")"
  cp "$s" "$snap"
  ec=0; st "$s" "$lg" set-worktree --user-decision worktree || ec=$?
  [[ "$ec" == 2 ]] || log_fail "TEST-002: no focus and no --ref must exit 2 (got $ec): $(cat "$lg")"
  grep -qF -- '--ref is required when current_focus.ref_id is unset' "$lg" || log_fail "TEST-002: the refusal must name --ref: $(cat "$lg")"
  ec=0; st "$s" "$lg" set-worktree --user-decision worktree --ref null || ec=$?
  [[ "$ec" == 2 ]] || log_fail "TEST-002: --ref null must exit 2 (got $ec): $(cat "$lg")"
  cmp -s "$s" "$snap" || log_fail "TEST-002: an unresolved ride wrote STATE"
  log_pass "a decision without a resolvable ride, or a ref without a decision, exits 2 and writes nothing (TEST-002)"
}

test_086_worktree_block_both_shapes_valid() {  # TEST-011 / Spec-AC-05
  log_info "Test: check-state accepts the worktree block with and without ref_id (TEST-011)..."
  local s="$TEST_DIR/t86-state.yaml" fresh="$TEST_DIR/t86-fresh"
  write_state_fixture "$s"
  qgrep -q '^  ref_id:' <<< "$(wt_block "$s")" && log_fail "TEST-011: the old-shape fixture must have no worktree.ref_id"
  ck "$s" "$TEST_DIR/t86.log" || log_fail "TEST-011: the old shape must pass: $(cat "$TEST_DIR/t86.log")"
  awk '/^worktree:/ {print; print "  ref_id: CHANGE-0001"; next} {print}' "$s" > "$s.new"
  ck "$s.new" "$TEST_DIR/t86.log" || log_fail "TEST-011: the new shape must pass: $(cat "$TEST_DIR/t86.log")"
  mkdir -p "$fresh/docs/ai" "$fresh/.aai/templates"
  cp "$PROJECT_ROOT/.aai/templates/STATE_TEMPLATE.yaml" "$fresh/.aai/templates/"
  (cd "$fresh" && node "$PROJECT_ROOT/.aai/scripts/check-state.mjs" --repair) > "$TEST_DIR/t86.log" 2>&1 || log_fail "TEST-011: --repair: $(cat "$TEST_DIR/t86.log")"
  grep -qxF '  ref_id: null' <<< "$(wt_block "$fresh/docs/ai/STATE.yaml")" || log_fail "TEST-011: a fresh STATE must carry worktree.ref_id: null: $(wt_block "$fresh/docs/ai/STATE.yaml")"
  log_pass "both worktree shapes pass check-state and a fresh STATE carries ref_id: null (TEST-011)"
}

test_087_worktree_gate_canon_names_ride() {  # TEST-012 / Spec-AC-01
  log_info "Test: the canon that states the worktree gate names worktree.ref_id (TEST-012)..."
  local f
  for f in ROLE_COMMON.md SKILL_WORKTREE.prompt.md SKILL_CHECK_STATE.prompt.md SKILL_CODE_REVIEW.prompt.md; do
    grep -qF 'worktree.ref_id' "$PROJECT_ROOT/.aai/$f" || log_fail "TEST-012: .aai/$f must name worktree.ref_id"
  done
  grep -qF 'user_decision / ref_id (the ride)' "$PROJECT_ROOT/.aai/STATE_FALLBACK.md" || log_fail "TEST-012: STATE_FALLBACK must list ref_id beside user_decision"
  grep -qF 'user_decision: undecided, ref_id: null' "$PROJECT_ROOT/.aai/STATE_FALLBACK.md" || log_fail "TEST-012: the STATE_FALLBACK flush reset must null the ride"
  log_pass "the worktree gate canon binds the decision to its ride (TEST-012)"
}

test_077_rguard_directory_symlink() {  # TEST-039 / Spec-AC-12 (validation-round1 B1)
  log_info "Test: R-GUARD judges a --state path's REAL directory target, not its spelling — a directory symlink into the repo's docs/ai is refused byte-identically, a plain .. traversal into the repo still refuses, a symlink to a scratch dir is allowed, and a not-yet-existing scratch leaf is allowed through the guard (TEST-039)..."

  # (a) a DIRECTORY symlink whose target is THIS repo's own docs/ai must be
  # refused exit 3, with the real shipping STATE byte-identical before/after.
  # Pre-B1-fix, isGuardedStatePath resolved with path.resolve() only (no
  # fs.realpathSync), so this spelling read as an outside-root scratch path
  # and the rename (state-engine.mjs writeState, same-dir tmp+rename) landed
  # on the real file through the link.
  local real="$PROJECT_ROOT/docs/ai/STATE.yaml"
  if [[ -f "$real" ]]; then
    cp "$real" "$TEST_DIR/t77-real-before.yaml"
    mkdir -p "$TEST_DIR/t77-fake/docs"
    ln -s "$PROJECT_ROOT/docs/ai" "$TEST_DIR/t77-fake/docs/ai"
    local ec=0
    st_sub "$TEST_DIR/t77-fake/docs/ai/STATE.yaml" "$TEST_DIR/t77a.log" set-human-input --required false || ec=$?
    [[ "$ec" == 3 ]] || log_fail "(a) a directory symlink into the repo's docs/ai must refuse exit 3 (got $ec): $(cat "$TEST_DIR/t77a.log")"
    grep -qi 'single-writer' "$TEST_DIR/t77a.log" || log_fail "(a) the refusal must name the single-writer rule: $(cat "$TEST_DIR/t77a.log")"
    cmp -s "$real" "$TEST_DIR/t77-real-before.yaml" || log_fail "(a) the real shipping STATE must stay byte-identical after the symlink attempt"
  else
    log_info "(a) no real docs/ai/STATE.yaml present in this worktree to probe — skipping that arm"
  fi

  # (b) a plain relative path with a `..` segment that resolves (by spelling
  # alone, no symlink involved) into the repo root must still refuse exit 3 —
  # a regression control that Arm A's ordinary case survived the realpath fix.
  local ec2=0
  st_sub "tests/../docs/ai/STATE.yaml" "$TEST_DIR/t77b.log" set-human-input --required false || ec2=$?
  [[ "$ec2" == 3 ]] || log_fail "(b) a .. traversal spelling into the repo root must refuse exit 3 (got $ec2): $(cat "$TEST_DIR/t77b.log")"

  # (c) a directory symlink whose target is an ordinary SCRATCH dir (outside
  # every project root, no sibling state.mjs) must still be ALLOWED — the fix
  # judges the target, it does not refuse every symlink.
  mkdir -p "$TEST_DIR/t77-real-scratch"
  write_state_fixture "$TEST_DIR/t77-real-scratch/STATE.yaml"
  cp "$TEST_DIR/t77-real-scratch/STATE.yaml" "$TEST_DIR/t77c-before.yaml"
  ln -s "$TEST_DIR/t77-real-scratch" "$TEST_DIR/t77-scratch-link"
  st_sub "$TEST_DIR/t77-scratch-link/STATE.yaml" "$TEST_DIR/t77c.log" set-human-input --required false \
    || log_fail "(c) a symlink to a scratch dir must be ALLOWED under the marker (got refusal): $(cat "$TEST_DIR/t77c.log")"
  cmp -s "$TEST_DIR/t77-real-scratch/STATE.yaml" "$TEST_DIR/t77c-before.yaml" && log_fail "(c) the scratch fixture (through the symlink) must actually CHANGE"

  # (d) a scratch path whose LEAF does not exist yet (parent dir real, no
  # symlink) must pass through the guard unrefused — it fails later with the
  # ordinary "STATE file not found", never the single-writer message. Proves
  # realpathDirTarget's ENOENT fallback does not crash or misfire on a
  # not-yet-created fixture.
  local ec3=0
  st_sub "$TEST_DIR/t77-real-scratch/NEWFILE.yaml" "$TEST_DIR/t77d.log" set-human-input --required false || ec3=$?
  [[ "$ec3" == 2 ]] || log_fail "(d) a nonexistent scratch leaf must fall through to the ordinary not-found refusal, exit 2 (got $ec3): $(cat "$TEST_DIR/t77d.log")"
  grep -qi 'single-writer' "$TEST_DIR/t77d.log" && log_fail "(d) a nonexistent scratch leaf must NOT be caught by the single-writer guard: $(cat "$TEST_DIR/t77d.log")"

  log_pass "R-GUARD follows a directory symlink to its real target — repo symlink refused byte-identical, .. traversal control refused, scratch symlink allowed, nonexistent scratch leaf unrefused (TEST-039)"
}

test_072_focus_retarget_no_residue() {  # TEST-032 / Spec-AC-01
  log_info "Test: set-focus --type retarget rewrites ALL FOUR current_focus fields (spec_path included); set-phase --spec-path refreshes it for the focused ref (TEST-032)..."

  # (a) a fixture carrying ref A + spec A, retargeted to a NEW ref B with NO
  # --spec-path: all four fields name the new scope, spec_path is null — the
  # previous scope's spec_path must NOT survive.
  local s="$TEST_DIR/t72-state.yaml"
  write_state_fixture "$s"   # current_focus: ref_id CHANGE-0001, spec_path SPEC-0001-fixture.md
  grep -qE '^  spec_path: docs/specs/SPEC-0001-fixture.md$' "$s" \
    || log_fail "fixture precondition: current_focus.spec_path must start non-null"
  st "$s" "$TEST_DIR/t72a.log" set-focus --type intake_issue --ref ISSUE-0099 --path docs/issues/ISSUE-0099-fixture.md \
    || log_fail "(a) retarget set-focus must exit 0: $(cat "$TEST_DIR/t72a.log")"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" > "$TEST_DIR/t72a-block.txt"
  grep -qE '^  type: intake_issue$' "$TEST_DIR/t72a-block.txt" || log_fail "(a) current_focus.type must be the new type"
  grep -qE '^  ref_id: ISSUE-0099$' "$TEST_DIR/t72a-block.txt" || log_fail "(a) current_focus.ref_id must be the new ref"
  grep -qE '^  primary_path: docs/issues/ISSUE-0099-fixture.md$' "$TEST_DIR/t72a-block.txt" \
    || log_fail "(a) current_focus.primary_path must be the new path"
  grep -qE '^  spec_path: null$' "$TEST_DIR/t72a-block.txt" \
    || log_fail "(a) current_focus.spec_path must be null — the PREVIOUS scope's spec_path must not survive a retarget: $(cat "$TEST_DIR/t72a-block.txt")"
  ck "$s" "$TEST_DIR/t72a-ck.log" || log_fail "(a) check-state after retarget: $(cat "$TEST_DIR/t72a-ck.log")"

  # (b) a retarget WITH --spec-path names the new spec_path.
  st "$s" "$TEST_DIR/t72b.log" set-focus --type intake_change --ref CHANGE-0050 --path docs/issues/CHANGE-0050-fixture.md \
    --spec-path docs/specs/SPEC-0050-fixture.md \
    || log_fail "(b) retarget with --spec-path must exit 0: $(cat "$TEST_DIR/t72b.log")"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" | qgrep -qE '^  spec_path: docs/specs/SPEC-0050-fixture.md$' \
    || log_fail "(b) current_focus.spec_path must be the newly-passed --spec-path"
  ck "$s" "$TEST_DIR/t72b-ck.log" || log_fail "(b) check-state after retarget+spec-path: $(cat "$TEST_DIR/t72b-ck.log")"

  # (c) set-phase --ref <focused-ref> --spec-path Q refreshes current_focus.spec_path
  # to Q (the documented two-call Planning sequence: set-focus then set-phase --spec-path).
  st "$s" "$TEST_DIR/t72c.log" set-phase --ref CHANGE-0050 --phase implementation --spec-path docs/specs/SPEC-0050-v2.md \
    || log_fail "(c) set-phase --spec-path for the focused ref must exit 0: $(cat "$TEST_DIR/t72c.log")"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" | qgrep -qE '^  spec_path: docs/specs/SPEC-0050-v2\.md$' \
    || log_fail "(c) current_focus.spec_path must equal the set-phase --spec-path value for the focused ref: $(sed -n '/^current_focus:/,/^[a-z]/p' "$s")"
  ck "$s" "$TEST_DIR/t72c-ck.log" || log_fail "(c) check-state after set-phase --spec-path: $(cat "$TEST_DIR/t72c-ck.log")"

  # (c-control) set-phase --spec-path for a DIFFERENT (non-focused) ref must
  # NOT touch current_focus.spec_path.
  st "$s" "$TEST_DIR/t72d.log" set-phase --ref ISSUE-0099 --phase planning --status planned --spec-path docs/specs/SPEC-0099-other.md \
    || log_fail "(c-control) set-phase for a non-focused ref must exit 0: $(cat "$TEST_DIR/t72d.log")"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" | qgrep -qE '^  spec_path: docs/specs/SPEC-0050-v2\.md$' \
    || log_fail "(c-control) current_focus.spec_path must be UNCHANGED by a set-phase call for a different ref: $(sed -n '/^current_focus:/,/^[a-z]/p' "$s")"

  log_pass "set-focus retarget rewrites all four current_focus fields (spec_path nulled unless passed); set-phase --spec-path refreshes it ONLY for the focused ref (TEST-032)"
}

test_073_append_run_usage_basis() {  # TEST-034 / Spec-AC-05
  log_info "Test: append-run derives usage_basis — field/note/absent, exactly one stderr line on absent, malformed marker falls to absent (TEST-034)..."
  local s="$TEST_DIR/t73-state.yaml"
  write_state_fixture "$s"
  capture_now

  # (a) --tokens-total given -> usage_basis: field.
  st "$s" "$TEST_DIR/t73a.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$NOW_UTC" \
    --tokens-in 10 --tokens-out 5 --tokens-total 4242 \
    || log_fail "(a) append-run --tokens-total must exit 0: $(cat "$TEST_DIR/t73a.log")"
  sed -n '/^    CHANGE-0001:$/,$p' "$s" | qgrep -qE '^ {10}usage_basis: field$' \
    || log_fail "(a) usage_basis must be field when --tokens-total is given: $(cat "$s")"

  # (b) no --tokens-total, but --note carries a well-formed usage_total_tokens
  # marker -> usage_basis: note.
  st "$s" "$TEST_DIR/t73b.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$NOW_UTC" \
    --tokens-in 10 --tokens-out 5 --note "usage_total_tokens=999 done" \
    || log_fail "(b) append-run with a note marker must exit 0: $(cat "$TEST_DIR/t73b.log")"
  tail -20 "$s" | qgrep -qE '^ {10}usage_basis: note$' \
    || sed -n '/^    CHANGE-0001:$/,$p' "$s" | tail -20 | qgrep -qE '^ {10}usage_basis: note$' \
    || log_fail "(b) usage_basis must be note when only the --note marker carries the total: $(cat "$s")"

  # (c) neither --tokens-total nor a note marker -> usage_basis: absent, exit
  # 0, EXACTLY ONE stderr line naming ref+role (isolated from the unrelated
  # tokens_in/out warning by passing both here).
  local c_ec=0
  st "$s" "$TEST_DIR/t73c.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$NOW_UTC" \
    --tokens-in 10 --tokens-out 5 --note "no marker here" || c_ec=$?
  [[ "$c_ec" == 0 ]] || log_fail "(c) append-run with no usage source must still exit 0 (got $c_ec): $(cat "$TEST_DIR/t73c.log")"
  tail -20 "$s" | qgrep -qE '^ {10}usage_basis: absent$' \
    || log_fail "(c) usage_basis must be absent when neither source is present: $(cat "$s")"
  local wlines
  wlines="$(grep -c 'usage_basis absent' "$TEST_DIR/t73c.log" || true)"
  [[ "$wlines" == "1" ]] || log_fail "(c) exactly one usage_basis-absent stderr line expected (got $wlines): $(cat "$TEST_DIR/t73c.log")"
  grep -qF 'CHANGE-0001' "$TEST_DIR/t73c.log" || log_fail "(c) the warning must name the ref"
  grep -qF 'role=Planning' "$TEST_DIR/t73c.log" || log_fail "(c) the warning must name the role"

  # (d) a MALFORMED marker (bad value / wrong key) falls to absent, never note.
  st "$s" "$TEST_DIR/t73d.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$NOW_UTC" \
    --tokens-in 10 --tokens-out 5 --note "usage_total_tokens=notanumber" \
    || log_fail "(d) append-run with a malformed marker must exit 0: $(cat "$TEST_DIR/t73d.log")"
  tail -20 "$s" | qgrep -qE '^ {10}usage_basis: absent$' \
    || log_fail "(d) a malformed usage_total_tokens marker must fall to absent, never note: $(cat "$s")"

  ck "$s" "$TEST_DIR/t73-ck.log" || log_fail "check-state after all append-run arms: $(cat "$TEST_DIR/t73-ck.log")"
  log_pass "append-run derives usage_basis field/note/absent, exactly one absent-stderr line naming ref+role, malformed marker falls to absent (TEST-034)"
}

test_074_amend_run() {  # TEST-035 / Spec-AC-06
  log_info "Test: amend-run fills a usage_basis hole once, refuses on an already-numeric tokens_total, ambiguous match count, or zero matches (TEST-035)..."
  local s="$TEST_DIR/t74-state.yaml"
  write_state_fixture "$s"

  # (a) one matching run with NO tokens_total (a hole) -> amended: writes the
  # number, flips usage_basis to field, adds amended_at_utc.
  local started_a="2026-08-01T10:00:00Z"
  st "$s" "$TEST_DIR/t74a0.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$started_a" \
    --tokens-in 1 --tokens-out 1 \
    || log_fail "(a) fixture append-run must exit 0: $(cat "$TEST_DIR/t74a0.log")"
  st "$s" "$TEST_DIR/t74a1.log" amend-run --ref CHANGE-0001 --role Planning --started "$started_a" --tokens-total 777 \
    || log_fail "(a) amend-run on a matching hole must exit 0: $(cat "$TEST_DIR/t74a1.log")"
  sed -n "/started_utc: $started_a/,/^ {8}- role:\|^ {6}[a-z]/p" "$s" > "$TEST_DIR/t74a-entry.txt"
  grep -qE '^ {10}tokens_total: 777$' "$TEST_DIR/t74a-entry.txt" || log_fail "(a) tokens_total must be written as 777: $(cat "$TEST_DIR/t74a-entry.txt")"
  grep -qE '^ {10}usage_basis: field$' "$TEST_DIR/t74a-entry.txt" || log_fail "(a) usage_basis must flip to field: $(cat "$TEST_DIR/t74a-entry.txt")"
  grep -qE '^ {10}amended_at_utc: ' "$TEST_DIR/t74a-entry.txt" || log_fail "(a) amended_at_utc must be added: $(cat "$TEST_DIR/t74a-entry.txt")"
  ck "$s" "$TEST_DIR/t74a-ck.log" || log_fail "(a) check-state after amend: $(cat "$TEST_DIR/t74a-ck.log")"

  # (b) a SECOND amend-run against the now-numeric run must exit 2, STATE
  # byte-identical, message naming the existing value.
  cp "$s" "$TEST_DIR/t74b-snapshot.yaml"
  local ec=0
  st "$s" "$TEST_DIR/t74b.log" amend-run --ref CHANGE-0001 --role Planning --started "$started_a" --tokens-total 999 || ec=$?
  [[ "$ec" == 2 ]] || log_fail "(b) amend-run on an already-numeric run must exit 2 (got $ec): $(cat "$TEST_DIR/t74b.log")"
  cmp -s "$s" "$TEST_DIR/t74b-snapshot.yaml" || log_fail "(b) STATE must stay byte-identical after the already-numeric refusal"
  grep -qF '777' "$TEST_DIR/t74b.log" || log_fail "(b) the refusal must name the existing value 777: $(cat "$TEST_DIR/t74b.log")"

  # (c) two runs sharing role+started -> ambiguous, exit 2 naming the count.
  local s2="$TEST_DIR/t74c-state.yaml" started_c="2026-08-02T10:00:00Z"
  write_state_fixture "$s2"
  st "$s2" "$TEST_DIR/t74c0.log" append-run --ref CHANGE-0001 --role Remediation --model m --started "$started_c" --tokens-in 1 --tokens-out 1 \
    || log_fail "(c) fixture append-run #1 must exit 0: $(cat "$TEST_DIR/t74c0.log")"
  st "$s2" "$TEST_DIR/t74c1.log" append-run --ref CHANGE-0001 --role Remediation --model m2 --started "$started_c" --tokens-in 2 --tokens-out 2 \
    || log_fail "(c) fixture append-run #2 must exit 0: $(cat "$TEST_DIR/t74c1.log")"
  cp "$s2" "$TEST_DIR/t74c-snapshot.yaml"
  ec=0
  st "$s2" "$TEST_DIR/t74c2.log" amend-run --ref CHANGE-0001 --role Remediation --started "$started_c" --tokens-total 5 || ec=$?
  [[ "$ec" == 2 ]] || log_fail "(c) amend-run against 2 matches must exit 2 (got $ec): $(cat "$TEST_DIR/t74c2.log")"
  cmp -s "$s2" "$TEST_DIR/t74c-snapshot.yaml" || log_fail "(c) STATE must stay byte-identical after the ambiguous-match refusal"
  grep -qF '2' "$TEST_DIR/t74c2.log" || log_fail "(c) the refusal must name the match count (2): $(cat "$TEST_DIR/t74c2.log")"

  # (d) zero matches -> exit 2 naming zero, STATE byte-identical.
  local s3="$TEST_DIR/t74d-state.yaml"
  write_state_fixture "$s3"
  cp "$s3" "$TEST_DIR/t74d-snapshot.yaml"
  ec=0
  st "$s3" "$TEST_DIR/t74d.log" amend-run --ref CHANGE-0001 --role Planning --started "2030-01-01T00:00:00Z" --tokens-total 5 || ec=$?
  [[ "$ec" == 2 ]] || log_fail "(d) amend-run against zero matches must exit 2 (got $ec): $(cat "$TEST_DIR/t74d.log")"
  cmp -s "$s3" "$TEST_DIR/t74d-snapshot.yaml" || log_fail "(d) STATE must stay byte-identical after the zero-match refusal"
  grep -qF '0' "$TEST_DIR/t74d.log" || log_fail "(d) the refusal must name zero matches: $(cat "$TEST_DIR/t74d.log")"

  # (e) Round 6 (Codex P2, fu-amend-run-overwrite-note-basis-number): a run
  # whose usage already came from a --note marker (usage_basis: note,
  # tokens_total ABSENT — D5's own emission rule) must be refused exactly
  # like an already-numeric tokens_total is in (b) — filling is for an
  # absent hole only, not for overriding a note-derived number. STATE must
  # stay byte-identical, and the note text (999) must survive untouched.
  local s4="$TEST_DIR/t74e-state.yaml" started_e="2026-08-03T10:00:00Z"
  write_state_fixture "$s4"
  st "$s4" "$TEST_DIR/t74e0.log" append-run --ref CHANGE-0001 --role Planning --model m --started "$started_e" \
    --tokens-in 1 --tokens-out 1 --note "usage_total_tokens=999 done" \
    || log_fail "(e) fixture append-run with a note marker must exit 0: $(cat "$TEST_DIR/t74e0.log")"
  sed -n "/started_utc: $started_e/,/^ {8}- role:\|^ {6}[a-z]/p" "$s4" > "$TEST_DIR/t74e-entry-before.txt"
  grep -qE '^ {10}usage_basis: note$' "$TEST_DIR/t74e-entry-before.txt" \
    || log_fail "(e) fixture run must carry usage_basis: note before the amend attempt: $(cat "$TEST_DIR/t74e-entry-before.txt")"
  cp "$s4" "$TEST_DIR/t74e-snapshot.yaml"
  ec=0
  st "$s4" "$TEST_DIR/t74e1.log" amend-run --ref CHANGE-0001 --role Planning --started "$started_e" --tokens-total 4321 || ec=$?
  [[ "$ec" == 2 ]] || log_fail "(e) amend-run against a note-basis run must exit 2 (got $ec): $(cat "$TEST_DIR/t74e1.log")"
  cmp -s "$s4" "$TEST_DIR/t74e-snapshot.yaml" || log_fail "(e) STATE must stay byte-identical after the note-basis refusal"
  grep -qi 'usage_basis' "$TEST_DIR/t74e1.log" || log_fail "(e) the refusal must name usage_basis/note: $(cat "$TEST_DIR/t74e1.log")"
  grep -qi 'note' "$TEST_DIR/t74e1.log" || log_fail "(e) the refusal must name the note basis: $(cat "$TEST_DIR/t74e1.log")"

  log_pass "amend-run fills a hole once (usage_basis->field, amended_at_utc added); refuses already-numeric/ambiguous/zero-match/note-basis, byte-identical (TEST-035)"
}

test_075_clear_focus() {  # TEST-033 / Spec-AC-03
  log_info "Test: clear-focus nulls current_focus and closes the ref's work item; refuses on a --ref mismatch; phase closed survives check-state (TEST-033)..."
  local s="$TEST_DIR/t75-state.yaml"
  write_state_fixture "$s"   # current_focus.ref_id CHANGE-0001, work item status in_progress
  st "$s" "$TEST_DIR/t75a-stamp.log" set-code-review --required true --status not_run --scope "a.mjs b.mjs" --base-ref main \
    || log_fail "(fixture) set-code-review must stamp scope_ref_id: $(cat "$TEST_DIR/t75a-stamp.log")"
  grep -qE '^  scope_ref_id: CHANGE-0001$' "$s" || log_fail "(fixture) scope_ref_id must read CHANGE-0001 before clear-focus"

  # (a) clear-focus --ref CHANGE-0001 (matches current_focus.ref_id).
  st "$s" "$TEST_DIR/t75a.log" clear-focus --ref CHANGE-0001 \
    || log_fail "(a) clear-focus on the matching ref must exit 0: $(cat "$TEST_DIR/t75a.log")"
  sed -n '/^current_focus:/,/^[a-z]/p' "$s" > "$TEST_DIR/t75a-focus.txt"
  grep -qE '^  type: none$' "$TEST_DIR/t75a-focus.txt" || log_fail "(a) current_focus.type must be none: $(cat "$TEST_DIR/t75a-focus.txt")"
  grep -qE '^  ref_id: null$' "$TEST_DIR/t75a-focus.txt" || log_fail "(a) current_focus.ref_id must be null: $(cat "$TEST_DIR/t75a-focus.txt")"
  # (a2) validation round 6 NB-5 (PR #382): the retired scope's provenance
  # stamp code_review.scope_ref_id must not outlive the focus it names.
  sed -n '/^code_review:/,/^[a-z]/p' "$s" > "$TEST_DIR/t75a-review.txt"
  grep -qE '^  scope_ref_id: null$' "$TEST_DIR/t75a-review.txt" || log_fail "(a2) code_review.scope_ref_id must be null after clear-focus: $(cat "$TEST_DIR/t75a-review.txt")"
  grep -qE '^  primary_path: null$' "$TEST_DIR/t75a-focus.txt" || log_fail "(a) current_focus.primary_path must be null: $(cat "$TEST_DIR/t75a-focus.txt")"
  grep -qE '^  spec_path: null$' "$TEST_DIR/t75a-focus.txt" || log_fail "(a) current_focus.spec_path must be null: $(cat "$TEST_DIR/t75a-focus.txt")"
  sed -n '/^active_work_items:/,/^implementation_strategy:/p' "$s" > "$TEST_DIR/t75a-item.txt"
  grep -qE '^    status: done$' "$TEST_DIR/t75a-item.txt" || log_fail "(a) the ref's work item status must be done: $(cat "$TEST_DIR/t75a-item.txt")"
  grep -qE '^    phase: closed$' "$TEST_DIR/t75a-item.txt" || log_fail "(a) the ref's work item phase must be closed: $(cat "$TEST_DIR/t75a-item.txt")"
  ck "$s" "$TEST_DIR/t75a-ck.log" || log_fail "(a) check-state after clear-focus (phase closed must survive validation): $(cat "$TEST_DIR/t75a-ck.log")"

  # (b) a --ref MISMATCH must refuse exit 2, STATE byte-identical — even when
  # that other ref names a real work item.
  local s2="$TEST_DIR/t75b-state.yaml"
  write_state_fixture "$s2"   # current_focus.ref_id CHANGE-0001 again
  cp "$s2" "$TEST_DIR/t75b-snapshot.yaml"
  local ec=0
  st "$s2" "$TEST_DIR/t75b.log" clear-focus --ref ISSUE-9999 || ec=$?
  [[ "$ec" == 2 ]] || log_fail "(b) clear-focus --ref ISSUE-9999 (mismatch) must exit 2 (got $ec): $(cat "$TEST_DIR/t75b.log")"
  cmp -s "$s2" "$TEST_DIR/t75b-snapshot.yaml" || log_fail "(b) STATE must stay byte-identical after the --ref mismatch refusal"

  log_pass "clear-focus nulls current_focus + closes the work item (phase=closed status=done, survives check-state); a --ref mismatch refuses byte-identical (TEST-033)"
}

test_076_help_and_usage_grammar() {  # TEST-038 / Spec-AC-18
  log_info "Test: every CMD_FLAGS subcommand's --help exits 0 and names every flag of that subcommand; set-validation/set-phase/reset-block name their exact enum values and positional; every refusal for that subcommand carries the same usage line (TEST-038)..."
  local s="$TEST_DIR/t76-state.yaml"
  write_state_fixture "$s"

  local cmds="set-focus set-phase set-validation set-code-review set-strategy set-worktree set-tdd-cycle set-human-input append-run amend-run clear-focus log-tick reset-block"
  local cmd flags_line f help_out help_rc bad_rc
  for cmd in $cmds; do
    help_rc=0
    help_out="$(node "$STATE_SCRIPT" "$cmd" --help 2>&1)" || help_rc=$?
    [[ "$help_rc" -eq 0 ]] || log_fail "TEST-038: '$cmd --help' must exit 0, got $help_rc: $help_out"
    [[ -n "$help_out" ]] || log_fail "TEST-038: '$cmd --help' must print a usage line"
    flags_line="$(t76_flags_for "$cmd")"
    for f in $flags_line; do
      assert_payload_contains "$help_out" "$f" "TEST-038: '$cmd --help' output must name $f"
    done

    # A deliberate bad call (no flags at all, against a REAL fixture, so the
    # refusal comes from flag-grammar validation, not a missing-STATE degrade)
    # must carry the SAME usage line on stderr.
    bad_rc=0
    st "$s" "$TEST_DIR/t76-bad-$cmd.log" "$cmd" || bad_rc=$?
    [[ "$bad_rc" -ne 0 ]] || log_fail "TEST-038: '$cmd' with no flags must be refused, got exit 0: $(cat "$TEST_DIR/t76-bad-$cmd.log")"
    grep -qF "usage: $help_out" "$TEST_DIR/t76-bad-$cmd.log" \
      || log_fail "TEST-038: '$cmd' refusal must carry the SAME usage line '--help' prints: $(cat "$TEST_DIR/t76-bad-$cmd.log")"
  done

  # set-validation lists EXACTLY pass, fail, not_run — and therefore NOT pending.
  help_rc=0
  help_out="$(node "$STATE_SCRIPT" set-validation --help 2>&1)" || help_rc=$?
  assert_payload_contains "$help_out" '<pass|fail|not_run>' \
    "TEST-038: set-validation --help must list exactly pass|fail|not_run"
  assert_payload_not_contains "$help_out" 'pending' \
    "TEST-038: set-validation --help must never list pending (not a real status)"

  # set-phase lists the seven phases.
  help_rc=0
  help_out="$(node "$STATE_SCRIPT" set-phase --help 2>&1)" || help_rc=$?
  assert_payload_contains "$help_out" '<planning|preparation|implementation|validation|code_review|remediation|closed>' \
    "TEST-038: set-phase --help must list all seven phases in order"

  # reset-block names its positional block argument.
  help_rc=0
  help_out="$(node "$STATE_SCRIPT" reset-block --help 2>&1)" || help_rc=$?
  assert_payload_contains "$help_out" 'reset-block <block>' \
    "TEST-038: reset-block --help must name its positional <block> argument"

  # Round 6 (Codex P2, state.mjs:273): set-focus's grammar is CONDITIONAL —
  # cmdSetFocus accepts a bare --clear, OR --type none with --ref/--path
  # OPTIONAL, OR a real retarget where --type/--ref/--path are ALL required
  # together. A flat "every flag is required" rendering (the defect this
  # closes) would still name every flag, which is all the generic loop above
  # checks — so this asserts the THREE alternatives by their exact bracket
  # structure, the part that was false before this fix.
  help_rc=0
  help_out="$(node "$STATE_SCRIPT" set-focus --help 2>&1)" || help_rc=$?
  assert_payload_contains "$help_out" 'state.mjs set-focus --clear <spec_path>' \
    "TEST-038: set-focus --help must show a bare --clear alternative naming its one clearable field"
  assert_payload_contains "$help_out" '--type none [--ref <value>] [--path <value>]' \
    "TEST-038: set-focus --help must show --type none with --ref/--path OPTIONAL (bracketed)"
  assert_payload_contains "$help_out" '--type <intake_change|' \
    "TEST-038: set-focus --help must show the full retarget alternative with the real --type enum"
  assert_payload_contains "$help_out" '--ref <value> --path <value> [--spec-path <value>]' \
    "TEST-038: set-focus --help must show --ref/--path REQUIRED (unbracketed) in the full retarget alternative"
  # The bare --clear alternative must not ALSO require --type — that is
  # exactly the false grammar this fix replaces.
  assert_payload_not_contains "$help_out" '--clear <spec_path> --type' \
    "TEST-038: the bare --clear alternative must not require --type"

  log_pass "every CMD_FLAGS subcommand's --help exits 0, names every flag and (where applicable) the exact enum values and positional; every refusal carries the identical usage line; set-focus's conditional grammar shows its three real alternatives, not one falsely-flat required set (TEST-038)"
}

# t76_flags_for <cmd> — the flag names (hyphenated CLI spelling) that subcommand's
# --help output must name. bash-3.2 safe (no associative arrays).
t76_flags_for() {
  case "$1" in
    set-focus) echo "--type --ref --path --spec-path --clear" ;;
    set-phase) echo "--ref --phase --status --path --spec-path" ;;
    set-validation) echo "--status --ref --model --evidence --notes --clear" ;;
    set-code-review) echo "--status --required --scope --base-ref --head-ref --report --notes --clear" ;;
    set-strategy) echo "--selected --source --rationale --ref" ;;
    set-worktree) echo "--recommendation --user-decision --base-ref --branch --path --inline-scope --rationale --ref --clear" ;;
    set-tdd-cycle) echo "--status --test-id --spec-path --test-path --red --green --refactor" ;;
    set-human-input) echo "--required --question --reason" ;;
    append-run) echo "--ref --role --model --started --note --tokens-in --tokens-out --tdd-tests --prompt-hash --harness --tokens-total --verdict --requested-model --actual-model" ;;
    amend-run) echo "--ref --role --started --tokens-total" ;;
    clear-focus) echo "--ref" ;;
    log-tick) echo "--tick --role --scope --started --type --exit-code --mode --k --harness --tokens-in --tokens-out --cache-read --cost --lingering-procs --free-memory --focus-before --validation-before" ;;
    reset-block) echo "--force" ;;
    *) echo "" ;;
  esac
}

# --- decision-menu-options-parser (SPEC-0361-spec-decision-menu-options-parser) ---
# The options of a parked question are their own STATE list, written by
# set-human-input --option and read by lib/live-waiting.mjs; the rows below
# produce with the real CLI and assert through the real reader.

# t65_node <state-file> <js body>: run a module snippet with STATE_SCRIPT,
# STATE_PATH, WAITING_LIB and a `run(args)` helper (returns {status, stdout, stderr}).
t65_node() {
  local s="$1" body="$2"
  (cd "$PROJECT_ROOT" && env -u AAI_ROLE STATE_PATH="$s" node --input-type=module -e "
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import assert from 'node:assert/strict';
const STATE_SCRIPT = '.aai/scripts/state.mjs';
const STATE_PATH = process.env.STATE_PATH;
const run = args => spawnSync(process.execPath, [STATE_SCRIPT, '--state', STATE_PATH, ...args], { encoding: 'utf8' });
const { readWaiting } = await import('./.aai/scripts/lib/live-waiting.mjs');
$body
")
}

# --- spec-flow-metrics-waits-stalls-ci (CHANGE-0292) TEST-8500 / Spec-AC-01 ---
test_8500_hitl_events() {  # TEST-8500 / Spec-AC-01
  log_info "Test: set-human-input appends hitl_raised/hitl_answered on the required transitions only (TEST-8500)..."
  local d="$TEST_DIR/t8500" s ev
  mkdir -p "$d"
  s="$d/STATE.yaml"; ev="$d/EVENTS.jsonl"
  write_state_fixture "$s"
  sed -i.bak 's/^  ref_id: CHANGE-0001$/  ref_id: hitl-ref/' "$s" && rm -f "$s.bak"
  grep -qxF '  ref_id: hitl-ref' "$s" || log_fail "TEST-8500: fixture focus ref was not set"
  st "$s" "$d/a.log" set-human-input --required true --question "Which way?" --reason "[HITL-3] x" \
    || log_fail "TEST-8500: the raise must exit 0: $(cat "$d/a.log")"
  st "$s" "$d/b.log" set-human-input --required true --question "Which way now?" \
    || log_fail "TEST-8500: the re-park must exit 0: $(cat "$d/b.log")"
  st "$s" "$d/c.log" set-human-input --required false \
    || log_fail "TEST-8500: the answer must exit 0: $(cat "$d/c.log")"
  st "$s" "$d/d.log" set-human-input --required false \
    || log_fail "TEST-8500: the second unblock must exit 0: $(cat "$d/d.log")"
  [[ -f "$ev" ]] || log_fail "TEST-8500: no EVENTS file beside STATE"
  node -e '
const fs = require("fs");
const lines = fs.readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean).map(JSON.parse);
const got = lines.map(e => [e.event, e.ref, e.payload && e.payload.source, e.payload && e.payload.trigger === undefined ? "-" : e.payload.trigger]);
const want = [["hitl_raised", "hitl-ref", "state", "HITL-3"], ["hitl_answered", "hitl-ref", "state", "-"]];
if (JSON.stringify(got) !== JSON.stringify(want)) { console.error(JSON.stringify(got)); process.exit(1); }
for (const e of lines) if (e.v !== 1 || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(e.ts) || typeof e.actor !== "string") { console.error(JSON.stringify(e)); process.exit(1); }
' "$ev" || log_fail "TEST-8500: expected exactly hitl_raised then hitl_answered for hitl-ref"
  # No focus: a raise writes no event and says so.
  local n="$TEST_DIR/t8500-nofocus" ns
  mkdir -p "$n"; ns="$n/STATE.yaml"
  write_state_fixture "$ns"
  st "$ns" "$n/a.log" set-focus --type none || log_fail "TEST-8500: clearing the fixture focus failed: $(cat "$n/a.log")"
  st "$ns" "$n/b.log" set-human-input --required true --question "Q?" \
    || log_fail "TEST-8500: a raise without focus must still exit 0: $(cat "$n/b.log")"
  [[ ! -s "$n/EVENTS.jsonl" ]] || log_fail "TEST-8500: a raise without a focus must write no event: $(cat "$n/EVENTS.jsonl")"
  grep -q '^state: NOTE set-human-input: no current_focus.ref_id' "$n/b.log" \
    || log_fail "TEST-8500: a raise without a focus must print the NOTE: $(cat "$n/b.log")"
  log_pass "TEST-8500: hitl_raised and hitl_answered on the two transitions only; no focus, no event and a NOTE"
}

test_6500_options_written_in_order() {  # TEST-6500 / Spec-AC-01
  log_info "Test: set-human-input writes N --option labels as an ordered list that the Live reader returns exactly (TEST-6500)..."
  local s="$TEST_DIR/t6500-state.yaml"
  write_state_fixture "$s"
  t65_node "$s" "
// Thirteen character classes in nine labels (the list holds at most ten).
const labels = ['Is it ready?', '- leading dash, then Ship it - now', 'See https://example.test/a?b=1#frag',
  'Run \`node x.mjs --flag\` \u2014 today', 'Say \"yes\" or Back\\\\slash', 'Note #hash and Key: value',
  'two\nlines', 'sep\u2028arator', '\u010ce\u0161tina'];
const r = run(['set-human-input', '--required', 'true', '--question', 'Which way?', '--reason', '[HITL-3] scope',
  ...labels.flatMap(label => ['--option', label]), '--recommended', '3']);
assert.equal(r.status, 0, 'set-human-input with options must exit 0: ' + r.stderr);
const ck = spawnSync(process.execPath, ['.aai/scripts/check-state.mjs', STATE_PATH], { encoding: 'utf8' });
assert.equal(ck.status, 0, 'check-state must accept the options list: ' + ck.stdout + ck.stderr);
const { waiting } = readWaiting(STATE_PATH);
assert.deepEqual(waiting.options.map(option => option.label), labels, 'labels must round-trip exactly and in order');
assert.deepEqual(waiting.options.map(option => option.recommended), labels.map((_, i) => i === 2));
assert.deepEqual(waiting.options.map(option => option.id), labels.map((_, i) => String(i + 1)));
assert.equal(waiting.question, 'Which way?');
const ten = Array.from({ length: 10 }, (_, i) => 'choice ' + (i + 1));
const t = run(['set-human-input', '--required', 'true', '--question', 'Ten?', ...ten.flatMap(label => ['--option', label])]);
assert.equal(t.status, 0, 'ten options are the boundary and must be accepted: ' + t.stderr);
assert.deepEqual(readWaiting(STATE_PATH).waiting.options.map(option => option.label), ten);
" || log_fail "TEST-6500: options must be written as an exact ordered list"
  log_pass "TEST-6500: nine adversarial labels (13 character classes) and the 10-option boundary round-trip through state.mjs and the Live reader"
}

test_6504_repark_clears_stale_options() {  # TEST-6504 / Spec-AC-02
  log_info "Test: a re-park without --option and an unblock clear the earlier park's options; a STATE without options gains no key (TEST-6504)..."
  local s="$TEST_DIR/t6504-state.yaml" plain="$TEST_DIR/t6504-plain.yaml"
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t6504-a.log" set-human-input --required true --question "First?" --reason "[HITL-1] a" --option "Alpha" --option "Beta" \
    || log_fail "TEST-6504: the first park must exit 0: $(cat "$TEST_DIR/t6504-a.log")"
  grep -qF '    - label: "Beta"' "$s" || log_fail "TEST-6504: the first park must write its options"
  st "$s" "$TEST_DIR/t6504-b.log" set-human-input --required true --question "Second, open question?" --reason "[HITL-2] b" \
    || log_fail "TEST-6504: the re-park must exit 0: $(cat "$TEST_DIR/t6504-b.log")"
  grep -qxF '  options: []' "$s" || log_fail "TEST-6504: a re-park without --option must clear the earlier options: $(cat "$s")"
  grep -qF 'Alpha' "$s" && log_fail "TEST-6504: the earlier park's labels must be gone"
  st "$s" "$TEST_DIR/t6504-c.log" set-human-input --required true --question "Third?" --option "Gamma" \
    || log_fail "TEST-6504: the third park must exit 0: $(cat "$TEST_DIR/t6504-c.log")"
  st "$s" "$TEST_DIR/t6504-d.log" set-human-input --required false \
    || log_fail "TEST-6504: the unblock must exit 0: $(cat "$TEST_DIR/t6504-d.log")"
  grep -qxF '  options: []' "$s" || log_fail "TEST-6504: --required false must clear the options"
  ck "$s" "$TEST_DIR/t6504-ck.log" || log_fail "TEST-6504: check-state after the cycle: $(cat "$TEST_DIR/t6504-ck.log")"
  write_state_fixture "$plain"
  st "$plain" "$TEST_DIR/t6504-e.log" set-human-input --required true --question "No menu?" --reason "x" \
    || log_fail "TEST-6504: a park without options must exit 0"
  st "$plain" "$TEST_DIR/t6504-f.log" set-human-input --required false || log_fail "TEST-6504: unblock must exit 0"
  grep -q '^  options:' "$plain" && log_fail "TEST-6504: a STATE that never had options must not gain an options key: $(cat "$plain")"
  log_pass "TEST-6504: stale options are cleared by a re-park and an unblock; untouched STATE gains no key"
}

test_6505_recommended_at_most_one() {  # TEST-6505 / Spec-AC-03
  log_info "Test: --recommended k marks exactly option k; repeated, orphan and out-of-range marks exit 2 with STATE byte-identical (TEST-6505)..."
  local s="$TEST_DIR/t6505-state.yaml" snap="$TEST_DIR/t6505-snap.yaml" ec case_name
  write_state_fixture "$s"
  st "$s" "$TEST_DIR/t6505-a.log" set-human-input --required true --question "Pick?" --option "One" --option "Two" --option "Three" --recommended 2 \
    || log_fail "TEST-6505: --recommended 2 must exit 0: $(cat "$TEST_DIR/t6505-a.log")"
  [[ "$(grep -c '^      recommended: true$' "$s")" == 1 ]] || log_fail "TEST-6505: exactly one option must be recommended: $(cat "$s")"
  grep -A1 -F '    - label: "Two"' "$s" | qgrep -qxF '      recommended: true' || log_fail "TEST-6505: option 2 must be the recommended one"
  cp "$s" "$snap"
  for case_name in twice orphan zero over word; do
    ec=0
    case "$case_name" in
      twice) st "$s" "$TEST_DIR/t6505-$case_name.log" set-human-input --required true --question "P?" --option A --option B --recommended 1 --recommended 2 || ec=$? ;;
      orphan) st "$s" "$TEST_DIR/t6505-$case_name.log" set-human-input --required true --question "P?" --recommended 1 || ec=$? ;;
      zero) st "$s" "$TEST_DIR/t6505-$case_name.log" set-human-input --required true --question "P?" --option A --option B --recommended 0 || ec=$? ;;
      over) st "$s" "$TEST_DIR/t6505-$case_name.log" set-human-input --required true --question "P?" --option A --option B --recommended 3 || ec=$? ;;
      word) st "$s" "$TEST_DIR/t6505-$case_name.log" set-human-input --required true --question "P?" --option A --option B --recommended x || ec=$? ;;
    esac
    [[ "$ec" == 2 ]] || log_fail "TEST-6505: --recommended case '$case_name' must exit 2, got $ec: $(cat "$TEST_DIR/t6505-$case_name.log")"
    cmp -s "$s" "$snap" || log_fail "TEST-6505: refused case '$case_name' must leave STATE byte-identical"
  done
  log_pass "TEST-6505: one recommended option at most; every invalid mark refused before any write"
}

test_6507_option_refusals_before_write() {  # TEST-6507 / Spec-AC-04
  log_info "Test: every --option refusal exits 2 and leaves STATE byte-identical; a 500-character label is accepted (TEST-6507)..."
  local s="$TEST_DIR/t6507-state.yaml" snap="$TEST_DIR/t6507-snap.yaml" ec case_name long500 long501 eleven=() i
  write_state_fixture "$s"
  cp "$s" "$snap"
  long500="$(printf 'a%.0s' $(seq 1 500))"
  long501="${long500}b"
  for i in 1 2 3 4 5 6 7 8 9 10 11; do eleven+=(--option "o$i"); done
  for case_name in noquestion notrequired empty blank long eleven duplicate novalue; do
    ec=0
    case "$case_name" in
      noquestion) st "$s" "$TEST_DIR/t6507-$case_name.log" set-human-input --required true --option A || ec=$? ;;
      notrequired) st "$s" "$TEST_DIR/t6507-$case_name.log" set-human-input --required false --question "Q?" --option A || ec=$? ;;
      empty) st "$s" "$TEST_DIR/t6507-$case_name.log" set-human-input --required true --question "Q?" --option "" || ec=$? ;;
      blank) st "$s" "$TEST_DIR/t6507-$case_name.log" set-human-input --required true --question "Q?" --option "   " || ec=$? ;;
      long) st "$s" "$TEST_DIR/t6507-$case_name.log" set-human-input --required true --question "Q?" --option "$long501" || ec=$? ;;
      eleven) st "$s" "$TEST_DIR/t6507-$case_name.log" set-human-input --required true --question "Q?" "${eleven[@]}" || ec=$? ;;
      duplicate) st "$s" "$TEST_DIR/t6507-$case_name.log" set-human-input --required true --question "Q?" --option Same --option Same || ec=$? ;;
      novalue) st "$s" "$TEST_DIR/t6507-$case_name.log" set-human-input --required true --question "Q?" --option || ec=$? ;;
    esac
    [[ "$ec" == 2 ]] || log_fail "TEST-6507: refusal '$case_name' must exit 2, got $ec: $(cat "$TEST_DIR/t6507-$case_name.log")"
    cmp -s "$s" "$snap" || log_fail "TEST-6507: refusal '$case_name' must leave STATE byte-identical"
  done
  st "$s" "$TEST_DIR/t6507-ok.log" set-human-input --required true --question "Q?" --option "$long500" \
    || log_fail "TEST-6507: a 500-character label is the boundary and must be accepted: $(cat "$TEST_DIR/t6507-ok.log")"
  log_pass "TEST-6507: eight refusals exit 2 before any write; the 500-character boundary is accepted"
}

test_6508_l3_widening_is_owner_signed() {  # TEST-6508 / Spec-AC-04
  log_info "Test: the ride's L3 diff stays inside the owner-approved state engine files and the owner decision is on the ledger (TEST-6508)..."
  local ledger="$PROJECT_ROOT/docs/ai/decisions.jsonl" base changed protected p
  node -e '
    const rows = require("fs").readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean)
      .map(line => { try { return JSON.parse(line); } catch { return null; } });
    const ok = rows.some(r => r && r.type === "hitl_decision" && r.ref_id === "decision-menu-options-parser"
      && r.actor === "owner" && r.answer === "Schvaluju L3 (Recommended)");
    process.exit(ok ? 0 : 1);' "$ledger" || log_fail "TEST-6508: docs/ai/decisions.jsonl must hold the owner hitl_decision approving the state.mjs widening"
  base="$(git -C "$PROJECT_ROOT" merge-base HEAD origin/main 2>/dev/null || true)"
  # The diff arm binds the decision-menu-options-parser ride only: a later ride with its own
  # L3 approval (for example spec-intake-push-to-main, ceremony 3) is not that ride's widening.
  if [[ "$(git -C "$PROJECT_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || true)" != *decision-menu-options-parser* ]]; then
    log_info "TEST-6508: not the decision-menu-options-parser branch, L3 diff check skipped"
  elif [[ -z "$base" ]]; then
    log_info "TEST-6508: no merge base with origin/main reachable here, L3 diff check skipped"
  else
    changed="$(git -C "$PROJECT_ROOT" diff --name-only "$base" -- 2>/dev/null || true)"
    protected="$(awk '/^protected_paths_l3:/ {p=1; next} p && /^  - / {sub(/^  - /, ""); print; next} p {exit}' "$PROJECT_ROOT/docs/ai/docs-audit.yaml")"
    while IFS= read -r p; do
      [[ -n "$p" ]] || continue
      case "$p" in .aai/scripts/state.mjs|.aai/scripts/lib/state-engine.mjs|.aai/scripts/lib/state-core.mjs) continue ;; esac
      if printf '%s\n' "$changed" | qgrep -qxF "$p"; then log_fail "TEST-6508: $p is protected and outside the owner's approval"; fi
    done <<< "$protected"
  fi
  log_pass "TEST-6508: the L3 widening is limited to the approved files and carries the owner's decision"
}

# --- state-commands-silent-harm -------------------------------------------------

# same_but_time <expected> <actual>: identical bytes once every UTC time is masked.
same_but_time() {
  node -e '
    const read = (f) => require("fs").readFileSync(f, "latin1").replace(/\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z/g, "T");
    process.exit(read(process.argv[1]) === read(process.argv[2]) ? 0 : 1);
  ' "$1" "$2"
}

# with_eol <lf|crlf|mixed> <file>: rewrite the file with one kind of line ending, or alternating.
with_eol() {
  node -e '
    const fs = require("fs");
    const [eol, file] = process.argv.slice(1);
    const text = fs.readFileSync(file, "utf8").replace(/\r\n/g, "\n");
    let line = 0;
    const end = { lf: () => "\n", crlf: () => "\r\n", mixed: () => ((line += 1) % 2 ? "\n" : "\r\n") }[eol];
    fs.writeFileSync(file, text.replace(/\n/g, end));
  ' "$1" "$2"
}

# eol_of <file>: lf, crlf, or how many lines end with each and how many CR stand alone.
eol_of() {
  node -e '
    const text = require("fs").readFileSync(process.argv[1], "latin1");
    const count = (re) => (text.match(re) || []).length;
    const [crlf, lf, cr] = [count(/\r\n/g), count(/(?<!\r)\n/g), count(/\r(?!\n)/g)];
    console.log(cr ? `${crlf} crlf, ${lf} lf, ${cr} cr` : !crlf ? "lf" : !lf ? "crlf" : `${crlf} crlf, ${lf} lf`);
  ' "$1"
}

# same_run <file> <file>: identical bytes once every UTC time and duration is masked.
same_run() {
  node -e '
    const read = (f) => require("fs").readFileSync(f, "latin1").replace(/\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z/g, "T").replace(/duration_seconds: \d+/g, "D");
    process.exit(read(process.argv[1]) === read(process.argv[2]) ? 0 : 1);
  ' "$1" "$2"
}

# refused <label> <exit> <text> <state-file> <args...>: the call exits <exit>,
# says <text> and leaves the file byte for byte, with LF and with CRLF.
refused() {
  local label="$1" want="$2" text="$3" s="$4" lg="$TEST_DIR/refused.log" eol ec; shift 4
  for eol in lf crlf; do
    with_eol "$eol" "$s"
    cp "$s" "$TEST_DIR/refused.before"
    ec=0; st "$s" "$lg" "$@" || ec=$?
    [[ "$ec" == "$want" ]] || log_fail "$label ($eol): must exit $want (got $ec): $(cat "$lg")"
    grep -qF -- "$text" "$lg" || log_fail "$label ($eol): must say '$text': $(cat "$lg")"
    cmp -s "$s" "$TEST_DIR/refused.before" || log_fail "$label ($eol): a refused call changed STATE"
  done
  with_eol lf "$s"
}

test_088_force_takes_no_value() {  # spec-state-commands-silent-harm TEST-002 / Spec-AC-02
  log_info "Test: --force never takes the next block name as its value (TEST-002)..."
  local s="$TEST_DIR/t88-state.yaml" lg="$TEST_DIR/t88.log" order
  # The registered case: both blocks failed, and the second one stayed failed.
  write_state_fixture "$s" fail fail
  st "$s" "$lg" reset-block last_validation --force code_review || log_fail "TEST-002: two failed blocks must exit 0: $(cat "$lg")"
  if grep -qxF '  status: fail' "$s"; then log_fail "TEST-002: a failed review stayed in the record after exit 0: $(cat "$lg")"; fi
  for order in "reset-block last_validation --force code_review" "reset-block --force last_validation code_review" \
               "reset-block last_validation code_review --force" "--force reset-block last_validation code_review"; do
    write_state_fixture "$s" pass fail
    rm -f "$TEST_DIR/EVENTS.jsonl"
    # shellcheck disable=SC2086
    st "$s" "$lg" $order || log_fail "TEST-002: '$order' must exit 0: $(cat "$lg")"
    grep -qF 'reset-block: last_validation pass -> not_run' "$lg" || log_fail "TEST-002: '$order' left the validation: $(cat "$lg")"
    grep -qF 'reset-block: code_review fail -> not_run' "$lg" || log_fail "TEST-002: '$order' left the failed review: $(cat "$lg")"
    [[ "$(sed -n '/^code_review:/,/^[a-z]/p' "$s" | grep -c '^  status: not_run$')" == 1 ]] || log_fail "TEST-002: '$order' did not write code_review.status"
    [[ "$(grep -c '"forced":true' "$TEST_DIR/EVENTS.jsonl")" == 2 ]] || log_fail "TEST-002: '$order' must record both resets as forced: $(cat "$TEST_DIR/EVENTS.jsonl")"
  done
  write_state_fixture "$s" pass fail
  refused "TEST-002: no --force" 2 'last_validation.status is "pass"' "$s" reset-block last_validation code_review
  refused "TEST-002: a word that is no block" 2 'unknown block "yes"' "$s" reset-block last_validation --force yes
  log_pass "--force applies to every named block wherever it stands; without it a pass is still refused (TEST-002)"
}

test_089_decision_drops_other_rides_details() {  # TEST-003 / Spec-AC-03
  log_info "Test: a decision does not take over another ride's scope, path or branch (TEST-003)..."
  local s="$TEST_DIR/t89-state.yaml" lg="$TEST_DIR/t89.log" want="$TEST_DIR/t89-want.yaml" eol
  # base <file>: ride-a decided with all details; ride-b is in focus and planned.
  base() {
    write_state_fixture "$1"
    st "$1" "$lg" set-focus --type intake_issue --ref ride-a --path docs/a.md || log_fail "TEST-003: focus a: $(cat "$lg")"
    st "$1" "$lg" set-worktree --recommendation required --user-decision inline --base-ref release --branch fix/ride-a --path /tmp/ride-a \
      --inline-scope $'src/a.mjs\n\ntests/a.sh' --rationale "why a" || log_fail "TEST-003: decision a: $(cat "$lg")"
    st "$1" "$lg" set-focus --type intake_issue --ref ride-b --path docs/b.md || log_fail "TEST-003: focus b: $(cat "$lg")"
    st "$1" "$lg" set-worktree --recommendation required --base-ref develop --rationale "why b" || log_fail "TEST-003: planning b: $(cat "$lg")"
    grep -qxF '  branch: fix/ride-a' "$1" || log_fail "TEST-003: a call without a decision must leave the other fields: $(wt_block "$1")"
  }
  for eol in lf crlf; do
    base "$s"
    node -e '
      const fs = require("fs");
      const [from, to] = process.argv.slice(1);
      fs.writeFileSync(to, fs.readFileSync(from, "utf8")
        .replace("  user_decision: inline\n", "  user_decision: worktree\n")
        .replace("  branch: fix/ride-a\n", "  branch: null\n").replace("  path: /tmp/ride-a\n", "  path: null\n")
        .replace("  inline_review_scope: >-\n    src/a.mjs\n    tests/a.sh\n", "  inline_review_scope: null\n")
        .replace(/(worktree:\n(?:  .*\n)*?  ref_id: )ride-a\n/, "$1ride-b\n"));
    ' "$s" "$want"
    with_eol "$eol" "$s"
    with_eol "$eol" "$want"
    st "$s" "$lg" set-worktree --user-decision worktree || log_fail "TEST-003 ($eol): the bare decision must exit 0: $(cat "$lg")"
    same_but_time "$want" "$s" || log_fail "TEST-003 ($eol): only the decision, its ride and the three details of ride-a may change: $(diff "$want" "$s")"
    for word in ride-a fix/ride-a /tmp/ride-a 'src/a.mjs tests/a.sh' 'base_ref develop'; do
      grep -qF -- "$word" "$lg" || log_fail "TEST-003 ($eol): the note must name $word: $(cat "$lg")"
    done
  done
  ck "$s" "$lg" || log_fail "TEST-003: check-state: $(cat "$lg")"

  # Values named in the same call win; the rest of ride-a still goes.
  base "$s"
  st "$s" "$lg" set-worktree --user-decision inline --inline-scope src/b.mjs || log_fail "TEST-003: named scope: $(cat "$lg")"
  wt_block "$s" > "$TEST_DIR/t89-block.txt"
  grep -qxF '    src/b.mjs' "$TEST_DIR/t89-block.txt" || log_fail "TEST-003: the named scope is not stored: $(cat "$TEST_DIR/t89-block.txt")"
  grep -qxF '  branch: null' "$TEST_DIR/t89-block.txt" || log_fail "TEST-003: ride-a's branch stayed: $(cat "$TEST_DIR/t89-block.txt")"

  # The same ride decides again, or the record names no ride: nothing is dropped.
  st "$s" "$lg" set-worktree --branch fix/ride-b || log_fail "TEST-003: branch b: $(cat "$lg")"
  st "$s" "$lg" set-worktree --user-decision worktree || log_fail "TEST-003: second decision: $(cat "$lg")"
  grep -qxF '  branch: fix/ride-b' "$s" || log_fail "TEST-003: a ride deciding again lost its own branch"
  grep -qxF '    src/b.mjs' "$s" || log_fail "TEST-003: a ride deciding again lost its own scope"
  if grep -qF NOTE "$lg"; then log_fail "TEST-003: nothing was dropped, so there is nothing to note: $(cat "$lg")"; fi
  write_state_fixture "$s"
  st "$s" "$lg" set-worktree --branch fix/unknown || log_fail "TEST-003: branch without a ride: $(cat "$lg")"
  st "$s" "$lg" set-worktree --user-decision inline || log_fail "TEST-003: decision over no ride: $(cat "$lg")"
  grep -qxF '  branch: fix/unknown' "$s" || log_fail "TEST-003: a value whose ride is not recorded must stay"

  # A hand-written YAML null (~) is no ride either.
  sed -E '/^worktree:/,/^[a-z]/s/^  ref_id: .*/  ref_id: ~/' "$s" > "$s.tilde"
  grep -qxF '  ref_id: ~' "$s.tilde" || log_fail "TEST-003: the fixture has no ~ ride"
  st "$s.tilde" "$lg" set-worktree --user-decision inline || log_fail "TEST-003: decision over ~: $(cat "$lg")"
  grep -qxF '  branch: fix/unknown' "$s.tilde" || log_fail "TEST-003: ~ was taken for another ride"

  base "$s"
  sed -E '/^current_focus:/,/^[a-z]/s/^  ref_id: .*/  ref_id: ~/' "$s" > "$s.tilde"
  st "$s.tilde" "$lg" set-worktree --user-decision undecided || log_fail "TEST-003: undecided with ~ in focus: $(cat "$lg")"
  grep -qxF '  branch: fix/ride-a' "$s.tilde" || log_fail "TEST-003: a ~ focus was taken for another ride"

  # Withdrawing the decision while another ride's stands drops that ride's details too.
  base "$s"
  st "$s" "$lg" set-worktree --user-decision undecided || log_fail "TEST-003: undecided: $(cat "$lg")"
  grep -qxF '  branch: null' "$s" || log_fail "TEST-003: undecided left ride-a's branch without its ride"
  log_pass "a decision keeps its own ride's details and drops another ride's scope, path and branch, naming them (TEST-003)"
}

test_090_extraction_leaves_ride_focus() {  # TEST-004 / Spec-AC-04
  log_info "Test: technology extraction does not take the focus from a ride (TEST-004)..."
  local s="$TEST_DIR/t90-state.yaml" lg="$TEST_DIR/t90.log" prompt="$PROJECT_ROOT/.aai/TECH_EXTRACT.prompt.md"
  local extract=(set-focus --type technology_extraction --ref technology-extraction --path docs/TECHNOLOGY.md)
  write_state_fixture "$s"
  refused "TEST-004: a ride is in focus" 2 'CHANGE-0001 is in focus' "$s" "${extract[@]}"
  st "$s" "$lg" set-focus --type none || log_fail "TEST-004: clear focus: $(cat "$lg")"
  sed -E '/^current_focus:/,/^[a-z]/{s/^  type: .*/  type: intake_change/;s/^  ref_id: .*/  ref_id: ~/;}' "$s" > "$s.tilde"
  grep -qxF '  ref_id: ~' "$s.tilde" || log_fail "TEST-004: the fixture has no ~ focus"
  st "$s.tilde" "$lg" "${extract[@]}" || log_fail "TEST-004: a hand-written ~ is no ride: $(cat "$lg")"
  st "$s" "$lg" "${extract[@]}" || log_fail "TEST-004: with no ride in focus it must be recorded: $(cat "$lg")"
  grep -qxF '  ref_id: technology-extraction' "$s" || log_fail "TEST-004: the focus is not recorded"
  st "$s" "$lg" "${extract[@]}" || log_fail "TEST-004: a second extraction must pass: $(cat "$lg")"
  st "$s" "$lg" set-focus --type intake_change --ref CHANGE-0002 --path docs/x.md || log_fail "TEST-004: a ride may follow the extraction: $(cat "$lg")"
  st "$s" "$lg" set-focus --type intake_change --ref CHANGE-0003 --path docs/y.md || log_fail "TEST-004: a ride may still replace a ride: $(cat "$lg")"
  grep -qF "node .aai/scripts/state.mjs ${extract[*]}" "$prompt" || log_fail "TEST-004: TECH_EXTRACT step 8 must run the tested call"
  grep -qF 'refused while a ride is in focus' "$prompt" || log_fail "TEST-004: TECH_EXTRACT step 8 must say what the refusal means"
  log_pass "the extraction focus is refused over a ride and recorded otherwise (TEST-004)"
}

test_091_run_overlap_is_named() {  # TEST-005 / Spec-AC-05
  log_info "Test: append-run names a start before the ride's previous run ended (TEST-005)..."
  local s="$TEST_DIR/t91-state.yaml" lg="$TEST_DIR/t91.log" ended
  write_state_fixture "$s"
  local run=(append-run --ref ride-x --model claude-test --tokens-in 1 --tokens-out 1 --tokens-total 2)
  st "$s" "$lg" "${run[@]}" --role Planning --started 2026-01-01T00:00:00Z || log_fail "TEST-005: first run: $(cat "$lg")"
  if grep -qF WARNING "$lg"; then log_fail "TEST-005: the first run of a ride overlaps nothing: $(cat "$lg")"; fi
  ended="$(sed -n '/^    ride-x:/,$s/^          ended_utc: //p' "$s")"
  st "$s" "$lg" "${run[@]}" --role "TDD Implementation" --started 2026-01-01T09:00:00Z || log_fail "TEST-005: an overlap is still recorded: $(cat "$lg")"
  grep -qF "2026-01-01T09:00:00Z is before the Planning run of ride-x ended ($ended)" "$lg" || log_fail "TEST-005: the overlap must be named: $(cat "$lg")"
  [[ "$(sed -n '/^    ride-x:/,$p' "$s" | grep -c '^        - role:')" == 2 ]] || log_fail "TEST-005: both runs must be stored"
  # A start at the very second the previous run ended is no overlap; another ride's runs do not count.
  ended="$(sed -n '/^    ride-x:/,$s/^          ended_utc: //p' "$s" | tail -1)"
  st "$s" "$lg" "${run[@]}" --role Remediation --started "$ended" || log_fail "TEST-005: following run: $(cat "$lg")"
  if grep -qF WARNING "$lg"; then log_fail "TEST-005: a run right after the previous one is no overlap: $(cat "$lg")"; fi
  st "$s" "$lg" append-run --ref ride-y --role Planning --model m --started 2026-01-01T00:00:00Z --tokens-in 1 --tokens-out 1 --tokens-total 2 || log_fail "TEST-005: other ride: $(cat "$lg")"
  if grep -qF WARNING "$lg"; then log_fail "TEST-005: another ride's runs are no overlap: $(cat "$lg")"; fi
  log_pass "an overlapping start is stored and named, a following one is not (TEST-005)"
}

test_092_strategy_ref_shape() {  # TEST-006 / Spec-AC-06
  log_info "Test: set-strategy refuses an empty or malformed ride (TEST-006)..."
  local s="$TEST_DIR/t92-state.yaml" lg="$TEST_DIR/t92.log" bad
  write_state_fixture "$s"
  st "$s" "$lg" set-focus --type none || log_fail "TEST-006: clear focus: $(cat "$lg")"
  for bad in "" " " "Bad_Ref" "a b"; do
    refused "TEST-006: --ref '$bad'" 2 'matches neither the display shape' "$s" set-strategy --selected tdd --ref "$bad"
  done
  refused "TEST-006: --ref null" 2 'bare YAML keyword' "$s" set-strategy --selected tdd --ref null
  for bad in ISSUE-0086 ride-a; do
    st "$s" "$lg" set-strategy --selected tdd --ref "$bad" || log_fail "TEST-006: --ref $bad must be stored: $(cat "$lg")"
    [[ "$(sed -n '/^implementation_strategy:/,/^[a-z]/p' "$s" | grep -cxF "  ref_id: $bad")" == 1 ]] || log_fail "TEST-006: $bad is not recorded"
  done
  log_pass "set-strategy records a well-formed ride only (TEST-006)"
}

test_093_clear_focus_reports_what_it_wrote() {  # TEST-007 / Spec-AC-07
  log_info "Test: clear-focus closes a work item without phase or status and claims nothing else (TEST-007)..."
  local s="$TEST_DIR/t93-state.yaml" lg="$TEST_DIR/t93.log" want="$TEST_DIR/t93-want.yaml"
  # doc <items>: a STATE whose focus is ride-x, with the given active_work_items block.
  doc() {
    printf 'project_status: active\ncurrent_focus:\n  type: intake_change\n  ref_id: ride-x\n  primary_path: docs/x.md\n  spec_path: null\n%s' "$1"
    printf 'last_validation:\n  status: not_run\nupdated_at_utc: 2026-01-01T00:00:00Z\n'
  }
  closed() { doc "$1" | sed -e 's/^  type: intake_change$/  type: none/' -e 's/^  ref_id: ride-x$/  ref_id: null/' -e 's/^  primary_path: docs\/x.md$/  primary_path: null/'; }
  local other=$'  - ref_id: ride-y\n    status: in_progress\n    phase: planning\n'
  local bare=$'active_work_items:\n  - ref_id: ride-x\n    title: x\n\n'"$other"
  local full=$'active_work_items:\n  - ref_id: ride-x\n    title: x\n    phase: closed\n    status: done\n\n'"$other"

  doc "$bare" > "$s"; closed "$full" > "$want"
  st "$s" "$lg" clear-focus --ref ride-x || log_fail "TEST-007: bare item: $(cat "$lg")"
  same_but_time "$want" "$s" || log_fail "TEST-007: the missing fields must be written inside the item: $(diff "$want" "$s")"
  grep -qF 'work item phase=closed status=done' "$lg" || log_fail "TEST-007: the written fields must be reported: $(cat "$lg")"
  ck "$s" "$lg" || log_fail "TEST-007: check-state: $(cat "$lg")"

  local items
  for items in "" $'active_work_items: []\n' $'active_work_items:\n'"$other"; do
    doc "$items" > "$s"; closed "$items" > "$want"
    st "$s" "$lg" clear-focus --ref ride-x || log_fail "TEST-007: no item: $(cat "$lg")"
    same_but_time "$want" "$s" || log_fail "TEST-007: without a work item only the focus may change: $(diff "$want" "$s")"
    if grep -qF 'phase=closed' "$lg"; then log_fail "TEST-007: it reports a phase it did not write: $(cat "$lg")"; fi
    grep -qF 'no work item ride-x' "$lg" || log_fail "TEST-007: it must say that there is no work item: $(cat "$lg")"
  done
  log_pass "clear-focus writes missing fields and reports only what it wrote (TEST-007)"
}

test_094_line_endings_survive() {  # spec-state-file-crlf TEST-003, TEST-004 / Spec-AC-02, Spec-AC-03
  log_info "Test: a write keeps the line endings of the file and stores the same content (TEST-003, TEST-004)..."
  local repo="$TEST_DIR/t94-repo" lg="$TEST_DIR/t94.log" f call
  local lf="$repo/lf.yaml" crlf="$repo/crlf.yaml" mixed="$repo/mixed.yaml"
  # bind-check asks git for the checkout of the STATE file.
  mkdir -p "$repo"
  git init -q -b main "$repo"
  git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m base
  write_state_fixture "$lf" fail fail
  # Every subcommand that writes STATE, each on the file the ones before it wrote.
  for call in "set-focus --type intake_change --ref CHANGE-0001 --path docs/a.md" "reset-block last_validation --force code_review" \
              "set-strategy --selected tdd --ref CHANGE-0001 --rationale why" "set-worktree --user-decision inline --inline-scope src/a.mjs" \
              "set-phase --ref CHANGE-0001 --phase validation" "set-tdd-cycle --status RED" \
              "append-run --ref CHANGE-0001 --role Planning --model m --started 2026-01-01T00:00:00Z" \
              "amend-run --ref CHANGE-0001 --role Planning --started 2026-01-01T00:00:00Z --tokens-total 5" \
              "set-validation --status not_run --ref CHANGE-0001 --notes why" "set-code-review --required true --scope-path src/a.mjs" \
              "set-human-input --required true --question why --option left --option right" \
              "bind-check --on dispatch --role validation --ref CHANGE-0001" "clear-focus --ref CHANGE-0001"; do
    for f in "$crlf" "$mixed"; do cp "$lf" "$f"; done
    with_eol crlf "$crlf"
    with_eol mixed "$mixed"
    # shellcheck disable=SC2086
    st "$lf" "$lg" $call || log_fail "TEST-003: $call (LF): $(cat "$lg")"
    # shellcheck disable=SC2086
    st "$crlf" "$lg" $call || log_fail "TEST-003: $call (CRLF): $(cat "$lg")"
    [[ "$(eol_of "$lf")" == lf ]] || log_fail "TEST-003: '$call' did not keep LF"
    [[ "$(eol_of "$crlf")" == crlf ]] || log_fail "TEST-003: '$call' did not keep CRLF on every line: $(eol_of "$crlf")"
    with_eol lf "$crlf"
    same_run "$lf" "$crlf" || log_fail "TEST-003: '$call' stored other content in the CRLF file: $(diff "$lf" "$crlf")"
    case "$call" in
      set-code-review*)  # a scope write changes only its own entries, so a file with mixed line endings is refused
        cp "$mixed" "$mixed.before"
        # shellcheck disable=SC2086
        if st "$mixed" "$lg" $call; then log_fail "TEST-004: '$call' must refuse a file with mixed line endings"; fi
        grep -qF 'mixes line endings' "$lg" || log_fail "TEST-004: '$call' must say why: $(cat "$lg")"
        cmp -s "$mixed" "$mixed.before" || log_fail "TEST-004: a refused '$call' changed the file" ;;
      *)
        # shellcheck disable=SC2086
        st "$mixed" "$lg" $call || log_fail "TEST-004: $call (mixed): $(cat "$lg")"
        [[ "$(eol_of "$mixed")" == lf ]] || log_fail "TEST-004: '$call' must store a file with mixed line endings with LF: $(eol_of "$mixed")"
        same_run "$lf" "$mixed" || log_fail "TEST-004: '$call' stored other content in the mixed file: $(diff "$lf" "$mixed")" ;;
    esac
  done
  log_pass "each command keeps LF or CRLF and stores the same content; mixed line endings become LF or are refused (TEST-003, TEST-004)"
}

# line_endings_test <TEST id>: the cases of the node file with this id must pass; none at all fails.
line_endings_test() {
  local id="$1" out rc=0
  out="$(node --test --test-name-pattern "^$id:" "$PROJECT_ROOT/tests/skills/lib/state-line-endings.test.mjs" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "$id: node --test exited $rc: $out"
  [[ "$out" =~ pass\ [1-9] ]] || log_fail "$id: no test ran: $out"
}

test_095_readers_agree_on_line_endings() {  # spec-state-file-crlf TEST-001 / Spec-AC-01
  log_info "Test: every reader of STATE gives one answer for LF, CRLF and mixed line endings (TEST-001)..."
  line_endings_test TEST-001
  log_pass "every reader of STATE gives one answer for LF, CRLF and mixed line endings (TEST-001)"
}

test_096_every_reader_is_listed() {  # spec-state-file-crlf TEST-002 / Spec-AC-01
  log_info "Test: every script that names STATE has a line endings probe or a reason (TEST-002)..."
  line_endings_test TEST-002
  log_pass "every script that names STATE has a line endings probe or a reason (TEST-002)"
}

main() {
  echo "Testing $TEST_NAME (transactional STATE CLI — SPEC-0012 TEST-001..025 + SPEC-0014 additions)"
  check_deps
  setup_fixture
  test_001_happy_focus_phase
  test_002_table_driven_happy
  test_003_invalid_enums
  test_004_degenerate_inputs
  test_005_crash_before_rename
  test_006_crash_during_write
  test_007_refuse_corrupt_state
  test_008_lib_extraction_regression
  test_009_inline_agent_runs_conversion
  test_010_append_run_autoinit
  test_011_reset_block_guards
  test_012_log_tick_schema
  test_013_log_tick_timestamp_guards
  test_014_prompt_migration_wiring
  test_015_remediation_reset_wiring
  test_016_reset_routes_to_rule11
  test_017_ac_reconciliation_wiring
  test_018_gate_seam
  test_019_regression_anchor
  test_020_diff_locality
  test_021_reset_block_literal_notes
  test_022_inline_header_refused
  test_023_scalar_quoting
  test_024_concurrent_guard
  test_025_unknown_flags_rejected
  test_026_clear_worktree_stale
  test_027_clear_across_subcommands
  test_028_clear_guard_bypass_refused
  test_029_clear_strict_validation
  test_030_clear_idempotent_and_missing
  test_031_spec_path_placement
  test_032_spec_path_fallback_and_upsert
  test_033_spec0014_regression_backstop
  test_034_clear_prototype_names_refused
  test_035_clear_repeated_flag_accumulates
  test_036_clear_blankline_folded_scalar
  test_037_slug_set_focus
  test_038_slug_set_phase
  test_039_slug_append_run_checkstate
  test_040_ref_shape_validation
  test_041_display_ref_regression
  test_042_independence_warn_default
  test_043_independence_enforce_refusal
  test_044_independence_different_models
  test_045_independence_suffix_and_case
  test_046_independence_safe_skips
  test_047_append_run_token_warning
  test_048_model_dispatch_wiring
  test_049_wrapper_model_frontmatter
  test_050_flush_prompt_token_wiring
  test_051_change0010_regression
  test_052_guard_config_reader
  test_053_list_append_indent
  test_054_list_append_regression
  test_055_zero_relative_rewrite
  test_056_zero_relative_append
  test_057_prompt_hash_valid
  test_058_prompt_hash_invalid
  test_059_prompt_hash_absent_goldens
  test_060_strategy_direct_untested_accept
  test_061_untested_requires_rationale
  test_062_rguard_subagent_refuses_mutators
  test_063_rguard_marker_absent_bytewise
  test_064_append_run_five_fields
  test_065_append_run_defaults_and_enum_refusal
  test_066_append_run_verdict_refusal
  test_067_set_validation_per_ref_stamp
  test_068_subagent_protocol_names_flags
  test_069_scope_ref_id_lifecycle
  test_070_one_clock_iso_time
  test_071_rguard_predicate_which_file
  test_077_rguard_directory_symlink
  test_072_focus_retarget_no_residue
  test_073_append_run_usage_basis
  test_074_amend_run
  test_075_clear_focus
  test_076_help_and_usage_grammar
  test_078_index_violations_backup_removed_after_cleanup
  test_079_strategy_stamps_focus_ref
  test_080_strategy_ref_mismatch_refused
  test_081_strategy_unbound_refused
  test_082_untested_rationale_and_legacy_ref
  test_083_intake_ref_binds_when_focus_unset
  test_084_worktree_decision_records_ride
  test_085_worktree_decision_unresolved_ride_refused
  test_086_worktree_block_both_shapes_valid
  test_087_worktree_gate_canon_names_ride
  test_6500_options_written_in_order
  test_6504_repark_clears_stale_options
  test_6505_recommended_at_most_one
  test_6507_option_refusals_before_write
  test_6508_l3_widening_is_owner_signed
  test_8500_hitl_events
  test_088_force_takes_no_value
  test_089_decision_drops_other_rides_details
  test_090_extraction_leaves_ride_focus
  test_091_run_overlap_is_named
  test_092_strategy_ref_shape
  test_093_clear_focus_reports_what_it_wrote
  test_094_line_endings_survive
  test_095_readers_agree_on_line_endings
  test_096_every_reader_is_listed
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

# Allow sourcing for isolated per-test execution (TDD RED/GREEN evidence);
# run the full suite only when invoked directly.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then
    check_deps
    setup_fixture
    "$1"
  else
    main
  fi
fi
