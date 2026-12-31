#!/usr/bin/env bash
#
# Test: aai-docs-audit skill (RFC-0002 / SPEC-0001)
# Verifies the docs hygiene & drift audit engine against an isolated fixture
# repo with one fixture per drift class (RFC-0002 Appendix C).
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-docs-audit"
TEST_DIR=""
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
. "$SCRIPT_DIR/lib/vendor-hook-installer.sh"
AUDIT_SCRIPT="$PROJECT_ROOT/.aai/scripts/docs-audit.mjs"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# The index arms below assert over findings payloads that have measured past
# 46 KB; every one of them must stay off a pipe and must bound what it prints.
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
# Shared real-corpus audit and index helpers (docs-audit-suite-speed D1).
# shellcheck source=lib/docs-audit-live.sh
. "$SCRIPT_DIR/lib/docs-audit-live.sh"
# Absolute self-path captured BEFORE any cd (review CHANGE-0009 W1: a bare
# relative BASH_SOURCE is unresolvable after setup_fixture's cd, which made
# the self-containment guard vacuous — grep exit 2 slipped through '&&').
SUITE_FILE="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
# Absolute backup of the REAL docs/INDEX.md. Armed by
# index_arm_restore_floor as the FIRST thing setup_fixture does, because an
# arm that predates the arming is an arm the floor does not cover: review of
# this spec found test_spec0006_no_regression_real_repo regenerating the real
# index twice while this was still empty. Empty only before that call.
INDEX_REAL_BACKUP=""
# Companion floor for docs/INDEX.violations.md (spec-close-ceremony-sweep
# Spec-AC-11): generate-docs-index.mjs writes this UNTRACKED companion
# whenever there is at least one skipped/near-miss finding, and the live
# corpus now legitimately carries 8 near-miss column-set docs (M9) — so a
# real-INDEX regeneration during this suite creates a file that did not
# exist before it, and neither this floor's predecessor nor any individual
# arm's own restore logic ever cleaned it up. Same shape as INDEX_REAL_BACKUP:
# empty path = "did not exist before this run" (remove it at cleanup rather
# than restore).
INDEX_VIOLATIONS_REAL_BACKUP=""
INDEX_VIOLATIONS_REAL_EXISTED=0

# Take the backup BEFORE publishing the pointer. Assigning the path first and
# copying second means an interrupted or short cp leaves cleanup() pointing at
# a truncated file, which it would then write over the tracked index.
index_arm_restore_floor() {
  local idx="$PROJECT_ROOT/docs/INDEX.md" staged="$1"
  [[ -f "$idx" ]] || log_fail "real repository has no docs/INDEX.md to protect"
  cp "$idx" "$staged"
  cmp -s "$idx" "$staged" \
    || log_fail "restore floor: backup of docs/INDEX.md is not byte-identical to the original"
  INDEX_REAL_BACKUP="$staged"
  local viol="$PROJECT_ROOT/docs/INDEX.violations.md"
  if [[ -f "$viol" ]]; then
    INDEX_VIOLATIONS_REAL_EXISTED=1
    cp "$viol" "${staged}.violations"
    INDEX_VIOLATIONS_REAL_BACKUP="${staged}.violations"
  else
    INDEX_VIOLATIONS_REAL_EXISTED=0
  fi
}

cleanup() {
  # SPEC index-arm-diffs-whole-file-for-a-path-claim D6 — restore the REAL
  # docs/INDEX.md on EVERY exit path. Several arms regenerate it in place and
  # each restores it itself; an abort BETWEEN a generation and its own restore
  # (errexit on an unrelated line, an interrupt, a node crash) left a tracked
  # file dirty, and that is what made an earlier investigation conclude
  # "something keeps reverting the index". This runs before the KEEP_TEST_DIR
  # early return and before the rm -rf that would delete the backup itself.
  if [[ -n "$INDEX_REAL_BACKUP" && -f "$INDEX_REAL_BACKUP" ]]; then
    # A failed restore is the one outcome the operator must hear about: it
    # means a tracked file is being left dirty. Degrade loudly, never silently.
    cp "$INDEX_REAL_BACKUP" "$PROJECT_ROOT/docs/INDEX.md" \
      || echo "NOTE: restore floor could not rewrite docs/INDEX.md from $INDEX_REAL_BACKUP — the tracked file may be left dirty" >&2
  fi
  if [[ -n "$INDEX_REAL_BACKUP" ]]; then
    local viol="$PROJECT_ROOT/docs/INDEX.violations.md"
    if [[ "$INDEX_VIOLATIONS_REAL_EXISTED" == "1" && -n "$INDEX_VIOLATIONS_REAL_BACKUP" && -f "$INDEX_VIOLATIONS_REAL_BACKUP" ]]; then
      cp "$INDEX_VIOLATIONS_REAL_BACKUP" "$viol" \
        || echo "NOTE: restore floor could not rewrite docs/INDEX.violations.md — the untracked companion may be left dirty" >&2
    elif [[ -f "$viol" ]]; then
      rm -f "$viol"
    fi
  fi
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixture at $TEST_DIR"
    return 0
  fi
  suite_tmp_remove
}
. "$SCRIPT_DIR/lib/suite-tmp.sh"
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

assert_file() {
  [[ -f "$1" ]] || log_fail "Missing file: $1"
}

assert_contains() {
  grep -qF "$2" "$1" || log_fail "Expected '$2' in $1"
}

assert_not_contains() {
  if grep -qF "$2" "$1"; then
    log_fail "Did not expect '$2' in $1"
  fi
}

# Print the block of a markdown file/log starting at the heading line that
# begins with the literal prefix $2 (a "## " level-2 heading), up to the next
# heading of the same level. Used to assert a row lands in its OWN section.
extract_section() {
  awk -v want="$2" '
    /^## / { insec = (index($0, want) == 1) }
    insec { print }
  ' "$1"
}

# Same as extract_section but for "### " level-3 headings (docs-audit digest).
extract_section_h3() {
  awk -v want="$2" '
    /^### / { insec = (index($0, want) == 1) }
    insec { print }
  ' "$1"
}

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  [[ -f "$AUDIT_SCRIPT" ]] || log_fail "Audit script not found: $AUDIT_SCRIPT"
  log_pass "Dependencies checked"
}

run_audit() {
  (cd "$TEST_DIR" && node .aai/scripts/docs-audit.mjs "$@")
}

# spec-close-ceremony-sweep Spec-AC-22 (D3): generate-docs-index.mjs now
# enumerates git-TRACKED documents only (git ls-files, which reads staged-
# but-uncommitted adds too — the real intake workflow always stages a new
# doc before the pre-commit hook regenerates the index). Every fixture repo
# call site below that writes a doc and immediately regenerates the index
# without an intervening `git commit` now also runs `git add -A -- docs`
# first, so it keeps testing its own claim instead of the tracked-only
# enumeration TEST-554 owns. The one deliberate exception is TEST-554 itself.
setup_fixture() {
  log_info "Setting up fixture repo..."
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  # Arm the D6 restore floor before ANY arm can regenerate the real index.
  index_arm_restore_floor "$TEST_DIR/INDEX.real.orig"
  cd "$TEST_DIR"
  git init -q
  git config user.email "test@example.com"
  git config user.name "AAI Test"

  mkdir -p .aai/scripts/lib docs/issues docs/specs docs/ai
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" .aai/scripts/
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" .aai/scripts/
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" .aai/scripts/
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" .aai/scripts/
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" .aai/scripts/
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs .aai/scripts/lib/

  git add .aai && git commit -qm "chore: vendor audit scripts"

  # Class 1a — legacy orphan: no frontmatter, committed before legacy_until_date
  cat > docs/issues/ISSUE-001-orphan-legacy.md <<'MD'
# Old issue without frontmatter
Legacy content predating the template mandate.
MD
  # Class 3 — stale-open: valid frontmatter, no activity since the backdated commit
  cat > docs/issues/ISSUE-203-stale-open.md <<'MD'
---
id: ISSUE-203
type: issue
status: implementing
links:
  pr: []
---
# Stale open issue
MD
  git add docs/issues/ISSUE-001-orphan-legacy.md docs/issues/ISSUE-203-stale-open.md
  GIT_COMMITTER_DATE="2026-01-15T10:00:00Z" GIT_AUTHOR_DATE="2026-01-15T10:00:00Z" \
    git commit -qm "docs: legacy fixtures"

  # Class 2 — false-done: status done, AC table not terminal / missing evidence
  cat > docs/specs/SPEC-201-false-done.md <<'MD'
---
id: SPEC-201
type: spec
status: done
links:
  pr: []
---
# False done spec

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | done         | a1b2c3d  | —         | —     |
| Spec-AC-02 | second      | implementing | —        | —         | —     |
| Spec-AC-03 | third       | implementing | —        | —         | —     |
MD
  # Class 2 variant — partial: spec marked done without the mandated AC table
  cat > docs/specs/SPEC-202-partial.md <<'MD'
---
id: SPEC-202
type: spec
status: done
links:
  pr: []
---
# Done spec without AC table
MD
  # Control — aligned: done with fully terminal, evidenced AC table
  cat > docs/specs/SPEC-204-aligned.md <<'MD'
---
id: SPEC-204
type: spec
status: done
links:
  pr: []
---
# Aligned spec

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | —         | —     |
| Spec-AC-02 | second      | done   | b2c3d4e  | —         | —     |
MD
  git add docs/specs && git commit -qm "feat: ship SPEC-201 SPEC-202 SPEC-204"

  # Class 1b — new orphan: no frontmatter, committed after legacy_until_date
  cat > docs/issues/ISSUE-101-orphan-new.md <<'MD'
# New issue without frontmatter
Added recently, skipping the template.
MD
  git add docs/issues/ISSUE-101-orphan-new.md && git commit -qm "feat(docs): add ISSUE-101"

  log_pass "Fixture repo ready"
}

test_report_only_without_config() {
  log_info "Test: missing config means report-only (TEST-003)..."
  run_audit --check --no-event > "$TEST_DIR/report-only.log" \
    || log_fail "--check must exit 0 in report-only mode"
  assert_contains "$TEST_DIR/report-only.log" "Mode: report-only"
  assert_contains "$TEST_DIR/report-only.log" "docs-audit.yaml not found"
  log_pass "Report-only mode is lenient and explains enforcement"
}

test_strict_path_intake_gate() {
  log_info "Test: --strict --path hard-fails a new non-compliant artifact (intake gate)..."
  cat > "$TEST_DIR/docs/issues/ISSUE-999-untracked.md" <<'MD'
# Untracked artifact missing frontmatter
MD
  if run_audit --check --strict --no-event --path docs/issues/ISSUE-999-untracked.md \
      > "$TEST_DIR/strict.log"; then
    log_fail "--check --strict must exit 1 for a frontmatter-less new artifact"
  fi
  assert_contains "$TEST_DIR/strict.log" "ISSUE-999-untracked.md"
  rm "$TEST_DIR/docs/issues/ISSUE-999-untracked.md"
  log_pass "Strict intake gate blocks non-compliant artifacts"
}

write_config() {
  cat > "$TEST_DIR/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2026-06-01
stale_after_days: 90
scan_exclude: []
backlog_globs: []
YAML
}

test_orphan_split() {
  log_info "Test: new orphan hard-fails, legacy orphan soft-warns (TEST-001)..."
  if run_audit --check --no-event > "$TEST_DIR/enforced.log"; then
    log_fail "--check must exit 1 with a new orphan present"
  fi
  assert_contains "$TEST_DIR/enforced.log" "Mode: enforced"
  assert_contains "$TEST_DIR/enforced.log" "CHECK FAILED: 1 new orphan(s)"
  grep -F "ISSUE-101-orphan-new.md" "$TEST_DIR/enforced.log" | qgrep -qF "new (hard)" \
    || log_fail "ISSUE-101 must classify as new (hard)"
  grep -F "ISSUE-001-orphan-legacy.md" "$TEST_DIR/enforced.log" | qgrep -qF "legacy (soft)" \
    || log_fail "ISSUE-001 must classify as legacy (soft)"
  log_pass "Legacy/new orphan split works"
}

test_drift_verdicts() {
  log_info "Test: drift verdicts per class (TEST-002)..."
  local log="$TEST_DIR/enforced.log"
  grep -F "SPEC-201" "$log" | qgrep -qF "probable-false-done" \
    || log_fail "SPEC-201 must be probable-false-done"
  grep -F "SPEC-202" "$log" | qgrep -qF "probable-partial" \
    || log_fail "SPEC-202 must be probable-partial"
  grep -F "ISSUE-203" "$log" | qgrep -qF "probable-stale-open" \
    || log_fail "ISSUE-203 must be probable-stale-open"
  # The aligned doc must stay out of the DRIFT report. (SPEC-0011 adds report-only
  # sections — e.g. Missing close telemetry — that legitimately list every done
  # doc including SPEC-204, so scope this assertion to the Drift report section.)
  extract_section_h3 "$log" "### Drift report" > "$TEST_DIR/drift-sec.txt"
  if grep -qF "SPEC-204" "$TEST_DIR/drift-sec.txt"; then
    log_fail "aligned SPEC-204 must not appear in the Drift report"
  fi
  local stale_only="$TEST_DIR/stale-only.log" advisory="$TEST_DIR/stale-advisory.log"
  local stale_path=docs/issues/ISSUE-203-stale-open.md
  run_audit --check --no-event --path "$stale_path" > "$stale_only" \
    || log_fail "stale age alone must not fail --check"
  assert_contains "$stale_only" "### Verdict: NEEDS-TRIAGE (1 items)"
  run_audit --check --no-event --path "$stale_path" --stale-open-advisory > "$advisory" \
    || log_fail "stale age must remain advisory"
  assert_contains "$advisory" "### Verdict: CLEAN"
  assert_contains "$advisory" "1 stale-open finding(s)"
  assert_contains "$advisory" "probable-stale-open"
  local mixed="$TEST_DIR/stale-mixed.log"
  run_audit --no-event --stale-open-advisory > "$mixed"
  assert_contains "$mixed" "### Verdict: NEEDS-TRIAGE"
  assert_contains "$mixed" "probable-false-done"
  log_pass "All drift verdicts correct; aligned doc stays out of the report"
}

test_events_emission() {
  log_info "Test: full run appends a docs_audit event (TEST-004)..."
  run_audit > "$TEST_DIR/event-run.log" || true
  assert_file "$TEST_DIR/docs/ai/EVENTS.jsonl"
  tail -1 "$TEST_DIR/docs/ai/EVENTS.jsonl" | qgrep -qF '"event":"docs_audit"' \
    || log_fail "Last EVENTS line must be a docs_audit event"
  tail -1 "$TEST_DIR/docs/ai/EVENTS.jsonl" | qgrep -qF '"orphans":2' \
    || log_fail "docs_audit payload must carry orphan count"
  log_pass "docs_audit event emitted with counts"
}

test_quick_mode() {
  log_info "Test: --quick is counts-only and emits no event (TEST-006)..."
  local before after
  before="$(wc -l < "$TEST_DIR/docs/ai/EVENTS.jsonl")"
  run_audit --quick > "$TEST_DIR/quick.log"
  after="$(wc -l < "$TEST_DIR/docs/ai/EVENTS.jsonl")"
  [[ "$before" == "$after" ]] || log_fail "--quick must not append a docs_audit event"
  assert_contains "$TEST_DIR/quick.log" "Mode: quick"
  assert_not_contains "$TEST_DIR/quick.log" "### Orphans"
  log_pass "Quick mode stays cheap and event-free"
}

test_index_sections_and_idempotence() {
  log_info "Test: INDEX gains audit sections and is idempotent (TEST-005, TEST-007)..."
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > index-run1.log 2>&1) \
    || log_fail "generate-docs-index.mjs failed: $(cat "$TEST_DIR/index-run1.log")"
  local index="$TEST_DIR/docs/INDEX.md"
  assert_file "$index"
  # RFC-0001 sections survive the lib extraction (TEST-007)
  assert_contains "$index" "## Done"
  assert_contains "$index" "Legacy (no frontmatter)"
  # SPEC-0010 Group A (ISSUE-0003): the git-history-dependent audit sections are
  # RELOCATED out of the committed INDEX into the git-ignored companion
  # docs/INDEX.audit.md (so the committed INDEX is a pure function of on-disk docs).
  assert_not_contains "$index" "## Orphans (need triage)"
  assert_not_contains "$index" "## Drift report"
  local audit="$TEST_DIR/docs/INDEX.audit.md"
  assert_file "$audit"
  assert_contains "$audit" "## Orphans (need triage) (2)"
  assert_contains "$audit" "## Drift report (3)"
  assert_contains "$audit" "probable-false-done"

  grep -v '^Generated:' "$index" > "$TEST_DIR/index-run1.snapshot"
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > index-run2.log 2>&1)
  grep -v '^Generated:' "$index" > "$TEST_DIR/index-run2.snapshot"
  diff -q "$TEST_DIR/index-run1.snapshot" "$TEST_DIR/index-run2.snapshot" >/dev/null \
    || log_fail "INDEX must be idempotent modulo the Generated timestamp"
  log_pass "INDEX sections present and idempotent"
}

# --- CHANGE-0001 regression fixtures (downstream first-run findings) ---------

test_compound_ids_and_frozen_markers() {
  log_info "Test: compound IDs scanned; legacy SPEC-FROZEN body markers honored (D1, D2)..."
  mkdir -p "$TEST_DIR/docs/decisions"

  # D1+D2 — compound ID, draft frontmatter, bold frozen marker, stale-aged commit:
  # without the marker tolerance this would flag probable-stale-open
  cat > "$TEST_DIR/docs/specs/SPEC-CHANGE-027.md" <<'MD'
---
id: SPEC-CHANGE-027
type: spec
status: draft
links:
  pr: []
---
# Compound-ID spec

## 📋 Spec Status
- **SPEC-FROZEN:** true
MD
  # D1+D2 — emoji-prefixed bare marker form
  cat > "$TEST_DIR/docs/specs/SPEC-PROC-10-import-triggering.md" <<'MD'
---
id: SPEC-PROC-10
type: spec
status: draft
links:
  pr: []
---
# Import triggering

📋 SPEC-FROZEN: true
MD
  (cd "$TEST_DIR" \
    && git add docs/specs/SPEC-CHANGE-027.md docs/specs/SPEC-PROC-10-import-triggering.md \
    && GIT_COMMITTER_DATE="2026-01-15T10:00:00Z" GIT_AUTHOR_DATE="2026-01-15T10:00:00Z" \
       git commit -qm "docs: frozen compound specs")

  # D1 — remaining compound-ID shapes from the brief
  cat > "$TEST_DIR/docs/decisions/DECISION-RFC-002-operator-permission-gating.md" <<'MD'
---
id: DECISION-RFC-002
type: decision
status: accepted
links:
  pr: []
---
# Decision
MD
  cat > "$TEST_DIR/docs/decisions/DECISION-SPEC-FE-13-implementation-reconciliation.md" <<'MD'
---
id: DECISION-SPEC-FE-13
type: decision
status: done
links:
  pr: []
---
# Reconciliation decision
MD
  cat > "$TEST_DIR/docs/specs/SPEC-PRD-022-new-player-draft-reactivation.md" <<'MD'
---
id: SPEC-PRD-022
type: spec
status: implementing
links:
  pr: []
---
# Draft reactivation

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | implementing | —        | —         | —     |
MD
  (cd "$TEST_DIR" && git add docs/decisions docs/specs \
    && git commit -qm "docs: DECISION-RFC-002 DECISION-SPEC-FE-13 SPEC-PRD-022 fixtures")

  run_audit --no-event > "$TEST_DIR/compound.log"
  assert_contains "$TEST_DIR/compound.log" "Scanned: 11 docs"
  assert_not_contains "$TEST_DIR/compound.log" "SPEC-CHANGE-027"
  assert_not_contains "$TEST_DIR/compound.log" "SPEC-PROC-10"
  log_pass "Compound IDs visible; frozen-in-body specs not flagged stale"
}

test_reviewby_literals() {
  log_info "Test: Review-By accepts skill literals and label:date combos (D4)..."
  cat > "$TEST_DIR/docs/specs/SPEC-301-reviewby-literals.md" <<'MD'
---
id: SPEC-301
type: spec
status: done
links:
  pr: []
---
# Spec validated via skills

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By              | Notes |
|------------|-------------|--------|----------|------------------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD                    | —     |
| Spec-AC-02 | second      | done   | b2c3d4e  | Loop                   | —     |
| Spec-AC-03 | third       | done   | c3d4e5f  | code-review:2026-05-01 | —     |
MD
  (cd "$TEST_DIR" && git add docs/specs/SPEC-301-reviewby-literals.md \
    && git commit -qm "feat: ship SPEC-301")
  run_audit --check --no-event --path docs/specs/SPEC-301-reviewby-literals.md \
    > "$TEST_DIR/reviewby.log" \
    || log_fail "Review-By skill literals must not be schema violations"
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > reviewby-index.log 2>&1) \
    || log_fail "generate-docs-index must accept Review-By literals: $(cat "$TEST_DIR/reviewby-index.log")"
  log_pass "Review-By literals and combos accepted"
}

test_uncommitted_doc_not_punished() {
  log_info "Test: uncommitted doc with valid frontmatter passes --check (D6)..."
  cat > "$TEST_DIR/docs/issues/ISSUE-301-fresh.md" <<'MD'
# Fresh doc, no frontmatter yet
MD
  if run_audit --check --no-event --path docs/issues/ISSUE-301-fresh.md > /dev/null; then
    log_fail "Frontmatter-less new doc must fail --check"
  fi
  cat > "$TEST_DIR/docs/issues/ISSUE-301-fresh.md" <<'MD'
---
id: ISSUE-301
type: issue
status: draft
links:
  pr: []
---
# Fresh doc, frontmatter added inline, not yet committed
MD
  run_audit --check --no-event --path docs/issues/ISSUE-301-fresh.md \
    > "$TEST_DIR/pending.log" \
    || log_fail "Doc must stop being an orphan the moment frontmatter is saved (no commit needed)"
  assert_contains "$TEST_DIR/pending.log" "Pending commit"
  assert_contains "$TEST_DIR/pending.log" "ISSUE-301-fresh.md"
  rm "$TEST_DIR/docs/issues/ISSUE-301-fresh.md"
  log_pass "Working tree wins over git state; pending-commit notice shown"
}

test_type_validation() {
  log_info "Test: unknown type warns by default, fails with --strict-types (D7)..."
  cat > "$TEST_DIR/docs/issues/ISSUE-302-bad-type.md" <<'MD'
---
id: ISSUE-302
type: spc
status: draft
links:
  pr: []
---
# Typo in type field
MD
  run_audit --check --no-event --path docs/issues/ISSUE-302-bad-type.md \
    > "$TEST_DIR/type-soft.log" \
    || log_fail "Unknown type must stay a soft warning by default"
  grep -F "ISSUE-302" "$TEST_DIR/type-soft.log" | qgrep -qF 'unknown type "spc"' \
    || log_fail "Digest must warn about the unknown type"
  if run_audit --check --strict-types --no-event --path docs/issues/ISSUE-302-bad-type.md \
      > /dev/null; then
    log_fail "--strict-types must promote unknown type to a hard failure"
  fi
  rm "$TEST_DIR/docs/issues/ISSUE-302-bad-type.md"
  log_pass "Type enum validated softly, strictly on demand"
}

test_orphan_suggested_id() {
  log_info "Test: orphan table shows the filename-inferred ID (D8)..."
  run_audit --no-event > "$TEST_DIR/suggested-id.log"
  assert_contains "$TEST_DIR/suggested-id.log" "Suggested ID"
  grep -F "ISSUE-101-orphan-new.md" "$TEST_DIR/suggested-id.log" | qgrep -qF "ISSUE-101" \
    || log_fail "Orphan row must carry the inferred ID ISSUE-101"
  log_pass "Suggested ID column present"
}

test_classification_listing() {
  log_info "Test: --list prints the per-doc classification table..."
  run_audit --list --no-event > "$TEST_DIR/list.log"
  assert_contains "$TEST_DIR/list.log" "### Classification:"
  grep -F "SPEC-204" "$TEST_DIR/list.log" | qgrep -qF "tracked-done" \
    || log_fail "SPEC-204 must list as tracked-done"
  grep -F "SPEC-201" "$TEST_DIR/list.log" | qgrep -qF "drifted" \
    || log_fail "SPEC-201 must list as drifted"
  grep -F "SPEC-CHANGE-027" "$TEST_DIR/list.log" | qgrep -qF "frozen" \
    || log_fail "SPEC-CHANGE-027 must show effective status frozen"
  grep -F "ISSUE-101" "$TEST_DIR/list.log" | qgrep -qF "orphan" \
    || log_fail "ISSUE-101 must list as orphan"
  log_pass "Per-doc classification table works"
}

# --- CHANGE-0002 regression fixtures (D10-D15) --------------------------------

test_reviewby_actor_method() {
  log_info "Test: Review-By accepts actor+method composition, rejects bare actor (D10)..."
  cat > "$TEST_DIR/docs/specs/SPEC-302-actor-method.md" <<'MD'
---
id: SPEC-302
type: spec
status: done
links:
  pr: []
---
# Spec validated by model+method

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By                            | Notes |
|------------|-------------|--------|----------|--------------------------------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | claude-sonnet-4-6 PlaywrightSuites   | —     |
| Spec-AC-02 | second      | done   | b2c3d4e  | claude-opus-4-7 TDD-snapshot-scripts | —     |
| Spec-AC-03 | third       | done   | c3d4e5f  | claude-sonnet-4-6 Validation         | —     |
| Spec-AC-04 | fourth      | done   | d4e5f6a  | human:ales code-review               | —     |
| Spec-AC-05 | fifth       | done   | e5f6a7b  | claude-sonnet-4-6 TDD:2026-06-01     | —     |
MD
  (cd "$TEST_DIR" && git add docs/specs/SPEC-302-actor-method.md \
    && git commit -qm "feat: ship SPEC-302")
  run_audit --check --no-event --path docs/specs/SPEC-302-actor-method.md \
    > "$TEST_DIR/actor-method.log" \
    || log_fail "actor+method Review-By literals must validate"

  cat > "$TEST_DIR/docs/specs/SPEC-303-bare-actor.md" <<'MD'
---
id: SPEC-303
type: spec
status: done
links:
  pr: []
---
# Bare actor without method

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By         | Notes |
|------------|-------------|--------|----------|-------------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | claude-sonnet-4-6 | —     |
MD
  if run_audit --check --no-event --path docs/specs/SPEC-303-bare-actor.md \
      > "$TEST_DIR/bare-actor.log"; then
    log_fail "Bare actor without method must stay a violation"
  fi
  assert_contains "$TEST_DIR/bare-actor.log" "invalid Review-By"
  rm "$TEST_DIR/docs/specs/SPEC-303-bare-actor.md"
  log_pass "Actor+method composition validated; bare actor rejected"
}

test_events_parent_subref_boundary() {
  log_info "Test: PARENT-ID/sub-item refs work; sibling IDs don't cross-match (D11)..."
  cat > "$TEST_DIR/docs/issues/CHANGE-004-parent.md" <<'MD'
---
id: CHANGE-004
type: change
status: done
links:
  pr: []
---
# Multi-file parent change
MD
  (cd "$TEST_DIR" && git add docs/issues/CHANGE-004-parent.md \
    && git commit -qm "docs: add multi-file parent fixture")

  # evidence for a SIBLING id (CHANGE-0045) must not count for CHANGE-004
  (cd "$TEST_DIR" && node .aai/scripts/append-event.mjs --event ac_evidence \
    --ref CHANGE-0045/other-doc --evidence "unrelated" > /dev/null)
  run_audit --no-event --path docs/issues/CHANGE-004-parent.md \
    > "$TEST_DIR/subref-neg.log"
  grep -F "CHANGE-004" "$TEST_DIR/subref-neg.log" | qgrep -qF "probable-false-done" \
    || log_fail "CHANGE-0045 evidence must not satisfy CHANGE-004"

  # a true sub-item ref under the parent does count
  (cd "$TEST_DIR" && node .aai/scripts/append-event.mjs --event ac_evidence \
    --ref CHANGE-004/person-linking --evidence "a1b2c3d" > /dev/null)
  run_audit --no-event --path docs/issues/CHANGE-004-parent.md \
    > "$TEST_DIR/subref-pos.log"
  assert_not_contains "$TEST_DIR/subref-pos.log" "probable-false-done"
  log_pass "Sub-item refs roll up to the parent; sibling IDs are bounded"
}

test_plan_scan_mode() {
  log_info "Test: docs/plans/* lenient by default, strict on demand (D12)..."
  mkdir -p "$TEST_DIR/docs/plans/done"
  cat > "$TEST_DIR/docs/plans/PLAN-2026-backlog-overview.md" <<'MD'
# Operator backlog plan — no frontmatter by design
MD
  cat > "$TEST_DIR/docs/plans/done/PRD-050-shipped-plan.md" <<'MD'
# Done plan note — no frontmatter by design
MD
  (cd "$TEST_DIR" && git add docs/plans && git commit -qm "docs: operator plans")

  run_audit --check --no-event --path docs/plans > "$TEST_DIR/plans-lenient.log" \
    || log_fail "Lenient mode must not hard-fail operator plan files"
  assert_contains "$TEST_DIR/plans-lenient.log" "Orphans (need triage): 0"
  grep -qF "operator plan file" "$TEST_DIR/plans-lenient.log" \
    || log_fail "Lenient plans must be annotated in the digest"

  printf 'plan_scan_mode: strict\n' >> "$TEST_DIR/docs/ai/docs-audit.yaml"
  if run_audit --check --no-event --path docs/plans > "$TEST_DIR/plans-strict.log"; then
    log_fail "Strict mode must flag frontmatter-less plan files as orphans"
  fi
  # restore lenient default for the remaining tests
  grep -v 'plan_scan_mode' "$TEST_DIR/docs/ai/docs-audit.yaml" > "$TEST_DIR/docs/ai/docs-audit.yaml.tmp" \
    && mv "$TEST_DIR/docs/ai/docs-audit.yaml.tmp" "$TEST_DIR/docs/ai/docs-audit.yaml"
  log_pass "plan_scan_mode lenient/strict works"
}

test_suggested_multi_ids() {
  log_info "Test: Suggested ID lists all ID shapes in the filename (D14)..."
  cat > "$TEST_DIR/docs/issues/PRD-022-024-025-planned-test-files.md" <<'MD'
# Multi-ID orphan
MD
  cat > "$TEST_DIR/docs/issues/PRD-022-TEST-021-club-scoped-user.md" <<'MD'
# Cross-ID orphan
MD
  run_audit --no-event > "$TEST_DIR/multi-id.log"
  assert_contains "$TEST_DIR/multi-id.log" "PRD-022 (primary) + PRD-024 + PRD-025"
  assert_contains "$TEST_DIR/multi-id.log" "PRD-022 (primary) + TEST-021"
  rm "$TEST_DIR/docs/issues/PRD-022-024-025-planned-test-files.md" \
     "$TEST_DIR/docs/issues/PRD-022-TEST-021-club-scoped-user.md"
  log_pass "Multi-ID filenames suggest primary + related"
}

test_category_prefix_scope() {
  log_info "Test: category prefixes derive unique slug IDs with scope (D15)..."
  mkdir -p "$TEST_DIR/docs/decisions"
  cat > "$TEST_DIR/docs/decisions/DECISION-PHASE-0-scope.md" <<'MD'
# Phase 0 scope decision — no frontmatter
MD
  cat > "$TEST_DIR/docs/decisions/DECISION-PHASE-0-continue-session.md" <<'MD'
# Phase 0 continuation decision — no frontmatter
MD
  run_audit --list --no-event > "$TEST_DIR/phase.log"
  assert_contains "$TEST_DIR/phase.log" "DECISION-PHASE-0-scope"
  assert_contains "$TEST_DIR/phase.log" "DECISION-PHASE-0-continue-session"
  grep -F "DECISION-PHASE-0-scope" "$TEST_DIR/phase.log" | qgrep -qF "PHASE-0" \
    || log_fail "--list must surface the PHASE-0 scope"
  rm "$TEST_DIR/docs/decisions/DECISION-PHASE-0-scope.md" \
     "$TEST_DIR/docs/decisions/DECISION-PHASE-0-continue-session.md"
  log_pass "Category-prefixed filenames get unique IDs plus scope"
}

test_index_legacy_autoskip() {
  log_info "Test: index gen auto-skips whole-doc violations in legacy docs (D13)..."
  # SPEC-0010 Group C note: unknown AC *status* is now a row-level (not whole-doc)
  # violation, so it no longer feeds the legacy-autoskip path. This test therefore
  # exercises legacy-autoskip via a whole-doc violation (an unknown FRONTMATTER
  # status), which remains whole-doc.
  cat > "$TEST_DIR/docs/specs/SPEC-100-legacy-bad.md" <<'MD'
---
id: SPEC-100
type: spec
status: wibble-legacy-status
links:
  pr: []
---
# Legacy spec with a pre-canon (unknown) frontmatter status value
MD
  (cd "$TEST_DIR" && git add docs/specs/SPEC-100-legacy-bad.md \
    && GIT_COMMITTER_DATE="2026-01-15T10:00:00Z" GIT_AUTHOR_DATE="2026-01-15T10:00:00Z" \
       git commit -qm "docs: legacy spec fixture")
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > legacy-skip.log 2>&1) \
    || log_fail "Legacy-doc violations must auto-skip, not hard-fail: $(cat "$TEST_DIR/legacy-skip.log")"
  # SPEC-0010 (ISSUE-0003) WARNING-1: the committed INDEX lists the skipped doc
  # PLAINLY (git-invariant) — the git-history-dependent "[legacy — auto-skipped]"
  # annotation now lives ONLY in the git-ignored companion docs/INDEX.audit.md.
  assert_contains "$TEST_DIR/docs/INDEX.md" "SPEC-100"
  assert_not_contains "$TEST_DIR/docs/INDEX.md" "legacy — auto-skipped"
  assert_contains "$TEST_DIR/docs/INDEX.audit.md" "legacy — auto-skipped"
  assert_contains "$TEST_DIR/docs/INDEX.audit.md" "SPEC-100"
  (cd "$TEST_DIR" && git rm -q docs/specs/SPEC-100-legacy-bad.md \
    && git commit -qm "docs: drop legacy fixture")
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > /dev/null 2>&1)
  log_pass "Legacy violations demote to the Skipped section automatically"
}

test_skill_prompt_modes() {
  log_info "Test: skill prompt documents all three modes (CHANGE-0003 guard)..."
  local prompt="$PROJECT_ROOT/.aai/SKILL_DOCS_AUDIT.prompt.md"
  assert_file "$prompt"
  assert_contains "$prompt" "PROCESS"
  assert_contains "$prompt" "REMEDIATION MODE"
  assert_contains "$prompt" "VERIFY MODE"
  assert_contains "$prompt" "never writes or"
  log_pass "Audit / remediate / verify modes all documented"
}

# --- SPEC-0010 Group A (ISSUE-0003): committed-index idempotence + relocation ---

# An isolated git repo with the vendored scripts, the pre-commit-hook installer,
# and a .gitignore for the audit companion. Echoes the repo path on stdout.
setup_spec0010_hook_repo() {
  local d="$TEST_DIR/iso-hook-$1"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/specs" "$d/docs/issues" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  vendor_hook_installer "$d" sh
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  printf 'docs/INDEX.audit.md\n' > "$d/.gitignore"
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test")
  (cd "$d" && git add .aai .gitignore && git commit -qm "chore: vendor scripts")
  (cd "$d" && bash .aai/scripts/install-pre-commit-hook.sh >/dev/null)
  # agent-shell-can-write-the-shipping-repo: the installer now also arms a
  # reference-transaction hook that refuses a marker-less refs/heads/main
  # write. This fixture's own commits (below, by the calling test functions)
  # carry no AAI_GIT_WRITE marker, so move off main onto a scratch branch —
  # the amended guard only ever looks at refs/heads/main, and no test in this
  # file depends on the fixture branch literally being named "main".
  (cd "$d" && git checkout -q -b work)
  printf '%s' "$d"
}

test_spec0010_committed_index_idempotent() {  # TEST-001 / Spec-AC-01
  log_info "Test: committed docs/INDEX.md == post-commit fresh regen (close-in-same-commit) (TEST-001)..."
  local d; d="$(setup_spec0010_hook_repo idem)"
  # A NON-spec done doc with no AC gate, first-mentioned by ID in the SAME commit.
  # At hook (pre-commit) time no commit references it -> the drift heuristic bakes
  # a probable-false-done row; the instant the commit exists a fresh regen clears
  # it. Pre-fix that makes the committed INDEX non-idempotent.
  cat > "$d/docs/issues/CHANGE-5001-close-in-commit.md" <<'MD'
---
id: CHANGE-5001
type: change
status: done
links:
  pr: []
---
# Closed in the same commit that first mentions it (no AC gate)
MD
  (cd "$d" && git add docs/issues/CHANGE-5001-close-in-commit.md \
    && git commit -qm "feat: ship CHANGE-5001" >/dev/null) \
    || log_fail "hook-driven commit failed"
  # The committed index exactly as the AAI:INDEX-AUTOGEN hook staged it.
  (cd "$d" && git show HEAD:docs/INDEX.md) > "$TEST_DIR/hook-committed.raw" \
    || log_fail "docs/INDEX.md was not committed by the hook"
  grep -v '^Generated:' "$TEST_DIR/hook-committed.raw" > "$TEST_DIR/hook-committed.snap"
  # A fresh regen AFTER the commit object exists.
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs >/dev/null 2>&1) \
    || log_fail "post-commit regen failed"
  grep -v '^Generated:' "$d/docs/INDEX.md" > "$TEST_DIR/post-commit.snap"
  diff -q "$TEST_DIR/hook-committed.snap" "$TEST_DIR/post-commit.snap" >/dev/null \
    || log_fail "committed INDEX must byte-equal a post-commit fresh regen (modulo Generated) — no follow-up commit needed"
  rm -rf "$d"
  log_pass "Committed docs/INDEX.md is byte-idempotent to a post-commit fresh regen"
}

test_spec0010_index_git_state_invariant() {  # TEST-002 / Spec-AC-02
  log_info "Test: mutating git history (docs unchanged) does not change INDEX; no Drift/Orphans heading (TEST-002)..."
  local d; d="$(setup_iso_repo gitinvariant)"
  mkdir -p "$d/docs/issues"
  cat > "$d/docs/issues/CHANGE-5002-false-done.md" <<'MD'
---
id: CHANGE-5002
type: change
status: done
links:
  pr: []
---
# Done doc with no AC gate and (initially) no commit referencing its ID
MD
  (cd "$d" && git add -A && git commit -qm "docs: add fixture without mentioning the id" >/dev/null)
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs >/dev/null 2>&1) \
    || log_fail "index gen (run 1) failed"
  local index="$d/docs/INDEX.md"
  grep -v '^Generated:' "$index" > "$TEST_DIR/gi-run1.snap"
  # Mutate git history ONLY (docs on disk unchanged): a commit that now references
  # the doc ID. Pre-fix this clears the baked drift row -> INDEX changes.
  (cd "$d" && git commit --allow-empty -qm "chore: reference CHANGE-5002 now done" >/dev/null)
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs >/dev/null 2>&1) \
    || log_fail "index gen (run 2) failed"
  grep -v '^Generated:' "$index" > "$TEST_DIR/gi-run2.snap"
  diff -q "$TEST_DIR/gi-run1.snap" "$TEST_DIR/gi-run2.snap" >/dev/null \
    || log_fail "INDEX must be invariant to git-history mutation when docs on disk are unchanged"
  assert_not_contains "$index" "## Drift report"
  assert_not_contains "$index" "## Orphans"
  rm -rf "$d"
  log_pass "Committed INDEX is git-state-invariant; no Drift/Orphans heading embedded"
}

test_spec0010_audit_companion_gitignored() {  # TEST-003 / Spec-AC-03
  log_info "Test: drift/orphan visibility preserved via docs-audit + git-ignored companion not staged by hook (TEST-003)..."
  local d; d="$(setup_spec0010_hook_repo companion)"
  cat > "$d/docs/issues/CHANGE-5003-false-done.md" <<'MD'
---
id: CHANGE-5003
type: change
status: done
links:
  pr: []
---
# Probable-false-done: done, no AC gate, no commit/ac_evidence referencing it
MD
  # Commit WITHOUT mentioning the id, so the drift verdict persists post-commit.
  (cd "$d" && git add docs/issues/CHANGE-5003-false-done.md \
    && git commit -qm "docs: add fixture" >/dev/null) \
    || log_fail "hook commit failed"
  # (a) docs-audit still reports the drift verdict + Orphans section (unchanged).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_contains "$d/audit.log" "Drift report"
  grep -F "CHANGE-5003" "$d/audit.log" | qgrep -qF "probable-false-done" \
    || log_fail "docs-audit must still report CHANGE-5003 as probable-false-done"
  # (b) the generator wrote the git-ignored companion carrying the relocated sections.
  assert_file "$d/docs/INDEX.audit.md"
  assert_contains "$d/docs/INDEX.audit.md" "## Drift report"
  (cd "$d" && git check-ignore -q docs/INDEX.audit.md) \
    || log_fail "docs/INDEX.audit.md must be git-ignored (git check-ignore should match)"
  # (c) the pre-commit hook must NOT have staged/committed the companion.
  if (cd "$d" && git show HEAD:docs/INDEX.audit.md >/dev/null 2>&1); then
    log_fail "docs/INDEX.audit.md must NOT be committed by the AAI:INDEX-AUTOGEN hook"
  fi
  rm -rf "$d"
  log_pass "Drift/orphans preserved via docs-audit + git-ignored companion; companion never staged"
}

# --- SPEC-0010 Group C (ISSUE-0005): row-level AC status + qualifier normalization ---

test_spec0010_ac_row_level_not_whole_doc() {  # TEST-007 / Spec-AC-07
  log_info "Test: one unknown AC status flags the ROW only; doc stays in its INDEX section (TEST-007)..."
  local d; d="$(setup_iso_repo ac-rowlevel)"
  cat > "$d/docs/specs/SPEC-6007-row-level.md" <<'MD'
---
id: SPEC-6007
type: spec
status: done
links:
  pr: []
---
# Done spec with one genuinely-unknown AC status cell

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | done         | a1b2c3d  | TDD       | —     |
| Spec-AC-02 | second      | bogus-status | —        | —         | —     |
MD
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) \
    || log_fail "default generator run must exit 0 (degrade-and-report): $(cat "$d/gen.log")"
  local index="$d/docs/INDEX.md"
  # Row-level, not whole-doc: the doc stays in its correct (Done) placement section.
  extract_section "$index" "## Done" | qgrep -qF "SPEC-6007" \
    || log_fail "SPEC-6007 must remain in the Done section (row-level skip, not whole-doc)"
  # The offending row is surfaced in a row-level AC-status violations report.
  assert_file "$d/docs/INDEX.violations.md"
  assert_contains "$d/docs/INDEX.violations.md" "AC status violations"
  grep -F "SPEC-6007" "$d/docs/INDEX.violations.md" | qgrep -qF "Spec-AC-02" \
    || log_fail "the bogus row (SPEC-6007 / Spec-AC-02) must be listed as a row-level AC-status violation"
  # NOT whole-doc-skipped from the index.
  extract_section "$index" "## Skipped (schema violations)" > "$d/skipped.txt" 2>/dev/null || true
  if grep -qF "SPEC-6007" "$d/skipped.txt" 2>/dev/null; then
    log_fail "SPEC-6007 must NOT be whole-doc-skipped from the index"
  fi
  rm -rf "$d"
  log_pass "Unknown AC status flags the row only; the doc stays indexed in its section"
}

test_spec0010_ac_qualifier_normalized() {  # TEST-008 / Spec-AC-08
  log_info "Test: <canonical> (<qualifier>) normalized to base status, not a violation, --strict exit 0 (TEST-008)..."
  local d; d="$(setup_iso_repo ac-qualifier)"
  cat > "$d/docs/specs/SPEC-6008-qualifier.md" <<'MD'
---
id: SPEC-6008
type: spec
status: done
links:
  pr: []
---
# Done spec whose AC row carries a qualified status

## Acceptance Criteria Status

| Spec-AC    | Description | Status              | Evidence | Review-By | Notes                |
|------------|-------------|---------------------|----------|-----------|----------------------|
| Spec-AC-01 | first       | done (pre-existing) | a1b2c3d  | TDD       | inherited from prior |
MD
  # --strict must exit 0 (the qualified status is NOT a violation).
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs --strict > gen-strict.log 2>&1) \
    || log_fail "generate-docs-index --strict must exit 0 on a qualified AC status: $(cat "$d/gen-strict.log")"
  local index="$d/docs/INDEX.md"
  extract_section "$index" "## Done" | qgrep -qF "SPEC-6008" \
    || log_fail "SPEC-6008 must be indexed normally in the Done section"
  # No AC-status violation recorded for the qualified row.
  if [[ -f "$d/docs/INDEX.violations.md" ]] && grep -qF "SPEC-6008" "$d/docs/INDEX.violations.md"; then
    log_fail "a qualified 'done (pre-existing)' row must NOT be reported as a violation"
  fi
  # normalizeAcStatus preserves the qualifier and stays narrow (unit-level).
  cat > "$d/norm.mjs" <<'EOF'
import { normalizeAcStatus } from './.aai/scripts/lib/docs-model.mjs';
import assert from 'node:assert';
const r = normalizeAcStatus('done (pre-existing)');
assert.strictEqual(r.status, 'done', 'base status must be done');
assert.strictEqual(r.canonical, true, 'qualified canonical token must be canonical');
assert.strictEqual(r.qualifier, 'pre-existing', 'qualifier must be preserved, not dropped');
assert.strictEqual(normalizeAcStatus('done').canonical, true, 'bare canonical still canonical');
assert.strictEqual(normalizeAcStatus('finished').canonical, false, 'finished is genuine garbage');
assert.strictEqual(normalizeAcStatus('donee').canonical, false, 'donee is not normalized');
assert.strictEqual(normalizeAcStatus('done ()').canonical, false, 'empty parenthetical stays non-canonical');
assert.strictEqual(normalizeAcStatus('done (a) (b)').canonical, false, 'multiple parentheticals stay non-canonical');
console.log('ok');
EOF
  (cd "$d" && node norm.mjs) > "$d/norm.log" 2>&1 \
    || log_fail "normalizeAcStatus qualifier handling incorrect: $(cat "$d/norm.log")"
  rm -rf "$d"
  log_pass "Qualified status normalized to base 'done'; qualifier preserved; narrow rule; --strict exit 0"
}

test_spec0010_ac_genuine_invalid_flagged_both() {  # TEST-009 / Spec-AC-09
  log_info "Test: genuine-invalid AC status flagged by BOTH engines; qualified accepted by BOTH (TEST-009)..."
  local d; d="$(setup_iso_repo ac-both)"
  cat > "$d/docs/specs/SPEC-6009-both.md" <<'MD'
---
id: SPEC-6009
type: spec
status: done
links:
  pr: []
---
# Done spec with one genuine-invalid AC status and one qualified status

## Acceptance Criteria Status

| Spec-AC    | Description | Status              | Evidence | Review-By | Notes |
|------------|-------------|---------------------|----------|-----------|-------|
| Spec-AC-01 | first       | done (pre-existing) | a1b2c3d  | TDD       | —     |
| Spec-AC-02 | second      | finished            | —        | —         | —     |
MD
  (cd "$d" && git add -A && git commit -qm "docs: SPEC-6009 fixture" >/dev/null 2>&1) || true
  # Generator --strict: genuine garbage (finished) is still fatal.
  if (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs --strict > gen-strict.log 2>&1); then
    log_fail "generate-docs-index --strict must exit 1 when a genuinely-invalid AC status is present"
  fi
  grep -qF "finished" "$d/gen-strict.log" \
    || log_fail "generator --strict failure must name the invalid status (finished)"
  # docs-audit: reports `finished`, accepts the qualified `done (pre-existing)`.
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-6009-both.md > audit.log 2>&1) || true
  grep -F "SPEC-6009" "$d/audit.log" | qgrep -qF 'finished' \
    || log_fail "docs-audit must flag the genuine-invalid status (finished)"
  # Positive control (self-eval trap): the qualified row is NOT reported as a violation.
  if grep -qF 'unknown AC status "done (pre-existing)"' "$d/audit.log"; then
    log_fail "docs-audit must NOT flag the qualified 'done (pre-existing)' row (proves the check is not accept-all inverted)"
  fi
  rm -rf "$d"
  log_pass "Genuine-invalid AC status flagged by both engines; qualified status accepted by both"
}

test_index_continue_on_error() {
  log_info "Test: index generator degrade-and-report default + --strict gate (D9)..."
  cat > "$TEST_DIR/docs/specs/SPEC-998-bad-status.md" <<'MD'
---
id: SPEC-998
type: spec
status: bogus
links:
  pr: []
---
# Schema-violating doc
MD
  # Default (and the retained --continue-on-error no-op alias) is degrade-and-report:
  # a schema violation never blocks the index — it exits 0 and writes a best-effort
  # index with a "Skipped (schema violations)" section listing the bad doc.
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs \
    > index-partial.log 2>&1) \
    || log_fail "Default run must degrade-and-report (exit 0): $(cat "$TEST_DIR/index-partial.log")"
  assert_contains "$TEST_DIR/docs/INDEX.md" "Skipped (schema violations)"
  assert_contains "$TEST_DIR/docs/INDEX.md" "SPEC-998"
  # --continue-on-error is a retained no-op alias — same degrade-and-report behavior.
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs --continue-on-error \
    > index-alias.log 2>&1) \
    || log_fail "--continue-on-error (no-op alias) must exit 0: $(cat "$TEST_DIR/index-alias.log")"
  # --strict is the CI/pre-commit gate: it MUST hard-fail (non-zero) on the violation.
  if (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs --strict > index-strict.log 2>&1); then
    log_fail "--strict must hard-fail (non-zero) on a schema violation"
  fi
  rm "$TEST_DIR/docs/specs/SPEC-998-bad-status.md"
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > /dev/null 2>&1)
  log_pass "Default degrade-and-report + --strict gate both correct"
}

# --- SPEC-0003 closeout-candidate fixtures (CHANGE-0004) ----------------------

# Builds an isolated subtree (docs/closeout/) holding every closeout case plus a
# committed positive control. Scoped audits over this subtree keep the new
# classification independent of the orphan/drift fixtures above.
setup_closeout_fixture() {
  log_info "Setting up closeout-candidate fixture (SPEC-0003)..."
  mkdir -p "$TEST_DIR/docs/closeout"
  cd "$TEST_DIR"

  # Positive control: non-terminal rfc parent whose every linked spec is done
  # (forward links.spec AND reverse links.rfc both exercised).
  cat > docs/closeout/RFC-0010-shipped-parent.md <<'MD'
---
id: RFC-0010
type: rfc
status: proposed
links:
  spec: SPEC-0010
---
# Shipped parent RFC — all linked specs done
MD
  cat > docs/closeout/SPEC-0010-done-child.md <<'MD'
---
id: SPEC-0010
type: spec
status: done
links:
  rfc: RFC-0010
---
# Done child spec

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD

  # TEST-002: implementing parent with one linked spec still implementing.
  cat > docs/closeout/RFC-0020-mixed-parent.md <<'MD'
---
id: RFC-0020
type: rfc
status: implementing
links:
  spec: [SPEC-0021, SPEC-0022]
---
# Mixed parent — one spec still open
MD
  cat > docs/closeout/SPEC-0021-done.md <<'MD'
---
id: SPEC-0021
type: spec
status: done
links:
  rfc: RFC-0020
---
# Done sibling

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  cat > docs/closeout/SPEC-0022-open.md <<'MD'
---
id: SPEC-0022
type: spec
status: implementing
links:
  rfc: RFC-0020
---
# Still-open sibling
MD

  # TEST-003: terminal (done/superseded) and draft parents are never flagged.
  cat > docs/closeout/RFC-0030-done-parent.md <<'MD'
---
id: RFC-0030
type: rfc
status: done
links:
  spec: SPEC-0031
---
# Already-terminal parent
MD
  cat > docs/closeout/SPEC-0031-done.md <<'MD'
---
id: SPEC-0031
type: spec
status: done
links:
  rfc: RFC-0030
---
# Done spec under a done parent

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  cat > docs/closeout/RFC-0032-superseded-parent.md <<'MD'
---
id: RFC-0032
type: rfc
status: superseded
links:
  spec: SPEC-0033
---
# Superseded parent
MD
  cat > docs/closeout/SPEC-0033-done.md <<'MD'
---
id: SPEC-0033
type: spec
status: done
links:
  rfc: RFC-0032
---
# Done spec under a superseded parent

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  cat > docs/closeout/RFC-0034-draft-parent.md <<'MD'
---
id: RFC-0034
type: rfc
status: draft
links:
  spec: SPEC-0035
---
# Draft parent — not yet ready
MD
  cat > docs/closeout/SPEC-0035-done.md <<'MD'
---
id: SPEC-0035
type: spec
status: done
links:
  rfc: RFC-0034
---
# Done spec under a draft parent

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD

  # TEST-005: false-positive guards — no-link parent, change-type doc, and a
  # parent linking an unresolvable spec id.
  cat > docs/closeout/RFC-0050-no-link.md <<'MD'
---
id: RFC-0050
type: rfc
status: proposed
links:
  pr: []
---
# Parent with no linked specs at all
MD
  cat > docs/closeout/CHANGE-0050-change-parent.md <<'MD'
---
id: CHANGE-0050
type: change
status: proposed
links:
  spec: SPEC-0051
---
# change-type doc linking an all-done spec — out of parent scope
MD
  cat > docs/closeout/SPEC-0051-done.md <<'MD'
---
id: SPEC-0051
type: spec
status: done
links:
  pr: []
---
# Done spec linked only by a change-type doc

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  cat > docs/closeout/RFC-0052-unresolvable.md <<'MD'
---
id: RFC-0052
type: rfc
status: proposed
links:
  spec: SPEC-9999
---
# Parent linking a spec id absent from the scan — cannot prove all-done
MD

  # TEST-007 (WARN-1): reverse-ONLY association — parent has NO links.spec; the
  # done spec points back via links.rfc. Independently exercises the reverse
  # resolution block (removing it would fail this test, unlike RFC-0010 which is
  # also reachable forward).
  cat > docs/closeout/RFC-0060-reverse-only.md <<'MD'
---
id: RFC-0060
type: rfc
status: proposed
links:
  pr: []
---
# Parent with no forward links.spec; only the child links back
MD
  cat > docs/closeout/SPEC-0060-done-reverse.md <<'MD'
---
id: SPEC-0060
type: spec
status: done
links:
  rfc: RFC-0060
---
# Done child that names its parent via links.rfc

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD

  # TEST-008 (INFO-1): parent's forward links.spec names a NON-spec done doc.
  # Must NOT be flagged — "all linked specs done" requires the resolved target to
  # actually be a spec, not any done doc (guards against a misfiled link).
  cat > docs/closeout/RFC-0070-forward-nonspec.md <<'MD'
---
id: RFC-0070
type: rfc
status: proposed
links:
  spec: CHANGE-0070
---
# Parent whose links.spec mistakenly names a non-spec (done) doc
MD
  cat > docs/closeout/CHANGE-0070-done-nonspec.md <<'MD'
---
id: CHANGE-0070
type: change
status: done
links:
  pr: []
---
# A done CHANGE doc — not a spec; must not satisfy all-specs-done
MD

  # CHANGE-0056: parent with a SLUG frontmatter id (id != display id) whose done
  # spec reverse-links it by its DISPLAY id. The old slug-only match missed this;
  # matching on slug OR display id now flags it.
  cat > docs/closeout/RFC-0080-slug-umbrella.md <<'MD'
---
id: slug-umbrella
type: rfc
status: implementing
links:
  spec: null
---
# Umbrella with a slug id, child links by display id
MD
  cat > docs/closeout/SPEC-0088-slug-child.md <<'MD'
---
id: slug-child
type: spec
status: done
links:
  rfc: RFC-0080
---
# Done child linking the parent by DISPLAY id

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD

  # CHANGE-0056: parent with ALL linked specs done BUT a `## Rollout Status`
  # roadmap declaring a not-started phase — must NOT be flagged (the roadmap says
  # there is unfinished, not-yet-spec'd work beyond the linked specs).
  cat > docs/closeout/RFC-0090-roadmap-umbrella.md <<'MD'
---
id: roadmap-umbrella
type: rfc
status: implementing
links:
  spec: null
---
# Umbrella whose specs are done but whose roadmap has pending phases

## Rollout Status

| Phase | Description | Status | Delivered by |
|-------|-------------|--------|--------------|
| 0 | first phase | done | SPEC-0090 |
| 1 | later phase | not started | — |
MD
  cat > docs/closeout/SPEC-0090-roadmap-child.md <<'MD'
---
id: roadmap-child
type: spec
status: done
links:
  rfc: RFC-0090
---
# The only done child of the roadmap umbrella

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD

  git add docs/closeout && git commit -qm "test: closeout-candidate fixtures (SPEC-0003)"
  log_pass "Closeout fixture ready"
}




test_closeout_read_only() {
  log_info "Test: audit makes zero doc mutations over closeout fixture (TEST-004)..."
  local before after
  before="$(cd "$TEST_DIR" && find docs/closeout -type f -name '*.md' | sort | xargs shasum | shasum)"
  run_audit --no-event --path docs/closeout > "$TEST_DIR/closeout.log"
  # control proves the run actually produced a candidate (genuine RED pre-feature)
  assert_contains "$TEST_DIR/closeout.log" "advance RFC-0010 to"
  after="$(cd "$TEST_DIR" && find docs/closeout -type f -name '*.md' | sort | xargs shasum | shasum)"
  [[ "$before" == "$after" ]] || log_fail "Audit must not modify any closeout doc file"
  [[ -z "$(cd "$TEST_DIR" && git status --porcelain -- docs/closeout)" ]] \
    || log_fail "git working tree under docs/closeout must stay clean after audit"
  log_pass "Audit is read-only over the closeout fixture"
}


test_closeout_report_only_gate() {  # TEST-006 / TEST-2209
  log_info "Test: closeout pass is report-only; --check --strict still exits 0; the section renders its rows (TEST-006 / TEST-2209)..."
  # Self-sufficient under single-function dispatch: build what main() builds.
  if [[ -z "${TEST_DIR:-}" ]]; then
    setup_fixture
    setup_closeout_fixture
  fi
  run_audit --check --strict --no-event --path docs/closeout > "$TEST_DIR/closeout-gate.log" \
    || log_fail "TEST-2209: Closeout candidates must not change the --check --strict exit code"
  grep -qF "### Closeout candidates: " "$TEST_DIR/closeout-gate.log" \
    || log_fail "TEST-2209: the report must carry the '### Closeout candidates: ' heading"
  grep -qF "advance RFC-0010 to" "$TEST_DIR/closeout-gate.log" \
    || log_fail "TEST-2209: the report must carry the 'advance RFC-0010 to' next step"
  # Rendering (migration map C1 and C5): the parent row names its satisfying
  # spec, for a forward-linked and for a reverse-only parent.
  grep -F "RFC-0010" "$TEST_DIR/closeout-gate.log" | qgrep -qF "SPEC-0010" \
    || log_fail "TEST-2209: the rendered RFC-0010 row must name SPEC-0010"
  grep -F "RFC-0060" "$TEST_DIR/closeout-gate.log" | qgrep -qF "SPEC-0060" \
    || log_fail "TEST-2209: the rendered reverse-only RFC-0060 row must name SPEC-0060"
  log_pass "Closeout classification is report-only (gate-neutral) and renders parent plus satisfying spec (TEST-2209)"
}






# --- Rollout progress rollup (CHANGE-0055): done/total children per in-flight parent ---

# Parent RFC with a SLUG frontmatter id (like real RFCs — id != display id) and
# children that link it by its DISPLAY id via BLOCK-LIST links (pr:/commits: with
# `- item`), so the fixture exercises BOTH the id-and-display matching AND the
# frontmatter-parser fix (a block-list under links.pr used to clobber links.rfc).
setup_rollout_fixture() {
  log_info "Setting up rollout-progress fixture (CHANGE-0055)..."
  mkdir -p "$TEST_DIR/docs/rollout"
  cd "$TEST_DIR"
  cat > docs/rollout/RFC-0030-umbrella.md <<'MD'
---
id: umbrella-slug
type: rfc
status: implementing
links:
  spec: null
---
# In-flight umbrella (slug id, not RFC-0030)
MD
  # Two DONE children + one OPEN child, all reverse-linking the parent by DISPLAY
  # id (RFC-0030) with block-list pr/commits (the parser-fix vector).
  local i
  for i in 1 2; do
    cat > "docs/rollout/SPEC-003${i}-child-${i}.md" <<MD
---
id: spec-child-${i}
type: spec
number: 3${i}
status: done
links:
  requirement: null
  rfc: RFC-0030
  pr:
    - 4${i}
  commits:
    - deadbeefcafe000000000000000000000000000${i}
---
# Done child ${i}

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | c${i}        | done   | a1b2c3d  | TDD       | —     |
MD
  done
  cat > docs/rollout/SPEC-0033-child-3.md <<'MD'
---
id: spec-child-3
type: spec
number: 33
status: implementing
links:
  requirement: null
  rfc: RFC-0030
  pr:
    - 43
  commits:
    - deadbeefcafe0000000000000000000000000003
---
# Still-open child 3
MD
  # A DRAFT umbrella that already spawned a done child — progress must still show
  # (PR #154 review, Codex P2: draft umbrellas were excluded).
  cat > docs/rollout/RFC-0040-draft-umbrella.md <<'MD'
---
id: draft-umbrella-slug
type: rfc
status: draft
links:
  spec: null
---
# Draft umbrella with a done child
MD
  cat > docs/rollout/SPEC-0041-draft-child.md <<'MD'
---
id: spec-draft-child
type: spec
number: 41
status: done
links:
  requirement: null
  rfc: RFC-0040
  pr:
    - 51
  commits:
    - deadbeefcafe0000000000000000000000000041
---
# Done child of a draft umbrella

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | d          | done   | a1b2c3d  | TDD       | —     |
MD
  git add docs/rollout && git commit -qm "test: rollout-progress fixture (CHANGE-0055)"
  log_pass "Rollout-progress fixture ready"
}

test_rollout_progress_partial() {  # Spec-AC-01
  log_info "Test: --list Rollout progress shows the slug-id parent at 2/3 done (CHANGE-0055)..."
  run_audit --list --no-event --path docs/rollout > "$TEST_DIR/rollout.log" 2>&1 || true
  assert_contains "$TEST_DIR/rollout.log" "### Rollout progress:"
  # The parent is reported by its DISPLAY id, with 2 of 3 children done. Proves the
  # id-and-display matching AND the block-list-links parser fix (else links.rfc is
  # dropped and no children resolve).
  extract_section_h3 "$TEST_DIR/rollout.log" "### Rollout progress" > "$TEST_DIR/rollout-sec.log"
  assert_contains "$TEST_DIR/rollout-sec.log" "RFC-0030"
  assert_contains "$TEST_DIR/rollout-sec.log" "2/3 (67%)"
  log_pass "Rollout progress: slug-id parent RFC-0030 shown 2/3 (67%) via display-id + block-list links"
}

test_rollout_progress_summary_line() {  # Spec-AC-02
  log_info "Test: a plain 'docs-audit --check' surfaces the '- Rollout:' one-liner (not just --list) (CHANGE-0055)..."
  run_audit --check --no-event --path docs/rollout > "$TEST_DIR/rollout-default.log" 2>&1 || true
  # NOTE: assert pattern must not start with "-" (grep would parse it as an option).
  assert_contains "$TEST_DIR/rollout-default.log" "Rollout: RFC-0030 2/3"
  log_pass "Rollout one-liner visible on 'docs-audit --check' (the operator's normal run)"
}

test_rollout_report_only() {  # Spec-AC-03
  log_info "Test: rollout progress is report-only (exit 0) + a DRAFT umbrella is included (CHANGE-0055)..."
  # Report-only means the rollup NEVER flips the exit code — assert exit 0 directly
  # rather than swallowing it with `|| true` (PR #154 review, Copilot).
  local rc=0
  run_audit --check --no-event --path docs/rollout > "$TEST_DIR/rollout-ro.log" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "Rollout report-only: docs-audit --check must exit 0 on a clean in-flight-umbrella scope (got $rc)"
  # BOTH the implementing (RFC-0030) and the DRAFT (RFC-0040) umbrellas roll up.
  run_audit --list --no-event --path docs/rollout > "$TEST_DIR/rollout-ro2.log"
  extract_section_h3 "$TEST_DIR/rollout-ro2.log" "### Rollout progress" > "$TEST_DIR/rollout-ro-sec.log"
  assert_contains "$TEST_DIR/rollout-ro-sec.log" "### Rollout progress: 2"
  assert_contains "$TEST_DIR/rollout-ro-sec.log" "RFC-0040"
  grep -qE 'RFC-0040 .* draft .* 1/1' "$TEST_DIR/rollout-ro-sec.log" \
    || log_fail "Draft umbrella RFC-0040 must roll up 1/1 (draft parents are included)"
  log_pass "Rollout progress: report-only (exit 0); implementing + draft umbrellas both rolled up"
}

# --- SPEC-0006 fixtures (DEBT-0001): whole-doc deferred coverage + done close-policy ----

# Isolated subtree holding the open-decision-on-done cases (TEST-006). Committed
# so the strict gate treats them as real tracked docs.
setup_spec0006_opendecision_fixture() {
  log_info "Setting up open-decision-on-done fixture (SPEC-0006)..."
  mkdir -p "$TEST_DIR/docs/opendecision"
  cd "$TEST_DIR"

  # Flagged: a done spec carrying a buried open-decision WARNING in its body.
  cat > docs/opendecision/SPEC-9100-open-decision.md <<'MD'
---
id: SPEC-9100
type: spec
status: done
links:
  pr: []
---
# Closed spec carrying a buried open decision

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | only        | done   | a1b2c3d  | TDD       | —     |

WARNING: decisions RR-1 and RR-2 must be confirmed before the next release.
MD

  # Negative control: a done spec with only an ordinary informational note plus a
  # fenced code example that merely *looks* like a warning (must NOT be flagged).
  cat > docs/opendecision/SPEC-9101-informational.md <<'MD'
---
id: SPEC-9101
type: spec
status: done
links:
  pr: []
---
# Closed spec with only an informational note

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | only        | done   | b2c3d4e  | TDD       | —     |

Note: this behavior is documented in the user guide; see the changelog.

See `WARNING: mentions unresolved as an example in inline code` — not a real decision.

```
WARNING: this example value must be confirmed by the operator before use.
```
MD

  # Flagged: a done spec whose only marker is the natural PLURAL phrasing
  # "open decisions" with no other token on the line. Guards against a word-
  # boundary false negative (open decision\b would miss the trailing "s").
  cat > docs/opendecision/SPEC-9102-plural-open-decisions.md <<'MD'
---
id: SPEC-9102
type: spec
status: done
links:
  pr: []
---
# Closed spec with a plural open-decisions WARNING

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | only        | done   | c3d4e5f  | TDD       | —     |

WARNING: open decisions RR-1/RR-2 remain.
MD
  git add docs/opendecision && git commit -qm "test: open-decision-on-done fixtures (SPEC-0006)"
  log_pass "Open-decision fixture ready"
}

test_spec0006_deferred_whole_doc_section() {  # TEST-001 / Spec-AC-01
  log_info "Test: whole-doc deferred renders its own INDEX section, distinct from per-AC (TEST-001)..."
  cat > "$TEST_DIR/docs/specs/SPEC-9001-whole-deferred.md" <<'MD'
---
id: SPEC-9001
type: spec
status: deferred
links:
  pr: []
---
# Whole-doc deferred spec
MD
  cat > "$TEST_DIR/docs/specs/SPEC-9002-perac-deferred.md" <<'MD'
---
id: SPEC-9002
type: spec
status: implementing
links:
  pr: []
---
# Non-deferred spec carrying a deferred AC row

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By  | Notes          |
|------------|-------------|--------------|----------|------------|----------------|
| Spec-AC-01 | first       | implementing | —        | —          | —              |
| Spec-AC-02 | second      | deferred     | —        | 2099-01-01 | needs upstream |
MD
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > index-defer.log 2>&1) \
    || log_fail "generate-docs-index (default) must succeed: $(cat "$TEST_DIR/index-defer.log")"
  local index="$TEST_DIR/docs/INDEX.md"
  assert_contains "$index" "## Deferred (whole-doc)"
  extract_section "$index" "## Deferred (whole-doc)" > "$TEST_DIR/whole.txt"
  grep -qF "SPEC-9001" "$TEST_DIR/whole.txt" \
    || log_fail "whole-doc deferred section must list SPEC-9001"
  # the per-AC deferred section is a different, still-present section
  assert_contains "$index" "## Deferred items (per-AC"
  rm "$TEST_DIR/docs/specs/SPEC-9001-whole-deferred.md" "$TEST_DIR/docs/specs/SPEC-9002-perac-deferred.md"
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > /dev/null 2>&1)
  log_pass "Whole-doc deferred section present and distinct from per-AC deferred items"
}

test_spec0006_zero_section_strict_fatal() {  # TEST-002 / Spec-AC-02
  log_info "Test: a non-legacy zero-section doc makes --strict exit non-zero, named (TEST-002)..."
  # Control: a doc declaring a valid DOC_STATUS_ENUM value ('legacy') that has NO
  # doc-level placement section AND is not the no-frontmatter Legacy section, so
  # it lands in zero placement sections. Data-driven over actual membership.
  cat > "$TEST_DIR/docs/specs/SPEC-9003-zero-section.md" <<'MD'
---
id: SPEC-9003
type: spec
status: legacy
links:
  pr: []
---
# Frontmatter status with no doc-level placement section
MD
  if (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs --strict > zero-strict.log 2>&1); then
    log_fail "generate-docs-index --strict must exit non-zero on a zero-section doc"
  fi
  assert_contains "$TEST_DIR/zero-strict.log" "SPEC-9003"
  grep -qiE "zero|coverage" "$TEST_DIR/zero-strict.log" \
    || log_fail "strict coverage failure must mention coverage / zero-section"
  rm "$TEST_DIR/docs/specs/SPEC-9003-zero-section.md"
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > /dev/null 2>&1)
  log_pass "Zero-section coverage invariant is fatal under --strict"
}

test_spec0006_zero_section_degrade_report() {  # TEST-003 / Spec-AC-03
  log_info "Test: zero-section doc degrades — exit 0, best-effort INDEX, gap surfaced (TEST-003)..."
  cat > "$TEST_DIR/docs/specs/SPEC-9003-zero-section.md" <<'MD'
---
id: SPEC-9003
type: spec
status: legacy
links:
  pr: []
---
# Frontmatter status with no doc-level placement section
MD
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > zero-soft.log 2>&1) \
    || log_fail "default (non-strict) run must exit 0 with a zero-section doc: $(cat "$TEST_DIR/zero-soft.log")"
  assert_file "$TEST_DIR/docs/INDEX.md"
  assert_contains "$TEST_DIR/docs/INDEX.md" "SPEC-9003"
  assert_contains "$TEST_DIR/docs/INDEX.md" "Coverage gaps"
  rm "$TEST_DIR/docs/specs/SPEC-9003-zero-section.md"
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > /dev/null 2>&1)
  log_pass "Degrade-and-report: best-effort INDEX written, gap surfaced, exit 0"
}

test_spec0006_no_double_listing_idempotent() {  # TEST-004 / Spec-AC-04
  log_info "Test: whole-doc vs per-AC deferred not double-listed; INDEX idempotent (TEST-004)..."
  cat > "$TEST_DIR/docs/specs/SPEC-9001-whole-deferred.md" <<'MD'
---
id: SPEC-9001
type: spec
status: deferred
links:
  pr: []
---
# Whole-doc deferred spec (no deferred AC rows)
MD
  cat > "$TEST_DIR/docs/specs/SPEC-9002-perac-deferred.md" <<'MD'
---
id: SPEC-9002
type: spec
status: implementing
links:
  pr: []
---
# Non-deferred spec carrying a deferred AC row

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By  | Notes          |
|------------|-------------|--------------|----------|------------|----------------|
| Spec-AC-01 | first       | implementing | —        | —          | —              |
| Spec-AC-02 | second      | deferred     | —        | 2099-01-01 | needs upstream |
MD
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > dbl-run1.log 2>&1) \
    || log_fail "index gen failed: $(cat "$TEST_DIR/dbl-run1.log")"
  local index="$TEST_DIR/docs/INDEX.md"
  extract_section "$index" "## Deferred (whole-doc)" > "$TEST_DIR/whole.txt"
  extract_section "$index" "## Deferred items (per-AC" > "$TEST_DIR/perac.txt"
  grep -qF "SPEC-9001" "$TEST_DIR/whole.txt" \
    || log_fail "SPEC-9001 must be in the whole-doc deferred section"
  if grep -qF "SPEC-9001" "$TEST_DIR/perac.txt"; then
    log_fail "SPEC-9001 (whole-doc deferred) must NOT appear in the per-AC deferred section"
  fi
  grep -qF "SPEC-9002" "$TEST_DIR/perac.txt" \
    || log_fail "SPEC-9002's deferred AC row must be in the per-AC deferred section"
  if grep -qF "SPEC-9002" "$TEST_DIR/whole.txt"; then
    log_fail "SPEC-9002 (non-deferred doc) must NOT appear in the whole-doc deferred section"
  fi
  grep -v '^Generated:' "$index" > "$TEST_DIR/dbl1.snap"
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > /dev/null 2>&1)
  grep -v '^Generated:' "$index" > "$TEST_DIR/dbl2.snap"
  diff -q "$TEST_DIR/dbl1.snap" "$TEST_DIR/dbl2.snap" >/dev/null \
    || log_fail "INDEX must be idempotent modulo the Generated line"
  rm "$TEST_DIR/docs/specs/SPEC-9001-whole-deferred.md" "$TEST_DIR/docs/specs/SPEC-9002-perac-deferred.md"
  (cd "$TEST_DIR" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > /dev/null 2>&1)
  log_pass "No double-listing across whole-doc vs per-AC deferred; INDEX idempotent"
}

test_spec0006_close_policy_prose() {  # TEST-005 / Spec-AC-05
  log_info "Test: resolve-or-promote close-policy present in WORKFLOW.md + VALIDATION.prompt.md (TEST-005)..."
  local wf="$PROJECT_ROOT/.aai/workflow/WORKFLOW.md"
  local val="$PROJECT_ROOT/.aai/VALIDATION.prompt.md"
  assert_file "$wf"
  assert_file "$val"
  for f in "$wf" "$val"; do
    grep -qF 'transition to `status: done`' "$f" \
      || log_fail "close-policy missing 'transition to status: done' rule in $f"
    grep -qF 'free-text WARNING' "$f" \
      || log_fail "close-policy missing 'free-text WARNING' wording in $f"
    grep -qF 'promote' "$f" \
      || log_fail "close-policy missing the promote-to-tracked rule in $f"
    grep -qF 'tracked item' "$f" \
      || log_fail "close-policy missing 'tracked item' wording in $f"
  done
  log_pass "Resolve-or-promote close-policy codified in workflow + validation prompt"
}

test_spec0006_open_decision_guard() {  # TEST-006 / Spec-AC-06
  log_info "Test: report-only open-decision-on-done guard flags WARNINGs, not notes; gate unchanged (TEST-006)..."
  run_audit --no-event --path docs/opendecision > "$TEST_DIR/opendec.log"
  assert_contains "$TEST_DIR/opendec.log" "Open decisions on done docs"
  extract_section_h3 "$TEST_DIR/opendec.log" "### Open decisions on done docs" > "$TEST_DIR/opendec-sec.txt"
  grep -qF "SPEC-9100" "$TEST_DIR/opendec-sec.txt" \
    || log_fail "done doc with a buried WARNING decision (SPEC-9100) must be flagged"
  grep -qF "SPEC-9102" "$TEST_DIR/opendec-sec.txt" \
    || log_fail "done doc with a plural 'open decisions' WARNING (SPEC-9102) must be flagged"
  if grep -qF "SPEC-9101" "$TEST_DIR/opendec-sec.txt"; then
    log_fail "done doc with only an informational note (SPEC-9101) must NOT be flagged"
  fi
  # report-only: --check --strict exit code is unchanged (0) AND the section is present.
  run_audit --check --strict --no-event --path docs/opendecision > "$TEST_DIR/opendec-gate.log" \
    || log_fail "open-decision guard must not change the --check --strict exit code"
  assert_contains "$TEST_DIR/opendec-gate.log" "Open decisions on done docs"
  grep -qF "SPEC-9100" "$TEST_DIR/opendec-gate.log" \
    || log_fail "the --check --strict run must still surface SPEC-9100"
  log_pass "Open-decision-on-done guard is report-only with a clean negative control"
}

test_spec0006_no_regression_real_repo() {  # TEST-007 / Spec-AC-07
  log_info "Test: real-repo docs-audit CLEAN and index idempotent — no regression (TEST-007)..."
  live_audit "$TEST_DIR/repo-audit.log" --check --strict --no-event \
    || log_fail "real-repo docs-audit --check --strict must exit 0: $(tail -5 "$TEST_DIR/repo-audit.log")"
  # SPEC-0057: the whole-digest Verdict line now correctly reads NEEDS-TRIAGE
  # on the real repo (3 pre-existing, tracked duplicate-doc-id collisions,
  # verdict-only/not hardFail — unrelated to this test's own regression
  # surface), so assert the hard-gate/orphan signals this stanza actually
  # guards, not the coarse verdict text (mirrors test_change0012_regression's
  # same precedent for pre-existing report-only drift).
  assert_contains "$TEST_DIR/repo-audit.log" "Orphans (need triage): 0"
  assert_not_contains "$TEST_DIR/repo-audit.log" "CHECK FAILED"
  # Regenerating writes the real docs/INDEX.md (a fresh Generated: timestamp), so
  # back it up first and restore it after the idempotence check — the suite must
  # leave the worktree clean for CI/pre-commit clean-tree gates.
  # The pair is generated and the real index restored by live_index_pair, once
  # per run, BEFORE any assertion below reads a snapshot (the suite must leave
  # the worktree clean for CI/pre-commit clean-tree gates).
  live_index_pair
  live_pair_require_ok "real-repo index gen"
  grep -v '^Generated:' "$LIVE_PAIR_DIR/run1.INDEX.md" > "$TEST_DIR/repo-idx1.snap"
  grep -v '^Generated:' "$LIVE_PAIR_DIR/run2.INDEX.md" > "$TEST_DIR/repo-idx2.snap"
  diff -q "$TEST_DIR/repo-idx1.snap" "$TEST_DIR/repo-idx2.snap" >/dev/null \
    || log_fail "real-repo INDEX must be idempotent modulo the Generated line"
  log_pass "Real-repo audit CLEAN and INDEX idempotent (no regression)"
}

# ============================ TEST-444 (Spec-AC-27) ===========================
# CHANGE-0166's closeout: docs-audit --check --strict over that ONE doc is
# CLEAN, its frontmatter status is terminal, and it carries a delivering PR.
test_change0166_closeout_is_clean_and_terminal() {
  log_info "Test: CHANGE-0166's closeout — docs-audit --check --strict over it is CLEAN, frontmatter status is terminal, and it names a delivering PR (TEST-444)..."
  local doc_rel="docs/issues/CHANGE-0166-residuals-of-the-per-suite-clone-ride.md"
  local doc="$PROJECT_ROOT/$doc_rel"
  [[ -f "$doc" ]] || log_skip "CHANGE-0166 doc not found: $doc"

  local status pr_count
  status="$(awk -F': ' '/^status:/{print $2; exit}' "$doc" | tr -d '\r')"
  case "$status" in
    done|superseded|rejected) ;;
    *) log_fail "TEST-444: CHANGE-0166's frontmatter status is not terminal, got '$status'" ;;
  esac
  pr_count="$(awk '/^  pr:/{p=1;next} p && /^    - /{print; next} {p=0}' "$doc" | grep -c .)"
  [[ "$pr_count" -ge 1 ]] \
    || log_fail "TEST-444: CHANGE-0166's frontmatter links.pr is empty — no delivering PR named"

  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --path "$doc_rel" > "$TEST_DIR/change0166-audit.log" 2>&1) \
    || log_fail "TEST-444: docs-audit --check --strict over CHANGE-0166 must exit 0: $(tail -10 "$TEST_DIR/change0166-audit.log")"
  assert_contains "$TEST_DIR/change0166-audit.log" "Verdict: CLEAN"
  assert_not_contains "$TEST_DIR/change0166-audit.log" "CHECK FAILED"

  log_pass "TEST-444: CHANGE-0166's frontmatter status ($status) is terminal with $pr_count delivering PR(s) named, and docs-audit --check --strict over it is CLEAN"
}

# --- TEST-534 (spec-close-ceremony-sweep Spec-AC-10) — the two M2 stale
# halves (CHANGE-0181 and ISSUE-0040 -- delivered by PR 384/merge 7270a29c
# and PR 382/merge e6aae10b respectively, but left status: draft with empty
# links on main) read terminal with their REAL pr/commit, and docs-audit's
# CLEAN verdict for each is BY EVIDENCE, not by blindness: a status: draft
# doc sits outside the false-open heuristic's eligible-status set
# (docs-audit-core.mjs D1, "draft excluded -- not yet ready"), so the
# PRE-FIX draft already read CLEAN / "False-open: 0" / "1 open, 0 done" --
# even though commit 7270a29c's own message names both
# "unrecorded-spec-amendment-is-invisible" and "CHANGE-0181" (confirmed via
# `git log --grep`). A CLEAN verdict over a doc the heuristic never looked
# at proves nothing; the post-fix "0 open, 1 done" bucket proves the audit
# now reads it as the terminal, evidenced doc it is. Mirrors
# test_change0166_closeout_is_clean_and_terminal's shape, doubled and
# pinned to the exact pr/commit this ride verified against `git log`.
test_534_two_stale_halves_are_closed() {
  log_info "TEST-534: CHANGE-0181 and ISSUE-0040 read status done with their real PR/commit; CLEAN because docs-audit evaluated a done doc, not because it skipped a draft one..."
  local entry rel pr sha doc status pr_hit commit_hit logf
  local -a docs=(
    "docs/issues/CHANGE-0181-unrecorded-spec-amendment-is-invisible.md 384 7270a29cdbeb3ae9ad93b9ec3776465d094b5ce5"
    "docs/issues/ISSUE-0040-focus-and-validation-state-go-stale-silently.md 382 e6aae10b18aad49eeb2ceb1f3e1de6c4bd1b215f"
  )
  for entry in "${docs[@]}"; do
    read -r rel pr sha <<<"$entry"
    doc="$PROJECT_ROOT/$rel"
    [[ -f "$doc" ]] || log_fail "TEST-534: $rel not found: $doc"

    status="$(awk -F': ' '/^status:/{print $2; exit}' "$doc" | tr -d '\r')"
    [[ "$status" == "done" ]] \
      || log_fail "TEST-534: $rel frontmatter status must be done, got '$status'"

    pr_hit="$(awk '/^  pr:/{p=1;next} p && /^    - /{print; next} {p=0}' "$doc" | grep -c "$pr\$")" || true
    [[ "$pr_hit" -ge 1 ]] \
      || log_fail "TEST-534: $rel links.pr must contain $pr, found none"

    commit_hit="$(awk '/^  commits:/{p=1;next} p && /^    - /{print; next} {p=0}' "$doc" | grep -Fc "$sha")" || true
    [[ "$commit_hit" -ge 1 ]] \
      || log_fail "TEST-534: $rel links.commits must contain $sha, found none"

    logf="$TEST_DIR/534-$(basename "$rel").log"
    (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --path "$rel" > "$logf" 2>&1) \
      || log_fail "TEST-534: docs-audit --check --strict over $rel must exit 0: $(tail -10 "$logf")"
    grep -qF "Verdict: CLEAN" "$logf" \
      || log_fail "TEST-534: $rel expected 'Verdict: CLEAN':"$'\n'"$(cat "$logf")"
    if grep -qF "CHECK FAILED" "$logf"; then
      log_fail "TEST-534: $rel must not report CHECK FAILED:"$'\n'"$(cat "$logf")"
    fi
    # by evidence, not blindness (see header comment): the scan bucket must
    # read the doc as terminal, not the pre-fix "1 open, 0 done" shape a
    # still-draft doc (never evaluated by the false-open heuristic) reads as
    # CLEAN under.
    grep -qF "0 open, 1 done" "$logf" \
      || log_fail "TEST-534: $rel expected the audit's Tracked bucket to read '0 open, 1 done' (terminal, evaluated), not a draft-shaped bucket:"$'\n'"$(cat "$logf")"
  done
  log_pass "TEST-534: CHANGE-0181 and ISSUE-0040 both terminal with their real PR/commit, CLEAN because docs-audit evaluated a done doc"
}

# --- SPEC-0007 fixtures (ISSUE-0001): CRLF/lone-CR-tolerant parsers + POSIX paths ---

# Build an isolated mini-repo under $TEST_DIR with the vendored scripts, so a
# controlled corpus (CRLF / legacy-ratio) is scanned in isolation from the
# accumulated fixture docs above. Echoes the repo path on stdout.
setup_iso_repo() {
  local name="$1"
  local d="$TEST_DIR/iso-$name"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/specs" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test")
  printf '%s' "$d"
}

# Convert stdin (LF) to a CRLF-terminated file at $1.
write_crlf() { awk '{ printf "%s\r\n", $0 }' > "$1"; }

# --- SPEC index-arm-diffs-whole-file-for-a-path-claim helpers ----------------
# docs/INDEX.md carries exactly THREE date-derived surfaces, enumerated ONCE
# here so no arm has to rediscover them (measured against
# .aai/scripts/generate-docs-index.mjs):
#   1. the `Generated: <ISO>` stamp;
#   2. the WHOLE `## Overdue reviews (N)` section, heading and body — membership
#      is `row._parsedReviewBy < todayUTC`, so both the count and the rows are
#      derived from today's UTC date;
#   3. the trailing `Today (UTC): <date>` line.
# If the generator ever grows a fourth, this helper UNDER-masks and TEST-001
# goes red showing the new line in its diff — the safe direction. Masking a
# pattern like "any line carrying a date" would fail the other way, silently.
index_strip_dated() {
  awk '
    /^Generated: / { next }
    /^Today \(UTC\): / { next }
    /^## / { in_overdue = (index($0, "## Overdue reviews (") == 1) }
    in_overdue { next }
    { print }
  ' "$1"
}

# The RETIRED whole-file proxy (strip `^Generated:` and diff everything else),
# kept for exactly one purpose: TEST-001 pins it as a NEGATIVE, so the defect
# this scope fixes cannot be reintroduced silently.
index_strip_generated_only() { grep -v '^Generated:' "$1"; }

# A UTC YYYY-MM-DD at a whole-day offset from an anchor epoch-ms. node, not
# `date`: BSD wants `-v-3d` and GNU wants `-d '-3 days'`, and this suite runs on
# both. Callers capture ONE anchor and derive every offset from it, so a UTC
# midnight crossing mid-arm cannot desynchronize two dates against each other.
utc_day() {  # $1 = anchor epoch ms, $2 = whole-day offset
  node -e 'const a=Number(process.argv[1]),o=Number(process.argv[2]);console.log(new Date(a+o*86400000).toISOString().slice(0,10))' -- "$1" "$2"
}

# Run the SHIPPED generate-docs-index.mjs with the process clock pinned to $2
# (an ISO instant), so an "earlier UTC day" index is produced by the generator's
# own date logic rather than by hand-editing the very lines a later comparison
# ignores. The generator is neither copied nor patched: a loader written into
# the fixture directory swaps globalThis.Date and then imports it.
index_generate_at() {  # $1 = repo root, $2 = ISO instant, $3 = log path
  local root="$1" when="$2" log="$3"
  local loader="$TEST_DIR/index-fakeclock.mjs"
  if [[ ! -f "$loader" ]]; then
    cat > "$loader" <<'EOF'
// Pin the process clock to AAI_FAKE_NOW, then import the real generator.
import { pathToFileURL } from 'node:url';
const fixed = Date.parse(process.env.AAI_FAKE_NOW || '');
if (!Number.isFinite(fixed)) {
  console.error('fakeclock: AAI_FAKE_NOW must be an ISO instant');
  process.exit(2);
}
const RealDate = Date;
class FakeDate extends RealDate {
  constructor(...args) { if (args.length === 0) super(fixed); else super(...args); }
  static now() { return fixed; }
}
globalThis.Date = FakeDate;
await import(pathToFileURL(process.argv[2]).href);
EOF
  fi
  (cd "$root" && AAI_FAKE_NOW="$when" node "$loader" "$root/.aai/scripts/generate-docs-index.mjs") > "$log" 2>&1
}

# Judge ONE index file on PATHS alone (Spec-AC-02). Prints `tokens_checked=N`
# and one finding per offending line; exits 1 when any finding was printed.
# Two date-free statements: no line carries a backslash, and the SHIPPED
# toPosix is the identity on every `docs/*.md` token — the "no-op on POSIX"
# claim stated directly instead of through a whole-file diff. A file yielding
# zero path tokens FAILS rather than passing vacuously.
index_posix_findings() {  # $1 = index file
  # spec-close-ceremony-sweep Spec-AC-24 (TEST-559): fold stderr into the
  # captured output too, so an infra failure's message is never lost to a
  # caller that captures only stdout via command substitution.
  node "$TEST_DIR/index-posix-check.mjs" \
    "$PROJECT_ROOT/.aai/scripts/lib/docs-model.mjs" "$1" 2>&1
}

# Write the Node predicate index_posix_findings runs. Called once from setup.
index_write_posix_check() {
  cat > "$TEST_DIR/index-posix-check.mjs" <<'EOF'
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';
const [libPath, indexPath] = process.argv.slice(2);
// spec-close-ceremony-sweep Spec-AC-24 (TEST-559): an INFRASTRUCTURE failure
// (the index path is unreadable, the lib fails to import, ...) must exit
// with a code DISTINCT from a genuine POSIX finding (1) and must fold its
// message into the captured output — a bare uncaught throw sends its stack
// only to stderr, which a caller capturing stdout alone (command
// substitution with no 2>&1) reads as exit 1 with an EMPTY payload.
try {
  const { toPosix } = await import(pathToFileURL(libPath).href);
  if (typeof toPosix !== 'function') {
    console.log(`toPosix is not exported by ${libPath} — the POSIX check cannot run`);
    process.exit(1);
  }
  const findings = [];
  let tokens = 0;
  fs.readFileSync(indexPath, 'utf8').split('\n').forEach((line, i) => {
    const n = i + 1;
    if (line.includes('\\')) {
      findings.push(`line ${n}: index path is not POSIX — a backslash separator is present: ${line.trim()}`);
    }
    for (const m of line.matchAll(/docs[\\/][A-Za-z0-9._\\/-]*\.md/g)) {
      tokens += 1;
      const tok = m[0];
      if (toPosix(tok) !== tok) {
        findings.push(`line ${n}: index path is not POSIX — toPosix is not a no-op here: ${tok} -> ${toPosix(tok)}`);
      }
    }
  });
  if (tokens === 0) {
    findings.push(`no docs/*.md path token found in ${indexPath} — the POSIX check would be vacuous`);
  }
  console.log(`tokens_checked=${tokens}`);
  for (const f of findings) console.log(f);
  process.exit(findings.length ? 1 : 0);
} catch (e) {
  console.log(`INFRA-ERROR: ${e.message}`);
  process.exit(2);
}
EOF
}

# Judge ONE index file on FRESHNESS, and SAY SO (Spec-AC-03). Two directions,
# both immune to untracked in-flight documents and to the clock:
#   forward — every document git TRACKS under the directories the index itself
#             names in its `Source:` line must be listed in the index;
#   reverse — every `docs/*.md` path the index lists must still exist on disk,
#             except paths that appear only in the Broken references section
#             (those rows exist to name a file that is not on disk).
# The reverse direction checks EXISTENCE, deliberately not trackedness: an index
# regenerated locally while an untracked draft exists legitimately lists that
# draft, and a trackedness rule would redden on it. The scanned directories come
# from the index's own `Source:` line because that line is generated from the
# same DOC_FAMILIES registry the scan uses — a hardcoded copy here would
# silently under-check the day a family is added.
# Prints a counts line plus one `STALE...` finding per problem; returns 1 when
# any finding was printed. Both universes must be non-empty.
index_stale_findings() {  # $1 = repo root, $2 = index file
  local root="$1" idx="$2"
  local src dirs d p tracked_list listed
  local n_tracked=0 n_paths=0 bad=0
  src="$(grep -m1 '^Source: docs/{' "$idx" || true)"
  if [[ -z "$src" ]]; then
    echo "STALE-CHECK ABORTED: $idx carries no 'Source: docs/{...}' line — the scanned directories cannot be derived"
    return 1
  fi
  dirs="${src#Source: docs/\{}"
  dirs="${dirs%%\}*}"
  local -a pathspec=()
  local ifs_save="$IFS"
  IFS=','
  for d in $dirs; do
    if [[ -n "$d" ]]; then pathspec+=( "docs/$d/*.md" ); fi
  done
  IFS="$ifs_save"
  if [[ "${#pathspec[@]}" -eq 0 ]]; then
    echo "STALE-CHECK ABORTED: the Source line named no directory: $src"
    return 1
  fi
  tracked_list="$( (cd "$root" && git ls-files -- "${pathspec[@]}") )" || {
    echo "STALE-CHECK ABORTED: git ls-files failed in $root"
    return 1
  }
  while IFS= read -r p; do
    [[ -n "$p" ]] || continue
    case "$p" in */INDEX.md) continue ;; esac
    n_tracked=$(( n_tracked + 1 ))
    if ! grep -qF "$p" "$idx"; then
      echo "STALE: the index does not list the tracked document $p — regenerate with node .aai/scripts/generate-docs-index.mjs"
      bad=$(( bad + 1 ))
    fi
  done <<< "$tracked_list"
  # The Broken references section names docs paths that are absent on purpose.
  # The reverse existence check must not call that signal stale.
  listed="$(awk '
    /^## Broken references/ { skip=1; next }
    /^## / { skip=0 }
    skip { next }
    { print }
  ' "$idx" | grep -oE 'docs/[A-Za-z0-9._/-]+\.md' | sort -u || true)"
  while IFS= read -r p; do
    [[ -n "$p" ]] || continue
    n_paths=$(( n_paths + 1 ))
    if [[ ! -f "$root/$p" ]]; then
      echo "STALE: the index lists $p which no longer exists on disk — regenerate with node .aai/scripts/generate-docs-index.mjs"
      bad=$(( bad + 1 ))
    fi
  done <<< "$listed"
  if [[ "$n_tracked" -eq 0 ]]; then
    echo "STALE-CHECK ABORTED: no tracked document under docs/{$dirs} in $root — the freshness check would be vacuous"
    bad=$(( bad + 1 ))
  fi
  if [[ "$n_paths" -eq 0 ]]; then
    echo "STALE-CHECK ABORTED: $idx lists no docs/*.md path — the freshness check would be vacuous"
    bad=$(( bad + 1 ))
  fi
  echo "tracked_checked=$n_tracked index_paths_checked=$n_paths"
  [[ "$bad" -eq 0 ]]
}

# One backup, two generations of the REAL repository index, one restore — run
# ONCE from main() so the three real-repo index arms read snapshots and never
# touch the live file. The restore happens BEFORE any assertion; cleanup()'s
# trap is the floor under it.
INDEX_SNAP_COMMITTED=""
INDEX_SNAP_EARLIER=""
INDEX_SNAP_FRESH=""
setup_indexarm_snapshots() {
  log_info "Setting up real-repo INDEX snapshots (earlier-day pinned run + the shared fresh pair)..."
  index_write_posix_check
  local idx="$PROJECT_ROOT/docs/INDEX.md"
  [[ -f "$idx" ]] || log_fail "real repository has no docs/INDEX.md"
  # The floor is armed by setup_fixture, not here — re-taking the backup after
  # earlier arms have run would capture whatever they left behind. Assert it.
  [[ -n "$INDEX_REAL_BACKUP" && -f "$INDEX_REAL_BACKUP" ]] \
    || log_fail "restore floor is not armed: setup_fixture must call index_arm_restore_floor before any arm regenerates the real index"
  INDEX_SNAP_COMMITTED="$TEST_DIR/INDEX.committed.snap"
  cp "$idx" "$INDEX_SNAP_COMMITTED"
  INDEX_SNAP_EARLIER="$TEST_DIR/INDEX.earlier.snap"
  INDEX_SNAP_FRESH="$TEST_DIR/INDEX.fresh.snap"
  local anchor earlier_day
  anchor="$(node -e 'console.log(Date.now())')"
  earlier_day="$(utc_day "$anchor" -3)"
  local rc_earlier=0 rc_fresh=0
  # The fresh snapshot is run 1 of the shared pair (live_index_pair restores the
  # real files itself). It runs BEFORE the pinned-clock generation so that
  # generation, which stays here, is the only writer left to restore.
  live_index_pair
  rc_fresh="$(live_pair_rc 1)"
  if [[ "$rc_fresh" -eq 0 ]]; then cp "$LIVE_PAIR_DIR/run1.INDEX.md" "$INDEX_SNAP_FRESH"; fi
  cp "$LIVE_PAIR_DIR/gen1.log" "$TEST_DIR/indexarm-fresh.log"
  live_backup_real "$TEST_DIR/indexarm-real"
  index_generate_at "$PROJECT_ROOT" "${earlier_day}T12:00:00.000Z" \
    "$TEST_DIR/indexarm-earlier.log" || rc_earlier=$?
  if [[ "$rc_earlier" -eq 0 ]]; then cp "$idx" "$INDEX_SNAP_EARLIER"; fi
  # Restore FIRST, assert second: a failure below must not leave the real index dirty.
  live_restore_real "$TEST_DIR/indexarm-real"
  cp "$INDEX_REAL_BACKUP" "$idx"
  [[ "$rc_earlier" -eq 0 ]] \
    || log_fail "pinned-clock index generation failed: $(cat "$TEST_DIR/indexarm-earlier.log")"
  [[ "$rc_fresh" -eq 0 ]] \
    || log_fail "real-repo index generation failed: $(cat "$TEST_DIR/indexarm-fresh.log")"
  [[ -s "$INDEX_SNAP_EARLIER" && -s "$INDEX_SNAP_FRESH" ]] \
    || log_fail "both index snapshots must be non-empty"
  log_pass "Real-repo INDEX snapshots captured (earlier day ${earlier_day}); real index restored"
}

test_issue0001_frontmatter_crlf_tolerance() {  # TEST-001 / Spec-AC-01
  log_info "Test: parseFrontmatter identical for LF/CRLF/lone-CR, no trailing CR (TEST-001)..."
  cat > "$TEST_DIR/t1.mjs" <<'EOF'
import { parseFrontmatter } from './.aai/scripts/lib/docs-model.mjs';
import assert from 'node:assert';
const lf = `---
id: SPEC-9999
type: spec
status: done
links:
  pr: []
---
# Doc
`;
const crlf = lf.replace(/\n/g, '\r\n');
const cr = lf.replace(/\n/g, '\r');
const a = parseFrontmatter(lf), b = parseFrontmatter(crlf), c = parseFrontmatter(cr);
assert(a, 'LF must parse to an object');
assert.deepStrictEqual(b, a, 'CRLF must deep-equal LF (RED pre-fix: parseFrontmatter(crlf) === null)');
assert.deepStrictEqual(c, a, 'lone-CR must deep-equal LF');
const noCR = (o) => o == null ? true
  : typeof o === 'string' ? !o.includes('\r')
  : typeof o === 'object' ? Object.values(o).every(noCR) : true;
assert(noCR(a) && noCR(b) && noCR(c), 'no parsed value may carry a CR');
console.log('ok');
EOF
  (cd "$TEST_DIR" && node t1.mjs) > "$TEST_DIR/t1.log" 2>&1 \
    || log_fail "parseFrontmatter not CRLF/lone-CR tolerant: $(cat "$TEST_DIR/t1.log")"
  rm -f "$TEST_DIR/t1.mjs"
  log_pass "parseFrontmatter normalizes LF/CRLF/lone-CR to an identical object"
}

test_issue0001_actable_crlf_tolerance() {  # TEST-002 / Spec-AC-02
  log_info "Test: parseAcTable rows cell-equal across LF/CRLF/CR; Review-By/refs carry no CR (TEST-002)..."
  cat > "$TEST_DIR/t2.mjs" <<'EOF'
import { parseAcTable, parseReviewBy, extractReferences } from './.aai/scripts/lib/docs-model.mjs';
import assert from 'node:assert';
const lf = `---
id: SPEC-9999
type: spec
status: done
links:
  pr: []
---
# Doc

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By  | Notes          |
|------------|-------------|--------|----------|------------|----------------|
| Spec-AC-01 | first       | done   | a1b2c3d  | 2026-05-01 | see → REF-0001 |
`;
const crlf = lf.replace(/\n/g, '\r\n');
const cr = lf.replace(/\n/g, '\r');
const rLF = parseAcTable(lf).rows, rCRLF = parseAcTable(crlf).rows, rCR = parseAcTable(cr).rows;
assert(rLF.length === 1, 'LF must parse one AC row');
assert.strictEqual(JSON.stringify(rCRLF), JSON.stringify(rLF), 'CRLF rows must equal LF rows');
assert.strictEqual(JSON.stringify(rCR), JSON.stringify(rLF), 'lone-CR rows must equal LF rows (RED pre-fix: rows empty)');
for (const rows of [rLF, rCRLF, rCR]) {
  const row = rows[0];
  for (const v of Object.values(row)) assert(!String(v).includes('\r'), 'no cell may carry a CR');
  assert.strictEqual(parseReviewBy(row['Review-By']).kind, 'date', 'Review-By must parse as a date, not invalid');
  assert.deepStrictEqual(extractReferences(row['Notes']), ['REF-0001'], 'reference must be REF-0001 (no CR)');
}
console.log('ok');
EOF
  (cd "$TEST_DIR" && node t2.mjs) > "$TEST_DIR/t2.log" 2>&1 \
    || log_fail "parseAcTable/parseReviewBy/extractReferences not line-ending tolerant: $(cat "$TEST_DIR/t2.log")"
  rm -f "$TEST_DIR/t2.mjs"
  log_pass "AC-table rows equal across line endings; Review-By/refs clean"
}

# TEST-001 / Spec-AC-01 (SPEC index-arm-diffs-whole-file-for-a-path-claim)
test_indexarm_earlier_day_generation_is_green() {
  log_info "Test: an index generated on an EARLIER UTC day differs from today's only in date-derived surfaces (TEST-001)..."
  local earlier="$INDEX_SNAP_EARLIER" fresh="$INDEX_SNAP_FRESH"
  [[ -f "$earlier" && -f "$fresh" ]] \
    || log_fail "TEST-001 requires setup_indexarm_snapshots to have run first"

  # The construction is REAL: the pinned clock actually moved the generator's day.
  local day_earlier day_fresh
  day_earlier="$(grep -m1 '^Today (UTC):' "$earlier" || true)"
  day_fresh="$(grep -m1 '^Today (UTC):' "$fresh" || true)"
  log_info "  earlier-day index: $day_earlier"
  log_info "  today's index:     $day_fresh"
  [[ -n "$day_earlier" && -n "$day_fresh" ]] \
    || log_fail "both snapshots must carry a 'Today (UTC):' line"
  [[ "$day_earlier" != "$day_fresh" ]] \
    || log_fail "the pinned-clock generation did not move the UTC day — TEST-001 would be vacuous"

  # The RAW difference is non-empty, so 'masked diff empty' below means something.
  local raw_lines masked_lines proxy_lines kept_lines
  raw_lines="$( { diff "$earlier" "$fresh" || true; } | wc -l | tr -d ' ' )"
  [[ "$raw_lines" -gt 0 ]] \
    || log_fail "the two generations are byte-identical — the earlier-day construction did nothing"

  index_strip_dated "$earlier" > "$TEST_DIR/t-indexarm-earlier.mask"
  index_strip_dated "$fresh"   > "$TEST_DIR/t-indexarm-fresh.mask"
  kept_lines="$(wc -l < "$TEST_DIR/t-indexarm-earlier.mask" | tr -d ' ')"
  [[ "$kept_lines" -gt 20 ]] \
    || log_fail "index_strip_dated masked away all but $kept_lines lines — the comparison would be vacuous"
  masked_lines="$( { diff "$TEST_DIR/t-indexarm-earlier.mask" "$TEST_DIR/t-indexarm-fresh.mask" || true; } | wc -l | tr -d ' ' )"
  [[ "$masked_lines" -eq 0 ]] || log_fail "an earlier-day index must differ from today's ONLY in date-derived surfaces, got:
$( { diff "$TEST_DIR/t-indexarm-earlier.mask" "$TEST_DIR/t-indexarm-fresh.mask" || true; } )"

  # The RETIRED proxy, pinned as a negative: the arm as it was would be red here.
  index_strip_generated_only "$earlier" > "$TEST_DIR/t-indexarm-earlier.proxy"
  index_strip_generated_only "$fresh"   > "$TEST_DIR/t-indexarm-fresh.proxy"
  proxy_lines="$( { diff "$TEST_DIR/t-indexarm-earlier.proxy" "$TEST_DIR/t-indexarm-fresh.proxy" || true; } | wc -l | tr -d ' ' )"
  [[ "$proxy_lines" -gt 0 ]] \
    || log_fail "the retired whole-file proxy (strip ^Generated: only) must be NON-empty on this pair — the defect it caused is no longer pinned"

  # The earlier-day index must satisfy every other real-repo index predicate.
  local out rc=0
  out="$(index_posix_findings "$earlier")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "an earlier-day index must still pass the POSIX-path arm: $(payload_preview "$out")"
  rc=0
  out="$(index_stale_findings "$PROJECT_ROOT" "$earlier")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "an earlier-day index must still pass the staleness arm: $(payload_preview "$out")"

  log_pass "Earlier-day index: raw diff $raw_lines line(s), masked diff $masked_lines, retired proxy $proxy_lines (would have been red)"
}

# TEST-003 / Spec-AC-03 (SPEC-0007) — NARROWED IN PLACE to a path-only claim by
# TEST-002 / Spec-AC-02 (SPEC index-arm-diffs-whole-file-for-a-path-claim).
# This arm used to prove its claim by diffing the WHOLE committed index against
# a fresh regeneration with only `^Generated:` stripped. docs/INDEX.md carries
# two more date-derived surfaces (`Today (UTC):` and the date-derived
# `## Overdue reviews (N)`), so the arm reddened at every UTC midnight and
# reported it as a path failure. The path claim is now asserted ON PATHS: no
# backslash on any line, and toPosix identity on every docs/*.md token, on the
# committed artifact AND on a fresh regeneration. The freshness half moved to
# test_indexarm_index_is_not_stale; the date-independence of the whole
# comparison is pinned by test_indexarm_earlier_day_generation_is_green. The
# function name is kept because SPEC-0007's Test Plan row TEST-003 points at it.
test_issue0001_posix_paths_noop() {
  log_info "Test: real-repo INDEX paths are POSIX-only and toPosix is a no-op on every path it emits (TEST-003 / TEST-002)..."
  local committed="$INDEX_SNAP_COMMITTED" fresh="$INDEX_SNAP_FRESH"
  [[ -f "$committed" && -f "$fresh" ]] \
    || log_fail "this arm requires setup_indexarm_snapshots to have run first"

  local out rc=0
  out="$(index_posix_findings "$committed")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "committed docs/INDEX.md must carry forward-slash paths only: $(payload_preview "$out")"
  log_info "  committed index: $(payload_preview "$out")"
  rc=0
  out="$(index_posix_findings "$fresh")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "a fresh regeneration must carry forward-slash paths only: $(payload_preview "$out")"
  log_info "  fresh regen:     $(payload_preview "$out")"

  # BITE (Spec-AC-02): a genuine backslash separator must still fail, and the
  # message must name the PATH problem. The mutation runs on a scratch COPY —
  # the real index is never edited — so the proof re-runs on every execution.
  local control="$TEST_DIR/t003-posix-control.md"
  local mutant="$TEST_DIR/t003-posix-mutant.md"
  cp "$committed" "$control"
  sed 's#docs/specs/#docs\\specs\\#' "$committed" > "$mutant"
  if cmp -s "$control" "$mutant"; then
    log_fail "the backslash mutation changed nothing — the bite proof would be vacuous"
  fi
  rc=0
  out="$(index_posix_findings "$mutant")" || rc=$?
  [[ "$rc" -ne 0 ]] \
    || log_fail "a backslash separator in an index path must FAIL this arm (the bite proof did not bite)"
  # Pipe-free, via tests/skills/lib/assert-payload.sh. An echo or printf of
  # this payload into a quiet grep exits at the first match, so the writer takes
  # SIGPIPE on anything larger than the 64 KiB pipe buffer and `set -o pipefail`
  # turns that into a failed assertion on a payload that DID match. Measured:
  # 52 KiB passes 20/20, 90 KiB fails 20/20 — not a race, a threshold. It
  # reddened CI on this very arm while passing locally, because the mutant
  # payload sits either side of 64 KiB depending on how many documents the index
  # holds. Every assertion over a findings payload in this suite must stay
  # pipe-free, and must not print the whole 46 KB of it on failure either.
  assert_payload_contains "$out" "not POSIX" \
    "the failure must name the path problem (expected 'not POSIX')"
  rc=0
  out="$(index_posix_findings "$control")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "the unmutated control must stay green, got: $(payload_preview "$out")"

  log_pass "Real-repo INDEX paths are POSIX-only and toPosix is a no-op; a backslash separator still bites"
}

# TEST-003 / Spec-AC-03 (SPEC index-arm-diffs-whole-file-for-a-path-claim)
test_indexarm_index_is_not_stale() {
  log_info "Test: committed docs/INDEX.md lists every tracked doc and no deleted one (TEST-003)..."
  local committed="$INDEX_SNAP_COMMITTED"
  [[ -f "$committed" ]] \
    || log_fail "TEST-003 requires setup_indexarm_snapshots to have run first"

  local out rc=0
  out="$(index_stale_findings "$PROJECT_ROOT" "$committed")" || rc=$?
  log_info "  $(payload_preview "$out")"
  [[ "$rc" -eq 0 ]] || log_fail "committed docs/INDEX.md is stale: $(payload_preview "$out")"

  # BITE 1 — a tracked document dropped from the listing (the index went stale
  # because a document was committed without regenerating it).
  local tracked_specs victim
  tracked_specs="$( (cd "$PROJECT_ROOT" && git ls-files -- 'docs/specs/*.md') )"
  victim="${tracked_specs%%$'\n'*}"
  [[ -n "$victim" ]] || log_fail "no tracked spec available to mutate with"
  local dropped="$TEST_DIR/t-indexarm-stale-dropped.md"
  grep -vF "$victim" "$committed" > "$dropped" || true
  rc=0
  out="$(index_stale_findings "$PROJECT_ROOT" "$dropped")" || rc=$?
  [[ "$rc" -ne 0 ]] \
    || log_fail "dropping the tracked document $victim from the listing must be reported (bite 1 did not bite)"
  assert_payload_contains "$out" "STALE" "the finding must say the index is STALE"
  assert_payload_contains "$out" "$victim" "the finding must name the missing document"

  # BITE 2 — a listed path that no longer exists (a document was deleted without
  # regenerating the index).
  local ghost="$TEST_DIR/t-indexarm-stale-ghost.md"
  cp "$committed" "$ghost"
  printf '| SPEC-9998 | spec | docs/specs/SPEC-9998-deleted-but-still-listed.md |\n' >> "$ghost"
  rc=0
  out="$(index_stale_findings "$PROJECT_ROOT" "$ghost")" || rc=$?
  [[ "$rc" -ne 0 ]] \
    || log_fail "a listed path that no longer exists must be reported (bite 2 did not bite)"
  assert_payload_contains "$out" "no longer exists on disk" \
    "the finding must say the listed path is gone"

  # CONTROL — the same copy, unmutated.
  local control="$TEST_DIR/t-indexarm-stale-control.md"
  cp "$committed" "$control"
  rc=0
  out="$(index_stale_findings "$PROJECT_ROOT" "$control")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "the unmutated control must stay clean, got: $(payload_preview "$out")"

  log_pass "Committed INDEX is not stale in either direction; both staleness bites bite"
}

# TEST-004 / Spec-AC-04 (SPEC index-arm-diffs-whole-file-for-a-path-claim)
test_indexarm_overdue_boundary_is_green() {
  log_info "Test: an '## Overdue reviews (N)' count that moves overnight fails no arm (TEST-004)..."
  local d; d="$(setup_iso_repo overdue-boundary)"
  local anchor past earlier
  anchor="$(node -e 'console.log(Date.now())')"
  past="$(utc_day "$anchor" -1)"
  earlier="$(utc_day "$anchor" -3)"
  # A fixture whose Review-By is genuinely in the PAST, so the count really
  # moves — not an argument that it would.
  cat > "$d/docs/specs/SPEC-8801-overdue-boundary.md" <<MD
---
id: SPEC-8801
type: spec
status: implementing
links:
  pr: []
---
# Overdue boundary fixture

## Acceptance Criteria Status

| Spec-AC    | Description        | Status   | Evidence | Review-By  | Notes                     |
|------------|--------------------|----------|----------|------------|---------------------------|
| Spec-AC-01 | waits on something | deferred | none     | $past | review date already passed |
MD
  (cd "$d" && git add -A && git commit -qm "overdue boundary fixture" >/dev/null) \
    || log_fail "iso-repo fixture commit failed"

  index_generate_at "$d" "${earlier}T12:00:00.000Z" "$d/gen-earlier.log" \
    || log_fail "pinned-clock generation failed: $(cat "$d/gen-earlier.log")"
  local snap_earlier="$TEST_DIR/t-indexarm-overdue-earlier.snap"
  cp "$d/docs/INDEX.md" "$snap_earlier"
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > gen-fresh.log 2>&1) \
    || log_fail "fresh generation failed: $(cat "$d/gen-fresh.log")"
  local snap_fresh="$TEST_DIR/t-indexarm-overdue-fresh.snap"
  cp "$d/docs/INDEX.md" "$snap_fresh"

  local h_earlier h_fresh
  h_earlier="$(grep -m1 '^## Overdue reviews' "$snap_earlier" || true)"
  h_fresh="$(grep -m1 '^## Overdue reviews' "$snap_fresh" || true)"
  log_info "  fixture Review-By: $past"
  log_info "  earlier-day index: $h_earlier"
  log_info "  today's index:     $h_fresh"
  [[ "$h_earlier" == "## Overdue reviews (0)" ]] \
    || log_fail "on the earlier day the fixture must NOT be overdue, got: $h_earlier"
  [[ "$h_fresh" == "## Overdue reviews (1)" ]] \
    || log_fail "today the fixture MUST be overdue — the boundary did not move, got: $h_fresh"
  extract_section "$snap_fresh" "## Overdue reviews" | qgrep -qF 'SPEC-8801' \
    || log_fail "today's Overdue reviews section must carry the fixture row"

  local raw_lines masked_lines
  raw_lines="$( { diff "$snap_earlier" "$snap_fresh" || true; } | wc -l | tr -d ' ' )"
  [[ "$raw_lines" -gt 0 ]] \
    || log_fail "the two generations are identical — the boundary crossing was not constructed"
  index_strip_dated "$snap_earlier" > "$TEST_DIR/t-indexarm-overdue-earlier.mask"
  index_strip_dated "$snap_fresh"   > "$TEST_DIR/t-indexarm-overdue-fresh.mask"
  masked_lines="$( { diff "$TEST_DIR/t-indexarm-overdue-earlier.mask" "$TEST_DIR/t-indexarm-overdue-fresh.mask" || true; } | wc -l | tr -d ' ' )"
  [[ "$masked_lines" -eq 0 ]] || log_fail "an overdue count crossing a Review-By boundary must not change anything else, got:
$( { diff "$TEST_DIR/t-indexarm-overdue-earlier.mask" "$TEST_DIR/t-indexarm-overdue-fresh.mask" || true; } )"

  local out rc snap
  for snap in "$snap_earlier" "$snap_fresh"; do
    rc=0
    out="$(index_posix_findings "$snap")" || rc=$?
    [[ "$rc" -eq 0 ]] || log_fail "the POSIX-path arm must stay clean across the boundary ($snap): $(payload_preview "$out")"
    rc=0
    out="$(index_stale_findings "$d" "$snap")" || rc=$?
    [[ "$rc" -eq 0 ]] || log_fail "the staleness arm must stay clean across the boundary ($snap): $(payload_preview "$out")"
  done

  rm -rf "$d"
  log_pass "Overdue count moved 0 -> 1 on the calendar alone: raw diff $raw_lines line(s), masked diff $masked_lines, no arm red"
}

test_issue0001_crlf_corpus_buckets() {  # TEST-004 / Spec-AC-04
  log_info "Test: CRLF fixture corpus -> real-status buckets, <=1 Legacy, POSIX paths (TEST-004)..."
  local d; d="$(setup_iso_repo crlf)"
  write_crlf "$d/docs/specs/SPEC-7001-done.md" <<'MD'
---
id: SPEC-7001
type: spec
status: done
links:
  pr: []
---
# Done spec
MD
  write_crlf "$d/docs/specs/SPEC-7002-draft.md" <<'MD'
---
id: SPEC-7002
type: spec
status: draft
links:
  pr: []
---
# Draft spec
MD
  write_crlf "$d/docs/specs/SPEC-7003-impl.md" <<'MD'
---
id: SPEC-7003
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec
MD
  (cd "$d" && git add -A && git commit -qm "crlf corpus")
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) \
    || log_fail "generator failed on CRLF corpus: $(cat "$d/gen.log")"
  local index="$d/docs/INDEX.md"
  extract_section "$index" "## Done" | qgrep -qF "SPEC-7001" \
    || log_fail "SPEC-7001 must land in Done (CRLF parsed), not Legacy"
  extract_section "$index" "## Drafts" | qgrep -qF "SPEC-7002" \
    || log_fail "SPEC-7002 must land in Drafts"
  extract_section "$index" "## Active (implementing)" | qgrep -qF "SPEC-7003" \
    || log_fail "SPEC-7003 must land in Active (implementing)"
  assert_contains "$index" "## Legacy (no frontmatter) (0)"
  if grep -q '\\' "$index"; then log_fail "CRLF-corpus INDEX must have forward-slash paths only"; fi
  rm -rf "$d"
  log_pass "CRLF corpus buckets by real status with POSIX paths (NOT all-Legacy)"
}

test_issue0001_gitattributes() {  # TEST-005 / Spec-AC-05
  log_info "Test: .gitattributes carries the docs+mjs eol=lf rules; existing rules intact (TEST-005)..."
  local ga="$PROJECT_ROOT/.gitattributes"
  assert_file "$ga"
  assert_contains "$ga" "docs/**/*.md text eol=lf"
  assert_contains "$ga" "*.mjs text eol=lf"
  # existing executable-script rules must remain untouched
  assert_contains "$ga" "*.sh text eol=lf"
  assert_contains "$ga" "*.bat text eol=crlf"
  log_pass ".gitattributes adds docs/mjs LF rules without disturbing existing rules"
}

test_issue0001_legacy_ratio_guard() {  # TEST-006 / Spec-AC-06
  log_info "Test: report-only legacy-ratio guard (>50% AND >1) warns on stderr, exit unchanged; negative control silent (TEST-006)..."
  local d; d="$(setup_iso_repo legacy)"
  # High-legacy: 3 no-frontmatter docs of 4 = 75% (>50%), legacyCount 3 (>1).
  printf '# Legacy one\nno frontmatter\n' > "$d/docs/specs/LEG-1.md"
  printf '# Legacy two\nno frontmatter\n' > "$d/docs/specs/LEG-2.md"
  printf '# Legacy three\nno frontmatter\n' > "$d/docs/specs/LEG-3.md"
  cat > "$d/docs/specs/SPEC-8001-ok.md" <<'MD'
---
id: SPEC-8001
type: spec
status: draft
links:
  pr: []
---
# Valid draft
MD
  (cd "$d" && git add -A && git commit -qm "high-legacy corpus")
  local ec=0
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > gen.out 2> gen.err) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "legacy-ratio guard must NOT change the exit code (got $ec)"
  grep -qiF "legacy-ratio guard" "$d/gen.err" \
    || log_fail "high-legacy corpus must emit the legacy-ratio warning on stderr"
  grep -qF "3 of 4 scanned docs are Legacy" "$d/gen.err" \
    || log_fail "warning must name the legacy count (3) and the scanned-doc total (4)"
  # Negative control: drop to 1 legacy of 2 (ratio 50%, count 1) — must stay silent.
  rm "$d/docs/specs/LEG-2.md" "$d/docs/specs/LEG-3.md"
  local ec2=0
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > gen2.out 2> gen2.err) || ec2=$?
  [[ "$ec2" == 0 ]] || log_fail "negative-control run must still exit 0 (got $ec2)"
  if grep -qiF "legacy-ratio guard" "$d/gen2.err"; then
    log_fail "a normal corpus (<=1 legacy / <=50%) must NOT emit the legacy-ratio warning"
  fi
  rm -rf "$d"
  log_pass "Legacy-ratio guard is report-only: warns on >50%&>1, silent on normal corpus, exit unchanged"
}

test_issue0001_no_regression_real_repo() {  # TEST-007 / Spec-AC-07
  log_info "Test: real-repo docs-audit CLEAN and INDEX idempotent — no regression (TEST-007)..."
  live_audit "$TEST_DIR/t007-audit.log" --check --strict --no-event \
    || log_fail "real-repo docs-audit --check --strict must exit 0: $(tail -5 "$TEST_DIR/t007-audit.log")"
  # SPEC-0057: see test_spec0006_no_regression_real_repo's comment — the
  # real-repo Verdict line now correctly reads NEEDS-TRIAGE (3 pre-existing,
  # tracked, verdict-only duplicate-doc-id collisions); assert the hard-gate
  # signal this stanza actually guards instead.
  assert_contains "$TEST_DIR/t007-audit.log" "Orphans (need triage): 0"
  assert_not_contains "$TEST_DIR/t007-audit.log" "CHECK FAILED"
  # The pair is generated and the real index restored by live_index_pair, once
  # per run, BEFORE any assertion below reads a snapshot.
  live_index_pair
  live_pair_require_ok "real-repo index gen"
  grep -v '^Generated:' "$LIVE_PAIR_DIR/run1.INDEX.md" > "$TEST_DIR/t007-idx1.snap"
  grep -v '^Generated:' "$LIVE_PAIR_DIR/run2.INDEX.md" > "$TEST_DIR/t007-idx2.snap"
  diff -q "$TEST_DIR/t007-idx1.snap" "$TEST_DIR/t007-idx2.snap" >/dev/null \
    || log_fail "real-repo INDEX must be idempotent modulo the Generated line"
  log_pass "Real-repo audit CLEAN and INDEX idempotent (no regression)"
}

test_issue0001_posix_helper() {  # toPosix unit test / WARNING-1 / SPEC-0007
  log_info "Test: toPosix converts backslash separators to forward slashes, idempotent on POSIX input (WARNING-1)..."
  cat > "$TEST_DIR/t-posix.mjs" <<'EOF'
import { toPosix } from './.aai/scripts/lib/docs-model.mjs';
import assert from 'node:assert';
// RED before the helper exists: import resolves to undefined, assert.strictEqual throws
assert.strictEqual(toPosix('docs\\issues\\x.md'), 'docs/issues/x.md',
  'backslash input must be converted to forward slashes');
assert.strictEqual(toPosix('docs/issues/x.md'), 'docs/issues/x.md',
  'POSIX input must be unchanged (idempotent)');
console.log('ok');
EOF
  (cd "$TEST_DIR" && node t-posix.mjs) > "$TEST_DIR/t-posix.log" 2>&1 \
    || log_fail "toPosix helper missing or incorrect: $(cat "$TEST_DIR/t-posix.log")"
  rm -f "$TEST_DIR/t-posix.mjs"
  log_pass "toPosix normalizes backslash inputs and is idempotent on forward-slash input"
}

# --- SPEC-0011 fixtures (CHANGE-0005): docs-audit closeout guardrails G1-G5 ------

# Isolated hook repo: vendored scripts + installed pre-commit hook + gitignore for
# the audit companion. Echoes the repo path on stdout.
setup_spec0011_hook_repo() {
  local d="$TEST_DIR/iso-s11hook-$1"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/specs" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  vendor_hook_installer "$d" sh
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  printf 'docs/INDEX.audit.md\n' > "$d/.gitignore"
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test")
  (cd "$d" && git add .aai .gitignore && git commit -qm "chore: vendor scripts")
  (cd "$d" && bash .aai/scripts/install-pre-commit-hook.sh >/dev/null)
  # agent-shell-can-write-the-shipping-repo: the installer now also arms a
  # reference-transaction hook that refuses a marker-less refs/heads/main
  # write. This fixture's own commits (below, by the calling test functions)
  # carry no AAI_GIT_WRITE marker, so move off main onto a scratch branch —
  # the amended guard only ever looks at refs/heads/main, and no test in this
  # file depends on the fixture branch literally being named "main".
  (cd "$d" && git checkout -q -b work)
  printf '%s' "$d"
}

test_spec0011_gate_missing_table() {  # TEST-001 / Spec-AC-01
  log_info "Test: --gate exit 1 + 'missing AC Status table' for a done spec with no AC table (TEST-001)..."
  local d; d="$(setup_iso_repo s11-gate-missing)"
  cat > "$d/docs/specs/SPEC-1101-no-table.md" <<'MD'
---
id: SPEC-1101
type: spec
status: done
links:
  pr: []
---
# Done spec with no AC Status table
MD
  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1101 > gate.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "--gate must exit 1 for a done spec missing its AC table (got $ec): $(cat "$d/gate.log")"
  assert_contains "$d/gate.log" "missing AC Status table"
  rm -rf "$d"
  log_pass "--gate exits 1 naming the missing AC Status table"
}

test_spec0011_gate_fail_conditions() {  # TEST-002 / Spec-AC-01
  log_info "Test: --gate exit 1 for non-terminal row / done-empty-evidence / invalid Review-By, naming the AC (TEST-002)..."
  local d; d="$(setup_iso_repo s11-gate-fail)"
  # (a) non-terminal AC row
  cat > "$d/docs/specs/SPEC-1111-nonterminal.md" <<'MD'
---
id: SPEC-1111
type: spec
status: done
links:
  pr: []
---
# Done spec with a non-terminal AC row

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | done         | a1b2c3d  | TDD       | —     |
| Spec-AC-02 | second      | implementing | —        | —         | —     |
MD
  # (b) done row with empty evidence
  cat > "$d/docs/specs/SPEC-1112-emptyev.md" <<'MD'
---
id: SPEC-1112
type: spec
status: done
links:
  pr: []
---
# Done spec with a done row lacking evidence

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | —        | TDD       | —     |
MD
  # (c) schema-invalid Review-By token
  cat > "$d/docs/specs/SPEC-1113-badreview.md" <<'MD'
---
id: SPEC-1113
type: spec
status: done
links:
  pr: []
---
# Done spec with a schema-invalid Review-By

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | driver    | —     |
MD
  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1111 > g1.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "non-terminal row must fail the gate (got $ec)"
  grep -qF "Spec-AC-02" "$d/g1.log" || log_fail "gate reason must name the non-terminal Spec-AC-02"
  grep -qiF "non-terminal" "$d/g1.log" || log_fail "gate reason must say non-terminal"
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1112 > g2.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "done row with empty evidence must fail the gate (got $ec)"
  grep -qF "Spec-AC-01" "$d/g2.log" || log_fail "gate reason must name the empty-evidence Spec-AC-01"
  grep -qiF "evidence" "$d/g2.log" || log_fail "gate reason must mention evidence"
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1113 > g3.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "invalid Review-By must fail the gate (got $ec)"
  grep -qF "Spec-AC-01" "$d/g3.log" || log_fail "gate reason must name the invalid-Review-By Spec-AC-01"
  grep -qiF "review-by" "$d/g3.log" || log_fail "gate reason must mention Review-By"
  rm -rf "$d"
  log_pass "--gate exit 1 for each failing condition, naming the offending Spec-AC"
}

test_spec0011_gate_pass_and_unknown() {  # TEST-003 / Spec-AC-02
  log_info "Test: --gate exit 0 for a reconciled done spec; exit 2 for an unknown id (TEST-003)..."
  local d; d="$(setup_iso_repo s11-gate-pass)"
  cat > "$d/docs/specs/SPEC-1120-reconciled.md" <<'MD'
---
id: SPEC-1120
type: spec
status: done
links:
  pr: []
---
# Fully reconciled done spec

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By  | Notes |
|------------|-------------|--------|----------|------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD        | —     |
| Spec-AC-02 | second      | done   | b2c3d4e  | code-review:2026-05-01 | — |
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1120 > gpass.log 2>&1) \
    || log_fail "--gate must exit 0 for a fully-reconciled done spec: $(cat "$d/gpass.log")"
  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-9999 > gunknown.log 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--gate must exit 2 for an unresolved id (got $ec)"
  # RED-proof mutation control: dropping one Evidence cell flips the exit to 1.
  sed -i.bak 's/| b2c3d4e  |/| —        |/' "$d/docs/specs/SPEC-1120-reconciled.md"
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1120 > gmut.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "dropping an Evidence cell must flip the gate to exit 1 (got $ec)"
  rm -rf "$d"
  log_pass "--gate exit 0 reconciled / exit 2 unknown / exit 1 after Evidence mutation"
}

test_spec0011_nearmiss_evidence_column() {  # TEST-004 / Spec-AC-03
  log_info "Test: 'Evidence (TEST)' near-miss column emits a distinct WARNING in docs-audit (TEST-004)..."
  local d; d="$(setup_iso_repo s11-nearmiss-ev)"
  cat > "$d/docs/specs/SPEC-1130-evcol.md" <<'MD'
---
id: SPEC-1130
type: spec
status: done
links:
  pr: []
---
# Done spec whose AC table cites evidence under an 'Evidence (TEST)' column

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence (TEST) | Review-By | Notes |
|------------|-------------|--------|-----------------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d         | TDD       | —     |
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-1130-evcol.md > nm.log 2>&1) || true
  extract_section_h3 "$d/nm.log" "### Near-miss AC tables" > "$d/nm-sec.txt" 2>/dev/null || true
  grep -qF "SPEC-1130" "$d/nm-sec.txt" \
    || log_fail "near-miss section must flag SPEC-1130 (Evidence (TEST) column): $(cat "$d/nm.log")"
  grep -qiF "Evidence (TEST)" "$d/nm-sec.txt" \
    || log_fail "near-miss warning must name the malformed 'Evidence (TEST)' column"
  rm -rf "$d"
  log_pass "Evidence (TEST) column raises a distinct near-miss warning (not a silent mis-report)"
}

test_spec0011_nearmiss_both_surfaces() {  # TEST-005 / Spec-AC-04
  log_info "Test: non-canonical heading / Review-By-like column near-miss in BOTH docs-audit + INDEX.violations; canonical warns in neither (TEST-005)..."
  local d; d="$(setup_iso_repo s11-nearmiss-both)"
  # Near-miss: AC-looking table under a non-canonical heading, with a 'Review By' column.
  # spec-close-ceremony-sweep hazard fix (fu-index-violations-mirrors-terminal-
  # docs): status is `implementing` here, deliberately NON-terminal — a
  # TERMINAL near-miss doc is now EXEMPT from the INDEX.violations.md mirror
  # (same partition as docs-audit.mjs's --strict promotion, Amendment 3); the
  # terminal-exemption side of that same behavior is its own dedicated arm,
  # test_idxviolations_terminal_exemption, immediately below.
  cat > "$d/docs/specs/SPEC-1140-noncanon.md" <<'MD'
---
id: SPEC-1140
type: spec
status: implementing
links:
  pr: []
---
# Open spec with an AC-looking table under a non-canonical heading

## Acceptance Criteria

| Spec-AC    | Description | Status | Evidence | Review By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  # Negative control: the exact canonical shape must warn in neither surface.
  cat > "$d/docs/specs/SPEC-1141-canonical.md" <<'MD'
---
id: SPEC-1141
type: spec
status: done
links:
  pr: []
---
# Done spec with the exact canonical AC table

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  # Surface 1: docs-audit.mjs
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs > nm.log 2>&1) || true
  extract_section_h3 "$d/nm.log" "### Near-miss AC tables" > "$d/nm-sec.txt" 2>/dev/null || true
  grep -qF "SPEC-1140" "$d/nm-sec.txt" \
    || log_fail "docs-audit near-miss section must flag SPEC-1140: $(cat "$d/nm.log")"
  if grep -qF "SPEC-1141" "$d/nm-sec.txt"; then
    log_fail "canonical SPEC-1141 must NOT be flagged as a near-miss (negative control)"
  fi
  # Surface 2: generate-docs-index.mjs -> docs/INDEX.violations.md
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) \
    || log_fail "generate-docs-index must exit 0 (degrade-and-report): $(cat "$d/gen.log")"
  assert_file "$d/docs/INDEX.violations.md"
  grep -qF "SPEC-1140" "$d/docs/INDEX.violations.md" \
    || log_fail "INDEX.violations.md must carry the near-miss warning for SPEC-1140"
  if grep -qF "SPEC-1141" "$d/docs/INDEX.violations.md"; then
    log_fail "canonical SPEC-1141 must NOT appear in INDEX.violations.md near-miss (negative control)"
  fi
  rm -rf "$d"
  log_pass "Near-miss surfaces in BOTH docs-audit and INDEX.violations; canonical shape in neither"
}

# spec-close-ceremony-sweep run-4-introduced hazard (fu-index-violations-
# mirrors-terminal-docs, no spec Test Plan row yet -- reported for an
# amendment): every generate-docs-index.mjs regeneration mirrored EVERY
# near-miss finding into the UNTRACKED docs/INDEX.violations.md, including
# findings on documents that are already TERMINAL (done/deferred/rejected/
# superseded/legacy/current) and can never newly reach that status with a
# broken table (docs-audit.mjs's own --strict gate already refuses that while
# the doc is open, Amendment 3). Since the pre-commit hook regenerates the
# index on every commit, this left an untracked file behind in every clone
# with at least one terminal near-miss doc -- the live corpus carries 8 of
# them (M9), so it fired on this repository's own commits. Fix mirrors
# Amendment 3's partition exactly: only a NON-terminal doc's near-miss is
# mirrored; a terminal doc's near-miss stays visible ONLY in docs-audit.mjs's
# own report (never lost, never mirrored).
test_idxviolations_terminal_exemption() {
  log_info "Test: a near-miss finding on a TERMINAL doc is never mirrored into docs/INDEX.violations.md; the identical shape on a NON-terminal doc still is, and both stay visible in docs-audit's own report..."
  local d; d="$(setup_iso_repo idxviol-terminal-exemption)"
  # Same near-miss shape (AC-looking table under a non-canonical heading) on
  # two docs that differ ONLY in frontmatter status.
  cat > "$d/docs/specs/SPEC-1160-open.md" <<'MD'
---
id: SPEC-1160
type: spec
status: implementing
links:
  pr: []
---
# Open spec with an AC-looking table under a non-canonical heading

## Acceptance Criteria

| Spec-AC    | Description | Status | Evidence | Review By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  cat > "$d/docs/specs/SPEC-1161-done.md" <<'MD'
---
id: SPEC-1161
type: spec
status: done
links:
  pr: []
---
# Done spec with the IDENTICAL near-miss table shape

## Acceptance Criteria

| Spec-AC    | Description | Status | Evidence | Review By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD

  # Surface 1: docs-audit.mjs lists BOTH regardless of terminal status.
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs > nm.log 2>&1) || true
  extract_section_h3 "$d/nm.log" "### Near-miss AC tables" > "$d/nm-sec.txt" 2>/dev/null || true
  grep -qF "SPEC-1160" "$d/nm-sec.txt" \
    || log_fail "TEST-575: docs-audit near-miss section must flag the open doc SPEC-1160: $(cat "$d/nm.log")"
  grep -qF "SPEC-1161" "$d/nm-sec.txt" \
    || log_fail "TEST-575: docs-audit near-miss section must ALSO flag the terminal doc SPEC-1161 (never lost, just not mirrored): $(cat "$d/nm.log")"

  # Surface 2: generate-docs-index.mjs -> docs/INDEX.violations.md mirrors
  # ONLY the non-terminal doc's finding.
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) \
    || log_fail "TEST-575: generate-docs-index must exit 0 (degrade-and-report): $(cat "$d/gen.log")"
  assert_file "$d/docs/INDEX.violations.md"
  grep -qF "SPEC-1160" "$d/docs/INDEX.violations.md" \
    || log_fail "TEST-575: INDEX.violations.md must still mirror the OPEN doc's near-miss (SPEC-1160)"
  if grep -qF "SPEC-1161" "$d/docs/INDEX.violations.md"; then
    log_fail "TEST-575: INDEX.violations.md must NOT mirror a TERMINAL doc's near-miss (SPEC-1161, status done)"
  fi

  # Second fixture: an ALL-terminal near-miss corpus must leave NO untracked
  # companion file at all -- the exact "untracked file reaches a committed
  # page" shape this sweep exists to remove.
  rm -f "$d/docs/specs/SPEC-1160-open.md" "$d/docs/INDEX.violations.md"
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > gen2.log 2>&1) \
    || log_fail "TEST-575: generate-docs-index must exit 0 on an all-terminal near-miss corpus: $(cat "$d/gen2.log")"
  if [[ -f "$d/docs/INDEX.violations.md" ]]; then
    log_fail "TEST-575: an all-terminal near-miss corpus must leave NO docs/INDEX.violations.md at all, found: $(cat "$d/docs/INDEX.violations.md")"
  fi

  rm -rf "$d"
  log_pass "A terminal doc's near-miss stays in docs-audit's report only; an all-terminal corpus leaves no untracked INDEX.violations.md"
}

test_spec0011_review_claim_unbacked() {  # TEST-006 / Spec-AC-05
  log_info "Test: Review-By code-review with no event/artifact -> verdict review-claim-unbacked (TEST-006)..."
  local d; d="$(setup_iso_repo s11-g3-unbacked)"
  cat > "$d/docs/specs/SPEC-1150-claim.md" <<'MD'
---
id: SPEC-1150
type: spec
status: done
links:
  pr: []
---
# Done spec asserting code-review with no backing

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By   | Notes |
|------------|-------------|--------|----------|-------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | code-review | —     |
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-1150-claim.md > g3.log 2>&1) || true
  grep -qF "review-claim-unbacked" "$d/g3.log" \
    || log_fail "unbacked code-review claim must yield review-claim-unbacked: $(cat "$d/g3.log")"
  grep -F "SPEC-1150" "$d/g3.log" | qgrep -qF "review-claim-unbacked" \
    || log_fail "review-claim-unbacked verdict must name SPEC-1150"
  rm -rf "$d"
  log_pass "Unbacked code-review Review-By claim flagged review-claim-unbacked"
}

test_spec0011_review_claim_backed() {  # TEST-007 / Spec-AC-06
  log_info "Test: a corroborating code_review_completed event clears review-claim-unbacked (positive control, TEST-007)..."
  local d; d="$(setup_iso_repo s11-g3-backed)"
  cat > "$d/docs/specs/SPEC-1150-claim.md" <<'MD'
---
id: SPEC-1150
type: spec
status: done
links:
  pr: []
---
# Done spec asserting code-review

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By   | Notes |
|------------|-------------|--------|----------|-------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | code-review | —     |
MD
  # Before backing: flagged (proves the check is a real cross-check, not accept-all).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-1150-claim.md > before.log 2>&1) || true
  grep -qF "review-claim-unbacked" "$d/before.log" \
    || log_fail "pre-backing run must flag review-claim-unbacked (cross-check must be genuine)"
  # Produce a real corroborating event via append-event (crosses SEAM-2).
  (cd "$d" && node .aai/scripts/append-event.mjs --event code_review_completed --ref SPEC-1150 --verdict pass > /dev/null) \
    || log_fail "append-event code_review_completed must succeed"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-1150-claim.md > after.log 2>&1) || true
  if grep -qF "review-claim-unbacked" "$d/after.log"; then
    log_fail "a backed claim (code_review_completed event) must clear review-claim-unbacked"
  fi
  rm -rf "$d"
  log_pass "Backed code-review claim clears review-claim-unbacked (real event producer -> real audit consumer)"
}

test_spec0011_event_types() {  # TEST-008 / Spec-AC-07
  log_info "Test: append-event accepts work_item_closed + code_review_completed; bogus exits 2 (TEST-008)..."
  local d; d="$(setup_iso_repo s11-events)"
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed --ref SPEC-1160 --validation pass --code-review pass > /dev/null) \
    || log_fail "append-event work_item_closed must exit 0"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"event":"work_item_closed"' \
    || log_fail "work_item_closed must be appended as a JSONL event"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"code_review":"pass"' \
    || log_fail "work_item_closed payload must carry code_review"
  (cd "$d" && node .aai/scripts/append-event.mjs --event code_review_completed --ref SPEC-1160 --verdict pass > /dev/null) \
    || log_fail "append-event code_review_completed must exit 0"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"event":"code_review_completed"' \
    || log_fail "code_review_completed must be appended as a JSONL event"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"verdict":"pass"' \
    || log_fail "code_review_completed payload must carry verdict"
  local ec=0
  (cd "$d" && node .aai/scripts/append-event.mjs --event bogus --ref SPEC-1160 > /dev/null 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "an unknown event type must exit 2 (got $ec)"
  rm -rf "$d"
  log_pass "work_item_closed + code_review_completed accepted; unknown event exits 2"
}

test_spec0011_missing_close_telemetry() {  # TEST-009 / Spec-AC-07
  log_info "Test: done spec with no work_item_closed event -> missing-close-telemetry (report-only), clears when present; sibling id no cross-match (TEST-009)..."
  local d; d="$(setup_iso_repo s11-close-telem)"
  cat > "$d/docs/specs/SPEC-1170-done.md" <<'MD'
---
id: SPEC-1170
type: spec
status: done
links:
  pr: []
---
# Done spec awaiting close telemetry

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  # (a) report-only: --check --strict still exits 0 while the signal is present.
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --path docs/specs/SPEC-1170-done.md > t1.log 2>&1) \
    || log_fail "missing-close-telemetry must be report-only (--check --strict exit 0)"
  grep -qF "missing-close-telemetry" "$d/t1.log" \
    || log_fail "a done spec with no work_item_closed event must be reported missing-close-telemetry"
  grep -F "SPEC-1170" "$d/t1.log" | qgrep -qF "missing-close-telemetry" \
    || log_fail "missing-close-telemetry must name SPEC-1170"
  # (b) sibling id must NOT satisfy the parent.
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed --ref SPEC-11700 --validation pass --code-review pass > /dev/null)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-1170-done.md > t2.log 2>&1) || true
  grep -qF "missing-close-telemetry" "$d/t2.log" \
    || log_fail "a sibling-id (SPEC-11700) close event must NOT satisfy SPEC-1170"
  # (c) clears once the real event references the id.
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed --ref SPEC-1170 --validation pass --code-review pass > /dev/null)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-1170-done.md > t3.log 2>&1) || true
  if grep -qF "missing-close-telemetry" "$d/t3.log"; then
    log_fail "missing-close-telemetry must clear once a work_item_closed event references SPEC-1170"
  fi
  rm -rf "$d"
  log_pass "missing-close-telemetry is report-only, sibling-bounded, and clears on the real event"
}

test_spec0011_closeout_prompts_wired() {  # TEST-010 / Spec-AC-08
  log_info "Test: VALIDATION step 8b + METRICS_FLUSH + SKILL_WRAP_UP wire --gate + work_item_closed + enforce/report-only (TEST-010)..."
  local val="$PROJECT_ROOT/.aai/VALIDATION.prompt.md"
  local flush="$PROJECT_ROOT/.aai/METRICS_FLUSH.prompt.md"
  local wrap="$PROJECT_ROOT/.aai/SKILL_WRAP_UP.prompt.md"
  assert_file "$val"; assert_file "$flush"; assert_file "$wrap"
  # VALIDATION step 8b: runs the gate before the done-flip, emits work_item_closed,
  # and branches on enforce vs report-only.
  assert_contains "$val" "docs-audit.mjs --gate"
  assert_contains "$val" "work_item_closed"
  grep -qF "enforce" "$val" || log_fail "VALIDATION must reference the enforce branch"
  grep -qF "report-only" "$val" || log_fail "VALIDATION must reference the report-only branch"
  # METRICS_FLUSH (SPEC-0054/CHANGE-0038 — flush no longer owns the close
  # lifecycle): must NOT claim it emits work_item_closed/doc_lifecycle, and
  # must point at close-work-item.mjs as the single source of truth instead.
  grep -qF "work_item_closed" "$flush" \
    && log_fail "METRICS_FLUSH.prompt.md must not claim it emits work_item_closed — close-work-item.mjs owns the close lifecycle (SPEC-0054): $(grep -n work_item_closed "$flush")"
  grep -qF "doc_lifecycle" "$flush" \
    && log_fail "METRICS_FLUSH.prompt.md must not claim it emits doc_lifecycle — close-work-item.mjs owns the close lifecycle (SPEC-0054): $(grep -n doc_lifecycle "$flush")"
  assert_contains "$flush" "close-work-item.mjs"
  # SKILL_WRAP_UP: closeout step runs the gate.
  assert_contains "$wrap" "docs-audit.mjs --gate"
  log_pass "Closeout prompts wire --gate + enforce/report-only branch; METRICS_FLUSH no longer claims the close-event emission (SPEC-0054)"
}

test_spec0011_config_close_gate() {  # TEST-011 / Spec-AC-09
  log_info "Test: loadConfig exposes close_gate default report-only; enforce/report-only parsed (TEST-011)..."
  local d; d="$(setup_iso_repo s11-config)"
  cat > "$d/cfg.mjs" <<'EOF'
import { loadConfig } from './.aai/scripts/lib/docs-audit-core.mjs';
import fs from 'node:fs';
import assert from 'node:assert';
const P = 'docs/ai/docs-audit.yaml';
// (a) config present WITHOUT close_gate -> default report-only.
fs.writeFileSync(P, 'legacy_until_date: 2026-06-01\nstale_after_days: 90\n');
assert.strictEqual(loadConfig(process.cwd()).close_gate, 'report-only', 'default must be report-only');
// (b) explicit enforce.
fs.writeFileSync(P, 'legacy_until_date: 2026-06-01\nclose_gate: enforce\n');
assert.strictEqual(loadConfig(process.cwd()).close_gate, 'enforce', 'enforce must be parsed');
// (c) explicit report-only.
fs.writeFileSync(P, 'close_gate: report-only\n');
assert.strictEqual(loadConfig(process.cwd()).close_gate, 'report-only', 'report-only must be parsed');
console.log('ok');
EOF
  (cd "$d" && node cfg.mjs) > "$d/cfg.log" 2>&1 \
    || log_fail "loadConfig close_gate handling incorrect: $(cat "$d/cfg.log")"
  rm -rf "$d"
  log_pass "loadConfig exposes close_gate (default report-only; enforce/report-only parsed)"
}

test_spec0011_hook_close_gate() {  # TEST-012 / Spec-AC-10
  log_info "Test: pre-commit hook aborts an unreconciled done-flip under enforce, warns under report-only, clean when reconciled (TEST-012)..."
  local d; d="$(setup_spec0011_hook_repo gate)"
  # Baseline: three specs committed as 'implementing' with an incomplete AC table.
  for n in 1180 1181 1182; do
    cat > "$d/docs/specs/SPEC-${n}-flip.md" <<MD
---
id: SPEC-${n}
type: spec
status: implementing
links:
  pr: []
---
# Flip candidate ${n}

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | implementing | —        | —         | —     |
MD
  done
  (cd "$d" && git add docs/specs && git commit -qm "docs: baseline implementing specs" >/dev/null) \
    || log_fail "baseline commit failed"

  # (a) report-only default: an unreconciled done-flip WARNS but commits.
  printf 'close_gate: report-only\n' > "$d/docs/ai/docs-audit.yaml"
  sed -i.bak 's/^status: implementing/status: done/' "$d/docs/specs/SPEC-1180-flip.md" && rm -f "$d/docs/specs/SPEC-1180-flip.md.bak"
  (cd "$d" && git add docs/specs/SPEC-1180-flip.md docs/ai/docs-audit.yaml)
  local ec=0
  (cd "$d" && git commit -qm "docs: flip SPEC-1180 to done (report-only)" > report.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "report-only default must let the unreconciled done-flip commit (got $ec): $(cat "$d/report.out")"
  grep -qiF "close-gate" "$d/report.out" || log_fail "report-only path must print a close-gate warning"

  # (b) enforce: an unreconciled done-flip ABORTS with reasons.
  printf 'close_gate: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  sed -i.bak 's/^status: implementing/status: done/' "$d/docs/specs/SPEC-1181-flip.md" && rm -f "$d/docs/specs/SPEC-1181-flip.md.bak"
  (cd "$d" && git add docs/specs/SPEC-1181-flip.md docs/ai/docs-audit.yaml)
  ec=0
  (cd "$d" && git commit -qm "docs: flip SPEC-1181 to done (enforce)" > enforce.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "enforce must ABORT an unreconciled done-flip commit"
  grep -qF "SPEC-1181" "$d/enforce.out" || log_fail "enforce abort must name the failing spec SPEC-1181"
  # the failing spec must NOT have been committed
  if (cd "$d" && git cat-file -e "HEAD:docs/specs/SPEC-1181-flip.md" 2>/dev/null) && \
     (cd "$d" && git show HEAD:docs/specs/SPEC-1181-flip.md | qgrep -qF 'status: done'); then
    log_fail "the aborted done-flip must not have been committed"
  fi
  # Unstage/revert the aborted flip so its staged 'status: done' does not pollute
  # the next commit (a failed commit leaves the index staged). Working-tree
  # docs-audit.yaml stays 'enforce' for sub-case (c).
  (cd "$d" && git reset -q && git checkout -q -- docs/specs/SPEC-1181-flip.md)

  # (c) reconciled done-flip under enforce commits clean.
  cat > "$d/docs/specs/SPEC-1182-flip.md" <<'MD'
---
id: SPEC-1182
type: spec
status: done
links:
  pr: []
---
# Flip candidate 1182 (reconciled)

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  (cd "$d" && git add docs/specs/SPEC-1182-flip.md)
  ec=0
  (cd "$d" && git commit -qm "docs: flip SPEC-1182 to done (reconciled, enforce)" > clean.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "a reconciled done-flip must commit clean under enforce (got $ec): $(cat "$d/clean.out")"
  rm -rf "$d"
  log_pass "Hook: enforce aborts unreconciled done-flip, report-only warns, reconciled commits clean"
}

test_spec0011_hook_parity_grep() {  # TEST-013 / Spec-AC-10
  # TEST-013 re-homed (pre-commit-installer-on-node): the installers' hook bodies come from one template and the
  # Node module is the installer that reads it (the .sh is a launcher, the .ps1 follows in the next ride).
  log_info "Test: the installer writes the close-gate block from the ONE pre-commit index template (TEST-013)..."
  local mjs="$PROJECT_ROOT/.aai/scripts/install-pre-commit-hook.mjs"
  local tpl="$PROJECT_ROOT/.aai/templates/git-hooks/pre-commit-index.sh"
  assert_file "$mjs"; assert_file "$tpl"
  # Parity is structural since spec-git-hook-bodies-single-source: the block lives once, in
  # the template, and the installer names that template instead of embedding a copy.
  grep -qF "AAI:INDEX-AUTOGEN" "$tpl" || log_fail "$tpl must keep the AAI:INDEX-AUTOGEN marker"
  grep -qF "docs-audit.mjs --gate" "$tpl" || log_fail "$tpl must embed the --gate call"
  grep -qF "close_gate" "$tpl" || log_fail "$tpl must read the close_gate config"
  grep -qF "enforce" "$tpl" || log_fail "$tpl must branch on enforce"
  grep -qF "report-only" "$tpl" || log_fail "$tpl must branch on report-only"
  grep -qF "pre-commit-index.sh" "$mjs" || log_fail "$mjs must read the pre-commit index template"
  log_pass "The installer module writes the close-gate block from one template"
}

test_spec0011_read_only() {  # TEST-014 / Spec-AC-11
  log_info "Test: --gate + G3/G4 audit mutate NO fixture doc (RFC-0002 read-only invariant) (TEST-014)..."
  local d; d="$(setup_iso_repo s11-readonly)"
  cat > "$d/docs/specs/SPEC-1190-nearmiss.md" <<'MD'
---
id: SPEC-1190
type: spec
status: done
links:
  pr: []
---
# Near-miss + code-review claim fixture

## Acceptance Criteria

| Spec-AC    | Description | Status | Evidence | Review By   | Notes |
|------------|-------------|--------|----------|-------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | code-review | —     |
MD
  cat > "$d/docs/specs/SPEC-1191-done.md" <<'MD'
---
id: SPEC-1191
type: spec
status: done
links:
  pr: []
---
# Reconciled done spec

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  local before after
  before="$(cd "$d" && find docs/specs -type f -name '*.md' | sort | xargs shasum | shasum)"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs > ro-audit.log 2>&1) || true
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1191 > ro-gate.log 2>&1) || true
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1190 > ro-gate2.log 2>&1) || true
  after="$(cd "$d" && find docs/specs -type f -name '*.md' | sort | xargs shasum | shasum)"
  [[ "$before" == "$after" ]] || log_fail "the audit/gate paths must not modify any doc file"
  rm -rf "$d"
  log_pass "--gate and the G3/G4 audit are read-only over the fixture docs"
}

test_spec0011_gate_honors_config_review_by_methods() {  # TEST-016 / Spec-AC-01 (BP-001 remediation)
  log_info "Test: --gate threads config.review_by_methods into parseReviewBy, so a configured combo token passes (TEST-016)..."
  local d; d="$(setup_iso_repo s11-gate-cfgmethods)"
  # A fully-reconciled done spec whose only Review-By token ('sast:<date>') is a
  # combo that is INVALID under the built-in method whitelist and ONLY valid when
  # the project configures review_by_methods. Pre-fix gateDoc dropped the
  # extraMethods argument, so this token classified as invalid -> FALSE gate FAIL.
  cat > "$d/docs/specs/SPEC-1200-cfgmethod.md" <<'MD'
---
id: SPEC-1200
type: spec
status: done
links:
  pr: []
---
# Done spec whose Review-By relies on a configured method

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By     | Notes |
|------------|-------------|--------|----------|---------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | sast:2026-05-01 | —   |
MD
  # (a) WITH the configured method: gate must ACCEPT (exit 0). This is the
  #     assertion that FAILS against pre-fix code (extraMethods ignored -> exit 1)
  #     and PASSES post-fix.
  printf 'review_by_methods: [sast]\nclose_gate: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1200 > gcfg.log 2>&1) \
    || log_fail "--gate must exit 0 when config.review_by_methods makes the token valid (BP-001): $(cat "$d/gcfg.log")"
  # (b) Control — WITHOUT the configured method the very same token is genuinely
  #     schema-invalid, so the gate must FAIL (exit 1) naming the AC and Review-By.
  #     Proves the token's validity is contingent on the configured method (i.e.
  #     this is exactly the case BP-001 would have mis-gated).
  printf 'close_gate: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1200 > gnocfg.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "without review_by_methods the combo token must fail the gate (got $ec): $(cat "$d/gnocfg.log")"
  grep -qF "Spec-AC-01" "$d/gnocfg.log" || log_fail "gate reason must name the offending Spec-AC-01"
  grep -qiF "review-by" "$d/gnocfg.log" || log_fail "gate reason must mention Review-By"
  rm -rf "$d"
  log_pass "--gate honors config.review_by_methods (configured combo passes; unconfigured fails)"
}

test_spec0011_hook_gates_staged_not_worktree() {  # TEST-017 / Spec-AC-10 (F2 remediation)
  log_info "Test: hook gates the STAGED blob, not the worktree — staged-unreconciled done aborts under enforce even when the worktree adds Evidence (TEST-017)..."
  local d; d="$(setup_spec0011_hook_repo stagedgate)"
  # Baseline: an 'implementing' spec whose AC table has a done row with EMPTY evidence.
  cat > "$d/docs/specs/SPEC-1210-flip.md" <<'MD'
---
id: SPEC-1210
type: spec
status: implementing
links:
  pr: []
---
# Flip candidate 1210

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | —        | TDD       | —     |
MD
  (cd "$d" && git add docs/specs && git commit -qm "docs: baseline implementing spec" >/dev/null) \
    || log_fail "baseline commit failed"

  printf 'close_gate: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  # STAGE an unreconciled done-flip: status done but the done row's Evidence is still empty.
  cat > "$d/docs/specs/SPEC-1210-flip.md" <<'MD'
---
id: SPEC-1210
type: spec
status: done
links:
  pr: []
---
# Flip candidate 1210

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | —        | TDD       | —     |
MD
  (cd "$d" && git add docs/specs/SPEC-1210-flip.md docs/ai/docs-audit.yaml)
  # Now the WORKTREE reconciles the row (adds Evidence) but is LEFT UNSTAGED, so the
  # worktree passes the gate while the STAGED content is still unreconciled. Pre-fix
  # the hook gated the worktree and let this through; post-fix it gates the staged blob.
  cat > "$d/docs/specs/SPEC-1210-flip.md" <<'MD'
---
id: SPEC-1210
type: spec
status: done
links:
  pr: []
---
# Flip candidate 1210

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
MD
  local ec=0
  (cd "$d" && git commit -qm "docs: flip SPEC-1210 to done (staged unreconciled)" > staged.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "enforce must ABORT: the STAGED content is unreconciled even though the worktree has Evidence (got $ec): $(cat "$d/staged.out")"
  grep -qF "SPEC-1210" "$d/staged.out" || log_fail "abort must name the failing spec SPEC-1210"
  grep -qiF "evidence" "$d/staged.out" || log_fail "abort reason must name the empty-evidence row (staged content)"
  # the failing spec must NOT have been committed
  if (cd "$d" && git cat-file -e "HEAD:docs/specs/SPEC-1210-flip.md" 2>/dev/null) && \
     (cd "$d" && git show HEAD:docs/specs/SPEC-1210-flip.md | qgrep -qF 'status: done'); then
    log_fail "the aborted staged-unreconciled done-flip must not have been committed"
  fi
  rm -rf "$d"
  log_pass "Hook gates the STAGED blob, not the worktree (staged-unreconciled done aborts under enforce)"
}

test_spec0011_work_item_closed_requires_fields() {  # TEST-018 / Spec-AC-07 (F3 remediation)
  log_info "Test: work_item_closed requires BOTH --validation and --code-review (empty payload rejected) (TEST-018)..."
  local d; d="$(setup_iso_repo s11-witclose-fields)"
  local ec=0
  # (a) neither field -> exit 2
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed --ref SPEC-1220 > /dev/null 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "work_item_closed with no validation/code-review must exit 2 (got $ec)"
  # (b) only --validation -> exit 2
  ec=0
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed --ref SPEC-1220 --validation pass > /dev/null 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "work_item_closed with only --validation must exit 2 (got $ec)"
  # (c) only --code-review -> exit 2
  ec=0
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed --ref SPEC-1220 --code-review pass > /dev/null 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "work_item_closed with only --code-review must exit 2 (got $ec)"
  # no event may have been appended by the rejected calls
  if [[ -f "$d/docs/ai/EVENTS.jsonl" ]] && grep -qF 'work_item_closed' "$d/docs/ai/EVENTS.jsonl"; then
    log_fail "a rejected work_item_closed must not append an event"
  fi
  # (d) both fields -> exit 0 and a well-formed event is appended
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed --ref SPEC-1220 --validation pass --code-review pass > /dev/null) \
    || log_fail "work_item_closed with both fields must exit 0"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"event":"work_item_closed"' \
    || log_fail "a valid work_item_closed must append a JSONL event"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"validation":"pass"' \
    || log_fail "the valid event payload must carry validation"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"code_review":"pass"' \
    || log_fail "the valid event payload must carry code_review"
  rm -rf "$d"
  log_pass "work_item_closed rejects an empty/partial payload (exit 2); a complete payload exits 0"
}

test_spec0011_review_artifact_boundary() {  # TEST-019 / Spec-AC-06 (F4 remediation)
  log_info "Test: a review artifact named for SPEC-0011 must NOT corroborate a claim for SPEC-001 (substring boundary) (TEST-019)..."
  local d; d="$(setup_iso_repo s11-artifact-boundary)"
  mkdir -p "$d/docs/ai/reviews"
  # Only a longer-sibling artifact exists; it must NOT clear the shorter id's claim.
  : > "$d/docs/ai/reviews/review-SPEC-0011-foo.md"
  cat > "$d/docs/specs/SPEC-001-claim.md" <<'MD'
---
id: SPEC-001
type: spec
status: done
links:
  pr: []
---
# Done spec asserting code-review (shorter id)

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By   | Notes |
|------------|-------------|--------|----------|-------------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | code-review | —     |
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-001-claim.md > before.log 2>&1) || true
  grep -F "SPEC-001" "$d/before.log" | qgrep -qF "review-claim-unbacked" \
    || log_fail "a SPEC-0011 artifact must NOT corroborate SPEC-001 (substring false-match): $(cat "$d/before.log")"
  # Positive control: the exact-id artifact DOES corroborate and clears the verdict.
  : > "$d/docs/ai/reviews/review-SPEC-001-bar.md"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --path docs/specs/SPEC-001-claim.md > after.log 2>&1) || true
  if grep -qF "review-claim-unbacked" "$d/after.log"; then
    log_fail "an exact-id (SPEC-001) artifact must clear review-claim-unbacked"
  fi
  rm -rf "$d"
  log_pass "review artifact match is boundary-aware (SPEC-0011 does not corroborate SPEC-001; exact id does)"
}

test_spec0011_regression() {  # TEST-015 / Spec-AC-12
  log_info "Test: real-repo docs-audit CLEAN, INDEX idempotent (TEST-015)..."
  live_audit "$TEST_DIR/s11-audit.log" --check --strict --no-event \
    || log_fail "real-repo docs-audit --check --strict must exit 0: $(tail -5 "$TEST_DIR/s11-audit.log")"
  # SPEC-0057: see test_spec0006_no_regression_real_repo's comment — the
  # real-repo Verdict line now correctly reads NEEDS-TRIAGE (3 pre-existing,
  # tracked, verdict-only duplicate-doc-id collisions); assert the hard-gate
  # signal this stanza actually guards instead.
  assert_contains "$TEST_DIR/s11-audit.log" "Orphans (need triage): 0"
  # spec-close-ceremony-sweep Spec-AC-11 (D7 as amended): --strict now
  # promotes the near-miss AC-table shape check ONLY for a NON-terminal
  # document; the M9 live-corpus yield (8 documents) is all `status: done`
  # (terminal), so --strict still exits 0 and CHECK FAILED still never
  # appears here -- the assertion above stands unchanged. The near-miss
  # section itself is report-only and unconditional, so it STILL lists the 8
  # documents regardless of --strict; that is no longer this stanza's
  # concern (test_537_shape_check_live_yield owns the exact count and the
  # terminal/non-terminal --strict split).
  assert_not_contains "$TEST_DIR/s11-audit.log" "CHECK FAILED"
  # INDEX idempotent (the shared pair restores the real committed index itself).
  # The pair is generated and the real index restored by live_index_pair, once
  # per run, BEFORE any assertion below reads a snapshot.
  live_index_pair
  live_pair_require_ok "real-repo index gen"
  grep -v '^Generated:' "$LIVE_PAIR_DIR/run1.INDEX.md" > "$TEST_DIR/s11-idx1.snap"
  grep -v '^Generated:' "$LIVE_PAIR_DIR/run2.INDEX.md" > "$TEST_DIR/s11-idx2.snap"
  diff -q "$TEST_DIR/s11-idx1.snap" "$TEST_DIR/s11-idx2.snap" >/dev/null \
    || log_fail "real-repo INDEX must be idempotent modulo the Generated line"
  log_pass "Real-repo audit CLEAN, INDEX idempotent"
}

# --- spec-close-ceremony-sweep Spec-AC-11/12 (TEST-536..538) -----------------
# Amendment (owner correction): --strict promotes the two new near-miss
# kinds (column-set, status-vocabulary) ONLY for a NON-terminal document
# (TERMINAL_DOC_STATUS: done/deferred/rejected/superseded/legacy/current).
# A terminal doc's finding stays report-only even under --strict, still
# listed unconditionally. This keeps every PRE-EXISTING `--check --strict`
# seam over the live corpus CLEAN (M9's 8 documents are all `status: done`)
# instead of weakening those sixteen seams to make room for one new check.

# Self-sufficient: works whether or not the shared setup_fixture ran first
# (single-test sourced RED/GREEN evidence capture never runs it).
setup_near_miss_fixture() {
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  local d="$TEST_DIR/iso-nearmiss-$1"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/issues" "$d/docs/specs" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  # column-set shape (issue 370 / M9), NON-terminal (status: implementing):
  # id column reads "AC", not "Spec-AC", under a non-canonical "## Acceptance
  # Criteria" heading — neither parseAcTable nor parseLeanAcTable recognizes
  # it, and the doc is still OPEN.
  cat > "$d/docs/issues/ISSUE-9001-colset-open.md" <<'MD'
---
id: ISSUE-9001
type: issue
status: implementing
links:
  pr: []
---
# Column-set fixture, open (issue 370 shape)

## Acceptance Criteria

| AC | Requirement | Status |
|----|-------------|--------|
| AC-001 | first table entry | planned |
| AC-002 | second table entry | planned |
MD
  # The IDENTICAL shape, but TERMINAL (status: done). `type: issue` (not
  # `spec`) so the unrelated lean-ceremony done-doc branch never applies, and
  # the bare "AC" id column keeps ac.hasGate false so the unrelated
  # nonTerminal-AC-row false-done heuristic never applies either — the ONLY
  # thing this pair differs on is frontmatter status.
  cat > "$d/docs/issues/ISSUE-9003-colset-done.md" <<'MD'
---
id: ISSUE-9003
type: issue
status: done
links:
  pr: []
---
# Column-set fixture, done (issue 370 shape)

## Acceptance Criteria

| AC | Requirement | Status |
|----|-------------|--------|
| AC-001 | first table entry | planned |
| AC-002 | second table entry | planned |
MD
  # status-vocabulary shape: a genuine canonical Spec-AC table (id column
  # correct, Review-By/Evidence present) whose Status word is out of
  # vocabulary, on an OPEN doc.
  cat > "$d/docs/specs/SPEC-DRAFT-statusvocab.md" <<'MD'
---
id: spec-9002-statusvocab
type: spec
number: null
status: implementing
links:
  pr: []
---
# Status-vocabulary fixture

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | green  | a1b2c3d  | —         | —     |
MD
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test" \
    && git add -A && git commit -qm "chore: seed near-miss fixtures")
  printf '%s' "$d"
}

test_536_unparseable_ac_table_shape() {  # TEST-536 / Spec-AC-11
  log_info "Test: the issue-370 column-set shape hard-fails --check --strict on a NON-terminal doc and passes without --strict; the SAME shape on a done doc is listed but --check --strict exits 0; an out-of-vocabulary status word reports status-vocabulary (TEST-536)..."
  local d rc out
  d="$(setup_near_miss_fixture t536)"

  # Report-only by default: EVERY near-miss doc is named, terminal or not.
  rc=0
  out="$(cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-536: --check without --strict must exit 0 (got $rc): $(printf '%s' "$out" | tail -20)"
  printf '%s' "$out" > "$d/plain.log"
  grep -qF "column-set" "$d/plain.log" || log_fail "TEST-536: column-set kind must be reported: $(payload_preview "$out")"
  grep -qF "ISSUE-9001" "$d/plain.log" || log_fail "TEST-536: the OPEN column-set doc must be named: $(payload_preview "$out")"
  grep -qF "ISSUE-9003" "$d/plain.log" || log_fail "TEST-536: the DONE column-set doc must ALSO be named (report-only is unconditional): $(payload_preview "$out")"
  grep -qF "status-vocabulary" "$d/plain.log" || log_fail "TEST-536: status-vocabulary kind must be reported: $(payload_preview "$out")"
  grep -qF "spec-9002-statusvocab" "$d/plain.log" || log_fail "TEST-536: status-vocabulary finding must name spec-9002-statusvocab: $(payload_preview "$out")"

  # Drop the status-vocabulary doc before the strict-mode arms below: an
  # out-of-vocabulary Status word on a CANONICAL (Spec-AC-headed) table also
  # trips the PRE-EXISTING, independent "unknown AC status" schema violation
  # (docs-audit-core.mjs `violations.push`, unrelated to near-miss and never
  # exempt by terminal status) -- leaving it in would confound arms 1/2,
  # which exist to isolate the near-miss terminal-exemption specifically.
  rm -f "$d/docs/specs/SPEC-DRAFT-statusvocab.md"
  (cd "$d" && git add -A && git commit -qm "chore: drop the status-vocabulary doc before the strict-mode arms" >/dev/null)

  # Arm 1 — NON-terminal column-set doc present: --strict hard-fails.
  rc=0
  out="$(cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event 2>&1)" || rc=$?
  [[ "$rc" -ne 0 ]] || log_fail "TEST-536 arm 1: --check --strict must exit non-zero while the OPEN doc's near-miss is present: $(payload_preview "$out")"
  grep -qF "CHECK FAILED" <<<"$out" || log_fail "TEST-536 arm 1: --strict output must carry CHECK FAILED: $(payload_preview "$out")"
  grep -qF "near-miss" <<<"$out" || log_fail "TEST-536 arm 1: CHECK FAILED must name near-miss: $(payload_preview "$out")"
  grep -qF "0 schema violation(s)" <<<"$out" || log_fail "TEST-536 arm 1: the failure must be near-miss-driven, not an unrelated schema violation: $(payload_preview "$out")"

  # Arm 2 — drop the OPEN column-set doc too; only the DONE doc's IDENTICAL
  # shape remains. --strict must now exit 0 (terminal exemption: the table
  # only gates open work, so a done doc cannot newly reach done with a
  # broken one).
  rm -f "$d/docs/issues/ISSUE-9001-colset-open.md"
  (cd "$d" && git add -A && git commit -qm "chore: drop the open column-set doc" >/dev/null)
  rc=0
  out="$(cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] \
    || log_fail "TEST-536 arm 2: --check --strict must exit 0 once only the DONE doc's near-miss remains (terminal exemption), got $rc: $(payload_preview "$out")"
  grep -qF "CHECK FAILED" <<<"$out" \
    && log_fail "TEST-536 arm 2: a done doc's near-miss must never print CHECK FAILED: $(payload_preview "$out")"
  grep -qF "column-set" <<<"$out" \
    || log_fail "TEST-536 arm 2: the done doc's column-set finding must still be listed (report-only, unconditional): $(payload_preview "$out")"

  rm -rf "$d"
  log_pass "TEST-536 near-miss kinds are always report-only-listed; --strict hard-fails a NON-terminal doc and stays CLEAN for a done doc with the identical shape"
}

test_537_shape_check_live_yield() {  # TEST-537 / Spec-AC-11
  log_info "Test: over the live corpus the near-miss column-set kind names exactly the 8 M9 documents (all status: done), the status-vocabulary arm is empty, --check exits 0 without --strict, and --check --strict ALSO stays CLEAN (every M9 doc is terminal) (TEST-537)..."
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  local rc=0 out
  live_audit "$TEST_DIR/s537-plain.log" --check --no-event || rc=$?
  out="$(cat "$TEST_DIR/s537-plain.log")"
  [[ "$rc" -eq 0 ]] || log_fail "TEST-537: live corpus --check without --strict must exit 0 (got $rc): $(printf '%s' "$out" | tail -20)"
  extract_section_h3 "$TEST_DIR/s537-plain.log" "### Near-miss AC tables" > "$TEST_DIR/s537-nm.txt" 2>/dev/null || true
  local nm_docs
  nm_docs="$(/usr/bin/grep -c '| column-set |' "$TEST_DIR/s537-nm.txt" 2>/dev/null || true)"
  [[ "${nm_docs:-0}" -eq 8 ]] \
    || log_fail "TEST-537: live corpus near-miss column-set kind must name exactly 8 documents (M9), got ${nm_docs:-0}: $(cat "$TEST_DIR/s537-nm.txt")"
  if /usr/bin/grep -qF '| status-vocabulary |' "$TEST_DIR/s537-nm.txt"; then
    log_fail "TEST-537: live corpus status-vocabulary arm must be empty (M9): $(cat "$TEST_DIR/s537-nm.txt")"
  fi
  # spec-close-ceremony-sweep Spec-AC-11 (amended D7): all 8 M9 documents are
  # status: done (terminal) — --strict must stay CLEAN, so this pre-existing
  # seam (and the other ~15 like it across the suite corpus) keeps its teeth.
  rc=0
  live_audit "$TEST_DIR/s537-strict.log" --check --strict --no-event || rc=$?
  out="$(cat "$TEST_DIR/s537-strict.log")"
  [[ "$rc" -eq 0 ]] \
    || log_fail "TEST-537: live corpus --check --strict must stay exit 0 — every M9 near-miss document is terminal (status: done): $(printf '%s' "$out" | tail -20)"
  grep -qF "CHECK FAILED" <<<"$out" \
    && log_fail "TEST-537: live corpus --strict must not print CHECK FAILED (all 8 M9 docs are terminal): $(payload_preview "$out")"
  log_pass "TEST-537 live corpus near-miss yield matches M9 (8 documents), report-only always, --strict stays CLEAN (all terminal)"
}

# REVERSED by spec-a-check-cannot-tell-silence-from-a-verdict Spec-AC-10
# (D6/M8): this arm used to pin the `idIdx`-driven row skip, i.e. that a
# bare-"AC" table's Status words were NEVER vocabulary-checked. That skip was
# the defect, not the contract — the shape was reported as a SHAPE problem and
# never as a VOCABULARY problem however far out of vocabulary its words were.
# The fixture and the column-set half are unchanged; only the status-vocabulary
# expectation is inverted. TEST-1350 is the arm that owns the new contract.
test_582_status_vocabulary_scoped_to_spec_ac_col() {  # TEST-582 / Spec-AC-11 (Amendment 16, T5); reversed by Spec-AC-10
  log_info "Test: a bare-'AC'-id table's informal status word is reported as column-set AND as status-vocabulary — the id column of such a table is its bare 'AC' column, so its rows are vocabulary-checked like any other (TEST-582)..."
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  local d="$TEST_DIR/iso-t582"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/issues" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  # A bare "AC"-id column-set table (M9's own shape) whose Status word
  # ("green") is genuinely OUT of AC_STATUS_ENUM — unlike ISSUE-9001/9003 in
  # setup_near_miss_fixture (TEST-536), which both happen to use "planned"
  # (already canonical), so neither of THOSE two exercises this arm at all.
  cat > "$d/docs/issues/ISSUE-9004-colset-informal-status.md" <<'MD'
---
id: ISSUE-9004
type: issue
status: implementing
links:
  pr: []
---
# Column-set fixture, informal out-of-vocabulary status word

## Acceptance Criteria

| AC | Requirement | Status |
|----|-------------|--------|
| AC-001 | first table entry | green |
MD
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test" \
    && git add -A && git commit -qm "chore: seed T5 status-vocabulary-scoping fixture")

  local rc=0 out
  out="$(cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-582: --check without --strict must exit 0 (got $rc): $(printf '%s' "$out" | tail -20)"
  grep -qF "column-set" <<<"$out" \
    || log_fail "TEST-582: the bare-AC informal-status doc must still be reported column-set: $(payload_preview "$out")"
  grep -qF "status-vocabulary" <<<"$out" \
    || log_fail "TEST-582: a bare-AC table's informal status word must ALSO be reported status-vocabulary (Spec-AC-10 widening): $(payload_preview "$out")"
  grep -qF 'status "green"' <<<"$out" \
    || log_fail "TEST-582: the status-vocabulary finding must name the offending word: $(payload_preview "$out")"

  rm -rf "$d"
  log_pass "TEST-582: a bare-AC table's out-of-vocabulary status word is reported BOTH as column-set and as status-vocabulary"
}

test_538_duplicate_ac_id_multiplicity() {  # TEST-538 / Spec-AC-12
  log_info "Test: a spec declaring Spec-AC-01 twice, one copy pipe-broken and planned, fails --gate naming the id and is not CLEAN under --check (TEST-538)..."
  local d rc out
  d="$(setup_ac24_fixture t538)"
  mkdir -p "$d/docs/specs"
  cat > "$d/docs/specs/SPEC-DRAFT-dup-id.md" <<'MD'
---
id: spec-dup-id
type: spec
number: null
status: implementing
links:
  pr: []
---
# Dup id spec

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first, terminal | done | a1b2c3d | — | — |
| Spec-AC-01 | second, X|Y broken | planned | — | — | — |
MD
  rc=0
  out="$(cd "$d" && node .aai/scripts/docs-audit.mjs --gate spec-dup-id 2>&1)" || rc=$?
  [[ "$rc" -ne 0 ]] || log_fail "TEST-538: --gate must exit non-zero on the duplicate declared id: $(payload_preview "$out")"
  grep -qF "Spec-AC-01" <<<"$out" || log_fail "TEST-538: --gate failure must name Spec-AC-01: $(payload_preview "$out")"
  grep -qF "did not parse" <<<"$out" || log_fail "TEST-538: --gate failure must say the row did not parse: $(payload_preview "$out")"

  rc=0
  out="$(cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event 2>&1)" || rc=$?
  grep -qF "Verdict: CLEAN" <<<"$out" \
    && log_fail "TEST-538: --check must NOT read CLEAN with the duplicate id unreconciled: $(payload_preview "$out")"

  rm -rf "$d"
  log_pass "TEST-538 duplicate declared Spec-AC id reconciled by multiplicity: --gate fails naming it, --check is not CLEAN"
}

# --- close-ceremony-sweep Spec-AC-22/24 (TEST-554, TEST-559) -----------------

test_554_index_tracked_only() {  # TEST-554 / Spec-AC-22
  log_info "Test: generate-docs-index.mjs enumerates tracked documents only; outside a git work tree it prints a NOTE naming the fallback (TEST-554)..."
  local d; d="$(setup_iso_repo t554)"
  mkdir -p "$d/docs/issues"
  cat > "$d/docs/issues/ISSUE-9001-tracked.md" <<'MD'
---
id: ISSUE-9001
type: issue
status: draft
links:
  pr: []
---
# Tracked doc
MD
  (cd "$d" && git add docs/issues/ISSUE-9001-tracked.md && git commit -qm "docs: tracked fixture")
  cat > "$d/docs/issues/ISSUE-9002-untracked.md" <<'MD'
---
id: ISSUE-9002
type: issue
status: draft
links:
  pr: []
---
# Untracked doc
MD
  # deliberately never git add'd

  local rc=0
  # NOT staged here (deliberately, unlike every other call site in this
  # suite) — this row's whole claim is that an UNTRACKED file (ISSUE-9002,
  # never git add'd above) must be excluded from the regenerated INDEX.
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-554: generate-docs-index.mjs must exit 0 in a git work tree: $(cat "$d/gen.log")"
  grep -qF "ISSUE-9001" "$d/docs/INDEX.md" \
    || log_fail "TEST-554: the tracked document must be listed in the regenerated INDEX: $(cat "$d/docs/INDEX.md")"
  grep -qF "ISSUE-9002" "$d/docs/INDEX.md" \
    && log_fail "TEST-554: the UNTRACKED document must NOT be listed in the regenerated INDEX"

  # Outside a git work tree: fs-walk degrade, named by a NOTE (D3). A path
  # under $TEST_DIR would still be INSIDE the git repo setup_fixture already
  # initialized there — a fresh, sibling mktemp dir is genuinely git-free.
  local nogit; nogit="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-t554-nogit.XXXXXX")"
  mkdir -p "$nogit/.aai/scripts/lib" "$nogit/docs/issues" "$nogit/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$nogit/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$nogit/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$nogit/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$nogit/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$nogit/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$nogit/.aai/scripts/lib/"
  cp "$d/docs/issues/ISSUE-9001-tracked.md" "$nogit/docs/issues/"
  rc=0
  (cd "$nogit" && node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-554: outside a git work tree the generator must still exit 0 (degrade-and-report): $(cat "$nogit/gen.log")"
  grep -qF "NOTE" "$nogit/gen.log" \
    || log_fail "TEST-554: outside a git work tree the generator must print a NOTE naming the fallback: $(cat "$nogit/gen.log")"
  grep -qF "ISSUE-9001" "$nogit/docs/INDEX.md" \
    || log_fail "TEST-554: outside a git work tree the fs-walk fallback must still index the doc on disk: $(cat "$nogit/docs/INDEX.md")"

  rm -rf "$d" "$nogit"
  log_pass "TEST-554: INDEX enumerates tracked documents only; a non-git tree degrades with a named NOTE"
}

test_576_tracked_but_vanished_is_skipped_not_crashed() {  # TEST-576 / Spec-AC-22
  log_info "Test: a committed doc deleted or moved on disk without staging is skipped, not crashed on; the index regenerates clean and never names it (TEST-576)..."
  local d; d="$(setup_iso_repo t576)"
  mkdir -p "$d/docs/specs"
  cat > "$d/docs/specs/SPEC-9001-present.md" <<'MD'
---
id: SPEC-9001
type: spec
number: 9001
status: done
links:
  pr: []
---
# Present doc
MD
  cat > "$d/docs/specs/SPEC-9002-vanishing.md" <<'MD'
---
id: SPEC-9002
type: spec
number: 9002
status: done
links:
  pr: []
---
# Vanishing doc
MD
  (cd "$d" && git add docs/specs && git commit -qm "docs: two tracked specs")
  # Move it OFF disk without staging either side — the ordinary shape a
  # `mv`/`rm`, or docs-canon.mjs phase 2, produces in a dirty tree: git's
  # index still names docs/specs/SPEC-9002-vanishing.md, nothing on disk
  # answers to that path any more.
  mv "$d/docs/specs/SPEC-9002-vanishing.md" "$d/SPEC-9002-vanishing.md.elsewhere"

  local rc=0
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) || rc=$?
  [[ "$rc" -eq 0 ]] \
    || log_fail "TEST-576: generate-docs-index.mjs must exit 0 over a tracked-but-vanished path, not crash: $(cat "$d/gen.log")"
  grep -qi "ENOENT" "$d/gen.log" \
    && log_fail "TEST-576: no ENOENT stack trace may reach stdout/stderr: $(cat "$d/gen.log")"
  grep -qF "SPEC-9001" "$d/docs/INDEX.md" \
    || log_fail "TEST-576: the still-present tracked doc must still be indexed: $(cat "$d/docs/INDEX.md")"
  grep -qF "SPEC-9002" "$d/docs/INDEX.md" \
    && log_fail "TEST-576: the vanished doc must NOT be named in the regenerated INDEX"

  rm -rf "$d"
  log_pass "TEST-576: a tracked-but-vanished doc is excluded from the regenerated INDEX and never crashes the generator; the index still regenerates over what is left"
}

test_581_stat_error_other_than_enoent_is_never_swallowed() {  # TEST-581 / Spec-AC-22 (Amendment 16, T4)
  log_info "Test: existsOnDisk() distinguishes ENOENT (skip, TEST-576) from every OTHER fs.statSync failure, which must surface, never read as 'nothing to find' (TEST-581)..."
  local d; d="$(setup_iso_repo t581)"
  mkdir -p "$d/docs/specs/blocked"
  cat > "$d/docs/specs/SPEC-9003-present.md" <<'MD'
---
id: SPEC-9003
type: spec
number: 9003
status: done
links:
  pr: []
---
# Present doc
MD
  cat > "$d/docs/specs/blocked/SPEC-9004-unreachable.md" <<'MD'
---
id: SPEC-9004
type: spec
number: 9004
status: done
links:
  pr: []
---
# Unreachable doc
MD
  (cd "$d" && git add docs/specs && git commit -qm "docs: two tracked specs, one under a directory")
  # Replace the PARENT DIRECTORY with a plain file, without staging either
  # side. git's index still names docs/specs/blocked/SPEC-9004-unreachable.md,
  # but docs/specs/blocked is now a FILE, not a directory — stat()ing the
  # child path fails ENOTDIR, never ENOENT. This is deliberately NOT the
  # permission-bit route (EACCES): a root-running CI user bypasses file-mode
  # checks entirely, so a chmod-000 fixture would silently pass on such a
  # runner and prove nothing. ENOTDIR fails the same way regardless of the
  # running user, so this arm is portable to any POSIX CI identity.
  rm -rf "$d/docs/specs/blocked"
  printf 'not a directory any more\n' > "$d/docs/specs/blocked"

  local rc=0
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) || rc=$?
  [[ "$rc" -ne 0 ]] \
    || log_fail "TEST-581: a non-ENOENT stat failure (ENOTDIR) must NOT exit 0 — 'could not look' must never read as 'nothing to find': $(cat "$d/gen.log")"
  grep -qi "ENOTDIR" "$d/gen.log" \
    || log_fail "TEST-581: the surfaced failure must name the real error (ENOTDIR), not a swallowed/generic one: $(cat "$d/gen.log")"
  # A run over the untouched fixture (both docs genuinely readable) still
  # succeeds, so this arm is pinning the ENOTDIR path specifically, not a
  # generally-broken generator.
  local d2; d2="$(setup_iso_repo t581ctrl)"
  mkdir -p "$d2/docs/specs"
  cat > "$d2/docs/specs/SPEC-9005-present.md" <<'MD'
---
id: SPEC-9005
type: spec
number: 9005
status: done
links:
  pr: []
---
# Present doc
MD
  (cd "$d2" && git add docs/specs && git commit -qm "docs: one tracked spec")
  local rc2=0
  (cd "$d2" && node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) || rc2=$?
  [[ "$rc2" -eq 0 ]] \
    || log_fail "TEST-581: control (no stat failure at all) must exit 0: $(cat "$d2/gen.log")"

  rm -rf "$d" "$d2"
  log_pass "TEST-581: a genuine non-ENOENT stat failure (ENOTDIR) crashes the generator naming the real error, instead of silently vanishing the doc from INDEX.md like the ENOENT case does"
}

test_559_posix_predicate_infra_exit() {  # TEST-559 / Spec-AC-24
  log_info "Test: the index POSIX predicate distinguishes an infra throw (exit 2, message captured) from a genuine finding (exit 1) (TEST-559)..."
  # Self-sufficient: works whether or not setup_indexarm_snapshots ran first.
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  index_write_posix_check

  local rc out
  rc=0
  out="$(index_posix_findings "$TEST_DIR/no-such-index-559.md")" || rc=$?
  [[ "$rc" -eq 2 ]] \
    || log_fail "TEST-559: an unreadable index path must exit 2 (infra failure), distinct from a genuine finding's exit 1, got $rc: $(payload_preview "$out")"
  [[ -n "$out" ]] \
    || log_fail "TEST-559: the infra failure's message must be captured in the output, not empty"
  grep -qF "INFRA-ERROR" <<<"$out" \
    || log_fail "TEST-559: the captured output must fold the thrown error's message, not just a bare exit code: $(payload_preview "$out")"

  local base="$TEST_DIR/t559-base.md" genuine="$TEST_DIR/t559-genuine.md"
  {
    echo "Source: docs/{issues}"
    echo "- docs/issues/FOO-001.md"
  } > "$base"
  sed 's#docs/issues/#docs\\issues\\#' "$base" > "$genuine"
  rc=0
  out="$(index_posix_findings "$genuine")" || rc=$?
  [[ "$rc" -eq 1 ]] \
    || log_fail "TEST-559: a genuine POSIX-path finding must still exit 1, distinct from the infra code 2, got $rc: $(payload_preview "$out")"
  grep -qF "index path is not POSIX" <<<"$out" \
    || log_fail "TEST-559: the genuine finding must still name the path problem: $(payload_preview "$out")"

  log_pass "TEST-559: infra throw exits 2 with a captured message; a genuine finding still exits 1"
}

# --- CHANGE-0007 / SPEC-0013 H1 — body lint (TEST-001..009) ------------------

test_change0007_lint_body_node() {
  log_info "Test: body-lint pure cases through node:test..."
  (cd "$PROJECT_ROOT" && node --test tests/skills/lib/docs-audit-body.test.mjs) \
    || log_fail "body-lint Node assertions failed"
  log_pass "Body-lint Node cases passed"
}

test_change0007_lint_stray_markup() {  # TEST-001 / Spec-AC-01
  log_info "Test: stray </content> outside code -> stray-tool-markup finding with rule id + line (TEST-001)..."
  local d; d="$(setup_iso_repo c7-stray)"
  cat > "$d/docs/specs/SPEC-7701-stray.md" <<'MD'
---
id: SPEC-7701
type: spec
status: draft
links:
  pr: []
---
# Spec with leaked tool markup

Some prose.
</content>
More residue: <invoke name="Bash"> here.
MD
  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --lint-body > lint.log 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "--lint-body without --strict must exit 0 (got $ec): $(cat "$d/lint.log")"
  assert_contains "$d/lint.log" "### Body lint"
  grep -qE 'SPEC-7701-stray\.md:11 .*stray-tool-markup' "$d/lint.log" \
    || log_fail "finding must carry rel:line 11 + rule id stray-tool-markup: $(cat "$d/lint.log")"
  grep -qE 'SPEC-7701-stray\.md:12 .*stray-tool-markup' "$d/lint.log" \
    || log_fail "<invoke ...> on line 12 must also be flagged: $(cat "$d/lint.log")"
  # The same section must ride in the ordinary --check digest (report-only).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > check.log 2>&1) || true
  grep -qE '^### Body lint: [1-9]' "$d/check.log" \
    || log_fail "--check digest must carry a non-zero '### Body lint:' section: $(cat "$d/check.log")"
  # Reuse the same doc path as a clean control for the CLI's zero-count rendering.
  cat > "$d/docs/specs/SPEC-7701-stray.md" <<'MD'
---
id: SPEC-7701
type: spec
status: draft
links:
  pr: []
---
# Spec with clean body

Some prose.
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --lint-body > clean.log 2>&1) \
    || log_fail "clean --lint-body must exit 0: $(cat "$d/clean.log")"
  grep -qE '^### Body lint: 0' "$d/clean.log" \
    || log_fail "clean fixture must render zero body-lint findings: $(cat "$d/clean.log")"
  rm -rf "$d"
  log_pass "Stray tool markup flagged with rule id + line in the Body lint section (TEST-001)"
}

test_change0007_lint_promotion_pair() {  # TEST-006 / Spec-AC-01
  log_info "Test: findings -> --check exit 0 (report-only) but --check --strict exit 1 naming body lint; clean -> both 0 (TEST-006)..."
  local d; d="$(setup_iso_repo c7-promo)"
  # config-enforced mode (NOT strict): body lint must NOT promote to hardFail
  printf 'legacy_until_date: 2020-01-01\n' > "$d/docs/ai/docs-audit.yaml"
  cat > "$d/docs/specs/SPEC-7711-dirty.md" <<'MD'
---
id: SPEC-7711
type: spec
status: draft
links:
  pr: []
---
# Dirty body

</content>
MD
  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > check.log 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "config-enforced --check WITHOUT --strict must stay exit 0 on body findings (got $ec): $(cat "$d/check.log")"
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > strict.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "--check --strict must exit 1 on body findings (got $ec): $(cat "$d/strict.log")"
  grep -qiE 'CHECK FAILED.*body lint' "$d/strict.log" \
    || log_fail "the strict failure must NAME body lint: $(cat "$d/strict.log")"
  # clean corpus -> both exit 0
  rm "$d/docs/specs/SPEC-7711-dirty.md"
  cat > "$d/docs/specs/SPEC-7712-clean.md" <<'MD'
---
id: SPEC-7712
type: spec
status: draft
links:
  pr: []
---
# Clean body
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > c1.log 2>&1) \
    || log_fail "clean corpus --check must exit 0: $(cat "$d/c1.log")"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > c2.log 2>&1) \
    || log_fail "clean corpus --check --strict must exit 0: $(cat "$d/c2.log")"
  rm -rf "$d"
  log_pass "Promotion pair: report-only by default, hard-fail only under --strict (TEST-006)"
}

test_change0007_lint_body_file_predicate() {  # TEST-007 / Spec-AC-01
  log_info "Test: --lint-body-file dirty->1 with findings, clean->0, missing->2 (TEST-007)..."
  local d; d="$(setup_iso_repo c7-blob)"
  printf '# Blob\n\n</content>\n' > "$d/dirty-blob.md"
  printf '# Blob\n\nclean prose\n' > "$d/clean-blob.md"
  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --lint-body-file dirty-blob.md > dirty.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "--lint-body-file on a dirty blob must exit 1 (got $ec): $(cat "$d/dirty.log")"
  grep -qF "stray-tool-markup" "$d/dirty.log" \
    || log_fail "dirty blob findings must be printed: $(cat "$d/dirty.log")"
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --lint-body-file clean-blob.md > clean.log 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "--lint-body-file on a clean blob must exit 0 (got $ec): $(cat "$d/clean.log")"
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --lint-body-file no-such-file.md > missing.log 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--lint-body-file on a missing file must exit 2 (got $ec): $(cat "$d/missing.log")"
  # No docs_audit event may be emitted by the pure predicate.
  [[ ! -f "$d/docs/ai/EVENTS.jsonl" ]] \
    || log_fail "--lint-body-file must never emit a docs_audit event"
  rm -rf "$d"
  log_pass "--lint-body-file exit contract 1/0/2 honored, no event (TEST-007)"
}

test_change0007_hook_body_lint() {  # TEST-008 / Spec-AC-01
  log_info "Test: hook lints the STAGED blob — warn by default, block under body_lint: enforce, staged-clean passes (TEST-008)..."
  # Wiring greps first: intake POST-SAVE + both installers reference body lint.
  grep -qi "body lint" "$PROJECT_ROOT/.aai/SKILL_INTAKE.prompt.md" \
    || log_fail "SKILL_INTAKE STEP 2.5 must reference body lint"
  local tpl="$PROJECT_ROOT/.aai/templates/git-hooks/pre-commit-index.sh"
  grep -qF -- "--lint-body-file" "$tpl" \
    || log_fail "the pre-commit index template must embed the --lint-body-file call"
  grep -qF "body_lint" "$tpl" \
    || log_fail "the pre-commit index template must read the body_lint config key"
  # TEST-008 re-homed (pre-commit-installer-on-node): the module is the installer that reads the template.
  grep -qF "pre-commit-index.sh" "$PROJECT_ROOT/.aai/scripts/install-pre-commit-hook.mjs" \
    || log_fail "install-pre-commit-hook.mjs must read the pre-commit index template"

  # Self-sufficient in single-test mode (no shared setup_fixture ran; set here, never inside a command substitution).
  [[ -n "${TEST_DIR:-}" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  local d; d="$(setup_spec0011_hook_repo bodylint)"
  grep -qF -- "--lint-body-file" "$d/.git/hooks/pre-commit" \
    || log_fail "generated hook must carry the body-lint block"

  # (a) staged-dirty / worktree-clean, DEFAULT (no config): warn but commit (TOCTOU rule).
  cat > "$d/docs/specs/SPEC-7801-lint.md" <<'MD'
---
id: SPEC-7801
type: spec
status: draft
links:
  pr: []
---
# Staged dirty

</content>
MD
  (cd "$d" && git add docs/specs/SPEC-7801-lint.md)
  # fix the WORKTREE copy only — the STAGED blob stays dirty
  cat > "$d/docs/specs/SPEC-7801-lint.md" <<'MD'
---
id: SPEC-7801
type: spec
status: draft
links:
  pr: []
---
# Staged dirty

clean now
MD
  local ec=0
  (cd "$d" && git commit -qm "docs: staged-dirty default" > a.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "default (report-only) must let the dirty staged blob commit (got $ec): $(cat "$d/a.out")"
  grep -qiF "body-lint" "$d/a.out" \
    || log_fail "default path must print a body-lint WARNING for the STAGED blob (worktree is clean!): $(cat "$d/a.out")"

  # (b) body_lint: enforce blocks the dirty staged blob.
  printf 'body_lint: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  cat > "$d/docs/specs/SPEC-7802-lint.md" <<'MD'
---
id: SPEC-7802
type: spec
status: draft
links:
  pr: []
---
# Enforce me

<PLACEHOLDER>
MD
  (cd "$d" && git add docs/specs/SPEC-7802-lint.md docs/ai/docs-audit.yaml)
  ec=0
  (cd "$d" && git commit -qm "docs: enforce block" > b.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "body_lint: enforce must ABORT the commit of a dirty staged doc"
  grep -qiF "body-lint" "$d/b.out" || log_fail "enforce abort must name body-lint: $(cat "$d/b.out")"
  (cd "$d" && git reset -q && rm -f docs/specs/SPEC-7802-lint.md)

  # (c) staged-clean / worktree-dirty passes silently (gate the staged blob, not the worktree).
  rm -f "$d/docs/ai/docs-audit.yaml"
  cat > "$d/docs/specs/SPEC-7803-lint.md" <<'MD'
---
id: SPEC-7803
type: spec
status: draft
links:
  pr: []
---
# Staged clean

fine
MD
  (cd "$d" && git add docs/specs/SPEC-7803-lint.md)
  printf '\n</content>\n' >> "$d/docs/specs/SPEC-7803-lint.md"   # dirty the WORKTREE only
  ec=0
  (cd "$d" && git commit -qm "docs: staged-clean worktree-dirty" > c.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "a clean STAGED blob must commit even with a dirty worktree (got $ec): $(cat "$d/c.out")"
  grep -qiF "body-lint" "$d/c.out" \
    && log_fail "no body-lint warning may fire for a clean staged blob: $(cat "$d/c.out")"
  rm -rf "$d"
  log_pass "Hook body lint: staged-blob discipline, warn default, enforce blocks (TEST-008)"
}

test_change0007_regression() {  # TEST-009 / Spec-AC-09
  # INDEX idempotence on the real repo is asserted by test_spec0011_regression
  # in this same suite run; this case owns the body-lint-specific regression.
  log_info "Test: real repo stays CLEAN under --check --strict with body lint active (TEST-009)..."
  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --lint-body --no-event > "$TEST_DIR/c7-lint.log" 2>&1) \
    || log_fail "real-repo --lint-body must exit 0: $(tail -10 "$TEST_DIR/c7-lint.log")"
  grep -qE '^### Body lint: 0' "$TEST_DIR/c7-lint.log" \
    || log_fail "real-repo governed corpus must carry ZERO body-lint findings: $(cat "$TEST_DIR/c7-lint.log")"
  live_audit "$TEST_DIR/c7-strict.log" --check --strict --no-event \
    || log_fail "real-repo --check --strict must exit 0 with body lint active: $(tail -10 "$TEST_DIR/c7-strict.log")"
  # SPEC-0057: see test_spec0006_no_regression_real_repo's comment — the
  # real-repo Verdict line now correctly reads NEEDS-TRIAGE (3 pre-existing,
  # tracked, verdict-only duplicate-doc-id collisions, unrelated to body
  # lint); assert the hard-gate signal this stanza actually guards instead.
  assert_contains "$TEST_DIR/c7-strict.log" "Orphans (need triage): 0"
  assert_not_contains "$TEST_DIR/c7-strict.log" "CHECK FAILED"
  log_pass "Real repo CLEAN with body lint active (TEST-009)"
}

test_change0007_hook_config_staged() {  # TEST-019 / Spec-AC-01 (review-20260704T110648Z W1)
  log_info "Test: hook reads body_lint/close_gate mode from the STAGED/HEAD config — an unstaged worktree downgrade cannot bypass enforce (TEST-019)..."
  local d; d="$(setup_spec0011_hook_repo cfgstaged)"
  # Baseline: BOTH gate keys committed as enforce + one implementing spec for
  # the close-gate sub-case.
  printf 'close_gate: enforce\nbody_lint: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  cat > "$d/docs/specs/SPEC-7901-flip.md" <<'MD'
---
id: SPEC-7901
type: spec
status: implementing
links:
  pr: []
---
# Flip candidate 7901

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | implementing | —        | —         | —     |
MD
  (cd "$d" && git add docs/ai/docs-audit.yaml docs/specs/SPEC-7901-flip.md \
    && git commit -qm "docs: enforce config + implementing spec" >/dev/null) \
    || log_fail "baseline commit failed"

  # (a) body_lint: an UNSTAGED worktree edit downgrades enforce -> report-only;
  # the staged dirty doc must STILL be blocked (config TOCTOU, SPEC-0011-F2 class).
  printf 'close_gate: enforce\nbody_lint: report-only\n' > "$d/docs/ai/docs-audit.yaml"
  cat > "$d/docs/specs/SPEC-7902-dirty.md" <<'MD'
---
id: SPEC-7902
type: spec
status: draft
links:
  pr: []
---
# Dirty body

</content>
MD
  (cd "$d" && git add docs/specs/SPEC-7902-dirty.md)
  local ec=0
  (cd "$d" && git commit -qm "docs: dirty doc, unstaged config downgrade" > a.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "unstaged config downgrade must NOT bypass body_lint: enforce: $(cat "$d/a.out")"
  grep -qiF "body-lint" "$d/a.out" || log_fail "abort must name body-lint: $(cat "$d/a.out")"
  (cd "$d" && git reset -q && rm -f docs/specs/SPEC-7902-dirty.md)

  # (b) close_gate: the same downgrade vector on the close-gate key (worktree
  # config silently DROPS the key; index/HEAD still say enforce).
  printf 'body_lint: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  sed -i.bak 's/^status: implementing/status: done/' "$d/docs/specs/SPEC-7901-flip.md" && rm -f "$d/docs/specs/SPEC-7901-flip.md.bak"
  (cd "$d" && git add docs/specs/SPEC-7901-flip.md)
  ec=0
  (cd "$d" && git commit -qm "docs: done-flip, unstaged close_gate downgrade" > b.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "unstaged config downgrade must NOT bypass close_gate: enforce: $(cat "$d/b.out")"
  grep -qiF "close-gate" "$d/b.out" || log_fail "abort must name close-gate: $(cat "$d/b.out")"
  (cd "$d" && git reset -q && git checkout -q -- docs/specs/SPEC-7901-flip.md docs/ai/docs-audit.yaml)

  # (c) positive control: a STAGED downgrade governs (the index blob is what commits).
  printf 'close_gate: report-only\nbody_lint: report-only\n' > "$d/docs/ai/docs-audit.yaml"
  cat > "$d/docs/specs/SPEC-7903-dirty.md" <<'MD'
---
id: SPEC-7903
type: spec
status: draft
links:
  pr: []
---
# Dirty body

</content>
MD
  (cd "$d" && git add docs/ai/docs-audit.yaml docs/specs/SPEC-7903-dirty.md)
  ec=0
  (cd "$d" && git commit -qm "docs: staged downgrade governs" > c.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "a STAGED report-only config must warn, not block (got $ec): $(cat "$d/c.out")"
  grep -qiF "body-lint" "$d/c.out" || log_fail "report-only path must still print the warning: $(cat "$d/c.out")"

  # (d) fresh-repo fallback: config never committed/staged -> the worktree copy
  # is still honored (last-resort read).
  local d2; d2="$(setup_spec0011_hook_repo cfgfresh)"
  printf 'body_lint: enforce\n' > "$d2/docs/ai/docs-audit.yaml"
  cat > "$d2/docs/specs/SPEC-7904-dirty.md" <<'MD'
---
id: SPEC-7904
type: spec
status: draft
links:
  pr: []
---
# Dirty body

</content>
MD
  (cd "$d2" && git add docs/specs/SPEC-7904-dirty.md)
  ec=0
  (cd "$d2" && git commit -qm "docs: fresh-repo untracked enforce config" > d.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "untracked worktree config (fresh repo) must still enforce: $(cat "$d2/d.out")"
  rm -rf "$d" "$d2"
  log_pass "Hook gate modes read from the staged/HEAD config; worktree only as fresh-repo fallback (TEST-019)"
}

test_change0007_hook_space_filename() {  # TEST-020 / Spec-AC-01 (review-20260704T110648Z W2)
  log_info "Test: a staged doc with a SPACE in its name cannot silently bypass enforce (body lint + close gate) (TEST-020)..."
  local d; d="$(setup_spec0011_hook_repo spacename)"
  printf 'close_gate: enforce\nbody_lint: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  cat > "$d/docs/specs/SPEC-7912 flip.md" <<'MD'
---
id: SPEC-7912
type: spec
status: implementing
links:
  pr: []
---
# Flip candidate 7912 (space in filename)

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | implementing | —        | —         | —     |
MD
  (cd "$d" && git add docs/ai/docs-audit.yaml "docs/specs/SPEC-7912 flip.md" \
    && git commit -qm "docs: baseline enforce config + space-named implementing spec" >/dev/null) \
    || log_fail "baseline commit failed"

  # (a) body lint: a dirty doc whose name contains a space must be BLOCKED,
  # not word-split into two nonexistent paths and silently skipped.
  cat > "$d/docs/specs/SPEC-7911 draft.md" <<'MD'
---
id: SPEC-7911
type: spec
status: draft
links:
  pr: []
---
# Dirty doc with a space in its filename

</content>
MD
  (cd "$d" && git add "docs/specs/SPEC-7911 draft.md")
  local ec=0
  (cd "$d" && git commit -qm "docs: dirty space-named doc" > a.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "body_lint: enforce must block a dirty staged doc even with a space in its name (silent gate bypass): $(cat "$d/a.out")"
  grep -qiF "body-lint" "$d/a.out" || log_fail "abort must name body-lint: $(cat "$d/a.out")"
  (cd "$d" && git reset -q && rm -f "docs/specs/SPEC-7911 draft.md")

  # (b) close gate: an unreconciled done-flip of the space-named spec must be BLOCKED.
  sed -i.bak 's/^status: implementing/status: done/' "$d/docs/specs/SPEC-7912 flip.md" && rm -f "$d/docs/specs/SPEC-7912 flip.md.bak"
  (cd "$d" && git add "docs/specs/SPEC-7912 flip.md")
  ec=0
  (cd "$d" && git commit -qm "docs: done-flip space-named spec" > b.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "close_gate: enforce must block an unreconciled done-flip even with a space in the filename: $(cat "$d/b.out")"
  grep -qiF "close-gate" "$d/b.out" || log_fail "abort must name close-gate: $(cat "$d/b.out")"
  rm -rf "$d"
  log_pass "Space-named staged docs are gated, not silently skipped (TEST-020)"
}

# --- CHANGE-0012 / spec-slug-refs-across-tooling: DRAFT docs in the scan set +
# --- two-pass gate resolution (frontmatter-id, then display-id; ambiguity = exit 2)

# Write a governed doc with frontmatter id/status and a one-row AC table.
# Args: $1 = path, $2 = frontmatter id, $3 = AC row status (e.g. "done" or
# "planned"), $4 = Spec-AC label (default Spec-AC-01)
write_c12_doc() {
  local p="$1" id="$2" acstatus="$3" acid="${4:-Spec-AC-01}" evidence="a1b2c3d"
  [[ "$3" == "done" ]] || evidence="—"
  cat > "$p" <<MD
---
id: $id
type: spec
number: null
status: draft
links:
  pr: []
---
# Fixture doc $id

## Acceptance Criteria Status

| Spec-AC    | Description | Status    | Evidence  | Review-By | Notes |
|------------|-------------|-----------|-----------|-----------|-------|
| $acid | first       | $acstatus | $evidence | —         | —     |
MD
}

test_change0012_gate_slug_draft() {  # CHANGE-0012 TEST-006 / Spec-AC-02
  log_info "Test: --gate <slug> resolves a <TYPE>-DRAFT-<slug>.md doc by frontmatter id and EVALUATES the gate (CHANGE-0012 TEST-006)..."
  local d ec
  d="$(setup_iso_repo c12-gate-slug)"
  write_c12_doc "$d/docs/specs/SPEC-DRAFT-my-widget.md" my-widget done
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate my-widget > gate-pass.log 2>&1) \
    || log_fail "--gate my-widget must exit 0 for a reconciled DRAFT (RED today: exit 2): $(cat "$d/gate-pass.log")"
  assert_contains "$d/gate-pass.log" "GATE PASS"
  # Unreconciled row: exit 1 (evaluation, not mere resolution — never 2).
  write_c12_doc "$d/docs/specs/SPEC-DRAFT-my-widget.md" my-widget planned
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate my-widget > gate-fail.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "--gate my-widget must exit 1 for a non-terminal row (RED today: exit 2; got $ec): $(cat "$d/gate-fail.log")"
  grep -qiF "non-terminal" "$d/gate-fail.log" || log_fail "gate reason must say non-terminal"
  log_pass "--gate <slug> resolves the DRAFT by frontmatter id and evaluates content: 0 reconciled / 1 unreconciled (CHANGE-0012 TEST-006)"
}

test_change0012_draft_scanned_nonvacuous() {  # CHANGE-0012 TEST-007 / Spec-AC-05
  log_info "Test: --check --strict --path <DRAFT> scans 1 doc (non-vacuous) and hard-fails a schema-violating DRAFT (CHANGE-0012 TEST-007)..."
  local d ec
  d="$(setup_iso_repo c12-scan)"
  write_c12_doc "$d/docs/specs/SPEC-DRAFT-my-widget.md" my-widget done
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --path docs/specs/SPEC-DRAFT-my-widget.md > scan-ok.log 2>&1) \
    || log_fail "--check --strict on a compliant DRAFT must exit 0: $(cat "$d/scan-ok.log")"
  grep -qF "Scanned: 1 docs" "$d/scan-ok.log" \
    || log_fail "the DRAFT must actually be SCANNED (RED today: 'Scanned: 0 docs' vacuous pass): $(head -3 "$d/scan-ok.log")"
  # Schema-violating DRAFT (frontmatter missing status): hard fail, not vacuous pass.
  cat > "$d/docs/specs/SPEC-DRAFT-broken.md" <<'MD'
---
id: broken-draft
type: spec
number: null
---
# DRAFT missing status
MD
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --path docs/specs/SPEC-DRAFT-broken.md > scan-bad.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "--check --strict on a schema-violating DRAFT must exit 1 (RED today: vacuous exit 0; got $ec): $(cat "$d/scan-bad.log")"
  grep -qF "Scanned: 1 docs" "$d/scan-bad.log" || log_fail "the violating DRAFT must be scanned, not skipped"
  grep -qF "SPEC-DRAFT-broken.md" "$d/scan-bad.log" || log_fail "the violation must name the DRAFT file"
  log_pass "DRAFT basenames are first-class audit citizens: scanned non-vacuously, violations hard-fail (CHANGE-0012 TEST-007)"
}

test_change0012_gate_resolution_order() {  # CHANGE-0012 TEST-008 / Spec-AC-06
  log_info "Test: gate resolution order — frontmatter-id pass first, filename display-id pass second (CHANGE-0012 TEST-008)..."
  local d ec
  d="$(setup_iso_repo c12-order)"
  # A: DRAFT whose frontmatter id LOOKS like a lowercased display id; reconciled (gates PASS).
  write_c12_doc "$d/docs/specs/SPEC-DRAFT-order-a.md" spec-0042 done
  # B: numbered file SPEC-0042-widget.md with an UNRELATED frontmatter id; non-terminal row Spec-AC-77 (gates FAIL).
  write_c12_doc "$d/docs/specs/SPEC-0042-widget.md" widget-b planned Spec-AC-77
  # --gate spec-0042 resolves A via the FRONTMATTER pass only (exit 0).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate spec-0042 > order-a.log 2>&1) \
    || log_fail "--gate spec-0042 must gate doc A via the frontmatter pass (RED today: exit 2): $(cat "$d/order-a.log")"
  assert_contains "$d/order-a.log" "GATE PASS"
  # --gate SPEC-0042 resolves B via the DISPLAY pass (exit 1, names B's row).
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-0042 > order-b.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "--gate SPEC-0042 must gate doc B via the display pass (got $ec): $(cat "$d/order-b.log")"
  grep -qF "Spec-AC-77" "$d/order-b.log" || log_fail "the display pass must have gated doc B (expected its Spec-AC-77 reason)"
  log_pass "Frontmatter-id pass wins first; filename display-id pass second; shapes never cross (CHANGE-0012 TEST-008)"
}

test_change0012_gate_ambiguous_id() {  # CHANGE-0012 TEST-009 / Spec-AC-06
  log_info "Test: two docs sharing a frontmatter id — --gate exits 2 listing BOTH candidates (CHANGE-0012 TEST-009)..."
  local d ec
  d="$(setup_iso_repo c12-dup)"
  mkdir -p "$d/docs/issues"
  # docs/issues/ sorts before docs/specs/: pre-fix first-file-wins silently
  # gates the RECONCILED issue doc (exit 0) and never sees the failing spec.
  write_c12_doc "$d/docs/issues/CHANGE-0099-dup.md" dup-target done
  write_c12_doc "$d/docs/specs/SPEC-0098-dup.md" dup-target planned
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate dup-target > dup.log 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--gate on a duplicated id must exit 2 fail-closed (RED today: silent first-file-wins exit 0; got $ec): $(cat "$d/dup.log")"
  assert_contains "$d/dup.log" "docs/issues/CHANGE-0099-dup.md"
  assert_contains "$d/dup.log" "docs/specs/SPEC-0098-dup.md"
  log_pass "Duplicate-id gate fails loud (exit 2) listing every candidate path — never directory-sort-order resolution (CHANGE-0012 TEST-009)"
}

test_change0012_allocation_durability() {  # CHANGE-0012 TEST-010 / Spec-AC-07 (Seam 3)
  log_info "Test: after the simulated merge-time rename the SAME slug gates the SAME doc; slug-keyed STATE needs no migration (CHANGE-0012 TEST-010)..."
  local d ec
  d="$(setup_iso_repo c12-alloc)"
  write_c12_doc "$d/docs/specs/SPEC-DRAFT-my-widget.md" my-widget done
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate my-widget > alloc-before.log 2>&1) \
    || log_fail "--gate my-widget must pass on the DRAFT side: $(cat "$d/alloc-before.log")"
  # Slug-keyed STATE written by the REAL state CLI on the DRAFT side.
  cat > "$d/state.yaml" <<'YAML'
project_status: active
updated_at_utc: 2026-07-01T00:00:00Z
YAML
  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$d/state.yaml" set-phase --ref my-widget \
    --phase implementation --status in_progress --spec-path docs/specs/SPEC-DRAFT-my-widget.md > "$d/st1.log" 2>&1) \
    || log_fail "slug set-phase on the DRAFT side must exit 0: $(cat "$d/st1.log")"
  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$d/state.yaml" append-run --ref my-widget \
    --role Planning --model claude-test --started "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$d/st2.log" 2>&1) \
    || log_fail "slug append-run on the DRAFT side must exit 0: $(cat "$d/st2.log")"
  (cd "$PROJECT_ROOT" && node .aai/scripts/check-state.mjs "$d/state.yaml" > "$d/ck1.log" 2>&1) \
    || log_fail "check-state must pass on the DRAFT side: $(cat "$d/ck1.log")"
  # Simulated allocator rename (SPEC-0015 D2): DRAFT -> numbered file, number
  # stamped, frontmatter id UNCHANGED. STATE is NOT touched (no migration).
  awk '{ if ($0 == "number: null") print "number: 7"; else print }' \
    "$d/docs/specs/SPEC-DRAFT-my-widget.md" > "$d/docs/specs/SPEC-0007-my-widget.md"
  rm "$d/docs/specs/SPEC-DRAFT-my-widget.md"
  grep -qE '^id: my-widget$' "$d/docs/specs/SPEC-0007-my-widget.md" \
    || log_fail "fixture guard: frontmatter id must survive the rename unchanged"
  # The SAME slug gates the SAME doc with the SAME verdict (frontmatter pass).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate my-widget > alloc-after.log 2>&1) \
    || log_fail "--gate my-widget must still pass after the rename (slug is the durable PK): $(cat "$d/alloc-after.log")"
  assert_contains "$d/alloc-after.log" "GATE PASS"
  # The derived display id ALSO resolves now (display pass; no ambiguity).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-0007 > alloc-display.log 2>&1) \
    || log_fail "--gate SPEC-0007 must resolve the renamed doc via the display pass: $(cat "$d/alloc-display.log")"
  # Slug-keyed STATE still validates BYTE-UNCHANGED — no migration required.
  (cd "$PROJECT_ROOT" && node .aai/scripts/check-state.mjs "$d/state.yaml" > "$d/ck2.log" 2>&1) \
    || log_fail "check-state must still pass after the rename with the STATE untouched: $(cat "$d/ck2.log")"
  log_pass "Slug ref resolves the same doc before and after allocation; slug-keyed STATE valid with zero migration (CHANGE-0012 TEST-010)"
}

test_change0012_regression() {  # CHANGE-0012 TEST-011 / Spec-AC-04 (Seam 2)
  log_info "Test: numbered --gate/--gate-file unchanged; real-repo strict audit exit 0 with DRAFT docs newly visible (CHANGE-0012 TEST-011)..."
  local d ec
  d="$(setup_iso_repo c12-reg)"
  write_c12_doc "$d/docs/specs/SPEC-0042-widget.md" SPEC-0042 done
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-0042 > reg-gate.log 2>&1) \
    || log_fail "--gate on an existing numbered doc must stay exit 0: $(cat "$d/reg-gate.log")"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate-file docs/specs/SPEC-0042-widget.md > reg-gatefile.log 2>&1) \
    || log_fail "--gate-file must stay exit 0: $(cat "$d/reg-gatefile.log")"
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-9999 > reg-unknown.log 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "--gate on an unresolved id must stay exit 2 (got $ec)"
  assert_contains "$d/reg-unknown.log" "no scanned doc resolves"
  # Real repo: the scan widening makes DRAFT docs visible WITHOUT introducing
  # new orphans/violations. (Verdict text may carry pre-existing report-only
  # drift — e.g. RES-0001 — so assert the hard-gate signals, not CLEAN.)
  live_audit "$TEST_DIR/c12-repo-audit.log" --check --strict --no-event \
    || log_fail "real-repo --check --strict must stay exit 0 after the scan widening: $(tail -5 "$TEST_DIR/c12-repo-audit.log")"
  assert_contains "$TEST_DIR/c12-repo-audit.log" "Orphans (need triage): 0"
  assert_not_contains "$TEST_DIR/c12-repo-audit.log" "CHECK FAILED"
  # A DRAFT spec is scanned non-vacuously. CHANGE-0009 D10 (TEST-019): the
  # stanza builds its OWN DRAFT fixture inside the isolated repo — it must
  # never depend on a repo DRAFT file, because every repo DRAFT is destined to
  # be renamed away at number allocation (the original hardcoded slug-refs
  # draft path was deleted exactly so, aborting this suite). The regression
  # intent (DRAFT docs join the scan set; --path <DRAFT> is non-vacuous) is
  # preserved unchanged. NB: this comment deliberately avoids the literal
  # deleted filename — the self-containment grep below would match it.
  write_c12_doc "$d/docs/specs/SPEC-DRAFT-reg-scan-fixture.md" reg-scan-fixture done
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event \
      --path docs/specs/SPEC-DRAFT-reg-scan-fixture.md > reg-draft.log 2>&1) \
    || log_fail "strict check on the constructed DRAFT fixture must exit 0: $(cat "$d/reg-draft.log")"
  grep -qF "Scanned: 1 docs" "$d/reg-draft.log" \
    || log_fail "the constructed DRAFT fixture must be scanned non-vacuously (Scanned: 1 docs): $(head -3 "$d/reg-draft.log")"
  # Self-containment guard: no REPO SPEC-DRAFT path may be hardcoded in this
  # suite (fixture DRAFTs live under the iso repos only). Runs against the
  # absolute SUITE_FILE (review W1: relative BASH_SOURCE broke after cd, and
  # grep's exit-2 error slipped through the '&&' errexit exemption unnoticed).
  [[ -r "$SUITE_FILE" ]] \
    || log_fail "self-containment guard cannot read its own suite file: $SUITE_FILE"
  grep -n 'PROJECT_ROOT[^)]*SPEC-DRAFT' "$SUITE_FILE" \
    && log_fail "suite must not reference a repo SPEC-DRAFT path via PROJECT_ROOT"
  grep -qF "SPEC-DRAFT-slug-refs""-across-tooling" "$SUITE_FILE" \
    && log_fail "the deleted repo DRAFT path must not reappear in this suite"
  log_pass "Numbered gate paths byte-identical; real-repo strict audit exit 0; DRAFT scan proven on a self-built fixture (CHANGE-0012 TEST-011 / CHANGE-0009 TEST-019)"
}

# --- CHANGE l1-close-gate (spec-l1-close-gate): level-aware close gate + drift ---
# SPEC-0030 defined L0/L1 lean specs (lean AC table + `Ceremony justification: `
# line) but gateContent and the done-drift check still demanded the canonical
# AC Status table unconditionally — so no lean spec could ever close (first
# live L1 validation, 2026-07-16). These stanzas freeze the level-aware rules.

# write_l1gate_spec <path> <id> <status> <ceremony-frontmatter-line|-> \
#                   <justification: yes|no> <row-status> <table: lean|canonical|none>
write_l1gate_spec() {
  local p="$1" id="$2" status="$3" cl="$4" just="$5" rowst="$6" table="$7"
  {
    echo '---'
    echo "id: $id"
    echo 'type: spec'
    echo "status: $status"
    [[ "$cl" != "-" ]] && echo "$cl"
    echo 'links:'
    echo '  pr: []'
    echo '---'
    echo "# Fixture spec $id"
    echo ''
    if [[ "$just" == "yes" ]]; then
      echo 'Ceremony justification: S-sized single-surface fix (one script, one test).'
      echo ''
    fi
    if [[ "$table" == "lean" ]]; then
      echo '## Acceptance Criteria'
      echo ''
      echo '| Spec-AC    | Requirement          | Status  |'
      echo '|------------|----------------------|---------|'
      echo "| Spec-AC-01 | does the small thing | $rowst |"
    elif [[ "$table" == "canonical" ]]; then
      echo '## Acceptance Criteria Status'
      echo ''
      echo '| Spec-AC    | Description | Status  | Evidence | Review-By | Notes |'
      echo '|------------|-------------|---------|----------|-----------|-------|'
      echo "| Spec-AC-01 | first       | $rowst | a1b2c3d  | TDD       | —     |"
    fi
  } > "$p"
}

test_l1gate_lean_gate_pass() {  # spec-l1-close-gate TEST-001 / Spec-AC-01
  log_info "Test: L1 lean spec (Spec-AC+Status + justification) passes --gate/--gate-file; non-terminal lean row fails naming it (TEST-001)..."
  local d ec
  d="$(setup_iso_repo l1gate-pass)"
  write_l1gate_spec "$d/docs/specs/SPEC-7101-lean.md" SPEC-7101 draft 'ceremony_level: 1' yes done lean
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-7101 > g.log 2>&1) \
    || log_fail "L1 lean spec must pass --gate (RED pre-fix: missing AC Status table): $(cat "$d/g.log")"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate-file docs/specs/SPEC-7101-lean.md > gf.log 2>&1) \
    || log_fail "L1 lean spec must pass --gate-file: $(cat "$d/gf.log")"
  # level 0 gets the same lean acceptance as level 1
  write_l1gate_spec "$d/docs/specs/SPEC-7102-lean0.md" SPEC-7102 draft 'ceremony_level: 0' yes done lean
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-7102 > g0.log 2>&1) \
    || log_fail "L0 lean spec must pass --gate: $(cat "$d/g0.log")"
  # non-terminal lean row still blocks the close, naming the row
  write_l1gate_spec "$d/docs/specs/SPEC-7103-open.md" SPEC-7103 draft 'ceremony_level: 1' yes implementing lean
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-7103 > gnt.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "non-terminal lean row must fail the gate (got $ec): $(cat "$d/gnt.log")"
  grep -qF "Spec-AC-01" "$d/gnt.log" || log_fail "lean gate reason must name Spec-AC-01"
  grep -qiF "non-terminal" "$d/gnt.log" || log_fail "lean gate reason must say non-terminal"
  rm -rf "$d"
  log_pass "L1/L0 lean specs pass the gate; non-terminal lean rows fail naming the row"
}

test_l1gate_done_lean_clean() {  # spec-l1-close-gate TEST-003 / Spec-AC-01
  log_info "Test: done L1 lean spec is aligned/CLEAN under --check --strict; dropping justification flips to probable-partial (TEST-003)..."
  local d
  d="$(setup_iso_repo l1gate-done)"
  write_l1gate_spec "$d/docs/specs/SPEC-7115-done.md" SPEC-7115 done 'ceremony_level: 1' yes done lean
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > chk.log 2>&1) \
    || log_fail "strict check must exit 0 for a done L1 lean spec: $(cat "$d/chk.log")"
  assert_contains "$d/chk.log" "Verdict: CLEAN"
  assert_not_contains "$d/chk.log" "probable-partial"
  # mutation control: without the justification line the done lean spec drifts
  write_l1gate_spec "$d/docs/specs/SPEC-7115-done.md" SPEC-7115 done 'ceremony_level: 1' no done lean
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > chk2.log 2>&1) || true
  assert_contains "$d/chk2.log" "NEEDS-TRIAGE"
  assert_contains "$d/chk2.log" "probable-partial"
  rm -rf "$d"
  log_pass "Done L1 lean spec stays CLEAN; justification removal drifts probable-partial"
}

test_l1gate_l2_regression() {  # spec-l1-close-gate TEST-004 / Spec-AC-02
  log_info "Test: L2-explicit and absent-level specs keep canonical requirements byte-for-byte (lean table alone still fails) (TEST-004)..."
  local d ec
  d="$(setup_iso_repo l1gate-l2)"
  write_l1gate_spec "$d/docs/specs/SPEC-7121-l2lean.md" SPEC-7121 draft 'ceremony_level: 2' yes done lean
  write_l1gate_spec "$d/docs/specs/SPEC-7122-nolevel.md" SPEC-7122 draft - yes done lean
  for id in SPEC-7121 SPEC-7122; do
    ec=0
    (cd "$d" && node .aai/scripts/docs-audit.mjs --gate "$id" > "g-$id.log" 2>&1) || ec=$?
    [[ "$ec" == 1 ]] || log_fail "$id (non-lean-eligible) with only a lean table must fail the gate (got $ec)"
    grep -qF "missing AC Status table" "$d/g-$id.log" \
      || log_fail "$id gate reason must stay the canonical 'missing AC Status table'"
  done
  # done + strict: both drift probable-partial exactly as before
  write_l1gate_spec "$d/docs/specs/SPEC-7121-l2lean.md" SPEC-7121 done 'ceremony_level: 2' yes done lean
  write_l1gate_spec "$d/docs/specs/SPEC-7122-nolevel.md" SPEC-7122 done - yes done lean
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > chk.log 2>&1) || true
  assert_contains "$d/chk.log" "probable-partial"
  # canonical L2 done spec still passes the gate (regression the other way)
  write_l1gate_spec "$d/docs/specs/SPEC-7123-canon.md" SPEC-7123 done 'ceremony_level: 2' no done canonical
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-7123 > gcanon.log 2>&1) \
    || log_fail "canonical L2 done spec must keep passing the gate: $(cat "$d/gcanon.log")"
  rm -rf "$d"
  log_pass "L2/absent keep canonical gate + drift behavior; canonical table still passes"
}

test_l1gate_done_drift_pipe_drop() {  # spec-l1-close-gate TEST-008 / Spec-AC-04
  log_info "Test: a DONE L1 lean spec with a pipe-dropped NON-TERMINAL declared row must NOT report CLEAN — the done-drift check mirrors the gate (D3) and flags probable-false-done naming it (TEST-008)..."
  local d
  d="$(setup_iso_repo l1gate-driftdrop)"
  # Spec-AC-02 is dropped by the parser (literal pipe) AND its status is
  # non-terminal ('implementing'). Pre-fix the drift check saw only the terminal
  # Spec-AC-01 and reported CLEAN — the SPEC-0012 invisibility on the close path.
  {
    echo '---'; echo 'id: SPEC-7151'; echo 'type: spec'; echo 'status: done'
    echo 'ceremony_level: 1'; echo 'links:'; echo '  pr: []'; echo '---'
    echo '# Fixture spec SPEC-7151'; echo ''
    echo 'Ceremony justification: S-sized single-surface fix (one script, one test).'; echo ''
    echo '## Acceptance Criteria'; echo ''
    echo '| Spec-AC    | Requirement                | Status       |'
    echo '|------------|----------------------------|--------------|'
    echo '| Spec-AC-01 | plain requirement no pipes | done         |'
    echo '| Spec-AC-02 | value is a | in the cell   | implementing |'
  } > "$d/docs/specs/SPEC-7151-driftdrop.md"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > chk.log 2>&1) || true
  assert_contains "$d/chk.log" "NEEDS-TRIAGE"
  assert_contains "$d/chk.log" "probable-false-done"
  grep -qF "Spec-AC-02" "$d/chk.log" || log_fail "drift reason must NAME the invisible non-terminal row Spec-AC-02: $(cat "$d/chk.log")"
  grep -qiF "unparseable" "$d/chk.log" || log_fail "drift reason must flag the row unparseable: $(cat "$d/chk.log")"
  # negative control: reword the pipe out AND flip status to done -> CLEAN/aligned
  {
    echo '---'; echo 'id: SPEC-7152'; echo 'type: spec'; echo 'status: done'
    echo 'ceremony_level: 1'; echo 'links:'; echo '  pr: []'; echo '---'
    echo '# Fixture spec SPEC-7152'; echo ''
    echo 'Ceremony justification: S-sized single-surface fix (one script, one test).'; echo ''
    echo '## Acceptance Criteria'; echo ''
    echo '| Spec-AC    | Requirement                | Status |'
    echo '|------------|----------------------------|--------|'
    echo '| Spec-AC-01 | plain requirement no pipes | done   |'
    echo '| Spec-AC-02 | value is safe no pipes here | done  |'
  } > "$d/docs/specs/SPEC-7151-driftdrop.md"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > chk2.log 2>&1) \
    || log_fail "reworked done lean spec must be CLEAN under strict: $(cat "$d/chk2.log")"
  assert_contains "$d/chk2.log" "CLEAN"
  rm -rf "$d"
  log_pass "Done-drift check mirrors the gate: pipe-dropped non-terminal row flips probable-false-done naming it"
}

# --- gate-ac-row-escaped-pipe-blind: canonical AC Status table twin of the ----
# --- lean-table fix above (GitHub #330) ---------------------------------------

test_gateac_done_drift_canonical_pipe_drop() {  # TEST-003 / Spec-AC-02
  log_info "Test: a DONE canonical spec with a pipe-dropped NON-TERMINAL declared row must NOT report CLEAN — the done-drift check mirrors the gate on the canonical table too (TEST-003)..."
  local d
  d="$(setup_iso_repo gateac-driftdrop)"
  cat > "$d/docs/specs/SPEC-7221-driftdrop.md" <<'MD'
---
id: SPEC-7221
type: spec
status: done
links:
  pr: []
---
# Fixture spec SPEC-7221

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | done         | a1b2c3d  | TDD       | —     |
| Spec-AC-02 | second      | implementing | —        | —         | value is a | in the cell |
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > chk.log 2>&1) || true
  assert_contains "$d/chk.log" "NEEDS-TRIAGE"
  assert_contains "$d/chk.log" "probable-false-done"
  grep -qF "Spec-AC-02" "$d/chk.log" || log_fail "drift reason must NAME the invisible non-terminal row Spec-AC-02: $(cat "$d/chk.log")"
  grep -qiF "unparseable" "$d/chk.log" || log_fail "drift reason must flag the row unparseable: $(cat "$d/chk.log")"
  # negative control: reword the pipe out, all rows terminal+evidenced -> CLEAN.
  cat > "$d/docs/specs/SPEC-7221-driftdrop.md" <<'MD'
---
id: SPEC-7221
type: spec
status: done
links:
  pr: []
---
# Fixture spec SPEC-7221

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | a1b2c3d  | TDD       | —     |
| Spec-AC-02 | second      | done   | b2c3d4e  | TDD       | value is safe, no pipes here |
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > chk2.log 2>&1) \
    || log_fail "reworked done canonical spec must be CLEAN under strict: $(cat "$d/chk2.log")"
  assert_contains "$d/chk2.log" "CLEAN"
  rm -rf "$d"
  log_pass "Done-drift check mirrors the gate on the canonical table: pipe-dropped non-terminal row flips probable-false-done naming it"
}

test_gateac_issue330_crosscheck() {  # TEST-004 / Spec-AC-03
  log_info "Test: the GitHub #330 minimal repro run through BOTH spec-lint.mjs --path and docs-audit.mjs --gate must report the SAME row — never disagree (TEST-004)..."
  local d
  d="$(setup_iso_repo gateac-issue330)"
  cp "$PROJECT_ROOT/.aai/scripts/spec-lint.mjs" "$d/.aai/scripts/"
  # Verbatim repro shape from the issue: Spec-AC-01 done, Spec-AC-02 blocked
  # with an escaped pipe inside a test-runner-summary-style Notes cell.
  cat > "$d/docs/specs/SPEC-DRAFT-spec-gate-probe.md" <<'MD'
---
id: spec-gate-probe
type: spec
status: draft
links:
  pr: []
---
# Fixture spec spec-gate-probe

## Acceptance Criteria Status

| Spec-AC    | Description | Status  | Evidence | Review-By | Notes |
|------------|-------------|---------|----------|-----------|-------|
| Spec-AC-01 | first       | done    | a1b2c3d  | TDD       | —     |
| Spec-AC-02 | second      | blocked | —        | —         | counts read `527 passed \| 1 skipped` |
MD
  (cd "$d" && node .aai/scripts/spec-lint.mjs --path docs/specs/SPEC-DRAFT-spec-gate-probe.md > lint.log 2>&1) || true
  assert_contains "$d/lint.log" "ac-row-unparseable"
  grep -qF "Spec-AC-02" "$d/lint.log" || log_fail "spec-lint must name Spec-AC-02 as the unparseable row: $(cat "$d/lint.log")"
  local ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate spec-gate-probe > gate.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] || log_fail "--gate must FAIL on the same repro (RED pre-fix: exit 0 'GATE PASS'), got $ec: $(cat "$d/gate.log")"
  grep -qF "Spec-AC-02" "$d/gate.log" || log_fail "--gate must name the SAME row spec-lint flagged, Spec-AC-02: $(cat "$d/gate.log")"
  assert_not_contains "$d/gate.log" "GATE PASS"
  rm -rf "$d"
  log_pass "spec-lint.mjs and docs-audit.mjs --gate agree on the #330 repro: both name Spec-AC-02, neither claims completeness"
}

# --- RFC-0011 (delta-spec lifecycle) D3: canonical-provenance drift check ------

# Write a canonical doc for $2 (domain) into repo dir $1 with the requirement
# blocks piped on stdin (heading/SHALL/Provenance authored by the caller).
write_canonical_doc() {
  local d="$1" domain="$2"
  mkdir -p "$d/docs/canonical"
  {
    printf -- '---\nid: CANON-%s\ntype: canonical\ndomain: %s\nstatus: accepted\nsources:\n  - docs/_archive/specs/SPEC-old.md\n---\n\n' "$domain" "$domain"
    printf '# Canonical: %s\n\n## Overview / Intent\n\nIntent.\n\n## Requirements\n\n' "$domain"
    cat
    printf '\n## UI\n\nUI.\n'
  } > "$d/docs/canonical/$domain.md"
}

test_delta3_provenance_drift() {  # spec-delta-stage-3 TEST-004 / Spec-AC-02
  local dash="—"
  log_info "Test: docs-audit --check flags untraced/broken canonical provenance; fully-traced is CLEAN (TEST-004)..."

  # (a) drift repo: one untraced (Provenance —), one broken (names a missing
  # spec), one traced (names a scanned spec) requirement.
  local d; d="$(setup_iso_repo prov-drift)"
  cat > "$d/docs/specs/SPEC-0031-trace-target.md" <<'MD'
---
id: SPEC-0031
type: spec
status: accepted
links:
  pr: []
---
# A scanned spec the traced requirement resolves to
MD
  write_canonical_doc "$d" oauth2-login <<MD
### REQ-OAUTH2_LOGIN-001 ${dash} Untraced
The system SHALL do the untraced thing.

Provenance: —

### REQ-OAUTH2_LOGIN-002 ${dash} Broken
The system SHALL do the broken thing.

Provenance: SPEC-9999

### REQ-OAUTH2_LOGIN-003 ${dash} Traced
The system SHALL do the traced thing.

Provenance: SPEC-0031
MD
  if (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > drift.log 2>&1); then
    log_fail "TEST-004: --check --strict must exit 1 when a canonical requirement is untraced/broken"
  fi
  extract_section_h3 "$d/drift.log" "### Canonical provenance drift" > "$d/prov-sec.txt"
  grep -qF "untraced-canonical-requirement" "$d/prov-sec.txt" \
    || log_fail "TEST-004: an empty Provenance must surface untraced-canonical-requirement"
  grep -qF "broken-canonical-provenance" "$d/prov-sec.txt" \
    || log_fail "TEST-004: a Provenance naming a missing spec must surface broken-canonical-provenance"
  grep -F "REQ-OAUTH2_LOGIN-001" "$d/prov-sec.txt" | qgrep -qF "untraced-canonical-requirement" \
    || log_fail "TEST-004: REQ-001 (empty Provenance) must be the untraced finding"
  grep -F "REQ-OAUTH2_LOGIN-002" "$d/prov-sec.txt" | qgrep -qF "broken-canonical-provenance" \
    || log_fail "TEST-004: REQ-002 (SPEC-9999) must be the broken finding"
  # Positive control: the traced requirement is NOT flagged (proves not accept-all).
  if grep -qF "REQ-OAUTH2_LOGIN-003" "$d/prov-sec.txt"; then
    log_fail "TEST-004: the traced REQ-003 (Provenance SPEC-0031, resolvable) must NOT be flagged"
  fi
  rm -rf "$d"

  # (b) fully-traced repo: every requirement resolves -> CLEAN, exit 0.
  d="$(setup_iso_repo prov-clean)"
  cat > "$d/docs/specs/SPEC-0031-trace-target.md" <<'MD'
---
id: SPEC-0031
type: spec
status: accepted
links:
  pr: []
---
# Scanned spec
MD
  write_canonical_doc "$d" oauth2-login <<MD
### REQ-OAUTH2_LOGIN-001 ${dash} Traced
The system SHALL do the traced thing.

Provenance: SPEC-0031
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > clean.log 2>&1) \
    || log_fail "TEST-004: a fully-traced canonical doc must exit 0 (CLEAN): $(cat "$d/clean.log")"
  assert_contains "$d/clean.log" "Canonical provenance drift: 0"
  extract_section_h3 "$d/clean.log" "### Verdict" | qgrep -qF "CLEAN" \
    || log_fail "TEST-004: a fully-traced repo must report the CLEAN verdict"
  rm -rf "$d"
  log_pass "Provenance drift flags untraced/broken, leaves resolvable requirements CLEAN (TEST-004)"
}

test_delta3_empty_canonical_control() {  # spec-delta-stage-3 TEST-005 / Spec-AC-02
  log_info "Test: no docs/canonical/ -> docs-audit --check --strict emits NO provenance finding (real repo stays CLEAN) (TEST-005)..."
  local d; d="$(setup_iso_repo prov-empty)"
  # A clean doc, but deliberately NO docs/canonical/ directory at all.
  cat > "$d/docs/specs/SPEC-0040-ordinary.md" <<'MD'
---
id: SPEC-0040
type: spec
status: accepted
links:
  pr: []
---
# An ordinary open spec; this repo carries no canonical layer
MD
  [[ -d "$d/docs/canonical" ]] && log_fail "TEST-005: control repo must have NO docs/canonical/"
  # Assert ONLY the no-false-positive invariants (true both before and after the
  # drift check ships — this control passes pre-change by construction).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event > empty.log 2>&1) \
    || log_fail "TEST-005: empty-canonical repo must exit 0 (no false positive): $(cat "$d/empty.log")"
  assert_not_contains "$d/empty.log" "untraced-canonical-requirement"
  assert_not_contains "$d/empty.log" "broken-canonical-provenance"
  extract_section_h3 "$d/empty.log" "### Verdict" | qgrep -qF "CLEAN" \
    || log_fail "TEST-005: empty-canonical repo must report CLEAN"
  rm -rf "$d"
  log_pass "Empty/absent docs/canonical/ contributes no provenance finding; repo stays CLEAN (TEST-005)"
}

# --- CHANGE-0027 / SPEC-0039 — probable-false-open drift heuristic (TEST-001..014) ---
#
# Every stanza below shares a canonical POSITIVE CONTROL doc (CHANGE-9001,
# via setup_fo_repo + assert_fo_control_flagged) so a purely-negative
# assertion can never pass vacuously against the UNMODIFIED (pre-feature)
# engine — the same RED-proof idiom used by test_closeout_spec_not_all_done
# elsewhere in this suite. TEST-001 and TEST-009 carry their own positive
# assertions instead (no separate control needed).

# Isolated repo (setup_iso_repo) plus one delivered-but-open doc (implementing,
# CHANGE-9001) that the false-open heuristic must flag. Echoes the repo path.
setup_fo_repo() {
  local name="$1"
  local d; d="$(setup_iso_repo "$name")"
  mkdir -p "$d/docs/issues"
  cat > "$d/docs/issues/CHANGE-9001-fo-control.md" <<'MD'
---
id: CHANGE-9001
type: change
status: implementing
links:
  pr: []
---
# Positive control: delivered but never closed
MD
  (cd "$d" && git add docs/issues/CHANGE-9001-fo-control.md \
    && git commit -qm "docs: intake CHANGE-9001")
  echo shipped > "$d/CONTROL-DELIVERY.md"
  (cd "$d" && git add CONTROL-DELIVERY.md \
    && git commit -qm "feat: deliver CHANGE-9001 to production")
  printf '%s' "$d"
}

assert_fo_control_flagged() {  # $1 = audit log path
  grep -F "CHANGE-9001" "$1" | qgrep -qF "probable-false-open" \
    || log_fail "RED-proof: positive control CHANGE-9001 must be flagged probable-false-open"
}

test_false_open() {
  log_info "Test: pending obligations explain partial delivery without hiding genuine false-open drift..."
  local d id file pending review reason requirement rel verdict rc failures=0
  d="$(setup_fo_repo pending-delivery)"
  for id in valid malformed missing-reason missing-review invalid-review full unknown-ref whole legacy close flush older-reopen newer-reopen progressed-reopen child-reopen overdue; do
    file="SPEC-DRAFT-pending-$id"
    pending=blocked
    review=2099-12-11
    reason='Hosted tenant replay is still required'
    requirement='[]'
    case "$id" in
      malformed) reason='Hosted replay | still required' ;;
      missing-reason) reason='`TBD`' ;;
      missing-review) review='—' ;;
      invalid-review) review='not-a-date' ;;
      full) pending=done; review='—'; reason='—' ;;
      legacy) file=SPEC-5908-legacy; pending=deferred; review='operator:owner manual' ;;
      overdue) review=2000-12-11 ;;
      valid) requirement='[CHANGE-5900, CHANGE-5902, CHANGE-5903, docs/issues/CHANGE-5904-direct.md, CHANGE-5905, CHANGE-5906]' ;;
    esac
    cat > "$d/docs/specs/$file.md" <<MD
---
id: pending-$id
type: spec
status: implementing
links:
  requirement: $requirement
  pr: []
---
# Pending-proof fixture

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | First proof | done | PR #41 | — | — |
| Spec-AC-02 | Tenant proof | $pending | PR #42 | $review | $reason |
MD
  done
  sed -e 's/pending-full/pending-sibling/' -e 's/status: implementing/status: done/' \
    -e 's/^  requirement:.*/  requirement: CHANGE-5905/' "$d/docs/specs/SPEC-DRAFT-pending-full.md" \
    > "$d/docs/specs/SPEC-5915-sibling.md"
  for id in '5900 verified' '5901 unrelated' '5902 unresolved' '5903 parent-only' '5904 direct' '5905 sibling-only' '5906 malformed-own'; do
    read -r file rel <<< "$id"
    printf -- '---\nid: %s-parent\ntype: change\nstatus: implementing\nlinks:\n  pr: []\n---\n# Parent proof fixture\n' \
      "$rel" > "$d/docs/issues/CHANGE-$file-$rel.md"
  done
  cat >> "$d/docs/issues/CHANGE-5906-malformed-own.md" <<'MD'

## Acceptance Criteria Status

| Spec-AC | Description | Status |
| --- | --- | --- |
| Spec-AC-01 | Parent's own unparseable proof | implementing |
MD
  (
    cd "$d"
    git add docs
    git commit -qm 'docs: add pending-delivery fixtures'
    git commit --allow-empty -qm 'feat: deliver pending-valid for CHANGE-5900 CHANGE-5901 CHANGE-5904 CHANGE-5906'
    git commit --allow-empty -qm 'feat: deliver pending-valid-extra for CHANGE-5902'
    git commit --allow-empty -qm 'feat: deliver the linked SPEC-5915 sibling for CHANGE-5905'
    git commit --allow-empty -qm 'fix: complete parent-only-parent; pending-valid-extra is unrelated'
  )
  node --input-type=module - "$d/docs/ai/EVENTS.jsonl" <<'JS'
import { writeFileSync } from 'node:fs';
const record = (day, event, ref, payload) => ({ v: 1, actor: 'fixture', ts: '2026-01-0' + day + 'T00:00:00.000Z', event, ref, payload });
const ac = (ref, payload = { evidence: 'verified proof' }) => record(2, 'ac_evidence', ref, payload);
const close = ref => record(2, 'work_item_closed', ref, { validation: 'pass', code_review: 'pass' });
const reopen = (day, ref) => record(day, 'doc_lifecycle', ref, { from: 'done', to: 'implementing' });
writeFileSync(process.argv[2], [
  ac('pending-valid/Spec-AC-01'), ac('SPEC-5908/Spec-AC-01', { commit: 'abcdef1' }),
  ac('pending-unknown-ref/Spec-AC-010'), ac('pending-whole'),
  close('pending-close'), close('pending-older-reopen'), reopen(1, 'pending-older-reopen'),
  close('pending-newer-reopen'), reopen(3, 'pending-newer-reopen'),
  close('pending-progressed-reopen'), record(3, 'doc_lifecycle', 'pending-progressed-reopen', { from: 'done', to: 'draft' }),
  record(4, 'doc_lifecycle', 'pending-progressed-reopen', { from: 'draft', to: 'implementing' }),
  close('pending-child-reopen'), reopen(3, 'pending-child-reopen/Spec-AC-01'),
].map(row => JSON.stringify(row)).join('\n') + '\n');
JS
  printf '{"date_utc":"2026-01-02","ref_id":"pending-flush","title":"verified work-item flush"}\n' > "$d/docs/ai/METRICS.jsonl"

  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event --list > audit.log)
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  for id in valid legacy newer-reopen progressed-reopen overdue; do
    if grep -Fq "| pending-$id |" "$d/drift-sec.txt"; then
      printf 'Unexpected false-open finding: %s\n' "$id" >&2
      failures=$((failures + 1))
    fi
  done
  for id in pending-malformed pending-missing-reason pending-missing-review pending-invalid-review pending-full \
    pending-unknown-ref pending-whole pending-close pending-flush pending-older-reopen pending-child-reopen \
    unrelated-parent unresolved-parent parent-only-parent sibling-only-parent malformed-own-parent; do
    verdict="$(grep -F "| $id |" "$d/drift-sec.txt" || true)"
    if [[ "$verdict" != *probable-false-open* ]]; then
      printf 'Missing false-open finding: %s\n' "$id" >&2
      failures=$((failures + 1))
    fi
  done
  for id in verified direct; do
    rel="$(basename "$d"/docs/issues/CHANGE-*-"$id".md)"
    (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --list \
      --path "docs/issues/$rel" > "$id.log")
    if ! grep -Fq 'Verdict: CLEAN' "$d/$id.log"; then
      printf 'Scoped audit did not resolve verified child for %s\n' "$id" >&2
      failures=$((failures + 1))
    fi
  done
  for reason in 'pending-valid/Spec-AC-02' 'Hosted tenant replay is still required' '2099-12-11' \
      'partial delivery' 'ac_evidence event' 'AC Status table'; do
    if ! grep -Fq "$reason" "$d/audit.log"; then
      printf 'Missing visible evidence detail: %s\n' "$reason" >&2
      failures=$((failures + 1))
    fi
  done
  rc=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --ac-flip-check pending-valid > ac-flip.log) || rc=$?
  [[ "$rc" == 1 ]] || log_fail "valid pending proof must leave the pre-handoff AC flip guard active"
  assert_contains "$d/ac-flip.log" 'Spec-AC-01'
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs > index.log)
  assert_contains "$d/docs/INDEX.md" '## Overdue reviews (1)'
  assert_contains "$d/docs/INDEX.md" '2000-12-11'
  [[ "$failures" == 0 ]] || log_fail "$failures pending-delivery assertions failed (details in $d)"
  log_pass "Partial signals and pending proof stay visible; genuine drift, AC flip and overdue controls hold"
}

test_change0027_delivery_commit_flags() {  # TEST-001 / Spec-AC-01
  log_info "Test: eligible open doc + later feat: commit mentioning it -> probable-false-open with a cited hash, for every eligible status (TEST-001)..."
  local d; d="$(setup_iso_repo fo-delivery)"
  mkdir -p "$d/docs/issues"
  cat > "$d/docs/issues/CHANGE-5801-fo-draft.md" <<'MD'
---
id: CHANGE-5801
type: change
status: draft
links:
  pr: []
---
# Draft change, delivered but never closed
MD
  cat > "$d/docs/issues/CHANGE-5802-fo-implementing.md" <<'MD'
---
id: CHANGE-5802
type: change
status: implementing
links:
  pr: []
---
# Implementing change, delivered but never closed
MD
  cat > "$d/docs/issues/CHANGE-5803-fo-accepted.md" <<'MD'
---
id: CHANGE-5803
type: change
status: accepted
links:
  pr: []
---
# Accepted change, delivered but never closed
MD
  (cd "$d" && git add docs/issues \
    && git commit -qm "docs: intake CHANGE-5801 CHANGE-5802 CHANGE-5803")
  echo delivered > "$d/DELIVERY.md"
  (cd "$d" && git add DELIVERY.md \
    && git commit -qm "feat: deliver CHANGE-5801 CHANGE-5802 CHANGE-5803 to production")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  for id in CHANGE-5801 CHANGE-5802 CHANGE-5803; do
    grep -F "$id" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
      || log_fail "TEST-001: $id must be flagged probable-false-open"
  done
  local row; row="$(grep -F "CHANGE-5801" "$d/drift-sec.txt" | qhead -1)"
  assert_payload_contains "$row" "delivery commit(s)" "TEST-001: reasons must name the delivery-commit signal"
  assert_payload_line_matches "$row" '[0-9a-f]{7}' "TEST-001: drift row Evidence cell must carry a short commit hash"
  rm -rf "$d"
  log_pass "Delivery-commit signal flags every eligible open status, with a hash cited (TEST-001)"
}

test_change0027_intake_only_not_flagged() {  # TEST-002 / Spec-AC-02
  log_info "Test: doc referenced only by its own feat:-prefixed add-commit is NOT flagged (TEST-002)..."
  local d; d="$(setup_fo_repo fo-intake-only)"
  cat > "$d/docs/issues/CHANGE-5810-intake-only.md" <<'MD'
---
id: CHANGE-5810
type: change
status: draft
links:
  pr: []
---
# Freshly intaken change
MD
  (cd "$d" && git add docs/issues/CHANGE-5810-intake-only.md \
    && git commit -qm "feat: intake CHANGE-5810")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "CHANGE-5810" "$d/drift-sec.txt"; then
    log_fail "TEST-002: own add-commit (even feat:-prefixed) must NOT count as delivery evidence"
  fi
  rm -rf "$d"
  log_pass "Own add-commit never counts as delivery evidence, even when feat:-prefixed (TEST-002)"
}

test_change0027_nondelivery_mentions_not_flagged() {  # TEST-003 / Spec-AC-02
  log_info "Test: later docs:/merge-subject mentions only do NOT flag (TEST-003)..."
  local d; d="$(setup_fo_repo fo-nondelivery)"
  cat > "$d/docs/issues/CHANGE-5811-docs-only.md" <<'MD'
---
id: CHANGE-5811
type: change
status: implementing
links:
  pr: []
---
# Change mentioned only in non-delivery commits
MD
  (cd "$d" && git add docs/issues/CHANGE-5811-docs-only.md \
    && git commit -qm "docs: add CHANGE-5811 fixture")
  printf '\nnote\n' >> "$d/docs/issues/CHANGE-5811-docs-only.md"
  (cd "$d" && git add docs/issues/CHANGE-5811-docs-only.md \
    && git commit -qm "docs: update CHANGE-5811 notes")
  (cd "$d" && git commit --allow-empty -qm "Merge pull request #1 from origin/CHANGE-5811-branch")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "CHANGE-5811" "$d/drift-sec.txt"; then
    log_fail "TEST-003: docs:/merge-subject mentions must NOT count as delivery evidence"
  fi
  rm -rf "$d"
  log_pass "docs: and merge-subject mentions never count as delivery evidence (TEST-003)"
}

test_change0027_sibling_numbered_boundary() {  # TEST-004 / Spec-AC-03
  log_info "Test: CHANGE-030 open, feat: ... CHANGE-0301 -> CHANGE-030 not flagged (TEST-004)..."
  local d; d="$(setup_fo_repo fo-sibling-numbered)"
  cat > "$d/docs/issues/CHANGE-030-sibling.md" <<'MD'
---
id: CHANGE-030
type: change
status: draft
links:
  pr: []
---
# Sibling-prone numbered id
MD
  (cd "$d" && git add docs/issues/CHANGE-030-sibling.md \
    && git commit -qm "docs: add CHANGE-030 fixture")
  echo shipped > "$d/OTHER-DELIVERY.md"
  (cd "$d" && git add OTHER-DELIVERY.md \
    && git commit -qm "feat: ship CHANGE-0301 unrelated work")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "CHANGE-030" "$d/drift-sec.txt"; then
    log_fail "TEST-004: CHANGE-0301 mention must NOT satisfy sibling CHANGE-030 (boundary D4)"
  fi
  rm -rf "$d"
  log_pass "Numbered sibling-ID boundary respected: CHANGE-0301 does not satisfy CHANGE-030 (TEST-004)"
}

test_change0027_sibling_slug_boundary() {  # TEST-005 / Spec-AC-03
  log_info "Test: slug id not matched inside a longer sibling slug mention (TEST-005)..."
  local d; d="$(setup_fo_repo fo-sibling-slug)"
  cat > "$d/docs/specs/SPEC-DRAFT-delta-merge.md" <<'MD'
---
id: delta-merge
type: spec
status: implementing
links:
  pr: []
---
# Slug-id draft, sibling-prone
MD
  (cd "$d" && git add docs/specs/SPEC-DRAFT-delta-merge.md \
    && git commit -qm "docs: add delta-merge draft fixture")
  echo shipped > "$d/SIBLING-DELIVERY.md"
  (cd "$d" && git add SIBLING-DELIVERY.md \
    && git commit -qm "feat: ship delta-merge-stage-3 fully")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "delta-merge" "$d/drift-sec.txt"; then
    log_fail "TEST-005: delta-merge-stage-3 mention must NOT satisfy sibling slug delta-merge (boundary D4)"
  fi
  rm -rf "$d"
  log_pass "Slug sibling-ID boundary respected: delta-merge-stage-3 does not satisfy delta-merge (TEST-005)"
}

test_change0027_ac_evidence_event_flags() {  # TEST-006 / Spec-AC-04
  log_info "Test: ac_evidence event (rolled-up ref) flags; event named in reasons (TEST-006)..."
  local d; d="$(setup_fo_repo fo-ac-evidence)"
  cat > "$d/docs/issues/CHANGE-5812-ac-evidence.md" <<'MD'
---
id: CHANGE-5812
type: change
status: accepted
links:
  pr: []
---
# Change with delivery proven only by an ac_evidence event
MD
  (cd "$d" && git add docs/issues/CHANGE-5812-ac-evidence.md \
    && git commit -qm "docs: add CHANGE-5812 fixture")
  (cd "$d" && node .aai/scripts/append-event.mjs --event ac_evidence \
    --ref CHANGE-5812/delivered-subtask --evidence "shipped" > /dev/null)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  grep -F "CHANGE-5812" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-006: CHANGE-5812 must be flagged via the ac_evidence signal"
  grep -F "CHANGE-5812" "$d/drift-sec.txt" | qgrep -qF "ac_evidence event" \
    || log_fail "TEST-006: reasons must name the ac_evidence event signal"
  rm -rf "$d"
  log_pass "ac_evidence event (rolled-up ref) flags the doc; event named in reasons (TEST-006)"
}

test_change0027_ac_table_signal() {  # TEST-007 / Spec-AC-05
  log_info "Test: fully terminal evidenced AC table flags; non-terminal control does not (TEST-007)..."
  local d; d="$(setup_fo_repo fo-ac-table)"
  cat > "$d/docs/specs/SPEC-5820-terminal-table.md" <<'MD'
---
id: SPEC-5820
type: spec
status: accepted
links:
  pr: []
---
# Accepted spec whose AC table is already fully terminal + evidenced

## Acceptance Criteria Status

| Spec-AC    | Description | Status    | Evidence | Review-By | Notes |
|------------|-------------|-----------|----------|-----------|-------|
| Spec-AC-01 | first       | done      | a1b2c3d  | —         | —     |
| Spec-AC-02 | second      | deferred  | —        | —         | —     |
MD
  cat > "$d/docs/specs/SPEC-5821-partial-table.md" <<'MD'
---
id: SPEC-5821
type: spec
status: accepted
links:
  pr: []
---
# Accepted spec whose AC table is still partially open (control)

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | done         | a1b2c3d  | —         | —     |
| Spec-AC-02 | second      | implementing | —        | —         | —     |
MD
  (cd "$d" && git add docs/specs && git commit -qm "docs: add SPEC-5820 SPEC-5821 fixtures")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  grep -F "SPEC-5820" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-007: fully terminal evidenced AC table must flag SPEC-5820"
  grep -F "SPEC-5820" "$d/drift-sec.txt" | qgrep -qF "AC Status table fully terminal with evidence" \
    || log_fail "TEST-007: reasons must name the AC-table signal"
  if grep -qF "SPEC-5821" "$d/drift-sec.txt"; then
    log_fail "TEST-007: a non-terminal AC table must NOT trigger the false-open AC-table signal"
  fi
  rm -rf "$d"
  log_pass "Fully terminal evidenced AC table flags; non-terminal table stays unflagged (TEST-007)"
}

test_change0027_digest_and_event() {  # TEST-008 / Spec-AC-06 (SEAM-2)
  log_info "Test: digest row + False-open summary + NEEDS-TRIAGE; EVENTS.jsonl carries the false-open count (TEST-008)..."
  local d; d="$(setup_fo_repo fo-digest)"
  (cd "$d" && node .aai/scripts/docs-audit.mjs > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  assert_contains "$d/audit.log" "False-open: 1"
  extract_section_h3 "$d/audit.log" "### Verdict" | qgrep -qF "NEEDS-TRIAGE" \
    || log_fail "TEST-008: any false-open doc must flip the overall verdict to NEEDS-TRIAGE"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"event":"docs_audit"' \
    || log_fail "TEST-008: last EVENTS line must be a docs_audit event"
  tail -1 "$d/docs/ai/EVENTS.jsonl" | qgrep -qF '"false_open":1' \
    || log_fail "TEST-008: docs_audit payload must carry the false-open count"
  rm -rf "$d"
  log_pass "Digest carries the false-open row + summary + NEEDS-TRIAGE; event payload carries the count (TEST-008)"
}

test_change0027_precedence_over_stale() {  # TEST-009 / Spec-AC-07
  log_info "Test: stale AND delivered -> probable-false-open; stale only -> probable-stale-open unchanged (TEST-009)..."
  local d; d="$(setup_iso_repo fo-precedence)"
  mkdir -p "$d/docs/issues"
  cat > "$d/docs/issues/CHANGE-5830-stale-delivered.md" <<'MD'
---
id: CHANGE-5830
type: change
status: implementing
links:
  pr: []
---
# Stale-aged AND delivery-evidenced (must upgrade to false-open)
MD
  cat > "$d/docs/issues/CHANGE-5831-stale-only.md" <<'MD'
---
id: CHANGE-5831
type: change
status: implementing
links:
  pr: []
---
# Stale-aged, no delivery evidence (must stay probable-stale-open)
MD
  (cd "$d" && git add docs/issues \
    && GIT_COMMITTER_DATE="2026-01-15T10:00:00Z" GIT_AUTHOR_DATE="2026-01-15T10:00:00Z" \
       git commit -qm "docs: add CHANGE-5830 CHANGE-5831 fixtures")
  # A backdated delivery commit for CHANGE-5830 ONLY — old enough that, absent
  # the false-open upgrade, its own mention-age would ALSO exceed
  # stale_after_days (default 90d), proving this is a genuine D5 precedence
  # upgrade, not merely a recency artifact.
  echo shipped > "$d/OLD-DELIVERY.md"
  (cd "$d" && git add OLD-DELIVERY.md \
    && GIT_COMMITTER_DATE="2026-01-20T10:00:00Z" GIT_AUTHOR_DATE="2026-01-20T10:00:00Z" \
       git commit -qm "feat: deliver CHANGE-5830 to production")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  grep -F "CHANGE-5830" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-009: stale-AND-delivered doc must upgrade to probable-false-open"
  if grep -F "CHANGE-5830" "$d/drift-sec.txt" | qgrep -qF "probable-stale-open"; then
    log_fail "TEST-009: stale-AND-delivered doc must NOT stay probable-stale-open"
  fi
  grep -F "CHANGE-5831" "$d/drift-sec.txt" | qgrep -qF "probable-stale-open" \
    || log_fail "TEST-009: stale-only doc (no delivery evidence) must keep probable-stale-open exactly as today"
  rm -rf "$d"
  log_pass "False-open takes precedence over stale-open; undelivered stale docs unchanged (TEST-009)"
}

test_change0027_frozen_draft_probe() {  # TEST-011 / Spec-AC-08
  log_info "Test: frozen-in-body draft: evidenced -> flagged; unevidenced -> aligned/tracked-open (TEST-011)..."
  local d; d="$(setup_fo_repo fo-frozen-draft)"
  cat > "$d/docs/specs/SPEC-5840-frozen-evidenced.md" <<'MD'
---
id: SPEC-5840
type: spec
status: draft
links:
  pr: []
---
# Frozen-in-body draft, already delivered

📋 SPEC-FROZEN: true
MD
  cat > "$d/docs/specs/SPEC-5841-frozen-unevidenced.md" <<'MD'
---
id: SPEC-5841
type: spec
status: draft
links:
  pr: []
---
# Frozen-in-body draft, not yet delivered (control)

📋 SPEC-FROZEN: true
MD
  (cd "$d" && git add docs/specs && git commit -qm "docs: add SPEC-5840 SPEC-5841 fixtures")
  echo shipped > "$d/FROZEN-DELIVERY.md"
  (cd "$d" && git add FROZEN-DELIVERY.md \
    && git commit -qm "feat: ship SPEC-5840 fully")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --list --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  grep -F "SPEC-5840" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-011: a delivery-evidenced frozen-in-body draft must be flagged (D6)"
  if grep -qF "SPEC-5841" "$d/drift-sec.txt"; then
    log_fail "TEST-011: an unevidenced frozen-in-body draft must NOT be flagged"
  fi
  grep -F "SPEC-5841" "$d/audit.log" | qgrep -qF "frozen" \
    || log_fail "TEST-011: unevidenced frozen-in-body draft must keep its byte-identical frozen classification"
  rm -rf "$d"
  log_pass "Frozen-in-body drafts checked: delivered flags, unevidenced stays aligned/tracked-open (TEST-011)"
}

test_change0027_ac_table_tdd_log_only_not_flagged() {  # TEST-015 / Spec-AC-07
  log_info "Test: in-flight spec — AC table completed by TDD, evidenced ONLY by same-session TDD proof logs, no delivering commit/event -> stays aligned, NOT probable-false-open (TEST-015)..."
  local d; d="$(setup_fo_repo fo-tdd-log-only)"
  cat > "$d/docs/specs/SPEC-5850-inflight-tdd-only.md" <<'MD'
---
id: SPEC-5850
type: spec
status: draft
links:
  pr: []
---
# In-flight spec: AC table completed by TDD, not yet delivered

📋 SPEC-FROZEN: true

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-fixture-test001.log | TDD | — |
| Spec-AC-02 | second      | done   | TEST-002 green — docs/ai/tdd/green-20260101T000000Z-fixture-test002.log | TDD | — |
MD
  (cd "$d" && git add docs/specs/SPEC-5850-inflight-tdd-only.md \
    && git commit -qm "docs: add SPEC-5850 in-flight fixture")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --list --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "SPEC-5850" "$d/drift-sec.txt"; then
    log_fail "TEST-015: an in-flight spec whose AC table is evidenced only by same-session TDD proof logs must NOT be flagged probable-false-open without a corroborating delivery commit or ac_evidence event"
  fi
  grep -F "SPEC-5850" "$d/audit.log" | qgrep -qF "frozen" \
    || log_fail "TEST-015: in-flight frozen-in-body draft must keep its byte-identical frozen classification"
  rm -rf "$d"
  log_pass "In-flight spec with TDD-log-only AC evidence stays aligned, not false-open — no regression on the audit's own repo (TEST-015)"
}

test_change0027_index_seam() {  # TEST-012 / Spec-AC-09 (SEAM-1)
  log_info "Test: generate-docs-index.mjs renders the false-open row + D9 suggested step (TEST-012)..."
  local d; d="$(setup_fo_repo fo-index-seam)"
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs > index.log 2>&1) \
    || log_fail "TEST-012: generate-docs-index.mjs failed: $(cat "$d/index.log")"
  local audit="$d/docs/INDEX.audit.md"
  assert_file "$audit"
  assert_contains "$audit" "probable-false-open"
  grep -F "CHANGE-9001" "$audit" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-012: INDEX.audit.md must carry the false-open row for CHANGE-9001"
  assert_contains "$audit" "confirm delivery, then run close ceremony"
  rm -rf "$d"
  log_pass "generate-docs-index.mjs (SEAM-1) renders the false-open row with the D9 suggested step (TEST-012)"
}

test_change0027_quick_mode_skips_probe() {  # TEST-013 / Spec-AC-07
  log_info "Test: --quick digest carries no false-open probe/row (TEST-013)..."
  local d; d="$(setup_fo_repo fo-quick)"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --quick > quick.log 2>&1) || true
  assert_contains "$d/quick.log" "Mode: quick"
  assert_not_contains "$d/quick.log" "probable-false-open"
  # The summary count field itself is always printed (symmetric with the
  # pre-existing Stale: 0 behavior in quick mode) — it must read zero because
  # the probe never ran, not because the field is hidden.
  assert_contains "$d/quick.log" "False-open: 0"
  # Positive control: the SAME fixture flags under a full run (proves --quick
  # really is skipping the probe, not merely a fixture that never triggers it).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > full.log 2>&1) || true
  assert_fo_control_flagged "$d/full.log"
  rm -rf "$d"
  log_pass "--quick skips the false-open probe entirely; full run on the same fixture flags it (TEST-013)"
}

test_change0027_doc_surfaces_mention_false_open() {  # TEST-014 / Spec-AC-09
  log_info "Test: USER_GUIDE.md verdict list + SKILL.md description mention false-open (TEST-014)..."
  assert_contains "$PROJECT_ROOT/docs/USER_GUIDE.md" "probable-false-open"
  assert_contains "$PROJECT_ROOT/.claude/skills/aai-docs-audit/SKILL.md" "false-open"
  log_pass "USER_GUIDE.md and SKILL.md both mention the false-open verdict (TEST-014)"
}

# --- CHANGE-0028 / SPEC-docs-audit-d2-evidence-hardening — D2(b)/D2(c)
# delivery-evidence hardening (TEST-001..011) --------------------------------
#
# Every positive-firing stanza below shares the CHANGE-9001 positive control
# (via setup_fo_repo + assert_fo_control_flagged, SPEC-0039 precedent) so a
# purely-negative assertion can never pass vacuously against the unmodified
# engine.

test_change0028_mixed_cell_git_hash_flags() {  # TEST-001 / Spec-AC-01
  log_info "Test: mixed Evidence cell (TDD log + git-verified commit hash) flags via AC-table signal (TEST-001)..."
  local d; d="$(setup_fo_repo fo028-hash)"
  # A commit whose hash gets cited in the mixed Evidence cell below.
  echo "delivery" > "$d/HASH-DELIVERY.md"
  (cd "$d" && git add HASH-DELIVERY.md && git commit -qm "chore: unrelated delivery commit for hash citation")
  local hash; hash="$(cd "$d" && git rev-parse --short=10 HEAD)"
  cat > "$d/docs/specs/SPEC-5860-mixed-hash.md" <<MD
---
id: SPEC-5860
type: spec
status: accepted
links:
  pr: []
---
# Accepted spec with a mixed TDD-log + hash Evidence cell

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-fixture.log; delivered ${hash} | — | — |
MD
  (cd "$d" && git add docs/specs/SPEC-5860-mixed-hash.md && git commit -qm "docs: add SPEC-5860 fixture")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  grep -F "SPEC-5860" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-001: mixed TDD-log + git-verified hash Evidence cell must flag via AC-table signal"
  grep -F "SPEC-5860" "$d/drift-sec.txt" | qgrep -qF "AC Status table fully terminal with evidence" \
    || log_fail "TEST-001: reasons must name the AC-table signal"
  rm -rf "$d"
  log_pass "Mixed TDD-log + git-verified commit hash Evidence cell flags via AC-table signal (TEST-001)"
}

test_change0028_mixed_cell_pr_ref_flags() {  # TEST-002 / Spec-AC-02
  log_info "Test: mixed Evidence cells with PR #N and /pull/N URL citations flag via AC-table signal (TEST-002)..."
  local d; d="$(setup_fo_repo fo028-pr)"
  cat > "$d/docs/specs/SPEC-5861-mixed-pr.md" <<'MD'
---
id: SPEC-5861
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec with mixed TDD-log + PR-reference Evidence cells

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-a.log; landed via PR #91 | — | — |
| Spec-AC-02 | second      | done   | TEST-002 green — docs/ai/tdd/green-20260101T000000Z-b.log; see https://example.com/goodwind-cz/aai/pull/91 | — | — |
MD
  (cd "$d" && git add docs/specs/SPEC-5861-mixed-pr.md && git commit -qm "docs: add SPEC-5861 fixture")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  grep -F "SPEC-5861" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-002: mixed TDD-log + PR-reference Evidence cell must flag via AC-table signal"
  rm -rf "$d"
  log_pass "Mixed TDD-log + PR reference Evidence cells flag via AC-table signal (TEST-002)"
}

test_change0028_mixed_cell_prose_not_flagged() {  # TEST-003 / Spec-AC-04
  log_info "Test: mixed Evidence cell TDD-log + non-delivery prose only stays unflagged (guard control, TEST-003)..."
  local d; d="$(setup_fo_repo fo028-prose)"
  cat > "$d/docs/specs/SPEC-5862-mixed-prose.md" <<'MD'
---
id: SPEC-5862
type: spec
status: accepted
links:
  pr: []
---
# Accepted spec whose Evidence cell mixes a TDD log with non-delivery prose

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-c.log; re-verified locally, looks good | — | — |
MD
  (cd "$d" && git add docs/specs/SPEC-5862-mixed-prose.md && git commit -qm "docs: add SPEC-5862 fixture")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "SPEC-5862" "$d/drift-sec.txt"; then
    log_fail "TEST-003: TDD-log + non-delivery prose Evidence cell must NOT flag (precision guard)"
  fi
  rm -rf "$d"
  log_pass "Mixed TDD-log + non-delivery prose Evidence cell stays unflagged (TEST-003)"
}

test_change0028_mixed_cell_unresolvable_hash_not_flagged() {  # TEST-004 / Spec-AC-04
  log_info "Test: mixed Evidence cell TDD-log + hash-shaped token absent from git stays unflagged (git-verify guard, TEST-004)..."
  local d; d="$(setup_fo_repo fo028-badhash)"
  cat > "$d/docs/specs/SPEC-5863-mixed-badhash.md" <<'MD'
---
id: SPEC-5863
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec whose Evidence cell mixes a TDD log with a nonexistent hash-shaped token

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-d.log; commit abcdef1 | — | — |
MD
  (cd "$d" && git add docs/specs/SPEC-5863-mixed-badhash.md && git commit -qm "docs: add SPEC-5863 fixture")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "SPEC-5863" "$d/drift-sec.txt"; then
    log_fail "TEST-004: TDD-log + unresolvable hash-shaped token Evidence cell must NOT flag (git-verify guard)"
  fi
  rm -rf "$d"
  log_pass "Mixed TDD-log + unresolvable hash-shaped token Evidence cell stays unflagged (TEST-004)"
}

test_change0028_spec0039_verbatim_replica_not_flagged() {  # TEST-005 / Spec-AC-03
  log_info "Test: verbatim replica of SPEC-0039's real Spec-AC-07 Evidence cell stays unflagged (TEST-005)..."
  local d; d="$(setup_fo_repo fo028-replica)"
  cat > "$d/docs/specs/SPEC-5864-replica.md" <<'MD'
---
id: SPEC-5864
type: spec
status: accepted
links:
  pr: []
---
# Accepted spec replicating SPEC-0039's real Spec-AC-07 Evidence cell verbatim

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-07 | existing verdicts unchanged; quick skips; D5 precedence  | done    | TEST-009/010/013/015 green — docs/ai/tdd/green-20260716T233008Z-change0027-remediation-full-suite.log (115 PASS, full suite incl. real-repo-CLEAN regressions); repo audit re-verified CLEAN post-fix (`node .aai/scripts/docs-audit.mjs --check --strict --no-event` exit 0) | TDD | Remediation CHANGE-0027: TEST-015 added (in-flight-spec no-regression control) |
MD
  (cd "$d" && git add docs/specs/SPEC-5864-replica.md && git commit -qm "docs: add SPEC-5864 fixture")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "SPEC-5864" "$d/drift-sec.txt"; then
    log_fail "TEST-005: verbatim replica of SPEC-0039's real Spec-AC-07 Evidence cell must NOT flag"
  fi
  rm -rf "$d"
  log_pass "Verbatim replica of SPEC-0039's real Spec-AC-07 Evidence cell stays unflagged (TEST-005)"
}

test_change0028_arm_b_fileid_ac_evidence_flags() {  # TEST-006 / Spec-AC-05
  log_info "Test: ac_evidence event ref matching fileId (not frontmatter id) with hash-shaped payload.commit fires Arm B (TEST-006)..."
  local d; d="$(setup_fo_repo fo028-armb)"
  cat > "$d/docs/specs/SPEC-5865-armb-fileid.md" <<'MD'
---
id: armb-legacy-slug
type: spec
status: accepted
links:
  pr: []
---
# Accepted spec whose frontmatter id differs from its numbered filename
MD
  (cd "$d" && git add docs/specs/SPEC-5865-armb-fileid.md \
    && git commit -qm "docs: add SPEC-5865 fixture")
  (cd "$d" && node .aai/scripts/append-event.mjs --event ac_evidence \
    --ref SPEC-5865/Spec-AC-01 --commit a1b2c3d4e5 > /dev/null)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  grep -F "armb-legacy-slug" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-006: Arm B (fileId-ref ac_evidence with hash payload) must flag the doc (armb-legacy-slug)"
  grep -F "armb-legacy-slug" "$d/drift-sec.txt" | qgrep -qF "ac_evidence event" \
    || log_fail "TEST-006: reasons must name the ac_evidence event signal"
  rm -rf "$d"
  log_pass "Arm B: fileId-ref ac_evidence event with hash-shaped payload.commit fires (TEST-006)"
}

test_change0028_arm_b_inflight_discriminator_guard() {  # TEST-007 / Spec-AC-06
  log_info "Test: Arm B in-flight discriminator rejects validation-window payload.commit and evidence-only payload (guard control, TEST-007)..."
  local d; d="$(setup_fo_repo fo028-armb-guard)"
  cat > "$d/docs/specs/SPEC-5866-armb-guard.md" <<'MD'
---
id: armb-guard-slug
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec whose fileId-ref ac_evidence events are validation-window/evidence-only
MD
  (cd "$d" && git add docs/specs/SPEC-5866-armb-guard.md \
    && git commit -qm "docs: add SPEC-5866 fixture")
  (cd "$d" && node .aai/scripts/append-event.mjs --event ac_evidence \
    --ref SPEC-5866/Spec-AC-01 --commit "validation-20260101T000000Z re-verified PASS (full suite green)" > /dev/null)
  (cd "$d" && node .aai/scripts/append-event.mjs --event ac_evidence \
    --ref SPEC-5866/Spec-AC-02 --evidence "shipped" > /dev/null)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  if grep -qF "armb-guard-slug" "$d/drift-sec.txt"; then
    log_fail "TEST-007: Arm B must NOT fire for a validation-window payload.commit or an evidence-only payload"
  fi
  rm -rf "$d"
  log_pass "Arm B in-flight discriminator rejects validation-window and evidence-only payloads (TEST-007)"
}

test_change0028_arm_c_work_item_closed_flags() {  # TEST-008 / Spec-AC-07
  log_info "Test: work_item_closed event fires unconditionally for either id candidate — fileId ref AND slug-id ref (TEST-008)..."
  local d; d="$(setup_fo_repo fo028-armc)"
  cat > "$d/docs/specs/SPEC-5867-armc-fileid-ref.md" <<'MD'
---
id: armc-fileid-slug
type: spec
status: accepted
links:
  pr: []
---
# Accepted spec closed via a fileId-ref work_item_closed event
MD
  cat > "$d/docs/specs/SPEC-5868-armc-slugid-ref.md" <<'MD'
---
id: armc-slugid-slug
type: spec
status: accepted
links:
  pr: []
---
# Accepted spec closed via a slug-id-ref work_item_closed event
MD
  (cd "$d" && git add docs/specs/SPEC-5867-armc-fileid-ref.md docs/specs/SPEC-5868-armc-slugid-ref.md \
    && git commit -qm "docs: add SPEC-5867 SPEC-5868 fixtures")
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed \
    --ref SPEC-5867 --validation pass --code-review pass > /dev/null)
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed \
    --ref armc-slugid-slug --validation pass --code-review pass > /dev/null)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  grep -F "armc-fileid-slug" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-008: work_item_closed fileId-ref must flag the doc (armc-fileid-slug)"
  grep -F "armc-fileid-slug" "$d/drift-sec.txt" | qgrep -qF "work_item_closed event" \
    || log_fail "TEST-008: reasons must name the work_item_closed event signal (fileId ref)"
  grep -F "armc-slugid-slug" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-008: work_item_closed slug-id-ref must flag the doc (armc-slugid-slug)"
  grep -F "armc-slugid-slug" "$d/drift-sec.txt" | qgrep -qF "work_item_closed event" \
    || log_fail "TEST-008: reasons must name the work_item_closed event signal (slug-id ref)"
  rm -rf "$d"
  log_pass "work_item_closed event fires unconditionally for both fileId-ref and slug-id-ref forms (TEST-008)"
}

test_change0028_real_repo_clean() {  # TEST-009 / Spec-AC-08
  log_info "Test: real-repo docs-audit stays CLEAN with zero false-open verdicts after D2 hardening (TEST-009)..."
  live_audit "$TEST_DIR/c0028-audit.log" --check --strict --no-event \
    || log_fail "real-repo docs-audit --check --strict must exit 0: $(tail -5 "$TEST_DIR/c0028-audit.log")"
  # SPEC-0057: see test_spec0006_no_regression_real_repo's comment — the
  # real-repo Verdict line now correctly reads NEEDS-TRIAGE (3 pre-existing,
  # tracked, verdict-only duplicate-doc-id collisions, unrelated to
  # false-open); assert the hard-gate signal this stanza actually guards
  # instead. False-open: 0 (below) remains this test's real regression proof.
  assert_contains "$TEST_DIR/c0028-audit.log" "Orphans (need triage): 0"
  assert_not_contains "$TEST_DIR/c0028-audit.log" "CHECK FAILED"
  assert_contains "$TEST_DIR/c0028-audit.log" "False-open: 0"
  if grep -qF "probable-false-open" "$TEST_DIR/c0028-audit.log"; then
    log_fail "TEST-009: real-repo audit must carry zero probable-false-open verdicts (SPEC-0039 and all in-flight docs must stay unflagged)"
  fi
  log_pass "Real-repo audit stays CLEAN with zero false-open verdicts (TEST-009)"
}

test_change0028_userguide_mentions_work_item_closed() {  # TEST-011 / Spec-AC-10
  log_info "Test: USER_GUIDE.md probable-false-open bullet (specifically) names the work_item_closed event (TEST-011)..."
  # Scoped to the probable-false-open bullet's own lines (up to the next
  # top-level bullet) — USER_GUIDE.md already mentions work_item_closed
  # elsewhere (the missing-close-telemetry bullet), so a whole-file grep
  # would pass vacuously and not prove THIS bullet was updated (D8).
  local bullet
  bullet="$(awk '/^- `probable-false-open`/{flag=1} flag{print} flag && /^- `probable-partial`/{exit}' "$PROJECT_ROOT/docs/USER_GUIDE.md")"
  assert_payload_contains "$bullet" "work_item_closed" "TEST-011: the probable-false-open bullet itself must name the work_item_closed event"
  log_pass "USER_GUIDE.md probable-false-open bullet names the work_item_closed event (TEST-011)"
}

# --- false-open-metrics-and-supersession (#133 METRICS arm + #134 supersession) ---
#
# Both stanzas reuse setup_fo_repo's positive control (CHANGE-9001, flagged via
# a real delivery commit) as the RED-proof anchor, so the negative guardrail
# assertions can never pass vacuously against the UNMODIFIED engine — the same
# idiom the SPEC-0039 stanzas above use. Every fixture is synthetic (a throwaway
# doc plus a synthetic METRICS.jsonl line and/or a synthetic doc_lifecycle
# event): the real upstream corpus has zero open docs and proves nothing here.

test_fometrics_flush_arm() {  # TEST-001 / Spec-AC-01 (+ Spec-AC-03 garble sub-case)
  log_info "Test: METRICS.jsonl flush record flags an open intake by slug id (a); fileId-only (c) + no-match (b) + garbled lines (d) do NOT flag (TEST-001)..."
  local d; d="$(setup_fo_repo fo-metrics-arm)"
  # (a) flushed intake, frontmatter id == fileId, ONLY proof is the METRICS line
  cat > "$d/docs/issues/CHANGE-5830-flush-a.md" <<'MD'
---
id: CHANGE-5830
type: change
status: draft
links:
  pr: []
---
# Flushed intake whose only delivery proof is the METRICS ledger
MD
  # (b) same shape, NO matching flush line -> must stay unflagged (guardrail)
  cat > "$d/docs/issues/CHANGE-5831-noflush.md" <<'MD'
---
id: CHANGE-5831
type: change
status: draft
links:
  pr: []
---
# Intake with no ledger flush record
MD
  # (c) numbered file whose frontmatter slug id (flush-fileid-slug) DIFFERS from
  # its numbered fileId (CHANGE-5832); the METRICS record is keyed by the
  # numbered fileId. The arm must key on the slug id ONLY, so this must NOT flag
  # (SPEC-0054 "Problem #2" — a numbered STATE ref coinciding with a doc's
  # filename must not falsely flag it; asserted independently by metrics TEST-020).
  cat > "$d/docs/issues/CHANGE-5832-flush-fileid.md" <<'MD'
---
id: flush-fileid-slug
type: change
status: draft
links:
  pr: []
---
# Numbered filename whose slug id differs from the METRICS ref_id (fileId)
MD
  (cd "$d" && git add docs/issues \
    && git commit -qm "docs: intake CHANGE-5830 CHANGE-5831 CHANGE-5832")
  # (d) METRICS.jsonl carries a `#`-comment preamble AND one unparseable line
  mkdir -p "$d/docs/ai"
  cat > "$d/docs/ai/METRICS.jsonl" <<'JSONL'
# AAI Metrics Ledger — append-only, one JSON object per line (JSONL format)
#
{"date_utc":"2026-07-20","ref_id":"CHANGE-5830","title":"flushed a"}
{ this line is deliberately not valid json and must be skipped, never thrown
{"date_utc":"2026-07-20","ref_id":"CHANGE-5832","title":"flushed via fileId"}
{"timestamp":"2026-07-20T00:00:00Z","event":"worktree_create","ref_id":"CHANGE-5831","path":"/tmp/worktree"}
JSONL
  local rc=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || rc=$?
  # (d) fail-closed: a comment header + garbled line must NOT throw
  [[ "$rc" -eq 0 ]] \
    || log_fail "TEST-001(d): docs-audit must complete without throwing on comment/garbled METRICS lines (rc=$rc): $(tail -5 "$d/audit.log")"
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  # (a) id match -> flagged, with a reason naming the flush/METRICS signal
  grep -F "CHANGE-5830" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-001(a): CHANGE-5830 must be flagged via the METRICS flush record"
  grep -F "CHANGE-5830" "$d/drift-sec.txt" | qgrep -qF "flush record" \
    || log_fail "TEST-001(a): reasons must name the flush-record (METRICS) signal, distinct from the four existing reasons"
  # (c) fileId-ONLY match (slug id differs) -> must NOT flag (key on slug id,
  # never the numbered filename; SPEC-0054 Problem #2 / metrics TEST-020)
  if grep -qF "flush-fileid-slug" "$d/drift-sec.txt"; then
    log_fail "TEST-001(c): a METRICS ref_id matching only the numbered fileId (CHANGE-5832) must NOT flag the slug-id doc (SPEC-0054 Problem #2)"
  fi
  # (b) worktree lifecycle telemetry is not a flush; (d) garbled lines are inert.
  if grep -qF "CHANGE-5831" "$d/drift-sec.txt"; then
    log_fail "TEST-001(b): a doc with no METRICS flush line must NOT be flagged by the METRICS arm"
  fi
  rm -rf "$d"
  log_pass "METRICS flush arm flags by slug id (a); fileId-only (c), no-match (b) + garbled/comment lines (d) stay unflagged (TEST-001)"
}

test_fometrics_supersession() {  # TEST-002 / Spec-AC-02
  log_info "Test: newer doc_lifecycle reopen supersedes delivery evidence (e); older reopen (f) + no reopen (g) still flag (TEST-002)..."
  local d; d="$(setup_fo_repo fo-supersession)"
  # (e) delivered via work_item_closed, THEN reopened (reopen ts > close ts)
  cat > "$d/docs/specs/SPEC-5840-reopened-newer.md" <<'MD'
---
id: SPEC-5840
type: spec
status: implementing
links:
  pr: []
---
# Delivered, then legitimately reopened with a NEWER lifecycle event
MD
  # (f) reopened BEFORE the delivery evidence (reopen ts < close ts) -> still flags
  cat > "$d/docs/specs/SPEC-5841-reopened-older.md" <<'MD'
---
id: SPEC-5841
type: spec
status: implementing
links:
  pr: []
---
# A reopen that predates the delivery evidence must NOT suppress
MD
  # (g) delivered, left open, NO doc_lifecycle event at all -> still flags
  cat > "$d/docs/specs/SPEC-5842-no-reopen.md" <<'MD'
---
id: SPEC-5842
type: spec
status: accepted
links:
  pr: []
---
# Delivered but left open with no reopen event (genuine false-open)
MD
  # (h) METRICS-ONLY delivery + a reopen OLDER than the flush -> STILL flags.
  # The flush record's date_utc must be able to timestamp the delivery; a doc
  # whose only evidence is a flush that POSTDATES the reopen must not be
  # superseded (#133 x #134 interaction).
  cat > "$d/docs/issues/CHANGE-5850-metrics-older-reopen.md" <<'MD'
---
id: CHANGE-5850
type: change
status: draft
links:
  pr: []
---
# Flush-only delivery whose flush postdates a stale reopen
MD
  # (h-boundary) METRICS-only delivery + a SAME-DAY flush+reopen -> STILL flags.
  # date_utc is day-granular while the reopen carries a full ISO ts; a same-day
  # reopen must NOT be treated as strictly newer than the flush (conservative:
  # only a strictly-later-day reopen supersedes a flush).
  cat > "$d/docs/issues/CHANGE-5851-metrics-sameday.md" <<'MD'
---
id: CHANGE-5851
type: change
status: draft
links:
  pr: []
---
# Flush-only delivery reopened the same UTC day as the flush
MD
  (cd "$d" && git add docs/specs docs/issues \
    && git commit -qm "docs: intake SPEC-5840 SPEC-5841 SPEC-5842 CHANGE-5850 CHANGE-5851")
  # Synthetic flush ledger: CHANGE-5850's flush is 30 days in the FUTURE of the
  # reopen (emitted below at real now); CHANGE-5851's flush is the reopen's own
  # UTC day. Dates computed at run time so the fixture never expires.
  local fo_today fo_future
  fo_today="$(date -u +%Y-%m-%d)"
  fo_future="$(node -e 'console.log(new Date(Date.now()+30*864e5).toISOString().slice(0,10))')"
  mkdir -p "$d/docs/ai"
  {
    printf '# synthetic flush ledger for supersession boundary cases\n'
    printf '{"date_utc":"%s","ref_id":"CHANGE-5850","title":"flush postdates the reopen"}\n' "$fo_future"
    printf '{"date_utc":"%s","ref_id":"CHANGE-5851","title":"same-day flush and reopen"}\n' "$fo_today"
  } > "$d/docs/ai/METRICS.jsonl"
  # (e) close FIRST, then reopen -> latest doc_lifecycle is newer than the close
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed \
    --ref SPEC-5840 --validation pass --code-review pass > /dev/null)
  sleep 1
  (cd "$d" && node .aai/scripts/append-event.mjs --event doc_lifecycle \
    --ref SPEC-5840 --from done --to implementing > /dev/null)
  # (f) reopen FIRST, then close -> the reopen is OLDER than the delivery evidence
  (cd "$d" && node .aai/scripts/append-event.mjs --event doc_lifecycle \
    --ref SPEC-5841 --from done --to implementing > /dev/null)
  sleep 1
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed \
    --ref SPEC-5841 --validation pass --code-review pass > /dev/null)
  # (g) close only, no lifecycle event
  (cd "$d" && node .aai/scripts/append-event.mjs --event work_item_closed \
    --ref SPEC-5842 --validation pass --code-review pass > /dev/null)
  # (h) + (h-boundary) reopens emitted at real now (older than the future flush,
  # same day as the same-day flush) via the real writer
  (cd "$d" && node .aai/scripts/append-event.mjs --event doc_lifecycle \
    --ref CHANGE-5850 --from done --to implementing > /dev/null)
  (cd "$d" && node .aai/scripts/append-event.mjs --event doc_lifecycle \
    --ref CHANGE-5851 --from done --to implementing > /dev/null)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  # (e) newer reopen supersedes the work_item_closed evidence -> NOT flagged
  if grep -qF "SPEC-5840" "$d/drift-sec.txt"; then
    log_fail "TEST-002(e): a NEWER doc_lifecycle reopen must supersede delivery evidence (SPEC-5840 must NOT be flagged)"
  fi
  # (f) reopen older than delivery evidence -> STILL flagged
  grep -F "SPEC-5841" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-002(f): a reopen OLDER than the delivery evidence must NOT suppress (SPEC-5841 must STILL flag)"
  # (g) no reopen event at all -> STILL flagged (supersession never blinds a genuine false-open)
  grep -F "SPEC-5842" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-002(g): a delivered doc left open with NO reopen event must STILL flag (SPEC-5842)"
  # (h) METRICS-only delivery + reopen OLDER than the flush -> STILL flagged
  grep -F "CHANGE-5850" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-002(h): METRICS-only evidence with a reopen OLDER than the flush must STILL flag (CHANGE-5850)"
  # (h-boundary) same-day flush + reopen -> STILL flagged (day-granular flush not beaten by a same-day ts)
  grep -F "CHANGE-5851" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-002(h-boundary): a same-day flush+reopen must STILL flag (CHANGE-5851)"
  rm -rf "$d"
  log_pass "Newer reopen supersedes (e); older (f), no-reopen (g), METRICS-only older reopen (h) + same-day boundary still flag (TEST-002)"
}

test_fometrics_supersession_delivery_arms() {  # TEST-002 / Spec-AC-02 (i, j, k)
  log_info "Test: supersession deliveryTs covers the commit + AC-table arms; fail-closed when un-timestampable (i, j, k)..."
  local d; d="$(setup_fo_repo fo-superarms)"
  mkdir -p "$d/docs/ai"
  # (i) reopened THEN commit-delivered (commit NEWER than reopen) -> STILL flagged
  cat > "$d/docs/specs/SPEC-5860-reopen-then-commit.md" <<'MD'
---
id: SPEC-5860
type: spec
status: implementing
links:
  pr: []
---
# Reopened, then delivered by a LATER commit (commit date > reopen ts)
MD
  # (j) commit-delivered THEN reopened (reopen strictly NEWER than commit) -> NOT flagged
  cat > "$d/docs/specs/SPEC-5861-commit-then-reopen.md" <<'MD'
---
id: SPEC-5861
type: spec
status: implementing
links:
  pr: []
---
# Delivered, then legitimately reopened AFTER the commit (reopen ts > commit date)
MD
  # (k) AC-table-only evidence (D2c: terminal + evidenced, no event/commit/flush)
  # + a reopen -> STILL flagged (delivery is genuinely un-timestampable)
  cat > "$d/docs/specs/SPEC-5862-actable-only.md" <<'MD'
---
id: SPEC-5862
type: spec
status: accepted
links:
  pr: []
---
# Un-timestampable AC-table delivery evidence, reopened

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence                            | Review-By | Notes |
|------------|-------------|--------|-------------------------------------|-----------|-------|
| Spec-AC-01 | only        | done   | shipped in prod, see release notes  | —         | —     |
MD
  (cd "$d" && git add docs/specs \
    && git commit -qm "docs: intake SPEC-5860 SPEC-5861 SPEC-5862")
  # Delivery commits with EXPLICIT committer dates: %cI is second-granular, so
  # a real-clock commit could tie the reopen ts within a second and flake.
  # Fixed past dates keep (i)/(j) ordering deterministic and non-expiring.
  echo s860 > "$d/D860.md"
  (cd "$d" && git add D860.md \
    && GIT_AUTHOR_DATE="2025-06-01T00:00:00Z" GIT_COMMITTER_DATE="2025-06-01T00:00:00Z" \
       git commit -qm "feat: deliver SPEC-5860 to production")
  echo s861 > "$d/D861.md"
  (cd "$d" && git add D861.md \
    && GIT_AUTHOR_DATE="2025-03-01T00:00:00Z" GIT_COMMITTER_DATE="2025-03-01T00:00:00Z" \
       git commit -qm "feat: deliver SPEC-5861 to production")
  # Hand-written doc_lifecycle reopens with controlled ts (synthetic ledger):
  #   SPEC-5860 reopen 2025-03-01 < commit 2025-06-01  -> (i) still flags
  #   SPEC-5861 reopen 2025-06-01 > commit 2025-03-01  -> (j) supersedes
  #   SPEC-5862 reopen 2025-06-01, no dated delivery    -> (k) still flags
  {
    printf '{"v":1,"ts":"2025-03-01T00:00:00.000Z","actor":"test","event":"doc_lifecycle","ref":"SPEC-5860","payload":{"from":"done","to":"implementing"}}\n'
    printf '{"v":1,"ts":"2025-06-01T00:00:00.000Z","actor":"test","event":"doc_lifecycle","ref":"SPEC-5861","payload":{"from":"done","to":"implementing"}}\n'
    printf '{"v":1,"ts":"2025-06-01T00:00:00.000Z","actor":"test","event":"doc_lifecycle","ref":"SPEC-5862","payload":{"from":"done","to":"implementing"}}\n'
  } >> "$d/docs/ai/EVENTS.jsonl"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  # (i) commit newer than reopen -> STILL flagged
  grep -F "SPEC-5860" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-002(i): reopen THEN newer commit-delivery must STILL flag (SPEC-5860 — commit date must feed deliveryTs)"
  # (j) reopen strictly newer than commit -> NOT flagged (proves commit dates are used)
  if grep -qF "SPEC-5861" "$d/drift-sec.txt"; then
    log_fail "TEST-002(j): a reopen strictly newer than the delivery commit must supersede (SPEC-5861 must NOT be flagged)"
  fi
  # (k) un-timestampable AC-table evidence + reopen -> STILL flagged (fail-closed)
  grep -F "SPEC-5862" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
    || log_fail "TEST-002(k): un-timestampable AC-table evidence must STILL flag on any reopen (SPEC-5862)"
  rm -rf "$d"
  log_pass "Supersession deliveryTs covers commit dates (i, j) and fail-closes on un-timestampable AC-table evidence (k) (TEST-002 i-k)"
}

# --- spec-five-old-follow-ups D2: talk about a reopened document is no delivery ---

# fo_commit_at <repo> <date> <subject> [path...]: one line added to every path.
fo_commit_at() {
  local d="$1" day="$2" subject="$3" p
  shift 3
  for p in "$@"; do
    mkdir -p "$d/$(dirname "$p")"
    printf '\n%s\n' "$subject" >> "$d/$p"
    (cd "$d" && git add -- "$p")
  done
  (cd "$d" && GIT_AUTHOR_DATE="${day}T00:00:00Z" GIT_COMMITTER_DATE="${day}T00:00:00Z" \
    git commit -q --allow-empty -m "$subject")
}

# fo_reopened <repo> <id> <from>: the reopen event of 2025-06-01.
fo_reopened() {
  printf '{"v":1,"ts":"2025-06-01T00:00:00.000Z","actor":"test","event":"doc_lifecycle","ref":"%s","payload":{"from":"%s","to":"implementing"}}\n' \
    "$2" "$3" >> "$1/docs/ai/EVENTS.jsonl"
}

# fo_doc <repo> <id>: an open change document.
fo_doc() {
  printf -- '---\nid: %s\ntype: change\nstatus: implementing\nlinks:\n  pr: []\n---\n# Reopened fixture\n' \
    "$2" > "$1/docs/issues/CHANGE-DRAFT-$2.md"
  (cd "$1" && git add "docs/issues/CHANGE-DRAFT-$2.md" && git commit -qm "docs: intake $2")
}

# fo_delivered_and_reopened <repo> <id...>
fo_delivered_and_reopened() {
  local d="$1" id
  shift
  for id in "$@"; do
    fo_doc "$d" "$id"
    fo_commit_at "$d" 2025-03-01 "feat: deliver $id" "src-$id.js"
    fo_reopened "$d" "$id" done
  done
}

# fo_drift <repo> -> drift-sec.txt of a fresh audit, the positive control checked.
fo_drift() {
  (cd "$1" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$1/audit.log"
  extract_section_h3 "$1/audit.log" "### Drift report" > "$1/drift-sec.txt"
}

test_3379_talk_about_a_reopened_document() {  # Spec-AC-02
  log_info "Test: a commit that changes only records does not arm probable-false-open again after a reopen (TEST-3379)..."
  local d id; d="$(setup_fo_repo fo-talk)"
  fo_delivered_and_reopened "$d" talk-ledger talk-empty talk-twice
  fo_commit_at "$d" 2025-07-01 "chore(close): disclose that talk-ledger was reopened" \
    docs/issues/CHANGE-DRAFT-talk-ledger.md docs/ai/decisions.jsonl docs/INDEX.md "docs/ai/reviews/čeština.md"
  fo_commit_at "$d" 2025-07-01 "chore: talk-empty is open again"
  fo_commit_at "$d" 2025-07-01 "chore: suppress the finding on talk-twice" docs/ai/reviews/note.md
  fo_commit_at "$d" 2025-07-02 "fix(docs): say once more that talk-twice is open" docs/issues/CHANGE-DRAFT-talk-twice.md
  # Never delivered: rejected, taken up again, then only talked about.
  fo_doc "$d" talk-from-rejected
  fo_reopened "$d" talk-from-rejected rejected
  fo_commit_at "$d" 2025-07-01 "chore: take talk-from-rejected up again" docs/issues/CHANGE-DRAFT-talk-from-rejected.md
  fo_drift "$d"
  for id in talk-ledger talk-empty talk-twice talk-from-rejected; do
    if grep -qF "| $id | probable-false-open |" "$d/drift-sec.txt"; then
      log_fail "TEST-3379: $id was only talked about after its reopen and must not be flagged: $(grep -F "| $id |" "$d/drift-sec.txt")"
    fi
  done
  rm -rf "${d:?}"
  log_pass "TEST-3379: talk about a reopened document raises no finding"
}

test_3380_delivery_after_a_reopen_is_found() {  # Spec-AC-03
  log_info "Test: a real delivery after a reopen, or without one, is still probable-false-open (TEST-3380)..."
  local d id; d="$(setup_fo_repo fo-real)"
  fo_delivered_and_reopened "$d" real-code real-product real-mixed real-yaml real-closed real-then-talk
  fo_commit_at "$d" 2025-07-01 "fix: finish real-code" src/a.js
  fo_commit_at "$d" 2025-07-01 "feat: finish real-product" docs/product/thing.md
  fo_commit_at "$d" 2025-07-01 "feat: finish real-mixed" docs/issues/CHANGE-DRAFT-real-mixed.md docs/ai/decisions.jsonl src/b.js
  fo_commit_at "$d" 2025-07-01 "chore: switch real-yaml on" docs/ai/merge-policy.yaml
  fo_commit_at "$d" 2025-07-01 "chore: close real-closed" docs/issues/CHANGE-DRAFT-real-closed.md
  printf '{"v":1,"ts":"2025-07-01T00:00:00.000Z","actor":"test","event":"work_item_closed","ref":"real-closed","payload":{"validation":"pass","code_review":"pass"}}\n' \
    >> "$d/docs/ai/EVENTS.jsonl"
  fo_commit_at "$d" 2025-07-01 "fix: finish real-then-talk" src/c.js
  fo_commit_at "$d" 2025-07-02 "chore: real-then-talk is reopened, says the ledger" docs/ai/decisions.jsonl
  # Never reopened: a commit that changes only records counts, as before.
  fo_doc "$d" real-never-reopened
  fo_commit_at "$d" 2025-07-01 "chore: deliver real-never-reopened" docs/issues/CHANGE-DRAFT-real-never-reopened.md
  # Reopened and talked about, but its acceptance table says delivered.
  cat > "$d/docs/specs/SPEC-DRAFT-real-table.md" <<'MD'
---
id: real-table
type: spec
status: accepted
links:
  pr: []
---
# Delivery evidence without a date

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence                           | Review-By | Notes |
|------------|-------------|--------|------------------------------------|-----------|-------|
| Spec-AC-01 | only        | done   | shipped in prod, see release notes | —         | —     |
MD
  (cd "$d" && git add docs/specs && git commit -qm "docs: intake real-table")
  fo_reopened "$d" real-table done
  fo_commit_at "$d" 2025-07-01 "chore: real-table is open again" docs/ai/decisions.jsonl
  fo_drift "$d"
  for id in real-code real-product real-mixed real-yaml real-closed real-then-talk real-never-reopened real-table; do
    grep -F "| $id |" "$d/drift-sec.txt" | qgrep -qF "probable-false-open" \
      || log_fail "TEST-3380: $id is delivered but open and must be flagged"
  done
  rm -rf "${d:?}"
  log_pass "TEST-3380: a delivered document that is still open is found after a reopen as well"
}

test_3386_five_old_follow_ups_docs() {  # Spec-AC-09
  log_info "Test: the docs of spec-five-old-follow-ups state the new behaviour (TEST-3386)..."
  local file text flat
  while IFS='|' read -r file text; do
    flat="$(tr '\n' ' ' < "$PROJECT_ROOT/$file" | tr -s ' ')"
    [[ "$flat" == *"$text"* ]] || log_fail "TEST-3386: $file must say: $text"
  done <<'ROWS'
docs/USER_GUIDE.md|After a reopen, a commit that changes only records does not count
docs/product/telemetry.md|the same command when runs are recorded but the flush refuses them
docs/product/autonomy-setting.md|A recorded `worktree` decision is never replaced by `inline`
docs/product/tests-audit.md|A test file that is no shell file is always kept as `suspect`
CHANGELOG.md|(five-old-follow-ups)
ROWS
  log_pass "TEST-3386: user guide, product docs and changelog state the new behaviour"
}

# --- SPEC-0057 / ISSUE-0014 — duplicate frontmatter doc-id detection (TEST-101..104) ---

setup_dupid_fixture() {
  log_info "Setting up duplicate-doc-id fixture (SPEC-0057)..."
  mkdir -p "$TEST_DIR/docs/dupid"
  cd "$TEST_DIR"

  # TEST-101 positive control: a spec + an issue sharing one frontmatter id
  # (mirrors the motivating bug — a spec created without the `spec-` prefix
  # colliding with its own intake's slug).
  cat > docs/dupid/SPEC-9401-collision.md <<'MD'
---
id: dupid-collision-x
type: spec
status: draft
links:
  pr: []
---
# Spec sharing an id with its own intake (the motivating bug)
MD
  cat > docs/dupid/ISSUE-9401-collision.md <<'MD'
---
id: dupid-collision-x
type: issue
status: draft
links:
  pr: []
---
# Issue sharing an id with its spec
MD

  # Multi-writer case (SPEC-0057 edge case: 3+ carriers in one group) — proves
  # the Count column and grouping are not hardcoded to exactly two carriers.
  cat > docs/dupid/SPEC-9402-triple-a.md <<'MD'
---
id: dupid-collision-triple
type: spec
status: draft
links:
  pr: []
---
# First of three docs sharing one id
MD
  cat > docs/dupid/ISSUE-9402-triple-b.md <<'MD'
---
id: dupid-collision-triple
type: issue
status: draft
links:
  pr: []
---
# Second of three docs sharing one id
MD
  cat > docs/dupid/CHANGE-9402-triple-c.md <<'MD'
---
id: dupid-collision-triple
type: change
status: draft
links:
  pr: []
---
# Third of three docs sharing one id
MD

  git add docs/dupid && git commit -qm "test: duplicate-doc-id fixtures (SPEC-0057)"
  log_pass "Duplicate-doc-id fixture ready"
}

setup_dupid_clean_fixture() {
  log_info "Setting up duplicate-doc-id negative-control fixture (SPEC-0057)..."
  mkdir -p "$TEST_DIR/docs/dupid-clean"
  cd "$TEST_DIR"

  # Negative control (Spec-AC-02): a correctly `spec-`-prefixed change+spec
  # pair — change id X, spec id spec-X — has two DISTINCT effective ids and
  # must never be flagged.
  cat > docs/dupid-clean/CHANGE-9410-cleanpair.md <<'MD'
---
id: dupid-cleanpair
type: change
status: draft
links:
  pr: []
---
# Change (the intake side of a correctly prefixed pair)
MD
  cat > docs/dupid-clean/SPEC-9410-cleanpair.md <<'MD'
---
id: spec-dupid-cleanpair
type: spec
status: draft
links:
  requirement: dupid-cleanpair
  pr: []
---
# Spec (correctly spec-prefixed; distinct effective id from its intake)
MD

  # Slug-vs-fileId of the SAME doc (structural exclusion, Spec-AC-02a): the
  # frontmatter id differs from this doc's own numbered fileId (SPEC-9411).
  # One docs[] record, one effective id — never a self-collision.
  cat > docs/dupid-clean/SPEC-9411-sluginfo.md <<'MD'
---
id: dupid-standalone-slug
type: spec
status: draft
links:
  pr: []
---
# Slug id differs from this doc's own numbered fileId (SPEC-9411) — not a duplicate
MD

  git add docs/dupid-clean && git commit -qm "test: duplicate-doc-id negative-control fixture (SPEC-0057)"
  log_pass "Duplicate-doc-id negative-control fixture ready"
}

test_spec0057_duplicate_id_flagged() {  # TEST-101 / Spec-AC-01
  log_info "Test: two docs sharing one frontmatter id are flagged, naming id + both paths; verdict NEEDS-TRIAGE (TEST-101)..."
  run_audit --no-event --path docs/dupid > "$TEST_DIR/dupid.log"
  assert_contains "$TEST_DIR/dupid.log" "### Duplicate doc ids"
  grep -F "dupid-collision-x" "$TEST_DIR/dupid.log" | qgrep -qF "SPEC-9401-collision.md" \
    || log_fail "TEST-101: duplicate-doc-id row must name id dupid-collision-x + SPEC-9401 path"
  grep -F "dupid-collision-x" "$TEST_DIR/dupid.log" | qgrep -qF "ISSUE-9401-collision.md" \
    || log_fail "TEST-101: duplicate-doc-id row must name id dupid-collision-x + ISSUE-9401 path"
  # multi-writer (3 carriers): the Count column reflects 3, not hardcoded to 2
  grep -F "dupid-collision-triple" "$TEST_DIR/dupid.log" | qgrep -qF "| 3 |" \
    || log_fail "TEST-101: a 3-carrier group must report Count 3"
  assert_contains "$TEST_DIR/dupid.log" "Verdict: NEEDS-TRIAGE"
  log_pass "Duplicate frontmatter id flagged with id + all carrying paths (TEST-101)"
}

test_spec0057_no_false_positive() {  # TEST-102 / Spec-AC-02
  log_info "Test: unique-id corpus incl. spec-prefixed pair + slug-vs-fileId doc -> zero findings, CLEAN (TEST-102)..."
  run_audit --no-event --path docs/dupid-clean > "$TEST_DIR/dupid-clean.log"
  assert_contains "$TEST_DIR/dupid-clean.log" "### Duplicate doc ids: 0"
  assert_contains "$TEST_DIR/dupid-clean.log" "Verdict: CLEAN"
  log_pass "Unique-id corpus reports zero duplicate-doc-id findings (TEST-102)"
}

test_spec0057_check_exit_code_unchanged() {  # TEST-103 / Spec-AC-03
  log_info "Test: duplicate-doc-id is verdict-only, not hardFail — --check exits 0 on a duplicate-bearing fixture (TEST-103)..."
  run_audit --check --no-event --path docs/dupid > "$TEST_DIR/dupid-check.log" \
    || log_fail "TEST-103: --check must exit 0 on a duplicate-doc-id-only fixture (verdict-only, not hardFail)"
  assert_contains "$TEST_DIR/dupid-check.log" "### Duplicate doc ids"
  log_pass "Duplicate-doc-id detection is verdict-only; --check exit code unchanged (TEST-103)"
}

test_spec0057_real_repo_known_collisions() {  # TEST-104 / Spec-AC-04
  log_info "Test: real repo is free of duplicate-doc-id collisions after remediation; --check --strict exits 0 (TEST-104)..."
  # The 3 legacy collisions SPEC-0057's detector originally surfaced
  # (prompt-diet-byte-budget-true-up, secrets-preflight-env-multiline,
  # spec-lint-duplicate-ac-id — specs created without the spec- prefix) were
  # remediated (ISSUE-0015: spec ids -> spec-<slug> + telemetry backfill). This
  # control now guards that the detector runs on the real repo and finds NONE.
  live_audit "$TEST_DIR/s57-real.log" --no-event \
    || log_fail "real-repo docs-audit must exit 0: $(tail -5 "$TEST_DIR/s57-real.log")"
  assert_contains "$TEST_DIR/s57-real.log" "### Duplicate doc ids: 0"
  live_audit "$TEST_DIR/s57-check.log" --check --strict --no-event \
    || log_fail "TEST-104: real-repo --check --strict must exit 0: $(tail -10 "$TEST_DIR/s57-check.log")"
  log_pass "Real repo has zero duplicate-doc-id collisions post-remediation; CI exit 0 (TEST-104)"
}

test_pdcm_product_family_repo_wide_clean() {  # spec-product-docs-capability-model TEST-011 / Spec-AC-04
  log_info "Test: post-migration docs/product/ is scanned and CLEAN; all open product docs preserve current/draft lifecycle and tracked-open/aligned verdict (spec-product-docs-capability-model TEST-011)..."
  # Scope the CLEAN assertion to docs/product — NOT the whole repo. A repo-wide
  # --check would transiently include THIS ride's own draft spec as a
  # probable-false-open (terminal AC table, status:draft) until its close
  # ceremony flips it to done; that close-timing artifact is unrelated to the
  # product-docs change and must not make the suite red in the review window
  # (Code Review finding). docs/product is the surface this AC is actually about.
  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --path docs/product > "$TEST_DIR/pdcm-repo-check.log" 2>&1) \
    || log_fail "TEST-011: --check --strict --path docs/product must exit 0 with product docs scanned: $(tail -20 "$TEST_DIR/pdcm-repo-check.log")"
  assert_contains "$TEST_DIR/pdcm-repo-check.log" "Verdict: CLEAN"

  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --list --no-event --path docs/product > "$TEST_DIR/pdcm-list.log" 2>&1) \
    || log_fail "TEST-011: --list --path docs/product must exit 0: $(cat "$TEST_DIR/pdcm-list.log")"
  # Derive the expected count from disk — never hardcode: every new
  # user_visible capability adds a product doc (this ride's own dogfood doc
  # made it 13), and a hardcoded pin would break on each addition.
  local expected
  expected=$(ls "$PROJECT_ROOT"/docs/product/*.md 2>/dev/null | wc -l | tr -d ' ')
  assert_contains "$TEST_DIR/pdcm-list.log" "Scanned: $expected docs"
  # Product prose may be prepared before delivery. Verify each actual lifecycle
  # status without promoting a draft or weakening the class/alignment checks.
  PRODUCT_ROOT="$PROJECT_ROOT" PRODUCT_LIST="$TEST_DIR/pdcm-list.log" node --input-type=module <<'PRODUCT_LIFECYCLE'
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {pathToFileURL} from 'node:url';
const root=process.env.PRODUCT_ROOT;
const {parseFrontmatter}=await import(pathToFileURL(path.join(root,'.aai/scripts/lib/docs-model.mjs')));
const rows=fs.readFileSync(process.env.PRODUCT_LIST,'utf8').split('\n').filter(l=>l.startsWith('| ')).map(l=>l.split('|').slice(1,-1).map(c=>c.trim()));
function verify(row,fm){
  assert.ok(['current','draft'].includes(fm.status),'unsupported open product lifecycle '+fm.status);
  assert.equal(row[1],'tracked-open');assert.equal(row[2],fm.status);assert.equal(row[3],'aligned');
}
for(const file of fs.readdirSync(path.join(root,'docs/product')).filter(f=>f.endsWith('.md'))){
 const rel='docs/product/'+file,fm=parseFrontmatter(fs.readFileSync(path.join(root,rel),'utf8'));
 const found=rows.filter(r=>r[5]===rel);assert.equal(found.length,1,'exactly one classified row for '+rel);
 verify(found[0],fm);
 // Negative controls keep misclassification and a false lifecycle promotion fatal.
 const drift=found[0].slice();drift[3]='probable-partial';assert.throws(()=>verify(drift,fm));
 const mislabeled=found[0].slice();mislabeled[2]=fm.status==='draft'?'current':'draft';assert.throws(()=>verify(mislabeled,fm));
}
console.log('TEST-011 PASS every product preserves its actual current/draft lifecycle and strict tracked-open/aligned verdict');
PRODUCT_LIFECYCLE

  log_pass "docs/product CLEAN + scanned; all $expected product docs tracked-open/aligned (spec-product-docs-capability-model TEST-011)"
}

test_pdci_validation_gate_delegation() {  # prompt-dedup-canonical-includes spec TEST-003 / Spec-AC-02
  log_info "Test: VALIDATION AC gate names docs-audit.mjs --gate for the mechanical checks AND retains Rule 3 (repo-wide overdue) + Rule 4-anti-cheat (14-day-future) prose (TEST-003)..."
  local v="$PROJECT_ROOT/.aai/VALIDATION.prompt.md"
  [[ -f "$v" ]] || log_fail "TEST-003: VALIDATION.prompt.md not found"

  grep -qF "MECHANICAL CHECKS" "$v" \
    || log_fail "TEST-003: VALIDATION AC gate must carry a MECHANICAL CHECKS block delegating Rules 1/2/4-format to the script"
  grep -qF "no LLM re-derivation" "$v" \
    || log_fail "TEST-003: MECHANICAL CHECKS block must state the script is authoritative (no LLM re-derivation)"
  sed -n '/^AC STATUS GATE/,/^PROCESS$/p' "$v" | qgrep -qE 'docs-audit\.mjs --gate' \
    || log_fail "TEST-003: VALIDATION AC gate must name a mandatory docs-audit.mjs --gate <ref> invocation ahead of PASS"
  # the old per-rule restatement of the Rule 1/2 block-PASS message templates
  # must be GONE (the script now owns the mechanical derivation).
  grep -qF 'mark it done|deferred|blocked|rejected before claiming PASS' "$v" \
    && log_fail "TEST-003: VALIDATION must not re-derive Rule 1's block-PASS message inline (delegated to --gate)"
  grep -qF 'is done but Evidence is empty; add commit SHA or RUN_ID' "$v" \
    && log_fail "TEST-003: VALIDATION must not re-derive Rule 2's block-PASS message inline (delegated to --gate)"
  # Rules 3 / 4-anti-cheat (NOT computed by the script) must survive as prose.
  grep -qi "overdue" "$v" \
    || log_fail "TEST-003: VALIDATION must retain the Rule 3 repo-wide overdue-review prose"
  grep -qi "global interrupt" "$v" \
    || log_fail "TEST-003: VALIDATION must retain the Rule 3 'global interrupt' framing"
  grep -q "14 days" "$v" \
    || log_fail "TEST-003: VALIDATION must retain the Rule 4 anti-cheat 14-day-future prose"
  grep -qi "anti-cheat" "$v" \
    || log_fail "TEST-003: VALIDATION must retain the Rule 4 anti-cheat clause naming"
  log_pass "VALIDATION delegates Rules 1/2/4-format to --gate (old inline messages gone); retains Rule 3 + Rule 4-anti-cheat prose (TEST-003)"
}

test_pdci_gate_characterization_temporal_gap() {  # prompt-dedup-canonical-includes spec TEST-004 / Spec-AC-02
  log_info "Test: characterization guard -- --gate PASSES a spec with a PAST Review-By and a <14-day-future Review-By on deferred/blocked rows (proves Rules 3/4-anti-cheat are non-delegable) (TEST-004)..."
  local d near_future
  d="$(setup_iso_repo pdci-temporal-char)"
  near_future="$(date -u -v+5d +%Y-%m-%d 2>/dev/null || date -u -d '+5 days' +%Y-%m-%d)"
  cat > "$d/docs/specs/SPEC-1300-temporal-char.md" <<MD
---
id: SPEC-1300
type: spec
status: implementing
links:
  pr: []
---
# Temporal characterization fixture (past + near-future Review-By)

## Acceptance Criteria Status

| Spec-AC    | Description        | Status   | Evidence | Review-By    | Notes |
|------------|---------------------|----------|----------|--------------|-------|
| Spec-AC-01 | overdue review      | deferred | a1b2c3d  | 2020-01-01   | —     |
| Spec-AC-02 | near-future review  | blocked  | b2c3d4e  | $near_future | —     |
MD
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-1300 > gchar.log 2>&1) \
    || log_fail "TEST-004: --gate must PASS a PAST-Review-By + <14-day-future-Review-By spec (script computes zero date-vs-today comparison; proves Rules 3/4-anti-cheat cannot be delegated, so VALIDATION prose retention is justified): $(cat "$d/gchar.log")"
  rm -rf "$d"
  log_pass "Characterization guard: --gate does not enforce the temporal rules; VALIDATION prose retention for Rules 3/4-anti-cheat is justified (TEST-004)"
}


# --- TEST-U01 (fix/umbrella-false-open) — umbrella marker suppresses the probe,
# visibly. A deliberately-open multi-phase parent (frontmatter umbrella: true)
# with child-delivery commits mentioning its ref must NOT be flagged
# probable-false-open, TEST-U01 (was recurring operator toil: re-suppress after every
# child delivery), the summary must carry the umbrella count, and the SAME doc
# WITHOUT the marker stays flagged (the heuristic itself is untouched).
test_umbrella_marker_suppresses_visibly() {
  log_info "Test: umbrella: true suppresses false-open visibly; unmarked control still flagged (TEST-U01)..."
  local d; d="$(setup_fo_repo umbrella-marker)"
  mkdir -p "$d/docs/rfc"
  cat > "$d/docs/rfc/RFC-9002-umbrella-parent.md" <<'MD'
---
id: RFC-9002
type: rfc
status: implementing
umbrella: true
links:
  pr: []
---
# Multi-phase parent: phases deliver over months, deliberately open
MD
  (cd "$d" && git add docs/rfc && git commit -qm "docs: intake RFC-9002")
  echo phase1 > "$d/PHASE1.md"
  (cd "$d" && git add PHASE1.md && git commit -qm "feat: deliver RFC-9002 phase 1")
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > umb.log 2>&1) || true
  # umbrella parent NOT flagged
  if grep -F "RFC-9002" "$d/umb.log" | qgrep -qF "probable-false-open"; then
    log_fail "TEST-U01: umbrella-marked parent must not be flagged probable-false-open"
  fi
  # suppression is VISIBLE and NAMES the doc, not just a count
  grep -F "Umbrella (deliberately open" "$d/umb.log" | qgrep -qF "RFC-9002" \
    || log_fail "TEST-U01: summary must NAME the suppressed umbrella (visible suppression)"
  # unmarked control in the SAME repo stays flagged (heuristic untouched)
  assert_fo_control_flagged "$d/umb.log"
  # --quick recognizes the marker too (bot review: quick counts must match)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --quick --no-event > umb-quick.log 2>&1) || true
  grep -qF "Umbrella (deliberately open" "$d/umb-quick.log" \
    || log_fail "TEST-U01: --quick must recognize the umbrella marker"
  # AC-003: a repo WITHOUT umbrella docs emits NO umbrella line (byte-compat)
  local d2; d2="$(setup_fo_repo umbrella-none)"
  (cd "$d2" && node .aai/scripts/docs-audit.mjs --no-event > none.log 2>&1) || true
  if grep -qF "Umbrella (deliberately open" "$d2/none.log"; then
    log_fail "TEST-U01: umbrella-free repo must not emit the umbrella line"
  fi
  rm -rf "$d" "$d2"
  log_pass "Umbrella marker suppresses visibly + named + quick-aware; control flagged; none-line clean (TEST-U01)"
}

# --- TEST-U02 (CHANGE docs-ai-canon) — non-canonical DIRECT children of docs/ai/
# are enumerated against the vendored .aai/system/DOCS_AI_CANON.list and surfaced
# with a deterministic per-item remediation hint. Two live incidents in two days
# drove this: an invented docs/ai/validation/ (since canonicalized, CHANGE-0118)
# and an invented docs/ai/hitl/ (HITL decisions belong in docs/decisions/). Both
# leaked as untracked noise and were found only by the operator, by hand.
# REPORT-ONLY: the class never flips the verdict or the exit code — detection is
# the prevention, not a new gate.
setup_canon_repo() {
  local name="$1"
  local d; d="$(setup_iso_repo "$name")"
  mkdir -p "$d/.aai/system"
  cp "$PROJECT_ROOT/.aai/system/DOCS_AI_CANON.list" "$d/.aai/system/DOCS_AI_CANON.list"
  printf '%s' "$d"
}

test_docsaicanon_classes() {  # TEST-U02
  log_info "Test: rogue docs/ai children flagged with hints; extra-list allows; clean/absent quiet; --quick sees it (TEST-U02)..."
  local d; d="$(setup_canon_repo canon-rogue)"
  mkdir -p "$d/docs/ai/tdd" "$d/docs/ai/hitl"
  echo "RED/GREEN" > "$d/docs/ai/tdd/run.log"
  echo "# decision: ship it" > "$d/docs/ai/hitl/decision-1.md"
  echo "scratch notes" > "$d/docs/ai/scratch.md"

  # Arm 1 — both rogues named in the summary, canonical tdd/ untouched.
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > canon.log 2>&1) \
    || log_fail "TEST-U02: report-only WARN class must not change the --check exit code: $(cat "$d/canon.log")"
  grep -qF -- "- docs/ai non-canonical: 2 (hitl, scratch.md)" "$d/canon.log" \
    || log_fail "TEST-U02: summary must count AND name every non-canonical entry: $(cat "$d/canon.log")"
  grep -qF "docs/ai/hitl" "$d/canon.log" \
    || log_fail "TEST-U02: the detail section must list the rogue entry"
  grep -qF "HITL decisions belong in docs/decisions/DECISION-*.md" "$d/canon.log" \
    || log_fail "TEST-U02: an entry matching /^hitl/ must carry the HITL remediation hint"
  grep -qF "not a canonical docs/ai entry" "$d/canon.log" \
    || log_fail "TEST-U02: a shapeless rogue must carry the generic remediation hint"
  grep -qF "### Verdict: CLEAN" "$d/canon.log" \
    || log_fail "TEST-U02: report-only — the class must NOT flip the CLEAN verdict: $(cat "$d/canon.log")"

  # Arm 2 — --quick detects the same (pure fs, no git; the umbrella --quick lesson).
  (cd "$d" && node .aai/scripts/docs-audit.mjs --quick --no-event > canon-quick.log 2>&1) \
    || log_fail "TEST-U02: --quick must not fail: $(cat "$d/canon-quick.log")"
  grep -qF -- "- docs/ai non-canonical: 2 (hitl, scratch.md)" "$d/canon-quick.log" \
    || log_fail "TEST-U02: --quick must detect the class too: $(cat "$d/canon-quick.log")"

  # Arm 3 — the project-owned extension allows scratch.md; hitl stays flagged.
  cat > "$d/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2026-06-12
docs_ai_canon_extra:
  - scratch.md
YAML
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event > canon-extra.log 2>&1) \
    || log_fail "TEST-U02: extension arm must not change the exit code: $(cat "$d/canon-extra.log")"
  grep -qF -- "- docs/ai non-canonical: 1 (hitl)" "$d/canon-extra.log" \
    || log_fail "TEST-U02: docs_ai_canon_extra must allow the named entry, and ONLY it: $(cat "$d/canon-extra.log")"

  # Arm 4 — a canonical-only docs/ai emits NO new line (byte-compat for clean repos).
  local d2; d2="$(setup_canon_repo canon-clean)"
  mkdir -p "$d2/docs/ai/tdd" "$d2/docs/ai/reports"
  (cd "$d2" && node .aai/scripts/docs-audit.mjs --no-event > clean.log 2>&1) || true
  assert_not_contains "$d2/clean.log" "docs/ai non-canonical"

  # Arm 5 — canon list ABSENT: the class is disabled entirely, so a repo that has
  # not synced the inventory is never flagged (fail-safe, not fail-loud).
  local d3; d3="$(setup_iso_repo canon-absent)"
  mkdir -p "$d3/docs/ai/hitl"
  echo "x" > "$d3/docs/ai/hitl/d.md"
  (cd "$d3" && node .aai/scripts/docs-audit.mjs --no-event > absent.log 2>&1) || true
  assert_not_contains "$d3/absent.log" "docs/ai non-canonical"

  rm -rf "$d" "$d2" "$d3"
  log_pass "docs/ai non-canon: named + hinted + quick-aware + extensible; clean and canon-less repos quiet; verdict untouched (TEST-U02)"
}

test_docsaicanon_real_repo_clean() {  # TEST-U02
  log_info "Test: the REAL repo's docs/ai is fully canonical (docs/ai/tests included) (TEST-U02)..."
  local list="$PROJECT_ROOT/.aai/system/DOCS_AI_CANON.list"
  assert_file "$list"
  grep -qx "tests" "$list" \
    || log_fail "TEST-U02: docs/ai/tests exists in this repo and MUST be in the canon list"
  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --quick --no-event > "$TEST_DIR/real-canon.log" 2>&1) \
    || log_fail "TEST-U02: real-repo --quick audit failed: $(cat "$TEST_DIR/real-canon.log")"
  assert_not_contains "$TEST_DIR/real-canon.log" "docs/ai non-canonical"
  log_pass "Real repo docs/ai is fully canonical; docs/ai/tests is registered (TEST-U02)"
}

# --- SPEC docs-history-is-one-git-call-per-doc (TEST-001..005) ----------------
# The engine answers "when was this document added" for every document from ONE
# `git log --diff-filter=A` walk per runAudit call instead of one subprocess per
# document. These arms pin the whole-corpus equivalence with the shipped
# per-file function (TEST-001), the one-call-per-audit gating and the --quick
# no-op (TEST-002), the --no-renames requirement without which a close-ceremony
# rename silently loses its date (TEST-003), the no-add-commit degrade
# (TEST-004), and the surviving single-document export (TEST-005).

# An isolated repo with the vendored engine and a legacy_until_date config
# (the gate the map build hangs off). Deliberately does NOT commit: TEST-004
# needs a repository with no commits at all. Echoes the repo path on stdout.
setup_histmap_repo() {
  local d="$TEST_DIR/iso-histmap-$1"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/issues" "$d/docs/specs" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  cat > "$d/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2026-06-01
stale_after_days: 90
scan_exclude: []
backlog_globs: []
YAML
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test")
  printf '%s' "$d"
}

test_histmap_corpus_equivalence() {  # TEST-001 / Spec-AC-01
  log_info "Test: the bulk add-history map equals the shipped per-file firstCommitDate over the WHOLE corpus (TEST-001 / TEST-2207)..."
  [[ -n "${TEST_DIR:-}" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  cat > "$TEST_DIR/histmap-corpus.mjs" <<'EOF'
// Every tracked docs/**/*.md, both strategies, byte-compared. The per-file side
// is the expensive one (one subprocess per document) so it is computed ONCE and
// reused for the mutation proof — the arm pays for it a single time. It runs in
// worker_threads shards (docs-audit-suite-speed, Lever C): every shard imports
// the SHIPPED firstCommitDate and answers for its own slice of the corpus, so
// the oracle still covers every document and still shells out to git per file.
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import { pathToFileURL } from 'node:url';
import { Worker, isMainThread, parentPort, workerData } from 'node:worker_threads';

if (!isMainThread) {
  const { firstCommitDate } = await import(pathToFileURL(workerData.corePath).href);
  parentPort.postMessage(workerData.slice.map((f) => [f, firstCommitDate(workerData.root, f)]));
  process.exit(0);
}

const [corePath, root] = process.argv.slice(2);
const { buildFirstCommitDateMap } = await import(pathToFileURL(corePath).href);
const files = execFileSync('git', ['ls-files', '--', 'docs'],
  { cwd: root, encoding: 'utf8', maxBuffer: 1 << 28 }).split('\n').filter((f) => f.endsWith('.md'));
const map = buildFirstCommitDateMap(root);
if (map === null) {
  console.log('FINDING: the bulk walk returned null on a repository that HAS history');
  process.exit(1);
}
const cpus = typeof os.availableParallelism === 'function' ? os.availableParallelism() : os.cpus().length;
const shardCount = Math.max(1, Math.min(8, cpus, files.length));
const slices = Array.from({ length: shardCount }, () => []);
files.forEach((f, i) => slices[i % shardCount].push(f));
const perFile = new Map();
await Promise.all(slices.map((slice) => new Promise((resolve, reject) => {
  const w = new Worker(new URL(import.meta.url), { workerData: { corePath, root, slice } });
  w.once('message', (pairs) => { for (const [f, d] of pairs) perFile.set(f, d); });
  w.once('error', reject);
  w.once('exit', (code) => (code === 0 ? resolve() : reject(new Error('shard exited ' + code))));
})));
console.log(`shards=${shardCount} cpus=${cpus} per_file_entries=${perFile.size}`);
// TEST-2207 shape checks: one entry per document, and the work really was split.
if (perFile.size !== files.length) {
  console.log(`FINDING: ${perFile.size} per-file entries for ${files.length} documents`);
  process.exit(1);
}
if (cpus >= 2 && shardCount < 2) {
  console.log('FINDING: the host has 2 or more CPUs but the oracle ran in fewer than 2 shards');
  process.exit(1);
}
const compare = (m) => {
  const out = { mismatches: [], bothNull: 0, dated: 0 };
  for (const f of files) {
    const per = perFile.get(f);
    const bulk = m.has(f) ? m.get(f) : null;
    if (per === bulk) { if (per === null) out.bothNull++; else out.dated++; continue; }
    out.mismatches.push(`${f}: per-file=${per} bulk=${bulk}`);
  }
  return out;
};
const clean = compare(map);
console.log(`documents=${files.length} mismatches=${clean.mismatches.length} both_null=${clean.bothNull} dated=${clean.dated}`);
for (const m of clean.mismatches.slice(0, 10)) console.log(`FINDING: ${m}`);
let bad = clean.mismatches.length > 0;
// Vacuity guards: an empty or dateless corpus must FAIL, never pass by having
// nothing to compare.
if (files.length < 100) { console.log(`FINDING: only ${files.length} tracked document(s) — the comparison would be vacuous`); bad = true; }
if (clean.dated < 100) { console.log(`FINDING: only ${clean.dated} document(s) carry a date — the comparison would be vacuous`); bad = true; }
// BITE: one map entry rewritten to a wrong date must be reported, and only that
// one. Without it, "mismatches=0" could be printed by a comparator that never
// compares. The unmutated map above is the green control.
const victim = files.find((f) => perFile.get(f) !== null);
if (!victim) {
  console.log('FINDING: no dated document to mutate with — the bite proof would be vacuous');
  bad = true;
} else {
  const mutated = new Map(map);
  mutated.set(victim, '1970-01-01');
  const bit = compare(mutated);
  if (bit.mismatches.length !== 1 || !bit.mismatches[0].startsWith(`${victim}:`)) {
    console.log(`FINDING: the wrong-date mutation did not bite (${bit.mismatches.length} mismatch(es))`);
    bad = true;
  } else {
    console.log(`bite=ok mutated=${victim}`);
  }
}
process.exit(bad ? 1 : 0);
EOF
  local out rc=0
  out="$(node "$TEST_DIR/histmap-corpus.mjs" \
    "$PROJECT_ROOT/.aai/scripts/lib/docs-audit-core.mjs" "$PROJECT_ROOT" 2>&1)" || rc=$?
  log_info "  $(printf '%s' "$out" | tr '\n' ' ')"
  [[ "$rc" -eq 0 ]] \
    || log_fail "TEST-2207: the bulk map is not equivalent to the shipped per-file firstCommitDate: $(payload_preview "$out")"
  log_pass "Bulk add-history map equals per-file over the whole corpus; the wrong-date mutation bites"
}

test_histmap_one_git_call_per_audit() {  # TEST-002 / Spec-AC-02
  log_info "Test: a full audit spends ONE add-history git call for N documents, --quick spends none (TEST-002)..."
  local d; d="$(setup_histmap_repo onecall)"
  local i
  for i in 1 2 3 4; do
    cat > "$d/docs/issues/CHANGE-60$i-histmap.md" <<MD
---
id: CHANGE-60$i
type: change
status: implementing
links:
  pr: []
---
# Histmap fixture document $i
MD
  done
  (cd "$d" && git add -A && git commit -qm "docs: histmap fixtures" >/dev/null)

  # A git shim that records every invocation and then execs the real git. The
  # real path is captured BEFORE the override, or the shim would exec itself.
  local realgit gitlog="$d/git-calls.log"
  realgit="$(command -v git)"
  mkdir -p "$d/shim"
  cat > "$d/shim/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$gitlog"
exec "$realgit" "\$@"
EOF
  chmod +x "$d/shim/git"

  # Counted by the EXACT argv shape of each strategy, because the engine makes
  # other --diff-filter=A calls (the per-document delivery-commit probe uses
  # --format=%H) that this arm is not about. Patterns go through `-e`: a BSD
  # grep parses a pattern beginning with `-` as options.
  local walk_shape='log -z --no-renames --diff-filter=A'
  local perfile_shape='log --diff-filter=A --format=%cs'

  : > "$gitlog"
  (cd "$d" && PATH="$d/shim:$PATH" node .aai/scripts/docs-audit.mjs --check --no-event > "$d/full.log" 2>&1) || true
  local total walks perfile
  total="$(wc -l < "$gitlog" | tr -d ' ')"
  walks="$(grep -cF -e "$walk_shape" "$gitlog" || true)"
  perfile="$(grep -cF -e "$perfile_shape" "$gitlog" || true)"
  # Vacuity: a shim that intercepted nothing would report 0 of everything and
  # both halves of this arm would pass for the wrong reason.
  [[ "$total" -gt 0 ]] \
    || log_fail "the git shim recorded no invocation at all — the call counts would be vacuous"
  grep -qF -e "Scanned: 4 docs" "$d/full.log" \
    || log_fail "the fixture audit must have scanned 4 documents, or 'one call' is not distinguishable from 'one per document'"
  [[ "$walks" -eq 1 ]] \
    || log_fail "a full audit over 4 documents must spend exactly ONE add-history walk, got $walks (total git calls: $total)"
  [[ "$perfile" -eq 0 ]] \
    || log_fail "a full audit over 4 TRACKED documents must spend no per-file first-commit call, got $perfile"

  : > "$gitlog"
  (cd "$d" && PATH="$d/shim:$PATH" node .aai/scripts/docs-audit.mjs --check --quick --no-event > "$d/quick.log" 2>&1) || true
  local qwalks qperfile qtotal
  qtotal="$(wc -l < "$gitlog" | tr -d ' ')"
  qwalks="$(grep -cF -e "$walk_shape" "$gitlog" || true)"
  qperfile="$(grep -cF -e "$perfile_shape" "$gitlog" || true)"
  [[ "$qwalks" -eq 0 && "$qperfile" -eq 0 ]] \
    || log_fail "--quick must ask git for no first-commit date at all, got $qwalks walk(s) and $qperfile per-file call(s)"
  rm -rf "$d"
  log_pass "Full audit: 1 add-history walk and 0 per-file calls for 4 documents ($total git calls total); --quick: 0 of $qtotal"
}

test_histmap_rename_needs_no_renames() {  # TEST-003 / Spec-AC-03
  log_info "Test: a close-ceremony rename keeps its date ONLY because the walk passes --no-renames (TEST-003)..."
  local d; d="$(setup_histmap_repo rename)"
  cat > "$d/docs/issues/CHANGE-DRAFT-histmap-rename.md" <<'MD'
---
id: histmap-rename
type: change
status: draft
links:
  pr: []
---
# Draft intake that gets numbered at its close ceremony

The body is unchanged across the rename so git's similarity detection fires,
which is exactly what makes the entry an R record instead of an A record.
MD
  (cd "$d" && git add -A \
    && GIT_COMMITTER_DATE="2026-01-10T10:00:00Z" GIT_AUTHOR_DATE="2026-01-10T10:00:00Z" \
       git commit -qm "docs: draft intake" >/dev/null)
  (cd "$d" && git mv docs/issues/CHANGE-DRAFT-histmap-rename.md \
       docs/issues/CHANGE-0046-histmap-rename.md \
    && GIT_COMMITTER_DATE="2026-03-05T10:00:00Z" GIT_AUTHOR_DATE="2026-03-05T10:00:00Z" \
       git commit -qm "docs: number the intake (close ceremony)" >/dev/null)

  cat > "$TEST_DIR/histmap-rename.mjs" <<'EOF'
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
const [corePath, root] = process.argv.slice(2);
const { firstCommitDate, buildFirstCommitDateMap } = await import(pathToFileURL(corePath).href);
const numbered = 'docs/issues/CHANGE-0046-histmap-rename.md';
const draft = 'docs/issues/CHANGE-DRAFT-histmap-rename.md';
const map = buildFirstCommitDateMap(root);
let bad = false;
const say = (m) => { console.log(`FINDING: ${m}`); bad = true; };
if (map === null) say('the walk returned null on a repository that has history');
const gotNumbered = map && map.get(numbered);
const gotDraft = map && map.get(draft);
const perNumbered = firstCommitDate(root, numbered);
console.log(`numbered=${gotNumbered} draft=${gotDraft} per_file_numbered=${perNumbered}`);
if (gotNumbered !== '2026-03-05') say(`the numbered path must carry the RENAME date 2026-03-05, got ${gotNumbered}`);
if (gotDraft !== '2026-01-10') say(`the draft path must carry its own add date 2026-01-10, got ${gotDraft}`);
if (gotNumbered !== perNumbered) say(`the map (${gotNumbered}) and the shipped per-file call (${perNumbered}) disagree`);
// BITE: the SAME walk with --no-renames removed. git then reports the numbered
// path as an R record, --diff-filter=A drops it, and the document vanishes from
// the walk entirely. The unmutated walk above is the green control.
const walk = (args) => execFileSync('git',
  ['log', '-z', ...args, '--diff-filter=A', '--format=%x00%cs', '--name-only', '--relative', '--', 'docs'],
  { cwd: root, encoding: 'utf8', maxBuffer: 1 << 28 });
const withFlag = walk(['--no-renames']);
const without = walk([]);
console.log(`raw_with_no_renames_has_numbered=${withFlag.includes(numbered)} raw_without_has_numbered=${without.includes(numbered)}`);
if (!withFlag.includes(numbered)) say('--no-renames did not keep the numbered path in the walk — the control is broken');
if (without.includes(numbered)) say('dropping --no-renames did NOT lose the numbered path — the bite did not bite');
process.exit(bad ? 1 : 0);
EOF
  local out rc=0
  out="$(node "$TEST_DIR/histmap-rename.mjs" "$PROJECT_ROOT/.aai/scripts/lib/docs-audit-core.mjs" "$d" 2>&1)" || rc=$?
  log_info "  $(printf '%s' "$out" | tr '\n' ' ')"
  [[ "$rc" -eq 0 ]] || log_fail "close-ceremony rename handling is wrong: $(payload_preview "$out")"
  rm -rf "$d"
  log_pass "Renamed close-ceremony document keeps its date; removing --no-renames loses it (bite proved in-arm)"
}

test_histmap_no_history_yields_null() {  # TEST-004 / Spec-AC-04
  log_info "Test: a document with no add commit yields null, not a crash and not another date (TEST-004)..."
  # (a) a repository with a document on disk and NO commits at all.
  local a; a="$(setup_histmap_repo nohistory)"
  cat > "$a/docs/issues/CHANGE-701-never-committed.md" <<'MD'
---
id: CHANGE-701
type: change
status: implementing
links:
  pr: []
---
# Document in a repository that has no commits at all
MD
  # (b) a repository WITH history plus one untracked document.
  local b; b="$(setup_histmap_repo untracked)"
  cat > "$b/docs/issues/CHANGE-702-committed.md" <<'MD'
---
id: CHANGE-702
type: change
status: implementing
links:
  pr: []
---
# Committed document
MD
  (cd "$b" && git add -A && git commit -qm "docs: committed fixture" >/dev/null)
  cat > "$b/docs/issues/CHANGE-703-untracked.md" <<'MD'
---
id: CHANGE-703
type: change
status: implementing
links:
  pr: []
---
# Untracked document in a repository that does have history
MD

  cat > "$TEST_DIR/histmap-nohistory.mjs" <<'EOF'
import { pathToFileURL } from 'node:url';
const [corePath, noHistoryRoot, historyRoot] = process.argv.slice(2);
const { firstCommitDate, buildFirstCommitDateMap } = await import(pathToFileURL(corePath).href);
let bad = false;
const say = (m) => { console.log(`FINDING: ${m}`); bad = true; };

// (a) no commits at all: the walk itself fails and the map is null (the caller
// then falls back to the shipped per-file call, which is null here too).
const emptyMap = buildFirstCommitDateMap(noHistoryRoot);
const emptyPer = firstCommitDate(noHistoryRoot, 'docs/issues/CHANGE-701-never-committed.md');
console.log(`no_history_map=${emptyMap === null ? 'null' : `Map(${emptyMap.size})`} no_history_per_file=${emptyPer}`);
if (emptyMap !== null) say(`a repository with no commits must yield a null map, got Map(${emptyMap.size})`);
if (emptyPer !== null) say(`the shipped per-file call must yield null with no commits, got ${emptyPer}`);

// (b) history present: the untracked document is simply an absent key, and the
// committed one IS present — so "absent" discriminates instead of being the
// only answer the map can give.
const map = buildFirstCommitDateMap(historyRoot);
if (map === null) { say('the walk returned null on a repository that has history'); }
else {
  const tracked = 'docs/issues/CHANGE-702-committed.md';
  const untracked = 'docs/issues/CHANGE-703-untracked.md';
  const perUntracked = firstCommitDate(historyRoot, untracked);
  console.log(`map_size=${map.size} tracked_present=${map.has(tracked)} untracked_present=${map.has(untracked)} per_file_untracked=${perUntracked}`);
  if (map.size < 1) say('the map is empty — the absent-key claim would be vacuous');
  if (!map.has(tracked)) say('the committed document is missing from the map');
  if (map.has(untracked)) say('the untracked document must NOT be in the map');
  if (perUntracked !== null) say(`the shipped per-file call must yield null for an untracked document, got ${perUntracked}`);
}
process.exit(bad ? 1 : 0);
EOF
  local out rc=0
  out="$(node "$TEST_DIR/histmap-nohistory.mjs" \
    "$PROJECT_ROOT/.aai/scripts/lib/docs-audit-core.mjs" "$a" "$b" 2>&1)" || rc=$?
  log_info "  $(printf '%s' "$out" | tr '\n' ' ')"
  [[ "$rc" -eq 0 ]] || log_fail "no-add-commit handling is wrong: $(payload_preview "$out")"

  # And the whole audit must survive both shapes rather than crash.
  (cd "$a" && node .aai/scripts/docs-audit.mjs --check --no-event > "$a/audit.log" 2>&1) || true
  assert_contains "$a/audit.log" "Verdict:"
  (cd "$b" && node .aai/scripts/docs-audit.mjs --check --no-event > "$b/audit.log" 2>&1) || true
  assert_contains "$b/audit.log" "Verdict:"
  rm -rf "$a" "$b"
  log_pass "No-commit repo yields a null map, an untracked doc an absent key; both audits still render a verdict"
}

test_histmap_first_commit_date_still_exported() {  # TEST-005 / Spec-AC-05
  log_info "Test: firstCommitDate is still exported and still answers for ONE document (TEST-005)..."
  cat > "$TEST_DIR/histmap-export.mjs" <<'EOF'
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
const [corePath, root] = process.argv.slice(2);
const { firstCommitDate, buildFirstCommitDateMap } = await import(pathToFileURL(corePath).href);
let bad = false;
const say = (m) => { console.log(`FINDING: ${m}`); bad = true; };
if (typeof firstCommitDate !== 'function') say('firstCommitDate is no longer an exported function');
const victim = execFileSync('git', ['ls-files', '--', 'docs/specs'],
  { cwd: root, encoding: 'utf8', maxBuffer: 1 << 28 }).split('\n').filter((f) => f.endsWith('.md'))[0];
if (!victim) say('no tracked spec to ask about — the claim would be vacuous');
const one = victim ? firstCommitDate(root, victim) : null;
const map = buildFirstCommitDateMap(root);
const fromMap = map && victim ? map.get(victim) : undefined;
// Discrimination: the same function must answer null for a path that never
// existed, so a hardcoded date could not pass this arm.
const ghost = firstCommitDate(root, 'docs/specs/SPEC-9998-never-existed.md');
console.log(`doc=${victim} single=${one} from_map=${fromMap} ghost=${ghost}`);
if (!/^\d{4}-\d{2}-\d{2}$/.test(String(one))) say(`the single-document call must return a YYYY-MM-DD date, got ${one}`);
if (one !== fromMap) say(`the single-document call (${one}) and the map (${fromMap}) disagree`);
if (ghost !== null) say(`a path that never existed must yield null, got ${ghost}`);
process.exit(bad ? 1 : 0);
EOF
  local out rc=0
  out="$(node "$TEST_DIR/histmap-export.mjs" \
    "$PROJECT_ROOT/.aai/scripts/lib/docs-audit-core.mjs" "$PROJECT_ROOT" 2>&1)" || rc=$?
  log_info "  $(printf '%s' "$out" | tr '\n' ' ')"
  [[ "$rc" -eq 0 ]] || log_fail "firstCommitDate no longer works as a single-document export: $(payload_preview "$out")"
  log_pass "firstCommitDate still exported, still answers for one document, still null for a ghost path"
}

# --- spec-close-ceremony-sweep Spec-AC-15 (fu-docsaudit-idmention-probe-per-
# doc) — buildIdMentionDateMap resolves the id-mention date for the WHOLE
# corpus with ONE git log call, no --grep, instead of one `git log -1
# --grep=<id>` subprocess per document (TEST-542). --------------------------

setup_idmention_repo() {
  local d="$TEST_DIR/iso-idmention-$1"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/issues" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  # Deliberately NO legacy_until_date: that key alone gates a SEPARATE
  # add-history git log call (buildFirstCommitDateMap) this arm is not about.
  cat > "$d/docs/ai/docs-audit.yaml" <<'YAML'
stale_after_days: 90
scan_exclude: []
YAML
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test")
  printf '%s' "$d"
}

test_idmention_542_one_call_and_correct_dates() {  # TEST-542 / Spec-AC-15
  log_info "Test: the id-mention date for a whole corpus is resolved with ONE git log call carrying no --grep, and the resolved dates match the per-doc ground truth (TEST-542)..."
  local d; d="$(setup_idmention_repo onecall)"
  # Three `done`, non-spec, AC-table-less documents (the branch that used to
  # spend one `git log -1 --grep=<id>` subprocess PER document).
  local i
  for i in 801 802 803; do
    cat > "$d/docs/issues/CHANGE-$i-idmention-fixture.md" <<MD
---
id: CHANGE-$i
type: change
status: done
links:
  pr: []
---
# Id-mention fixture document $i (no canonical AC Status table)
MD
  done
  (cd "$d" && git add -A \
    && GIT_COMMITTER_DATE="2026-01-01T10:00:00Z" GIT_AUTHOR_DATE="2026-01-01T10:00:00Z" \
       git commit -qm "docs: add idmention fixtures" >/dev/null)
  # CHANGE-801: mentioned in a commit SUBJECT, then again LATER in a commit
  # BODY only — the last-mention date must be the LATER one, proving the
  # batched walk searches the full message (subject + body), not the subject
  # alone. CHANGE-802: mentioned once, in a subject. CHANGE-803: never
  # mentioned — must resolve to null, not to some other document's date.
  (cd "$d" && GIT_COMMITTER_DATE="2026-02-01T10:00:00Z" GIT_AUTHOR_DATE="2026-02-01T10:00:00Z" \
     git commit -q --allow-empty -m "chore: CHANGE-801 initial note" >/dev/null)
  (cd "$d" && GIT_COMMITTER_DATE="2026-03-01T10:00:00Z" GIT_AUTHOR_DATE="2026-03-01T10:00:00Z" \
     git commit -q --allow-empty -m "chore: follow-up" -m "See CHANGE-801 for context" >/dev/null)
  (cd "$d" && GIT_COMMITTER_DATE="2026-04-01T10:00:00Z" GIT_AUTHOR_DATE="2026-04-01T10:00:00Z" \
     git commit -q --allow-empty -m "chore: CHANGE-802 note" >/dev/null)

  # (a) correctness: the batched map agrees with the per-id git-grep ground
  # truth (the shape the removed per-document lastIdMentionDate used).
  cat > "$TEST_DIR/idmention-correctness.mjs" <<'EOF'
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
const [corePath, modelPath, root] = process.argv.slice(2);
const { buildIdMentionDateMap, scanAuditDocs } = await import(pathToFileURL(corePath).href);
const { DEFAULT_CATEGORY_PREFIXES } = await import(pathToFileURL(modelPath).href);
let bad = false;
const say = (m) => { console.log(`FINDING: ${m}`); bad = true; };
const files = scanAuditDocs(root, {});
if (files.length < 3) say(`only ${files.length} scanned document(s) — the comparison would be vacuous`);
const map = buildIdMentionDateMap(root, files, DEFAULT_CATEGORY_PREFIXES);
const expect = { 'CHANGE-801': '2026-03-01', 'CHANGE-802': '2026-04-01', 'CHANGE-803': null };
for (const [id, want] of Object.entries(expect)) {
  const got = map.has(id) ? map.get(id) : null;
  console.log(`${id}: got=${got} want=${want}`);
  if (got !== want) say(`${id}: batched map returned ${got}, want ${want}`);
  const ground = execFileSync('git', ['log', '-1', `--grep=${id}`, '--format=%cs'],
    { cwd: root, encoding: 'utf8' }).trim() || null;
  if (ground !== got) say(`${id}: batched map (${got}) disagrees with the per-id git log --grep ground truth (${ground})`);
}
process.exit(bad ? 1 : 0);
EOF
  local out rc=0
  out="$(node "$TEST_DIR/idmention-correctness.mjs" \
    "$d/.aai/scripts/lib/docs-audit-core.mjs" "$d/.aai/scripts/lib/docs-model.mjs" "$d" 2>&1)" || rc=$?
  log_info "  $(printf '%s' "$out" | tr '\n' ' ')"
  [[ "$rc" -eq 0 ]] || log_fail "TEST-542: the batched id-mention map is not correct: $(payload_preview "$out")"

  # (b) call count: a counting git shim, same convention as TEST-002 above.
  local realgit gitlog="$d/git-calls.log"
  realgit="$(command -v git)"
  mkdir -p "$d/shim"
  cat > "$d/shim/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$gitlog"
exec "$realgit" "\$@"
EOF
  chmod +x "$d/shim/git"
  : > "$gitlog"
  (cd "$d" && PATH="$d/shim:$PATH" node .aai/scripts/docs-audit.mjs --check --no-event > "$d/full.log" 2>&1) || true
  local logcalls grepcalls
  logcalls="$(grep -cE '^log ' "$gitlog" || true)"
  grepcalls="$(grep -cF -e '--grep' "$gitlog" || true)"
  grep -qF -e "Scanned: 3 docs" "$d/full.log" \
    || log_fail "TEST-542: the fixture audit must have scanned 3 documents, or 'one call' is not distinguishable from 'one per document': $(tail -5 "$d/full.log")"
  [[ "$logcalls" -eq 1 ]] \
    || log_fail "TEST-542: id-mention resolution must spend exactly ONE git log call for 3 documents, got $logcalls: $(cat "$gitlog")"
  [[ "$grepcalls" -eq 0 ]] \
    || log_fail "TEST-542: the one git log call must carry no --grep, got $grepcalls call(s) with --grep: $(cat "$gitlog")"

  rm -rf "$d"
  log_pass "TEST-542 one git log call (no --grep) resolves the whole corpus' id-mention dates, matching per-id git-grep ground truth"
}

# --- spec-ac-table-premature-flip-recurs — `--ac-flip-check`, the pre-handoff
# guard against a premature AC flip (TEST-001..005) ---------------------------
# AC-FLIP GUARD STANZAS (begin)
#
# ONE fixture corpus, six specs, four discrimination cases, built by
# setup_acflip_repo. The corpus is shared rather than per-stanza on purpose:
# Spec-AC-04 cross-checks the new guard against the audit's OWN D2(c) arm, and
# two hand-kept fixture sets would let the two drift apart — which is the exact
# divergence the shared-predicate design (D1) exists to prevent.
#
#   SPEC-7101  open   + terminal + mixed TDD-log/commit-hash Evidence -> FIRES
#   SPEC-7102  open   + terminal + mixed TDD-log/PR-reference Evidence -> FIRES
#   SPEC-7103  open   + one row still planned                          -> clean
#   SPEC-7104  open   + terminal + docs/ai/tdd/ proof paths ONLY       -> clean
#   SPEC-7105  done   + terminal + commit-hash Evidence (close ceremony end
#                                  state, written by close-work-item.mjs) -> clean
#   SPEC-7106  open   + umbrella: true + terminal + commit-hash Evidence -> clean
#   SPEC-7107  open   + terminal + a RUN_ID and NOTHING else             -> FIRES
#   SPEC-7108  open   + terminal + a suite output path and nothing else  -> FIRES
#   SPEC-7109  open   + terminal + a RUN_ID ALONGSIDE a proof-log path   -> clean
#
# 7107/7108/7109 are the convergence boundary (TEST-008): the guard accepts a
# cell ONLY when it carries a docs/ai/tdd/ path, so a remediation line — or a
# ROLE_COMMON bullet — offering a RUN_ID or a suite output path INSTEAD of one
# sends the agent to a shape the same guard rejects, and no fixed point exists.
#
# setup_fo_repo's CHANGE-9001 positive control rides along: it is
# probable-false-open through the DELIVERY-COMMIT arm and carries no AC table
# at all, so it also pins that the guard keys on the AC-table arm alone.
setup_acflip_repo() {
  local d; d="$(setup_fo_repo acflip)"
  # A real commit in the fixture repo whose hash the Evidence cells cite.
  # Subject is chore:-shaped but names none of the SPEC-71xx ids, so the D2(a)
  # delivery-commit arm cannot fire on any fixture and the AC-table arm is the
  # only signal under test.
  echo "delivery" > "$d/ACFLIP-DELIVERY.md"
  (cd "$d" && git add ACFLIP-DELIVERY.md \
    && git commit -qm "chore: unrelated delivery commit for the hash citation")
  local hash; hash="$(cd "$d" && git rev-parse --short=10 HEAD)"
  printf '%s' "$hash" > "$d/acflip-hash.txt"

  cat > "$d/docs/specs/SPEC-7101-acflip-hash.md" <<MD
---
id: SPEC-7101
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec whose terminal AC table already claims delivery (hash)

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-a.log; delivered ${hash} | — | — |
| Spec-AC-02 | second      | done   | TEST-002 green — docs/ai/tdd/green-20260101T000000Z-b.log | — | — |
MD

  cat > "$d/docs/specs/SPEC-7102-acflip-pr.md" <<'MD'
---
id: SPEC-7102
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec whose terminal AC table already claims delivery (PR ref)

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-c.log; landed via PR #91 | — | — |
MD

  cat > "$d/docs/specs/SPEC-7103-acflip-inflight.md" <<'MD'
---
id: SPEC-7103
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec still in flight: one row is not terminal yet

## Acceptance Criteria Status

| Spec-AC    | Description | Status  | Evidence | Review-By | Notes |
|------------|-------------|---------|----------|-----------|-------|
| Spec-AC-01 | first       | done    | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-d.log | — | — |
| Spec-AC-02 | second      | planned | —        | —         | —     |
MD

  cat > "$d/docs/specs/SPEC-7104-acflip-tddlog.md" <<'MD'
---
id: SPEC-7104
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec, terminal table, evidenced ONLY by proof logs (legitimate)

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-e.log | — | — |
| Spec-AC-02 | second      | done   | TEST-002 green — docs/ai/tdd/green-20260101T000000Z-f.log | — | — |
MD

  cat > "$d/docs/specs/SPEC-7105-acflip-closed.md" <<MD
---
id: SPEC-7105
type: spec
status: done
links:
  pr: []
---
# Closed spec: the close ceremony's own terminal + delivery-cited end state

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-g.log; delivered ${hash} | — | — |
MD

  cat > "$d/docs/specs/SPEC-7106-acflip-umbrella.md" <<MD
---
id: SPEC-7106
type: spec
status: implementing
umbrella: true
links:
  pr: []
---
# Deliberately-open umbrella parent, terminal table, delivery-cited

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | TEST-001 green — docs/ai/tdd/green-20260101T000000Z-h.log; delivered ${hash} | — | — |
MD

  cat > "$d/docs/specs/SPEC-7107-acflip-runid.md" <<'MD'
---
id: SPEC-7107
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec whose terminal AC table cites a RUN_ID and nothing else

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | RUN_ID test-20260902-120527 | — | — |
MD

  cat > "$d/docs/specs/SPEC-7108-acflip-suitepath.md" <<'MD'
---
id: SPEC-7108
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec whose terminal AC table cites a suite output path only

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | tests/skills/results/test-20260902-120527/x.log | — | — |
MD

  cat > "$d/docs/specs/SPEC-7109-acflip-accompanied.md" <<'MD'
---
id: SPEC-7109
type: spec
status: implementing
links:
  pr: []
---
# Implementing spec: a RUN_ID ACCOMPANYING a proof-log path (the fixed point)

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | done   | RUN_ID test-20260902-120527 — docs/ai/tdd/green-20260101T000000Z-i.log | — | — |
MD

  (cd "$d" && git add docs/specs && git commit -qm "docs: add the ac-flip discrimination corpus")
  printf '%s' "$d"
}

# The disjunction the guard's remediation line and the ROLE_COMMON bullet both
# used to print: it names two shapes (RUN_ID / suite output path) as usable
# INSTEAD of the proof-log path, and the guard rejects both. Pinned as the
# retired literal in the two surfaces at once — an agent reads whichever it
# reaches first, so one corrected surface is not a fix.
ACFLIP_RETIRED_DISJUNCTION='a RUN_ID, or a suite output path'
# The positive half: both surfaces must say the accompanying shapes may not
# stand in for the proof log. Pinned on the clause that carries that meaning,
# because "contains docs/ai/tdd/" is satisfied by the broken text too.
ACFLIP_ACCOMPANY_CLAUSE='never replace it'

# Run `--ac-flip-check <id>` inside fixture repo $1, logging to $1/acflip-<id>.log.
# Echoes the exit code. Never dies on a non-zero status (errexit-safe).
acflip_check_rc() {
  local d="$1" id="$2" ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --ac-flip-check "$id" > "acflip-$id.log" 2>&1) || ec=$?
  printf '%s' "$ec"
}

test_acflip_delivery_citation_flags() {  # TEST-001 / Spec-AC-01
  log_info "Test: --ac-flip-check exits 1 on an open spec whose terminal AC table cites delivery (TEST-001)..."
  local d; d="$(setup_acflip_repo)"
  local hash; hash="$(cat "$d/acflip-hash.txt")"
  local ec

  ec="$(acflip_check_rc "$d" SPEC-7101)"
  [[ "$ec" == 1 ]] \
    || log_fail "TEST-001: --ac-flip-check SPEC-7101 must exit 1 (got $ec): $(cat "$d/acflip-SPEC-7101.log")"
  # D4 — the output must name the doc, the offending ROW, the offending TOKEN,
  # and where the delivery citation actually belongs. A guard that says only
  # "wrong" sends the agent to the wrong one of two legitimate shapes.
  assert_contains "$d/acflip-SPEC-7101.log" "docs/specs/SPEC-7101-acflip-hash.md"
  assert_contains "$d/acflip-SPEC-7101.log" "Spec-AC-01"
  assert_contains "$d/acflip-SPEC-7101.log" "$hash"
  assert_contains "$d/acflip-SPEC-7101.log" "docs/ai/tdd/"
  assert_contains "$d/acflip-SPEC-7101.log" "close flip"
  # Spec-AC-02 is evidenced by a proof log ONLY — it is not an offender and
  # must not be listed, or the remediation line points at a correct row.
  assert_not_contains "$d/acflip-SPEC-7101.log" "Spec-AC-02"

  # PR-reference variant: the same delivery-grade claim in its other shape.
  ec="$(acflip_check_rc "$d" SPEC-7102)"
  [[ "$ec" == 1 ]] \
    || log_fail "TEST-001: --ac-flip-check SPEC-7102 (PR reference) must exit 1 (got $ec): $(cat "$d/acflip-SPEC-7102.log")"
  assert_contains "$d/acflip-SPEC-7102.log" "PR #91"

  rm -rf "$d"
  log_pass "--ac-flip-check exits 1 and names row, token and remediation on both delivery-citation shapes (TEST-001)"
}

test_acflip_deferred_table_clean() {  # TEST-002 / Spec-AC-02
  log_info "Test: --ac-flip-check exits 0 on an in-flight table and on a proof-log-only terminal table (TEST-002)..."
  local d; d="$(setup_acflip_repo)"
  local ec

  ec="$(acflip_check_rc "$d" SPEC-7103)"
  [[ "$ec" == 0 ]] \
    || log_fail "TEST-002: a non-terminal in-flight table must exit 0 (got $ec): $(cat "$d/acflip-SPEC-7103.log")"
  # Non-vacuity, and the reason this suite states it on EVERY must-not-fire
  # arm: an unknown flag falls through parseArgs to a full repository audit
  # that ALSO exits 0, so a bare exit-code assertion passes identically against
  # an engine that has no guard at all.
  assert_contains "$d/acflip-SPEC-7103.log" "AC-FLIP PASS"

  # The counter-intuitive half of D1: a FULLY TERMINAL table on an open doc is
  # legitimate when its Evidence cites only the proof artifact. SPEC-0040 D2(c)
  # v2 accepts it as CLEAN, and `--gate` REQUIRES every row terminal — a
  # stricter guard here would deadlock against the same PRE-HANDOFF step.
  ec="$(acflip_check_rc "$d" SPEC-7104)"
  [[ "$ec" == 0 ]] \
    || log_fail "TEST-002: a terminal table evidenced only by docs/ai/tdd/ proof paths must exit 0 (got $ec): $(cat "$d/acflip-SPEC-7104.log")"
  assert_contains "$d/acflip-SPEC-7104.log" "AC-FLIP PASS"

  rm -rf "$d"
  log_pass "--ac-flip-check stays silent on the in-flight and proof-log-only shapes (TEST-002)"
}

test_acflip_close_end_state_clean() {  # TEST-003 / Spec-AC-03
  log_info "Test: --ac-flip-check exits 0 on the close ceremony end state and on an umbrella; --gate unmoved (TEST-003)..."
  local d; d="$(setup_acflip_repo)"
  local ec id

  # close-work-item.mjs leaves exactly this behind: status done + a terminal,
  # delivery-cited table. The frontmatter-status test (D3) excludes it BEFORE
  # the table is ever read, which is what makes the discrimination structural.
  ec="$(acflip_check_rc "$d" SPEC-7105)"
  [[ "$ec" == 0 ]] \
    || log_fail "TEST-003: the close ceremony's status:done end state must exit 0 (got $ec): $(cat "$d/acflip-SPEC-7105.log")"
  assert_contains "$d/acflip-SPEC-7105.log" "AC-FLIP PASS"

  ec="$(acflip_check_rc "$d" SPEC-7106)"
  [[ "$ec" == 0 ]] \
    || log_fail "TEST-003: a frontmatter umbrella:true open doc must exit 0 (got $ec): $(cat "$d/acflip-SPEC-7106.log")"
  assert_contains "$d/acflip-SPEC-7106.log" "AC-FLIP PASS"

  # Unresolvable / ambiguous ids keep --gate's exit-2 "could not evaluate" arm.
  ec="$(acflip_check_rc "$d" SPEC-9999)"
  [[ "$ec" == 2 ]] \
    || log_fail "TEST-003: an unresolvable id must exit 2 (got $ec): $(cat "$d/acflip-SPEC-9999.log")"
  assert_contains "$d/acflip-SPEC-9999.log" "AC-FLIP ERROR"

  # SEAM S2 — the close path shares gateDoc's id resolution with the new mode.
  # Pin --gate's exit code AND its reason on every fixture so a resolution
  # change made for the guard cannot silently move the close gate.
  for id in SPEC-7101 SPEC-7102 SPEC-7104 SPEC-7105 SPEC-7106; do
    ec=0
    (cd "$d" && node .aai/scripts/docs-audit.mjs --gate "$id" > "gate-$id.log" 2>&1) || ec=$?
    [[ "$ec" == 0 ]] \
      || log_fail "TEST-003: --gate $id must still exit 0 (got $ec): $(cat "$d/gate-$id.log")"
    assert_contains "$d/gate-$id.log" "GATE PASS"
  done
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-7103 > gate-SPEC-7103.log 2>&1) || ec=$?
  [[ "$ec" == 1 ]] \
    || log_fail "TEST-003: --gate SPEC-7103 must still exit 1 on the non-terminal row (got $ec): $(cat "$d/gate-SPEC-7103.log")"
  assert_contains "$d/gate-SPEC-7103.log" "Spec-AC-02 is non-terminal"
  ec=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --gate SPEC-9999 > gate-SPEC-9999.log 2>&1) || ec=$?
  [[ "$ec" == 2 ]] \
    || log_fail "TEST-003: --gate on an unresolvable id must still exit 2 (got $ec): $(cat "$d/gate-SPEC-9999.log")"

  rm -rf "$d"
  log_pass "Close end state and umbrella stay clean; --gate keeps its exit codes and reasons (TEST-003)"
}

test_acflip_predicate_agrees_with_check() {  # TEST-004 / Spec-AC-04
  log_info "Test: --ac-flip-check exit 1 iff --check cites the AC Status table arm, over one corpus (TEST-004)..."
  local d; d="$(setup_acflip_repo)"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || true
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"

  # Both directions, case for case: the guard fires exactly where the audit's
  # own D2(c) arm names the AC Status table, and nowhere else. CHANGE-9001 is
  # in the corpus precisely as a doc the audit DOES call probable-false-open
  # through another arm — the guard must not fire on it.
  local id ec armed
  for id in SPEC-7101 SPEC-7102 SPEC-7103 SPEC-7104 SPEC-7105 SPEC-7106 \
            SPEC-7107 SPEC-7108 SPEC-7109 CHANGE-9001; do
    ec="$(acflip_check_rc "$d" "$id")"
    armed=0
    if grep -F "$id" "$d/drift-sec.txt" | qgrep -qF "AC Status table fully terminal with evidence"; then
      armed=1
    fi
    if [[ "$ec" == 1 && "$armed" != 1 ]]; then
      log_fail "TEST-004: --ac-flip-check fired on $id but --check does not cite the AC Status table arm"
    fi
    if [[ "$ec" != 1 && "$armed" == 1 ]]; then
      log_fail "TEST-004: --check cites the AC Status table arm on $id but --ac-flip-check exited $ec"
    fi
  done

  # Spec-AC-04's structural half: ONE definition site, two consumers. The two
  # lines that ARE the predicate (the TDD-log discriminator and the
  # delivery-citation probe) must exist exactly once in the shared library.
  local core="$PROJECT_ROOT/.aai/scripts/lib/docs-audit-core.mjs" n
  n=$(grep -cF 'export function acTableDeliverySignal(' "$core" || true)
  [[ "$n" == 1 ]] || log_fail "TEST-004: acTableDeliverySignal must be defined exactly once in docs-audit-core.mjs (found $n)"
  n=$(grep -cF 'TDD_LOG_EVIDENCE_RE.test(' "$core" || true)
  [[ "$n" == 1 ]] || log_fail "TEST-004: the TDD-log discriminator must have exactly ONE evaluation site (found $n)"
  n=$(grep -cF 'acTableDeliverySignal(' "$core" || true)
  [[ "$n" == 3 ]] || log_fail "TEST-004: the shared predicate must appear 3 times — one definition plus its two consumers, falseOpenEvidence and acFlipCheckDoc (found $n)"

  rm -rf "$d"
  log_pass "Guard and --check agree case for case in both directions; one predicate, two consumers (TEST-004)"
}

test_acflip_remediation_is_reachable() {  # TEST-008 / Spec-AC-08
  log_info "Test: the guard's remediation and the ROLE_COMMON bullet name a shape the guard accepts (TEST-008)..."
  local d; d="$(setup_acflip_repo)"
  local ec rem block

  # (a) The guard's REAL firing condition is wider than "cites a commit or a
  # PR": a done row whose Evidence carries no docs/ai/tdd/ path at all fires
  # too, because the table-alone signal has nothing proving the tests passed
  # HERE. Both shapes the retired disjunction offered are in that set.
  ec="$(acflip_check_rc "$d" SPEC-7107)"
  [[ "$ec" == 1 ]] \
    || log_fail "TEST-008: a RUN_ID-only Evidence cell must exit 1 (got $ec): $(cat "$d/acflip-SPEC-7107.log")"
  assert_contains "$d/acflip-SPEC-7107.log" "AC-FLIP FAIL"
  assert_contains "$d/acflip-SPEC-7107.log" "Spec-AC-01"

  ec="$(acflip_check_rc "$d" SPEC-7108)"
  [[ "$ec" == 1 ]] \
    || log_fail "TEST-008: a suite-output-path-only Evidence cell must exit 1 (got $ec): $(cat "$d/acflip-SPEC-7108.log")"
  assert_contains "$d/acflip-SPEC-7108.log" "AC-FLIP FAIL"

  # (b) CONVERGENCE — the fixed point exists and is the one the two prose
  # surfaces must name: the same RUN_ID ACCOMPANYING a proof-log path passes.
  # Without this arm the pins below are wording checks; with it they are the
  # claim that following the printed instruction actually clears the guard.
  ec="$(acflip_check_rc "$d" SPEC-7109)"
  [[ "$ec" == 0 ]] \
    || log_fail "TEST-008: a RUN_ID accompanying a docs/ai/tdd/ path must exit 0 (got $ec): $(cat "$d/acflip-SPEC-7109.log")"
  assert_contains "$d/acflip-SPEC-7109.log" "AC-FLIP PASS"

  # (c) The printed remediation must name THAT shape and must not offer the
  # two rejected ones as substitutes — a guard whose remediation line repeats
  # the input it just refused leaves a compliant agent with no move to make.
  rem="$(grep -m1 '^Remediation:' "$d/acflip-SPEC-7107.log" || true)"
  if [[ -z "$rem" ]]; then
    log_fail "TEST-008: the AC-FLIP FAIL output carries no Remediation: line"
  fi
  case "$rem" in
    *"$ACFLIP_RETIRED_DISJUNCTION"*)
      log_fail "TEST-008: the remediation line still offers '$ACFLIP_RETIRED_DISJUNCTION', which this same guard rejects: $rem" ;;
  esac
  case "$rem" in
    *"docs/ai/tdd/"*) : ;;
    *) log_fail "TEST-008: the remediation line does not name the docs/ai/tdd/ proof path: $rem" ;;
  esac
  case "$rem" in
    *"$ACFLIP_ACCOMPANY_CLAUSE"*) : ;;
    *) log_fail "TEST-008: the remediation line does not say the accompanying shapes may not replace the proof path: $rem" ;;
  esac

  # (d) The same instruction on its other surface. .aai/ROLE_COMMON.md is what
  # an implementer reads BEFORE the guard ever runs, so a corrected guard and
  # an uncorrected bullet still produce the rejected cell.
  block="$(awk '/^## PRE-HANDOFF AC-TABLE RECONCILIATION/{f=1; print; next} f && /^## /{exit} f{print}' \
    "$PROJECT_ROOT/.aai/ROLE_COMMON.md")"
  if [[ -z "$block" ]]; then
    log_fail "TEST-008: .aai/ROLE_COMMON.md has no PRE-HANDOFF AC-TABLE RECONCILIATION block"
  fi
  case "$block" in
    *"$ACFLIP_RETIRED_DISJUNCTION"*)
      log_fail "TEST-008: the ROLE_COMMON bullet still offers '$ACFLIP_RETIRED_DISJUNCTION' as pre-handoff Evidence" ;;
  esac
  case "$block" in
    *"$ACFLIP_ACCOMPANY_CLAUSE"*) : ;;
    *) log_fail "TEST-008: the ROLE_COMMON bullet does not say the accompanying shapes may not replace the proof path" ;;
  esac

  rm -rf "$d"
  log_pass "Guard rejects proof-log-less cells and both prose surfaces name the shape it accepts (TEST-008)"
}

test_acflip_real_repo_clean() {  # TEST-005 / Spec-AC-05
  log_info "Test: real-repo strict audit stays CLEAN after the extraction; index generation idempotent (TEST-005)..."
  live_audit "$TEST_DIR/acflip-audit.log" --check --strict --no-event \
    || log_fail "TEST-005: real-repo docs-audit --check --strict must exit 0: $(tail -5 "$TEST_DIR/acflip-audit.log")"
  assert_contains "$TEST_DIR/acflip-audit.log" "Verdict: CLEAN"
  assert_contains "$TEST_DIR/acflip-audit.log" "False-open: 0"
  assert_not_contains "$TEST_DIR/acflip-audit.log" "CHECK FAILED"
  # This scope's own spec must survive its own guard: it is handed off open,
  # so its AC rows may not carry a delivery citation (the ordering note in the
  # spec's Implementation plan — the scope dogfoods itself).
  local ec=0
  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --ac-flip-check spec-ac-table-premature-flip-recurs \
    > "$TEST_DIR/acflip-self.log" 2>&1) || ec=$?
  [[ "$ec" == 0 ]] \
    || log_fail "TEST-005: this scope's own spec must pass its own guard (got $ec): $(cat "$TEST_DIR/acflip-self.log")"
  # Non-vacuity: an UNKNOWN flag falls through parseArgs to a full repository
  # audit that also exits 0, so the exit code alone cannot tell "the guard
  # passed" from "the guard does not exist".
  assert_contains "$TEST_DIR/acflip-self.log" "AC-FLIP PASS"
  # docs/INDEX.md regeneration is idempotent on a second run (live_index_pair
  # generated both runs once and restored the tracked file before returning).
  live_index_pair
  [[ "$(live_pair_rc 1)" == "0" ]] || log_fail "TEST-005: generate-docs-index.mjs must exit 0"
  [[ "$(live_pair_rc 2)" == "0" ]] || log_fail "TEST-005: generate-docs-index.mjs must exit 0 on the second run"
  cp "$LIVE_PAIR_DIR/run1.INDEX.md" "$TEST_DIR/acflip-index-1.md"
  diff <(index_strip_dated "$TEST_DIR/acflip-index-1.md") <(index_strip_dated "$LIVE_PAIR_DIR/run2.INDEX.md") > "$TEST_DIR/acflip-index-diff.txt" 2>&1 \
    || log_fail "TEST-005: generate-docs-index.mjs is not idempotent: $(head -20 "$TEST_DIR/acflip-index-diff.txt")"
  log_pass "Real-repo strict audit CLEAN, own spec passes its own guard, index generation idempotent (TEST-005)"
}
# AC-FLIP GUARD STANZAS (end)

# TEST-441 (spec-test-framework-sweep Spec-AC-24, fu-docsaudit-t003-red-on-new-doc)
# — a self-contained isolated fixture, independent of setup_fixture, so it can
# run in isolation via sourcing. A document present only in the working tree
# (untracked, never regenerated into docs/INDEX.md) must not make the audit
# arm FAIL; a genuine drift unrelated to that new document must still FAIL,
# so the tolerance for an in-flight new doc is not a blanket leniency.
setup_ac24_fixture() {
  # Self-sufficient: works whether or not the shared setup_fixture ran first
  # (single-test sourced RED/GREEN evidence capture never runs it).
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  local d="$TEST_DIR/iso-ac24-$1"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/issues" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  cat > "$d/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2026-01-01
stale_after_days: 90
scan_exclude: []
backlog_globs: []
YAML
  cat > "$d/docs/issues/ISSUE-001-seed.md" <<'MD'
---
id: ISSUE-001
type: issue
status: done
links:
  pr: []
---
# Seed issue

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | seeded      | done   | a1b2c3d  | —         | —     |
MD
  (cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test" \
    && git add -A && git commit -qm "chore: seed")
  # Committed docs/INDEX.md, generated for real, listing the one seed doc.
  (cd "$d" && git add -A -- docs >/dev/null 2>&1 || true; node .aai/scripts/generate-docs-index.mjs >/dev/null 2>&1)
  (cd "$d" && git add docs/INDEX.md && git commit -qm "chore: index")
  printf '%s' "$d"
}

test_441_untracked_new_doc_passes_genuine_drift_still_fails() {
  log_info "Test: a document present in the working tree and absent from the committed docs/INDEX.md does not fail the audit arm, and a genuine drift unrelated to it still does (TEST-441)..."
  local d rc out
  d="$(setup_ac24_fixture t441)"

  # Part A: add an UNTRACKED new doc, never regenerated into docs/INDEX.md.
  cat > "$d/docs/issues/ISSUE-002-new-untracked.md" <<'MD'
---
id: ISSUE-002
type: issue
status: draft
links:
  pr: []
---
# New untracked issue, mid-intake
MD
  rc=0
  out="$(cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event 2>&1)" || rc=$?
  if [[ "$rc" -ne 0 ]]; then
    log_info "TEST-441 Part A: an untracked new doc must not fail the audit arm (got rc=$rc): $(printf '%s' "$out" | tail -20)"
    log_fail "TEST-441 Part A: untracked new document"
  fi

  # Part B: on the SAME tree (untracked doc still present), also corrupt the
  # COMMITTED seed doc's frontmatter status to an unknown value — a genuine
  # violation (docs-audit-core.mjs: `unknown frontmatter status`), unrelated
  # to the untracked doc. The arm must still FAIL: tolerance for an in-flight
  # new doc is not a blanket leniency that also swallows a real violation.
  cat > "$d/docs/issues/ISSUE-001-seed.md" <<'MD'
---
id: ISSUE-001
type: issue
status: bogus-status
links:
  pr: []
---
# Seed issue

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | seeded      | done   | a1b2c3d  | —         | —     |
MD
  rc=0
  out="$(cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event 2>&1)" || rc=$?
  if [[ "$rc" -eq 0 ]]; then
    log_info "TEST-441 Part B: a genuine false-open drift must still fail the audit arm even with an untracked new doc present, got rc=0: $(printf '%s' "$out" | tail -20)"
    log_fail "TEST-441 Part B: genuine drift still fails"
  fi
  rm -rf "$d"
  log_pass "TEST-441 an untracked working-tree document does not fail the audit arm, and a genuine drift still does"
}

# ---------------------------------------------------------------------------
# spec-a-check-cannot-tell-silence-from-a-verdict (Spec-AC-08..11,
# TEST-1348..1351) — a CLEAN verdict must not read as "I looked and there was
# nothing" when it means "I could not read N of these tables" (M7), and a
# bare-"AC" table's status words must be checked like any other (M8).
# ---------------------------------------------------------------------------

# Self-sufficient (single-test sourced RED/GREEN capture never runs
# setup_fixture). Builds an isolated corpus under $TEST_DIR:
#   $2 contains "open"  -> a NON-terminal (status: draft) bare-"AC" table whose
#                          Status cell reads "green" (out of vocabulary)
#   $2 contains "done"  -> the IDENTICAL shape on a terminal (status: done) doc
#   $2 contains "plain" -> one ordinary doc with no AC-like table at all
setup_silence_fixture() {
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  local d="$TEST_DIR/iso-silence-$1" want="$2"
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/issues" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  if [[ "$want" == *plain* ]]; then
    cat > "$d/docs/issues/ISSUE-9210-plain.md" <<'MD'
---
id: ISSUE-9210
type: issue
status: draft
links:
  pr: []
---
# An ordinary doc with no AC-like table at all
MD
  fi
  if [[ "$want" == *open* ]]; then
    cat > "$d/docs/issues/ISSUE-9211-colset-open.md" <<'MD'
---
id: ISSUE-9211
type: issue
status: draft
links:
  pr: []
---
# Column-set shape, NON-terminal (issue 370's literal three-column table)

## Acceptance Criteria

| AC | Requirement | Status |
|----|-------------|--------|
| AC-001 | first table entry | green |
| AC-002 | second table entry | planned |
MD
  fi
  if [[ "$want" == *done* ]]; then
    cat > "$d/docs/issues/ISSUE-9212-colset-done.md" <<'MD'
---
id: ISSUE-9212
type: issue
status: done
links:
  pr: []
---
# The IDENTICAL shape on a terminal doc (report-only under --strict)

## Acceptance Criteria

| AC | Requirement | Status |
|----|-------------|--------|
| AC-001 | first table entry | green |
MD
  fi
  ( cd "$d" && git init -q && git config user.email test@example.com && git config user.name "AAI Test" \
    && git add -A && git commit -qm "chore: seed silence fixtures" )
  printf '%s' "$d"
}

# The digest headline of the LIVE repository, written to $1. Never a `cd`
# inside a command substitution (check-cd-subshell-leak.mjs ratchet).
silence_live_audit() {
  local out="$1"; shift
  local rc=0
  live_audit "$out" --check --no-event "$@" || rc=$?
  printf '%s' "$rc"
}

# The N printed by the "### Near-miss AC tables: N" section heading.
silence_section_count() {
  awk '/^### Near-miss AC tables: / { sub(/^### Near-miss AC tables: /, ""); print; exit }' "$1"
}
# The N printed by the headline "- Near-miss AC tables: N (...)" bullet.
silence_headline_count() {
  awk '/^- Near-miss AC tables: / { sub(/^- Near-miss AC tables: /, ""); sub(/ .*$/, ""); print; exit }' "$1"
}

test_1348_near_miss_headline_carries_the_count() {   # TEST-1348 / Spec-AC-08
  log_info "Test: the docs-audit headline carries the near-miss count split into blocking and report-only, and it equals the section count (TEST-1348)..."
  local d rc hl sec
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  d="$(setup_silence_fixture t1348 "plain open done")"

  rc=0
  ( cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event ) > "$d/hl.log" 2>&1 || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-1348: --check must exit 0 (got $rc): $(payload_preview "$(cat "$d/hl.log")")"

  grep -qF -- "- Near-miss AC tables: 2 (1 blocking, 1 report-only)" "$d/hl.log" \
    || log_fail "TEST-1348: the headline must carry the near-miss count split into blocking and report-only: $(payload_preview "$(cat "$d/hl.log")")"

  hl="$(silence_headline_count "$d/hl.log")"
  sec="$(silence_section_count "$d/hl.log")"
  [[ -n "$hl" && "$hl" == "$sec" ]] \
    || log_fail "TEST-1348 SEAM-3: headline count '$hl' must equal the section count '$sec' on the fixture"

  # SEAM-3 over the LIVE corpus: a renderer that drifts from the counter fails.
  rc="$(silence_live_audit "$TEST_DIR/silence-live-1348.log")"
  [[ "$rc" -eq 0 ]] || log_fail "TEST-1348: live --check must exit 0 (got $rc)"
  hl="$(silence_headline_count "$TEST_DIR/silence-live-1348.log")"
  sec="$(silence_section_count "$TEST_DIR/silence-live-1348.log")"
  [[ -n "$sec" ]] || log_fail "TEST-1348: live audit printed no near-miss section"
  [[ -n "$hl" ]] \
    || log_fail "TEST-1348: the live headline carries no near-miss count while the section reports $sec"
  [[ "$hl" == "$sec" ]] \
    || log_fail "TEST-1348 SEAM-3: live headline count '$hl' must equal the section count '$sec'"

  log_pass "The near-miss count is part of what the headline SAYS, and it agrees with the section"
}

test_1349_verdict_names_the_unreadable_tables() {   # TEST-1349 / Spec-AC-09
  log_info "Test: the Verdict line names the unreadable AC tables when any exist, stays bare CLEAN when none do, and keeps the literal 'Verdict: CLEAN' substring either way (TEST-1349)..."
  local d rc

  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  # Arm 1 — near-miss findings present and the corpus is otherwise clean.
  d="$(setup_silence_fixture t1349a "plain open")"
  rc=0
  ( cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event ) > "$d/v.log" 2>&1 || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-1349 arm 1: --check must exit 0 (got $rc): $(payload_preview "$(cat "$d/v.log")")"
  grep -qF "### Verdict: CLEAN (1 unreadable AC table(s) — report-only)" "$d/v.log" \
    || log_fail "TEST-1349 arm 1: the verdict must name the unreadable AC table count: $(payload_preview "$(cat "$d/v.log")")"
  # SEAM-4: three live suites match this as a SUBSTRING. A suffix is safe.
  assert_contains "$d/v.log" "Verdict: CLEAN"

  # Arm 2 — no near-miss finding anywhere: the bare form, byte for byte.
  d="$(setup_silence_fixture t1349b "plain")"
  rc=0
  ( cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event ) > "$d/v.log" 2>&1 || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-1349 arm 2: --check must exit 0 (got $rc): $(payload_preview "$(cat "$d/v.log")")"
  grep -qxF "### Verdict: CLEAN" "$d/v.log" \
    || log_fail "TEST-1349 arm 2: a corpus with no near-miss finding must print the bare verdict line: $(payload_preview "$(cat "$d/v.log")")"

  # Arm 3 — the LIVE corpus: CLEAN today, with 8 tables it could not read.
  rc="$(silence_live_audit "$TEST_DIR/silence-live-1349.log" --stale-open-advisory)"
  [[ "$rc" -eq 0 ]] || log_fail "TEST-1349 arm 3: live --check must exit 0 (got $rc)"
  assert_contains "$TEST_DIR/silence-live-1349.log" "Verdict: CLEAN"
  grep -qF "unreadable AC table(s) — report-only" "$TEST_DIR/silence-live-1349.log" \
    || log_fail "TEST-1349 arm 3: the live CLEAN verdict must name the unreadable AC tables it did not read"

  # Arm 4 — a BLOCKING near-miss under --strict. Codex and Copilot both caught
  # this independently on PR #421: the suffix said "report-only" unconditionally,
  # so a non-terminal doc whose AC table cannot be read rendered as
  # `CLEAN (1 unreadable AC table(s) — report-only)` and was then followed by
  # CHECK FAILED -- a line claiming a disposition it did not earn, which is the
  # very defect this spec exists to remove. Arms 1-3 never saw it because all
  # three run without --strict or over a corpus with nothing blocking.
  d="$(setup_silence_fixture t1349d "open")"
  rc=0
  ( cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event ) > "$d/v.log" 2>&1 || rc=$?
  [[ "$rc" -ne 0 ]] || log_fail "TEST-1349 arm 4: --check --strict over a non-terminal unreadable AC table must hard-fail (got $rc)"
  if grep -qF "unreadable AC table(s) — report-only" "$d/v.log"; then
    log_fail "TEST-1349 arm 4: a BLOCKING near-miss must never be labelled report-only: $(payload_preview "$(cat "$d/v.log")")"
  fi
  grep -qF "1 blocking" "$d/v.log" \
    || log_fail "TEST-1349 arm 4: the verdict must name the blocking near-miss count: $(payload_preview "$(cat "$d/v.log")")"
  assert_contains "$d/v.log" "Verdict: CLEAN"

  log_pass "The verdict stops being silent about what the audit could not read, never calls a blocking finding report-only, and the live-CLEAN substring survives"
}

test_1350_bare_ac_status_words_are_checked() {   # TEST-1350 / Spec-AC-10
  log_info "Test: a bare-'AC' table whose Status reads 'green' yields BOTH column-set and status-vocabulary, in docs-audit and in INDEX.violations.md (TEST-1350)..."
  local d rc
  d="$(setup_silence_fixture t1350 "open")"
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"

  rc=0
  ( cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event ) > "$d/nm.log" 2>&1 || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-1350: --check must exit 0 (got $rc): $(payload_preview "$(cat "$d/nm.log")")"
  extract_section_h3 "$d/nm.log" "### Near-miss AC tables" > "$d/nm-sec.txt" 2>/dev/null || true
  grep -qF "column-set" "$d/nm-sec.txt" \
    || log_fail "TEST-1350: the bare-AC shape must still report column-set: $(payload_preview "$(cat "$d/nm.log")")"
  grep -qF "status-vocabulary" "$d/nm-sec.txt" \
    || log_fail "TEST-1350: a bare-AC table's out-of-vocabulary status word must ALSO report status-vocabulary: $(payload_preview "$(cat "$d/nm.log")")"
  grep -qF 'status "green"' "$d/nm-sec.txt" \
    || log_fail "TEST-1350: the status-vocabulary finding must name the offending word: $(payload_preview "$(cat "$d/nm-sec.txt")")"
  # The canonical word on the SAME table is a negative control: no finding.
  grep -qF 'status "planned"' "$d/nm-sec.txt" \
    && log_fail "TEST-1350: a canonical status word must never be reported: $(payload_preview "$(cat "$d/nm-sec.txt")")"

  # SEAM-2 — generate-docs-index.mjs recomputes the SAME detector, so the
  # widened finding must reach INDEX.violations.md for this NON-terminal doc.
  rc=0
  ( cd "$d" && node .aai/scripts/generate-docs-index.mjs ) > "$d/gen.log" 2>&1 || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-1350 SEAM-2: generate-docs-index must exit 0 (got $rc): $(payload_preview "$(cat "$d/gen.log")")"
  assert_file "$d/docs/INDEX.violations.md"
  # writeViolationsReport renders each warning's DETAIL, never its kind, so the
  # crossing assertion is on the detail text the widened row walk produces.
  grep -qF 'status "green" for AC-001 is outside' "$d/docs/INDEX.violations.md" \
    || log_fail "TEST-1350 SEAM-2: INDEX.violations.md must carry the widened status-vocabulary finding: $(payload_preview "$(cat "$d/docs/INDEX.violations.md")")"

  log_pass "A bare-AC table's rows are vocabulary-checked, in both consumers of the shared detector"
}

test_1351_live_corpus_near_miss_set_is_dispositioned() {   # TEST-1351 / Spec-AC-11
  log_info "Test: --check --strict over the live tree exits 0 and every near-miss document it names is dispositioned in the spec (TEST-1351)..."
  local rc spec disp live id missing=""
  local -a cands=()
  [[ -n "$TEST_DIR" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  # Glob on the SLUG, never the SPEC-DRAFT filename: the number allocator
  # renames the file at close and a pinned name would silently stop gating.
  cands=( "$PROJECT_ROOT"/docs/specs/*spec-a-check-cannot-tell-silence-from-a-verdict.md )
  spec="${cands[0]}"
  [[ -f "$spec" ]] \
    || log_fail "TEST-1351: the ride's spec is not on disk — the disposition gate has nothing to read"

  rc=0
  live_audit "$TEST_DIR/silence-strict.log" --check --strict --no-event || rc=$?
  [[ "$rc" -eq 0 ]] \
    || log_fail "TEST-1351: --check --strict over the live tree must stay exit 0 (got $rc): $(payload_preview "$(cat "$TEST_DIR/silence-strict.log")")"

  disp="$TEST_DIR/silence-disposition.txt"
  extract_section "$spec" "## Disposition of the live corpus" > "$disp" 2>/dev/null || true
  [[ -s "$disp" ]] || log_fail "TEST-1351: the spec carries no '## Disposition of the live corpus' section"

  extract_section_h3 "$TEST_DIR/silence-strict.log" "### Near-miss AC tables" > "$TEST_DIR/silence-nm-sec.txt" 2>/dev/null || true
  live="$TEST_DIR/silence-live-ids.txt"
  awk -F'|' '/^\| / && NF > 2 { gsub(/^[ \t]+|[ \t]+$/, "", $2); if ($2 != "Doc" && $2 != "" && $2 !~ /^-+$/) print $2 }' \
    "$TEST_DIR/silence-nm-sec.txt" | LC_ALL=C sort -u > "$live"

  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    grep -qF "$id" "$disp" || missing="$missing $id"
  done < "$live"
  [[ -z "$missing" ]] \
    || log_fail "TEST-1351: near-miss finding(s) over the live corpus with no written disposition:$missing"

  log_pass "Every near-miss document over the live corpus is dispositioned, and --check --strict still exits 0"
}

test_deterministic_index_no_clock_line() { # TEST-001 / Spec-AC-01 (SPEC-0227)
  log_info "Test: generate-docs-index produces deterministic output with no clock line (TEST-001)..."
  # The pair was generated, snapshotted and the real files restored by
  # live_index_pair BEFORE any assertion here, so this arm no longer leaves a
  # regenerated INDEX.md behind for setup_indexarm_snapshots to read as the
  # "committed" index (the restore-order defect, TEST-2205).
  live_index_pair
  [[ "$(live_pair_rc 1)" == "0" ]] || log_fail "TEST-001: generate-docs-index.mjs must exit 0 on run 1"
  [[ "$(live_pair_rc 2)" == "0" ]] || log_fail "TEST-001: generate-docs-index.mjs must exit 0 on run 2"

  local n f
  for n in 1 2; do
    for f in INDEX.md INDEX.audit.md INDEX.violations.md; do
      if [[ -f "$LIVE_PAIR_DIR/run$n.$f" ]]; then
        grep -q '^Generated:' "$LIVE_PAIR_DIR/run$n.$f" \
          && log_fail "TEST-001: docs/$f (run $n) must not carry a Generated: clock line"
      fi
    done
  done
  [[ -s "$LIVE_PAIR_DIR/run1.INDEX.md" ]] || log_fail "TEST-001: run 1 produced no docs/INDEX.md"

  local snap1="$LIVE_PAIR_DIR/run1.INDEX.md"
  local snap2="$LIVE_PAIR_DIR/run2.INDEX.md"

  diff -u "$snap1" "$snap2" >/dev/null \
    || log_fail "TEST-001: multiple runs of generate-docs-index.mjs over an unmodified tree must produce 0 diff"

  log_pass "generate-docs-index produces deterministic output with no clock line (TEST-001)"
}

# docs-index-broken-refs-scope — disposable repo for generate-docs-index.mjs.
# The generator under test is the PROJECT_ROOT script. These functions do not
# cd the caller to PROJECT_ROOT and do not reuse setup_fixture's TEST_DIR.
br_with_repo() {
  local mode="$1"
  local dir
  dir="$(mktemp -d "${TMPDIR:-/tmp}/aai-broken-refs.XXXXXX")"
  if [[ "$mode" != "nogit" ]]; then
    git -C "$dir" init -q
    git -C "$dir" config user.email "test@example.com"
    git -C "$dir" config user.name "AAI Test"
  fi
  printf '%s\n' "$dir"
}

br_write() {
  local dir="$1" rel="$2"
  mkdir -p "$dir/$(dirname "$rel")"
  cat > "$dir/$rel"
}

br_commit_all() {
  git -C "$1" add -A
  git -C "$1" commit -qm "fixture"
}

br_spec_md() {
  local id="$1" notes="$2"
  cat <<MD
---
id: ${id}
type: spec
status: draft
---

# ${id}

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | row | planned | — | — | ${notes} |
MD
}

br_generate() {
  local dir="$1"
  local rc
  set +e
  (cd "$dir" && node "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" >"$dir/br-stdout.txt" 2>"$dir/br-stderr.txt")
  rc=$?
  set -e
  printf '%s\n' "$rc"
}

br_occurs() {
  local file="$1" needle="$2"
  local hits
  hits="$(grep -o -F "$needle" "$file" || true)"
  if [[ -z "$hits" ]]; then
    printf '0\n'
  else
    printf '%s\n' "$hits" | wc -l | tr -d ' '
  fi
}

br_wrote_count() {
  local file="$1" n="$2"
  local hits
  hits="$(grep -E "^Wrote docs/INDEX.md \\([0-9]+ docs, [0-9]+ overdue, [0-9]+ deferred, ${n} broken refs\\)\$" "$file" || true)"
  if [[ -z "$hits" ]]; then
    printf '0\n'
  else
    printf '%s\n' "$hits" | wc -l | tr -d ' '
  fi
}

br_section() {
  extract_section "$1/docs/INDEX.md" "## Broken references"
}

br_data_rows() {
  br_section "$1" | grep -F '| NOT FOUND |' || true
}

br_fail_rm() {
  local dir="$1"
  shift
  rm -rf "$dir"
  log_fail "$@"
}

test_broken_refs_source_missing() {
  local dir rc sec wrote1 wrote2 rows
  dir="$(br_with_repo git)"
  br_write "$dir" ".aai/scripts/a.mjs" <<'EOF'
docs/missing-a.md
EOF
  br_write "$dir" "tests/z.sh" <<'EOF'
docs/missing-z.md
EOF
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-001 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 2)" == "1" ]] || br_fail_rm "$dir" "TEST-001 expected one Wrote line with 2 broken refs"
  [[ "$(br_occurs "$dir/br-stdout.txt" "broken refs")" == "1" ]] || br_fail_rm "$dir" "TEST-001 broken refs substring was not once"
  sec="$(br_section "$dir")"
  assert_payload_contains "$sec" '## Broken references (2)' "TEST-001 section heading was not Broken references (2)"
  rows="$(br_data_rows "$dir")"
  assert_payload_contains "$rows" '| .aai/scripts/a.mjs | docs/missing-a.md | NOT FOUND |' "TEST-001 missing row for .aai/scripts/a.mjs"
  assert_payload_contains "$rows" '| tests/z.sh | docs/missing-z.md | NOT FOUND |' "TEST-001 missing row for tests/z.sh"
  [[ "${rows%%$'\n'*}" == '| .aai/scripts/a.mjs | docs/missing-a.md | NOT FOUND |' ]] || br_fail_rm "$dir" "TEST-001 first data row was not .aai/scripts/a.mjs"
  [[ "$(printf '%s\n' "$rows" | sed -n '2p')" == '| tests/z.sh | docs/missing-z.md | NOT FOUND |' ]] || br_fail_rm "$dir" "TEST-001 second data row was not tests/z.sh"
  wrote1="$(grep -E '^Wrote docs/INDEX.md ' "$dir/br-stdout.txt" || true)"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-001 second generator exit $rc"
  wrote2="$(grep -E '^Wrote docs/INDEX.md ' "$dir/br-stdout.txt" || true)"
  [[ "$wrote1" == "$wrote2" ]] || br_fail_rm "$dir" "TEST-001 second run Wrote line differed"
  [[ "$(br_section "$dir")" == "$sec" ]] || br_fail_rm "$dir" "TEST-001 second run section differed"
  rm -rf "$dir"
  log_pass "source-tree missing docs paths are listed (TEST-001)"
}

test_broken_refs_both_clean_is_zero() {
  local dir rc sec
  dir="$(br_with_repo git)"
  br_write "$dir" "docs/TECHNOLOGY.md" <<'EOF'
# technology
EOF
  br_write "$dir" ".aai/scripts/cite.mjs" <<'EOF'
docs/TECHNOLOGY.md
EOF
  br_spec_md "SPEC-0001" "→ SPEC-0001" | br_write "$dir" "docs/specs/SPEC-0001.md"
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-002 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 0)" == "1" ]] || br_fail_rm "$dir" "TEST-002 expected one Wrote line with 0 broken refs"
  [[ "$(br_occurs "$dir/br-stdout.txt" "broken refs")" == "1" ]] || br_fail_rm "$dir" "TEST-002 broken refs substring was not once"
  sec="$(br_section "$dir")"
  assert_payload_contains "$sec" '## Broken references (0)' "TEST-002 section heading was not Broken references (0)"
  assert_payload_has_line "$sec" '_None._' "TEST-002 section body was not _None._"
  assert_payload_not_contains "$sec" 'NOT FOUND' "TEST-002 clean tree listed a broken ref"
  rm -rf "$dir"
  log_pass "both walks clean is 0 broken refs (TEST-002)"
}

test_broken_refs_ac_notes_still_counted() {
  local dir rc rows
  dir="$(br_with_repo git)"
  br_spec_md "SPEC-0001" "→ NOPE-9999" | br_write "$dir" "docs/specs/SPEC-0001.md"
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-003 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 1)" == "1" ]] || br_fail_rm "$dir" "TEST-003 expected count 1"
  [[ "$(br_occurs "$dir/br-stdout.txt" "broken refs")" == "1" ]] || br_fail_rm "$dir" "TEST-003 broken refs substring was not once"
  rows="$(br_data_rows "$dir")"
  [[ "$rows" == '| SPEC-0001/Spec-AC-01 | NOPE-9999 | NOT FOUND |' ]] || br_fail_rm "$dir" "TEST-003 row was not SPEC-0001/Spec-AC-01 NOPE-9999"
  rm -rf "$dir"
  log_pass "acceptance-criteria Notes arrow is still counted (TEST-003)"
}

test_broken_refs_non_paths_ignored() {
  local dir rc sec
  dir="$(br_with_repo git)"
  br_write "$dir" ".aai/scripts/noise.mjs" <<'EOF'
SPEC-9999
→ SPEC-9999
docs/not-a-file
docs/*.{md,txt}
docs/Foo.MD
docs/../outside.md
https://example.com/blob/docs/missing.md
EOF
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-004 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 0)" == "1" ]] || br_fail_rm "$dir" "TEST-004 expected count 0"
  sec="$(br_section "$dir")"
  assert_payload_has_line "$sec" '_None._' "TEST-004 section body was not _None._"
  assert_payload_not_contains "$sec" 'NOT FOUND' "TEST-004 counted a non-path token"
  rm -rf "$dir"
  log_pass "prose ids and non-path docs tokens are ignored (TEST-004)"
}

test_broken_refs_dedup_per_file() {
  local dir rc rows n
  dir="$(br_with_repo git)"
  br_write "$dir" ".aai/scripts/twice.mjs" <<'EOF'
docs/missing-dedup.md
docs/missing-dedup.md
EOF
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-005 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 1)" == "1" ]] || br_fail_rm "$dir" "TEST-005 expected count 1"
  rows="$(br_data_rows "$dir")"
  n="$(printf '%s\n' "$rows" | sed '/^$/d' | wc -l | tr -d ' ')"
  [[ "$n" == "1" ]] || br_fail_rm "$dir" "TEST-005 expected one data row, got $n"
  [[ "$rows" == '| .aai/scripts/twice.mjs | docs/missing-dedup.md | NOT FOUND |' ]] || br_fail_rm "$dir" "TEST-005 row was not the deduped path"
  rm -rf "$dir"
  log_pass "one row per source file and path (TEST-005)"
}

test_broken_refs_one_signal() {
  local dir rc rows
  dir="$(br_with_repo git)"
  br_spec_md "SPEC-0002" "→ NOPE-9999" | br_write "$dir" "docs/specs/SPEC-0002.md"
  br_write "$dir" ".aai/scripts/cite.mjs" <<'EOF'
docs/missing-from-source.md
EOF
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-006 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 2)" == "1" ]] || br_fail_rm "$dir" "TEST-006 expected one Wrote line with 2 broken refs"
  [[ "$(br_occurs "$dir/br-stdout.txt" "broken refs")" == "1" ]] || br_fail_rm "$dir" "TEST-006 broken refs substring was not once"
  rows="$(br_data_rows "$dir")"
  [[ "${rows%%$'\n'*}" == '| SPEC-0002/Spec-AC-01 | NOPE-9999 | NOT FOUND |' ]] || br_fail_rm "$dir" "TEST-006 first row was not the arrow id"
  [[ "$(printf '%s\n' "$rows" | sed -n '2p')" == '| .aai/scripts/cite.mjs | docs/missing-from-source.md | NOT FOUND |' ]] || br_fail_rm "$dir" "TEST-006 second row was not the source path"
  rm -rf "$dir"
  log_pass "arrow id and source path share one count (TEST-006)"
}

test_broken_refs_excluded_trees() {
  local dir rc
  dir="$(br_with_repo git)"
  br_write "$dir" "tests/_archive/old.sh" <<'EOF'
docs/missing-from-under-archive.md
EOF
  br_write "$dir" "tests/skills/archive/note.sh" <<'EOF'
docs/missing-from-archive-segment.md
EOF
  br_write "$dir" "tests/node_modules/pkg/cite.mjs" <<'EOF'
docs/missing-from-node-modules.md
EOF
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-007 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 0)" == "1" ]] || br_fail_rm "$dir" "TEST-007 expected count 0"
  rm -rf "$dir"
  log_pass "excluded segments are not counted (TEST-007)"
}

test_broken_refs_closed_root_set() {
  local dir rc
  dir="$(br_with_repo git)"
  br_write "$dir" "src/a.mjs" <<'EOF'
docs/missing-from-src.md
EOF
  br_write "$dir" ".aai/templates/cite.mjs" <<'EOF'
docs/missing-from-templates.md
EOF
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-008 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 0)" == "1" ]] || br_fail_rm "$dir" "TEST-008 expected count 0"
  rm -rf "$dir"
  log_pass "roots outside the closed set are not counted (TEST-008)"
}

test_broken_refs_services_root() {
  local dir rc rows
  dir="$(br_with_repo git)"
  br_write "$dir" "services/api.ts" <<'EOF'
docs/missing-from-api.md
EOF
  br_write "$dir" "services/tool.ps1" <<'EOF'
docs/missing-from-ps1.md
EOF
  br_write "$dir" "services/note.txt" <<'EOF'
docs/missing-from-txt.md
EOF
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-009 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 2)" == "1" ]] || br_fail_rm "$dir" "TEST-009 expected count 2"
  rows="$(br_data_rows "$dir")"
  [[ "${rows%%$'\n'*}" == '| services/api.ts | docs/missing-from-api.md | NOT FOUND |' ]] || br_fail_rm "$dir" "TEST-009 first source was not services/api.ts"
  [[ "$(printf '%s\n' "$rows" | sed -n '2p')" == '| services/tool.ps1 | docs/missing-from-ps1.md | NOT FOUND |' ]] || br_fail_rm "$dir" "TEST-009 second source was not services/tool.ps1"
  assert_payload_not_contains "$rows" 'note.txt' "TEST-009 counted services/note.txt"
  rm -rf "$dir"
  log_pass "services ts and ps1 are counted (TEST-009)"
}

test_broken_refs_untracked_skipped() {
  local dir rc
  dir="$(br_with_repo git)"
  br_write "$dir" ".aai/scripts/cite.mjs" <<'EOF'
docs/missing-untracked.md
EOF
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-010 generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 0)" == "1" ]] || br_fail_rm "$dir" "TEST-010 expected count 0 for an untracked file"
  rm -rf "$dir"
  log_pass "untracked files are not counted (TEST-010)"
}

test_broken_refs_nongit_note() {
  local dir rc phrase
  dir="$(br_with_repo nogit)"
  br_write "$dir" ".aai/scripts/cite.mjs" <<'EOF'
docs/missing-nongit.md
EOF
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "TEST-011 generator exit $rc"
  phrase="$(br_occurs "$dir/br-stderr.txt" "source-ref walk falls back to a working-tree walk")"
  [[ "$phrase" == "1" ]] || br_fail_rm "$dir" "TEST-011 fallback phrase count was $phrase"
  grep -qF '.aai/scripts' "$dir/br-stderr.txt" || br_fail_rm "$dir" "TEST-011 stderr did not name .aai/scripts"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 1)" == "1" ]] || br_fail_rm "$dir" "TEST-011 expected stdout count 1"
  rm -rf "$dir"
  log_pass "non-git root prints one fallback NOTE and counts the file (TEST-011)"
}

test_broken_refs_selector_isolates() {
  # The no-arg path calls this function. When the early return is absent, the
  # nested invocation is that same no-arg path, so a second entry must not
  # start another nest. The outer invocation still sees the banner.
  if [[ "${AAI_BROKEN_REFS_NEST:-}" == "1" ]]; then
    return 0
  fi
  local out rc
  set +e
  out="$(AAI_BROKEN_REFS_NEST=1 bash "$SUITE_FILE" test_broken_refs_both_clean_is_zero 2>&1)"
  rc=$?
  set -e
  assert_payload_not_contains "$out" 'Testing aai-docs-audit skill' "TEST-012 nested run printed the full-suite banner"
  [[ "$rc" == "0" ]] || log_fail "TEST-012 nested selector exit $rc"
  assert_payload_contains "$out" 'both walks clean is 0 broken refs (TEST-002)' "TEST-012 nested stdout lacked the TEST-002 pass text"
  log_pass "one argument runs only that function (TEST-012)"
}

# Fixture paths are assembled at runtime. A contiguous docs/*.md literal in this
# tracked file would itself become a broken-reference row.
test_broken_refs_vanished_tracked_skipped() {
  local dir rc rows kept gone expect
  dir="$(br_with_repo git)"
  kept="$(printf 'docs/%s.md' 'missing-kept')"
  gone="$(printf 'docs/%s.md' 'missing-gone')"
  printf '%s\n' "$kept" | br_write "$dir" ".aai/scripts/cite.mjs"
  printf '%s\n' "$gone" | br_write "$dir" ".aai/scripts/gone.mjs"
  br_commit_all "$dir"
  rm "$dir/.aai/scripts/gone.mjs"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "vanished tracked source: generator exit $rc"
  grep -qF 'NOTE: .aai/scripts/gone.mjs is tracked but absent on disk' "$dir/br-stderr.txt" \
    || br_fail_rm "$dir" "vanished tracked source: stderr did not name gone.mjs"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 1)" == "1" ]] || br_fail_rm "$dir" "vanished tracked source: expected count 1"
  rows="$(br_data_rows "$dir")"
  expect="$(printf '| .aai/scripts/cite.mjs | docs/%s.md | NOT FOUND |' 'missing-kept')"
  [[ "$rows" == "$expect" ]] \
    || br_fail_rm "$dir" "vanished tracked source: kept row missing or gone.mjs was counted: $rows"
  rm -rf "$dir"
  log_pass "tracked-but-absent source is named in a NOTE and left out of the count"
}

test_broken_refs_generator_companions_ignored() {
  local dir rc rows expect
  dir="$(br_with_repo git)"
  {
    printf 'docs/%s.md\n' 'INDEX'
    printf 'docs/%s.md\n' 'INDEX.audit'
    printf 'docs/%s.md\n' 'INDEX.violations'
    printf 'docs/%s.md\n' 'missing-real'
  } | br_write "$dir" ".aai/scripts/cite.mjs"
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "generator companions: generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 1)" == "1" ]] || br_fail_rm "$dir" "generator companions: expected count 1"
  rows="$(br_data_rows "$dir")"
  expect="$(printf '| .aai/scripts/cite.mjs | docs/%s.md | NOT FOUND |' 'missing-real')"
  [[ "$rows" == "$expect" ]] \
    || br_fail_rm "$dir" "generator companions: only the real missing path should be a row: $rows"
  rm -rf "$dir"
  log_pass "generator-owned companions are not broken refs"
}

test_broken_refs_retired_draft_not_a_row() {
  local dir rc rows numbered draft inflight expect
  dir="$(br_with_repo git)"
  numbered="$(printf 'docs/issues/%s.md' 'CHANGE-0012-widget')"
  draft="$(printf 'docs/issues/%s.md' 'CHANGE-DRAFT-widget')"
  inflight="$(printf 'docs/issues/%s.md' 'CHANGE-DRAFT-inflight')"
  printf '# numbered successor\n' | br_write "$dir" "$numbered"
  printf '%s\n' "$draft" "$inflight" | br_write "$dir" "tests/cite.sh"
  br_commit_all "$dir"
  rc="$(br_generate "$dir")"
  [[ "$rc" == "0" ]] || br_fail_rm "$dir" "retired draft: generator exit $rc"
  [[ "$(br_wrote_count "$dir/br-stdout.txt" 1)" == "1" ]] || br_fail_rm "$dir" "retired draft: expected count 1"
  rows="$(br_data_rows "$dir")"
  expect="$(printf '| tests/cite.sh | docs/issues/%s.md | NOT FOUND |' 'CHANGE-DRAFT-inflight')"
  [[ "$rows" == "$expect" ]] \
    || br_fail_rm "$dir" "retired draft: inflight row missing or numbered successor was counted: $rows"
  rm -rf "$dir"
  log_pass "a draft path with a numbered successor is not a broken ref"
}

# ============================================================================
# docs-audit-suite-speed (TEST-2201..2211): the shared live-corpus helper
# library, its self-tests, the Node closeout batch and the note/measurement
# checks. Every function below runs alone under single-function dispatch
# (`bash tests/skills/test-aai-docs-audit.sh <function>`) and names its TEST id
# in every failure message.
# ============================================================================

# Gate shared by the TEST-2202..2205 selectors: the helper must be loaded, and
# a scratch directory must exist (single dispatch skips setup_fixture).
live_test_prepare() {  # $1 = TEST id
  declare -F live_audit >/dev/null 2>&1 \
    || log_fail "$1: live_audit is not defined — tests/skills/lib/docs-audit-live.sh is not sourced by the suite"
  [[ -n "${TEST_DIR:-}" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
}

# A committed fixture repository with a generated, committed docs/INDEX.md and
# NO violations companion. Echoes the repo path.
live_test_repo() {  # $1 = name
  local d
  d="$(setup_silence_fixture "$1" "plain")"
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs >/dev/null 2>&1 \
    && git add docs/INDEX.md && git commit -qm "docs: index") \
    || log_fail "live fixture $1: could not generate and commit the fixture index"
  printf '%s' "$d"
}

# Point the helper at a fixture for one test; live_test_leave undoes it.
LIVE_TEST_SAVED_ROOT=""
LIVE_TEST_SAVED_CACHE=""
live_test_enter() {  # $1 = fixture root, $2 = cache dir
  LIVE_TEST_SAVED_ROOT="${LIVE_ROOT:-}"
  LIVE_TEST_SAVED_CACHE="${LIVE_CACHE_DIR:-}"
  LIVE_ROOT="$1"
  LIVE_CACHE_DIR="$2"
}
live_test_leave() {
  LIVE_ROOT="$LIVE_TEST_SAVED_ROOT"
  LIVE_CACHE_DIR="$LIVE_TEST_SAVED_CACHE"
}

test_2202_live_audit_memo() {  # TEST-2202 / Spec-AC-02
  log_info "Test: live_audit launches once per argument list and fingerprint, relaunches after an index change (TEST-2202)..."
  live_test_prepare TEST-2202
  local d rc1=0 rc2=0 rc3=0 rc4=0 n
  d="$(live_test_repo t2202)"
  live_test_enter "$d" "$TEST_DIR/live-cache-t2202"

  live_audit "$d/o1.log" --check --no-event || rc1=$?
  live_audit "$d/o2.log" --check --no-event || rc2=$?
  [[ -s "$d/o1.log" ]] || log_fail "TEST-2202: the first live_audit produced no output"
  [[ "$rc1" -eq "$rc2" ]] || log_fail "TEST-2202: a cache hit must return the stored exit code ($rc1 vs $rc2)"
  cmp -s "$d/o1.log" "$d/o2.log" || log_fail "TEST-2202: a cache hit must hand back byte-identical output"
  n="$(live_launch_count audit)"
  [[ "$n" -eq 1 ]] || log_fail "TEST-2202: one argument list must launch once, got $n launches"

  # Positive control: a DIFFERENT argument list launches, and a nonzero exit
  # code is stored and returned from the cache too.
  live_audit "$d/g1.log" --gate SPEC-9999 || rc3=$?
  live_audit "$d/g2.log" --gate SPEC-9999 || rc4=$?
  [[ "$rc3" -eq 2 && "$rc4" -eq 2 ]] \
    || log_fail "TEST-2202: --gate on an unresolved id exits 2 from a launch and from the cache (got $rc3 and $rc4)"
  cmp -s "$d/g1.log" "$d/g2.log" || log_fail "TEST-2202: the cached nonzero run must hand back identical output"
  n="$(live_launch_count audit)"
  [[ "$n" -eq 2 ]] || log_fail "TEST-2202: a second argument list must launch once more, got $n launches"

  # Invalidation: rewriting INDEX.md, adding a violations companion and moving
  # HEAD each relaunch the first argument list.
  printf '\n<!-- rewritten by TEST-2202 -->\n' >> "$d/docs/INDEX.md"
  live_audit "$d/o3.log" --check --no-event || true
  n="$(live_launch_count audit)"
  [[ "$n" -eq 3 ]] || log_fail "TEST-2202: rewriting docs/INDEX.md must relaunch, got $n launches"
  printf 'companion\n' > "$d/docs/INDEX.violations.md"
  live_audit "$d/o4.log" --check --no-event || true
  n="$(live_launch_count audit)"
  [[ "$n" -eq 4 ]] || log_fail "TEST-2202: a new docs/INDEX.violations.md must relaunch, got $n launches"
  (cd "$d" && git commit -q --allow-empty -m "chore: move HEAD")
  live_audit "$d/o5.log" --check --no-event || true
  n="$(live_launch_count audit)"
  [[ "$n" -eq 5 ]] || log_fail "TEST-2202: a new HEAD commit must relaunch, got $n launches"

  live_test_leave
  log_pass "live_audit memoizes per argument list and fingerprint, and relaunches on each fingerprint input (TEST-2202)"
}

test_2203_live_audit_verify_mode() {  # TEST-2203 / Spec-AC-02
  log_info "Test: AAI_DOCS_AUDIT_LIVE_VERIFY=1 re-runs every cache hit and fails on a difference (TEST-2203)..."
  live_test_prepare TEST-2203
  local d out rc cached
  d="$(live_test_repo t2203)"
  live_test_enter "$d" "$TEST_DIR/live-cache-t2203"

  live_audit "$d/o1.log" --check --no-event || true
  # Control: an uncorrupted hit under verify mode passes and says nothing.
  rc=0
  out="$( ( AAI_DOCS_AUDIT_LIVE_VERIFY=1 live_audit "$d/o2.log" --check --no-event ) 2>&1 )" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-2203: an uncorrupted cache hit must pass under verify mode: $(payload_preview "$out")"
  assert_payload_not_contains "$out" "LIVE-CACHE MISMATCH" "TEST-2203: an uncorrupted hit must not report a mismatch"

  # Corrupt the stored output; the next verified hit must fail by name.
  cached=( "$LIVE_CACHE_DIR"/audit-*.out )
  [[ -f "${cached[0]}" ]] || log_fail "TEST-2203: the cache holds no stored output to corrupt"
  printf 'corrupted by TEST-2203\n' >> "${cached[0]}"
  rc=0
  out="$( ( AAI_DOCS_AUDIT_LIVE_VERIFY=1 live_audit "$d/o3.log" --check --no-event ) 2>&1 )" || rc=$?
  [[ "$rc" -ne 0 ]] || log_fail "TEST-2203: a corrupted cache hit must fail under verify mode"
  assert_payload_contains "$out" "LIVE-CACHE MISMATCH" "TEST-2203: the failure must name LIVE-CACHE MISMATCH"

  live_test_leave
  log_pass "Verify mode passes an intact hit and fails a corrupted one by name (TEST-2203)"
}

test_2204_live_index_pair_restores() {  # TEST-2204 / Spec-AC-03
  log_info "Test: live_index_pair restores INDEX.md and removes a companion it created (TEST-2204)..."
  live_test_prepare TEST-2204
  local d before n rc1 rc2
  d="$(live_test_repo t2204)"
  # A tracked near-miss document the committed index does not list: the
  # generator now writes a violations companion the repository did not have.
  cat > "$d/docs/issues/ISSUE-9241-colset-open.md" <<'MD'
---
id: ISSUE-9241
type: issue
status: draft
links:
  pr: []
---
# Column-set shape on a NON-terminal doc

## Acceptance Criteria

| AC | Requirement | Status |
|----|-------------|--------|
| AC-001 | first table entry | green |
MD
  (cd "$d" && git add docs/issues && git commit -qm "docs: add near-miss doc") \
    || log_fail "TEST-2204: could not commit the near-miss fixture document"
  before="$TEST_DIR/t2204-index.before"
  cp "$d/docs/INDEX.md" "$before"
  [[ ! -e "$d/docs/INDEX.violations.md" ]] || log_fail "TEST-2204: the fixture must start without a violations companion"

  live_test_enter "$d" "$TEST_DIR/live-cache-t2204"
  live_index_pair
  cmp -s "$before" "$d/docs/INDEX.md" \
    || log_fail "TEST-2204: INDEX.md must be byte-identical to its pre-pair content after live_index_pair"
  [[ ! -e "$d/docs/INDEX.violations.md" ]] \
    || log_fail "TEST-2204: a violations companion created by the pair must be removed again"
  rc1="$(live_pair_rc 1)"; rc2="$(live_pair_rc 2)"
  [[ "$rc1" -eq 0 && "$rc2" -eq 0 ]] || log_fail "TEST-2204: both generator runs must exit 0 (got $rc1 and $rc2)"
  [[ -s "$LIVE_PAIR_DIR/run1.INDEX.md" && -s "$LIVE_PAIR_DIR/run2.INDEX.md" ]] \
    || log_fail "TEST-2204: both INDEX.md snapshots must exist and be non-empty"
  [[ -s "$LIVE_PAIR_DIR/run1.INDEX.violations.md" && -s "$LIVE_PAIR_DIR/run2.INDEX.violations.md" ]] \
    || log_fail "TEST-2204: both violations snapshots must exist — the pair must have produced the companion before removing it"
  cmp -s "$before" "$LIVE_PAIR_DIR/run1.INDEX.md" \
    && log_fail "TEST-2204: the snapshot equals the committed index — the generation changed nothing, the restore proof is vacuous"
  # A second consumer adds no launch.
  live_index_pair
  n="$(live_launch_count index)"
  [[ "$n" -eq 2 ]] || log_fail "TEST-2204: the pair must generate exactly twice per run, got $n generator launches"

  # Positive control: a companion that existed before comes back byte for byte.
  printf 'pre-existing companion\n' > "$d/docs/INDEX.violations.md"
  live_test_leave
  live_test_enter "$d" "$TEST_DIR/live-cache-t2204b"
  live_index_pair
  [[ "$(cat "$d/docs/INDEX.violations.md")" == "pre-existing companion" ]] \
    || log_fail "TEST-2204: a pre-existing violations companion must be restored byte for byte"
  cmp -s "$before" "$d/docs/INDEX.md" \
    || log_fail "TEST-2204: INDEX.md must be restored after the second pair too"

  live_test_leave
  log_pass "live_index_pair snapshots both runs, restores INDEX.md, removes a created companion, restores a pre-existing one (TEST-2204)"
}

test_2205_committed_index_staleness_survives() {  # TEST-2205 / Spec-AC-03
  log_info "Test: a stale committed INDEX.md still fails the staleness check after live_index_pair (TEST-2205)..."
  live_test_prepare TEST-2205
  local d out rc=0
  d="$(live_test_repo t2205)"
  cat > "$d/docs/issues/ISSUE-9251-late-doc.md" <<'MD'
---
id: ISSUE-9251
type: issue
status: draft
links:
  pr: []
---
# A tracked document committed after the index was generated
MD
  (cd "$d" && git add docs/issues && git commit -qm "docs: add late doc without regenerating the index") \
    || log_fail "TEST-2205: could not commit the late document"
  # Positive control: the committed index IS stale before anything runs.
  out="$(index_stale_findings "$d" "$d/docs/INDEX.md")" || rc=$?
  [[ "$rc" -ne 0 ]] || log_fail "TEST-2205: the fixture index must be stale before the pair (control)"

  live_test_enter "$d" "$TEST_DIR/live-cache-t2205"
  live_index_pair
  rc=0
  out="$(index_stale_findings "$d" "$d/docs/INDEX.md")" || rc=$?
  [[ "$rc" -ne 0 ]] \
    || log_fail "TEST-2205: live_index_pair masked a stale committed index — the staleness check no longer bites"
  assert_payload_contains "$out" "STALE" "TEST-2205: the finding must say the index is STALE"
  assert_payload_contains "$out" "ISSUE-9251" "TEST-2205: the finding must name the missing document"

  live_test_leave
  log_pass "A stale committed index stays stale across live_index_pair (TEST-2205)"
}

test_2206_no_direct_live_corpus_launch() {  # TEST-2206 / Spec-AC-02
  log_info "Test: no suite line launches the real-corpus audit or generator outside the helper (TEST-2206)..."
  local text bad_audit bad_gen sites
  # The suite text WITHOUT this function (it spells the patterns it hunts for).
  text="$(awk '
    /^test_2206_no_direct_live_corpus_launch\(\) \{/ { skip = 1 }
    !skip { print }
    skip && /^}/ { skip = 0 }
  ' "$SUITE_FILE")"
  [[ -n "$text" ]] || log_fail "TEST-2206: could not read the suite text"
  # Join backslash-continued lines first, so a launch split over two lines is
  # still one logical line; then drop comments and file copies.
  text="$(awk '
    { l = $0
      while (l ~ /\\$/ && (getline nxt) > 0) { sub(/\\$/, " ", l); sub(/^[ \t]+/, "", nxt); l = l nxt }
      print l }
  ' <<<"$text")"
  # A real-corpus launch: node, at ANY command position (after if, !, ||,
  # while, bash -c and so on), runs docs-audit.mjs, generate-docs-index.mjs or
  # $AUDIT_SCRIPT (literal, absolute $PROJECT_ROOT/... or ${AUDIT_SCRIPT}) and
  # the line does not first cd into some other (fixture) directory. Comments,
  # table rows and the quoted text an echo or printf prints are not launches;
  # whatever else such a line runs (after |, &&, ; and so on) is still scanned.
  local audit_prog gen_prog control lits_fn
  # The quoted text an echo or printf prints, removed with quote pairing kept.
  # A $( ) inside double quotes is code and is kept, so is a word that starts
  # with $ (the script may sit in a variable); single-quoted text is dropped.
  lits_fn='
    function lits(s,   o, i, c, q, t, d) {
      o = ""; q = ""; d = 0
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (q == "") {
          if (d > 0 && c == "(") d++
          if (d > 0 && c == ")" && --d == 0) { o = o c; q = "\""; t = q; continue }
          if (c == "\"" || c == "\047") { q = c; t = c } else o = o c
          continue
        }
        if (q == "\"" && c == "$" && substr(s, i + 1, 1) == "(") {
          if (t ~ /^"\$/) o = o t
          o = o "$("; i++; q = ""; d = 1; continue
        }
        t = t c
        if (c == q && (q == "\047" || substr(s, i - 1, 1) != "\\")) {
          if (q == "\"" && t ~ /^"\$|`/) o = o t
          q = ""
        }
      }
      return o (q == "" ? "" : t)
    }'
  audit_prog="$lits_fn"'
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*[|] / { next }
    /^[[:space:]]*(echo|printf) / { $0 = lits($0) }
    /(^|[^[:alnum:]_.\/-])node[[:space:]]+[^|;&]*(docs-audit\.mjs|\$\{?AUDIT_SCRIPT\}?)/ {
      if ($0 ~ /cd "\$[^"]*"[^)]*node[[:space:]]/ && $0 !~ /cd "\$\{?PROJECT_ROOT\}?\/?"/) next
      if ($0 ~ /[[:space:]]--(path|quick|lint-body|ac-flip-check|list)([[:space:]=]|$)/) next
      print NR ": " $0 }'
  gen_prog="$lits_fn"'
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*[|] / { next }
    /^[[:space:]]*(echo|printf) / { $0 = lits($0) }
    /(^|[^[:alnum:]_.\/-])node[[:space:]]+[^|;&]*generate-docs-index\.mjs/ {
      if ($0 ~ /cd "\$[^"]*"[^)]*node[[:space:]]/ && $0 !~ /cd "\$\{?PROJECT_ROOT\}?\/?"/) next
      print NR ": " $0 }'
  # Positive controls: the scan must flag every launch shape it claims to cover.
  for control in \
    '  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --check)' \
    '  if node "$AUDIT_SCRIPT" --check; then' \
    '  ! node "${AUDIT_SCRIPT}" --check --strict' \
    '  true || node "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" --check' \
    '  while node .aai/scripts/docs-audit.mjs --check; do break; done' \
    '  out="$(bash -c "node .aai/scripts/docs-audit.mjs --check")"' \
    '  echo y | node "$AUDIT_SCRIPT" --check' \
    '  echo x && node "$AUDIT_SCRIPT" --check' \
    '  echo start; (node .aai/scripts/docs-audit.mjs --check)' \
    '  printf "%s\\n" go && if node "$AUDIT_SCRIPT" --check; then :; fi' \
    '  echo "$msg" && node "$AUDIT_SCRIPT" --check' \
    '  echo "audit: $(node "$AUDIT_SCRIPT" --check)"' \
    '  (cd "${PROJECT_ROOT}" && node .aai/scripts/docs-audit.mjs --check)' \
    '  (cd "$d" && git add -A) && node "$AUDIT_SCRIPT" --check'; do
    [[ -n "$(awk "$audit_prog" <<<"$control")" ]] \
      || log_fail "TEST-2206: the audit scan misses the launch shape: $control"
  done
  for control in \
    '  (cd "$PROJECT_ROOT" && if node .aai/scripts/generate-docs-index.mjs; then :; fi)' \
    '  true || node "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs"' \
    '  printf x | node .aai/scripts/generate-docs-index.mjs' \
    '  cp a b; node .aai/scripts/generate-docs-index.mjs' \
    '  echo "$v" > "$f"; node "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs"'; do
    [[ -n "$(awk "$gen_prog" <<<"$control")" ]] \
      || log_fail "TEST-2206: the generator scan misses the launch shape: $control"
  done
  bad_audit="$(awk "$audit_prog" <<<"$text")"
  [[ -z "$bad_audit" ]] \
    || log_fail "TEST-2206: a real-corpus docs-audit launch bypasses live_audit: $(payload_preview "$bad_audit")"
  bad_gen="$(awk "$gen_prog" <<<"$text")"
  [[ -z "$bad_gen" ]] \
    || log_fail "TEST-2206: a real-corpus generator launch bypasses live_index_pair: $(payload_preview "$bad_gen")"
  sites="$(awk '/live_audit "\$(TEST_DIR|out)/ { n++ } END { print n + 0 }' <<<"$text")"
  [[ "$sites" -ge 15 ]] \
    || log_fail "TEST-2206: expected at least 15 live_audit call sites over the real corpus, found $sites"
  log_pass "No direct real-corpus launch; $sites live_audit call sites (TEST-2206)"
}

test_2208_closeout_node() {  # TEST-2208 / Spec-AC-05
  log_info "Test: closeout candidate cases C1 to C9 through node:test (TEST-2208)..."
  [[ -f "$PROJECT_ROOT/tests/skills/lib/docs-audit-closeout.test.mjs" ]] \
    || log_fail "TEST-2208: tests/skills/lib/docs-audit-closeout.test.mjs does not exist"
  (cd "$PROJECT_ROOT" && node --test tests/skills/lib/docs-audit-closeout.test.mjs) \
    || log_fail "TEST-2208: closeout Node assertions (C1 to C9) failed"
  log_pass "Closeout Node cases C1 to C9 passed (TEST-2208)"
}

# Shared by TEST-2201 and TEST-2210: write the note parser once per run.
speed_note_path() { printf '%s' "$PROJECT_ROOT/docs/analysis/docs-audit-suite-speed.md"; }

test_2201_speed_note_profile() {  # TEST-2201 / Spec-AC-01
  log_info "Test: the analysis note lists a per-function cost profile whose total equals its rows (TEST-2201)..."
  local note out rc=0
  note="$(speed_note_path)"
  [[ -f "$note" ]] || log_fail "TEST-2201: $note does not exist"
  [[ -n "${TEST_DIR:-}" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  cat > "$TEST_DIR/note-profile.mjs" <<'EOF'
import fs from 'node:fs';
const [notePath, suitePath] = process.argv.slice(2);
const text = fs.readFileSync(notePath, 'utf8');
const suite = fs.readFileSync(suitePath, 'utf8');
const EXPECTED_ROWS = 195; // functions main() ran at the 34f0cbca baseline
const findings = [];
const section = (name) => {
  const m = text.match(new RegExp('^## ' + name + '[^\\n]*\\n([\\s\\S]*?)(?=^## |$(?![\\s\\S]))', 'm'));
  return m ? m[1] : null;
};
const tableRows = (body) => body.split('\n').filter((l) => l.startsWith('|'))
  .map((l) => l.replace(/^\||\|$/g, '').split('|').map((c) => c.trim()));
const profile = section('Cost profile');
const levers = section('Levers');
const migration = section('Migration map');
if (profile === null) findings.push('no "## Cost profile" section');
if (levers === null) findings.push('no "## Levers" section');
if (migration === null) findings.push('no "## Migration map" section');
const rows = [];
if (profile !== null) {
  const all = tableRows(profile);
  const header = all[0] || [];
  if (header.join('|') !== 'Function|Pass 1 s|Pass 2 s|Lever') findings.push(`profile header is "${header.join(' | ')}"`);
  for (const r of all.slice(2)) {
    if (r.length !== 4) { findings.push(`profile row has ${r.length} cells: ${r.join(' | ')}`); continue; }
    if (!/^[a-z_0-9]+$/.test(r[0])) findings.push(`profile row name is not a function: ${r[0]}`);
    if (!/^\d+(\.\d+)?$/.test(r[1]) || !/^\d+(\.\d+)?$/.test(r[2])) findings.push(`profile row ${r[0]} has a non-numeric cost`);
    if (!/^(-|[ABCN](\+[ABCN])*)$/.test(r[3])) findings.push(`profile row ${r[0]} has lever "${r[3]}"`);
    rows.push({ name: r[0], pass1: Number(r[1]), lever: r[3] });
  }
  const names = new Set(rows.map((r) => r.name));
  if (names.size !== rows.length) findings.push('profile lists a function twice');
  if (rows.length !== EXPECTED_ROWS) findings.push(`profile has ${rows.length} rows, expected ${EXPECTED_ROWS}`);
  const mig = migration || '';
  // docs-audit-content-engine-split D4 moved these five --gate-only cases to
  // tests/skills/lib/docs-audit-gate.test.mjs; their owners are recorded in
  // docs/analysis/docs-audit-content-engine-split.md (migration map G1 to G5, TEST-2309).
  const movedBySplit = new Set(['test_l1gate_missing_justification', 'test_l1gate_garbage_level_fail_closed', 'test_l1gate_pipe_drop_reconciled', 'test_gateac_canonical_pipe_drop_reconciled', 'test_gateac_lean_volunteering_full_table']);
  for (const r of rows) {
    const defined = new RegExp('^' + r.name + '\\(\\) \\{', 'm').test(suite);
    if (!defined && !movedBySplit.has(r.name) && !mig.includes('`' + r.name + '`')) findings.push(`profile function ${r.name} is neither defined nor in the migration map`);
  }
  const m = text.match(/^Profiled total \(pass 1\): (\d+(?:\.\d+)?) s$/m);
  if (!m) findings.push('no "Profiled total (pass 1): <seconds> s" line');
  else {
    const sum = rows.reduce((a, r) => a + r.pass1, 0);
    if (Math.abs(Number(m[1]) - sum) > 0.5) findings.push(`profiled total ${m[1]} s differs from the row sum ${sum.toFixed(3)} s by more than 0.5 s`);
  }
  if (levers !== null) {
    for (const label of ['A', 'B', 'C', 'N']) {
      const line = levers.split('\n').find((l) => l.startsWith(`- ${label}:`));
      if (!line) { findings.push(`levers section has no "- ${label}:" line`); continue; }
      const listed = new Set([...line.matchAll(/`([a-z_0-9]+)`/g)].map((x) => x[1]));
      const tagged = new Set(rows.filter((r) => r.lever.split('+').includes(label)).map((r) => r.name));
      for (const f of listed) if (!names.has(f)) findings.push(`lever ${label} names ${f}, which is not in the profile table`);
      for (const f of tagged) if (!listed.has(f)) findings.push(`lever ${label} omits ${f}, which the profile tags ${label}`);
      for (const f of listed) if (names.has(f) && !tagged.has(f)) findings.push(`lever ${label} names ${f}, which the profile does not tag ${label}`);
      if (listed.size === 0) findings.push(`lever ${label} names no function`);
    }
  }
}
console.log(`rows=${rows.length}`);
for (const f of findings) console.log(`FINDING: ${f}`);
process.exit(findings.length ? 1 : 0);
EOF
  out="$(node "$TEST_DIR/note-profile.mjs" "$note" "$SUITE_FILE" 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-2201: the analysis note's cost profile is inconsistent: $(payload_preview "$out")"
  log_pass "Cost profile: ${out%%$'\n'*} and the total equals the row sum (TEST-2201)"
}

test_2210_speed_note_measurement() {  # TEST-2210 / Spec-AC-06
  log_info "Test: the analysis note's paired measurement recomputes to its stated reduction (TEST-2210)..."
  local note out rc=0
  note="$(speed_note_path)"
  [[ -f "$note" ]] || log_fail "TEST-2210: $note does not exist"
  [[ -n "${TEST_DIR:-}" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  cat > "$TEST_DIR/note-measure.mjs" <<'EOF'
import fs from 'node:fs';
const text = fs.readFileSync(process.argv[2], 'utf8');
const findings = [];
const section = (name) => {
  const m = text.match(new RegExp('^## ' + name + '[^\\n]*\\n([\\s\\S]*?)(?=^## |$(?![\\s\\S]))', 'm'));
  return m ? m[1] : null;
};
const tableRows = (body) => body.split('\n').filter((l) => l.startsWith('|'))
  .map((l) => l.replace(/^\||\|$/g, '').split('|').map((c) => c.trim()));
const median = (xs) => { const s = [...xs].sort((a, b) => a - b); return s[Math.floor(s.length / 2)]; };
const measure = section('Ordinary suite measurement');
if (measure === null) findings.push('no "## Ordinary suite measurement" section');
else {
  const all = tableRows(measure);
  if ((all[0] || []).join('|') !== 'Pair|Order|Before s|After s') findings.push(`pair header is "${(all[0] || []).join(' | ')}"`);
  const pairs = all.slice(2);
  if (pairs.length !== 5) findings.push(`expected exactly 5 pair rows, found ${pairs.length}`);
  const before = pairs.map((r) => Number(r[2]));
  const after = pairs.map((r) => Number(r[3]));
  if ([...before, ...after].some((x) => !Number.isFinite(x) || x <= 0)) findings.push('a pair row carries a non-numeric or non-positive duration');
  else if (pairs.length === 5) {
    const stated = (label) => { const m = measure.match(new RegExp('^' + label + ': (\\d+(?:\\.\\d+)?)( s|%)$', 'm')); return m ? Number(m[1]) : null; };
    const bm = median(before), am = median(after);
    const sb = stated('Before median'), sa = stated('After median'), sr = stated('Median reduction');
    if (sb === null) findings.push('no "Before median: <seconds> s" line');
    else if (Math.abs(sb - bm) > 0.05) findings.push(`Before median ${sb} differs from the recomputed ${bm}`);
    if (sa === null) findings.push('no "After median: <seconds> s" line');
    else if (Math.abs(sa - am) > 0.05) findings.push(`After median ${sa} differs from the recomputed ${am}`);
    const red = Math.round((1 - am / bm) * 1000) / 10;
    if (sr === null) findings.push('no "Median reduction: <percent>%" line');
    else {
      if (Math.abs(sr - red) > 0.1) findings.push(`Median reduction ${sr}% differs from the recomputed ${red}%`);
      if (sr < 30.0) findings.push(`Median reduction ${sr}% is below the 30.0% target`);
    }
    console.log(`before_median=${bm} after_median=${am} reduction=${red}`);
  }
}
const hosted = section('Hosted CI');
if (hosted === null) findings.push('no "## Hosted CI" section');
else {
  const rows = tableRows(hosted).slice(2);
  const count = (phase) => rows.filter((r) => r[0] === phase && /^\d+$/.test(r[1]) && /^[0-9a-f]{7,40}$/.test(r[2]) && /^\d+(\.\d+)?$/.test(r[3])).length;
  const nb = count('before'), na = count('after');
  if (nb < 5) findings.push(`expected at least 5 hosted before rows, found ${nb}`);
  // The after rows need a pushed branch. Until the orchestrator fills them in
  // the note says so explicitly; the check bites the moment that line is removed.
  const pending = /^Hosted after status: pending/m.test(hosted);
  if (na < 3 && !pending) findings.push(`expected at least 3 hosted after rows, found ${na}`);
  if (na >= 3 && pending) findings.push('the note still says hosted after is pending although it carries 3 or more rows');
  console.log(`hosted_before=${nb} hosted_after=${na} pending=${pending}`);
}
for (const f of findings) console.log(`FINDING: ${f}`);
process.exit(findings.length ? 1 : 0);
EOF
  out="$(node "$TEST_DIR/note-measure.mjs" "$note" 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-2210: the analysis note's measurement is inconsistent: $(payload_preview "$out")"
  log_pass "Measurement recomputes: $(printf '%s' "$out" | tr '\n' ' ') (TEST-2210)"
}

test_2211_migration_map_owners() {  # TEST-2211 / Spec-AC-07
  log_info "Test: removed functions are gone, every retained owner is defined and registered once, new lib files select this suite (TEST-2211)..."
  local text fn defs regs removed owners map_block sel
  removed="test_closeout_candidate_flagged test_closeout_spec_not_all_done test_closeout_terminal_parent test_closeout_no_false_positive test_closeout_reverse_only test_closeout_forward_nonspec_not_flagged test_closeout_display_id_match test_closeout_rollout_guard test_rollout_status_pipe_styles"
  owners="test_closeout_read_only test_closeout_report_only_gate test_histmap_corpus_equivalence test_2201_speed_note_profile test_2202_live_audit_memo test_2203_live_audit_verify_mode test_2204_live_index_pair_restores test_2205_committed_index_staleness_survives test_2206_no_direct_live_corpus_launch test_2208_closeout_node test_2210_speed_note_measurement test_2211_migration_map_owners"
  # The whole suite text: this function names the functions only inside quoted
  # lists, never as a definition or a bare registration line.
  text="$(cat "$SUITE_FILE")"
  [[ -n "$text" ]] || log_fail "TEST-2211: could not read the suite text"
  for fn in $removed; do
    defs="$(awk -v n="$fn" 'index($0, n "() {") == 1 { c++ } END { print c + 0 }' <<<"$text")"
    regs="$(awk -v n="$fn" '$0 == "  " n { c++ } END { print c + 0 }' <<<"$text")"
    [[ "$defs" -eq 0 && "$regs" -eq 0 ]] \
      || log_fail "TEST-2211: removed function $fn is still present (defined $defs, registered $regs)"
  done
  for fn in $owners; do
    defs="$(awk -v n="$fn" 'index($0, n "() {") == 1 { c++ } END { print c + 0 }' <<<"$text")"
    regs="$(awk -v n="$fn" '$0 == "  " n { c++ } END { print c + 0 }' <<<"$text")"
    [[ "$defs" -eq 1 && "$regs" -eq 1 ]] \
      || log_fail "TEST-2211: retained owner $fn must be defined once and registered once (defined $defs, registered $regs)"
  done
  # Mapping: both new lib files sit under aai-docs-audit in the suite map, and
  # the selector does not escalate them to a full run.
  map_block="$(awk '
    /^  aai-docs-audit:/ { on = 1; next }
    on && /^  [a-z0-9-]+:/ { on = 0 }
    on { print }
  ' "$PROJECT_ROOT/tests/skills/suite-map.yaml")"
  for fn in tests/skills/lib/docs-audit-live.sh tests/skills/lib/docs-audit-closeout.test.mjs; do
    case "$map_block" in
      *"- $fn"*) : ;;
      *) log_fail "TEST-2211: tests/skills/suite-map.yaml does not map $fn under aai-docs-audit" ;;
    esac
  done
  [[ -n "${TEST_DIR:-}" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  printf '%s\n%s\n' tests/skills/lib/docs-audit-live.sh tests/skills/lib/docs-audit-closeout.test.mjs > "$TEST_DIR/t2211-files.txt"
  sel="$(cd "$PROJECT_ROOT" && node .aai/scripts/select-suites.mjs --files-from "$TEST_DIR/t2211-files.txt" 2>&1)" \
    || log_fail "TEST-2211: select-suites failed: $(payload_preview "$sel")"
  case "$sel" in
    *FULL_RUN*) log_fail "TEST-2211: select-suites escalates the new lib files to a full run: $(payload_preview "$sel")" ;;
  esac
  assert_payload_contains "$sel" "aai-docs-audit" "TEST-2211: select-suites must select aai-docs-audit for the new lib files"
  log_pass "Nine removed functions gone; every retained owner defined and registered once; new lib files map to aai-docs-audit (TEST-2211)"
}

# Content cases (SPEC docs-audit-content-engine-split D1/D2): the cases whose
# assertion reads the live repository corpus. tests/skills/test-aai-docs-content.sh
# sources this file and runs these names in order; main() below registers the
# engine cases only. test_issue0001_posix_paths_noop joins the spec minimum of 23 because it reads
# the real-index snapshots setup_indexarm_snapshots builds. check_deps and setup_fixture are setup, run by both suites.
DOCS_AUDIT_CONTENT_CASES="
  check_deps
  setup_fixture
  test_deterministic_index_no_clock_line
  test_1351_live_corpus_near_miss_set_is_dispositioned
  test_1348_near_miss_headline_carries_the_count
  test_1349_verdict_names_the_unreadable_tables
  test_spec0006_no_regression_real_repo
  test_change0166_closeout_is_clean_and_terminal
  test_534_two_stale_halves_are_closed
  setup_indexarm_snapshots
  test_indexarm_earlier_day_generation_is_green
  test_issue0001_posix_paths_noop
  test_indexarm_index_is_not_stale
  test_indexarm_overdue_boundary_is_green
  test_issue0001_no_regression_real_repo
  test_spec0011_regression
  test_537_shape_check_live_yield
  test_change0007_regression
  test_change0012_regression
  test_docsaicanon_real_repo_clean
  test_change0028_real_repo_clean
  test_spec0057_real_repo_known_collisions
  test_pdcm_product_family_repo_wide_clean
  test_acflip_real_repo_clean
  test_2310_rfc0017_rollout_rows
"

# ---------------------------------------------------------------------------
# SPEC docs-audit-content-engine-split: case inventory, input closure, e2e.
# ---------------------------------------------------------------------------

# Names registered in a main() (the baseline form) or in the DA_MAIN_STEPS array
# (the test-infra-p2-fixes form, D7) read from stdin: bare two-space-indented words.
docs_audit_main_names() {
  awk '
    /^main\(\) \{/ { on = 1; next }
    /^DA_MAIN_STEPS=\(/ { on = 1; next }
    on && (/^}/ || /^\)/) { on = 0 }
    on && /^  [a-z][a-z0-9_]*$/ && $1 != "fi" && $1 != "done" { print $1 }
  '
}

# Body of one function (definition line to closing brace) from SUITE_FILE.
docs_audit_fn_body() {  # $1 = function name
  awk -v want="$1" '
    $0 == want "() {" || index($0, want "() {") == 1 { on = 1 }
    on { print }
    on && /^}/ { on = 0 }
  ' "$SUITE_FILE"
}

# Shared by TEST-2301 and TEST-2309: the split note parser (one Node script, mode argument).
split_note_path() { printf '%s' "$PROJECT_ROOT/docs/analysis/docs-audit-content-engine-split.md"; }

write_split_note_parser() {  # writes $TEST_DIR/split-note.mjs
  [[ -n "${TEST_DIR:-}" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  cat > "$TEST_DIR/split-note.mjs" <<'EOF'
import fs from 'node:fs';
const [mode, notePath, ...rest] = process.argv.slice(2);
const text = fs.readFileSync(notePath, 'utf8');
const findings = [];
const section = (name) => {
  const m = text.match(new RegExp('^## ' + name + '[^\\n]*\\n([\\s\\S]*?)(?=^## |$(?![\\s\\S]))', 'm'));
  return m ? m[1] : null;
};
const tableRows = (body) => body.split('\n').filter((l) => l.startsWith('|'))
  .map((l) => l.replace(/^\||\|$/g, '').split('|').map((c) => c.trim()));
const median = (xs) => { const s = [...xs].sort((a, b) => a - b); return s[Math.floor(s.length / 2)]; };
const lines = (f) => fs.readFileSync(f, 'utf8').split('\n').filter(Boolean);
const stated = (body, label) => {
  const m = body.match(new RegExp('^' + label + ': (\\d+(?:\\.\\d+)?)( s)?$', 'm'));
  return m ? Number(m[1]) : null;
};
const pairs = (body, header, cols) => {
  const all = tableRows(body);
  if ((all[0] || []).join('|') !== header) findings.push(`pair header is "${(all[0] || []).join(' | ')}", expected "${header.split('|').join(' | ')}"`);
  const rows = all.slice(2);
  if (rows.length !== 5) findings.push(`expected exactly 5 pair rows, found ${rows.length}`);
  const out = cols.map((c) => rows.map((r) => Number(r[c])));
  if (out.flat().some((x) => !Number.isFinite(x) || x <= 0)) findings.push('a pair row carries a non-numeric or non-positive duration');
  return out;
};
const check = (body, label, want, tol) => {
  const v = stated(body, label);
  if (v === null) findings.push(`no "${label}: <value>" line`);
  else if (Math.abs(v - want) > tol) findings.push(`${label} ${v} differs from the recomputed ${want}`);
  return v;
};
if (mode === 'inventory') {
  const [baseF, contentF, nodeF] = rest;
  const base = lines(baseF), content = new Set(lines(contentF)), node = new Set(lines(nodeF));
  const inv = section('Case inventory');
  if (inv === null) findings.push('no "## Case inventory" section');
  else {
    const all = tableRows(inv);
    if ((all[0] || []).join('|') !== 'Function|Class|Owner') findings.push(`inventory header is "${(all[0] || []).join(' | ')}"`);
    const rows = all.slice(2);
    const names = rows.map((r) => r[0]);
    if (rows.length !== base.length) findings.push(`inventory has ${rows.length} rows, baseline main has ${base.length}`);
    if (new Set(names).size !== names.length) findings.push('inventory names a function twice');
    const missing = base.filter((n) => !names.includes(n));
    const extra = names.filter((n) => !base.includes(n));
    if (missing.length) findings.push(`inventory misses ${missing.slice(0, 3).join(' ')}`);
    if (extra.length) findings.push(`inventory has non-baseline rows ${extra.slice(0, 3).join(' ')}`);
    for (const r of rows) {
      const want = node.has(r[0]) ? 'node' : content.has(r[0]) ? 'content' : 'engine';
      if (!['content', 'engine', 'node'].includes(r[1])) findings.push(`${r[0]} has class "${r[1]}"`);
      else if (r[1] !== want) findings.push(`${r[0]} is classed ${r[1]} but its registration says ${want}`);
      if (!r[2]) findings.push(`${r[0]} has no owner`);
    }
    console.log(`inventory_rows=${rows.length}`);
  }
  const m = section('Paired measurement');
  if (m === null) findings.push('no "## Paired measurement" section');
  else {
    const [bef, eng, con] = pairs(m, 'Pair|Order|Before s|Engine s|Content s', [2, 3, 4]);
    const bm = median(bef), em = median(eng), cm = median(con);
    check(m, 'Before median', bm, 0.05); check(m, 'Before worst', Math.max(...bef), 0.05);
    check(m, 'Engine median', em, 0.05); check(m, 'Engine worst', Math.max(...eng), 0.05);
    check(m, 'Content median', cm, 0.05); check(m, 'Content worst', Math.max(...con), 0.05);
    const ratio = Math.round((cm / bm) * 100) / 100;
    const sr = check(m, 'Content ratio', ratio, 0.01);
    if (sr !== null && sr > 0.40) findings.push(`Content ratio ${sr} is above 0.40`);
    console.log(`before_median=${bm} engine_median=${em} content_median=${cm} ratio=${ratio}`);
  }
} else if (mode === 'gate') {
  const [suiteF, nodeF] = rest;
  const suite = fs.readFileSync(suiteF, 'utf8'), nodeSrc = fs.readFileSync(nodeF, 'utf8');
  const g = section('Gate batch measurement');
  if (g === null) findings.push('no "## Gate batch measurement" section');
  else {
    const tables = g.split(/\n\s*\n/).filter((b) => b.trimStart().startsWith('|'));
    const pairTable = tables.find((b) => b.includes('Gate before s'));
    const mapTable = tables.find((b) => b.includes('Removed Bash function'));
    if (!pairTable) findings.push('no gate pair table');
    else {
      const [bef, aft] = pairs(pairTable, 'Pair|Order|Gate before s|Gate after s', [2, 3]);
      const bm = median(bef), am = median(aft);
      check(g, 'Gate before median', bm, 0.05); check(g, 'Gate after median', am, 0.05);
      const ratio = Math.round((am / bm) * 100) / 100;
      const sr = check(g, 'Gate ratio', ratio, 0.01);
      if (sr !== null && sr > 0.50) findings.push(`Gate ratio ${sr} is above 0.50`);
      console.log(`gate_before=${bm} gate_after=${am} ratio=${ratio}`);
    }
    if (!mapTable) findings.push('no migration map table');
    else {
      const rows = tableRows(mapTable).slice(2);
      if (rows.length !== 5) findings.push(`migration map has ${rows.length} rows, expected 5`);
      ['G1', 'G2', 'G3', 'G4', 'G5'].forEach((id, i) => {
        const r = rows[i];
        if (!r || r[0] !== id) { findings.push(`migration map row ${i + 1} is not ${id}`); return; }
        const fn = r[1].replace(/`/g, '');
        if (!/^test_[a-z0-9_]+$/.test(fn)) findings.push(`${id} names no removed Bash function`);
        else if (suite.includes(`\n${fn}() {`) || new RegExp(`^  ${fn}$`, 'm').test(suite)) findings.push(`${id} names ${fn}, which is still defined or registered`);
        if (!nodeSrc.includes(`test('${id} `)) findings.push(`${id} has no Node case in docs-audit-gate.test.mjs`);
        if (!r[2]) findings.push(`${id} names no Node case`);
      });
    }
  }
}
for (const f of findings) console.log(`FINDING: ${f}`);
process.exit(findings.length ? 1 : 0);
EOF
}

test_2301_split_note_inventory() {  # TEST-2301 / Spec-AC-01
  log_info "Test: the split note inventories all 195 baseline main entries and its paired medians recompute (TEST-2301)..."
  local base="c3e706e71e16ef041269002b08634bdae8612d02" note out rc=0
  note="$(split_note_path)"
  git -C "$PROJECT_ROOT" cat-file -e "${base}^{commit}" 2>/dev/null \
    || log_fail "TEST-2301: baseline commit $base is absent from this checkout (full history required)"
  [[ -f "$note" ]] || log_fail "TEST-2301: $note does not exist"
  write_split_note_parser
  git -C "$PROJECT_ROOT" show "$base:tests/skills/test-aai-docs-audit.sh" | docs_audit_main_names > "$TEST_DIR/t2301-base.txt"
  printf '%s\n' $DOCS_AUDIT_CONTENT_CASES > "$TEST_DIR/t2301-content.txt"
  printf '%s\n' test_l1gate_missing_justification test_l1gate_garbage_level_fail_closed test_l1gate_pipe_drop_reconciled test_gateac_canonical_pipe_drop_reconciled test_gateac_lean_volunteering_full_table > "$TEST_DIR/t2301-node.txt"
  out="$(node "$TEST_DIR/split-note.mjs" inventory "$note" "$TEST_DIR/t2301-base.txt" "$TEST_DIR/t2301-content.txt" "$TEST_DIR/t2301-node.txt" 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-2301: the split note is inconsistent: $(payload_preview "$out")"
  log_pass "Split note inventory and paired measurement recompute: $(printf '%s' "$out" | tr '\n' ' ') (TEST-2301)"
}

test_2309_gate_batch_measurement() {  # TEST-2309 / Spec-AC-06
  log_info "Test: the gate batch measurement recomputes and G1 to G5 name a removed function and a Node case (TEST-2309)..."
  local note out rc=0
  note="$(split_note_path)"
  [[ -f "$note" ]] || log_fail "TEST-2309: $note does not exist"
  write_split_note_parser
  out="$(node "$TEST_DIR/split-note.mjs" gate "$note" "$SUITE_FILE" "$PROJECT_ROOT/tests/skills/lib/docs-audit-gate.test.mjs" 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-2309: the gate batch measurement is inconsistent: $(payload_preview "$out")"
  log_pass "Gate batch measurement recomputes: $(printf '%s' "$out" | tr '\n' ' ') (TEST-2309)"
}

test_2310_rfc0017_rollout_rows() {  # TEST-2310 / Spec-AC-07
  log_info "Test: RFC-0017 Rollout Status phase 2 is done and linked, phase 4 links CHANGE-0228, the RFC is closed with every target reconciled (TEST-2310)..."
  local rfc="$PROJECT_ROOT/docs/rfc/RFC-0017-smaller-node-core-and-faster-feedback.md" row2 row4 status2 fm
  [[ -f "$rfc" ]] || log_fail "TEST-2310: $rfc does not exist"
  row2="$(awk '/^\| 2 \|/ { print; exit }' "$rfc")"
  row4="$(awk '/^\| 4 \|/ { print; exit }' "$rfc")"
  [[ -n "$row2" ]] || log_fail "TEST-2310: no phase 2 row in the Rollout Status table"
  [[ -n "$row4" ]] || log_fail "TEST-2310: no phase 4 row in the Rollout Status table"
  status2="$(awk -F'|' '{ gsub(/^ +| +$/, "", $4); print $4 }' <<<"$row2")"
  [[ "$status2" == "done" ]] || log_fail "TEST-2310: phase 2 status is '$status2', expected 'done'"
  grep -qE '\(\.\./issues/CHANGE-(DRAFT|[0-9]{4})-docs-audit-content-engine-split\.md\)' <<<"$row2" \
    || log_fail "TEST-2310: phase 2 row does not link this change's intake (docs-audit-content-engine-split)"
  grep -qF '(../analysis/docs-audit-content-engine-split.md)' <<<"$row2" \
    || log_fail "TEST-2310: phase 2 row does not link the split note"
  grep -qF '(../issues/CHANGE-0228-provider-adapter-registry-slice.md)' <<<"$row4" \
    || log_fail "TEST-2310: phase 4 row does not link CHANGE-0228"
  [[ -f "$PROJECT_ROOT/docs/issues/CHANGE-0228-provider-adapter-registry-slice.md" ]] \
    || log_fail "TEST-2310: the CHANGE-0228 link target does not exist"
  [[ -f "$PROJECT_ROOT/docs/analysis/docs-audit-content-engine-split.md" ]] \
    || log_fail "TEST-2310: the split note link target does not exist"
  fm="$(awk 'NR == 1 && $0 == "---" { on = 1; next } on && $0 == "---" { exit } on { print }' "$rfc")"
  # Closed on 2026-12-31 (close-feedback-and-node-rfcs): one reconciliation row for each proposed target.
  grep -qxF 'status: done' <<<"$fm" || log_fail "TEST-2310: RFC-0017 frontmatter must read status: done"
  local targets results
  targets="$(awk -F'|' '/^### Proposed success criteria/ { on = 1; next } on && /^#/ { exit } on && /^\| [A-Z]/ && $2 !~ /Measure/ { print $2 }' "$rfc" | sort)"
  results="$(awk -F'|' '/^## Final reconciliation/ { on = 1; next } on && /^#/ { exit } on && /^\| [A-Z]/ && $2 !~ /Measure/ { print $2 }' "$rfc" | sort)"
  [[ "$(grep -c . <<<"$targets")" == "9" ]] || log_fail "TEST-2310: expected nine proposed targets, found: $targets"
  [[ "$results" == "$targets" ]] || log_fail "TEST-2310: the reconciliation must hold one row for each target. want: $targets -- got: $results"
  grep -qxF 'umbrella: true' <<<"$fm" || log_fail "TEST-2310: RFC-0017 frontmatter must keep umbrella: true"
  log_pass "RFC-0017 phase 2 done with intake and note links, phase 4 links CHANGE-0228, status done with nine reconciled targets (TEST-2310)"
}

test_2308_gate_node() {  # TEST-2308 / Spec-AC-06
  log_info "Test: --gate-only cases G1 to G5 run through node:test over gateDoc; the five Bash twins are gone (TEST-2308)..."
  local f="$PROJECT_ROOT/tests/skills/lib/docs-audit-gate.test.mjs" fn names n out rc=0
  [[ -f "$f" ]] || log_fail "TEST-2308: tests/skills/lib/docs-audit-gate.test.mjs does not exist"
  names="$(docs_audit_main_names < "$SUITE_FILE")"
  for fn in test_l1gate_missing_justification test_l1gate_garbage_level_fail_closed test_l1gate_pipe_drop_reconciled test_gateac_canonical_pipe_drop_reconciled test_gateac_lean_volunteering_full_table; do
    n="$(grep -c "^${fn}() {" "$SUITE_FILE" || true)"
    [[ "$n" == "0" ]] || log_fail "TEST-2308: moved function $fn is still defined in the engine suite"
    n="$(grep -cx "$fn" <<<"$names" || true)"
    [[ "$n" == "0" ]] || log_fail "TEST-2308: moved function $fn is still registered in main"
  done
  for fn in test_l1gate_lean_gate_pass test_gateac_issue330_crosscheck; do
    n="$(grep -c "^${fn}() {" "$SUITE_FILE" || true)"
    [[ "$n" == "1" ]] || log_fail "TEST-2308: retained CLI owner $fn must be defined once (found $n)"
    n="$(grep -cx "$fn" <<<"$names" || true)"
    [[ "$n" == "1" ]] || log_fail "TEST-2308: retained CLI owner $fn must be registered once (found $n)"
  done
  n="$(grep -cE "^test\('G[1-5] " "$f" || true)"
  [[ "$n" == "5" ]] || log_fail "TEST-2308: the Node file must hold exactly five cases G1 to G5 (found $n)"
  out="$(node --test "$PROJECT_ROOT/tests/skills/lib/docs-audit-gate.test.mjs" 2>&1)" || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-2308: gate Node assertions (G1 to G5) failed (exit $rc): $(payload_preview "$out")"
  log_pass "Gate Node cases G1 to G5 passed; five Bash twins gone; two CLI owners retained once (TEST-2308)"
}

test_2307_case_inventory_partition() {  # TEST-2307 / Spec-AC-05
  log_info "Test: engine main + content list + Node-moved names partition the baseline main list (TEST-2307)..."
  local base="c3e706e71e16ef041269002b08634bdae8612d02"
  local baseline engine content node5 setup_dups n nb ne nc
  git -C "$PROJECT_ROOT" cat-file -e "${base}^{commit}" 2>/dev/null \
    || log_fail "TEST-2307: baseline commit $base is absent from this checkout (full history required)"
  baseline="$(git -C "$PROJECT_ROOT" show "$base:tests/skills/test-aai-docs-audit.sh" | docs_audit_main_names)"
  nb="$(grep -c . <<<"$baseline" || true)"
  [[ "$nb" == "195" ]] || log_fail "TEST-2307: baseline main list has $nb entries, expected 195"
  [[ "$(sort -u <<<"$baseline" | grep -c . || true)" == "195" ]] \
    || log_fail "TEST-2307: baseline main list has duplicate names"
  engine="$(docs_audit_main_names < "$SUITE_FILE" | grep -vE '^test_(23|33)[0-9][0-9]_' || true)"
  # test_23xx and test_33xx rows are newer than the baseline, like the engine's own.
  content="$(printf '%s\n' $DOCS_AUDIT_CONTENT_CASES | grep -v '^test_23[0-9][0-9]_' || true)"
  node5="test_l1gate_missing_justification
test_l1gate_garbage_level_fail_closed
test_l1gate_pipe_drop_reconciled
test_gateac_canonical_pipe_drop_reconciled
test_gateac_lean_volunteering_full_table"
  [[ "$(grep -c . <<<"$content" || true)" == "24" ]] \
    || log_fail "TEST-2307: DOCS_AUDIT_CONTENT_CASES must name exactly 24 functions (the spec minimum 23 plus test_issue0001_posix_paths_noop, which reads the setup_indexarm_snapshots real-index snapshots)"
  [[ "$(sort <<<"$engine" | uniq -d | grep -c . || true)" == "0" ]] \
    || log_fail "TEST-2307: engine main registers a name twice: $(sort <<<"$engine" | uniq -d | qhead -3)"
  # Setup (check_deps, setup_fixture) runs in both suites by design; every other
  # name lives in exactly one place. The Node-moved names are registered in
  # neither suite (E and N, C and N, and E and C beyond setup all fail).
  setup_dups="$(sort <<<"$engine"$'\n'"$content" | uniq -d | grep -v -x -e check_deps -e setup_fixture || true)"
  [[ -z "$setup_dups" ]] || log_fail "TEST-2307: name(s) in two places (engine and content): $(head -3 <<<"$setup_dups")"
  [[ -z "$(sort <<<"$content"$'\n'"$node5" | uniq -d | grep . || true)" ]] \
    || log_fail "TEST-2307: a Node-moved name is also a content case"
  [[ -z "$(sort <<<"$engine"$'\n'"$node5" | uniq -d | grep . || true)" ]] \
    || log_fail "TEST-2307: a Node-moved name is still registered in the engine main: $(sort <<<"$engine"$'\n'"$node5" | uniq -d | qhead -3)"
  ne="$(sort -u <<<"$engine"$'\n'"$content"$'\n'"$node5" | grep . || true)"
  nc="$(sort -u <<<"$baseline")"
  if [[ "$ne" != "$nc" ]]; then
    log_fail "TEST-2307: union of engine, content and Node-moved names differs from the baseline main list: missing=$(comm -13 <(printf '%s\n' "$ne") <(printf '%s\n' "$nc") | qhead -5 | tr '\n' ' ') extra=$(comm -23 <(printf '%s\n' "$ne") <(printf '%s\n' "$nc") | qhead -5 | tr '\n' ' ')"
  fi
  for n in $content; do
    [[ "$(type -t "$n" 2>/dev/null || true)" == "function" ]] || log_fail "TEST-2307: content case $n is not a defined function"
  done
  local rc=0 out
  out="$(node "$PROJECT_ROOT/.aai/scripts/check-test-registration.mjs" "$PROJECT_ROOT/tests/skills" 2>&1)" || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-2307: check-test-registration.mjs tests/skills exited $rc: $(payload_preview "$out")"
  log_pass "195 baseline names = engine + 24 content + 5 Node-moved, no name in two places, registration check exits 0 (TEST-2307)"
}

test_2306_engine_input_closure() {  # TEST-2306 / Spec-AC-04
  log_info "Test: every literal real-tree path an engine case reads selects aai-docs-audit or FULL_RUN (TEST-2306)..."
  local exceptions=" test_histmap_corpus_equivalence test_2202_live_audit_memo test_2203_live_audit_verify_mode test_2204_live_index_pair_restores test_2205_committed_index_staleness_survives test_2206_no_direct_live_corpus_launch test_2306_engine_input_closure "
  local fn body paths p out calls seen=" "
  local root_re='[$][{]?PROJECT_ROOT[}]?"?'
  local rel_re='(\.aai|\.claude|tests|docs)/[A-Za-z0-9_./-]+'
  local nfn=0 npath=0 cdlines
  for fn in $(docs_audit_main_names < "$SUITE_FILE"); do
    case "$exceptions" in *" $fn "*) continue ;; esac
    body="$(docs_audit_fn_body "$fn" | grep -v '^[[:space:]]*#' || true)"
    [[ -n "$body" ]] || continue
    calls="$(grep -E '(^|[^A-Za-z0-9_])(live_audit|live_index_pair)([^A-Za-z0-9_]|$)' <<<"$body" || true)"
    [[ -z "$calls" ]] \
      || log_fail "TEST-2306: engine case $fn reads the live corpus through $(head -1 <<<"$calls" | sed 's/^[[:space:]]*//') - classify it content or name it an exception"
    nfn=$((nfn + 1))
    paths="$(grep -oE "${root_re}/[A-Za-z0-9_./-]+" <<<"$body" | sed -E "s#^${root_re}/##" || true)"
    # Relative paths read from inside a (cd "$PROJECT_ROOT" && ...) subshell.
    cdlines="$(grep -E 'cd "?[$][{]?PROJECT_ROOT[}]?"? *&&' <<<"$body" || true)"
    if [[ -n "$cdlines" ]]; then
      paths="$paths"$'\n'"$(sed -E 's/.*cd "?[$][{]?PROJECT_ROOT[}]?"? *&&//' <<<"$cdlines" | grep -oE "(^|[[:space:]])${rel_re}" | sed -E 's/^[[:space:]]+//' || true)"
    fi
    if grep -qE '[$][{]?(AUDIT_SCRIPT|SUITE_FILE)' <<<"$body"; then
      paths="$paths"$'\n'".aai/scripts/docs-audit.mjs"$'\n'"tests/skills/test-aai-docs-audit.sh"
    fi
    for p in $(sort -u <<<"$paths"); do
      case "$p" in */|*.|"") continue ;; esac
      case "$seen" in *" $p "*) continue ;; esac
      seen="$seen$p "
      npath=$((npath + 1))
      out="$(printf '%s\n' "$p" | node "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" --repo-root "$PROJECT_ROOT" --files-from - 2>&1)"
      case $'\n'"$out" in
        *$'\n'"SELECTED aai-docs-audit "*|*$'\n'FULL_RUN*) ;;
        *) log_fail "TEST-2306: $p (read by engine case $fn) selects neither aai-docs-audit nor FULL_RUN: $(payload_preview "$out")" ;;
      esac
    done
  done
  # Non-vacuous floor: a broken extractor must not pass by scanning nothing.
  (( nfn > 0 && npath > 0 )) \
    || log_fail "TEST-2306: scanned $nfn engine function(s) and $npath path(s); the closure check is vacuous"
  log_pass "every literal real-tree path read by an engine case selects the engine suite; no engine case launches the live corpus (TEST-2306)"
}

test_2304_content_suite_fails_on_planted_orphan() {  # TEST-2304 / Spec-AC-03
  log_info "Test: the content suite fails in a disposable clone carrying a planted orphan document (TEST-2304)..."
  [[ -n "${TEST_DIR:-}" ]] || TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-test.XXXXXX")"
  local c="$TEST_DIR/t2304-clone" log="$TEST_DIR/t2304.log" rc=0
  git clone -q --no-hardlinks "$PROJECT_ROOT" "$c" >/dev/null 2>&1 || log_fail "TEST-2304: could not clone $PROJECT_ROOT"
  # The working tree's suites and production scripts are the subject, not the
  # last commit's copies.
  cp -R "$PROJECT_ROOT/tests/skills/." "$c/tests/skills/"
  cp -R "$PROJECT_ROOT/.aai/scripts/." "$c/.aai/scripts/"
  git -C "$c" config user.email "test@example.com"
  git -C "$c" config user.name "AAI Test"
  printf '# Planted orphan\n\nThis document has no frontmatter on purpose.\n' > "$c/docs/issues/CHANGE-DRAFT-planted-orphan-2304.md"
  git -C "$c" add -A -- docs tests .aai >/dev/null 2>&1
  (cd "$c" && node .aai/scripts/generate-docs-index.mjs >/dev/null 2>&1) || log_fail "TEST-2304: index regeneration failed in the clone"
  git -C "$c" add -A -- docs >/dev/null 2>&1
  git -C "$c" commit -q -m "plant orphan" >/dev/null 2>&1 || log_fail "TEST-2304: could not commit the planted document"
  (cd "$c" && env -u AAI_ROLE bash tests/skills/test-aai-docs-content.sh) > "$log" 2>&1 || rc=$?
  [[ "$rc" == "1" ]] || log_fail "TEST-2304: content suite exited $rc on the planted orphan, expected 1: $(tail -c 600 "$log")"
  # The FAIL payload is the multi-line audit report, so the Orphans headline
  # sits on its continuation lines.
  grep -E '^FAIL:' "$log" >/dev/null 2>&1 \
    || log_fail "TEST-2304: the content suite printed no FAIL line: $(tail -c 400 "$log")"
  grep -E 'Orphans: [1-9]' "$log" >/dev/null 2>&1 \
    || log_fail "TEST-2304: the failure output does not report Orphans >= 1: $(grep '^FAIL' "$log" | qhead -3 | cut -c1-300)"
  rm -rf "$c"
  log_pass "content suite exits 1 with a FAIL line naming Orphans on a planted frontmatter-less document (TEST-2304)"
}

# --- recover-archived-state-runs (TEST-3742, Spec-AC-07) ---------------------
# A recovery line (metrics-flush --recover-archives: verdict null, `reconstructed`
# object) says an old ride's runs were written late; it is not delivery
# evidence. The #556 reconstructed PASS line (a real ride segment) still is.
test_3742_recovery_line_is_not_delivery_evidence() {
  log_info "Test: a METRICS recovery line is not delivery evidence; a reconstructed PASS line still is (TEST-3742)..."
  # Selectable on its own (mutation-run passes only the function name): own a
  # scratch root when the suite's setup_fixture did not run.
  local own_root=""
  if [[ -z "${TEST_DIR:-}" ]]; then
    TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-3742.XXXXXX")"
    own_root="$TEST_DIR"
  fi
  local d; d="$(setup_fo_repo fo-recovery-line)"
  local n
  for n in 5850:recovery 5851:control; do
    cat > "$d/docs/issues/CHANGE-${n%%:*}-${n##*:}.md" <<MD
---
id: CHANGE-${n%%:*}
type: change
status: draft
links:
  pr: []
---
# Intake whose only METRICS record is a ${n##*:} line
MD
  done
  (cd "$d" && git add docs/issues && git commit -qm "docs: intake CHANGE-5850 CHANGE-5851")
  mkdir -p "$d/docs/ai"
  local reason='role runs held only by archived STATE copies; recovered by metrics-flush --recover-archives (recover-archived-state-runs); verdict unknown'
  cat > "$d/docs/ai/METRICS.jsonl" <<JSONL
# AAI Metrics Ledger
{"date_utc":"2026-07-20","ref_id":"CHANGE-5850","title":"recovered","agent_runs":[],"strategy":null,"verdict_basis":null,"verdict":null,"reconstructed":{"source":"docs/ai/archive/x/STATE.yaml","reason":"$reason","recovered_utc":"2026-11-15T00:00:00Z"}}
{"date_utc":"2026-07-20","ref_id":"CHANGE-5851","title":"reconstructed segment","agent_runs":[],"strategy":"tdd","verdict":"PASS","flush_segment":2,"reconstructed":{"source":"docs/ai/archive/y/STATE.yaml","reason":"incident reconstruction"}}
JSONL
  local rc=0
  (cd "$d" && node .aai/scripts/docs-audit.mjs --no-event > audit.log 2>&1) || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-3742: docs-audit must complete (rc=$rc): $(tail -5 "$d/audit.log")"
  assert_fo_control_flagged "$d/audit.log"
  extract_section_h3 "$d/audit.log" "### Drift report" > "$d/drift-sec.txt"
  # control: the reconstructed PASS line keeps counting as delivery evidence.
  grep -F "CHANGE-5851" "$d/drift-sec.txt" | qgrep -qF "flush record" \
    || log_fail "TEST-3742: a reconstructed PASS line must still give the work-item flush record reason"
  # the recovery line gives no reason and no false-open verdict on that ground.
  if grep -qF "CHANGE-5850" "$d/drift-sec.txt"; then
    log_fail "TEST-3742: a METRICS recovery line must NOT give delivery evidence (CHANGE-5850 flagged): $(grep -F CHANGE-5850 "$d/drift-sec.txt")"
  fi
  rm -rf "$d"
  if [[ -n "$own_root" ]]; then rm -rf "$own_root"; TEST_DIR=""; fi
  log_pass "A recovery line is not delivery evidence; a reconstructed PASS line still is (TEST-3742)"
}

# --- issue-gate-via-spec (spec-issue-gate-via-spec): an intake doc with no AC
# table of its own gates through its linked spec(s) ---------------------------
# Every case below is selectable on its own (mutation-run passes only the
# function name): igs_own_root gives it a scratch TEST_DIR when the suite's
# setup_fixture did not run.

igs_own_root() {
  if [[ -z "${TEST_DIR:-}" ]]; then
    TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-docs-audit-igs.XXXXXX")"
    IGS_OWN_ROOT="$TEST_DIR"
  fi
}
igs_release_root() {
  if [[ -n "${IGS_OWN_ROOT:-}" ]]; then rm -rf "$IGS_OWN_ROOT"; TEST_DIR=""; IGS_OWN_ROOT=""; fi
}

# igs_intake <file> <id> <type> [links.spec value]: an intake doc with NO AC table.
igs_intake() {
  local f="$1" id="$2" type="$3" spec="${4:-}"
  {
    printf -- '---\nid: %s\ntype: %s\nstatus: done\nlinks:\n' "$id" "$type"
    [[ -n "$spec" ]] && printf '  spec: %s\n' "$spec"
    printf '  pr: []\n---\n# Intake %s with no AC table of its own\n' "$id"
  } > "$f"
}

# igs_spec <file> <id> <row status> <link key> <link value>: a spec whose one
# AC row has the given status (done rows carry Evidence).
igs_spec() {
  local f="$1" id="$2" st="$3" key="$4" val="$5" ev="a1b2c3d"
  [[ "$st" == done ]] || ev="—"
  cat > "$f" <<MD
---
id: $id
type: spec
status: done
links:
  $key: $val
  pr: []
---
# Spec $id

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | first       | $st    | $ev      | TDD       | —     |
MD
}

igs_gate() {  # igs_gate <repo> <log> <args...> -> echoes the exit code
  local d="$1" log="$2" ec=0
  shift 2
  (cd "$d" && node .aai/scripts/docs-audit.mjs "$@" > "$log" 2>&1) || ec=$?
  printf '%s' "$ec"
}

test_3801_intake_gates_via_linked_spec() {  # TEST-3801 / Spec-AC-01
  log_info "Test: an issue doc with no AC table passes through its reconciled linked spec, by slug and by display id (TEST-3801)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3801)"
  mkdir -p "$d/docs/issues"
  igs_intake "$d/docs/issues/ISSUE-5801-slug-link.md" issue-5801 issue
  igs_spec "$d/docs/specs/SPEC-5801-slug-link.md" spec-5801 done requirement issue-5801
  igs_intake "$d/docs/issues/ISSUE-5802-display-link.md" issue-5802 issue
  igs_spec "$d/docs/specs/SPEC-5802-display-link.md" spec-5802 done requirement ISSUE-5802
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate ISSUE-5801)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3801: --gate ISSUE-5801 must pass via its linked spec (got $ec): $(cat "$d/g1.log")"
  grep -F "GATE PASS via linked spec(s)" "$d/g1.log" | qgrep -qF "SPEC-5801 (docs/specs/SPEC-5801-slug-link.md)" \
    || log_fail "TEST-3801: the PASS line must name SPEC-5801 and its path: $(cat "$d/g1.log")"
  ec="$(igs_gate "$d" "$d/g2.log" --gate ISSUE-5802)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3801: --gate ISSUE-5802 must pass via a spec linking its display id (got $ec): $(cat "$d/g2.log")"
  grep -F "GATE PASS via linked spec(s)" "$d/g2.log" | qgrep -qF "SPEC-5802" \
    || log_fail "TEST-3801: the PASS line must name SPEC-5802: $(cat "$d/g2.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "An intake doc with no table passes through its linked spec, by slug and by display id (TEST-3801)"
}

test_3802_failing_linked_spec_decides() {  # TEST-3802 / Spec-AC-02
  log_info "Test: one failing linked spec fails the intake doc and is named (TEST-3802)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3802)"
  mkdir -p "$d/docs/issues"
  igs_intake "$d/docs/issues/ISSUE-5803-two-specs.md" issue-5803 issue
  igs_spec "$d/docs/specs/SPEC-5803-reconciled.md" spec-5803 done requirement issue-5803
  igs_spec "$d/docs/specs/SPEC-5804-open-row.md" spec-5804 implementing requirement issue-5803
  local ec
  ec="$(igs_gate "$d" "$d/g.log" --gate ISSUE-5803)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3802: a failing linked spec must fail the intake doc (got $ec): $(cat "$d/g.log")"
  grep -qF -- "- SPEC-5804: Spec-AC-01 is non-terminal" "$d/g.log" \
    || log_fail "TEST-3802: the reason must be prefixed with the failing spec and name its row: $(cat "$d/g.log")"
  grep -F "Decided by linked spec(s):" "$d/g.log" > "$d/decided.txt" \
    || log_fail "TEST-3802: a Decided by line is required: $(cat "$d/g.log")"
  grep -qF "SPEC-5804 fail" "$d/decided.txt" || log_fail "TEST-3802: Decided by must name SPEC-5804 fail: $(cat "$d/decided.txt")"
  grep -qF "SPEC-5803 pass" "$d/decided.txt" || log_fail "TEST-3802: Decided by must name SPEC-5803 pass: $(cat "$d/decided.txt")"
  rm -rf "$d"
  igs_release_root
  log_pass "A failing linked spec fails the intake doc and is named with its row (TEST-3802)"
}

test_3803_intake_without_table_or_spec_fails() {  # TEST-3803 / Spec-AC-03
  log_info "Test: an intake doc with neither table nor linked spec fails naming both; bad links.spec fails (TEST-3803)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3803)"
  mkdir -p "$d/docs/issues"
  igs_intake "$d/docs/issues/ISSUE-5805-alone.md" issue-5805 issue
  igs_intake "$d/docs/issues/ISSUE-5806-dangling.md" issue-5806 issue spec-missing
  igs_intake "$d/docs/issues/ISSUE-5807-not-a-spec.md" issue-5807 issue CHANGE-5807
  igs_intake "$d/docs/issues/CHANGE-5807-a-change.md" change-5807 change
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate ISSUE-5805)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3803: an unlinked intake doc with no table must fail (got $ec): $(cat "$d/g1.log")"
  grep -qF "missing AC Status table" "$d/g1.log" || log_fail "TEST-3803: must keep the missing AC Status table reason: $(cat "$d/g1.log")"
  grep -F -- "- no linked spec" "$d/g1.log" | qgrep -qF '"issue-5805"' \
    || log_fail "TEST-3803: must give a no linked spec reason naming issue-5805: $(cat "$d/g1.log")"
  ec="$(igs_gate "$d" "$d/g2.log" --gate ISSUE-5806)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3803: a dangling links.spec must fail (got $ec): $(cat "$d/g2.log")"
  grep -qF '"spec-missing"' "$d/g2.log" || log_fail "TEST-3803: must name the dangling id spec-missing: $(cat "$d/g2.log")"
  ec="$(igs_gate "$d" "$d/g3.log" --gate ISSUE-5807)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3803: a links.spec naming a change doc must fail (got $ec): $(cat "$d/g3.log")"
  grep -F '"CHANGE-5807"' "$d/g3.log" | qgrep -qF "not a spec" \
    || log_fail "TEST-3803: must name CHANGE-5807 as not a spec: $(cat "$d/g3.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "No table and no linked spec fails naming both; a bad links.spec fails by name (TEST-3803)"
}

test_3804_specs_and_own_tables_unchanged() {  # TEST-3804 / Spec-AC-04
  log_info "Test: a spec never delegates; a doc with its own table is gated on it (TEST-3804)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3804)"
  mkdir -p "$d/docs/issues"
  cat > "$d/docs/specs/SPEC-5808-no-table.md" <<'MD'
---
id: spec-5808
type: spec
status: done
links:
  pr: []
---
# Spec with no AC table
MD
  igs_spec "$d/docs/specs/SPEC-5809-umbrella-child.md" spec-5809 done rfc spec-5808
  cat > "$d/docs/issues/CHANGE-5810-own-table.md" <<'MD'
---
id: change-5810
type: change
status: done
links:
  pr: []
---
# Change with its own AC table

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | first       | implementing | —        | —         | —     |
MD
  igs_spec "$d/docs/specs/SPEC-5810-reconciled.md" spec-5810 done requirement change-5810
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate SPEC-5808)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3804: a spec with no table must still fail (got $ec): $(cat "$d/g1.log")"
  grep -qF "missing AC Status table" "$d/g1.log" || log_fail "TEST-3804: must name the missing table: $(cat "$d/g1.log")"
  if grep -qF "via linked spec" "$d/g1.log"; then log_fail "TEST-3804: a spec must never gate via a linked spec: $(cat "$d/g1.log")"; fi
  ec="$(igs_gate "$d" "$d/g2.log" --gate CHANGE-5810)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3804: a change with its own open row must fail on it (got $ec): $(cat "$d/g2.log")"
  grep -qF -- "- Spec-AC-01 is non-terminal" "$d/g2.log" || log_fail "TEST-3804: must name its own row: $(cat "$d/g2.log")"
  if grep -qF "Decided by" "$d/g2.log"; then log_fail "TEST-3804: an own table must not defer to a spec: $(cat "$d/g2.log")"; fi
  # PR #564 Codex P2: a spec whose frontmatter type is missing or misspelled
  # is still a spec (SPEC- display id) and never delegates; a doc whose type
  # is missing or unknown fails closed instead of delegating.
  local t
  for t in none sepc; do
    {
      printf -- '---\nid: spec-5826-%s\n' "$t"
      [[ "$t" == none ]] || printf 'type: %s\n' "$t"
      printf 'status: done\nlinks:\n  pr: []\n---\n# Spec without a usable type\n'
    } > "$d/docs/specs/SPEC-58$([[ $t == none ]] && echo 26 || echo 27)-typeless.md"
  done
  igs_spec "$d/docs/specs/SPEC-5828-child.md" spec-5828 done rfc SPEC-5826
  igs_spec "$d/docs/specs/SPEC-5829-child.md" spec-5829 done rfc SPEC-5827
  for t in 5826 5827; do
    ec="$(igs_gate "$d" "$d/g-$t.log" --gate "SPEC-$t")"
    [[ "$ec" == 1 ]] || log_fail "TEST-3804: SPEC-$t (type missing or misspelled) must not pass via a linked spec (got $ec): $(cat "$d/g-$t.log")"
    if grep -qF "via linked spec" "$d/g-$t.log"; then log_fail "TEST-3804: SPEC-$t must never delegate: $(cat "$d/g-$t.log")"; fi
  done
  {
    printf -- '---\nid: issue-5830\nstatus: done\nlinks:\n  pr: []\n---\n# Intake without a type\n'
  } > "$d/docs/issues/ISSUE-5830-typeless.md"
  igs_spec "$d/docs/specs/SPEC-5830-linked.md" spec-5830 done requirement issue-5830
  ec="$(igs_gate "$d" "$d/g-5830.log" --gate ISSUE-5830)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3804: a doc with no frontmatter type must fail closed, not delegate (got $ec): $(cat "$d/g-5830.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "Specs never delegate and an own table governs (TEST-3804)"
}

test_3805_gate_file_copy_resolves_identity() {  # TEST-3805 / Spec-AC-05
  log_info "Test: --gate-file on a copy outside docs/ finds a spec linking the display id (TEST-3805)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3805)"
  mkdir -p "$d/docs/issues" "$d/staged"
  igs_intake "$d/docs/issues/ISSUE-5811-copied.md" issue-5811 issue
  igs_spec "$d/docs/specs/SPEC-5811-display.md" spec-5811 done requirement ISSUE-5811
  cp "$d/docs/issues/ISSUE-5811-copied.md" "$d/staged/blob.tmp"
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate-file staged/blob.tmp)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3805: --gate-file on the copy must pass via SPEC-5811 (got $ec): $(cat "$d/g1.log")"
  grep -F "GATE PASS via linked spec(s)" "$d/g1.log" | qgrep -qF "SPEC-5811" \
    || log_fail "TEST-3805: the PASS line must name SPEC-5811: $(cat "$d/g1.log")"
  rm -f "$d/docs/specs/SPEC-5811-display.md"
  ec="$(igs_gate "$d" "$d/g2.log" --gate-file staged/blob.tmp)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3805: without the spec the copy must fail (got $ec): $(cat "$d/g2.log")"
  grep -qF -- "- no linked spec" "$d/g2.log" || log_fail "TEST-3805: must give the no linked spec reason: $(cat "$d/g2.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "--gate-file on a staged copy resolves the doc's display id (TEST-3805)"
}

test_3806_hook_gates_intake_done_flip() {  # TEST-3806 / Spec-AC-06
  log_info "Test: the pre-commit hook gates a docs/issues done-flip: enforce aborts, report-only warns, a linked spec clears it (TEST-3806)..."
  igs_own_root
  local d; d="$(setup_spec0011_hook_repo igs-3806)"
  mkdir -p "$d/docs/issues"
  local n
  for n in 5812 5814 5813; do
    igs_intake "$d/docs/issues/ISSUE-$n-flip.md" "issue-$n" issue
    sed -i.bak 's/^status: done/status: draft/' "$d/docs/issues/ISSUE-$n-flip.md" && rm -f "$d/docs/issues/ISSUE-$n-flip.md.bak"
  done
  igs_spec "$d/docs/specs/SPEC-5813-linked.md" spec-5813 done requirement issue-5813
  (cd "$d" && git add docs && git commit -qm "docs: baseline draft intakes" >/dev/null) || log_fail "TEST-3806: baseline commit failed"
  local ec=0
  printf 'close_gate: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  sed -i.bak 's/^status: draft/status: done/' "$d/docs/issues/ISSUE-5812-flip.md" && rm -f "$d/docs/issues/ISSUE-5812-flip.md.bak"
  (cd "$d" && git add docs/issues/ISSUE-5812-flip.md docs/ai/docs-audit.yaml)
  (cd "$d" && git commit -qm "docs: flip ISSUE-5812 (enforce)" > enforce.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "TEST-3806: enforce must abort the done-flip of an issue with no table and no spec: $(cat "$d/enforce.out")"
  grep -qF "close-gate: issue-5812 fails the close gate" "$d/enforce.out" \
    || log_fail "TEST-3806: the abort must name issue-5812 as failing the close gate: $(cat "$d/enforce.out")"
  (cd "$d" && git reset -q && git checkout -q -- docs/issues/ISSUE-5812-flip.md)
  printf 'close_gate: report-only\n' > "$d/docs/ai/docs-audit.yaml"
  sed -i.bak 's/^status: draft/status: done/' "$d/docs/issues/ISSUE-5814-flip.md" && rm -f "$d/docs/issues/ISSUE-5814-flip.md.bak"
  (cd "$d" && git add docs/issues/ISSUE-5814-flip.md docs/ai/docs-audit.yaml)
  ec=0
  (cd "$d" && git commit -qm "docs: flip ISSUE-5814 (report-only)" > report.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-3806: report-only must let the flip commit (got $ec): $(cat "$d/report.out")"
  grep -F "close-gate" "$d/report.out" | qgrep -qF "issue-5814" \
    || log_fail "TEST-3806: report-only must print a close-gate warning naming issue-5814: $(cat "$d/report.out")"
  printf 'close_gate: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  sed -i.bak 's/^status: draft/status: done/' "$d/docs/issues/ISSUE-5813-flip.md" && rm -f "$d/docs/issues/ISSUE-5813-flip.md.bak"
  (cd "$d" && git add docs/issues/ISSUE-5813-flip.md docs/ai/docs-audit.yaml)
  ec=0
  (cd "$d" && git commit -qm "docs: flip ISSUE-5813 (enforce, linked spec)" > linked.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-3806: enforce must let a flip with a reconciled linked spec commit (got $ec): $(cat "$d/linked.out")"
  # docs/releases/ stays ungated (D4 as amended): a release plan has no AC
  # table and no spec links to it, so under enforce its done-flip commits.
  mkdir -p "$d/docs/releases"
  igs_intake "$d/docs/releases/REL-5815-plan.md" rel-5815 release
  (cd "$d" && git add docs/releases/REL-5815-plan.md docs/ai/docs-audit.yaml)
  ec=0
  (cd "$d" && git commit -qm "docs: release plan done (enforce)" > release.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-3806: enforce must not gate a docs/releases/ done-flip (got $ec): $(cat "$d/release.out")"
  if grep -qF "rel-5815" "$d/release.out"; then log_fail "TEST-3806: the hook must not gate docs/releases/: $(cat "$d/release.out")"; fi
  rm -rf "$d"
  igs_release_root
  log_pass "The hook gates intake done-flips like --gate (TEST-3806)"
}

test_3807_real_issue_docs_gate_via_specs() {  # TEST-3807 / Spec-AC-07
  log_info "Test: the real ISSUE-0115..0118 pass the gate through SPEC-0292..0295 (TEST-3807)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3807)"
  mkdir -p "$d/docs/issues"
  local i s f
  for i in 0115 0116 0117 0118; do
    for f in "$PROJECT_ROOT"/docs/issues/ISSUE-"$i"-*.md; do cp "$f" "$d/docs/issues/"; done
  done
  for s in 0292 0293 0294 0295; do
    for f in "$PROJECT_ROOT"/docs/specs/SPEC-"$s"-*.md; do cp "$f" "$d/docs/specs/"; done
  done
  local pairs="0115:0292 0116:0293 0117:0294 0118:0295" p ec
  for p in $pairs; do
    ec="$(igs_gate "$d" "$d/g-${p%%:*}.log" --gate "ISSUE-${p%%:*}")"
    [[ "$ec" == 0 ]] || log_fail "TEST-3807: --gate ISSUE-${p%%:*} must pass (got $ec): $(cat "$d/g-${p%%:*}.log")"
    grep -F "GATE PASS via linked spec(s)" "$d/g-${p%%:*}.log" | qgrep -qF "SPEC-${p##*:} (" \
      || log_fail "TEST-3807: ISSUE-${p%%:*} must pass via SPEC-${p##*:}: $(cat "$d/g-${p%%:*}.log")"
  done
  rm -rf "$d"
  igs_release_root
  log_pass "ISSUE-0115..0118 pass through SPEC-0292..0295 (TEST-3807)"
}

test_3809_unfinished_rollout_keeps_reason() {  # TEST-3809 / Spec-AC-09
  log_info "Test: an umbrella RFC whose Rollout Status lists an unfinished phase fails even when its linked spec passes (TEST-3809)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3809)"
  mkdir -p "$d/docs/rfc"
  local ph
  for ph in planned done; do
    cat > "$d/docs/rfc/RFC-58$([[ $ph == planned ]] && echo 09 || echo 10)-umbrella.md" <<MD
---
id: rfc-58$([[ $ph == planned ]] && echo 09 || echo 10)
type: rfc
status: implementing
links:
  pr: []
---
# Umbrella RFC

## Rollout Status

| Phase | Scope | Status |
|-------|-------|--------|
| 1     | first | done   |
| 2     | later | $ph    |
MD
  done
  igs_spec "$d/docs/specs/SPEC-5809-phase-one.md" spec-5809 done rfc rfc-5809
  igs_spec "$d/docs/specs/SPEC-5810-phase-one.md" spec-5810 done rfc rfc-5810
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate RFC-5809)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3809: an RFC with an unfinished rollout phase must fail (got $ec): $(cat "$d/g1.log")"
  grep -qF -- "- Rollout Status declares an unfinished phase" "$d/g1.log" \
    || log_fail "TEST-3809: must name the unfinished Rollout Status: $(cat "$d/g1.log")"
  grep -F "Decided by linked spec(s):" "$d/g1.log" | qgrep -qF "SPEC-5809 pass" \
    || log_fail "TEST-3809: the linked spec must still be reported as passing: $(cat "$d/g1.log")"
  ec="$(igs_gate "$d" "$d/g2.log" --gate RFC-5810)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3809: control: every phase done must pass via SPEC-5810 (got $ec): $(cat "$d/g2.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "An unfinished Rollout Status keeps the umbrella open (TEST-3809)"
}

test_3810_path_link_lean_and_own_reasons() {  # TEST-3810 / Spec-AC-10
  log_info "Test: a path-valued links.spec resolves; a lean ceremony intake delegates; its own reasons still count (TEST-3810)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3810)"
  mkdir -p "$d/docs/issues"
  igs_spec "$d/docs/specs/SPEC-5811-by-path.md" spec-5811 done rfc null
  igs_intake "$d/docs/issues/CHANGE-5811-path-link.md" change-5811 change docs/specs/SPEC-5811-by-path.md
  local lv
  for lv in just nojust; do
    {
      printf -- '---\nid: change-%s\ntype: change\nstatus: done\nceremony_level: 1\nlinks:\n  pr: []\n---\n# Lean change %s\n\n' "$lv" "$lv"
      [[ "$lv" == just ]] && printf 'Ceremony justification: single-surface fixture.\n'
      printf 'No AC table here.\n'
    } > "$d/docs/issues/CHANGE-58$([[ $lv == just ]] && echo 12 || echo 13)-lean.md"
  done
  igs_spec "$d/docs/specs/SPEC-5812-lean.md" spec-5812 done requirement change-just
  igs_spec "$d/docs/specs/SPEC-5813-lean.md" spec-5813 done requirement change-nojust
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate CHANGE-5811)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3810: a links.spec repo path must resolve to SPEC-5811 (got $ec): $(cat "$d/g1.log")"
  grep -F "GATE PASS via linked spec(s)" "$d/g1.log" | qgrep -qF "SPEC-5811" \
    || log_fail "TEST-3810: the PASS line must name SPEC-5811: $(cat "$d/g1.log")"
  ec="$(igs_gate "$d" "$d/g2.log" --gate CHANGE-5812)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3810: a ceremony 1 intake with no lean table must pass via SPEC-5812 (got $ec): $(cat "$d/g2.log")"
  ec="$(igs_gate "$d" "$d/g3.log" --gate CHANGE-5813)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3810: the intake's own missing justification must still fail it (got $ec): $(cat "$d/g3.log")"
  grep -qF "Ceremony justification" "$d/g3.log" || log_fail "TEST-3810: must name the justification line: $(cat "$d/g3.log")"
  grep -F "Decided by linked spec(s):" "$d/g3.log" | qgrep -qF "SPEC-5813 pass" \
    || log_fail "TEST-3810: the linked spec must be reported as passing: $(cat "$d/g3.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "Path links resolve, lean intakes delegate, own reasons still count (TEST-3810)"
}

test_3811_unparseable_own_table_never_delegates() {  # TEST-3811 / Spec-AC-11
  log_info "Test: a doc whose own AC table declares rows the parser drops keeps failing and never delegates (TEST-3811)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3811)"
  mkdir -p "$d/docs/issues"
  cat > "$d/docs/issues/CHANGE-5816-pipe-row.md" <<'MD'
---
id: change-5816
type: change
status: done
links:
  pr: []
---
# Change whose own table row breaks on a pipe

## Acceptance Criteria Status

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | a \| pipe   | implementing | —        | —         | —     |
MD
  cat > "$d/docs/issues/CHANGE-5817-lean-pipe-row.md" <<'MD'
---
id: change-5817
type: change
status: done
ceremony_level: 1
links:
  pr: []
---
# Lean change whose own table row breaks on a pipe

Ceremony justification: single-surface fixture.

## Acceptance Criteria

| Spec-AC    | Description | Status       |
|------------|-------------|--------------|
| Spec-AC-01 | a \| pipe   | implementing |
MD
  igs_spec "$d/docs/specs/SPEC-5816-reconciled.md" spec-5816 done requirement change-5816
  igs_spec "$d/docs/specs/SPEC-5817-reconciled.md" spec-5817 done requirement change-5817
  local id ec
  for id in 5816 5817; do
    ec="$(igs_gate "$d" "$d/g-$id.log" --gate "CHANGE-$id")"
    [[ "$ec" == 1 ]] || log_fail "TEST-3811: CHANGE-$id has its own (unparseable) table and must fail on it (got $ec): $(cat "$d/g-$id.log")"
    if grep -qF "via linked spec" "$d/g-$id.log" || grep -qF "Decided by" "$d/g-$id.log"; then
      log_fail "TEST-3811: CHANGE-$id must never delegate to its linked spec: $(cat "$d/g-$id.log")"
    fi
  done
  rm -rf "$d"
  igs_release_root
  log_pass "An own table with unparseable rows keeps failing and never delegates (TEST-3811)"
}

test_3812_unrecognised_own_table_never_delegates() {  # TEST-3812 / Spec-AC-12
  log_info "Test: an own Spec-AC table the parsers do not recognise is still the doc's own and never delegates (TEST-3812)..."
  igs_own_root
  local d; d="$(setup_iso_repo igs-3812)"
  mkdir -p "$d/docs/issues"
  # A: canonical heading, no Review-By column, implicit L2.
  cat > "$d/docs/issues/CHANGE-5818-no-reviewby.md" <<'MD'
---
id: change-5818
type: change
status: done
links:
  pr: []
---
# Own table without a Review-By column

## Acceptance Criteria Status

| Spec-AC    | Description | Status       |
|------------|-------------|--------------|
| Spec-AC-01 | own row     | implementing |
MD
  # B: lean heading at implicit L2.
  cat > "$d/docs/issues/CHANGE-5819-lean-at-l2.md" <<'MD'
---
id: change-5819
type: change
status: done
links:
  pr: []
---
# Lean-shaped own table at L2

## Acceptance Criteria

| Spec-AC    | Description | Status       |
|------------|-------------|--------------|
| Spec-AC-01 | own row     | implementing |
MD
  # C: L1 with justification, lean table whose status column is "State".
  cat > "$d/docs/issues/CHANGE-5820-state-column.md" <<'MD'
---
id: change-5820
type: change
status: done
ceremony_level: 1
links:
  pr: []
---
# L1 own table with a State column

Ceremony justification: single-surface fixture.

## Acceptance Criteria

| Spec-AC    | Description | State        |
|------------|-------------|--------------|
| Spec-AC-01 | own row     | implementing |
MD
  # Control: an example Spec-AC table under another heading is not the doc's own.
  cat > "$d/docs/issues/CHANGE-5821-example-table.md" <<'MD'
---
id: change-5821
type: change
status: done
links:
  pr: []
---
# Change whose body only shows an example table

## Example

| Spec-AC    | Description | Status  |
|------------|-------------|---------|
| Spec-AC-01 | example     | planned |
MD
  # D: suffixed Status heading (parseAcTable reads it), every row unparseable.
  cat > "$d/docs/issues/CHANGE-5822-suffixed-heading.md" <<'MD'
---
id: change-5822
type: change
status: done
links:
  pr: []
---
# Own table under a suffixed Status heading

## Acceptance Criteria Status (legacy)

| Spec-AC    | Description | Status       | Evidence | Review-By | Notes |
|------------|-------------|--------------|----------|-----------|-------|
| Spec-AC-01 | a \| pipe   | implementing | —        | —         | —     |
MD
  # Control: a Spec-AC row quoted inside a fenced block under the AC heading
  # is an example, not the doc's own row (D1 skips fences).
  {
    printf -- '---\nid: change-5823\ntype: change\nstatus: done\nlinks:\n  pr: []\n---\n# Change quoting a row in a fence\n\n## Acceptance Criteria\n\n'
    printf '%s\n' '```text' '| Spec-AC-01 | example | planned |' '```'
  } > "$d/docs/issues/CHANGE-5823-fenced-example.md"
  local id
  for id in 5818 5819 5820 5821 5822 5823; do
    igs_spec "$d/docs/specs/SPEC-$id-reconciled.md" "spec-$id" done requirement "change-$id"
  done
  local ec
  for id in 5818 5819 5820 5822; do
    ec="$(igs_gate "$d" "$d/g-$id.log" --gate "CHANGE-$id")"
    [[ "$ec" == 1 ]] || log_fail "TEST-3812: CHANGE-$id declares its own Spec-AC row and must fail on it (got $ec): $(cat "$d/g-$id.log")"
    if grep -qF "via linked spec" "$d/g-$id.log" || grep -qF "Decided by" "$d/g-$id.log"; then
      log_fail "TEST-3812: CHANGE-$id must never delegate to its linked spec: $(cat "$d/g-$id.log")"
    fi
  done
  for id in 5821 5823; do
    ec="$(igs_gate "$d" "$d/g-$id.log" --gate "CHANGE-$id")"
    [[ "$ec" == 0 ]] || log_fail "TEST-3812: control: CHANGE-$id shows only an example row (another heading, or a fence) and must pass via its spec (got $ec): $(cat "$d/g-$id.log")"
  done
  rm -rf "$d"
  igs_release_root
  log_pass "Unrecognised own Spec-AC tables never delegate; an example table elsewhere does not count (TEST-3812)"
}

test_3808_changelog_and_product_doc() {  # TEST-3808 / Spec-AC-08
  log_info "Test: CHANGELOG heading and product doc for the close gate change (TEST-3808)..."
  local cl="$PROJECT_ROOT/CHANGELOG.md" doc="$PROJECT_ROOT/docs/product/docs-close-gate.md" n
  n="$(grep -cE "^## \[(unreleased|v[0-9]{4}\.[0-9]{2}\.[0-9]{2})\] — fix: the docs close gate reads an intake doc's verdict from its linked spec" "$cl" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-3808: CHANGELOG.md holds $n headings for the close gate fix, want exactly 1"
  [[ -f "$doc" ]] || log_fail "TEST-3808: docs/product/docs-close-gate.md is missing"
  grep -qF "linked spec" "$doc" || log_fail "TEST-3808: the product doc must say an intake doc gates through its linked spec"
  grep -qF "docs/issues/" "$doc" || log_fail "TEST-3808: the product doc must say the hook gates done-flips under docs/issues/"
  log_pass "CHANGELOG heading and product doc present (TEST-3808)"
}

# --- hook-gate-staged-content (spec-hook-gate-staged-content): --gate-file
# --staged reads the gated doc's linked specs from the index, HEAD as the
# fallback; the hook passes it. Reuses the igs_* helpers above. -----------------

test_3860_staged_gate_reads_index_spec() {  # TEST-3860 / Spec-AC-01
  log_info "Test: --gate-file --staged decides on the index copy of the linked spec, not the working tree (TEST-3860)..."
  igs_own_root
  local d; d="$(setup_iso_repo hgs-3860)"
  mkdir -p "$d/docs/issues" "$d/staged"
  igs_intake "$d/docs/issues/ISSUE-5860-staged.md" issue-5860 issue
  igs_spec "$d/docs/specs/SPEC-5860-linked.md" spec-5860 implementing requirement issue-5860
  (cd "$d" && git add docs) || log_fail "TEST-3860: git add failed"
  igs_spec "$d/docs/specs/SPEC-5860-linked.md" spec-5860 done requirement issue-5860   # working tree only
  cp "$d/docs/issues/ISSUE-5860-staged.md" "$d/staged/blob.tmp"
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate-file staged/blob.tmp --staged)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3860: a non-terminal staged spec must fail the staged gate (got $ec): $(cat "$d/g1.log")"
  grep -qF -- "- SPEC-5860: Spec-AC-01 is non-terminal" "$d/g1.log" || log_fail "TEST-3860: the reason must name SPEC-5860's row: $(cat "$d/g1.log")"
  ec="$(igs_gate "$d" "$d/g2.log" --gate-file staged/blob.tmp)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3860: without --staged the working-tree spec still decides (got $ec): $(cat "$d/g2.log")"
  (cd "$d" && git add docs/specs/SPEC-5860-linked.md) || log_fail "TEST-3860: git add failed"
  igs_spec "$d/docs/specs/SPEC-5860-linked.md" spec-5860 implementing requirement issue-5860   # unstaged regression
  ec="$(igs_gate "$d" "$d/g3.log" --gate-file staged/blob.tmp --staged)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3860: a reconciled staged spec must pass the staged gate (got $ec): $(cat "$d/g3.log")"
  grep -F "GATE PASS via linked spec(s)" "$d/g3.log" | qgrep -qF "SPEC-5860" || log_fail "TEST-3860: the PASS line must name SPEC-5860: $(cat "$d/g3.log")"
  ec="$(igs_gate "$d" "$d/g4.log" --gate-file staged/blob.tmp)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3860: without --staged the working-tree spec still decides (got $ec): $(cat "$d/g4.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "--gate-file --staged reads the linked spec from the index; without it the working tree decides (TEST-3860)"
}

# Re-pinned by spec-precommit-residual-defects D1: the git rm --cached case below asserted the HEAD
# fallback (exit 0 through HEAD's copy); a path the commit deletes is no longer read, so it now fails
# with the no linked spec reason. TEST-3915 covers git rm and the passing control.
test_3861_staged_gate_head_fallback() {  # TEST-3861 / Spec-AC-02
  log_info "Test: a linked spec the commit removes from the index is not read; an untracked one is not read (TEST-3861)..."
  igs_own_root
  local d; d="$(setup_iso_repo hgs-3861)"
  mkdir -p "$d/docs/issues" "$d/staged"
  igs_intake "$d/docs/issues/ISSUE-5861-head.md" issue-5861 issue
  igs_spec "$d/docs/specs/SPEC-5861-committed.md" spec-5861 done requirement issue-5861
  (cd "$d" && git add docs && git commit -qm "docs: baseline") || log_fail "TEST-3861: baseline commit failed"
  (cd "$d" && git rm -q --cached docs/specs/SPEC-5861-committed.md) || log_fail "TEST-3861: git rm --cached failed"
  igs_spec "$d/docs/specs/SPEC-5861-committed.md" spec-5861 implementing requirement issue-5861
  cp "$d/docs/issues/ISSUE-5861-head.md" "$d/staged/blob1.tmp"
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate-file staged/blob1.tmp --staged)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3861: a spec the commit removes from the index must not be read from HEAD (got $ec): $(cat "$d/g1.log")"
  grep -qF -- "- no linked spec" "$d/g1.log" || log_fail "TEST-3861: the removed spec must give the no linked spec reason: $(cat "$d/g1.log")"
  igs_intake "$d/docs/issues/ISSUE-5862-untracked.md" issue-5862 issue
  (cd "$d" && git add docs/issues/ISSUE-5862-untracked.md) || log_fail "TEST-3861: git add failed"
  igs_spec "$d/docs/specs/SPEC-5862-untracked.md" spec-5862 done requirement issue-5862
  cp "$d/docs/issues/ISSUE-5862-untracked.md" "$d/staged/blob2.tmp"
  ec="$(igs_gate "$d" "$d/g2.log" --gate-file staged/blob2.tmp --staged)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3861: an untracked linked spec is not part of the commit and must not pass it (got $ec): $(cat "$d/g2.log")"
  grep -qF -- "- no linked spec" "$d/g2.log" || log_fail "TEST-3861: must give the no linked spec reason: $(cat "$d/g2.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "A spec the commit removes from the index is not read; an untracked one is not read (TEST-3861)"
}

test_3862_staged_usage_and_non_git() {  # TEST-3862 / Spec-AC-04
  log_info "Test: --staged needs --gate-file and a git work tree (TEST-3862)..."
  igs_own_root
  local d; d="$(setup_iso_repo hgs-3862)"
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --staged)"
  [[ "$ec" == 2 ]] || log_fail "TEST-3862: --staged without --gate-file must exit 2 (got $ec): $(cat "$d/g1.log")"
  grep -qF "USAGE ERROR" "$d/g1.log" || log_fail "TEST-3862: must print a USAGE ERROR: $(cat "$d/g1.log")"
  mkdir -p "$d/docs/issues"
  igs_intake "$d/docs/issues/ISSUE-5866-other-mode.md" issue-5866 issue
  igs_spec "$d/docs/specs/SPEC-5866-linked.md" spec-5866 done requirement issue-5866
  ec="$(igs_gate "$d" "$d/g1b.log" --gate ISSUE-5866 --staged)"
  [[ "$ec" == 2 ]] || log_fail "TEST-3862: --gate with --staged must exit 2, not drop the flag (got $ec): $(cat "$d/g1b.log")"
  grep -qF "USAGE ERROR" "$d/g1b.log" || log_fail "TEST-3862: --gate --staged must print a USAGE ERROR: $(cat "$d/g1b.log")"
  ec="$(igs_gate "$d" "$d/g1c.log" --intake-file docs/issues/ISSUE-5866-other-mode.md --staged)"
  [[ "$ec" == 2 ]] || log_fail "TEST-3862: --intake-file with --staged must exit 2 (got $ec): $(cat "$d/g1c.log")"
  cp "$d/docs/issues/ISSUE-5866-other-mode.md" "$d/blob5866.tmp"
  ec="$(igs_gate "$d" "$d/g1d.log" --gate-file blob5866.tmp --gate ISSUE-5866 --staged)"
  [[ "$ec" == 2 ]] || log_fail "TEST-3862: --gate-file with --gate and --staged must exit 2, not run --gate unstaged (got $ec): $(cat "$d/g1d.log")"
  local n="$TEST_DIR/hgs-3862-nogit"
  rm -rf "$n"; mkdir -p "$n/docs/issues"
  cp -R "$d/.aai" "$n/.aai"
  igs_intake "$n/docs/issues/ISSUE-5863-nogit.md" issue-5863 issue
  ec=0
  (cd "$n" && GIT_CEILING_DIRECTORIES="$TEST_DIR" node .aai/scripts/docs-audit.mjs --gate-file docs/issues/ISSUE-5863-nogit.md --staged > "$n/g2.log" 2>&1) || ec=$?
  [[ "$ec" == 2 ]] || log_fail "TEST-3862: --gate-file --staged outside a git work tree must exit 2 (got $ec): $(cat "$n/g2.log")"
  rm -rf "$d" "$n"
  igs_release_root
  log_pass "--staged is refused without --gate-file and outside a git work tree (TEST-3862)"
}

test_3863_hook_gates_staged_linked_spec() {  # TEST-3863 / Spec-AC-03
  log_info "Test: the installed hook gates an intake done-flip on the staged linked spec (TEST-3863)..."
  igs_own_root
  local d; d="$(setup_spec0011_hook_repo hgs-3863)"
  mkdir -p "$d/docs/issues"
  igs_intake "$d/docs/issues/ISSUE-5864-flip.md" issue-5864 issue
  sed -i.bak 's/^status: done/status: draft/' "$d/docs/issues/ISSUE-5864-flip.md" && rm -f "$d/docs/issues/ISSUE-5864-flip.md.bak"
  igs_spec "$d/docs/specs/SPEC-5864-linked.md" spec-5864 implementing requirement issue-5864
  (cd "$d" && git add docs && git commit -qm "docs: baseline draft intake" >/dev/null 2>&1) || log_fail "TEST-3863: baseline commit failed"
  printf 'close_gate: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  (cd "$d" && git add docs/ai/docs-audit.yaml)
  local ec=0 head_before
  sed -i.bak 's/^status: draft/status: done/' "$d/docs/issues/ISSUE-5864-flip.md" && rm -f "$d/docs/issues/ISSUE-5864-flip.md.bak"
  printf '\nStaged note.\n' >> "$d/docs/specs/SPEC-5864-linked.md"
  (cd "$d" && git add docs/issues/ISSUE-5864-flip.md docs/specs/SPEC-5864-linked.md)
  igs_spec "$d/docs/specs/SPEC-5864-linked.md" spec-5864 done requirement issue-5864   # working tree only
  (cd "$d" && git commit -qm "docs: flip ISSUE-5864 (staged spec open)" > a.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "TEST-3863: a staged non-terminal linked spec must abort the commit under enforce: $(cat "$d/a.out")"
  grep -qF "close-gate: issue-5864 fails the close gate" "$d/a.out" || log_fail "TEST-3863: the abort must name issue-5864: $(cat "$d/a.out")"
  (cd "$d" && git add docs/specs/SPEC-5864-linked.md)
  igs_spec "$d/docs/specs/SPEC-5864-linked.md" spec-5864 implementing requirement issue-5864   # unstaged regression
  head_before="$(git -C "$d" rev-parse HEAD)"
  ec=0
  (cd "$d" && git commit -qm "docs: flip ISSUE-5864 (staged spec reconciled)" > b.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-3863: a reconciled staged linked spec must let the commit through (got $ec): $(cat "$d/b.out")"
  [[ "$(git -C "$d" rev-parse HEAD)" != "$head_before" ]] || log_fail "TEST-3863: HEAD did not move"
  rm -rf "$d"
  igs_release_root
  log_pass "The hook gates an intake done-flip on the staged linked spec, not the working tree (TEST-3863)"
}

test_3869_staged_rename_drops_head_copy() {  # TEST-3869 / Spec-AC-10
  log_info "Test: a linked spec renamed in the commit is read once, from the index; its HEAD copy is not read (TEST-3869)..."
  igs_own_root
  local d; d="$(setup_iso_repo hgs-3869)"
  mkdir -p "$d/docs/issues" "$d/staged"
  igs_intake "$d/docs/issues/ISSUE-5865-renamed.md" issue-5865 issue
  igs_spec "$d/docs/specs/SPEC-DRAFT-spec-5865.md" spec-5865 implementing requirement issue-5865
  (cd "$d" && git add docs && git commit -qm "docs: baseline") || log_fail "TEST-3869: baseline commit failed"
  (cd "$d" && git mv docs/specs/SPEC-DRAFT-spec-5865.md docs/specs/SPEC-5865-spec-5865.md) || log_fail "TEST-3869: git mv failed"
  igs_spec "$d/docs/specs/SPEC-5865-spec-5865.md" spec-5865 done requirement issue-5865
  (cd "$d" && git add docs/specs/SPEC-5865-spec-5865.md) || log_fail "TEST-3869: git add failed"
  cp "$d/docs/issues/ISSUE-5865-renamed.md" "$d/staged/blob.tmp"
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate-file staged/blob.tmp --staged)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3869: a spec renamed and reconciled in the commit must pass (got $ec): $(cat "$d/g1.log")"
  if grep -qF "SPEC-DRAFT-spec-5865.md" "$d/g1.log"; then log_fail "TEST-3869: the renamed-away HEAD copy must not be read: $(cat "$d/g1.log")"; fi
  rm -rf "$d"
  igs_release_root
  log_pass "A linked spec renamed in the commit is read from the index only (TEST-3869)"
}

test_3870_staged_config_from_index() {  # TEST-3870 / Spec-AC-11
  log_info "Test: --staged reads scan_exclude from the staged docs-audit.yaml, not an unstaged edit (TEST-3870)..."
  igs_own_root
  local d; d="$(setup_iso_repo hgs-3870)"
  mkdir -p "$d/docs/issues" "$d/staged"
  printf 'scan_exclude: []\n' > "$d/docs/ai/docs-audit.yaml"
  igs_intake "$d/docs/issues/ISSUE-5870-config.md" issue-5870 issue
  igs_spec "$d/docs/specs/SPEC-5870-failing.md" spec-5870 implementing requirement issue-5870
  igs_spec "$d/docs/specs/SPEC-5871-passing.md" spec-5871 done requirement issue-5870
  (cd "$d" && git add docs) || log_fail "TEST-3870: git add failed"
  printf 'scan_exclude:\n  - docs/specs/SPEC-5870-failing.md\n' > "$d/docs/ai/docs-audit.yaml"   # unstaged edit
  cp "$d/docs/issues/ISSUE-5870-config.md" "$d/staged/blob.tmp"
  local ec
  ec="$(igs_gate "$d" "$d/g1.log" --gate-file staged/blob.tmp --staged)"
  [[ "$ec" == 1 ]] || log_fail "TEST-3870: an unstaged scan_exclude edit must not hide the staged failing spec (got $ec): $(cat "$d/g1.log")"
  grep -qF -- "- SPEC-5870: Spec-AC-01 is non-terminal" "$d/g1.log" || log_fail "TEST-3870: the reason must name SPEC-5870's row: $(cat "$d/g1.log")"
  (cd "$d" && git add docs/ai/docs-audit.yaml) || log_fail "TEST-3870: git add failed"
  ec="$(igs_gate "$d" "$d/g2.log" --gate-file staged/blob.tmp --staged)"
  [[ "$ec" == 0 ]] || log_fail "TEST-3870: a STAGED scan_exclude is part of the commit and applies (got $ec): $(cat "$d/g2.log")"
  rm -rf "$d"
  igs_release_root
  log_pass "--staged reads scan_exclude from the staged config (TEST-3870)"
}

# --- precommit-residual-defects (spec-precommit-residual-defects): a linked spec
# the commit deletes is not read by --gate-file --staged (D1), and the index hook
# reads its staged name lists NUL-separated (D2). Reuses the igs_* helpers. -----

test_3915_staged_gate_skips_deleted_spec() {  # TEST-3915 / Spec-AC-01
  log_info "Test: a linked spec the commit deletes is not read by --gate-file --staged (TEST-3915)..."
  igs_own_root
  local d how ec
  for how in rm cached keep sub; do
    d="$(setup_iso_repo prd-3915-$how)"
    if [[ "$how" == sub ]]; then
      # the project is a subdirectory of the repository: the deleted list must be read relative to it
      rm -rf "$d/.git"
      mkdir -p "$d.outer"
      mv "$d" "$d.outer/proj"
      d="$d.outer/proj"
      (cd "${d%/proj}" && git init -q && git config user.email test@example.com && git config user.name "AAI Test") || log_fail "TEST-3915: outer repository init failed"
    fi
    mkdir -p "$d/docs/issues" "$d/staged"
    igs_intake "$d/docs/issues/ISSUE-5915-deleted.md" issue-5915 issue
    sed -i.bak 's/^status: done/status: draft/' "$d/docs/issues/ISSUE-5915-deleted.md" && rm -f "$d/docs/issues/ISSUE-5915-deleted.md.bak"
    igs_spec "$d/docs/specs/SPEC-5915-linked.md" spec-5915 done requirement issue-5915
    (cd "$d" && git add docs && git commit -qm "docs: baseline") || log_fail "TEST-3915: baseline commit failed"
    sed -i.bak 's/^status: draft/status: done/' "$d/docs/issues/ISSUE-5915-deleted.md" && rm -f "$d/docs/issues/ISSUE-5915-deleted.md.bak"
    (cd "$d" && git add docs/issues/ISSUE-5915-deleted.md) || log_fail "TEST-3915: git add failed"
    case "$how" in
      rm|sub) (cd "$d" && git rm -q docs/specs/SPEC-5915-linked.md) || log_fail "TEST-3915: git rm failed" ;;
      cached) (cd "$d" && git rm -q --cached docs/specs/SPEC-5915-linked.md) || log_fail "TEST-3915: git rm --cached failed" ;;
    esac
    cp "$d/docs/issues/ISSUE-5915-deleted.md" "$d/staged/blob.tmp"
    ec="$(igs_gate "$d" "$d/g.log" --gate-file staged/blob.tmp --staged)"
    if [[ "$how" == keep ]]; then
      [[ "$ec" == 0 ]] || log_fail "TEST-3915: control: a spec left in the index must pass the gate (got $ec): $(cat "$d/g.log")"
      grep -F "GATE PASS via linked spec(s)" "$d/g.log" | qgrep -qF "SPEC-5915" || log_fail "TEST-3915: control: the PASS line must name SPEC-5915: $(cat "$d/g.log")"
    else
      [[ "$ec" == 1 ]] || log_fail "TEST-3915: a spec the commit deletes (git rm$([[ "$how" == cached ]] && printf ' --cached')) must not pass the gate (got $ec): $(cat "$d/g.log")"
      grep -qF -- "- no linked spec" "$d/g.log" || log_fail "TEST-3915: ($how) must give the no linked spec reason: $(cat "$d/g.log")"
    fi
    if [[ "$how" == sub ]]; then rm -rf "${d%/proj}"; else rm -rf "$d"; fi
  done
  igs_release_root
  log_pass "A linked spec the commit deletes (git rm, git rm --cached, and at a project root below the repository top) is not read; one left in the index decides (TEST-3915)"
}

# prd_hook_repo <name>: an installed-hook fixture whose git quotes non-ASCII names (core.quotePath true,
# whatever the caller's global config says).
prd_hook_repo() {
  local d
  d="$(setup_spec0011_hook_repo "$1")"
  git -C "$d" config core.quotePath true
  printf '%s' "$d"
}

# prd_dial <repo> <config line>: commits the gate dial on its own, after the fixture's baseline (so the
# baseline is not gated and the commit under test can stage the doc alone).
prd_dial() {
  printf '%s\n' "$2" > "$1/docs/ai/docs-audit.yaml"
  (cd "$1" && git add docs/ai/docs-audit.yaml && git commit -qm "docs: gate dial" > dial.out 2>&1) || log_fail "prd_dial: the dial commit failed: $(cat "$1/dial.out")"
}

test_3916_hook_gates_quoted_doc_name() {  # TEST-3916 / Spec-AC-02
  log_info "Test: the hook gates a done-flip of a doc whose name git quotes (TEST-3916)..."
  igs_own_root
  local d with ec head_before intake
  intake="docs/issues/ISSUE-DRAFT-caf$(printf '\303\251').md"
  for with in alone companion; do
    d="$(prd_hook_repo prd-3916-$with)"
    mkdir -p "$d/docs/issues"
    igs_intake "$d/$intake" issue-5916 issue
    sed -i.bak 's/^status: done/status: draft/' "$d/$intake" && rm -f "$d/$intake.bak"
    igs_spec "$d/docs/specs/SPEC-5916-linked.md" spec-5916 implementing requirement issue-5916
    printf '# notes\n' > "$d/docs/notes.md"
    (cd "$d" && git add docs && git commit -qm "docs: baseline draft intake" > base.out 2>&1) || log_fail "TEST-3916: baseline commit failed: $(cat "$d/base.out")"
    git -C "$d" diff HEAD~1 HEAD --name-only | qgrep -qF '"docs/issues/ISSUE-DRAFT-caf\303\251.md"' || log_fail "TEST-3916: git does not quote the fixture name, the case would not exercise the defect"
    prd_dial "$d" 'close_gate: enforce'
    sed -i.bak 's/^status: draft/status: done/' "$d/$intake" && rm -f "$d/$intake.bak"
    (cd "$d" && git add "$intake") || log_fail "TEST-3916: git add failed"
    if [[ "$with" == companion ]]; then
      printf '# notes\nmore\n' > "$d/docs/notes.md"
      (cd "$d" && git add docs/notes.md) || log_fail "TEST-3916: git add failed"
    fi
    ec=0
    (cd "$d" && git commit -qm "docs: flip the intake (spec open)" > a.out 2>&1) || ec=$?
    [[ "$ec" != 0 ]] || log_fail "TEST-3916: ($with) a done-flip of a quoted name with an open linked spec must abort the commit under enforce: $(cat "$d/a.out")"
    grep -qF "close-gate: issue-5916 fails the close gate" "$d/a.out" || log_fail "TEST-3916: ($with) the abort must name issue-5916: $(cat "$d/a.out")"
    igs_spec "$d/docs/specs/SPEC-5916-linked.md" spec-5916 done requirement issue-5916
    (cd "$d" && git add docs/specs/SPEC-5916-linked.md) || log_fail "TEST-3916: git add failed"
    head_before="$(git -C "$d" rev-parse HEAD)"
    ec=0
    (cd "$d" && git commit -qm "docs: flip the intake (spec reconciled)" > b.out 2>&1) || ec=$?
    [[ "$ec" == 0 ]] || log_fail "TEST-3916: ($with) a reconciled linked spec must let the commit through (got $ec): $(cat "$d/b.out")"
    [[ "$(git -C "$d" rev-parse HEAD)" != "$head_before" ]] || log_fail "TEST-3916: ($with) HEAD did not move"
    rm -rf "$d"
  done
  igs_release_root
  log_pass "The hook gates a done-flip of a doc whose name git quotes, alone and beside an ASCII doc (TEST-3916)"
}

test_3917_hook_lints_quoted_doc_name() {  # TEST-3917 / Spec-AC-03
  log_info "Test: the hook body-lints a doc whose name git quotes (TEST-3917)..."
  igs_own_root
  local d ec head_before doc
  doc="docs/specs/notes-$(printf '\303\274').md"
  d="$(prd_hook_repo prd-3917)"
  prd_dial "$d" 'body_lint: enforce'
  printf '# Notes\n\nText.\n</content>\n' > "$d/$doc"
  printf '# notes\n' > "$d/docs/notes.md"
  (cd "$d" && git add "$doc" docs/notes.md) || log_fail "TEST-3917: git add failed"
  git -C "$d" diff --cached --name-only | qgrep -qF '"docs/specs/notes-\303\274.md"' || log_fail "TEST-3917: git does not quote the fixture name, the case would not exercise the defect"
  ec=0
  (cd "$d" && git commit -qm "docs: notes with a stray tag" > a.out 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "TEST-3917: a stray closing tag in a quoted-name doc must abort the commit under body_lint enforce: $(cat "$d/a.out")"
  grep -qF "body-lint: $doc fails body lint" "$d/a.out" || log_fail "TEST-3917: the abort must name $doc: $(cat "$d/a.out")"
  printf '# Notes\n\nText.\n' > "$d/$doc"
  (cd "$d" && git add "$doc") || log_fail "TEST-3917: git add failed"
  head_before="$(git -C "$d" rev-parse HEAD)"
  ec=0
  (cd "$d" && git commit -qm "docs: notes" > b.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-3917: a clean quoted-name doc must commit (got $ec): $(cat "$d/b.out")"
  [[ "$(git -C "$d" rev-parse HEAD)" != "$head_before" ]] || log_fail "TEST-3917: HEAD did not move"
  rm -rf "$d"
  igs_release_root
  log_pass "The hook body-lints a doc whose name git quotes (TEST-3917)"
}

# --- index-schema-warning-prominence: a dropped doc is reported last, standing
# coverage gaps are summarised (TEST-4070 .. TEST-4074) -------------------------

# isp_doc <file> <id> <status>: a spec-typed doc with frontmatter and no AC table.
isp_doc() {
  printf -- '---\nid: %s\ntype: spec\nstatus: %s\nlinks:\n  pr: []\n---\n# Doc %s\n' "$2" "$3" "$2" > "$1"
}

# isp_fill <repo> [with-bogus] [with-nofm]: three coverage-gap docs (status legacy),
# optionally one unknown-status doc and one doc without frontmatter; docs are git-added.
isp_fill() {
  local d="$1" n
  mkdir -p "$d/docs/specs"
  for n in 1 2 3; do isp_doc "$d/docs/specs/SPEC-7${n}0-gap.md" "spec-isp-gap$n" legacy; done
  [[ " ${*:2} " == *" with-bogus "* ]] && isp_doc "$d/docs/specs/SPEC-740-bogus.md" spec-isp-bogus bogus
  [[ " ${*:2} " == *" with-nofm "* ]] && printf '# A legacy doc without frontmatter\n' > "$d/docs/specs/SPEC-750-nofm.md"
  (cd "$d" && git add docs) || log_fail "isp_fill: git add failed"
}

# isp_gen <repo> <out> <err> [flags]: runs the generator, prints its exit code.
isp_gen() {
  local d="$1" o="$2" e="$3" ec=0
  shift 3
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs "$@" > "$o" 2> "$e") || ec=$?
  printf '%s' "$ec"
}

# isp_line <file> <fixed-text>: first line number holding the text, or 0.
isp_line() {
  awk -v t="$2" 'index($0, t) { print NR; found = 1; exit } END { if (!found) print 0 }' "$1"
}

test_4070_dropped_doc_reported_last() {  # TEST-4070 / Spec-AC-01
  log_info "Test: a dropped doc is reported last on stderr (TEST-4070)..."
  igs_own_root
  local d ec n hdr gap leg
  d="$(setup_iso_repo isp-4070)"
  isp_fill "$d" with-bogus with-nofm
  ec="$(isp_gen "$d" "$d/o.txt" "$d/e.txt")"
  [[ "$ec" == 0 ]] || log_fail "TEST-4070: a default run must exit 0 (got $ec): $(cat "$d/e.txt")"
  awk 'NF' "$d/e.txt" > "$d/e.ne"
  n="$(wc -l < "$d/e.ne" | tr -d ' ')"
  [[ "$n" -ge 3 ]] || log_fail "TEST-4070: stderr too short: $(cat "$d/e.txt")"
  tail -n 3 "$d/e.ne" > "$d/e.last3"
  sed -n 1p "$d/e.last3" > "$d/l1"; sed -n 2p "$d/e.last3" > "$d/l2"; sed -n 3p "$d/e.last3" > "$d/l3"
  grep -qF "WARNING: 1 doc(s) DROPPED from docs/INDEX.md by schema violations" "$d/l1" || log_fail "TEST-4070: third-last non-empty line must be the DROPPED header: $(cat "$d/e.last3")"
  grep -qF "docs/specs/SPEC-740-bogus.md" "$d/l2" || log_fail "TEST-4070: second-last line must name the dropped doc path: $(cat "$d/e.last3")"
  grep -qF 'unknown frontmatter status "bogus"' "$d/l2" || log_fail "TEST-4070: second-last line must carry the reason: $(cat "$d/e.last3")"
  grep -qF "Fix:" "$d/l3" || log_fail "TEST-4070: last line must be the Fix line: $(cat "$d/e.last3")"
  grep -qF "docs/INDEX.violations.md" "$d/l3" || log_fail "TEST-4070: the Fix line must name docs/INDEX.violations.md: $(cat "$d/e.last3")"
  hdr="$(isp_line "$d/e.ne" "DROPPED")"
  gap="$(isp_line "$d/e.ne" "zero placement sections")"
  leg="$(isp_line "$d/e.ne" "warning(s):")"
  [[ "$gap" -gt 0 && "$leg" -gt 0 ]] || log_fail "TEST-4070: coverage-gap line and legacy list must be present: $(cat "$d/e.txt")"
  [[ "$hdr" -gt "$gap" && "$hdr" -gt "$leg" ]] || log_fail "TEST-4070: DROPPED header ($hdr) must follow the coverage line ($gap) and the legacy list ($leg): $(cat "$d/e.txt")"
  # negative control: no skipped doc, no DROPPED line
  rm -f "$d/docs/specs/SPEC-740-bogus.md"
  (cd "$d" && git rm -q --cached docs/specs/SPEC-740-bogus.md) || log_fail "TEST-4070: git rm failed"
  ec="$(isp_gen "$d" "$d/o2.txt" "$d/e2.txt")"
  [[ "$ec" == 0 ]] || log_fail "TEST-4070: control run must exit 0 (got $ec)"
  if grep -qF "DROPPED" "$d/e2.txt"; then log_fail "TEST-4070: no skipped doc must mean no DROPPED line: $(cat "$d/e2.txt")"; fi
  # one doc with two invalid Review-By rows is one dropped doc, with both reasons listed (PR #587 review)
  printf -- '---\nid: spec-isp-twobad\ntype: spec\nstatus: implementing\nlinks:\n  pr: []\n---\n# Two bad rows\n\n## Acceptance Criteria Status\n\n| Spec-AC | Description | Status | Evidence | Review-By | Notes |\n|---|---|---|---|---|---|\n| Spec-AC-01 | a | deferred | x | not-a-date | n |\n| Spec-AC-02 | b | deferred | x | also-not-a-date | n |\n' > "$d/docs/specs/SPEC-760-twobad.md"
  (cd "$d" && git add docs/specs/SPEC-760-twobad.md) || log_fail "TEST-4070: git add failed"
  ec="$(isp_gen "$d" "$d/o3.txt" "$d/e3.txt")"
  [[ "$ec" == 0 ]] || log_fail "TEST-4070: two-row run must exit 0 (got $ec)"
  grep -qF "WARNING: 1 doc(s) DROPPED" "$d/e3.txt" || log_fail "TEST-4070: two invalid rows in one doc must count one dropped doc: $(cat "$d/e3.txt")"
  n="$(grep -cF "SPEC-760-twobad.md: invalid Review-By" "$d/e3.txt" || true)"
  [[ "$n" == 2 ]] || log_fail "TEST-4070: both invalid Review-By reasons must be listed (got $n): $(cat "$d/e3.txt")"
  rm -rf "$d"
  igs_release_root
  log_pass "The dropped-doc block is the last stderr output and absent when no doc is dropped (TEST-4070)"
}

test_4071_coverage_gaps_summarised() {  # TEST-4071 / Spec-AC-02
  log_info "Test: standing coverage gaps are one summary line unless --verbose (TEST-4071)..."
  igs_own_root
  local d ec n n2 p
  d="$(setup_iso_repo isp-4071)"
  isp_fill "$d"
  ec="$(isp_gen "$d" "$d/o.txt" "$d/e.txt")"
  [[ "$ec" == 0 ]] || log_fail "TEST-4071: default run must exit 0 (got $ec): $(cat "$d/e.txt")"
  n="$(grep -cF "zero placement sections" "$d/e.txt" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-4071: exactly one zero-placement line expected (got $n): $(cat "$d/e.txt")"
  grep -F "zero placement sections" "$d/e.txt" > "$d/summary.txt"
  grep -qF -- "--verbose" "$d/summary.txt" || log_fail "TEST-4071: the summary line must name --verbose: $(cat "$d/summary.txt")"
  for p in SPEC-710-gap SPEC-720-gap SPEC-730-gap; do
    if grep -qF "$p" "$d/e.txt"; then log_fail "TEST-4071: default stderr must not name $p: $(cat "$d/e.txt")"; fi
  done
  ec="$(isp_gen "$d" "$d/o2.txt" "$d/e2.txt" --verbose)"
  [[ "$ec" == 0 ]] || log_fail "TEST-4071: --verbose run must exit 0 (got $ec)"
  for p in SPEC-710-gap SPEC-720-gap SPEC-730-gap; do
    grep -qF "$p" "$d/e2.txt" || log_fail "TEST-4071: --verbose stderr must name $p: $(cat "$d/e2.txt")"
  done
  rm -rf "$d"
  igs_release_root
  log_pass "Coverage gaps print one summary line by default and every doc with --verbose (TEST-4071)"
}

test_4072_bytes_and_strict_unchanged() {  # TEST-4072 / Spec-AC-03
  log_info "Test: --verbose leaves the index bytes alone and --strict still names every doc (TEST-4072)..."
  igs_own_root
  local d ec p
  d="$(setup_iso_repo isp-4072)"
  isp_fill "$d" with-bogus
  ec="$(isp_gen "$d" "$d/o1.txt" "$d/e1.txt")"
  [[ "$ec" == 0 ]] || log_fail "TEST-4072: default run must exit 0 (got $ec)"
  cp "$d/docs/INDEX.md" "$d/INDEX.default"; cp "$d/docs/INDEX.violations.md" "$d/VIOL.default"
  ec="$(isp_gen "$d" "$d/o2.txt" "$d/e2.txt" --verbose)"
  [[ "$ec" == 0 ]] || log_fail "TEST-4072: --verbose run must exit 0 (got $ec)"
  cmp -s "$d/docs/INDEX.md" "$d/INDEX.default" || log_fail "TEST-4072: INDEX.md bytes must not depend on --verbose"
  cmp -s "$d/docs/INDEX.violations.md" "$d/VIOL.default" || log_fail "TEST-4072: INDEX.violations.md bytes must not depend on --verbose"
  grep -qF "Coverage gaps" "$d/docs/INDEX.md" || log_fail "TEST-4072: INDEX.md must hold the Coverage gaps section"
  for p in SPEC-710-gap SPEC-720-gap SPEC-730-gap; do
    grep -qF "$p" "$d/docs/INDEX.md" || log_fail "TEST-4072: Coverage gaps must list $p"
  done
  # strict with the skipped doc and the gaps: exit 1 naming the doc
  ec="$(isp_gen "$d" "$d/o3.txt" "$d/e3.txt" --strict)"
  [[ "$ec" == 1 ]] || log_fail "TEST-4072: --strict with a skipped doc must exit 1 (got $ec)"
  grep -qF "SPEC-740-bogus.md" "$d/e3.txt" || log_fail "TEST-4072: --strict must name the skipped doc: $(cat "$d/e3.txt")"
  # strict with gaps only
  rm -f "$d/docs/specs/SPEC-740-bogus.md"
  (cd "$d" && git rm -q --cached docs/specs/SPEC-740-bogus.md) || log_fail "TEST-4072: git rm failed"
  ec="$(isp_gen "$d" "$d/o4.txt" "$d/e4.txt" --strict)"
  [[ "$ec" == 1 ]] || log_fail "TEST-4072: --strict with coverage gaps must exit 1 (got $ec)"
  for p in SPEC-710-gap SPEC-720-gap SPEC-730-gap; do
    grep -qF "$p" "$d/e4.txt" || log_fail "TEST-4072: --strict must name $p: $(cat "$d/e4.txt")"
  done
  rm -rf "$d"
  igs_release_root
  log_pass "--verbose does not change the written files and --strict still lists every offending doc (TEST-4072)"
}

test_4073_hook_shows_dropped_doc() {  # TEST-4073 / Spec-AC-04
  log_info "Test: the installed index hook shows the dropped doc after the coverage line (TEST-4073)..."
  igs_own_root
  local d ec hdr gap last p
  d="$(setup_spec0011_hook_repo isp-4073)"
  isp_fill "$d" with-bogus
  ec=0
  (cd "$d" && git commit -qm "docs: a dropped doc beside coverage gaps" > c.out 2>&1) || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-4073: the commit must succeed (got $ec): $(cat "$d/c.out")"
  hdr="$(isp_line "$d/c.out" "DROPPED")"
  gap="$(isp_line "$d/c.out" "zero placement sections")"
  [[ "$hdr" -gt 0 ]] || log_fail "TEST-4073: the commit output must hold the DROPPED header: $(cat "$d/c.out")"
  [[ "$gap" -gt 0 && "$hdr" -gt "$gap" ]] || log_fail "TEST-4073: DROPPED ($hdr) must follow the coverage line ($gap): $(cat "$d/c.out")"
  for p in SPEC-710-gap SPEC-720-gap SPEC-730-gap; do
    if grep -E "^[[:space:]]*- .*$p" "$d/c.out" > /dev/null; then log_fail "TEST-4073: the hook output must not list $p on its own line: $(cat "$d/c.out")"; fi
  done
  last="$(awk 'NF { l = $0 } END { print l }' "$d/c.out")"
  case "$last" in
    *"regenerated and staged"*) ;;
    *) log_fail "TEST-4073: the output must end with the regenerated and staged line (got: $last): $(cat "$d/c.out")" ;;
  esac
  rm -rf "$d"
  igs_release_root
  log_pass "The installed hook output carries the DROPPED block and ends with its own staged line (TEST-4073)"
}

test_4074_changelog_and_product_doc() {  # TEST-4074 / Spec-AC-05
  log_info "Test: one changelog heading and a product doc describing the block and --verbose (TEST-4074)..."
  local n doc="$PROJECT_ROOT/docs/product/docs-index-regeneration.md"
  # Release-tolerant: a release cut renames the entry heading to '## [vYYYY.MM.DD] — fix: ...'; exactly one heading either way.
  n="$(grep -cE '^## \[(unreleased|v[0-9]{4}\.[0-9]{2}\.[0-9]{2}[^]]*)\] — fix: a doc dropped from the docs index is reported last' "$PROJECT_ROOT/CHANGELOG.md" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-4074: CHANGELOG.md must hold exactly one heading for this fix, unreleased or released (got $n)"
  [[ -f "$doc" ]] || log_fail "TEST-4074: $doc is missing"
  grep -qF "DROPPED" "$doc" || log_fail "TEST-4074: the product doc must describe the DROPPED block"
  grep -qF -- "--verbose" "$doc" || log_fail "TEST-4074: the product doc must name --verbose"
  log_pass "CHANGELOG heading and product doc are in place (TEST-4074)"
}

# test-infra-p2-fixes D6 — a scanned document that vanishes between the scan
# and its read degrades to a NOTE; the verdict is the one the run gives when
# the file was never there.
test_4136_vanished_doc_degrades() {  # TEST-4136 / Spec-AC-07
  log_info "Test: a doc that vanishes mid-scan is skipped with a NOTE, same exit code, no ENOENT (TEST-4136)..."
  igs_own_root
  local d base_rc=0 van_rc=0 pre
  d="$(setup_iso_repo v4136)"
  mkdir -p "$d/docs/issues"
  printf 'legacy_until_date: 2020-01-01\nstale_after_days: 90\nscan_exclude: []\nbacklog_globs: []\nclose_gate: report-only\ndoc_number_guard: report-only\nprotected_paths_l3: []\n' > "$d/docs/ai/docs-audit.yaml"
  : > "$d/docs/ai/EVENTS.jsonl"
  printf -- '---\nid: issue-v4136-keep\ntype: issue\nstatus: draft\nlinks:\n  pr: []\n---\n# Keep\n' > "$d/docs/issues/ISSUE-DRAFT-keep.md"
  (cd "$d" && git add -A && git commit -qm base) || log_fail "TEST-4136: fixture commit failed"
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --no-event) > "$d/base.out" 2> "$d/base.err" || base_rc=$?
  # plant the draft that will vanish; a preload unlinks it on its first read
  printf -- '---\nid: issue-v4136-gone\ntype: issue\nstatus: draft\nlinks:\n  pr: []\n---\n# Gone\n' > "$d/docs/issues/ISSUE-DRAFT-gone.md"
  pre="$d/vanish-preload.mjs"
  cat > "$pre" <<'JS'
import { createRequire } from 'node:module';
const fs = createRequire(import.meta.url)('node:fs');
const real = fs.readFileSync;
let armed = true;
fs.readFileSync = function (p, ...rest) {
  if (armed && typeof p === 'string' && p.endsWith('ISSUE-DRAFT-gone.md')) {
    armed = false;
    fs.unlinkSync(p);
  }
  return real.call(this, p, ...rest);
};
JS
  (cd "$d" && node --import "$pre" .aai/scripts/docs-audit.mjs --check --no-event) > "$d/van.out" 2> "$d/van.err" || van_rc=$?
  [[ -f "$d/docs/issues/ISSUE-DRAFT-gone.md" ]] && log_fail "TEST-4136: setup invalid - the preload did not remove the planted draft"
  [[ "$van_rc" == "$base_rc" ]] || log_fail "TEST-4136: exit code must equal the run without the file (base $base_rc, vanished $van_rc): $(head -c 400 "$d/van.err")"
  grep -qF "NOTE: vanished during the scan" "$d/van.out" || log_fail "TEST-4136: stdout must carry the NOTE line: $(head -c 400 "$d/van.out") / $(head -c 400 "$d/van.err")"
  grep -qF "ISSUE-DRAFT-gone.md" "$d/van.out" || log_fail "TEST-4136: the NOTE must name the vanished file"
  if grep -qF "ENOENT" "$d/van.out" "$d/van.err"; then log_fail "TEST-4136: no ENOENT error may be printed: $(head -c 400 "$d/van.err")"; fi
  if grep -qF "vanished" "$d/base.out"; then log_fail "TEST-4136: the baseline run must carry no NOTE"; fi
  rm -rf "$d"
  igs_release_root
  log_pass "A vanished doc degrades to a NOTE and the verdict is unchanged (TEST-4136)"
}

# test-infra-p2-fixes D7 - a selected arm replays its setup steps and declared
# producers, so a fixture-dependent arm runs alone. Nested selector runs of this
# suite, each in its own fixture.
test_4137_selected_arm_replays_its_setup() {  # TEST-4137 / Spec-AC-08
  log_info "Test: a single selected arm replays its setup steps and producers (TEST-4137)..."
  igs_own_root
  local d="$TEST_DIR/n4137" fn rc
  mkdir -p "$d"
  for fn in test_drift_verdicts test_reviewby_literals; do
    rc=0
    env -u AAI_ROLE bash "$SUITE_FILE" "$fn" > "$d/$fn.out" 2> "$d/$fn.err" || rc=$?
    [[ "$rc" == "0" ]] || log_fail "TEST-4137: selecting $fn must exit 0, got $rc: $(head -c 300 "$d/$fn.out") / $(head -c 300 "$d/$fn.err")"
  done
  grep -qF "All drift verdicts correct" "$d/test_drift_verdicts.out" \
    || log_fail "TEST-4137: the drift run must print the test_drift_verdicts pass text"
  grep -qF "Review-By literals and combos accepted" "$d/test_reviewby_literals.out" \
    || log_fail "TEST-4137: the review-by run must print the test_reviewby_literals pass text"
  if grep -qF "Report-only mode is lenient" "$d/test_drift_verdicts.out"; then
    log_fail "TEST-4137: the drift run must not run test_report_only_without_config"
  fi
  if grep -qF "Testing $TEST_NAME skill" "$d/test_drift_verdicts.out" || grep -qF "All $TEST_NAME tests passed" "$d/test_drift_verdicts.out"; then
    log_fail "TEST-4137: a selected run must not print the full-suite banner"
  fi
  rc=0
  env -u AAI_ROLE bash "$SUITE_FILE" test_no_such_arm_4137 > "$d/undef.out" 2> "$d/undef.err" || rc=$?
  [[ "$rc" == "2" ]] || log_fail "TEST-4137: an undefined name must exit 2, got $rc"
  grep -qF "unknown test function" "$d/undef.err" || log_fail "TEST-4137: an undefined name must say unknown test function"
  rc=0
  env -u AAI_ROLE bash "$SUITE_FILE" "" > "$d/empty.out" 2> "$d/empty.err" || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-4137: an empty selector must be a hard failure"
  rm -rf "$d"
  igs_release_root
  log_pass "A selected arm replays its setup steps and declared producers; unknown and empty selectors fail (TEST-4137)"
}

# --- docs-index-missing-status-warning: a scanned doc without a status key ----
# (TEST-9401, TEST-9402)

# msd_fill <repo> [with-status]: one tracked docs/releases/notes.md whose
# frontmatter has an id and no status key, or (with-status) `status: draft`.
msd_fill() {
  local d="$1" mode="${2:-}"
  mkdir -p "$d/docs/releases"
  if [[ "$mode" == "with-status" ]]; then
    printf -- '---\nid: release-notes-one\nstatus: draft\n---\n# Release notes\n' > "$d/docs/releases/notes.md"
  else
    printf -- '---\nid: release-notes-one\n---\n# Release notes\n' > "$d/docs/releases/notes.md"
  fi
  (cd "$d" && git add docs) || log_fail "msd_fill: git add failed"
}

# msd_expected_line <repo>: the D2 warning for docs/releases/notes.md, its
# allowed values read from the fixture's own DOC_STATUS_ENUM.
msd_expected_line() {
  local allowed
  allowed="$(node -e 'import(require("node:url").pathToFileURL(process.argv[1]).href).then((m) => process.stdout.write([...m.DOC_STATUS_ENUM].join(", ")));' "$1/.aai/scripts/lib/docs-model.mjs")" \
    || log_fail "msd_expected_line: could not read DOC_STATUS_ENUM"
  [[ -n "$allowed" ]] || log_fail "msd_expected_line: empty DOC_STATUS_ENUM"
  printf 'no frontmatter status (indexed as draft): docs/releases/notes.md — add a status: line with one of %s' "$allowed"
}

test_9401_missing_status_warns() {  # TEST-9401 / Spec-AC-01
  log_info "Test: a scanned doc without a status key is warned about in both modes (TEST-9401)..."
  igs_own_root
  local d ec want
  d="$(setup_iso_repo msd-9401)"
  msd_fill "$d"
  want="$(msd_expected_line "$d")"
  ec="$(isp_gen "$d" "$d/o.txt" "$d/e.txt")"
  [[ "$ec" == 0 ]] || log_fail "TEST-9401: a default run must exit 0 (got $ec): $(head -c 600 "$d/e.txt")"
  grep -qF -- "$want" "$d/e.txt" || log_fail "TEST-9401: default stderr must carry the missing-status warning: $(head -c 600 "$d/e.txt")"
  ec="$(isp_gen "$d" "$d/o2.txt" "$d/e2.txt" --strict)"
  [[ "$ec" == 0 ]] || log_fail "TEST-9401: a --strict run must exit 0 (got $ec): $(head -c 600 "$d/e2.txt")"
  grep -qF -- "$want" "$d/e2.txt" || log_fail "TEST-9401: --strict stderr must carry the missing-status warning: $(head -c 600 "$d/e2.txt")"
  rm -rf "${d:?}"
  igs_release_root
  log_pass "A doc without a status key is warned about, with its path and the allowed values, with and without --strict (TEST-9401)"
}

test_9402_missing_status_violations() {  # TEST-9402 / Spec-AC-02, Spec-AC-03
  log_info "Test: a doc without a status key is listed in INDEX.violations.md, placement and exit code unchanged (TEST-9402)..."
  igs_own_root
  local d mode ec_a ec_b viol drafts
  d="$(setup_iso_repo msd-9402)"
  viol="$d/docs/INDEX.violations.md"
  msd_fill "$d"
  for mode in default strict; do
    if [[ "$mode" == strict ]]; then ec_a="$(isp_gen "$d" "$d/o-$mode.txt" "$d/e-$mode.txt" --strict)"
    else ec_a="$(isp_gen "$d" "$d/o-$mode.txt" "$d/e-$mode.txt")"; fi
    printf '%s' "$ec_a" > "$d/ec-nostatus-$mode"
    [[ -f "$viol" ]] || log_fail "TEST-9402 ($mode): docs/INDEX.violations.md must be written: $(head -c 600 "$d/e-$mode.txt")"
    grep -qxF '## Missing frontmatter status (indexed as draft)' "$viol" || log_fail "TEST-9402 ($mode): the violations file must carry the missing-status heading: $(head -c 600 "$viol")"
    grep -qxF -- '- docs/releases/notes.md' "$viol" || log_fail "TEST-9402 ($mode): the violations file must list docs/releases/notes.md: $(head -c 600 "$viol")"
    drafts="$(awk '/^## Drafts /{on=1; next} /^## /{on=0} on' "$d/docs/INDEX.md")"
    [[ "$drafts" == *"| release-notes-one | releases | docs/releases/notes.md |"* ]] || log_fail "TEST-9402 ($mode): the doc must stay in the Drafts table: $drafts"
    cp "$d/docs/INDEX.md" "$d/index-nostatus-$mode.md"
  done
  # Explicit status: draft is the control (Spec-AC-03) and the placement baseline.
  msd_fill "$d" with-status
  for mode in default strict; do
    if [[ "$mode" == strict ]]; then ec_b="$(isp_gen "$d" "$d/o2-$mode.txt" "$d/e2-$mode.txt" --strict)"
    else ec_b="$(isp_gen "$d" "$d/o2-$mode.txt" "$d/e2-$mode.txt")"; fi
    [[ "$ec_b" == "$(cat "$d/ec-nostatus-$mode")" ]] || log_fail "TEST-9402 ($mode): exit code must not change (no status $(cat "$d/ec-nostatus-$mode"), status draft $ec_b)"
    if grep -qF 'no frontmatter status' "$d/e2-$mode.txt"; then log_fail "TEST-9402 ($mode): an explicit status: draft must not warn: $(head -c 600 "$d/e2-$mode.txt")"; fi
    [[ ! -e "$viol" ]] || log_fail "TEST-9402 ($mode): an explicit status: draft must leave no violations file: $(head -c 600 "$viol")"
    if ! cmp -s "$d/docs/INDEX.md" "$d/index-nostatus-$mode.md"; then
      diff "$d/index-nostatus-$mode.md" "$d/docs/INDEX.md" > "$d/index-$mode.diff" || true
      log_fail "TEST-9402 ($mode): docs/INDEX.md must be byte-identical with and without the status key: $(head -c 600 "$d/index-$mode.diff")"
    fi
  done
  rm -rf "${d:?}"
  igs_release_root
  log_pass "A doc without a status key is listed in INDEX.violations.md; index bytes and exit codes equal the status: draft run (TEST-9402)"
}

# The no-argument run order (D7 of test-infra-p2-fixes). One entry per line,
# two-space indented, so docs_audit_main_names reads it. main() iterates it and
# da_replay_setup replays the setup entries that precede a selected arm.
DA_MAIN_STEPS=(
  test_broken_refs_selector_isolates
  check_deps
  test_change0007_lint_body_node
  test_2208_closeout_node
  setup_fixture
  test_1350_bare_ac_status_words_are_checked
  test_report_only_without_config
  test_strict_path_intake_gate
  write_config
  test_orphan_split
  test_drift_verdicts
  test_events_emission
  test_quick_mode
  test_index_sections_and_idempotence
  test_compound_ids_and_frozen_markers
  test_reviewby_literals
  test_uncommitted_doc_not_punished
  test_type_validation
  test_orphan_suggested_id
  test_classification_listing
  test_reviewby_actor_method
  test_events_parent_subref_boundary
  test_plan_scan_mode
  test_suggested_multi_ids
  test_category_prefix_scope
  test_index_legacy_autoskip
  test_skill_prompt_modes
  setup_closeout_fixture
  test_closeout_read_only
  test_closeout_report_only_gate
  setup_rollout_fixture
  test_rollout_progress_partial
  test_rollout_progress_summary_line
  test_rollout_report_only
  setup_spec0006_opendecision_fixture
  test_spec0006_deferred_whole_doc_section
  test_spec0006_zero_section_strict_fatal
  test_spec0006_zero_section_degrade_report
  test_spec0006_no_double_listing_idempotent
  test_spec0006_close_policy_prose
  test_spec0006_open_decision_guard
  test_issue0001_frontmatter_crlf_tolerance
  test_issue0001_actable_crlf_tolerance
  test_issue0001_crlf_corpus_buckets
  test_issue0001_gitattributes
  test_issue0001_legacy_ratio_guard
  test_issue0001_posix_helper
  test_spec0010_committed_index_idempotent
  test_spec0010_index_git_state_invariant
  test_spec0010_audit_companion_gitignored
  test_spec0010_ac_row_level_not_whole_doc
  test_spec0010_ac_qualifier_normalized
  test_spec0010_ac_genuine_invalid_flagged_both
  test_spec0011_gate_missing_table
  test_spec0011_gate_fail_conditions
  test_spec0011_gate_pass_and_unknown
  test_spec0011_nearmiss_evidence_column
  test_spec0011_nearmiss_both_surfaces
  test_idxviolations_terminal_exemption
  test_spec0011_review_claim_unbacked
  test_spec0011_review_claim_backed
  test_spec0011_event_types
  test_spec0011_missing_close_telemetry
  test_spec0011_closeout_prompts_wired
  test_spec0011_config_close_gate
  test_spec0011_hook_close_gate
  test_spec0011_hook_parity_grep
  test_spec0011_read_only
  test_spec0011_gate_honors_config_review_by_methods
  test_spec0011_hook_gates_staged_not_worktree
  test_spec0011_work_item_closed_requires_fields
  test_spec0011_review_artifact_boundary
  # issue-gate-via-spec: invoked with a trailing comment like TEST-3742 above -
  # TEST-2307 pins the bare-name main list to its baseline commit. TEST-3807 and
  # TEST-3808 read real-tree files; suite-map.yaml lists the issue, spec and
  # product doc files under the aai-docs-audit input closure.
  test_3801_intake_gates_via_linked_spec  # issue-gate-via-spec
  test_3802_failing_linked_spec_decides  # issue-gate-via-spec
  test_3803_intake_without_table_or_spec_fails  # issue-gate-via-spec
  test_3804_specs_and_own_tables_unchanged  # issue-gate-via-spec
  test_3805_gate_file_copy_resolves_identity  # issue-gate-via-spec
  test_3806_hook_gates_intake_done_flip  # issue-gate-via-spec
  test_3807_real_issue_docs_gate_via_specs  # issue-gate-via-spec
  test_3808_changelog_and_product_doc  # issue-gate-via-spec
  test_3809_unfinished_rollout_keeps_reason  # issue-gate-via-spec
  test_3810_path_link_lean_and_own_reasons  # issue-gate-via-spec
  test_3811_unparseable_own_table_never_delegates  # issue-gate-via-spec
  test_3812_unrecognised_own_table_never_delegates  # issue-gate-via-spec
  test_3860_staged_gate_reads_index_spec  # hook-gate-staged-content
  test_3861_staged_gate_head_fallback  # hook-gate-staged-content
  test_3862_staged_usage_and_non_git  # hook-gate-staged-content
  test_3863_hook_gates_staged_linked_spec  # hook-gate-staged-content
  test_3869_staged_rename_drops_head_copy  # hook-gate-staged-content
  test_3870_staged_config_from_index  # hook-gate-staged-content
  test_3915_staged_gate_skips_deleted_spec  # precommit-residual-defects
  test_3916_hook_gates_quoted_doc_name  # precommit-residual-defects
  test_3917_hook_lints_quoted_doc_name  # precommit-residual-defects
  test_536_unparseable_ac_table_shape
  test_582_status_vocabulary_scoped_to_spec_ac_col
  test_538_duplicate_ac_id_multiplicity
  test_554_index_tracked_only
  test_576_tracked_but_vanished_is_skipped_not_crashed
  test_581_stat_error_other_than_enoent_is_never_swallowed
  test_559_posix_predicate_infra_exit
  test_change0007_lint_stray_markup
  test_change0007_lint_promotion_pair
  test_change0007_lint_body_file_predicate
  test_change0007_hook_body_lint
  test_change0007_hook_config_staged
  test_change0007_hook_space_filename
  test_index_continue_on_error
  test_change0012_gate_slug_draft
  test_change0012_draft_scanned_nonvacuous
  test_change0012_gate_resolution_order
  test_change0012_gate_ambiguous_id
  test_change0012_allocation_durability
  test_l1gate_lean_gate_pass
  test_l1gate_done_lean_clean
  test_l1gate_l2_regression
  test_l1gate_done_drift_pipe_drop
  test_gateac_done_drift_canonical_pipe_drop
  test_gateac_issue330_crosscheck
  test_delta3_provenance_drift
  test_delta3_empty_canonical_control
  test_false_open  # Post-baseline case; TEST-2307 pins the bare-name list.
  test_change0027_delivery_commit_flags
  test_change0027_intake_only_not_flagged
  test_change0027_nondelivery_mentions_not_flagged
  test_change0027_sibling_numbered_boundary
  test_change0027_sibling_slug_boundary
  test_change0027_ac_evidence_event_flags
  test_change0027_ac_table_signal
  test_change0027_digest_and_event
  test_change0027_precedence_over_stale
  test_change0027_frozen_draft_probe
  test_change0027_ac_table_tdd_log_only_not_flagged
  test_change0027_index_seam
  test_change0027_quick_mode_skips_probe
  test_change0027_doc_surfaces_mention_false_open
  test_umbrella_marker_suppresses_visibly
  test_docsaicanon_classes
  test_change0028_mixed_cell_git_hash_flags
  test_change0028_mixed_cell_pr_ref_flags
  test_change0028_mixed_cell_prose_not_flagged
  test_change0028_mixed_cell_unresolvable_hash_not_flagged
  test_change0028_spec0039_verbatim_replica_not_flagged
  test_change0028_arm_b_fileid_ac_evidence_flags
  test_change0028_arm_b_inflight_discriminator_guard
  test_change0028_arm_c_work_item_closed_flags
  test_change0028_userguide_mentions_work_item_closed
  test_fometrics_flush_arm
  # TEST-3742: invoked with a trailing comment on purpose - TEST-2307 pins the
  # bare-name main list to the baseline commit, so a bare new name would read as
  # an unbaselined case; check-test-registration.mjs still sees the live call.
  test_3742_recovery_line_is_not_delivery_evidence  # recover-archived-state-runs
  test_fometrics_supersession
  test_fometrics_supersession_delivery_arms
  test_3379_talk_about_a_reopened_document
  test_3380_delivery_after_a_reopen_is_found
  test_3386_five_old_follow_ups_docs
  setup_dupid_fixture
  test_spec0057_duplicate_id_flagged
  test_spec0057_check_exit_code_unchanged
  setup_dupid_clean_fixture
  test_spec0057_no_false_positive
  test_pdci_validation_gate_delegation
  test_pdci_gate_characterization_temporal_gap
  test_histmap_corpus_equivalence
  test_histmap_one_git_call_per_audit
  test_histmap_rename_needs_no_renames
  test_histmap_no_history_yields_null
  test_histmap_first_commit_date_still_exported
  test_idmention_542_one_call_and_correct_dates
  test_acflip_delivery_citation_flags
  test_acflip_deferred_table_clean
  test_acflip_close_end_state_clean
  test_acflip_predicate_agrees_with_check
  test_acflip_remediation_is_reachable
  test_441_untracked_new_doc_passes_genuine_drift_still_fails
  test_broken_refs_source_missing
  test_broken_refs_both_clean_is_zero
  test_broken_refs_ac_notes_still_counted
  test_broken_refs_non_paths_ignored
  test_broken_refs_dedup_per_file
  test_broken_refs_one_signal
  test_broken_refs_excluded_trees
  test_broken_refs_closed_root_set
  test_broken_refs_services_root
  test_broken_refs_untracked_skipped
  test_broken_refs_nongit_note
  test_broken_refs_vanished_tracked_skipped
  test_broken_refs_generator_companions_ignored
  test_broken_refs_retired_draft_not_a_row
  test_2202_live_audit_memo
  test_2203_live_audit_verify_mode
  test_2204_live_index_pair_restores
  test_2205_committed_index_staleness_survives
  test_2206_no_direct_live_corpus_launch
  test_2201_speed_note_profile
  test_2210_speed_note_measurement
  test_2211_migration_map_owners
  test_2306_engine_input_closure
  test_2307_case_inventory_partition
  test_2308_gate_node
  test_2301_split_note_inventory
  test_2309_gate_batch_measurement
  test_2304_content_suite_fails_on_planted_orphan
  test_4070_dropped_doc_reported_last  # index-schema-warning-prominence
  test_4071_coverage_gaps_summarised  # index-schema-warning-prominence
  test_4072_bytes_and_strict_unchanged  # index-schema-warning-prominence
  test_4073_hook_shows_dropped_doc  # index-schema-warning-prominence
  test_4074_changelog_and_product_doc  # index-schema-warning-prominence
  test_4136_vanished_doc_degrades  # test-infra-p2-fixes
  test_4137_selected_arm_replays_its_setup  # test-infra-p2-fixes
  test_9401_missing_status_warns  # docs-index-missing-status-warning
  test_9402_missing_status_violations  # docs-index-missing-status-warning
)

# Producer arms: a selected arm that reads another arm's output names that arm
# here, so the selector runs it after the setup steps and before the arm. One
# case entry per fixture-dependent arm; no other arm is run (a full-prefix
# replay would run every earlier arm, the confound the selector exists to avoid).
da_prereqs_of() {
  case "$1" in
    test_drift_verdicts) echo test_orphan_split ;;
    test_quick_mode) echo test_events_emission ;;
    test_classification_listing) echo test_compound_ids_and_frozen_markers ;;
  esac
}

# Run, in DA_MAIN_STEPS order, every setup step positioned before $1 plus the
# producer arms da_prereqs_of names. A function absent from DA_MAIN_STEPS (a
# helper-invoked case) replays nothing and is called bare.
da_replay_setup() {
  local fn="$1" step p producers listed=0
  producers="$(da_prereqs_of "$fn")"
  for step in "${DA_MAIN_STEPS[@]}"; do
    if [[ "$step" == "$fn" ]]; then listed=1; fi
  done
  [[ "$listed" == "1" ]] || return 0
  for step in "${DA_MAIN_STEPS[@]}"; do
    if [[ "$step" == "$fn" ]]; then break; fi
    case "$step" in
      check_deps|write_config|setup_*) "$step" ;;
      *) for p in $producers; do
           if [[ "$step" == "$p" ]]; then "$step"; fi
         done ;;
    esac
  done
}

da_run_selected() {
  local fn="$1"
  declare -F "$fn" >/dev/null || { echo "FAIL: unknown test function: $fn" >&2; exit 2; }
  da_replay_setup "$fn"
  "$fn"
}

main() {
  if [[ $# -gt 0 ]]; then
    da_run_selected "$1"
    return
  fi
  echo "Testing $TEST_NAME skill (engine + fixtures)"
  local step
  for step in "${DA_MAIN_STEPS[@]}"; do
    "$step"
  done
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

# Allow sourcing for isolated per-test execution (TDD RED/GREEN evidence);
# run the full suite only when invoked directly.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
