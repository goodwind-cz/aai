#!/usr/bin/env bash
#
# Test: atomic doc-number reservation in origin (CHANGE-0035 / SPEC-0047)
#
# Verifies the D2 create-only atomic-ref reservation protocol layered on top
# of the SPEC-0015 allocator: reservation-before-rename, the D3 candidate
# union scan (local + origin/* + reservation refs), the D4 offline/no-
# permission provisional-marker fallback + --reserve completion, the D5
# merge-guard predicates (cross-branch collision + unreserved marker), the D6
# spec-lint --slug-handles advisory, and the D7 coupled-families union
# counter with one atomic multi-ref push.
#
# D10: every fixture uses a LOCAL bare repo (`git init --bare`) as origin —
# zero network. A race is simulated by pushing a reservation ref directly to
# the bare repo "from another clone" before invoking the code under test.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-doc-number-reservation"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# Companion suites are declared in suite-map.yaml, not run nested
# (nested-suite-reruns-duplicate-sweep-time).
# shellcheck source=lib/companion-assert.sh
. "$SCRIPT_DIR/lib/companion-assert.sh"
ALLOC_SCRIPT="$PROJECT_ROOT/.aai/scripts/allocate-doc-number.mjs"

cleanup() {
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
log_fail() { echo "FAIL: ${CUR_TEST:+$CUR_TEST: }$*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

assert_file() { [[ -f "$1" ]] || log_fail "Missing file: $1"; }
assert_contains() { grep -qF "$2" "$1" || log_fail "Expected '$2' in $1"; }
assert_not_contains() {
  if grep -qF "$2" "$1"; then log_fail "Did not expect '$2' in $1"; fi
}

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  [[ -f "$ALLOC_SCRIPT" ]] || log_fail "Allocator script not found: $ALLOC_SCRIPT"
  log_pass "Dependencies checked"
}

PROJECT_FILES=(
  .aai/scripts/allocate-doc-number.mjs
  .aai/scripts/pr-platform.mjs
  .aai/scripts/generate-docs-index.mjs
  .aai/scripts/docs-audit.mjs
  .aai/scripts/append-event.mjs
  .aai/scripts/spec-lint.mjs
  .aai/scripts/pre-commit-checks.sh
)

# Vendor the doc-numbering toolchain into an isolated git repo. Echoes the
# repo path. When want_origin != "no", also `git init --bare` a companion
# origin at $TEST_DIR/origin-<label>.git and `git remote add origin <bare>`
# (D10). NOTE: this path is deterministic by design — mk_repo is always
# invoked via command substitution `d="$(mk_repo label)"`, which runs the
# function body in a SUBSHELL, so any plain variable it sets (e.g. a would-be
# ORIGIN_BARE global) never propagates to the caller. Callers recompute the
# bare path as "$TEST_DIR/origin-<label>.git" instead of reading a global.
mk_repo() {
  local label="$1" want_origin="${2:-yes}"
  local d="$TEST_DIR/iso-$label"
  local bare="$TEST_DIR/origin-$label.git"
  rm -rf "$d" "$bare"
  mkdir -p "$d/.aai/scripts/lib" \
           "$d/docs/rfc" "$d/docs/specs" "$d/docs/issues" \
           "$d/docs/requirements" "$d/docs/releases" "$d/docs/ai" \
           "$d/docs/ai/reviews" "$d/docs/ai/reports" "$d/docs/ai/briefs" \
           "$d/docs/product" "$d/docs/project-sessions" "$d/docs/knowledge" \
           "$d/docs/archive" \
           "$d/tests"
  local f
  for f in "${PROJECT_FILES[@]}"; do
    cp "$PROJECT_ROOT/$f" "$d/$f" 2>/dev/null || true
  done
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  (cd "$d" && git init -q -b main \
     && git config user.email test@example.com \
     && git config user.name "AAI Test")
  printf 'docs/INDEX.audit.md\n' > "$d/.gitignore"
  (cd "$d" && git add .aai .gitignore && git commit -qm "chore: vendor scripts")
  if [[ "$want_origin" != "no" ]]; then
    git init -q --bare "$bare"
    (cd "$d" && git remote add origin "$bare")
  fi
  printf '%s' "$d"
}

write_draft() {
  # write_draft <repo> <dir> <PREFIX> <slug>
  local d="$1" dir="$2" prefix="$3" slug="$4"
  cat > "$d/docs/$dir/$prefix-DRAFT-$slug.md" <<MD
---
id: $slug
type: rfc
number: null
status: draft
links:
  pr: []
---
# Draft: $slug
MD
}

# seed_numbered <repo> <dir> <PREFIX> <top> [type]  — RFC-0001..RFC-000N style.
seed_numbered() {
  local d="$1" dir="$2" prefix="$3" top="$4" type="${5:-rfc}" i n
  for i in $(seq 1 "$top"); do
    n="$(printf '%04d' "$i")"
    cat > "$d/docs/$dir/$prefix-$n-seed-$i.md" <<MD
---
id: seed-$prefix-$i
type: $type
number: $i
status: done
links:
  pr: []
---
# Seed $prefix $i
MD
  done
  (cd "$d" && git add "docs/$dir" && git commit -qm "docs: seed $prefix up to $top")
}

# push_raw_ref <bare> <refname> <marker> — a throwaway commit from "another
# clone", pushed directly to <bare> at <refname>. Simulates a pre-existing
# reservation / branch WITHOUT going through the code under test (D10).
push_raw_ref() {
  local bare="$1" ref="$2" marker="$3"
  local scratch="$TEST_DIR/scratch-$RANDOM-$RANDOM"
  rm -rf "$scratch"; mkdir -p "$scratch"
  (cd "$scratch" && git init -q && git config user.email r@r.example && git config user.name racer \
     && echo "$marker" > marker.txt && git add marker.txt && git commit -qm "raw: $marker" \
     && git push -q "$bare" "HEAD:$ref")
  rm -rf "$scratch"
}

ref_exists() {  # ref_exists <bare> <refname>
  [[ -n "$(git ls-remote "$1" "$2" 2>/dev/null)" ]]
}

# =============================================================================
# TEST-001 (Spec-AC-01): reservation-before-rename with a reachable origin.
test_001_reservation_before_rename() {
  log_info "TEST-001: allocation creates refs/aai/docnums/<ID> in bare origin AND renames the file..."
  local d; d="$(mk_repo t001)"
  local bare="$TEST_DIR/origin-t001.git"
  (cd "$d" && git checkout -q -b feature/one)
  write_draft "$d" rfc RFC topic-one
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft one" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-topic-one.md --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0001-topic-one.md"
  [[ ! -f "$d/docs/rfc/RFC-DRAFT-topic-one.md" ]] || log_fail "DRAFT must be renamed away"
  ref_exists "$bare" "refs/aai/docnums/RFC-0001" \
    || log_fail "refs/aai/docnums/RFC-0001 must exist in the bare origin after allocation"
  assert_not_contains "$d/alloc.log" "number_reserved"
  rm -rf "$d"
  log_pass "TEST-001 reservation ref created in origin, file renamed, no provisional marker"
}

# =============================================================================
# TEST-002 (Spec-AC-03): ref-exists rejection retries next free (direct unit
# test of the reserveAtomic primitive — see Seam S4 residual-risk note in the
# spec: a genuine in-flight push race cannot be forced deterministically in a
# local fixture, so this test exercises the REJECTION-DRIVEN RETRY logic
# against a real pre-existing ref, which is the observable outcome).
test_002_retry_on_rejection() {
  log_info "TEST-002: pre-existing reservation ref -> create-only push rejected -> retries to next free..."
  local d; d="$(mk_repo t002)"
  local bare="$TEST_DIR/origin-t002.git"
  push_raw_ref "$bare" "refs/aai/docnums/CHANGE-0005" "racer-owns-5"
  cat > "$d/probe.mjs" <<'EOF'
import { reserveAtomic } from './.aai/scripts/allocate-doc-number.mjs';
import assert from 'node:assert';
const r = reserveAtomic(process.cwd(), 'origin', [{ prefix: 'CHANGE', width: 4 }], 5, 50);
assert.strictEqual(r.ok, true, 'reservation must eventually succeed: ' + JSON.stringify(r));
assert.strictEqual(r.number, 6, 'must retry past the pre-existing 5 and land on 6: ' + JSON.stringify(r));
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "TEST-002 retry-on-rejection incorrect: $(cat "$d/probe.log")"
  assert_contains "$d/probe.log" "ok"
  ref_exists "$bare" "refs/aai/docnums/CHANGE-0005" || log_fail "the racer's ref (5) must still exist"
  ref_exists "$bare" "refs/aai/docnums/CHANGE-0006" || log_fail "the retried ref (6) must now exist"
  rm -rf "$d"
  log_pass "TEST-002 rejection on pre-existing ref retries and lands next free; both refs exist"
}

# =============================================================================
# TEST-003 (Spec-AC-02): a number taken only on an unmerged origin side branch
# is skipped (the exact SPEC-0042-incident regression this spec exists to fix).
test_003_origin_side_branch_scanned() {
  log_info "TEST-003: number taken on an unmerged origin branch (never locally fetched before) is skipped..."
  local d; d="$(mk_repo t003)"
  local bare="$TEST_DIR/origin-t003.git"
  # "another contributor" pushes a branch straight to origin with a numbered
  # doc our clone has never seen (not on local main, not previously fetched).
  local other="$TEST_DIR/other-t003"
  rm -rf "$other"; mkdir -p "$other/docs/rfc"
  (cd "$other" && git init -q && git config user.email o@o.example && git config user.name other)
  cat > "$other/docs/rfc/RFC-0005-side-topic.md" <<'MD'
---
id: side-topic
type: rfc
number: 5
status: draft
links:
  pr: []
---
# Side
MD
  (cd "$other" && git add docs/rfc && git commit -qm "docs: side branch RFC-0005" \
     && git push -q "$bare" "HEAD:refs/heads/unmerged/side")
  rm -rf "$other"

  (cd "$d" && git checkout -q -b feature/three)
  write_draft "$d" rfc RFC main-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-main-topic.md --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0006-main-topic.md"
  [[ ! -f "$d/docs/rfc/RFC-0005-main-topic.md" ]] \
    || log_fail "must NOT re-mint RFC-0005 (taken on the unmerged origin side branch)"
  rm -rf "$d"
  log_pass "TEST-003 origin side-branch number scanned and skipped (union candidate scan)"
}

# =============================================================================
# TEST-004 (Spec-AC-02): a naked reservation ref (no doc anywhere) is taken.
test_004_naked_reservation_ref_taken() {
  log_info "TEST-004: a naked reservation ref with no doc anywhere is treated as taken..."
  local d; d="$(mk_repo t004)"
  local bare="$TEST_DIR/origin-t004.git"
  push_raw_ref "$bare" "refs/aai/docnums/RFC-0005" "naked-reservation"
  (cd "$d" && git checkout -q -b feature/four)
  write_draft "$d" rfc RFC four-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-four-topic.md --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0006-four-topic.md"
  [[ ! -f "$d/docs/rfc/RFC-0005-four-topic.md" ]] \
    || log_fail "must NOT re-mint RFC-0005 (a naked reservation ref already claims it)"
  rm -rf "$d"
  log_pass "TEST-004 naked reservation ref treated as taken"
}

# =============================================================================
# TEST-005 (Spec-AC-04): unreachable push target -> provisional marker + warn + exit 0.
test_005_offline_fallback_marker() {
  log_info "TEST-005: unreachable origin -> allocation proceeds, marks number_reserved: false, warns, exit 0..."
  local d; d="$(mk_repo t005 no)"
  (cd "$d" && git remote add origin "$TEST_DIR/does-not-exist-t005.git")
  (cd "$d" && git checkout -q -b feature/five)
  write_draft "$d" rfc RFC unreachable-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-unreachable-topic.md --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must still exit 0 (fail-open with a visible tax): $(cat "$d/alloc.log")"
  local out="$d/docs/rfc/RFC-0001-unreachable-topic.md"
  assert_file "$out"
  grep -qE '^number_reserved:[[:space:]]*false[[:space:]]*$' "$out" \
    || log_fail "must stamp number_reserved: false when reservation push fails"
  assert_contains "$d/alloc.log" "WARNING"
  rm -rf "$d"
  log_pass "TEST-005 offline/no-permission fallback: provisional marker + WARNING + exit 0"
}

# =============================================================================
# TEST-006 (Spec-AC-05a): guard exit 4 on cross-branch collision (staged
# TYPE-NNNN exists on the base ref under a different slug id).
test_006_guard_cross_branch_collision() {
  log_info "TEST-006: --guard exit 4 when staged TYPE-NNNN exists on base ref under a different id..."
  local d; d="$(mk_repo t006)"
  local bare="$TEST_DIR/origin-t006.git"
  cat > "$d/docs/issues/CHANGE-0005-alpha.md" <<'MD'
---
id: alpha
type: change
number: 5
status: done
links:
  pr: []
---
# Alpha
MD
  (cd "$d" && git add docs/issues && git commit -qm "docs: alpha on main" \
     && git push -q origin HEAD:refs/heads/main)
  # a DIFFERENT clone stages CHANGE-0005 under a different id "beta".
  local d2; d2="$TEST_DIR/iso-t006b"
  rm -rf "$d2"; cp -R "$d" "$d2"
  rm -f "$d2/docs/issues/CHANGE-0005-alpha.md"
  cat > "$d2/docs/issues/CHANGE-0005-beta.md" <<'MD'
---
id: beta
type: change
number: 5
status: done
links:
  pr: []
---
# Beta
MD
  (cd "$d2" && git add docs/issues)
  set +e
  (cd "$d2" && node .aai/scripts/allocate-doc-number.mjs --guard --base-ref origin/main > guard.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -eq 4 ]] || log_fail "cross-branch collision must exit 4 (got $rc): $(cat "$d2/guard.log")"
  assert_contains "$d2/guard.log" "beta"
  assert_contains "$d2/guard.log" "alpha"
  # negative control: the SAME id on both sides must NOT trip the predicate.
  local d3; d3="$TEST_DIR/iso-t006c"
  rm -rf "$d3"; cp -R "$d" "$d3"
  (cd "$d3" && git add docs/issues)
  (cd "$d3" && node .aai/scripts/allocate-doc-number.mjs --guard --base-ref origin/main > guard-clean.log 2>&1) \
    || log_fail "matching id on both sides must NOT trip the cross-branch predicate: $(cat "$d3/guard-clean.log")"
  rm -rf "$d" "$d2" "$d3"
  log_pass "TEST-006 guard cross-branch collision exit 4 naming both ids; matching id is a negative control"
}

# =============================================================================
# TEST-007 (Spec-AC-04, Spec-AC-05b): guard blocks number_reserved: false;
# --reserve completes it (marker removed, guard clean) or exits 4 when the
# ref already exists at completion time.
test_007_guard_marker_and_reserve_completion() {
  log_info "TEST-007: --guard blocks number_reserved: false; --reserve completes or exits 4 on collision..."
  local d; d="$(mk_repo t007)"
  local bare="$TEST_DIR/origin-t007.git"
  cat > "$d/docs/issues/CHANGE-0005-gamma.md" <<'MD'
---
id: gamma
type: change
number: 5
status: draft
number_reserved: false
links:
  pr: []
---
# Gamma
MD
  (cd "$d" && git add docs/issues/CHANGE-0005-gamma.md)
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-blocked.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -eq 4 ]] || log_fail "unreserved marker must exit 4 (got $rc): $(cat "$d/guard-blocked.log")"
  assert_contains "$d/guard-blocked.log" "CHANGE-0005-gamma.md"

  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --reserve \
      --path docs/issues/CHANGE-0005-gamma.md > reserve.log 2>&1) \
    || log_fail "--reserve completion must exit 0: $(cat "$d/reserve.log")"
  assert_not_contains "$d/docs/issues/CHANGE-0005-gamma.md" "number_reserved"
  ref_exists "$bare" "refs/aai/docnums/CHANGE-0005" || log_fail "completion must create the reservation ref"
  (cd "$d" && git add docs/issues/CHANGE-0005-gamma.md)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-clean.log 2>&1) \
    || log_fail "guard must be clean after completion: $(cat "$d/guard-clean.log")"

  # ref-exists-at-completion case -> exit 4, naming the collision.
  cat > "$d/docs/issues/CHANGE-0006-delta.md" <<'MD'
---
id: delta
type: change
number: 6
status: draft
number_reserved: false
links:
  pr: []
---
# Delta
MD
  push_raw_ref "$bare" "refs/aai/docnums/CHANGE-0006" "collides-with-delta"
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --reserve \
      --path docs/issues/CHANGE-0006-delta.md > reserve2.log 2>&1)
  rc=$?
  set -e
  [[ "$rc" -eq 4 ]] || log_fail "--reserve on an already-taken ref must exit 4 (got $rc): $(cat "$d/reserve2.log")"
  assert_contains "$d/reserve2.log" "CHANGE-0006"
  grep -qE '^number_reserved:[[:space:]]*false[[:space:]]*$' "$d/docs/issues/CHANGE-0006-delta.md" \
    || log_fail "the marker must remain on an exit-4 completion (never silently cleared)"
  rm -rf "$d"
  log_pass "TEST-007 guard blocks unreserved marker; --reserve completes clean or exits 4 on collision"
}

# =============================================================================
# TEST-008 (Spec-AC-06): spec-lint --slug-handles.
test_008_slug_handles_lint() {
  log_info "TEST-008: spec-lint --slug-handles flags an artifact filename with no merged doc; clean once merged..."
  local d; d="$(mk_repo t008 no)"
  cat > "$d/docs/ai/reviews/review-CHANGE-036.md" <<'MD'
# Review
Notes about CHANGE-036.
MD
  set +e
  (cd "$d" && node .aai/scripts/spec-lint.mjs --slug-handles > lint.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "must exit 1 (findings) when CHANGE-036 has no merged doc (got $rc): $(cat "$d/lint.log")"
  assert_contains "$d/lint.log" "CHANGE-036"
  assert_contains "$d/lint.log" "review-CHANGE-036.md"
  mkdir -p "$d/docs/issues"
  cat > "$d/docs/issues/CHANGE-0036-real-doc.md" <<'MD'
---
id: real-doc
type: change
number: 36
status: done
links:
  pr: []
---
# Real
MD
  (cd "$d" && node .aai/scripts/spec-lint.mjs --slug-handles > lint-clean.log 2>&1) \
    || log_fail "must be clean once CHANGE-0036 exists as a doc: $(cat "$d/lint-clean.log")"
  rm -rf "$d"
  log_pass "TEST-008 slug-handles lint warns on unconfirmed handle, clean once the doc exists"
}

# =============================================================================
# TEST-009 (Spec-AC-07): coupled families union counter + one atomic push.
test_009_coupled_families_union() {
  log_info "TEST-009: coupled_families union (max 5, max 3 -> 6 for both); one atomic push creates both refs..."
  local d; d="$(mk_repo t009)"
  local bare="$TEST_DIR/origin-t009.git"
  printf 'coupled_families:\n  - FAMA+FAMB\n' > "$d/docs/ai/docs-audit.yaml"
  seed_numbered "$d" issues FAMA 5 change
  seed_numbered "$d" issues FAMB 3 change
  (cd "$d" && git add docs/ai/docs-audit.yaml && git commit -qm "docs: coupled_families config" >/dev/null)
  (cd "$d" && git checkout -q -b feature/nine)
  write_draft "$d" issues FAMA paired-topic
  (cd "$d" && git add docs/issues && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/issues/FAMA-DRAFT-paired-topic.md --base-ref main > alloc.log 2>&1) \
    || log_fail "coupled allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/issues/FAMA-0006-paired-topic.md"
  ref_exists "$bare" "refs/aai/docnums/FAMA-0006" || log_fail "FAMA-0006 reservation ref must exist"
  ref_exists "$bare" "refs/aai/docnums/FAMB-0006" \
    || log_fail "FAMB-0006 reservation ref must ALSO exist (coupled union, one atomic push)"
  rm -rf "$d"
  log_pass "TEST-009 coupled union counter (6 for both); one atomic push created both refs"
}

# =============================================================================
# TEST-010 (Spec-AC-07): atomic all-or-nothing (direct unit test of the
# reserveAtomic primitive with two coupled members — see TEST-002 note on why
# this is a direct primitive test rather than a full-CLI race).
test_010_coupled_atomic_all_or_nothing() {
  log_info "TEST-010: one member ref pre-exists -> neither ref created at that number; pair retries together..."
  local d; d="$(mk_repo t010)"
  local bare="$TEST_DIR/origin-t010.git"
  push_raw_ref "$bare" "refs/aai/docnums/FAMB-0006" "racer-owns-famb-6"
  cat > "$d/probe.mjs" <<'EOF'
import { reserveAtomic } from './.aai/scripts/allocate-doc-number.mjs';
import assert from 'node:assert';
const r = reserveAtomic(process.cwd(), 'origin',
  [{ prefix: 'FAMA', width: 4 }, { prefix: 'FAMB', width: 4 }], 6, 50);
assert.strictEqual(r.ok, true, JSON.stringify(r));
assert.strictEqual(r.number, 7, 'must retry PAST 6 (one member taken) and land the PAIR on 7: ' + JSON.stringify(r));
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "TEST-010 atomic all-or-nothing incorrect: $(cat "$d/probe.log")"
  assert_contains "$d/probe.log" "ok"
  if ref_exists "$bare" "refs/aai/docnums/FAMA-0006"; then
    log_fail "FAMA-0006 must NEVER have been created (atomic all-or-nothing: FAMB-0006 was taken)"
  fi
  ref_exists "$bare" "refs/aai/docnums/FAMA-0007" || log_fail "FAMA-0007 must exist (the retried pair)"
  ref_exists "$bare" "refs/aai/docnums/FAMB-0007" || log_fail "FAMB-0007 must exist (the retried pair)"
  rm -rf "$d"
  log_pass "TEST-010 atomic all-or-nothing: neither ref at the colliding number, pair retried together"
}

# =============================================================================
# TEST-011 (Spec-AC-08): back-compat invariant — the existing SPEC-0015 suite
# stays green (D9). By design this test CANNOT be observed RED: it passes
# today and its evidentiary value is that it keeps passing after the change
# (regression guard, not new-behavior proof — see spec Test Plan RED-proof
# exception).
test_011_backcompat_suite() {
  log_info "TEST-011: existing tests/skills/test-aai-doc-numbering.sh suite stays green (D9 back-compat)..."
  assert_companions aai-doc-number-reservation aai-doc-numbering \
    || log_fail "TEST-011 (plan row TEST-024): aai-doc-numbering must be selected with aai-doc-number-reservation"
  log_pass "TEST-011 existing doc-numbering suite is selected with this suite (back-compat invariant, D9)"
}

# =============================================================================
# TEST-012 (Spec-AC-09): CI workflow wiring — deterministic grep assertions.
test_012_ci_wiring() {
  log_info "TEST-012: workflow passes PR base as --base-ref, has slug-handles lint step, enforce gate unchanged..."
  local wf="$PROJECT_ROOT/.github/workflows/docs-numbering.yml"
  assert_file "$wf"
  grep -qE '\-\-guard.*--base-ref|--base-ref.*--guard|base-ref.*allocate-doc-number' "$wf" \
    || log_fail "CI workflow must pass --base-ref to the allocator guard"
  grep -qF "github.base_ref" "$wf" \
    || log_fail "CI workflow must derive --base-ref from the PR target branch (github.base_ref)"
  grep -qF "spec-lint.mjs --slug-handles" "$wf" \
    || log_fail "CI workflow must run spec-lint --slug-handles"
  grep -qF "doc_number_guard" "$wf" \
    || log_fail "CI workflow enforce gate must still key off doc_number_guard"
  log_pass "TEST-012 CI wiring: --base-ref from PR target, slug-handles lint step, enforce gate intact"
}

# =============================================================================
# TEST-013 (Spec-AC-10): docs rows in TECHNOLOGY.md + USER_GUIDE.md.
test_013_docs_rows() {
  log_info "TEST-013: TECHNOLOGY.md + USER_GUIDE.md document reservation/marker/coupled_families/guard..."
  local tech="$PROJECT_ROOT/docs/TECHNOLOGY.md"
  local guide="$PROJECT_ROOT/docs/USER_GUIDE.md"
  assert_file "$tech"; assert_file "$guide"
  grep -qF "refs/aai/docnums" "$tech" || log_fail "TECHNOLOGY.md must document the reservation ref namespace"
  grep -qF "number_reserved" "$tech" || log_fail "TECHNOLOGY.md must document the number_reserved marker"
  grep -qF "coupled_families" "$tech" || log_fail "TECHNOLOGY.md must document coupled_families"
  grep -qF "refs/aai/docnums" "$guide" || log_fail "USER_GUIDE.md must document the reservation ref namespace"
  grep -qF "number_reserved" "$guide" || log_fail "USER_GUIDE.md must document the number_reserved marker"
  grep -qF "coupled_families" "$guide" || log_fail "USER_GUIDE.md must document coupled_families"
  grep -qiE "slug-handles" "$guide" || log_fail "USER_GUIDE.md must document the --slug-handles lint mode"
  log_pass "TEST-013 TECHNOLOGY.md + USER_GUIDE.md document the reservation protocol"
}

# =============================================================================
# TEST-014 (Seam S1): pre-commit host surfaces a NEW-predicate-only failure
# under doc_number_guard: enforce (the guards ride one wiring point).
test_014_seam_precommit_host() {
  log_info "TEST-014: pre-commit host blocks on the NEW predicate alone under doc_number_guard: enforce..."
  local d; d="$(mk_repo t014)"
  seed_numbered "$d" rfc RFC 4
  printf 'doc_number_guard: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  cat > "$d/docs/issues/CHANGE-0005-epsilon.md" <<'MD'
---
id: epsilon
type: change
number: 5
status: draft
number_reserved: false
links:
  pr: []
---
# Epsilon (fully numbered, no DRAFT, no duplicate — ONLY the new predicate fires)
MD
  (cd "$d" && git add docs/issues/CHANGE-0005-epsilon.md docs/ai/docs-audit.yaml)
  set +e
  (cd "$d" && bash .aai/scripts/pre-commit-checks.sh > pc.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -ne 0 ]] || log_fail "host must block on the unreserved-marker predicate under enforce"
  assert_contains "$d/pc.log" "CHANGE-0005-epsilon.md"
  assert_contains "$d/pc.log" "doc_number_guard: enforce"
  rm -rf "$d"
  log_pass "TEST-014 seam S1: pre-commit host surfaces the new-predicate-only failure under enforce"
}

# =============================================================================
# TEST-015 (Seam S3): docs-audit --check --strict raises no frontmatter
# finding for number_reserved: false.
test_015_seam_docs_audit_marker() {
  log_info "TEST-015: docs-audit --check --strict raises no finding for number_reserved: false..."
  local d; d="$(mk_repo t015 no)"
  cat > "$d/docs/issues/CHANGE-0005-provisional.md" <<'MD'
---
id: provisional
type: change
number: 5
status: draft
number_reserved: false
links:
  pr: []
---
# Provisional
MD
  set +e
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event \
      --path docs/issues/CHANGE-0005-provisional.md > audit.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "docs-audit must not fail on number_reserved: false: rc=$rc: $(cat "$d/audit.log")"
  if grep -qi "number_reserved" "$d/audit.log"; then
    log_fail "docs-audit must raise no finding mentioning number_reserved: $(cat "$d/audit.log")"
  fi
  rm -rf "$d"
  log_pass "TEST-015 seam S3: docs-audit raises no frontmatter finding for number_reserved: false"
}

# =============================================================================
# TEST-016 (validation F1, post-implementation defect): two reservation
# attempts from the SAME HEAD (no intervening commit — the common case of two
# clones sharing an unmodified base tip) must NOT both "win" the same number.
# Pre-fix, `pushReservation` pushed `HEAD:<ref>`; when the ref already exists
# at that exact sha, git reports "Everything up-to-date" (exit 0) WITHOUT ever
# evaluating the create-only `--force-with-lease=<ref>:` — a silent false
# success (Validator attack 2a).
test_016_same_sha_retries_not_false_success() {
  log_info "TEST-016 (F1): second same-HEAD reservation attempt must retry, not silently re-win the number..."
  local d; d="$(mk_repo t016)"
  local bare="$TEST_DIR/origin-t016.git"
  cat > "$d/probe.mjs" <<'EOF'
import { reserveAtomic } from './.aai/scripts/allocate-doc-number.mjs';
import assert from 'node:assert';
const r1 = reserveAtomic(process.cwd(), 'origin', [{ prefix: 'CHANGE', width: 4 }], 50, 50);
assert.strictEqual(r1.ok, true, 'first reservation must succeed: ' + JSON.stringify(r1));
assert.strictEqual(r1.number, 50, 'first reservation must land on 50: ' + JSON.stringify(r1));
// Second allocator, SAME repo/HEAD (no intervening commit) — the ref from r1
// now pre-exists at the identical sha a naive re-push would send.
const r2 = reserveAtomic(process.cwd(), 'origin', [{ prefix: 'CHANGE', width: 4 }], 50, 50);
assert.strictEqual(r2.ok, true, 'second reservation must eventually succeed: ' + JSON.stringify(r2));
assert.strictEqual(r2.number, 51,
  'second reservation must be REJECTED on the same-sha collision and retry to 51, not silently re-report 50 (F1): '
  + JSON.stringify(r2));
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "TEST-016 same-sha false-success (F1): $(cat "$d/probe.log")"
  assert_contains "$d/probe.log" "ok"
  ref_exists "$bare" "refs/aai/docnums/CHANGE-0050" || log_fail "CHANGE-0050 (first reservation) must exist"
  ref_exists "$bare" "refs/aai/docnums/CHANGE-0051" || log_fail "CHANGE-0051 (retried second reservation) must exist"
  rm -rf "$d"
  log_pass "TEST-016 same-sha reservation attempt correctly rejected and retried (F1 fixed)"
}

# =============================================================================
# TEST-017 (validation F1 coupled variant): same-HEAD retry with a coupled
# family — pre-fix, one member's same-sha no-op let the WHOLE atomic push
# report success, landing both refs a second time at the same number
# (Validator attack 2e).
test_017_coupled_same_sha_neither_lands() {
  log_info "TEST-017 (F1 coupled): second same-HEAD coupled reservation must retry the PAIR, not false-succeed..."
  local d; d="$(mk_repo t017)"
  local bare="$TEST_DIR/origin-t017.git"
  cat > "$d/probe.mjs" <<'EOF'
import { reserveAtomic } from './.aai/scripts/allocate-doc-number.mjs';
import assert from 'node:assert';
const members = [{ prefix: 'FAMA', width: 4 }, { prefix: 'FAMB', width: 4 }];
const r1 = reserveAtomic(process.cwd(), 'origin', members, 50, 50);
assert.strictEqual(r1.ok, true, JSON.stringify(r1));
assert.strictEqual(r1.number, 50, JSON.stringify(r1));
const r2 = reserveAtomic(process.cwd(), 'origin', members, 50, 50);
assert.strictEqual(r2.ok, true, JSON.stringify(r2));
assert.strictEqual(r2.number, 51,
  'coupled retry must land the PAIR on 51, not silently re-win 50 for either member (F1): ' + JSON.stringify(r2));
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "TEST-017 coupled same-sha false-success (F1): $(cat "$d/probe.log")"
  assert_contains "$d/probe.log" "ok"
  ref_exists "$bare" "refs/aai/docnums/FAMA-0051" || log_fail "FAMA-0051 (retried pair) must exist"
  ref_exists "$bare" "refs/aai/docnums/FAMB-0051" || log_fail "FAMB-0051 (retried pair) must exist"
  rm -rf "$d"
  log_pass "TEST-017 coupled same-sha reservation correctly retried as a pair (F1 fixed)"
}

# =============================================================================
# TEST-018 (validation F2): a permission-denied / unpacker-error push failure
# (read-only bare origin — NOT an unreachable path, which TEST-005 already
# covers) must fall through to the D4 provisional path (number_reserved:
# false + WARNING + exit 0), never the 50-attempt retry storm ending in
# die(4) (Validator attack 2c permission variant).
test_018_readonly_origin_provisional_no_retry_storm() {
  log_info "TEST-018 (F2): permission-denied origin -> provisional marker + exit 0, no retry storm..."
  local d; d="$(mk_repo t018 no)"
  local bare="$TEST_DIR/origin-t018-ro.git"
  git init -q --bare "$bare"
  chmod -R a-w "$bare"
  (cd "$d" && git remote add origin "$bare")
  (cd "$d" && git checkout -q -b feature/eighteen)
  write_draft "$d" rfc RFC readonly-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  local start_ts end_ts elapsed rc
  start_ts=$(date +%s)
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-readonly-topic.md --base-ref main > alloc.log 2>&1)
  rc=$?
  set -e
  end_ts=$(date +%s)
  chmod -R u+w "$bare"
  [[ "$rc" -eq 0 ]] \
    || log_fail "read-only-origin push failure must still exit 0 (F2 fail-open, got $rc): $(cat "$d/alloc.log")"
  local out="$d/docs/rfc/RFC-0001-readonly-topic.md"
  assert_file "$out"
  grep -qE '^number_reserved:[[:space:]]*false[[:space:]]*$' "$out" \
    || log_fail "permission-denied push must stamp number_reserved: false (F2), not silently drop the marker"
  assert_contains "$d/alloc.log" "WARNING"
  elapsed=$(( end_ts - start_ts ))
  [[ "$elapsed" -le 20 ]] \
    || log_fail "must not retry-storm on a non-collision failure (F2): took ${elapsed}s (50 futile retries pre-fix)"
  rm -rf "$d" "$bare"
  log_pass "TEST-018 permission-denied origin: provisional marker + WARNING + exit 0, no retry storm (F2 fixed)"
}

# =============================================================================
# TEST-101 (Spec-AC-01): full-CLI allocation rewrites the DRAFT ref to the
# numbered basename across every newly-scanned committed-class tree (product,
# reviews, sessions, knowledge, root README/CHANGELOG). Also exercises the
# degenerate/empty-collection shape (a same-tree file with NO draft reference
# must stay untouched — the unchanged-guard path) as a negative control.
test_101_widen_rewrite_scan() {
  log_info "TEST-101: full-CLI allocation rewrites refs in product, reviews, sessions, knowledge, root README/CHANGELOG..."
  local d; d="$(mk_repo t101)"
  (cd "$d" && git checkout -q -b feature/101)
  write_draft "$d" rfc RFC widen-topic
  local old="RFC-DRAFT-widen-topic" new="RFC-0001-widen-topic"
  printf '# Product doc\nSee %s for details.\n' "$old" > "$d/docs/product/uses-draft.md"
  printf '# Review\nRefs %s.\n' "$old" > "$d/docs/ai/reviews/review-widen.md"
  printf '# Session\nDiscussed %s.\n' "$old" > "$d/docs/project-sessions/2026-07-27-widen.md"
  printf '# Knowledge\nLink to %s.\n' "$old" > "$d/docs/knowledge/widen-notes.md"
  printf '# README\nSee %s.\n' "$old" > "$d/README.md"
  printf '# Changelog\n- Added %s.\n' "$old" > "$d/CHANGELOG.md"
  # negative control / degenerate case: a product doc with NO draft reference.
  printf '# Unrelated\nNothing to see here.\n' > "$d/docs/product/unrelated.md"
  local unrelated_before
  unrelated_before="$(shasum -a 256 "$d/docs/product/unrelated.md" | awk '{print $1}')"
  (cd "$d" && git add -A && git commit -qm "docs: draft + references" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-widen-topic.md --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0001-widen-topic.md"
  for f in docs/product/uses-draft.md docs/ai/reviews/review-widen.md \
           docs/project-sessions/2026-07-27-widen.md docs/knowledge/widen-notes.md \
           README.md CHANGELOG.md; do
    assert_contains "$d/$f" "$new"
    assert_not_contains "$d/$f" "$old"
  done
  local unrelated_after
  unrelated_after="$(shasum -a 256 "$d/docs/product/unrelated.md" | awk '{print $1}')"
  [[ "$unrelated_before" == "$unrelated_after" ]] \
    || log_fail "a same-tree file with no draft reference must stay byte-identical (unchanged guard)"
  rm -rf "$d"
  log_pass "TEST-101 widened rewrite scan: all six newly-scanned trees rewritten; unrelated file untouched"
}

# =============================================================================
# TEST-102 (Spec-AC-01, seam S2): self-reference in the renamed draft body is
# rewritten after the rename (the just-renamed file lives in a scanned dir).
test_102_self_reference_seam_s2() {
  log_info "TEST-102: self-reference in the renamed draft body is rewritten (seam S2)..."
  local d; d="$(mk_repo t102)"
  (cd "$d" && git checkout -q -b feature/102)
  local slug="self-ref-topic"
  cat > "$d/docs/rfc/RFC-DRAFT-$slug.md" <<MD
---
id: $slug
type: rfc
number: null
status: draft
links:
  pr: []
---
# Draft: $slug
See also RFC-DRAFT-$slug.md for the canonical link.
MD
  (cd "$d" && git add docs/rfc && git commit -qm "docs: self-referencing draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path "docs/rfc/RFC-DRAFT-$slug.md" --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  local out="$d/docs/rfc/RFC-0001-$slug.md"
  assert_file "$out"
  assert_contains "$out" "RFC-0001-$slug.md"
  assert_not_contains "$out" "RFC-DRAFT-$slug.md"
  rm -rf "$d"
  log_pass "TEST-102 seam S2: self-reference in the renamed draft body rewritten"
}

# =============================================================================
# TEST-103 (Spec-AC-02): excluded fixture files (docs/archive, and
# docs/ai/reports nested BESIDE the scanned docs/ai/reviews) stay byte-
# identical, even though they carry the exact DRAFT token (negative control:
# the token must NOT trigger a rewrite in an excluded tree).
test_103_excluded_trees_byte_identical() {
  log_info "TEST-103: excluded fixture files (docs/archive, docs/ai/reports beside docs/ai/reviews) byte-identical..."
  local d; d="$(mk_repo t103)"
  (cd "$d" && git checkout -q -b feature/103)
  write_draft "$d" rfc RFC excl-topic
  local old="RFC-DRAFT-excl-topic"
  printf '# Archived\nStale ref %s.\n' "$old" > "$d/docs/archive/stale.md"
  printf '# Report spool\nStale ref %s.\n' "$old" > "$d/docs/ai/reports/spool.md"
  (cd "$d" && git add -A && git commit -qm "docs: draft + excluded fixtures" >/dev/null)
  local before_archive before_reports
  before_archive="$(shasum -a 256 "$d/docs/archive/stale.md" | awk '{print $1}')"
  before_reports="$(shasum -a 256 "$d/docs/ai/reports/spool.md" | awk '{print $1}')"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-excl-topic.md --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  local after_archive after_reports
  after_archive="$(shasum -a 256 "$d/docs/archive/stale.md" | awk '{print $1}')"
  after_reports="$(shasum -a 256 "$d/docs/ai/reports/spool.md" | awk '{print $1}')"
  [[ "$before_archive" == "$after_archive" ]] || log_fail "docs/archive fixture must be byte-identical after allocation"
  [[ "$before_reports" == "$after_reports" ]] \
    || log_fail "docs/ai/reports fixture (nested beside scanned docs/ai/reviews) must be byte-identical after allocation"
  assert_contains "$d/docs/archive/stale.md" "$old"
  assert_contains "$d/docs/ai/reports/spool.md" "$old"
  rm -rf "$d"
  log_pass "TEST-103 excluded trees byte-identical; nested docs/ai/reports beside scanned docs/ai/reviews untouched"
}

# =============================================================================
# TEST-104 (Spec-AC-03): a second allocation run is a clean no-op (no DRAFT
# remains); every rewrite-tree file is sha-unchanged between run1-after and
# run2-after (fully-covered / zero-remainder shape).
test_104_idempotent_second_run() {
  log_info "TEST-104: second allocation run is a no-op; rewrite-tree files sha-unchanged run1-after vs run2-after..."
  local d; d="$(mk_repo t104)"
  (cd "$d" && git checkout -q -b feature/104)
  write_draft "$d" rfc RFC idem-topic
  local old="RFC-DRAFT-idem-topic"
  printf '# Product\nSee %s.\n' "$old" > "$d/docs/product/idem.md"
  (cd "$d" && git add -A && git commit -qm "docs: draft + ref" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-idem-topic.md --base-ref main > alloc1.log 2>&1) \
    || log_fail "first allocation must exit 0: $(cat "$d/alloc1.log")"
  local sha_after1
  sha_after1="$(shasum -a 256 "$d/docs/product/idem.md" | awk '{print $1}')"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --all --base-ref main > alloc2.log 2>&1) \
    || log_fail "second allocation must exit 0: $(cat "$d/alloc2.log")"
  assert_contains "$d/alloc2.log" "nothing to do"
  local sha_after2
  sha_after2="$(shasum -a 256 "$d/docs/product/idem.md" | awk '{print $1}')"
  [[ "$sha_after1" == "$sha_after2" ]] \
    || log_fail "docs/product fixture must be sha-unchanged between run1-after and run2-after"
  rm -rf "$d"
  log_pass "TEST-104 idempotent second run: no-op, rewrite-tree file sha-unchanged"
}

# =============================================================================
# TEST-105 (Spec-AC-04): --dry-run reports the planned per-tree rewrite set
# and writes nothing; every fixture file (draft and reference) stays byte-
# identical to its pre-run state; the DRAFT file is still present.
test_105_dry_run_reports_and_no_write() {
  log_info "TEST-105: dry-run reports planned per-tree rewrites and writes nothing; DRAFT still present..."
  local d; d="$(mk_repo t105)"
  (cd "$d" && git checkout -q -b feature/105)
  write_draft "$d" rfc RFC dryrun-topic
  local old="RFC-DRAFT-dryrun-topic"
  printf '# Product\nSee %s.\n' "$old" > "$d/docs/product/dry.md"
  (cd "$d" && git add -A && git commit -qm "docs: draft + ref" >/dev/null)
  local before_product before_draft
  before_product="$(shasum -a 256 "$d/docs/product/dry.md" | awk '{print $1}')"
  before_draft="$(shasum -a 256 "$d/docs/rfc/RFC-DRAFT-dryrun-topic.md" | awk '{print $1}')"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-dryrun-topic.md --base-ref main --dry-run > dry.log 2>&1) \
    || log_fail "dry-run must exit 0: $(cat "$d/dry.log")"
  assert_contains "$d/dry.log" "docs/product"
  assert_contains "$d/dry.log" "dry.md"
  assert_file "$d/docs/rfc/RFC-DRAFT-dryrun-topic.md"
  [[ ! -f "$d/docs/rfc/RFC-0001-dryrun-topic.md" ]] || log_fail "dry-run must not rename the draft"
  local after_product after_draft
  after_product="$(shasum -a 256 "$d/docs/product/dry.md" | awk '{print $1}')"
  after_draft="$(shasum -a 256 "$d/docs/rfc/RFC-DRAFT-dryrun-topic.md" | awk '{print $1}')"
  [[ "$before_product" == "$after_product" ]] || log_fail "dry-run must not write the docs/product fixture"
  [[ "$before_draft" == "$after_draft" ]] || log_fail "dry-run must not touch the DRAFT file"
  rm -rf "$d"
  log_pass "TEST-105 dry-run reports planned per-tree rewrites; writes nothing; DRAFT still present"
}

# =============================================================================
# TEST-106 (Spec-AC-05): a probe imports REWRITE_TREES and EXCLUDED_TREES and
# asserts membership (structural teeth — a single exported constant, not a
# second matcher).
test_106_rewrite_trees_constants_probe() {
  log_info "TEST-106: probe imports REWRITE_TREES/EXCLUDED_TREES and asserts membership..."
  local d; d="$(mk_repo t106 no)"
  cat > "$d/probe.mjs" <<'EOF'
// Namespace import (not a named import) so a not-yet-exported constant
// surfaces as the probe's OWN assert.ok failure (RED_CLASS: product_red)
// rather than an ESM SyntaxError at module-load time (which would die before
// any assertion ran and classify as infra_fail).
import * as mod from './.aai/scripts/allocate-doc-number.mjs';
import assert from 'node:assert';
assert.ok(Array.isArray(mod.REWRITE_TREES),
  'REWRITE_TREES must be an exported array (got: ' + typeof mod.REWRITE_TREES + ')');
assert.ok(Array.isArray(mod.EXCLUDED_TREES),
  'EXCLUDED_TREES must be an exported array (got: ' + typeof mod.EXCLUDED_TREES + ')');
assert.ok(mod.REWRITE_TREES.includes('docs/product'), 'REWRITE_TREES must include docs/product');
assert.ok(mod.EXCLUDED_TREES.includes('docs/archive'), 'EXCLUDED_TREES must include docs/archive');
assert.ok(mod.EXCLUDED_TREES.includes('docs/ai/reports'), 'EXCLUDED_TREES must include docs/ai/reports');
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "TEST-106 constants probe failed: $(cat "$d/probe.log")"
  assert_contains "$d/probe.log" "ok"
  rm -rf "$d"
  log_pass "TEST-106 REWRITE_TREES/EXCLUDED_TREES exported and carry the expected membership"
}

# =============================================================================
# TEST-107 (Spec-AC-06): existing allocation/collision/guard suites pass
# unchanged (regression guard). Exempt from RED-proof by design (spec Test
# Plan): it passes today and its evidentiary value is staying green.
test_107_regression_doc_numbering_suite() {
  log_info "TEST-107: existing allocation/collision/guard suites pass unchanged (regression)..."
  assert_companions aai-doc-number-reservation aai-doc-numbering \
    || log_fail "TEST-107 (plan row TEST-024): aai-doc-numbering must be selected with aai-doc-number-reservation"
  log_pass "TEST-107 existing doc-numbering suite is selected with this suite (regression guard)"
}

# =============================================================================
# TEST-108 (Spec-AC-07): targeted allocator suites are green locally; PR CI
# full framework is the authoritative gate. Like TEST-107, this is a
# suite-level meta-assertion (not new allocator behavior), so it is treated
# as regression-shaped and exempt from a standalone RED-proof: its real
# evidence is the exit code of THIS suite's own run (TEST-101..107 above),
# which the outer test harness (aai-run-tests.sh) observes. This function
# adds a deterministic, non-recursive wiring check (both targeted suite files
# present, syntactically valid, and executable) rather than re-invoking this
# same suite file from within itself, which would recurse without bound.
test_108_targeted_suites_wiring() {
  log_info "TEST-108: targeted allocator suites are present and syntactically valid (Spec-AC-07)..."
  local this_suite="$PROJECT_ROOT/tests/skills/test-aai-doc-number-reservation.sh"
  local sibling_suite="$PROJECT_ROOT/tests/skills/test-aai-doc-numbering.sh"
  assert_file "$this_suite"
  assert_file "$sibling_suite"
  # Both suites are invoked as `bash <path>` (see TEST-107 / aai-run-tests.sh),
  # not executed directly, so only readability + syntax validity are asserted
  # — no execute-bit requirement (test-aai-doc-numbering.sh legitimately ships
  # without one).
  [[ -r "$this_suite" ]] || log_fail "this suite must be readable"
  [[ -r "$sibling_suite" ]] || log_fail "the sibling doc-numbering suite must be readable"
  bash -n "$this_suite" || log_fail "this suite must be syntactically valid bash"
  bash -n "$sibling_suite" || log_fail "the sibling doc-numbering suite must be syntactically valid bash"
  log_pass "TEST-108 targeted allocator suites present and syntactically valid; PR CI full framework remains authoritative"
}


# TEST-109 (review NB-1, PR allocator-rewrite-all-trees): the isExcludedTree
# separator guard is load-bearing in COMMITTED coverage — no excluded tree is
# nested under a scanned root in the real repo, so TEST-103 alone would pass
# even with a no-op guard. Probe the exported predicate directly: exact tree,
# nested file, separator guard (reports vs reports-extra), non-excluded root.
test_109_excluded_guard_unit_probe() {
  log_info "TEST-109: isExcludedTree unit probe (nested, separator guard, negatives)..."
  local out
  out="$(node --input-type=module -e "
    import { isExcludedTree } from '$PROJECT_ROOT/.aai/scripts/allocate-doc-number.mjs';
    const cases = [
      ['docs/ai/reports/spool.md', true],
      ['docs/ai/reports', true],
      ['docs/ai/reports-extra/file.md', false],
      ['docs/archive/deep/nested/old.md', true],
      ['docs/knowledge/FACTS.md', false],
      ['docs/product/x.md', false],
    ];
    let bad = 0;
    for (const [rel, want] of cases) {
      const got = isExcludedTree(rel);
      if (got !== want) { console.log('MISMATCH ' + rel + ' got=' + got + ' want=' + want); bad++; }
    }
    console.log(bad === 0 ? 'PROBE_OK' : 'PROBE_FAIL');
  " 2>&1)" || log_fail "TEST-109: probe execution failed: $out"
  [[ "$out" == *PROBE_OK* ]] || log_fail "TEST-109: guard probe mismatches: $out"
  log_pass "TEST-109 isExcludedTree guard probe (nested + separator + negatives)"
}

# =============================================================================
# Azure Repos reservation transport (ISSUE-DRAFT azure-rejects-doc-number-
# reservation-push / SPEC-DRAFT spec-azure-rejects-doc-number-reservation-push).
#
# The Azure-shaped stub: a LOCAL bare origin with receive.advertiseAtomic=false
# (Azure Repos does not advertise atomic push), a clone pre-push hook that
# prints the git-lfs locking advisory and exits 0, and `platform: azure`
# recorded in docs/ai/pr-config.yaml. Every new test exports
# GIT_ALLOW_PROTOCOL=file, so no transport but the local file system can be
# reached even where an origin URL names an Azure host.

# mk_azure_repo <label> [platform-record]  — echoes the repo path. An empty
# record leaves docs/ai/pr-config.yaml absent (detection from the URL only).
mk_azure_repo() {
  local label="$1" record="${2-azure}"
  local d; d="$(mk_repo "$label")"
  local bare="$TEST_DIR/origin-$label.git"
  git -C "$bare" config receive.advertiseAtomic false
  git -C "$d" config core.hooksPath .git/hooks
  mkdir -p "$d/.git/hooks"
  cat > "$d/.git/hooks/pre-push" <<'HOOK'
#!/bin/sh
echo "Locking support detected on remote \"$1\". Consider enabling it with:" >&2
echo "  \$ git config lfs.$2/info/lfs.locksverify true" >&2
cat >/dev/null
exit 0
HOOK
  chmod +x "$d/.git/hooks/pre-push"
  if [[ -n "$record" ]]; then
    printf 'platform: %s\n' "$record" > "$d/docs/ai/pr-config.yaml"
    (cd "$d" && git add docs/ai/pr-config.yaml && git commit -qm "chore: record platform" >/dev/null)
  fi
  printf '%s' "$d"
}

# The stub must refuse --atomic exactly as Azure does, or the tests prove
# nothing (a vacuous green on an atomic-capable stub).
assert_stub_refuses_atomic() {
  local d="$1" out sha
  sha="$(git -C "$d" commit-tree 4b825dc642cb6eb9a060e54bf8d69288fbee4904 -m stub-probe)"
  set +e
  out="$(git -C "$d" push --atomic origin "${sha}:refs/aai/stub-probe" 2>&1)"
  set -e
  [[ "$out" == *"does not support --atomic push"* ]] \
    || log_fail "stub origin must refuse --atomic like Azure Repos: $out"
}

write_coupled_config() {  # write_coupled_config <repo>
  local d="$1"
  printf 'coupled_families:\n  - FAMA+FAMB\n' > "$d/docs/ai/docs-audit.yaml"
  seed_numbered "$d" issues FAMA 5 change
  seed_numbered "$d" issues FAMB 3 change
  (cd "$d" && git add docs/ai/docs-audit.yaml && git commit -qm "docs: coupled_families config" >/dev/null)
}

# TEST-4141 (Spec-AC-01)
test_301_azure_singleton_confirmed() {
  local CUR_TEST=TEST-4141
  log_info "TEST-4141: Azure stub, singleton -> confirmed number, ref in origin, no marker..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_azure_repo t301)"
  local bare="$TEST_DIR/origin-t301.git"
  assert_stub_refuses_atomic "$d"
  (cd "$d" && git checkout -q -b feature/az-one)
  write_draft "$d" rfc RFC az-one
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-az-one.md --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0001-az-one.md"
  ref_exists "$bare" "refs/aai/docnums/RFC-0001" \
    || log_fail "refs/aai/docnums/RFC-0001 must exist in the Azure-shaped origin: $(cat "$d/alloc.log")"
  assert_not_contains "$d/docs/rfc/RFC-0001-az-one.md" "number_reserved"
  assert_not_contains "$d/alloc.log" "WARNING"
  rm -rf "${d:?}"
  log_pass "TEST-4141 Azure singleton reserved without --atomic; no provisional marker"
}

# TEST-4142 (Spec-AC-02)
test_302_azure_coupled_family_confirmed() {
  local CUR_TEST=TEST-4142
  log_info "TEST-4142: Azure stub, coupled FAMA+FAMB -> both refs at 6, no marker..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_azure_repo t302)"
  local bare="$TEST_DIR/origin-t302.git"
  write_coupled_config "$d"
  (cd "$d" && git checkout -q -b feature/az-pair)
  write_draft "$d" issues FAMA az-pair
  (cd "$d" && git add docs/issues && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/issues/FAMA-DRAFT-az-pair.md --base-ref main > alloc.log 2>&1) \
    || log_fail "coupled allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/issues/FAMA-0006-az-pair.md"
  ref_exists "$bare" "refs/aai/docnums/FAMA-0006" || log_fail "FAMA-0006 must exist: $(cat "$d/alloc.log")"
  ref_exists "$bare" "refs/aai/docnums/FAMB-0006" || log_fail "FAMB-0006 must exist: $(cat "$d/alloc.log")"
  assert_not_contains "$d/docs/issues/FAMA-0006-az-pair.md" "number_reserved"
  rm -rf "${d:?}"
  log_pass "TEST-4142 Azure coupled family reserved member by member; no marker"
}

# TEST-4143 (Spec-AC-02)
test_303_azure_coupled_partial_released() {
  local CUR_TEST=TEST-4143
  log_info "TEST-4143: Azure stub, FAMB-0006 taken -> FAMA-0006 released, pair lands on 7..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_azure_repo t303)"
  local bare="$TEST_DIR/origin-t303.git"
  push_raw_ref "$bare" "refs/aai/docnums/FAMB-0006" "racer-owns-famb-6"
  cat > "$d/probe.mjs" <<'EOF'
import { reserveAtomic } from './.aai/scripts/allocate-doc-number.mjs';
import assert from 'node:assert';
const r = reserveAtomic(process.cwd(), 'origin',
  [{ prefix: 'FAMA', width: 4 }, { prefix: 'FAMB', width: 4 }], 6, 50);
assert.strictEqual(r.ok, true, 'Azure pair reservation must succeed: ' + JSON.stringify(r));
assert.strictEqual(r.number, 7, 'pair must retry past 6 and land on 7: ' + JSON.stringify(r));
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "TEST-4143 partial claim not handled: $(cat "$d/probe.log")"
  if ref_exists "$bare" "refs/aai/docnums/FAMA-0006"; then
    log_fail "FAMA-0006 was claimed then must have been released when FAMB-0006 collided"
  fi
  ref_exists "$bare" "refs/aai/docnums/FAMB-0006" || log_fail "the racer's FAMB-0006 must be untouched"
  ref_exists "$bare" "refs/aai/docnums/FAMA-0007" || log_fail "FAMA-0007 must exist"
  ref_exists "$bare" "refs/aai/docnums/FAMB-0007" || log_fail "FAMB-0007 must exist"
  rm -rf "${d:?}"
  log_pass "TEST-4143 Azure partial claim released; family retried together at 7"
}

# TEST-4144 (Spec-AC-03)
test_304_azure_race_one_winner() {
  local CUR_TEST=TEST-4144
  log_info "TEST-4144: two clones on one Azure stub reserve from 5 -> exactly one gets 5..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d1; d1="$(mk_azure_repo t304)"
  local d2="$TEST_DIR/iso-t304b"
  rm -rf "${d2:?}"; cp -R "$d1" "$d2"
  local d probe
  for d in "$d1" "$d2"; do
    cat > "$d/probe.mjs" <<'EOF'
import { reserveAtomic } from './.aai/scripts/allocate-doc-number.mjs';
const fam = process.argv[2] === 'pair'
  ? [{ prefix: 'FAMA', width: 4 }, { prefix: 'FAMB', width: 4 }]
  : [{ prefix: process.argv[2], width: 4 }];
const r = reserveAtomic(process.cwd(), 'origin', fam, 5, 50);
console.log(r.ok ? `won ${r.number}` : `failed ${r.collision ? 'collision' : 'other'}`);
EOF
  done
  local a b round
  # Arm 1 (deterministic contention): clone 1 first, then clone 2 from the same start.
  (cd "$d1" && node probe.mjs SEQ > seq.out 2>&1); (cd "$d2" && node probe.mjs SEQ > seq.out 2>&1)
  a="$(cat "$d1/seq.out")"; b="$(cat "$d2/seq.out")"
  [[ "$a" == "won 5" && "$b" == "won 6" ]] \
    || log_fail "sequential contenders must get 5 then 6 (got '$a' / '$b')"
  # Arm 2 (concurrent): singleton and coupled pair, started together.
  for round in CHANGE pair; do
    (cd "$d1" && node probe.mjs "$round" > "race-$round.out" 2>&1) &
    local p1=$!
    (cd "$d2" && node probe.mjs "$round" > "race-$round.out" 2>&1) &
    local p2=$!
    wait "$p1"; wait "$p2"
    a="$(cat "$d1/race-$round.out")"; b="$(cat "$d2/race-$round.out")"
    local fives=0
    [[ "$a" == "won 5" ]] && fives=$((fives + 1))
    [[ "$b" == "won 5" ]] && fives=$((fives + 1))
    [[ "$fives" -eq 1 ]] || log_fail "race ($round): exactly one clone must win 5 (got '$a' / '$b')"
    [[ "$a" != "$b" ]] || log_fail "race ($round): both clones reported '$a'"
  done
  rm -rf "${d1:?}" "${d2:?}"
  log_pass "TEST-4144 Azure contention: one winner per number, sequential and concurrent"
}

# TEST-4145 (Spec-AC-04)
test_305_azure_reserve_completes_provisional() {
  local CUR_TEST=TEST-4145
  log_info "TEST-4145: Azure stub, existing number_reserved: false doc -> --reserve completes; taken ref exits 4..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_azure_repo t305)"
  local bare="$TEST_DIR/origin-t305.git"
  cat > "$d/docs/issues/CHANGE-0005-gamma.md" <<'MD'
---
id: gamma
type: change
number: 5
status: draft
number_reserved: false
links:
  pr: []
---
# Gamma
MD
  (cd "$d" && git add docs/issues/CHANGE-0005-gamma.md)
  local rc
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-blocked.log 2>&1); rc=$?
  set -e
  [[ "$rc" -eq 4 ]] || log_fail "unreserved marker must exit 4 before completion (got $rc)"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --reserve \
      --path docs/issues/CHANGE-0005-gamma.md > reserve.log 2>&1) \
    || log_fail "--reserve must exit 0: $(cat "$d/reserve.log")"
  assert_not_contains "$d/docs/issues/CHANGE-0005-gamma.md" "number_reserved"
  ref_exists "$bare" "refs/aai/docnums/CHANGE-0005" \
    || log_fail "completion must create the ref on the Azure stub: $(cat "$d/reserve.log")"
  (cd "$d" && git add docs/issues/CHANGE-0005-gamma.md)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-clean.log 2>&1) \
    || log_fail "guard must pass after completion: $(cat "$d/guard-clean.log")"
  cat > "$d/docs/issues/CHANGE-0006-delta.md" <<'MD'
---
id: delta
type: change
number: 6
status: draft
number_reserved: false
links:
  pr: []
---
# Delta
MD
  push_raw_ref "$bare" "refs/aai/docnums/CHANGE-0006" "collides-with-delta"
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --reserve \
      --path docs/issues/CHANGE-0006-delta.md > reserve2.log 2>&1); rc=$?
  set -e
  [[ "$rc" -eq 4 ]] || log_fail "--reserve on a taken ref must exit 4 (got $rc): $(cat "$d/reserve2.log")"
  grep -qE '^number_reserved:[[:space:]]*false[[:space:]]*$' "$d/docs/issues/CHANGE-0006-delta.md" \
    || log_fail "the marker must stay on an exit-4 completion"
  rm -rf "${d:?}"
  log_pass "TEST-4145 Azure --reserve completes a provisional doc; guard clean; collision exits 4"
}

# TEST-4146 (Spec-AC-05)
test_306_azure_rejection_reason_verbatim() {
  local CUR_TEST=TEST-4146
  log_info "TEST-4146: Azure stub refusing refs/aai/* -> one push, marker, remote reason verbatim, no lfs line..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_azure_repo t306)"
  local bare="$TEST_DIR/origin-t306.git"
  local count="$TEST_DIR/t306-hook-count"
  : > "$count"
  cat > "$bare/hooks/pre-receive" <<HOOK
#!/bin/sh
echo invoked >> "$count"
while read old new ref; do
  case "\$ref" in
    refs/heads/*|refs/tags/*) ;;
    *) echo "TF401999-STUB: custom ref namespace \$ref is refused by this server" >&2; exit 1 ;;
  esac
done
exit 0
HOOK
  chmod +x "$bare/hooks/pre-receive"
  (cd "$d" && git checkout -q -b feature/az-refused)
  write_draft "$d" rfc RFC az-refused
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-az-refused.md --base-ref main > alloc.log 2>&1) \
    || log_fail "a refused reservation must still exit 0 (provisional): $(cat "$d/alloc.log")"
  grep -qE '^number_reserved:[[:space:]]*false[[:space:]]*$' "$d/docs/rfc/RFC-0001-az-refused.md" \
    || log_fail "a refused reservation must stamp number_reserved: false"
  assert_contains "$d/alloc.log" "remote: TF401999-STUB: custom ref namespace refs/aai/docnums/RFC-0001 is refused by this server"
  assert_contains "$d/alloc.log" "(pre-receive hook declined)"
  assert_not_contains "$d/alloc.log" "Locking support detected"
  assert_contains "$d/alloc.log" "git-lfs locking advisory omitted"
  local n; n="$(wc -l < "$count" | tr -d ' ')"
  [[ "$n" -eq 1 ]] || log_fail "a non-collision refusal must make exactly one push (hook ran $n times)"
  rm -rf "${d:?}"
  log_pass "TEST-4146 Azure refusal: one push, provisional, remote reason verbatim, lfs advisory set aside"
}

# TEST-4147 (Spec-AC-05)
test_307_push_failure_masks_credentials() {
  local CUR_TEST=TEST-4147
  log_info "TEST-4147: describePushFailure masks URL credentials and drops the lfs advisory..."
  local d; d="$(mk_repo t307 no)"
  cat > "$d/probe.mjs" <<'EOF'
import assert from 'node:assert';
const m = await import('./.aai/scripts/allocate-doc-number.mjs');
assert.strictEqual(typeof m.describePushFailure, 'function', 'describePushFailure must be exported');
const raw = [
  'Locking support detected on remote "origin". Consider enabling it with:',
  '  $ git config lfs.https://dev.azure.com/acme/p/_git/r.git/info/lfs.locksverify true',
  'Remote "origin" does not support the Git LFS locking API. Consider disabling it with:',
  '  $ git config lfs.https://dev.azure.com/acme/p/_git/r.git/info/lfs.locksverify false',
  "fatal: unable to access 'https://user:s3cr3t-pat@dev.azure.com/acme/p/_git/r/': The requested URL returned error: 403",
].join('\n');
const out = m.describePushFailure(raw);
assert.ok(!out.includes('s3cr3t-pat'), 'credential must be masked: ' + out);
assert.ok(out.includes('https://dev.azure.com/acme/p/_git/r/'), 'host and path must stay: ' + out);
assert.ok(out.includes('returned error: 403'), 'reason must stay verbatim: ' + out);
assert.ok(!out.includes('Locking support detected'), 'lfs advisory must be dropped: ' + out);
assert.ok(!out.includes('Git LFS locking API') && !out.includes('locksverify'), 'every lfs locking advisory line must be dropped: ' + out);
assert.ok(out.includes('git-lfs locking advisory omitted'), 'omission must be named: ' + out);
assert.strictEqual(m.describePushFailure('error: plain'), 'error: plain', 'no advisory, no note');
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 || log_fail "$(cat "$d/probe.log")"
  rm -rf "${d:?}"
  log_pass "TEST-4147 credentials masked, reason verbatim, lfs advisory named and dropped"
}

# TEST-4148 (Spec-AC-06)
test_308_transport_selected_by_detection() {
  local CUR_TEST=TEST-4148
  log_info "TEST-4148: transport chosen only by resolvePlatform (record or Azure URL)..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  # Arm a: Azure origin URL, no record; pushes go to the local stub via pushurl.
  local d; d="$(mk_azure_repo t308a "")"
  local bare="$TEST_DIR/origin-t308a.git"
  [[ ! -f "$d/docs/ai/pr-config.yaml" ]] || log_fail "arm a must have no platform record"
  (cd "$d" && git remote set-url origin "https://dev.azure.com/acme/proj/_git/repo" \
     && git remote set-url --push origin "$bare")
  write_coupled_config "$d"
  (cd "$d" && git checkout -q -b feature/az-url)
  write_draft "$d" issues FAMA az-url
  (cd "$d" && git add docs/issues && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/issues/FAMA-DRAFT-az-url.md --base-ref main > alloc.log 2>&1) \
    || log_fail "arm a allocation must exit 0: $(cat "$d/alloc.log")"
  assert_not_contains "$d/docs/issues/FAMA-0006-az-url.md" "number_reserved"
  ref_exists "$bare" "refs/aai/docnums/FAMA-0006" || log_fail "arm a: FAMA-0006 must exist: $(cat "$d/alloc.log")"
  ref_exists "$bare" "refs/aai/docnums/FAMB-0006" || log_fail "arm a: FAMB-0006 must exist"
  # Arm b: the exported choice for each other classification.
  local g; g="$(mk_azure_repo t308b github)"
  local u; u="$(mk_azure_repo t308c "")"
  local n; n="$(mk_repo t308d no)"
  local z; z="$(mk_azure_repo t308e azure)"
  cat > "$d/probe.mjs" <<'EOF'
import assert from 'node:assert';
const m = await import(process.argv[2] + '/.aai/scripts/allocate-doc-number.mjs');
assert.strictEqual(typeof m.reservationTransportFor, 'function', 'reservationTransportFor must be exported');
const [, , , g, u, n, z] = process.argv;
assert.strictEqual(m.reservationTransportFor(g, 'origin'), 'default', 'recorded github -> default');
assert.strictEqual(m.reservationTransportFor(u, 'origin'), 'default', 'unknown local origin -> default');
assert.strictEqual(m.reservationTransportFor(n, 'origin'), 'default', 'no origin -> default');
assert.strictEqual(m.reservationTransportFor(z, 'origin'), 'azure-sequential', 'recorded azure -> azure-sequential');
assert.strictEqual(m.reservationTransportFor(z, 'upstream'), 'default', 'a non-origin remote -> default');
console.log('ok');
EOF
  (cd "$d" && node probe.mjs "$d" "$g" "$u" "$n" "$z") > "$d/probe.log" 2>&1 \
    || log_fail "arm b: $(cat "$d/probe.log")"
  # Arm c: recorded github on the non-atomic stub keeps the default transport.
  local gb="$TEST_DIR/origin-t308b.git"
  write_coupled_config "$g"
  (cd "$g" && git checkout -q -b feature/gh)
  write_draft "$g" issues FAMA gh-pair
  (cd "$g" && git add docs/issues && git commit -qm "docs: draft" >/dev/null)
  (cd "$g" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/issues/FAMA-DRAFT-gh-pair.md --base-ref main > alloc.log 2>&1) \
    || log_fail "arm c allocation must exit 0: $(cat "$g/alloc.log")"
  grep -qE '^number_reserved:[[:space:]]*false[[:space:]]*$' "$g/docs/issues/FAMA-0006-gh-pair.md" \
    || log_fail "arm c: github on a non-atomic server must stay provisional (no Azure transport)"
  if ref_exists "$gb" "refs/aai/docnums/FAMA-0006"; then
    log_fail "arm c: the default transport must not split a coupled push"
  fi
  rm -rf "${d:?}" "${g:?}" "${u:?}" "${n:?}" "${z:?}"
  log_pass "TEST-4148 Azure transport selected by record or Azure URL only"
}

# TEST-4149 (Spec-AC-07)
test_309_azure_guard_cross_branch_collision() {
  local CUR_TEST=TEST-4149
  log_info "TEST-4149: Azure stub, --guard still exits 4 on a cross-branch collision..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_azure_repo t309)"
  cat > "$d/docs/issues/CHANGE-0005-alpha.md" <<'MD'
---
id: alpha
type: change
number: 5
status: done
links:
  pr: []
---
# Alpha
MD
  (cd "$d" && git add docs/issues && git commit -qm "docs: alpha on main" \
     && git push -q origin HEAD:refs/heads/main)
  local d2="$TEST_DIR/iso-t309b"
  rm -rf "${d2:?}"; cp -R "$d" "$d2"
  rm -f "$d2/docs/issues/CHANGE-0005-alpha.md"
  cat > "$d2/docs/issues/CHANGE-0005-beta.md" <<'MD'
---
id: beta
type: change
number: 5
status: done
links:
  pr: []
---
# Beta
MD
  (cd "$d2" && git add docs/issues)
  local rc
  set +e
  (cd "$d2" && node .aai/scripts/allocate-doc-number.mjs --guard --base-ref origin/main > guard.log 2>&1); rc=$?
  set -e
  [[ "$rc" -eq 4 ]] || log_fail "cross-branch collision on Azure must exit 4 (got $rc): $(cat "$d2/guard.log")"
  assert_contains "$d2/guard.log" "cross-branch collision"
  rm -rf "${d:?}" "${d2:?}"
  log_pass "TEST-4149 the guard still catches a cross-branch number on Azure"
}

# TEST-4150 (Spec-AC-08)
test_310_default_transport_unchanged() {
  local CUR_TEST=TEST-4150
  log_info "TEST-4150: no record + local origin -> default transport; a non-atomic server keeps the pair provisional..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_azure_repo t310 "")"
  local bare="$TEST_DIR/origin-t310.git"
  write_coupled_config "$d"
  (cd "$d" && git checkout -q -b feature/default)
  write_draft "$d" issues FAMA default-pair
  (cd "$d" && git add docs/issues && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/issues/FAMA-DRAFT-default-pair.md --base-ref main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  grep -qE '^number_reserved:[[:space:]]*false[[:space:]]*$' "$d/docs/issues/FAMA-0006-default-pair.md" \
    || log_fail "the default transport must not reserve a coupled pair on a non-atomic server"
  if ref_exists "$bare" "refs/aai/docnums/FAMA-0006" || ref_exists "$bare" "refs/aai/docnums/FAMB-0006"; then
    log_fail "the default transport must create no ref of the pair on a non-atomic server"
  fi
  rm -rf "${d:?}"
  log_pass "TEST-4150 default transport untouched: coupled pair stays provisional on a non-atomic server"
}

# TEST-4151 (Spec-AC-09)
test_311_azure_docs() {
  local CUR_TEST=TEST-4151
  log_info "TEST-4151: user docs describe the Azure transport, its detection and --reserve completion..."
  local ug="$PROJECT_ROOT/docs/USER_GUIDE.md" tech="$PROJECT_ROOT/docs/TECHNOLOGY.md"
  local cl="$PROJECT_ROOT/CHANGELOG.md"
  local prod="$PROJECT_ROOT/docs/product/azure-rejects-doc-number-reservation-push.md"
  assert_contains "$ug" "**Azure Repos:**"
  assert_contains "$ug" "platform: azure"
  assert_contains "$ug" "does not support --atomic push"
  assert_contains "$ug" "allocate-doc-number.mjs --reserve --path <doc>"
  assert_contains "$tech" "Azure Repos does not advertise atomic push"
  # A release cut rolls [unreleased] into a dated version heading; accept both.
  grep -qE '^## \[(unreleased|v[0-9]{4}\.[0-9]{2}\.[0-9]{2}[^]]*)\] — .*Azure Repos' "$cl" \
    || log_fail "CHANGELOG needs an [unreleased] or released Azure Repos entry"
  assert_file "$prod"
  assert_contains "$prod" "platform: azure"
  log_pass "TEST-4151 USER_GUIDE, TECHNOLOGY, CHANGELOG and product doc describe the Azure transport"
}

# TEST-4152 (Spec-AC-05, Amendment A3): a release the server refuses is named.
test_312_azure_release_failure_named() {
  local CUR_TEST=TEST-4152
  log_info "TEST-4152: Azure stub refusing deletes -> a refused release is named on both paths..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_azure_repo t312)"
  local bare="$TEST_DIR/origin-t312.git"
  cat > "$bare/hooks/pre-receive" <<'HOOK'
#!/bin/sh
zero=0000000000000000000000000000000000000000
while read old new ref; do
  if [ "$new" = "$zero" ]; then echo "STUB: deleting $ref is refused" >&2; exit 1; fi
  case "$ref" in refs/aai/docnums/FAMB-0009) echo "STUB: FAMB-0009 is refused" >&2; exit 1 ;; esac
done
exit 0
HOOK
  chmod +x "$bare/hooks/pre-receive"
  push_raw_ref "$bare" "refs/aai/docnums/FAMB-0006" "racer-owns-famb-6"
  cat > "$d/probe.mjs" <<'EOF'
import { reserveAtomic } from './.aai/scripts/allocate-doc-number.mjs';
const fam = [{ prefix: 'FAMA', width: 4 }, { prefix: 'FAMB', width: 4 }];
console.log(JSON.stringify(reserveAtomic(process.cwd(), 'origin', fam, Number(process.argv[2]), 50)));
EOF
  # Arm 1, collision path: FAMB-0006 taken, FAMA-0006 claimed and not deletable.
  (cd "$d" && node probe.mjs 6 > arm1.out 2> arm1.err) || log_fail "arm 1 probe crashed: $(cat "$d/arm1.err")"
  assert_contains "$d/arm1.out" '"ok":false'
  assert_contains "$d/arm1.out" '"number":6'
  assert_contains "$d/arm1.out" "could not release refs/aai/docnums/FAMA-0006"
  assert_contains "$d/arm1.out" "STUB: deleting refs/aai/docnums/FAMA-0006 is refused"
  # Arm 2, non-collision path: FAMB-0009 refused, FAMA-0009 claimed and not deletable.
  (cd "$d" && node probe.mjs 9 > arm2.out 2> arm2.err) || log_fail "arm 2 probe crashed: $(cat "$d/arm2.err")"
  assert_contains "$d/arm2.out" '"ok":false'
  assert_contains "$d/arm2.out" "could not release refs/aai/docnums/FAMA-0009"
  rm -rf "${d:?}"
  log_pass "TEST-4152 a refused release is named on the collision and the non-collision path"
}

# Bounded transport recovery: each case gets a fresh real bare remote.
run_timeout_case() {
  local d
  d="$(mk_repo "timeout-$1")"
  node "$PROJECT_ROOT/tests/skills/lib/docnum-timeouts-fixture.mjs" "$PROJECT_ROOT" "$d" "$TEST_DIR/origin-timeout-$1.git" "$1" || log_fail "TEST-$1 recovery fixture failed"
}
test_201_singleton_non_atomic() {
  test_timeout_001
}
test_202_coupled_atomic() {
  test_timeout_002
}
test_204_network_deadlines() {
  test_timeout_003
}
test_535_azure_network_deadline() {
  test_timeout_004
}
test_536_timeout_reconcile() {
  test_timeout_005
  test_timeout_006
  test_timeout_007
}
test_537_azure_rollback_reconcile() {
  test_timeout_008
  test_timeout_009
}
test_538_provisional_completion_seam() {
  test_timeout_010
}
test_539_transport_regression() {
  test_timeout_011
  test_timeout_012
}

test_timeout_001() { run_timeout_case 001; }
test_timeout_002() { run_timeout_case 002; }
test_timeout_003() { run_timeout_case 003; }
test_timeout_004() { run_timeout_case 004; }
test_timeout_005() { run_timeout_case 005; }
test_timeout_006() { run_timeout_case 006; }
test_timeout_007() { run_timeout_case 007; }
test_timeout_008() { run_timeout_case 008; }
test_timeout_009() { run_timeout_case 009; }
test_timeout_010() { run_timeout_case 010; }
test_timeout_011() { run_timeout_case 011; }
test_timeout_012() { run_timeout_case 012; }

# =============================================================================
# intake-allocator-speed: the origin/* branch scan, the fetch flags and the
# page regeneration. A logging `git` shim on PATH records every Git call the
# allocator makes, so the tests pin process counts, not wall-clock time.

# push_doc_branch <bare> <branch> <relpath> <number> — a branch from "another
# clone" holding one numbered doc at <relpath> (any depth under docs/).
push_doc_branch() {
  local bare="$1" branch="$2" rel="$3" num="$4"
  local scratch="$TEST_DIR/scratch-$RANDOM-$RANDOM"
  rm -rf "$scratch"; mkdir -p "$scratch/$(dirname "$rel")"
  printf -- '---\nid: side-%s\ntype: rfc\nnumber: %s\nstatus: draft\nlinks:\n  pr: []\n---\n# Side %s\n' \
    "$num" "$num" "$num" > "$scratch/$rel"
  (cd "$scratch" && git init -q && git config user.email o@o.example && git config user.name other \
     && git add docs && git commit -qm "docs: side $num" && git push -q "$bare" "HEAD:refs/heads/$branch")
  rm -rf "$scratch"
}

# make_git_shim <dir> <log> [failing-subcommand] — puts <dir>/git first on
# PATH for the caller's subshell; logs one line per call; optionally makes
# one subcommand fail without running it.
make_git_shim() {
  local dir="$1" log="$2" fail="${3:-}" real
  real="$(command -v git)"
  mkdir -p "$dir"
  cat > "$dir/git" <<SHIM
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$log"
if [[ -n "$fail" && "\$1" == "$fail" ]]; then exit 1; fi
exec "$real" "\$@"
SHIM
  chmod +x "$dir/git"
}

# TEST-401: numbers on many origin branches, nested subdirectories included,
# are skipped, read with a bounded number of Git processes (no per-branch
# ls-tree).
test_401_branch_scan_batched() {
  log_info "TEST-401: 30 origin branches scanned in a bounded number of Git calls, nested docs included..."
  local d; d="$(mk_repo t401)"
  local bare="$TEST_DIR/origin-t401.git"
  (cd "$d" && git push -q origin HEAD:refs/heads/main)
  local i
  for i in $(seq 1 29); do
    push_doc_branch "$bare" "side/b$i" "docs/rfc/RFC-$(printf '%04d' "$i")-side-$i.md" "$i"
  done
  push_doc_branch "$bare" "side/nested" "docs/rfc/archive/old/RFC-0030-nested.md" 30
  write_draft "$d" rfc RFC main-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  make_git_shim "$d/shim" "$d/git.log"
  (cd "$d" && PATH="$d/shim:$PATH" node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-main-topic.md --base-ref origin/main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0031-main-topic.md"
  local lstree catfile
  lstree="$(grep -c '^ls-tree .*refs/remotes/origin' "$d/git.log" || true)"
  catfile="$(grep -c '^cat-file' "$d/git.log" || true)"
  [[ "$lstree" -eq 0 ]] || log_fail "expected no per-branch ls-tree, got $lstree"
  [[ "$catfile" -ge 1 && "$catfile" -le 6 ]] || log_fail "expected 1..6 cat-file batches, got $catfile"
  rm -rf "$d"
  log_pass "TEST-401 30 branches + nested doc excluded from the candidates with $catfile cat-file batch(es), 0 per-branch ls-tree"
}

# TEST-402: when the batch read fails, the per-ref ls-tree listing still
# finds the branch-only number (fallback, same result).
test_402_branch_scan_fallback() {
  log_info "TEST-402: cat-file unavailable -> per-ref ls-tree fallback still skips the branch-only number..."
  local d; d="$(mk_repo t402)"
  local bare="$TEST_DIR/origin-t402.git"
  (cd "$d" && git push -q origin HEAD:refs/heads/main)
  push_doc_branch "$bare" "side/one" "docs/rfc/sub/RFC-0007-side.md" 7
  write_draft "$d" rfc RFC main-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  make_git_shim "$d/shim" "$d/git.log" cat-file
  (cd "$d" && PATH="$d/shim:$PATH" node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-main-topic.md --base-ref origin/main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0008-main-topic.md"
  grep -q '^ls-tree -r --name-only refs/remotes/origin/side/one' "$d/git.log" \
    || log_fail "fallback must list the branch with ls-tree"
  rm -rf "$d"
  log_pass "TEST-402 batch failure falls back to ls-tree with the same result"
}

# TEST-403: every allocator fetch skips tags and submodule recursion.
test_403_fetch_flags() {
  log_info "TEST-403: allocator fetches carry --no-tags --no-recurse-submodules..."
  local d; d="$(mk_repo t403)"
  (cd "$d" && git push -q origin HEAD:refs/heads/main)
  write_draft "$d" rfc RFC main-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  make_git_shim "$d/shim" "$d/git.log"
  (cd "$d" && PATH="$d/shim:$PATH" node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-main-topic.md --base-ref origin/main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  local fetches bad
  fetches="$(grep -c '^fetch' "$d/git.log" || true)"
  bad="$(grep '^fetch' "$d/git.log" | grep -vc -- '--no-tags --no-recurse-submodules' || true)"
  [[ "$fetches" -eq 2 ]] || log_fail "expected 2 fetches (base ref + origin), got $fetches"
  [[ "$bad" -eq 0 ]] || log_fail "every fetch must skip tags and submodules: $(cat "$d/git.log")"
  rm -rf "$d"
  log_pass "TEST-403 both fetches skip tags and submodule recursion"
}

# TEST-404: a failed origin fetch is named on stderr; allocation proceeds.
test_404_fetch_failure_named() {
  log_info "TEST-404: a failing git fetch origin prints a WARNING and allocation still exits 0..."
  local d; d="$(mk_repo t404)"
  (cd "$d" && git push -q origin HEAD:refs/heads/main && git fetch -q origin)
  write_draft "$d" rfc RFC main-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  make_git_shim "$d/shim" "$d/git.log" fetch
  (cd "$d" && PATH="$d/shim:$PATH" node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-main-topic.md --base-ref origin/main > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_contains "$d/alloc.log" "WARNING: git fetch origin failed or exceeded"
  assert_file "$d/docs/rfc/RFC-0001-main-topic.md"
  rm -rf "$d"
  log_pass "TEST-404 fetch failure named, allocation proceeds on locally known refs"
}

# TEST-405: --no-page-regen numbers the draft and runs no page generator;
# intake-doc-submit passes it (it regenerates the pages itself).
test_405_no_page_regen() {
  log_info "TEST-405: --no-page-regen skips the index regeneration; intake submit passes the flag..."
  local d; d="$(mk_repo t405)"
  write_draft "$d" rfc RFC main-topic
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-main-topic.md --base-ref main --no-page-regen > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0001-main-topic.md"
  [[ ! -f "$d/docs/INDEX.md" ]] || log_fail "--no-page-regen must not write docs/INDEX.md"
  assert_contains "$d/alloc.log" "pages not regenerated (--no-page-regen"
  write_draft "$d" rfc RFC second-topic
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-second-topic.md --base-ref main > alloc2.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc2.log")"
  assert_file "$d/docs/INDEX.md"
  grep -qF "'--base-ref', 'origin/main', '--no-page-regen'" "$PROJECT_ROOT/.aai/scripts/intake-doc-submit.mjs" \
    || log_fail "intake-doc-submit.mjs must call the allocator with --no-page-regen"
  rm -rf "$d"
  log_pass "TEST-405 --no-page-regen skips regeneration (default still regenerates); submit passes it"
}

# =============================================================================
# pr-ceremony-errors-and-stamp: a failed reservation push names the attempted
# operation, one cause and a next step that fits the cause.

# failed_reservation <repo> <slug> — allocates one draft that cannot be
# reserved; requires exit 0 and the provisional marker; output in alloc.log.
failed_reservation() {
  local d="$1" slug="$2"
  write_draft "$d" rfc RFC "$slug"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path "docs/rfc/RFC-DRAFT-$slug.md" --base-ref main --no-page-regen > alloc.log 2>&1) \
    || log_fail "a failed reservation must still exit 0: $(cat "$d/alloc.log")"
  grep -qE '^number_reserved:[[:space:]]*false[[:space:]]*$' "$d/docs/rfc/RFC-0001-$slug.md" \
    || log_fail "a failed reservation must stay provisional"
  assert_contains "$d/alloc.log" "WARNING: reservation push failed for RFC-0001"
}

# refusing_hook <bare> <line> — a server that refuses every push with <line>.
refusing_hook() {
  printf '#!/bin/sh\ncat <<"TEXT" >&2\n%s\nTEXT\nexit 1\n' "$2" > "$1/hooks/pre-receive"
  chmod +x "$1/hooks/pre-receive"
}

# classify_table <repo> <cause> — every stdin line, one output each (a literal
# \n splits lines), must be classified as <cause>.
classify_table() {
  local d="$1" cause="$2"
  cat > "$d/table.txt"
  cat > "$d/table.mjs" <<'EOF'
import fs from 'node:fs';
const m = await import('./.aai/scripts/allocate-doc-number.mjs');
if (typeof m.classifyPushFailure !== 'function') { console.log('classifyPushFailure is not exported'); process.exit(1); }
const rows = fs.readFileSync('table.txt', 'utf8').split('\n').filter(Boolean);
const bad = rows.filter((r) => m.classifyPushFailure({ out: r.replaceAll('\\n', '\n'), timedOut: false }) !== process.argv[2]);
if (rows.length === 0 || bad.length > 0) { console.log(`not ${process.argv[2]}:\n${bad.join('\n')}`); process.exit(1); }
EOF
  (cd "$d" && node table.mjs "$cause") > "$d/table.log" 2>&1 || log_fail "$(cat "$d/table.log")"
}

test_9971_unsupported_pair_named() {
  local CUR_TEST=TEST-9971
  log_info "TEST-9971: a coupled pair on a server without atomic push -> both refs, unsupported, a remedy that can work..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_repo t9971)"
  git -C "$TEST_DIR/origin-t9971.git" config receive.advertiseAtomic false
  printf 'coupled_families:\n  - RFC+SPEC\n' > "$d/docs/ai/docs-audit.yaml"
  failed_reservation "$d" pair-topic
  assert_contains "$d/alloc.log" "operation: create refs/aai/docnums/RFC-0001 and refs/aai/docnums/SPEC-0001 on origin in one push, all or none"
  assert_contains "$d/alloc.log" "cause: unsupported"
  assert_contains "$d/alloc.log" "Git's text: fatal: the receiving end does not support --atomic push"
  assert_contains "$d/alloc.log" "platform: azure"
  assert_contains "$d/alloc.log" "coupled_families"
  assert_contains "$d/alloc.log" "allocate-doc-number.mjs --reserve --path docs/rfc/RFC-0001-pair-topic.md"
  # The named remedy works: without the pair the same command completes.
  : > "$d/docs/ai/docs-audit.yaml"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --reserve --path docs/rfc/RFC-0001-pair-topic.md > reserve.log 2>&1) \
    || log_fail "--reserve must exit 0: $(cat "$d/reserve.log")"
  assert_contains "$d/reserve.log" "reserve complete"
  rm -rf "${d:?}"
  log_pass "TEST-9971 unsupported atomic push named, and its next step completes the reservation"
}

test_9972_permission_named() {
  local CUR_TEST=TEST-9972
  log_info "TEST-9972: refusals of the account -> permission, with the right that is missing..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_repo t9972)"
  refusing_hook "$TEST_DIR/origin-t9972.git" "TF401027: You need the Git 'CreateBranch' permission to perform this action."
  failed_reservation "$d" refused-topic
  assert_contains "$d/alloc.log" "operation: create refs/aai/docnums/RFC-0001 on origin"
  assert_contains "$d/alloc.log" "cause: permission"
  assert_contains "$d/alloc.log" "TF401027: You need the Git 'CreateBranch' permission"
  assert_contains "$d/alloc.log" "may create refs/aai/docnums/*"
  assert_not_contains "$d/alloc.log" "check the network"
  classify_table "$d" permission <<'EOF'
git@github.com: Permission denied (publickey).\nfatal: Could not read from remote repository.
Permission denied (publickey,password).
ERROR: Permission to acme/app.git denied to someone.\nfatal: Could not read from remote repository.
remote: Permission to acme/app.git denied to someone.\nfatal: unable to access 'https://github.com/acme/app.git/': The requested URL returned error: 403
fatal: unable to access 'https://example.com/a.git/': The requested URL returned error: 401
error: RPC failed; HTTP 403 curl 22 The requested URL returned error: 403
fatal: Authentication failed for 'https://example.com/a.git/'
fatal: could not read Username for 'https://github.com': terminal prompts disabled
remote: error: insufficient permission for adding an object to repository database ./objects
EOF
  rm -rf "${d:?}"
  log_pass "TEST-9972 permission refusals named with the missing right"
}

test_9973_connection_and_timeout_named() {
  local CUR_TEST=TEST-9973
  log_info "TEST-9973: a closed port and a push that never answers -> connection, each with its own remedy..."
  local d; d="$(mk_repo t9973 no)"
  git -C "$d" remote add origin http://127.0.0.1:1/x.git
  failed_reservation "$d" closed-topic
  assert_contains "$d/alloc.log" "cause: connection"
  assert_contains "$d/alloc.log" "Failed to connect to 127.0.0.1"
  assert_contains "$d/alloc.log" "check the network"
  assert_not_contains "$d/alloc.log" "raise AAI_DOCNUM_NETWORK_TIMEOUT_MS"
  classify_table "$d" connection <<'EOF'
fatal: unable to access 'https://no-such.invalid/x.git/': Could not resolve host: no-such.invalid
fatal: unable to access 'https://example.com/x.git/': Connection timed out after 300 ms
fatal: unable to access 'https://example.com/x.git/': CONNECT tunnel failed, response 403
error: RPC failed; curl 56 Recv failure: Connection reset by peer
ssh: connect to host example.com port 22: Connection refused\nfatal: Could not read from remote repository.
ssh: Could not resolve hostname no-such.invalid: nodename nor servname provided, or not known
fatal: unable to connect to example.com:
EOF
  local h real; h="$(mk_repo t9973b)"; real="$(command -v git)"
  mkdir -p "$h/shim"
  printf '#!/usr/bin/env bash\nif [[ "$1" == push ]]; then exec sleep 30; fi\nexec "%s" "$@"\n' "$real" > "$h/shim/git"
  chmod +x "$h/shim/git"
  (export PATH="$h/shim:$PATH" AAI_DOCNUM_NETWORK_TIMEOUT_MS=3000; failed_reservation "$h" silent-topic) || exit 1
  assert_contains "$h/alloc.log" "cause: connection — no answer within 3000 ms"
  assert_contains "$h/alloc.log" "raise AAI_DOCNUM_NETWORK_TIMEOUT_MS"
  rm -rf "${d:?}" "${h:?}"
  log_pass "TEST-9973 connection failure and timeout named"
}

test_9974_unknown_is_not_guessed() {
  local CUR_TEST=TEST-9974
  log_info "TEST-9974: free server text, a missing origin and two causes -> unknown with Git's text, also from --reserve..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d; d="$(mk_repo t9974)"
  refusing_hook "$TEST_DIR/origin-t9974.git" "Policy service: Failed to connect to rules.example.com. Permission denied (policy)."
  failed_reservation "$d" policy-topic
  assert_contains "$d/alloc.log" "cause: unknown"
  assert_contains "$d/alloc.log" "remote: Policy service: Failed to connect to rules.example.com. Permission denied (policy)."
  assert_contains "$d/alloc.log" "(pre-receive hook declined)"
  assert_contains "$d/alloc.log" "fix what Git's text names"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --reserve --path docs/rfc/RFC-0001-policy-topic.md > reserve.log 2>&1) \
    || log_fail "--reserve must stay exit 0 on a non-collision failure: $(cat "$d/reserve.log")"
  assert_contains "$d/reserve.log" "WARNING: --reserve: push still failing"
  assert_contains "$d/reserve.log" "operation: create refs/aai/docnums/RFC-0001 on origin"
  assert_contains "$d/reserve.log" "cause: unknown"
  assert_contains "$d/reserve.log" "Git's text: remote: Policy service"
  assert_contains "$d/reserve.log" "allocate-doc-number.mjs --reserve --path docs/rfc/RFC-0001-policy-topic.md"
  local e; e="$(mk_repo t9974b no)"
  failed_reservation "$e" no-origin-topic
  assert_contains "$e/alloc.log" "cause: unknown"
  assert_contains "$e/alloc.log" "'origin' does not appear to be a git repository"
  classify_table "$d" unknown <<'EOF'
ERROR: Repository not found.\nfatal: Could not read from remote repository.
 ! [remote rejected] abc -> refs/aai/docnums/RFC-0001 (pre-receive hook declined)
remote: fatal: the receiving end does not support --atomic push
remote: ssh: connect to host example.com port 22: Connection refused
fatal: unable to access 'https://a.example/x.git/': The requested URL returned error: 403\nfatal: unable to access 'https://b.example/x.git/': Could not resolve host: b.example
fatal: unable to access 'https://a.example/x.git/': The requested URL returned error: 503
To https://example.com/Permission denied (publickey).git
EOF
  rm -rf "${d:?}" "${e:?}"
  log_pass "TEST-9974 an unrecognised failure stays unknown and shows Git's own text"
}

test_9975_git_language_fixed() {
  local CUR_TEST=TEST-9975
  log_info "TEST-9975: a Git that translates its messages -> a collision is still retried, a cause still named..."
  local GIT_ALLOW_PROTOCOL=file; export GIT_ALLOW_PROTOCOL
  local d real; d="$(mk_repo t9975)"; real="$(command -v git)"
  mkdir -p "$d/shim"
  cat > "$d/shim/git" <<SHIM
#!/usr/bin/env bash
if [[ "\$1" != push || "\${LC_ALL:-}" == C ]]; then exec "$real" "\$@"; fi
rc=0; text="\$("$real" "\$@" 2>&1)" || rc=\$?
printf '%s\n' "\$text" | sed -e 's/stale info/zastarala informace/' -e 's/^fatal: /kriticka chyba: /' -e 's/Failed to connect/Nelze se pripojit/' >&2
exit "\$rc"
SHIM
  chmod +x "$d/shim/git"
  cat > "$d/probe.mjs" <<'EOF'
import { reserveAtomic } from './.aai/scripts/allocate-doc-number.mjs';
const r = reserveAtomic(process.cwd(), 'origin', [{ prefix: 'RFC', width: 4 }], 1, 5);
if (!r.ok || r.number !== 2) { console.log(`want number 2, got ${JSON.stringify(r)}`); process.exit(1); }
EOF
  push_raw_ref "$TEST_DIR/origin-t9975.git" refs/aai/docnums/RFC-0001 taken
  (cd "$d" && PATH="$d/shim:$PATH" LC_ALL=cs_CZ.UTF-8 node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "a translated Git must not hide a collision: $(cat "$d/probe.log")"
  local e; e="$(mk_repo t9975b no)"
  git -C "$e" remote add origin http://127.0.0.1:1/x.git
  (export GIT_ALLOW_PROTOCOL=http PATH="$d/shim:$PATH" LC_ALL=cs_CZ.UTF-8; failed_reservation "$e" cz-topic) || exit 1
  assert_contains "$e/alloc.log" "cause: connection"
  rm -rf "${d:?}" "${e:?}"
  log_pass "TEST-9975 the language of the caller changes neither collision detection nor the cause"
}

test_9978_docs_state_both_changes() {
  local CUR_TEST=TEST-9978
  log_info "TEST-9978: RFC-0016 closed with its baseline; prompt, product doc and changelog state both changes..."
  local rfc="$PROJECT_ROOT/docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md"
  local product="$PROJECT_ROOT/docs/product/pr-ceremony-errors-and-stamp.md"
  local row
  row="$(grep -E '^\| B \|' "$rfc" || true)"
  case "$row" in *"| done |"*) ;; *) log_fail "phase B must be done: $row" ;; esac
  row="$(grep -E '^\| E \|' "$rfc" || true)"
  case "$row" in *"| done |"*) ;; *) log_fail "phase E must be done: $row" ;; esac
  assert_contains "$rfc" "### First measured baseline"
  assert_contains "$rfc" "No before/after comparison is possible"
  assert_contains "$rfc" "fu-azure-live-proof-on-adoption"
  assert_contains "$PROJECT_ROOT/.aai/SKILL_PR.prompt.md" "has no or a TBD PR number"
  assert_file "$product"
  local word
  for word in unsupported permission connection unknown -- --stamp-pr; do
    [[ "$word" == "--" ]] || grep -qF -e "$word" "$product" || log_fail "product doc must name $word"
  done
  assert_contains "$PROJECT_ROOT/CHANGELOG.md" "(pr-ceremony-errors-and-stamp)"
  log_pass "TEST-9978 RFC, prompt, product doc and changelog agree"
}

main() {
  echo ""
  echo "AAI Doc-Number Reservation Test Suite (CHANGE-0035 / SPEC-0047)"
  echo "================================================================="
  echo ""
  check_deps
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-doc-number-reservation-test.XXXXXX")"

  if [[ $# -ge 1 ]]; then
    [[ "$(type -t "$1" 2>/dev/null || true)" == "function" ]] \
      || { echo "unknown test: $1" >&2; exit 2; }
    "$1"
    return 0
  fi

  test_201_singleton_non_atomic
  test_202_coupled_atomic
  test_204_network_deadlines
  test_535_azure_network_deadline
  test_536_timeout_reconcile
  test_537_azure_rollback_reconcile
  test_538_provisional_completion_seam
  test_539_transport_regression
  test_001_reservation_before_rename
  test_002_retry_on_rejection
  test_003_origin_side_branch_scanned
  test_004_naked_reservation_ref_taken
  test_005_offline_fallback_marker
  test_006_guard_cross_branch_collision
  test_007_guard_marker_and_reserve_completion
  test_008_slug_handles_lint
  test_009_coupled_families_union
  test_010_coupled_atomic_all_or_nothing
  test_011_backcompat_suite
  test_012_ci_wiring
  test_013_docs_rows
  test_014_seam_precommit_host
  test_015_seam_docs_audit_marker
  test_016_same_sha_retries_not_false_success
  test_017_coupled_same_sha_neither_lands
  test_018_readonly_origin_provisional_no_retry_storm
  test_101_widen_rewrite_scan
  test_102_self_reference_seam_s2
  test_103_excluded_trees_byte_identical
  test_109_excluded_guard_unit_probe
  test_104_idempotent_second_run
  test_105_dry_run_reports_and_no_write
  test_106_rewrite_trees_constants_probe
  test_107_regression_doc_numbering_suite
  test_108_targeted_suites_wiring
  test_301_azure_singleton_confirmed
  test_302_azure_coupled_family_confirmed
  test_303_azure_coupled_partial_released
  test_304_azure_race_one_winner
  test_305_azure_reserve_completes_provisional
  test_306_azure_rejection_reason_verbatim
  test_307_push_failure_masks_credentials
  test_308_transport_selected_by_detection
  test_309_azure_guard_cross_branch_collision
  test_310_default_transport_unchanged
  test_311_azure_docs
  test_312_azure_release_failure_named
  test_401_branch_scan_batched
  test_402_branch_scan_fallback
  test_403_fetch_flags
  test_404_fetch_failure_named
  test_405_no_page_regen
  test_9971_unsupported_pair_named
  test_9972_permission_named
  test_9973_connection_and_timeout_named
  test_9974_unknown_is_not_guessed
  test_9975_git_language_fixed
  test_9978_docs_state_both_changes

  echo ""
  echo "All doc-number-reservation tests passed."
}

# Only auto-run when EXECUTED directly (bash test-aai-doc-number-reservation.sh).
# Sourcing this file (e.g. `source ... ; test_101_widen_rewrite_scan`) lets a
# single TEST-xxx run in isolation for RED/GREEN evidence capture without
# tripping the earlier tests' `set -e`-fatal `log_fail`.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
