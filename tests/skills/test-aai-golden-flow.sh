#!/usr/bin/env bash
#
# test-aai-golden-flow.sh — the deterministic downstream golden flow and the
# route-independent "nothing left behind" gate
# (ref simple-and-friendly-to-use / SPEC-0172-spec-simple-and-friendly-to-use,
# TEST-001..007).
#
# Covers .aai/scripts/golden-flow.mjs (builds a fresh downstream target from
# tests/fixtures/target-project + aai-sync.sh, drives one feature ride and one
# bug-fix ride through the ride's own CLIs with stdin closed and a per-step
# timeout, appends ONE record line, `--diff` compares the last two) and
# .aai/scripts/nothing-left-behind.mjs (four classes: git status, docs-audit
# strict, the ride's own intake+spec status, self-referential open follow-ups).
#
#   TEST-001  full run under env -i: exit 0; steps_failed 0, questions_asked 0,
#             files_left 0, docs_open 0; intake docs read status: done; main
#             carries the merge and close commits
#   TEST-002  seam S1: origin is bare with HEAD on refs/heads/main; every step's
#             command path starts with the fixture root, never this checkout
#   TEST-003  --steps-from with a stdin-reading step and an exit-3 step: exit 1,
#             `questions` lists both with command, exit code, output text; a
#             step that outlives its timeout is recorded as timed out
#   TEST-004  gate, five arms: CLEAN exits 0; untracked file, false-open doc,
#             draft intake for a merged ref, open ceremony follow-up each exit 1
#             ALONE and are named under the right class; --json counts match
#   TEST-005  the class-4 id-prefix rule is a closed list: a ceremony-subject id
#             (fu-close-*) IS counted; fu-amend-* and fu-gate-* are NOT, however
#             they are worded; another ref_id is ignored
#   TEST-006  the record's three gate fields equal the gate's --json on the same
#             fixture (mutation: a planted untracked file moves files_left to 1
#             in both); SKILL_PR names the gate after the close ceremony and
#             before the push, and says STOP
#   TEST-007  two runs append two lines and the first stays byte-identical;
#             every named field present; --diff exits 0 on equal counts and 1
#             when a planted second run raised files_left; tokens_median_last10
#             is null without --metrics and 1640003 on a fixture ledger of ten
#   TEST-008  the terminal doc-status set and the docs EXCLUDE_DIRS list each
#             live in exactly ONE file (lib/docs-model.mjs, lib/docs-audit-core.mjs),
#             the gate imports both, and it obeys them: `status: current` is
#             terminal and a doc under docs/templates/ is invisible; and the
#             ceremony-subject prefix list lives only in nothing-left-behind.mjs
#
# Every fixture lives under one mktemp root (HAZ-SCRATCH); every path is
# asserted non-empty and absolute before a `cd` or a `-C` (HAZ-CD); the flow
# is never pointed at this checkout's .git.
#
# Usage:
#   bash tests/skills/test-aai-golden-flow.sh              # all tests
#   bash tests/skills/test-aai-golden-flow.sh test_004_gate_five_arms
#
# Exit codes: 0 all passed; 1 a test failed; 42 skipped (missing deps).

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-golden-flow"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
FLOW="$PROJECT_ROOT/.aai/scripts/golden-flow.mjs"
GATE="$PROJECT_ROOT/.aai/scripts/nothing-left-behind.mjs"
FOLLOW_UPS="$PROJECT_ROOT/.aai/scripts/follow-ups.mjs"
APPEND_LOCK_MJS="$PROJECT_ROOT/.aai/scripts/lib/append-lock.mjs"
APPEND_EVENT="$PROJECT_ROOT/.aai/scripts/append-event.mjs"
SKILL_PR="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"

TEST_DIR=""
cleanup() {
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then
    rm -rf "$TEST_DIR"
  fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

# abs_nonempty <path> <label> — HAZ-CD: refuse an empty or relative path
# before it reaches a `cd`, a `-C`, or an `rm -rf`.
abs_nonempty() {
  local p="$1" label="$2"
  [[ -n "$p" ]] || log_fail "$label: path is empty"
  case "$p" in /*) ;; *) log_fail "$label: path is not absolute: $p" ;; esac
}

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  [[ -f "$FOLLOW_UPS" ]] || log_fail "follow-ups.mjs not found: $FOLLOW_UPS"
  [[ -f "$APPEND_EVENT" ]] || log_fail "append-event.mjs not found: $APPEND_EVENT"
  # FLOW and GATE are deliberately NOT required here: TEST-004 and TEST-007
  # RED while the scripts are absent (script-absent RED, stored under docs/ai/tdd/).
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-golden-flow.XXXXXX")"
  abs_nonempty "$TEST_DIR" "TEST_DIR"
  # macOS exports TMPDIR with a trailing slash, so mktemp yields a `//` path;
  # the flow normalizes its --out, so every path this suite compares against
  # the flow's own (origin URL, steps.log) must be normalized the same way.
  TEST_DIR="$(cd "$TEST_DIR" && pwd)"
  log_pass "Dependencies checked"
}

# json_field <file> <js-expression over the LAST JSON line as `r`> — prints
# the value; a pipe-free node read so an assertion never dies on its payload.
json_field() {
  local file="$1" expr="$2"
  node -e '
    const fs = require("node:fs");
    const lines = fs.readFileSync(process.argv[1], "utf8").split("\n").filter(l => l.trim());
    const r = JSON.parse(lines[lines.length - 1]);
    const v = (new Function("r", "return (" + process.argv[2] + ")"))(r);
    process.stdout.write(v === null ? "null" : typeof v === "object" ? JSON.stringify(v) : String(v));
  ' "$file" "$expr"
}

# --- gate fixture builders --------------------------------------------------

# new_gate_repo <name> <slug> <intake_status> <spec_status> -> prints the repo
# path. A throwaway git repo with an intake CHANGE doc (frontmatter id = slug),
# a spec linked to it, an enforced docs-audit.yaml, empty EVENTS + decisions
# ledgers, one commit, and a bare origin whose HEAD is refs/heads/main.
new_gate_repo() {
  local name="$1" slug="$2" intake_status="$3" spec_status="$4"
  local dir="$TEST_DIR/$name"
  abs_nonempty "$dir" "new_gate_repo dir"
  mkdir -p "$dir/docs/issues" "$dir/docs/specs" "$dir/docs/ai"
  : > "$dir/docs/ai/EVENTS.jsonl"
  : > "$dir/docs/ai/decisions.jsonl"
  cat > "$dir/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2020-01-01
stale_after_days: 90
scan_exclude: []
backlog_globs: []
close_gate: report-only
doc_number_guard: report-only
protected_paths_l3: []
YAML
  write_gate_change_doc "$dir/docs/issues/CHANGE-DRAFT-$slug.md" "$slug" "$intake_status"
  write_gate_spec_doc "$dir/docs/specs/SPEC-DRAFT-spec-$slug.md" "spec-$slug" "$spec_status" "docs/issues/CHANGE-DRAFT-$slug.md"
  git init -q "$dir"
  git -C "$dir" symbolic-ref HEAD refs/heads/main
  git -C "$dir" config user.email gate@example.com
  git -C "$dir" config user.name gate
  git -C "$dir" add -A
  # A done doc needs delivery evidence docs-audit can see (a commit naming the
  # id + a terminal evidenced AC table, written by write_gate_spec_doc), else
  # the audit names it probable-false-done and the CLEAN arm is unreachable.
  git -C "$dir" commit -q -m "init fixture: deliver $slug (spec-$slug)"
  local remote="$TEST_DIR/$name-origin.git"
  git init -q --bare "$remote"
  git -C "$remote" symbolic-ref HEAD refs/heads/main
  git -C "$dir" remote add origin "$remote"
  git -C "$dir" push -q origin HEAD:refs/heads/main
  git -C "$dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  echo "$dir"
}

write_gate_change_doc() {
  local path="$1" id="$2" status="$3"
  cat > "$path" <<EOF
---
id: $id
type: change
status: $status
links:
  pr: []
  commits: []
---

# Change — Fixture $id

## Summary
- gate fixture doc.

## Motivation / Business Value
- n/a

## Scope
- In scope: fixture only.
- Out of scope: everything else.

## Affected Area
- test fixture.

## Desired Behavior (To-Be)
- n/a

## Acceptance Criteria
- AC-001: fixture.

## Verification
- n/a

## Constraints / Risks
- n/a

## Notes
- ephemeral fixture.
EOF
}

write_gate_spec_doc() {
  local path="$1" id="$2" status="$3" req="$4"
  local ac_status="planned" ac_evidence="—" test_status="pending"
  if [[ "$status" == "done" ]]; then ac_status="done"; ac_evidence="commit init fixture"; test_status="green"; fi
  cat > "$path" <<EOF
---
id: $id
type: spec
number: null
status: $status
ceremony_level: 1
links:
  requirement: $req
  rfc: null
  pr: []
  commits: []
---

# SPEC — Fixture $id

SPEC-FROZEN: true

## Implementation strategy
- Strategy: loop
- Rationale: fixture.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | fixture     | $ac_status | $ac_evidence | — | — |

## Test Plan

| Test ID  | Spec-AC    | Type | File path | Description | Status |
|----------|------------|------|-----------|-------------|--------|
| TEST-001 | Spec-AC-01 | unit | n/a       | fixture     | $test_status |
EOF
}

# write_gate_state_focus <repo> <ref_id> — a minimal docs/ai/STATE.yaml
# carrying only current_focus.ref_id, the field close-ceremony-sweep
# Spec-AC-02's cross-check reads (D5: read-only, never written by the gate).
write_gate_state_focus() {
  local repo="$1" ref_id="$2"
  mkdir -p "$repo/docs/ai"
  cat > "$repo/docs/ai/STATE.yaml" <<YAML
project_status: active
current_focus:
  type: intake_change
  ref_id: $ref_id
  primary_path: null
YAML
}

# run_gate <repo> <slug> [extra flags...] — runs the gate with cwd=repo;
# captures stdout+stderr to $OUT and the exit code to $CODE.
run_gate() {
  local repo="$1" slug="$2"; shift 2
  abs_nonempty "$repo" "run_gate repo"
  CODE=0
  OUT="$(node "$GATE" --root "$repo" --ref "$slug" "$@" 2>&1)" || CODE=$?
}

# --- TEST-004 (Spec-AC-03): five arms, one class at a time ----------------

test_004_gate_five_arms() {
  log_info "TEST-004: CLEAN exits 0; each of the four classes alone exits 1 and is named under its class; --json counts match..."
  local repo slug="gate-ride"

  # Arm 1 — CLEAN: intake and spec terminal, tree clean, audit clean, no follow-ups.
  repo="$(new_gate_repo t004-clean "$slug" done done)"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-004 clean: expected exit 0, got $CODE: $OUT"
  case "$OUT" in *CLEAN*) ;; *) log_fail "TEST-004 clean: output must say CLEAN: $OUT" ;; esac
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-004 clean --json: expected exit 0, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t004-clean.json"
  [[ "$(json_field "$TEST_DIR/t004-clean.json" 'r.files_left + r.docs_open + r.audit_findings + r.registry_self_items')" == "0" ]] \
    || log_fail "TEST-004 clean --json: all four counts must be 0: $OUT"

  # Arm 2 — one untracked file: files_left 1, everything else 0.
  repo="$(new_gate_repo t004-files "$slug" done done)"
  echo "left behind" > "$repo/stray.txt"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-004 files: expected exit 1, got $CODE: $OUT"
  case "$OUT" in *"files_left"*"stray.txt"*) ;; *) log_fail "TEST-004 files: stray.txt must be named under files_left: $OUT" ;; esac
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t004-files.json"
  [[ "$(json_field "$TEST_DIR/t004-files.json" '[r.files_left, r.docs_open, r.audit_findings, r.registry_self_items].join(",")')" == "1,0,0,0" ]] \
    || log_fail "TEST-004 files: counts must be 1,0,0,0: $OUT"

  # Arm 3 — one false-open doc (another ride's draft doc with a work_item_closed
  # event, docs-audit's Arm C): audit_findings 1, everything else 0.
  repo="$(new_gate_repo t004-audit "$slug" done done)"
  write_gate_change_doc "$repo/docs/issues/CHANGE-DRAFT-other-ride.md" other-ride draft
  ( cd "$repo" && node "$APPEND_EVENT" --event work_item_closed --ref other-ride --validation pass --code-review none >/dev/null )
  git -C "$repo" add -A && git -C "$repo" commit -q -m "add other-ride (closed but still draft)"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-004 audit: expected exit 1, got $CODE: $OUT"
  case "$OUT" in *"audit_findings"*"other-ride"*) ;; *) log_fail "TEST-004 audit: other-ride must be named under audit_findings: $OUT" ;; esac
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t004-audit.json"
  [[ "$(json_field "$TEST_DIR/t004-audit.json" '[r.files_left, r.docs_open, r.audit_findings, r.registry_self_items].join(",")')" == "0,0,1,0" ]] \
    || log_fail "TEST-004 audit: counts must be 0,0,1,0: $OUT"

  # Arm 4 — the ride's own intake still `status: draft` after its branch merged
  # (no delivery evidence docs-audit can see, so only the gate's own class
  # fires): docs_open 1, everything else 0.
  repo="$(new_gate_repo t004-docs "$slug" draft done)"
  git -C "$repo" checkout -q -b feat/ride
  echo "delivered" > "$repo/feature.txt"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "deliver the feature file"
  git -C "$repo" checkout -q main
  git -C "$repo" merge -q --no-ff -m "merge feat/ride" feat/ride
  git -C "$repo" push -q origin main
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-004 docs: expected exit 1, got $CODE: $OUT"
  case "$OUT" in *"docs_open"*"CHANGE-DRAFT-$slug.md"*"draft"*) ;; *) log_fail "TEST-004 docs: the draft intake must be named under docs_open with its status: $OUT" ;; esac
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t004-docs.json"
  [[ "$(json_field "$TEST_DIR/t004-docs.json" '[r.files_left, r.docs_open, r.audit_findings, r.registry_self_items].join(",")')" == "0,1,0,0" ]] \
    || log_fail "TEST-004 docs: counts must be 0,1,0,0: $OUT"

  # Arm 5 — one open follow-up with ref_id == slug whose finding is about the
  # ride's own ceremony: registry_self_items 1, everything else 0. Built
  # through the CLI (seam S3), then committed so files_left stays 0.
  repo="$(new_gate_repo t004-registry "$slug" done done)"
  node "$FOLLOW_UPS" add --id fu-stamp-gate-ride-links-pr --ref "$slug" --severity P2 \
    --what "the close ceremony did not stamp links.pr" --why "fixture" --source "fixture" \
    --ledger "$repo/docs/ai/decisions.jsonl" >/dev/null
  git -C "$repo" add -A && git -C "$repo" commit -q -m "record follow-up"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-004 registry: expected exit 1, got $CODE: $OUT"
  case "$OUT" in *"registry_self_items"*"fu-stamp-gate-ride-links-pr"*) ;; *) log_fail "TEST-004 registry: fu-stamp-gate-ride-links-pr must be named under registry_self_items: $OUT" ;; esac
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t004-registry.json"
  [[ "$(json_field "$TEST_DIR/t004-registry.json" '[r.files_left, r.docs_open, r.audit_findings, r.registry_self_items].join(",")')" == "0,0,0,1" ]] \
    || log_fail "TEST-004 registry: counts must be 0,0,0,1: $OUT"

  log_pass "TEST-004 gate: CLEAN exits 0; each class alone exits 1, named under its heading, --json counts match"
}

# --- TEST-005 (Spec-AC-03): the id-prefix rule is a closed list -------------

test_005_registry_id_prefix_closed_list() {
  log_info "TEST-005: class 4 is decided by the follow-up id prefix — a ceremony-subject id IS counted; fu-amend-* and fu-gate-* are NOT, whatever their prose says..."
  local repo slug="gate-ride" ledger
  repo="$(new_gate_repo t005 "$slug" done done)"
  ledger="$repo/docs/ai/decisions.jsonl"
  # Negative control 1: an amendment sign-off owed to the owner (SPEC-0165).
  # Excluded STRUCTURALLY by its `fu-amend-` subject, not by its wording.
  node "$FOLLOW_UPS" add --id fu-amend-gate-ride --ref "$slug" --severity P3 \
    --what "spec amendment awaits owner sign-off" --why "SPEC-0165 additive-with-disclosure" --source "fixture" --ledger "$ledger" >/dev/null
  # Negative control 2: a ceremony-subject item raised by ANOTHER ride — the id
  # WOULD count, so this control isolates the ref_id filter and nothing else.
  node "$FOLLOW_UPS" add --id fu-ceremony-other-ride-close --ref other-ride --severity P2 \
    --what "close-work-item ran after the push" --why "fixture" --source "fixture" --ledger "$ledger" >/dev/null
  git -C "$repo" add -A && git -C "$repo" commit -q -m "record two follow-ups that must not count"
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-005: with only fu-amend-<ref> and a foreign ref the gate must exit 0, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t005-a.json"
  [[ "$(json_field "$TEST_DIR/t005-a.json" 'r.registry_self_items')" == "0" ]] \
    || log_fail "TEST-005: registry_self_items must be 0 for fu-amend + foreign ref: $OUT"
  # Positive: the same ride, an item whose SUBJECT is the close ceremony.
  node "$FOLLOW_UPS" add --id fu-close-gate-ride-work-item-late --ref "$slug" --severity P2 \
    --what "close-work-item must run before the push" --why "fixture" --source "fixture" --ledger "$ledger" >/dev/null
  git -C "$repo" add -A && git -C "$repo" commit -q -m "record a self-referential follow-up"
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-005: a ceremony-subject item for the ride must exit 1, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t005-b.json"
  [[ "$(json_field "$TEST_DIR/t005-b.json" 'r.registry_self_items')" == "1" ]] \
    || log_fail "TEST-005: registry_self_items must be exactly 1 (only fu-close-gate-ride-work-item-late): $OUT"
  run_gate "$repo" "$slug"
  case "$OUT" in *"fu-close-gate-ride-work-item-late"*) ;; *) log_fail "TEST-005: fu-close-gate-ride-work-item-late must be named: $OUT" ;; esac
  case "$OUT" in *"fu-amend-gate-ride"*) log_fail "TEST-005: fu-amend-gate-ride must NOT be named: $OUT" ;; esac
  case "$OUT" in *"fu-ceremony-other-ride-close"*) log_fail "TEST-005: a foreign ref's item must NOT be named: $OUT" ;; esac

  # The list is CLOSED: a seventh prefix must not arrive quietly. The literal
  # itself is pinned to exactly one file by TEST-008; here, the declaration is
  # unique and the rule is behaviourally closed — a plausible non-ceremony
  # subject is NOT counted.
  local decls
  decls="$(grep -c 'CEREMONY_FOLLOW_UP_ID_PREFIXES *=' "$GATE" || true)"
  [[ "$decls" == "1" ]] || log_fail "TEST-005: CEREMONY_FOLLOW_UP_ID_PREFIXES must be declared exactly once in $GATE (got $decls)"
  # `finding` must not be read at all any more: the prose word is gone from the rule.
  if grep -qF "REGISTRY_SELF_RE" "$GATE"; then
    log_fail "TEST-005: the amended Spec-AC-03 decides class 4 from the id prefix; the six-word finding-TEXT regex REGISTRY_SELF_RE must be gone from $GATE"
  fi
  node "$FOLLOW_UPS" add --id fu-orphan-gate-ride-doc --ref "$slug" --severity P3 \
    --what "orphan doc left behind by the ride" --why "fixture: a subject OUTSIDE the closed prefix list" --source "fixture" --ledger "$ledger" >/dev/null
  git -C "$repo" add -A && git -C "$repo" commit -q -m "record a follow-up whose subject is outside the list"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t005-c.json"
  [[ "$(json_field "$TEST_DIR/t005-c.json" 'r.registry_self_items')" == "1" ]] \
    || log_fail "TEST-005: a subject outside the closed prefix list must not be counted (still 1): $OUT"

  # THE SCAR the owner-signed amendment bought (fu-gate-ref-id-shape-mismatch):
  # a follow-up whose SUBJECT is the gate this ride DELIVERS, worded — as any
  # honest description of that defect must be — with the word "ceremony". The
  # old finding-TEXT rule counted it and stopped the push; the id-prefix rule
  # does not. Rewording the finding was never the fix; the rule was.
  node "$FOLLOW_UPS" add --id fu-gate-ride-ref-id-shape --ref "$slug" --severity P2 \
    --what "the gate's class 4 matches ref_id === slug, so a ceremony follow-up filed under a doc id is invisible to it" \
    --why "fixture: a defect IN the delivered gate, described in the only words that describe it" --source "fixture" --ledger "$ledger" >/dev/null
  # ...and the fu-amend exclusion is now STRUCTURAL, not a wording accident
  # (fu-amend-exclusion-rests-on-wording): the same amend item worded with a
  # ceremony word is still excluded, by its subject.
  node "$FOLLOW_UPS" add --id fu-amend-gate-ride-worded --ref "$slug" --severity P3 \
    --what "amendment sign-off owed before the close ceremony" --why "fixture: SPEC-0165 wording that DOES carry a ceremony word" --source "fixture" --ledger "$ledger" >/dev/null
  git -C "$repo" add -A && git -C "$repo" commit -q -m "record a gate-subject and an amend follow-up, both worded with a ceremony word"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t005-d.json"
  [[ "$(json_field "$TEST_DIR/t005-d.json" 'r.registry_self_items')" == "1" ]] \
    || log_fail "TEST-005: neither a fu-gate-* nor a fu-amend-* item counts, however it is worded (expected still 1): $OUT"
  run_gate "$repo" "$slug"
  case "$OUT" in *"fu-gate-ride-ref-id-shape"*) log_fail "TEST-005: a follow-up ABOUT the delivered gate must NOT be named: $OUT" ;; esac
  case "$OUT" in *"fu-amend-gate-ride-worded"*) log_fail "TEST-005: the worded amend item must NOT be named — the exclusion is structural: $OUT" ;; esac
  case "$OUT" in *"fu-orphan-gate-ride-doc"*) log_fail "TEST-005: the outside-the-list item must NOT be named: $OUT" ;; esac

  log_pass "TEST-005 id-prefix rule is a closed list: declaration unique, prose regex gone, ceremony subject counted, gate/amend subjects excluded structurally, foreign ref ignored"
}

# --- TEST-008 (review round 2): the gate borrows the layer's canon ---------
# An un-pinned de-duplication drifts back, so both halves are pinned the way
# test-aai-metrics.sh pins the usage-note literal (the literal lives in exactly
# ONE file) AND behaviourally (the imported vocabulary is actually in force).

test_008_no_forked_canon() {
  log_info "TEST-008: terminal doc-status set and the docs EXCLUDE_DIRS list each live in exactly one file, and the gate obeys both..."
  local hits n slug="gate-ride" repo

  # Pin 1 — the terminal doc-status literal: lib/docs-model.mjs only.
  hits="$(grep -rlF "'done', 'deferred', 'rejected', 'superseded'" "$PROJECT_ROOT/.aai/scripts" 2>/dev/null || true)"
  n="$(printf '%s\n' "$hits" | grep -c . || true)"
  [[ "$n" == "1" ]] || log_fail "TEST-008: the terminal doc-status literal must exist in exactly one file (got $n): $hits"
  case "$hits" in */.aai/scripts/lib/docs-model.mjs) ;; *) log_fail "TEST-008: the terminal doc-status literal must live in lib/docs-model.mjs, found: $hits" ;; esac

  # Pin 2 — the docs-corpus exclude list: lib/docs-audit-core.mjs only.
  hits="$(grep -rlF "'ai', 'knowledge', 'archive', '_archive', 'project-sessions', 'templates'" "$PROJECT_ROOT/.aai/scripts" 2>/dev/null || true)"
  n="$(printf '%s\n' "$hits" | grep -c . || true)"
  [[ "$n" == "1" ]] || log_fail "TEST-008: the docs EXCLUDE_DIRS literal must exist in exactly one file (got $n): $hits"
  case "$hits" in */.aai/scripts/lib/docs-audit-core.mjs) ;; *) log_fail "TEST-008: the docs EXCLUDE_DIRS literal must live in lib/docs-audit-core.mjs, found: $hits" ;; esac

  # Pin 3 — the gate imports them rather than declaring its own.
  grep -qF "TERMINAL_DOC_STATUS" "$GATE" || log_fail "TEST-008: the gate must use the imported TERMINAL_DOC_STATUS"
  grep -qF "scanAuditDocs" "$GATE" || log_fail "TEST-008: the gate must walk the corpus with the imported scanAuditDocs"
  # `cmd && log_fail` would make the whole statement exit 1 under this suite's
  # own `set -euo pipefail` when the grep finds nothing — the pass path. `if`.
  if grep -qF "TERMINAL_DOC_STATUSES" "$GATE"; then
    log_fail "TEST-008: the gate must not re-declare a private TERMINAL_DOC_STATUSES set"
  fi

  # Pin 4 (behaviour) — `current`, the steady state of a capability-keyed
  # product doc, is terminal: the gate must not report it open forever.
  repo="$(new_gate_repo t008-current "$slug" current done)"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t008-current.json"
  [[ "$(json_field "$TEST_DIR/t008-current.json" 'r.docs_open')" == "0" ]] \
    || log_fail "TEST-008: an intake doc at status: current must NOT be counted open: $OUT"

  # Pin 5 (behaviour) — a doc under an EXCLUDE_DIRS directory is invisible to
  # the gate exactly as it is to docs-audit; the old private walk counted it.
  repo="$(new_gate_repo t008-excluded "$slug" done done)"
  mkdir -p "$repo/docs/templates"
  write_gate_spec_doc "$repo/docs/templates/SPEC-DRAFT-spec-template-ride.md" \
    spec-template-ride draft "docs/issues/CHANGE-DRAFT-$slug.md"
  git -C "$repo" add -A
  git -C "$repo" commit -q -m "add a template spec linked to the ride"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-008: a draft spec under docs/templates/ must be excluded like docs-audit excludes it, got exit $CODE: $OUT"
  case "$OUT" in *"template-ride"*) log_fail "TEST-008: an excluded-dir doc must never be named by the gate: $OUT" ;; esac

  # Pin 6 — the amended Spec-AC-03's ceremony-subject prefix list. It decides
  # whether a push is stopped, so it gets the same treatment as the other two
  # canon literals: the closed list exists in EXACTLY ONE file, and that file
  # is the gate. A second copy (a helper, a test fixture generator, a doc
  # generator) is how a closed list quietly acquires a tenth prefix.
  hits="$(grep -rlF "'fu-ac-flip-', 'fu-acflip-', 'fu-allocator-', 'fu-ceremony-', 'fu-close-', 'fu-closeworkitem-', 'fu-false-open-', 'fu-index-', 'fu-stamp-'" "$PROJECT_ROOT/.aai/scripts" 2>/dev/null || true)"
  n="$(printf '%s\n' "$hits" | grep -c . || true)"
  [[ "$n" == "1" ]] || log_fail "TEST-008: the ceremony-subject prefix literal must exist in exactly one file (got $n): $hits"
  case "$hits" in */.aai/scripts/nothing-left-behind.mjs) ;; *) log_fail "TEST-008: the ceremony-subject prefix literal must live in nothing-left-behind.mjs, found: $hits" ;; esac

  log_pass "TEST-008 no forked canon: terminal-status, EXCLUDE_DIRS and ceremony-prefix literals each in one file; the gate imports/obeys them"
}

# --- TEST-521 (Spec-AC-02, close-ceremony-sweep): the gate cross-checks --ref
# against docs/ai/STATE.yaml current_focus.ref_id --------------------------

test_521_gate_refuses_foreign_ref() {
  log_info "TEST-521: a STATE current_focus.ref_id that disagrees with --ref makes the gate name both refs and exit LEFT BEHIND, not CLEAN; a matching ref stays CLEAN..."
  local repo slug="gate-ride" other="some-other-ride"

  # Arm A: mismatch -> LEFT BEHIND, both refs named.
  repo="$(new_gate_repo t521-mismatch "$slug" done done)"
  write_gate_state_focus "$repo" "$other"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "add STATE with a foreign focus ref"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-521: a foreign current_focus.ref_id must exit 1 (LEFT BEHIND), got $CODE: $OUT"
  case "$OUT" in *"$slug"*"$other"*) ;; *) log_fail "TEST-521: the refusal must name both the requested ref ($slug) and STATE's ref ($other): $OUT" ;; esac
  case "$OUT" in *CLEAN*) log_fail "TEST-521: a foreign focus ref must never print CLEAN: $OUT" ;; esac

  # Arm B: matching ref -> unaffected, CLEAN.
  repo="$(new_gate_repo t521-match "$slug" done done)"
  write_gate_state_focus "$repo" "$slug"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "add STATE with the matching focus ref"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-521: a matching current_focus.ref_id must stay CLEAN, got $CODE: $OUT"
  case "$OUT" in *CLEAN*) ;; *) log_fail "TEST-521: expected CLEAN when the focus ref matches: $OUT" ;; esac

  log_pass "TEST-521: a foreign STATE current_focus.ref_id makes the gate refuse naming both refs (LEFT BEHIND); a matching ref stays CLEAN"
}

# --- TEST-522 (Spec-AC-02): registry class 4 matches on the doc's display id
# too, and a content arm catches a ceremony item under an unlisted subject --

test_522_registry_class_identity() {
  log_info "TEST-522: an item filed with ref_id = the intake doc's DISPLAY id (CHANGE-0178) is matched by class 4; a ceremony item filed under an unlisted subject prefix is matched by the content arm..."
  local repo slug="gate-ride-522"

  repo="$(new_gate_repo t522 "$slug" done done)"
  # Stamp the intake doc with a real number so its display id is CHANGE-0178.
  cat > "$repo/docs/issues/CHANGE-DRAFT-$slug.md" <<EOF
---
id: $slug
type: change
number: 178
status: done
links:
  pr: []
  commits: []
---

# Change — Fixture $slug

## Summary
- gate fixture doc.
EOF
  git -C "$repo" add -A && git -C "$repo" commit -q -m "stamp the intake doc's display id (CHANGE-0178)"

  node "$FOLLOW_UPS" add --id fu-close-ride-522-display-id --ref CHANGE-0178 --severity P2 \
    --what "the close ceremony did not stamp links.pr" --why "fixture" --source "fixture" \
    --ledger "$repo/docs/ai/decisions.jsonl" >/dev/null
  git -C "$repo" add -A && git -C "$repo" commit -q -m "record a follow-up filed under the display id"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t522-a.json"
  [[ "$(json_field "$TEST_DIR/t522-a.json" 'r.registry_self_items')" == "1" ]] \
    || log_fail "TEST-522: a follow-up filed with ref_id CHANGE-0178 (the doc's display id, not its slug) must still be matched: $OUT"
  run_gate "$repo" "$slug"
  case "$OUT" in *"fu-close-ride-522-display-id"*) ;; *) log_fail "TEST-522: the display-id-filed follow-up must be named: $OUT" ;; esac

  # A ceremony item filed under an UNLISTED subject prefix (fu-orphan-, not in
  # CEREMONY_FOLLOW_UP_ID_PREFIXES) whose finding says the ride left its OWN
  # ceremony incomplete — a prefix-only reading misses it; the content arm
  # must not.
  node "$FOLLOW_UPS" add --id fu-orphan-ride-522-own-ceremony --ref "$slug" --severity P2 \
    --what "this ride left its own ceremony incomplete: a page was never regenerated" --why "fixture" \
    --source "fixture" --ledger "$repo/docs/ai/decisions.jsonl" >/dev/null
  git -C "$repo" add -A && git -C "$repo" commit -q -m "record a ceremony item filed under an unlisted subject"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t522-b.json"
  [[ "$(json_field "$TEST_DIR/t522-b.json" 'r.registry_self_items')" == "2" ]] \
    || log_fail "TEST-522: the content arm must also catch the unlisted-subject ceremony item (expected 2): $OUT"
  run_gate "$repo" "$slug"
  case "$OUT" in *"fu-orphan-ride-522-own-ceremony"*) ;; *) log_fail "TEST-522: the content-arm-matched item must be named: $OUT" ;; esac

  # Negative control: an unlisted-subject item with NO self-referential
  # ceremony phrase in its finding must still be excluded — the content arm
  # is narrow, not a return to the six-word finding-text regex TEST-005 pins
  # gone.
  node "$FOLLOW_UPS" add --id fu-orphan-ride-522-unrelated --ref "$slug" --severity P3 \
    --what "an unrelated defect this ride also noticed" --why "fixture: no ceremony phrase here" \
    --source "fixture" --ledger "$repo/docs/ai/decisions.jsonl" >/dev/null
  git -C "$repo" add -A && git -C "$repo" commit -q -m "record an unrelated item under an unlisted subject"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t522-c.json"
  [[ "$(json_field "$TEST_DIR/t522-c.json" 'r.registry_self_items')" == "2" ]] \
    || log_fail "TEST-522: an unlisted-subject item with no ceremony phrase must stay excluded (still 2): $OUT"

  log_pass "TEST-522: registry class 4 matches the doc's display id as well as its slug, and a content arm catches (only) a ceremony item filed under an unlisted subject"
}

# --- TEST-523 (Spec-AC-03): a roadmap-paired open maintenance half blocks push

test_523_paired_half_blocks_push() {
  log_info "TEST-523: a roadmap pair whose maintenance half is still open is named under docs_open and the gate exits LEFT BEHIND; terminal is CLEAN; no roadmap.yaml is silent and does not crash..."
  local repo slug="gate-ride" maint="gate-ride-maintenance-half"

  # Arm A: the paired maintenance half is still draft -> docs_open names it.
  repo="$(new_gate_repo t523-open "$slug" done done)"
  cat > "$repo/docs/ai/roadmap.yaml" <<YAML
budget:
  maintenance_per_capability: 1
pairs:
  - capability: $slug
    maintenance: $maint
    status: planned
YAML
  write_gate_change_doc "$repo/docs/issues/CHANGE-DRAFT-$maint.md" "$maint" draft
  git -C "$repo" add -A && git -C "$repo" commit -q -m "add roadmap pair and an open maintenance half ($maint)"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-523: an open paired maintenance half must exit 1, got $CODE: $OUT"
  case "$OUT" in *"docs_open"*"$maint"*) ;; *) log_fail "TEST-523: the open half must be named under docs_open: $OUT" ;; esac
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t523-open.json"
  [[ "$(json_field "$TEST_DIR/t523-open.json" 'r.docs_open')" == "1" ]] \
    || log_fail "TEST-523: docs_open must count the open paired half: $OUT"

  # Arm B: same fixture, half now terminal -> CLEAN.
  write_gate_change_doc "$repo/docs/issues/CHANGE-DRAFT-$maint.md" "$maint" done
  git -C "$repo" add -A && git -C "$repo" commit -q -m "close the paired maintenance half ($maint)"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-523: a terminal paired half must be CLEAN, got $CODE: $OUT"
  case "$OUT" in *CLEAN*) ;; *) log_fail "TEST-523: expected CLEAN output: $OUT" ;; esac

  # Arm C: no roadmap.yaml at all -> the class is silent, the run does not crash.
  repo="$(new_gate_repo t523-noroadmap "$slug" done done)"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-523: a repo with no roadmap.yaml must not crash and must stay CLEAN, got $CODE: $OUT"
  case "$OUT" in *CLEAN*) ;; *) log_fail "TEST-523: expected CLEAN with no roadmap.yaml: $OUT" ;; esac

  log_pass "TEST-523: an open roadmap-paired maintenance half is named under docs_open and blocks the push; terminal is CLEAN; no roadmap.yaml is silent and does not crash"
}

# --- flow helpers -------------------------------------------------------------

# flow_env_run <out-dir> <record> [flow args...] — runs the flow under a
# minimal environment (no harness variable, no global git config, stdin closed),
# capturing stdout+stderr to $OUT and the exit code to $CODE.
flow_env_run() {
  local out="$1" record="$2"; shift 2
  abs_nonempty "$out" "flow out"
  abs_nonempty "$record" "flow record"
  mkdir -p "$TEST_DIR/home"
  CODE=0
  OUT="$(env -i PATH="$PATH" HOME="$TEST_DIR/home" TMPDIR="$TEST_DIR" \
    node "$FLOW" --out "$out" --record "$record" "$@" </dev/null 2>&1)" || CODE=$?
}

# --- inherited-workspace-files (TEST-8951..8981) ----------------------------
# Files that were dirty before the ride started are listed, not blocking. The
# cases are node:test cases, each selected by its TEST id prefix.

RIDE_START_TEST="$PROJECT_ROOT/tests/skills/lib/ride-start.test.mjs"

# ride_start_case <TEST-id>: run its node:test cases. A pattern that matches
# nothing would pass vacuously, so the TAP tally must show a passing case.
ride_start_case() {
  local id="$1" out="" rc=0 passed failed
  out="$(env -u AAI_ROLE node --test --test-reporter=tap --test-name-pattern="^$id " "$RIDE_START_TEST" 2>&1)" || rc=$?
  passed="$(printf '%s\n' "$out" | sed -n 's/^# pass \([0-9][0-9]*\)$/\1/p')"
  failed="$(printf '%s\n' "$out" | sed -n 's/^# fail \([0-9][0-9]*\)$/\1/p')"
  if [[ "$rc" -ne 0 || "${failed:-1}" != 0 || "${passed:-0}" -lt 1 ]]; then
    printf '%s\n' "$out" | sed -n '1,80p' >&2
    log_fail "$id node case failed (rc=$rc pass=${passed:-?} fail=${failed:-?})"
  fi
  log_pass "$id ($passed node case(s))"
}

test_8951_unchanged_foreign_files_listed() { ride_start_case TEST-8951; }
test_8952_changed_or_new_blocks() { ride_start_case TEST-8952; }
test_8953_staged_blocks() { ride_start_case TEST-8953; }
test_8954_scope_blocks() { ride_start_case TEST-8954; }
test_8955_branch_change_blocks() { ride_start_case TEST-8955; }
test_8956_page_input_blocks() { ride_start_case TEST-8956; }
test_8957_source_refs_block() { ride_start_case TEST-8957; }
test_8958_unreadable_blocks() { ride_start_case TEST-8958; }
test_8959_no_valid_record_blocks() { ride_start_case TEST-8959; }
test_8960_unknown_own_paths_block() { ride_start_case TEST-8960; }
test_8961_late_by_branch_or_spec() { ride_start_case TEST-8961; }
test_8962_late_by_run_or_tick() { ride_start_case TEST-8962; }
test_8963_resumed_ride_keeps_record() { ride_start_case TEST-8963; }
test_8964_exact_names() { ride_start_case TEST-8964; }
test_8965_record_is_no_project_file() { ride_start_case TEST-8965; }
test_8966_json_and_exit_codes() { ride_start_case TEST-8966; }
test_8967_generator_inputs() { ride_start_case TEST-8967; }
test_8968_documentation_text() { ride_start_case TEST-8968; }
test_8969_retarget_is_checked() { ride_start_case TEST-8969; }
test_8970_late_by_linked_spec() { ride_start_case TEST-8970; }
test_8971_inline_scope_blocks() { ride_start_case TEST-8971; }
test_8972_odd_document_names_block() { ride_start_case TEST-8972; }
test_8973_committed_symlink_blocks_all() { ride_start_case TEST-8973; }
test_8974_symlink_on_disk_blocks_all() { ride_start_case TEST-8974; }
test_8975_unsearchable_folder_blocks_all() { ride_start_case TEST-8975; }
test_8976_git_applied_files_block() { ride_start_case TEST-8976; }
test_8977_hook_folder_blocks() { ride_start_case TEST-8977; }
test_8978_unresolved_hooks_path_blocks_all() { ride_start_case TEST-8978; }
test_8979_late_by_nested_document() { ride_start_case TEST-8979; }
test_8980_git_settings_block() { ride_start_case TEST-8980; }
test_8981_base_branch() { ride_start_case TEST-8981; }

# --- pr-docs-audit-blocks-on-base-findings (TEST-6700..6707) ----------------
# The gate's audit class blocks only on findings in documents the ride
# changed against its base; every other finding is listed under the
# non-blocking audit_findings_outside_diff class (docs-audit --changed-from).

DOCS_AUDIT="$PROJECT_ROOT/.aai/scripts/docs-audit.mjs"
SCOPE_NOTE_PREFIX="NOTE: audit_findings not scoped to the diff:"

# add_false_open_doc <repo> <rel path> — another ride's draft doc plus a
# work_item_closed event for it: docs-audit classifies it probable-false-open.
add_false_open_doc() {
  local repo="$1" rel="$2"
  abs_nonempty "$repo" "add_false_open_doc repo"
  mkdir -p "$(dirname "$repo/$rel")"
  write_gate_change_doc "$repo/$rel" other-ride draft
  ( cd "$repo" && node "$APPEND_EVENT" --event work_item_closed --ref other-ride --validation pass --code-review none >/dev/null )
}

# new_base_finding_ride <name> <slug> -> repo path. The false-open doc is
# committed on main and pushed to origin; HEAD is a ride branch with one
# unrelated commit of its own.
new_base_finding_ride() {
  local name="$1" slug="$2" repo
  repo="$(new_gate_repo "$name" "$slug" done done)"
  add_false_open_doc "$repo" docs/issues/CHANGE-DRAFT-other-ride.md
  git -C "$repo" add -A && git -C "$repo" commit -q -m "add other-ride (closed but still draft)"
  git -C "$repo" push -q origin main
  git -C "$repo" checkout -q -b fix/ride
  echo "delivered" > "$repo/feature.txt"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: unrelated change"
  echo "$repo"
}

# note_count <text> — number of lines starting with the scope NOTE prefix
# (a loop, never `grep -c`, so a zero count cannot trip errexit/pipefail).
note_count() {
  local n=0 line
  while IFS= read -r line; do
    case "$line" in "$SCOPE_NOTE_PREFIX"*) n=$((n + 1)) ;; esac
  done <<< "$1"
  echo "$n"
}

test_6700_base_finding_outside_diff() {
  log_info "TEST-6700: a finding committed on the base branch is listed as outside the diff and does not block..."
  local repo slug="gate-ride"
  repo="$(new_base_finding_ride t6700 "$slug")"
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6700: a base-branch finding must not block, got exit $CODE: $OUT"
  case "$OUT" in *"audit_findings_outside_diff (non-blocking): 1"*"CHANGE-DRAFT-other-ride.md"*) ;; *) log_fail "TEST-6700: the base finding must be named under the non-blocking heading: $OUT" ;; esac
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t6700.json"
  [[ "$(json_field "$TEST_DIR/t6700.json" '[r.audit_findings, r.audit_findings_outside_diff].join(",")')" == "0,1" ]] \
    || log_fail "TEST-6700: --json audit_findings,audit_findings_outside_diff must be 0,1: $OUT"
  [[ "$(json_field "$TEST_DIR/t6700.json" 'r.items.audit_findings_outside_diff.some(i => i.includes("docs/issues/CHANGE-DRAFT-other-ride.md"))')" == "true" ]] \
    || log_fail "TEST-6700: the outside item must carry the document path: $OUT"
  local code=0 out audit_log="$TEST_DIR/t6700-docs-audit.log"
  ( cd "$repo" && node "$DOCS_AUDIT" --check --strict --no-event --changed-from origin/main ) > "$audit_log" 2>&1 || code=$?
  out="$(cat "$audit_log")"
  [[ "$code" -eq 0 ]] || log_fail "TEST-6700: docs-audit --changed-from must exit 0, got $code: $out"
  case "$out" in *"### Verdict: CLEAN"*) ;; *) log_fail "TEST-6700: docs-audit --changed-from verdict must be CLEAN: $out" ;; esac
  case "$out" in *"### Outside the changed paths (non-blocking): 1"*"docs/issues/CHANGE-DRAFT-other-ride.md"*) ;; *) log_fail "TEST-6700: docs-audit must list the doc under the outside section: $out" ;; esac
  log_pass "TEST-6700 a base-branch finding is outside the diff: gate exit 0, listed non-blocking; docs-audit --changed-from CLEAN"
}

test_6701_changed_doc_finding_blocks() {
  log_info "TEST-6701: a finding in a document the ride edited (committed or uncommitted) blocks..."
  local repo slug="gate-ride"
  # Arm A — committed edit on the ride branch.
  repo="$(new_base_finding_ride t6701a "$slug")"
  echo "- ride touched this doc." >> "$repo/docs/issues/CHANGE-DRAFT-other-ride.md"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: edit other-ride doc"
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6701 committed: expected exit 1, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6701a.json"
  [[ "$(json_field "$TEST_DIR/t6701a.json" '(r.audit_findings >= 1) + "," + r.audit_findings_outside_diff + "," + r.files_left')" == "true,0,0" ]] \
    || log_fail "TEST-6701 committed: audit_findings must be >=1 with nothing outside and a clean tree: $OUT"
  run_gate "$repo" "$slug"
  case "$OUT" in *"## audit_findings: "*"CHANGE-DRAFT-other-ride.md"*"audit_findings_outside_diff (non-blocking): 0"*) ;; *) log_fail "TEST-6701 committed: the doc must be named under audit_findings: $OUT" ;; esac
  # Arm B — uncommitted modification.
  repo="$(new_base_finding_ride t6701b "$slug")"
  echo "- ride is editing this doc." >> "$repo/docs/issues/CHANGE-DRAFT-other-ride.md"
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6701 modified: expected exit 1, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6701b.json"
  [[ "$(json_field "$TEST_DIR/t6701b.json" '(r.audit_findings >= 1) + "," + r.audit_findings_outside_diff')" == "true,0" ]] \
    || log_fail "TEST-6701 modified: audit_findings must be >=1 with nothing outside: $OUT"
  log_pass "TEST-6701 a ride-edited document's finding blocks, committed or uncommitted"
}

test_6702_untracked_and_renamed_block() {
  log_info "TEST-6702: an untracked finding document and one renamed into a subdirectory both block..."
  local repo slug="gate-ride"
  # Arm A — untracked doc in the ride's checkout.
  repo="$(new_gate_repo t6702a "$slug" done done)"
  git -C "$repo" checkout -q -b fix/ride
  echo "delivered" > "$repo/feature.txt"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: unrelated change"
  add_false_open_doc "$repo" docs/issues/CHANGE-DRAFT-other-ride.md
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6702 untracked: expected exit 1, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6702a.json"
  [[ "$(json_field "$TEST_DIR/t6702a.json" '(r.audit_findings >= 1) + "," + r.audit_findings_outside_diff')" == "true,0" ]] \
    || log_fail "TEST-6702 untracked: audit_findings must be >=1 with nothing outside: $OUT"
  # Arm B — the base doc renamed into a subdirectory on the ride branch.
  repo="$(new_base_finding_ride t6702b "$slug")"
  mkdir -p "$repo/docs/issues/sub"
  git -C "$repo" mv docs/issues/CHANGE-DRAFT-other-ride.md docs/issues/sub/CHANGE-DRAFT-other-ride.md
  git -C "$repo" commit -q -m "ride: move other-ride doc"
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6702 renamed: expected exit 1, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6702b.json"
  [[ "$(json_field "$TEST_DIR/t6702b.json" '(r.audit_findings >= 1) + "," + r.audit_findings_outside_diff + "," + r.items.audit_findings.some(i => i.includes("docs/issues/sub/CHANGE-DRAFT-other-ride.md"))')" == "true,0,true" ]] \
    || log_fail "TEST-6702 renamed: the new path must be named under audit_findings with nothing outside: $OUT"
  log_pass "TEST-6702 an untracked document and a document renamed into a subdirectory both block"
}

test_6703_unattributable_audit_blocks() {
  log_info "TEST-6703: a CHECK FAILED line or a verdict-less non-zero docs-audit still blocks..."
  local repo slug="gate-ride" layer="$TEST_DIR/t6703-layer"
  abs_nonempty "$layer" "TEST-6703 layer"
  mkdir -p "$layer"
  cp -R "$PROJECT_ROOT/.aai/scripts" "$layer/scripts"
  cat > "$layer/scripts/docs-audit.mjs" <<'STUB'
#!/usr/bin/env node
// TEST-6703 stub: prints what a real audit cannot be forced to print.
if (process.env.T6703_MODE === 'check-failed') {
  process.stdout.write([
    '### Outside the changed paths (non-blocking): 1', '',
    '- docs/issues/CHANGE-DRAFT-elsewhere.md [orphan] stub row', '',
    '### Verdict: CLEAN', '',
    'CHECK FAILED: 0 new orphan(s), 0 schema violation(s), 1 body lint finding(s).', '',
  ].join('\n'));
  process.exit(1);
}
process.exit(3);
STUB
  repo="$(new_gate_repo t6703 "$slug" done done)"
  git -C "$repo" checkout -q -b fix/ride
  echo "delivered" > "$repo/feature.txt"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: unrelated change"
  CODE=0
  OUT="$(T6703_MODE=check-failed node "$layer/scripts/nothing-left-behind.mjs" --root "$repo" --ref "$slug" --json 2>&1)" || CODE=$?
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6703 CHECK FAILED: expected exit 1, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6703a.json"
  [[ "$(json_field "$TEST_DIR/t6703a.json" '(r.audit_findings >= 1) + "," + r.audit_findings_outside_diff + "," + r.items.audit_findings.some(i => i.startsWith("CHECK FAILED"))')" == "true,1,true" ]] \
    || log_fail "TEST-6703 CHECK FAILED: must block on the CHECK FAILED line and list the outside row separately: $OUT"
  CODE=0
  OUT="$(T6703_MODE=crash node "$layer/scripts/nothing-left-behind.mjs" --root "$repo" --ref "$slug" --json 2>&1)" || CODE=$?
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6703 crash: expected exit 1, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6703b.json"
  [[ "$(json_field "$TEST_DIR/t6703b.json" '(r.audit_findings >= 1) + "," + r.audit_findings_outside_diff')" == "true,0" ]] \
    || log_fail "TEST-6703 crash: a verdict-less non-zero audit must block: $OUT"
  log_pass "TEST-6703 a CHECK FAILED line and a verdict-less non-zero audit both block"
}

test_6704_unscoped_fallback_note() {
  log_info "TEST-6704: an unresolvable base, no merge base, or HEAD on the base branch blocks with exactly one NOTE..."
  local repo slug="gate-ride" n
  repo="$(new_base_finding_ride t6704 "$slug")"
  # Arm A — the base ref does not resolve.
  run_gate "$repo" "$slug" --base-ref nosuch
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6704 unresolvable: expected exit 1, got $CODE: $OUT"
  n="$(note_count "$OUT")"
  [[ "$n" == "1" ]] || log_fail "TEST-6704 unresolvable: expected exactly one scope NOTE, got $n: $OUT"
  case "$OUT" in *"$SCOPE_NOTE_PREFIX"*"nosuch"*) ;; *) log_fail "TEST-6704 unresolvable: the NOTE must name the ref: $OUT" ;; esac
  case "$OUT" in *"## audit_findings: "[1-9]*) ;; *) log_fail "TEST-6704 unresolvable: the base finding must block: $OUT" ;; esac
  # Arm B — a base with unrelated history (no merge base).
  local tree commit
  tree="$(git -C "$repo" mktree < /dev/null)"
  commit="$(git -C "$repo" commit-tree "$tree" -m unrelated)"
  git -C "$repo" branch unrelated "$commit"
  run_gate "$repo" "$slug" --base-ref unrelated
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6704 no merge base: expected exit 1, got $CODE: $OUT"
  n="$(note_count "$OUT")"
  [[ "$n" == "1" ]] || log_fail "TEST-6704 no merge base: expected exactly one scope NOTE, got $n: $OUT"
  case "$OUT" in *"$SCOPE_NOTE_PREFIX"*"no merge base"*) ;; *) log_fail "TEST-6704 no merge base: the NOTE must name the reason: $OUT" ;; esac
  case "$OUT" in *"## audit_findings: "[1-9]*) ;; *) log_fail "TEST-6704 no merge base: the base finding must block: $OUT" ;; esac
  # Arm C — HEAD is on the base branch itself.
  git -C "$repo" checkout -q main
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6704 on base: expected exit 1, got $CODE: $OUT"
  n="$(note_count "$OUT")"
  [[ "$n" == "1" ]] || log_fail "TEST-6704 on base: expected exactly one scope NOTE, got $n: $OUT"
  case "$OUT" in *"$SCOPE_NOTE_PREFIX"*"HEAD is on the base branch main"*) ;; *) log_fail "TEST-6704 on base: the NOTE must name the reason: $OUT" ;; esac
  log_pass "TEST-6704 unresolvable base, no merge base and HEAD on base each block with exactly one NOTE naming the reason"
}

test_6705_json_fields() {
  log_info "TEST-6705: --json keeps audit_findings as the blocking count and adds the outside fields..."
  local repo slug="gate-ride"
  repo="$(new_gate_repo t6705 "$slug" done done)"
  git -C "$repo" checkout -q -b fix/ride
  echo "delivered" > "$repo/feature.txt"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: unrelated change"
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6705 clean: expected exit 0, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6705a.json"
  [[ "$(json_field "$TEST_DIR/t6705a.json" '[r.audit_findings, r.audit_findings_outside_diff, JSON.stringify(r.items.audit_findings_outside_diff), r.audit_base_ref, r.audit_scope_note, r.clean].join(",")')" == "0,0,[],origin/main,,true" ]] \
    || log_fail "TEST-6705 clean: expected 0,0,[],origin/main,<null>,true: $OUT"
  [[ "$(json_field "$TEST_DIR/t6705a.json" '"audit_scope_note" in r && r.audit_scope_note === null')" == "true" ]] \
    || log_fail "TEST-6705 clean: audit_scope_note must be present and null: $OUT"
  repo="$(new_base_finding_ride t6705b "$slug")"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t6705b.json"
  [[ "$(json_field "$TEST_DIR/t6705b.json" '[r.audit_findings, r.audit_findings_outside_diff, r.items.audit_findings_outside_diff.length, r.clean].join(",")')" == "0,1,1,true" ]] \
    || log_fail "TEST-6705 base finding: expected 0,1,1,true: $OUT"
  log_pass "TEST-6705 --json: audit_findings stays the blocking count; outside count, items, base ref and scope note added"
}

test_6706_base_ref_from_state_and_flag() {
  log_info "TEST-6706: the base comes from STATE worktree.base_ref and --base-ref overrides it..."
  local repo slug="gate-ride"
  repo="$(new_gate_repo t6706 "$slug" done done)"
  git -C "$repo" checkout -q -b develop
  add_false_open_doc "$repo" docs/issues/CHANGE-DRAFT-other-ride.md
  git -C "$repo" add -A && git -C "$repo" commit -q -m "develop: add other-ride (closed but still draft)"
  git -C "$repo" push -q origin develop
  git -C "$repo" checkout -q -b fix/ride
  cat > "$repo/docs/ai/STATE.yaml" <<YAML
project_status: active
current_focus:
  type: intake_change
  ref_id: $slug
  primary_path: null
worktree:
  recommendation: not_needed
  base_ref: develop
YAML
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: state"
  run_gate "$repo" "$slug" --json
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-6706 from STATE: expected exit 0, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6706a.json"
  [[ "$(json_field "$TEST_DIR/t6706a.json" '[r.audit_base_ref, r.audit_findings, r.audit_findings_outside_diff].join(",")')" == "origin/develop,0,1" ]] \
    || log_fail "TEST-6706 from STATE: expected origin/develop,0,1: $OUT"
  run_gate "$repo" "$slug" --json --base-ref origin/main
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-6706 override: expected exit 1, got $CODE: $OUT"
  printf '%s\n' "$OUT" > "$TEST_DIR/t6706b.json"
  [[ "$(json_field "$TEST_DIR/t6706b.json" '[r.audit_base_ref, r.audit_findings >= 1, r.audit_findings_outside_diff].join(",")')" == "origin/main,true,0" ]] \
    || log_fail "TEST-6706 override: expected origin/main,true,0: $OUT"
  log_pass "TEST-6706 base ref read from STATE worktree.base_ref; --base-ref overrides it"
}

# --- pr-false-stops (TEST-9705..9707): the base of the audit part ----------

test_9705_default_branch_is_the_base() {
  log_info "TEST-9705: with another default branch and no recorded base the audit is scoped to that branch..."
  local repo slug="gate-ride"
  repo="$(new_gate_repo t9705 "$slug" done done)"
  git -C "$repo" branch -q -m main trunk
  add_false_open_doc "$repo" docs/issues/CHANGE-DRAFT-other-ride.md
  git -C "$repo" add -A && git -C "$repo" commit -q -m "add other-ride (closed but still draft)"
  git -C "$repo" push -q origin trunk
  git -C "$TEST_DIR/t9705-origin.git" symbolic-ref HEAD refs/heads/trunk
  git -C "$repo" push -q origin --delete main
  git -C "$repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
  git -C "$repo" checkout -q -b fix/ride
  echo "delivered" > "$repo/feature.txt"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: unrelated change"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t9705a.json"
  [[ "$CODE" -eq 0 && "$(json_field "$TEST_DIR/t9705a.json" '[r.audit_base_ref, r.audit_findings, r.audit_findings_outside_diff].join(",")')" == "origin/trunk,0,1" ]] \
    || log_fail "TEST-9705: a finding of the default branch must not block, got exit $CODE: $OUT"
  # The ride's own finding still does.
  echo "- ride touched this doc." >> "$repo/docs/issues/CHANGE-DRAFT-other-ride.md"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: edit other-ride doc"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t9705b.json"
  [[ "$CODE" -eq 1 && "$(json_field "$TEST_DIR/t9705b.json" '[r.audit_findings >= 1, r.audit_findings_outside_diff].join(",")')" == "true,0" ]] \
    || log_fail "TEST-9705: the ride's own finding must block, got exit $CODE: $OUT"
  # HEAD on that default branch is HEAD on the base.
  git -C "$repo" checkout -q trunk
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 && "$OUT" == *"$SCOPE_NOTE_PREFIX HEAD is on the base branch trunk"* ]] || log_fail "TEST-9705: on the default branch every finding must block, got exit $CODE: $OUT"
  # No recorded base, no origin/HEAD and no main: nothing to compare with.
  git -C "$repo" checkout -q fix/ride
  git -C "$repo" symbolic-ref --delete refs/remotes/origin/HEAD
  run_gate "$repo" "$slug"
  [[ "$CODE" -eq 1 && "$(note_count "$OUT")" == "1" && "$OUT" == *"no base is recorded"* ]] || log_fail "TEST-9705: without any base every finding must block with one NOTE, got exit $CODE: $OUT"
  log_pass "TEST-9705 the audit part compares with the default branch of the remote when no base is recorded"
}

test_9706_head_contained_in_base() {
  log_info "TEST-9706: when the base already contains HEAD, the ride's own committed finding blocks..."
  local repo slug="gate-ride" n
  repo="$(new_gate_repo t9706 "$slug" done done)"
  git -C "$repo" checkout -q -b fix/ride
  add_false_open_doc "$repo" docs/issues/CHANGE-DRAFT-other-ride.md
  git -C "$repo" add -A && git -C "$repo" commit -q -m "ride: a closed but still draft doc"
  git -C "$repo" push -q origin fix/ride:main
  local arm
  for arm in branch detached behind; do
    [[ "$arm" != detached ]] || git -C "$repo" checkout -q --detach
    if [[ "$arm" == behind ]]; then
      git -C "$repo" commit -q --allow-empty -m "later work on main"
      git -C "$repo" push -q origin HEAD:main
      git -C "$repo" checkout -q fix/ride
    fi
    run_gate "$repo" "$slug"
    n="$(note_count "$OUT")"
    [[ "$CODE" -eq 1 && "$n" == "1" && "$OUT" == *"$SCOPE_NOTE_PREFIX"*"already contains HEAD"* ]] || log_fail "TEST-9706 $arm: expected exit 1 and one NOTE, got $CODE, $n: $OUT"
    case "$OUT" in *"## audit_findings: "[1-9]*"CHANGE-DRAFT-other-ride.md"*"audit_findings_outside_diff (non-blocking): 0"*) ;; *) log_fail "TEST-9706 $arm: the finding must block: $OUT" ;; esac
  done
  run_gate "$repo" "$slug" --base-ref origin/main
  [[ "$CODE" -eq 1 && "$OUT" == *"already contains HEAD"* ]] || log_fail "TEST-9706 --base-ref: expected exit 1, got $CODE: $OUT"
  # One commit of its own and the difference counts again.
  git -C "$repo" commit -q --allow-empty -m "ride: more work"
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t9706.json"
  [[ "$CODE" -eq 0 && "$(json_field "$TEST_DIR/t9706.json" '[r.audit_findings, r.audit_findings_outside_diff].join(",")')" == "0,1" ]] || log_fail "TEST-9706: with a commit of its own the audit is scoped again, got exit $CODE: $OUT"
  log_pass "TEST-9706 an empty difference is never taken for a clean one"
}

test_9707_stranded_section_is_information() {
  log_info "TEST-9707: a stranded intake is not listed as a finding to fix..."
  local repo slug="gate-ride"
  repo="$(new_base_finding_ride t9707 "$slug")"
  mkdir -p "$repo/.git/aai/intake-pending"
  printf '{"id":"left-elsewhere","path":"docs/issues/ISSUE-DRAFT-left-elsewhere.md","reason":"local"}\n' > "$repo/.git/aai/intake-pending/left-elsewhere.json"
  local audit
  (cd "$repo" && node "$DOCS_AUDIT" --check --strict --no-event) >"$TEST_DIR/stranded-audit.log" 2>&1 || true
  audit="$(cat "$TEST_DIR/stranded-audit.log")"
  case "$audit" in *"### Stranded intakes"*"left-elsewhere"*) ;; *) log_fail "TEST-9707 precondition: docs-audit must list the stranded intake: $audit" ;; esac
  # On the base branch the audit is not scoped, so the report has that section.
  git -C "$repo" checkout -q main
  run_gate "$repo" "$slug" --json
  printf '%s\n' "$OUT" > "$TEST_DIR/t9707.json"
  [[ "$CODE" -eq 1 && "$(json_field "$TEST_DIR/t9707.json" 'r.items.audit_findings.some(i => i.includes("left-elsewhere"))')" == "false" ]] || log_fail "TEST-9707: the stranded intake must not be a finding, got exit $CODE: $OUT"
  [[ "$(json_field "$TEST_DIR/t9707.json" 'r.items.audit_findings.some(i => i.includes("CHANGE-DRAFT-other-ride.md"))')" == "true" ]] || log_fail "TEST-9707: the real finding must stay listed: $OUT"
  log_pass "TEST-9707 stranded intakes stay out of the findings, real findings stay in"
}

test_6707_skill_pr_outside_diff_text() {
  log_info "TEST-6707: SKILL_PR's NOTHING-LEFT-BEHIND GATE paragraph explains the outside-diff class..."
  local para
  para="$(awk '/NOTHING-LEFT-BEHIND GATE/{on=1} /SHARED-PAGE PUSH CHECK/{on=0} on' "$SKILL_PR")"
  [[ -n "$para" ]] || log_fail "TEST-6707: NOTHING-LEFT-BEHIND GATE paragraph not found in $SKILL_PR"
  case "$para" in *"audit_findings_outside_diff"*) ;; *) log_fail "TEST-6707: the paragraph must name audit_findings_outside_diff: $para" ;; esac
  case "$para" in *"reported, not fixed"*) ;; *) log_fail "TEST-6707: the paragraph must say the items are reported, not fixed: $para" ;; esac
  case "$para" in *"owns"*) ;; *) log_fail "TEST-6707: the paragraph must say an edited document's findings are the ride's (owns): $para" ;; esac
  log_pass "TEST-6707 SKILL_PR names the outside-diff class, reported not fixed, and ownership of edited documents"
}

# --- TEST-001 (Spec-AC-01): the whole ride, no question, nothing left ------

test_001_full_run_clean() {
  log_info "TEST-001: full run under env -i with stdin closed: exit 0, record clean, fixture docs done, main carries merge + close commits..."
  local out="$TEST_DIR/t001-out" record="$TEST_DIR/t001-record.jsonl"
  flow_env_run "$out" "$record"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-001: expected exit 0, got $CODE: $OUT"
  [[ -f "$record" ]] || log_fail "TEST-001: record file not written: $record"
  [[ "$(json_field "$record" '[r.steps_failed, r.questions_asked, r.files_left, r.docs_open].join(",")')" == "0,0,0,0" ]] \
    || log_fail "TEST-001: steps_failed/questions_asked/files_left/docs_open must all be 0: $(cat "$record")"
  local fixture="$out/target"
  abs_nonempty "$fixture" "fixture"
  local d
  for d in "$fixture"/docs/issues/*.md; do
    grep -q '^status: done$' "$d" || log_fail "TEST-001: intake doc must read status: done: $d"
  done
  local subjects; subjects="$(git -C "$fixture" log --format=%s main)"
  case "$subjects" in *"merge"*) ;; *) log_fail "TEST-001: main must carry the merge commit: $subjects" ;; esac
  case "$subjects" in *"close"*) ;; *) log_fail "TEST-001: main must carry the close commit: $subjects" ;; esac
  [[ -z "$(git -C "$fixture" status --porcelain)" ]] || log_fail "TEST-001: fixture tree must be clean after the run: $(git -C "$fixture" status --porcelain)"
  log_pass "TEST-001 full run: exit 0, clean record, docs done, merge + close on main"
}

# --- TEST-002 (Spec-AC-01, seam S1): the fixture's own layer, not ours -----

test_002_seam_fixture_layer() {
  log_info "TEST-002: origin is bare with HEAD on refs/heads/main; every step command path starts with the fixture root..."
  local out="$TEST_DIR/t001-out" fixture="$TEST_DIR/t001-out/target" origin="$TEST_DIR/t001-out/origin.git"
  # Order-independent (the file header advertises the single-test form for this
  # arm): reuse TEST-001's fixture when the suite ran in order, and build it
  # here when this arm runs alone. The flow is idempotent on its own --out.
  if [[ ! -d "$fixture" ]]; then
    log_info "TEST-002: TEST-001's fixture is absent (single-test invocation) — building it here..."
    flow_env_run "$out" "$TEST_DIR/t002-record.jsonl"
    [[ "$CODE" -eq 0 ]] || log_fail "TEST-002: the fixture-building run must exit 0, got $CODE: $OUT"
  fi
  [[ -d "$fixture" ]] || log_fail "TEST-002: fixture still missing after the build: $fixture"
  [[ "$(git -C "$origin" rev-parse --is-bare-repository)" == "true" ]] || log_fail "TEST-002: origin must be bare"
  [[ "$(git -C "$origin" symbolic-ref HEAD)" == "refs/heads/main" ]] || log_fail "TEST-002: origin HEAD must be refs/heads/main"
  [[ "$(git -C "$fixture" remote get-url origin)" == "$origin" ]] || log_fail "TEST-002: fixture origin must be the bare repo"
  local steps="$out/steps.log"
  [[ -s "$steps" ]] || log_fail "TEST-002: steps.log missing or empty: $steps"
  local n=0 line
  while IFS= read -r line; do
    case "$line" in
      *"$PROJECT_ROOT/.aai/"*) log_fail "TEST-002: a step resolves a CLI under this checkout, not the fixture: $line" ;;
    esac
    case "$line" in
      *".aai/scripts/"*)
        n=$((n + 1))
        case "$line" in *"$fixture/.aai/scripts/"*) ;; *) log_fail "TEST-002: a CLI step must resolve under the fixture root: $line" ;; esac ;;
    esac
  done < "$steps"
  [[ "$n" -ge 4 ]] || log_fail "TEST-002: expected at least four CLI steps under the fixture layer, saw $n"
  log_pass "TEST-002 seam S1: bare origin on main; $n CLI steps resolve under the fixture layer"
}

# --- TEST-003 (Spec-AC-02): a question is observed, not hung ---------------

test_003_steps_from_questions() {
  log_info "TEST-003: --steps-from with a stdin-reading step, an exit-3 step and a timeout step: exit 1, all three under questions with command, exit code and output..."
  local out="$TEST_DIR/t003-out" record="$TEST_DIR/t003-record.jsonl" steps="$TEST_DIR/t003-steps.jsonl"
  {
    # -e: a prompt whose read hits EOF aborts the step, the shape a real CLI
    # takes when it needs an answer and stdin is closed — observed, not hung.
    printf '%s\n' '{"name":"ask-operator","run":["bash","-ec","printf \"which option? \"; read -r answer; echo \"got $answer\""]}'
    printf '%s\n' '{"name":"exit-three","run":["bash","-c","echo \"refused: fixture step\"; exit 3"]}'
    printf '%s\n' '{"name":"sleeps-past-timeout","run":["bash","-c","sleep 20"],"timeout_ms":1500}'
    printf '%s\n' '{"name":"still-runs","run":["bash","-c","echo after"]}'
  } > "$steps"
  flow_env_run "$out" "$record" --steps-from "$steps"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-003: expected exit 1, got $CODE: $OUT"
  [[ -f "$record" ]] || log_fail "TEST-003: record not written"
  [[ "$(json_field "$record" 'r.steps_total')" == "4" ]] || log_fail "TEST-003: steps_total must be 4: $(cat "$record")"
  [[ "$(json_field "$record" 'r.steps_failed')" == "3" ]] || log_fail "TEST-003: steps_failed must be 3: $(cat "$record")"
  # Spec-AC-28 (TDD run 9): none of these three fixture steps ever touches the
  # real HITL channel (docs/ai/hitl-channel.json) -- a bash `read` on closed
  # stdin, a plain `exit 3`, and a timeout are ordinary step FAILURES, not an
  # asked question. questions_asked now counts only entries whose
  # hitl_entries > 0, so it is 0 here even though all three are failures; the
  # problem log (questions.length) still lists all three unchanged.
  [[ "$(json_field "$record" 'r.questions_asked')" == "0" ]] || log_fail "TEST-003: questions_asked must be 0 -- none of these three failures touched the HITL channel: $(cat "$record")"
  [[ "$(json_field "$record" 'r.questions.length')" == "3" ]] || log_fail "TEST-003: questions must list 3 entries"
  [[ "$(json_field "$record" 'r.questions[0].step')" == "ask-operator" ]] || log_fail "TEST-003: first question must be the stdin step"
  [[ "$(json_field "$record" 'r.questions[0].exit_code')" != "0" ]] || log_fail "TEST-003: the stdin-reading step must not exit 0 with stdin closed"
  case "$(json_field "$record" 'r.questions[0].command')" in *"read -r answer"*) ;; *) log_fail "TEST-003: question must carry its command" ;; esac
  case "$(json_field "$record" 'r.questions[0].output')" in *"which option?"*) ;; *) log_fail "TEST-003: question must carry the step's output text" ;; esac
  [[ "$(json_field "$record" 'r.questions[1].exit_code')" == "3" ]] || log_fail "TEST-003: exit-three step must record exit code 3"
  case "$(json_field "$record" 'r.questions[1].output')" in *"refused: fixture step"*) ;; *) log_fail "TEST-003: exit-three output missing" ;; esac
  [[ "$(json_field "$record" 'r.questions[2].timed_out')" == "true" ]] || log_fail "TEST-003: the sleeping step must be recorded as timed out: $(cat "$record")"
  log_pass "TEST-003 questions recorded with command, exit code, output; timeout observed, not hung"
}

# --- TEST-564 (Spec-AC-28): questions_asked counts only steps that actually
# asked a human, never a step that merely failed ----------------------------

test_564_questions_are_not_failures() {
  log_info "TEST-564: two failed steps, zero HITL entries -> questions_asked 0 while steps_failed and the questions problem log still hold both..."
  local out="$TEST_DIR/t564-out" record="$TEST_DIR/t564-record.jsonl" steps="$TEST_DIR/t564-steps.jsonl"
  {
    printf '%s\n' '{"name":"boom-one","run":["bash","-c","echo boom-one; exit 2"]}'
    printf '%s\n' '{"name":"boom-two","run":["bash","-c","echo boom-two; exit 5"]}'
  } > "$steps"
  flow_env_run "$out" "$record" --steps-from "$steps"
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-564: expected exit 1, got $CODE: $OUT"
  [[ "$(json_field "$record" 'r.steps_total')" == "2" ]] || log_fail "TEST-564: steps_total must be 2: $(cat "$record")"
  [[ "$(json_field "$record" 'r.steps_failed')" == "2" ]] || log_fail "TEST-564: steps_failed must be 2: $(cat "$record")"
  [[ "$(json_field "$record" 'r.questions.length')" == "2" ]] \
    || log_fail "TEST-564: the questions problem log must still hold both entries: $(cat "$record")"
  [[ "$(json_field "$record" 'r.questions_asked')" == "0" ]] \
    || log_fail "TEST-564: questions_asked must be 0 -- neither failure touched the HITL channel, so a failed step must not be counted as an asked question: $(cat "$record")"
  log_pass "TEST-564 two failed steps, zero HITL entries -> questions_asked 0, steps_failed 2, questions log holds both"
}

# --- TEST-573 (Spec-AC-33): append-event.mjs learns pr_sweep and refuses a
# self-contradictory record whole, nothing written -------------------------

test_573_pr_sweep_record_refuses_contradiction() {
  log_info "TEST-573: four contradictory pr_sweep payloads are refused with nothing appended; one consistent record per outcome appends exactly one line..."
  local d out events
  d="$TEST_DIR/t573"
  out="$TEST_DIR/t573-out"
  events="$d/docs/ai/EVENTS.jsonl"
  mkdir -p "$d/docs/ai"
  : > "$events"

  append_sweep() {
    (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t573-ride "$@") >"$out" 2>&1
  }
  line_count() { wc -l < "$events" | tr -d ' '; }

  local before after code

  # Contradiction 1: swept with no thread seen (reviewer_bots=expected).
  before="$(line_count)"
  code=0; append_sweep --pr 901 --lane heavy --reviewer-bots expected --threads-seen 0 --threads-unresolved 0 --outcome swept || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-573: swept with threads_seen=0 must be refused, got exit 0: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$before" ]] || log_fail "TEST-573: a refused swept/no-thread record must append nothing (before=$before after=$after)"

  # Contradiction 2: skipped_fast_lane on the heavy lane.
  before="$after"
  code=0; append_sweep --pr 901 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 --outcome skipped_fast_lane || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-573: skipped_fast_lane on the heavy lane must be refused, got exit 0: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$before" ]] || log_fail "TEST-573: a refused skipped_fast_lane/heavy record must append nothing"

  # Contradiction 3: internal_substituted while reviewer_bots=expected.
  before="$after"
  code=0; append_sweep --pr 901 --lane heavy --reviewer-bots expected --threads-seen 0 --threads-unresolved 0 --outcome internal_substituted || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-573: internal_substituted while reviewer_bots=expected must be refused, got exit 0: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$before" ]] || log_fail "TEST-573: a refused internal_substituted/expected record must append nothing"

  # Contradiction 4: threads_unresolved above zero, otherwise an outcome-valid swept record.
  before="$after"
  code=0; append_sweep --pr 901 --lane heavy --reviewer-bots expected --threads-seen 2 --threads-unresolved 1 --outcome swept || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-573: threads_unresolved=1 must be refused, got exit 0: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$before" ]] || log_fail "TEST-573: a refused threads_unresolved record must append nothing"

  # Contradiction 5 (T1, validation-round1): swept with threads_seen > 0 but
  # reviewer_bots != expected must ALSO be refused -- the reviewer_bots half
  # of contradiction 1's OR is a separate, independently-pinned property from
  # the threads_seen half contradiction 1 above already covers.
  before="$after"
  code=0; append_sweep --pr 901 --lane heavy --reviewer-bots none --threads-seen 2 --threads-unresolved 0 --outcome swept || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-573: swept with reviewer_bots=none (threads_seen>0) must be refused, got exit 0: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$before" ]] || log_fail "TEST-573: a refused swept/reviewer_bots-none record must append nothing"

  # Contradiction 6 (B3, validation-round1): a non-numeric count is a usage
  # error, refused whole with the offending field named -- not silently
  # coerced to NaN and written as a null count.
  before="$after"
  code=0; append_sweep --pr 901 --lane heavy --reviewer-bots expected --threads-seen abc --threads-unresolved xyz --outcome swept || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-573: a non-numeric --threads-seen must be refused, got exit 0: $(cat "$out")"
  grep -qF "threads-seen" "$out" || log_fail "TEST-573: the non-numeric-count refusal does not name --threads-seen: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$before" ]] || log_fail "TEST-573: a refused non-numeric-count record must append nothing"

  # One consistent record per outcome: each appends exactly one line.
  before="$after"
  code=0; append_sweep --pr 902 --lane heavy --reviewer-bots expected --threads-seen 2 --threads-unresolved 0 --outcome swept || code=$?
  [[ "$code" -eq 0 ]] || log_fail "TEST-573: a consistent swept record must be accepted, exit $code: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$((before + 1))" ]] || log_fail "TEST-573: the consistent swept record must append exactly one line (before=$before after=$after)"

  before="$after"
  code=0; append_sweep --pr 903 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 --outcome skipped_fast_lane || code=$?
  [[ "$code" -eq 0 ]] || log_fail "TEST-573: a consistent skipped_fast_lane record must be accepted, exit $code: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$((before + 1))" ]] || log_fail "TEST-573: the consistent skipped_fast_lane record must append exactly one line"

  before="$after"
  code=0; append_sweep --pr 904 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 --outcome internal_substituted || code=$?
  [[ "$code" -eq 0 ]] || log_fail "TEST-573: a consistent internal_substituted record must be accepted, exit $code: $(cat "$out")"
  after="$(line_count)"
  [[ "$after" == "$((before + 1))" ]] || log_fail "TEST-573: the consistent internal_substituted record must append exactly one line"

  local cnt; cnt="$(grep -cF '"event":"pr_sweep"' "$events" || true)"
  [[ "$cnt" == "3" ]] || log_fail "TEST-573: expected exactly 3 pr_sweep lines in EVENTS.jsonl, got $cnt"

  log_pass "TEST-573 (Spec-AC-33) the four contradictions are refused with nothing appended; a consistent record per outcome appends exactly one line"
}

# --- TEST-584 (Spec-AC-33, validation-round2 T-NEW-2): threads_unresolved --
# owns its OWN refusal arm, independent of threads_seen ---------------------
#
# T-NEW-2: TEST-573's contradiction-6 arm passes BOTH --threads-seen abc AND
# --threads-unresolved xyz, and the refusal fires on threads_seen (the field
# checked first) — so append-event.mjs's parsing of threads_unresolved could
# be reverted to the exact NaN-coercing `Number(args.threads_unresolved ?? 0)`
# expression B3 reported and no test would notice. Pinned here directly: a
# VALID --threads-seen with an INVALID --threads-unresolved must be refused
# naming --threads-unresolved specifically, and append nothing.
test_584_pr_sweep_threads_unresolved_owns_its_arm() {
  log_info "TEST-584: a non-numeric --threads-unresolved is refused naming itself, independent of a VALID --threads-seen (Spec-AC-33)..."
  local d out events before after code
  d="$TEST_DIR/t584"
  out="$TEST_DIR/t584-out"
  events="$d/docs/ai/EVENTS.jsonl"
  mkdir -p "$d/docs/ai"
  : > "$events"

  before="$(wc -l < "$events" | tr -d ' ')"
  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t584-ride --pr 950 --lane heavy \
    --reviewer-bots expected --threads-seen 2 --threads-unresolved xyz --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-584: a non-numeric --threads-unresolved (with a valid --threads-seen) must be refused, got exit 0: $(cat "$out")"
  grep -qF "threads-unresolved" "$out" || log_fail "TEST-584: the refusal does not name --threads-unresolved: $(cat "$out")"
  after="$(wc -l < "$events" | tr -d ' ')"
  [[ "$after" == "$before" ]] || log_fail "TEST-584: a refused non-numeric threads_unresolved record must append nothing (before=$before after=$after)"

  # Control: the SAME payload with threads_unresolved valid (0) is accepted.
  before="$after"
  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t584-ride --pr 951 --lane heavy \
    --reviewer-bots expected --threads-seen 2 --threads-unresolved 0 --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -eq 0 ]] || log_fail "TEST-584: control (valid threads_unresolved) must be accepted, got exit $code: $(cat "$out")"
  after="$(wc -l < "$events" | tr -d ' ')"
  [[ "$after" == "$((before + 1))" ]] || log_fail "TEST-584: the control record must append exactly one line"

  log_pass "TEST-584 (Spec-AC-33) --threads-unresolved is refused on its own bad value, naming itself, independent of --threads-seen"
}

# --- TEST-585 (Spec-AC-33, validation-round2 T-NEW-3): a count is a --------
# non-negative INTEGER — a float is refused, pinned directly -----------------
#
# T-NEW-3: the alphabetic case ("abc") is the only shape TEST-573 exercises;
# "2.5" being refused was true of the shipped code but held by no test, so
# widening the digit regex to accept floats stayed green. Pinned here for
# both count fields.
test_585_pr_sweep_count_rejects_float() {
  log_info "TEST-585: a fractional --threads-seen / --threads-unresolved is refused as a non-integer count (Spec-AC-33)..."
  local d out events code
  d="$TEST_DIR/t585"
  out="$TEST_DIR/t585-out"
  events="$d/docs/ai/EVENTS.jsonl"
  mkdir -p "$d/docs/ai"
  : > "$events"

  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t585-ride --pr 960 --lane heavy \
    --reviewer-bots expected --threads-seen 1.5 --threads-unresolved 0 --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-585: --threads-seen 1.5 must be refused, got exit 0: $(cat "$out")"
  grep -qF "threads-seen" "$out" || log_fail "TEST-585: the refusal does not name --threads-seen: $(cat "$out")"
  [[ -s "$events" ]] && log_fail "TEST-585: a refused fractional threads_seen record must append nothing: $(cat "$events")"

  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t585-ride --pr 961 --lane heavy \
    --reviewer-bots expected --threads-seen 2 --threads-unresolved 2.5 --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-585: --threads-unresolved 2.5 must be refused, got exit 0: $(cat "$out")"
  grep -qF "threads-unresolved" "$out" || log_fail "TEST-585: the refusal does not name --threads-unresolved: $(cat "$out")"
  [[ -s "$events" ]] && log_fail "TEST-585: a refused fractional threads_unresolved record must append nothing: $(cat "$events")"

  log_pass "TEST-585 (Spec-AC-33) a fractional count is refused, not silently truncated or accepted"
}

# --- TEST-586 (Spec-AC-33, validation-round2 NB-5): --pr is a count field --
# too — the SAME parseSweepCount helper covers it, pinned directly ----------
#
# NB-5: `pr: Number(args.pr)` was the sibling of B3, three lines from its
# fix: "abc" silently minted "pr":null and "0x181" minted "pr":385 for a PR
# number nobody typed. A null-PR record is unfindable (fails closed), but a
# hex/typo'd PR number mints a merge-readiness record for the WRONG PR.
#
# validation-round3 D1 / Amendment 19: two more shapes pinned directly. A
# fractional --pr (385.0) must be refused whole, never truncated to an
# integer PR nobody typed (the shipped /^[0-9]+$/ rule already refuses it;
# this arm was simply unpinned). And --pr 0 must be refused: parseSweepCount
# legitimately accepts 0 for a COUNT field, but a pull request is never
# numbered 0, so append-event.mjs refuses it with its own explicit check.
test_586_pr_sweep_pr_field_rejects_garbage() {
  log_info "TEST-586: a non-integer --pr (alphabetic, hex-looking, or fractional) or --pr 0 is refused, never silently coerced (Spec-AC-33)..."
  local d out events code
  d="$TEST_DIR/t586"
  out="$TEST_DIR/t586-out"
  events="$d/docs/ai/EVENTS.jsonl"
  mkdir -p "$d/docs/ai"
  : > "$events"

  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t586-ride --pr abc --lane heavy \
    --reviewer-bots expected --threads-seen 2 --threads-unresolved 0 --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-586: --pr abc must be refused, got exit 0: $(cat "$out")"
  grep -qF -- "--pr" "$out" || log_fail "TEST-586: the refusal does not name --pr: $(cat "$out")"
  [[ -s "$events" ]] && log_fail "TEST-586: a refused --pr abc record must append nothing: $(cat "$events")"

  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t586-ride --pr 0x181 --lane heavy \
    --reviewer-bots expected --threads-seen 2 --threads-unresolved 0 --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-586: --pr 0x181 must be refused (never silently reinterpreted as PR 385), got exit 0: $(cat "$out")"
  grep -qF -- "--pr" "$out" || log_fail "TEST-586: the 0x181 refusal does not name --pr: $(cat "$out")"
  [[ -s "$events" ]] && log_fail "TEST-586: a refused --pr 0x181 record must append nothing: $(cat "$events")"

  # validation-round3 D1: a fractional PR number must be refused whole, never
  # silently truncated to the integer part (--threads-seen/--threads-unresolved
  # already pin the float boundary for the count fields; --pr owns its own arm).
  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t586-ride --pr 385.0 --lane heavy \
    --reviewer-bots expected --threads-seen 2 --threads-unresolved 0 --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-586: --pr 385.0 must be refused (never silently truncated to PR 385), got exit 0: $(cat "$out")"
  grep -qF -- "--pr" "$out" || log_fail "TEST-586: the 385.0 refusal does not name --pr: $(cat "$out")"
  [[ -s "$events" ]] && log_fail "TEST-586: a refused --pr 385.0 record must append nothing: $(cat "$events")"

  # validation-round3 (Amendment 19): --pr 0 is a non-negative integer, so
  # parseSweepCount's shared count rule alone accepts it -- but a pull request
  # is never numbered 0. Must be refused, naming --pr.
  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t586-ride --pr 0 --lane heavy \
    --reviewer-bots expected --threads-seen 2 --threads-unresolved 0 --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -ne 0 ]] || log_fail "TEST-586: --pr 0 must be refused (there is no PR 0), got exit 0: $(cat "$out")"
  grep -qF -- "--pr" "$out" || log_fail "TEST-586: the --pr 0 refusal does not name --pr: $(cat "$out")"
  [[ -s "$events" ]] && log_fail "TEST-586: a refused --pr 0 record must append nothing: $(cat "$events")"

  # Control: a real integer PR is accepted.
  code=0
  (cd "$d" && node "$APPEND_EVENT" --event pr_sweep --ref t586-ride --pr 385 --lane heavy \
    --reviewer-bots expected --threads-seen 2 --threads-unresolved 0 --outcome swept) >"$out" 2>&1 || code=$?
  [[ "$code" -eq 0 ]] || log_fail "TEST-586: control --pr 385 must be accepted, got exit $code: $(cat "$out")"
  grep -qF '"pr":385' "$events" || log_fail "TEST-586: the accepted record must carry pr:385: $(cat "$events")"

  log_pass "TEST-586 (Spec-AC-33) --pr is validated by the same non-negative-integer rule as the count fields (plus its own positive-integer floor), never silently coerced or truncated"
}

# --- TEST-006 (Spec-AC-04): the record reads the gate, never recomputes ----

test_006_record_reads_gate_and_skill_pr_wiring() {
  log_info "TEST-006: record gate fields equal the gate's --json on the same fixture (planted untracked file moves both to 1); SKILL_PR wires the gate between close and push with STOP..."
  local out="$TEST_DIR/t006-out" record="$TEST_DIR/t006-record.jsonl" steps="$TEST_DIR/t006-steps.jsonl"
  # Default steps plus one planted step that leaves an untracked file behind
  # right before the gate reads the fixture.
  node "$FLOW" --print-steps > "$steps"
  [[ -s "$steps" ]] || log_fail "TEST-006: --print-steps produced nothing"
  printf '%s\n' '{"name":"plant-leftover","run":["bash","-c","echo leftover > {fixture}/leftover.txt"]}' >> "$steps"
  flow_env_run "$out" "$record" --steps-from "$steps"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-006: a leftover file is a finding, not a failed step; expected exit 0, got $CODE: $OUT"
  local fixture="$out/target" gate_json="$TEST_DIR/t006-gate.json" ref
  ref="$(json_field "$record" 'r.gate_ref')"
  [[ -n "$ref" && "$ref" != "null" ]] || log_fail "TEST-006: record must name the gate_ref it was read for"
  CODE=0
  node "$fixture/.aai/scripts/nothing-left-behind.mjs" --root "$fixture" --ref "$ref" --json > "$gate_json" 2>/dev/null || CODE=$?
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-006: the gate on the mutated fixture must exit 1, got $CODE: $(cat "$gate_json")"
  local rec_triple gate_triple
  rec_triple="$(json_field "$record" '[r.files_left, r.docs_open, r.registry_self_items].join(",")')"
  gate_triple="$(json_field "$gate_json" '[r.files_left, r.docs_open, r.registry_self_items].join(",")')"
  [[ "$rec_triple" == "$gate_triple" ]] || log_fail "TEST-006: record triple $rec_triple != gate triple $gate_triple"
  [[ "$rec_triple" == "1,0,0" ]] || log_fail "TEST-006: the planted file must move files_left to 1 in both: $rec_triple"
  # Grep contract on SKILL_PR: the gate line sits after the close ceremony and
  # before the push line, and the surrounding text says STOP.
  # Pipe-free line lookups: `grep`, piped into `head`, piped into `cut`, dies silently under pipefail
  # when a needle is absent (the RED shape of this very arm).
  first_line_of() {  # <fixed needle> <file> -> line number or empty
    local hit; hit="$(grep -n -m1 -F -- "$1" "$2" || true)"
    printf '%s' "${hit%%:*}"
  }
  local close_ln gate_ln push_ln
  close_ln="$(first_line_of 'close-work-item.mjs --ref <slug>' "$SKILL_PR")"
  gate_ln="$(first_line_of 'nothing-left-behind.mjs --ref <slug>' "$SKILL_PR")"
  push_ln="$(first_line_of 'git push -u origin <branch>' "$SKILL_PR")"
  [[ -n "$close_ln" && -n "$gate_ln" && -n "$push_ln" ]] || log_fail "TEST-006: SKILL_PR must name close-work-item (line '$close_ln'), nothing-left-behind (line '$gate_ln') and the push (line '$push_ln')"
  [[ "$close_ln" -lt "$gate_ln" && "$gate_ln" -lt "$push_ln" ]] || log_fail "TEST-006: SKILL_PR order must be close ($close_ln) < gate ($gate_ln) < push ($push_ln)"
  local window; window="$(sed -n "$((gate_ln - 2)),$((gate_ln + 6))p" "$SKILL_PR")"
  case "$window" in *STOP*) ;; *) log_fail "TEST-006: the gate bullet must say STOP on non-zero: $window" ;; esac
  log_pass "TEST-006 record reads the gate (1,0,0 in both); SKILL_PR wires the gate between close and push with STOP"
}

# --- TEST-007 (Spec-AC-05): append-only record, --diff is the verdict ------

test_007_record_append_only_and_diff() {
  log_info "TEST-007: two runs append two lines, first byte-identical; every field present; --diff 0 on equal, 1 when files_left rose; tokens median null / 1640003..."
  local record="$TEST_DIR/t007-record.jsonl" out1="$TEST_DIR/t007-out1" out2="$TEST_DIR/t007-out2" steps="$TEST_DIR/t007-steps.jsonl"
  # Run 1 — clean, no --metrics.
  flow_env_run "$out1" "$record"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-007 run1: expected exit 0, got $CODE: $OUT"
  [[ "$(wc -l < "$record" | tr -d ' ')" == "1" ]] || log_fail "TEST-007 run1: record must have exactly one line"
  local first; first="$(head -1 "$record")"
  local f
  for f in v run_utc aai_version node_major os_family steps_total steps_failed questions_asked questions \
           files_left docs_open audit_findings registry_self_items tokens_median_last10 tokens_ceiling ci_docs_only_full_run; do
    [[ "$(json_field "$record" "Object.prototype.hasOwnProperty.call(r, \"$f\")")" == "true" ]] || log_fail "TEST-007: record lacks field $f: $first"
  done
  [[ "$(json_field "$record" 'r.v')" == "1" ]] || log_fail "TEST-007: v must be 1"
  [[ "$(json_field "$record" 'r.tokens_ceiling')" == "1640003" ]] || log_fail "TEST-007: tokens_ceiling must be 1640003"
  [[ "$(json_field "$record" 'r.tokens_median_last10')" == "null" ]] || log_fail "TEST-007: tokens_median_last10 must be null without --metrics"
  [[ "$(json_field "$record" 'r.aai_version')" == "$(sed -n 's/^- Version: //p' "$PROJECT_ROOT/docs/ai/AAI_VERSION.md" | qhead -1)" ]] \
    || log_fail "TEST-007: aai_version must be read from docs/ai/AAI_VERSION.md"
  [[ "$(json_field "$record" 'typeof r.ci_docs_only_full_run')" == "boolean" ]] || log_fail "TEST-007: ci_docs_only_full_run must be a boolean"
  # --diff with one line: nothing to compare, exit 0 and say so.
  CODE=0; OUT="$(node "$FLOW" --diff --record "$record" 2>&1)" || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-007: --diff on a single line must exit 0: $OUT"
  # Run 2 — the SAME clean flow with a fixture metrics ledger of ten known rides.
  local ledger="$TEST_DIR/t007-metrics.jsonl" i
  : > "$ledger"
  for i in 735322 855025 1045424 1276927 1348307 1931699 2223982 2287044 3269106 4316563; do
    printf '{"date_utc":"2026-08-31","ref_id":"ride-%s","agent_runs":[{"role":"Implementation","note":"usage_total_tokens=%s (harness total)"}],"verdict":"PASS"}\n' "$i" "$i" >> "$ledger"
  done
  # An eleventh ride WITHOUT a usage marker must not enter the median.
  printf '{"date_utc":"2026-09-01","ref_id":"ride-unmarked","agent_runs":[{"role":"Implementation","note":"no capture"}],"verdict":"PASS"}\n' >> "$ledger"
  flow_env_run "$out2" "$record" --metrics "$ledger"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-007 run2: expected exit 0, got $CODE: $OUT"
  [[ "$(wc -l < "$record" | tr -d ' ')" == "2" ]] || log_fail "TEST-007 run2: record must have exactly two lines"
  [[ "$(head -1 "$record")" == "$first" ]] || log_fail "TEST-007: the first line must stay byte-identical"
  [[ "$(json_field "$record" 'r.tokens_median_last10')" == "1640003" ]] || log_fail "TEST-007: tokens_median_last10 must be 1640003 on the fixture ledger: $(tail -1 "$record")"
  CODE=0; OUT="$(node "$FLOW" --diff --record "$record" 2>&1)" || CODE=$?
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-007: --diff on equal counts must exit 0: $OUT"
  # Run 3 — planted leftover raises files_left: --diff exits 1 and names the field.
  node "$FLOW" --print-steps > "$steps"
  printf '%s\n' '{"name":"plant-leftover","run":["bash","-c","echo leftover > {fixture}/leftover.txt"]}' >> "$steps"
  flow_env_run "$TEST_DIR/t007-out3" "$record" --steps-from "$steps"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-007 run3: expected exit 0, got $CODE: $OUT"
  [[ "$(wc -l < "$record" | tr -d ' ')" == "3" ]] || log_fail "TEST-007 run3: record must have three lines"
  [[ "$(head -1 "$record")" == "$first" ]] || log_fail "TEST-007: the first line must still be byte-identical after run 3"
  CODE=0; OUT="$(node "$FLOW" --diff --record "$record" 2>&1)" || CODE=$?
  [[ "$CODE" -eq 1 ]] || log_fail "TEST-007: --diff must exit 1 when files_left rose, got $CODE: $OUT"
  case "$OUT" in *"files_left"*"0"*"1"*) ;; *) log_fail "TEST-007: --diff must name files_left with both values: $OUT" ;; esac
  log_pass "TEST-007 record append-only; fields present; --diff 0 on equal, 1 on a raised files_left; median null / 1640003"
}

# --- TEST-417 (Spec-AC-10) --------------------------------------------------
# The append SHALL go through the SAME lock discipline the other docs/ai/
# ledgers use (tests/skills/lib/append-lock.sh, ported to Node as
# .aai/scripts/lib/append-lock.mjs — mkdir-mutex-beside-the-file,
# staleness-timeout reclaim, AAI_APPEND_LOCK_TIMEOUT override). Two halves:
#   1. 12 REAL concurrent golden-flow rides append 12 whole, parseable
#      records to the SAME --record file, and the one pre-existing line
#      (seeded first) stays an exact byte prefix.
#   2. A lock another process is genuinely holding makes the run REPORT the
#      refusal (non-zero exit, a message naming the lock) rather than write
#      around it -- this is the half that cannot pass on the pre-change code
#      at all, since it has no lock to consult: on this filesystem a single
#      small appendFileSync() is atomic in practice (confirmed empirically
#      during planning), so part 1 alone would not reliably RED.
# ---------------------------------------------------------------------------
test_417_locked_concurrent_appends() {
  log_info "TEST-417: 12 concurrent appends produce 12 whole parseable records with the pre-existing bytes a prefix; a held lock is reported, not written around..."
  local record="$TEST_DIR/t417-record.jsonl"
  flow_env_run "$TEST_DIR/t417-out0" "$record"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-417 seed run: expected exit 0, got $CODE: $OUT"
  local first; first="$(head -1 "$record")"

  mkdir -p "$TEST_DIR/home"
  local i pids=()
  for i in $(seq 1 12); do
    (
      env -i PATH="$PATH" HOME="$TEST_DIR/home" TMPDIR="$TEST_DIR" \
        node "$FLOW" --out "$TEST_DIR/t417-out$i" --record "$record" </dev/null \
        >"$TEST_DIR/t417-log$i" 2>&1
    ) &
    pids+=("$!")
  done
  local p rc12=0
  for p in "${pids[@]}"; do
    wait "$p" || rc12=1
  done
  [[ "$rc12" -eq 0 ]] || log_fail "TEST-417: at least one of the 12 concurrent runs exited non-zero (see $TEST_DIR/t417-log*)"

  local total; total="$(wc -l < "$record" | tr -d ' ')"
  [[ "$total" -eq 13 ]] || log_fail "TEST-417: expected 13 lines (1 seed + 12 concurrent), got $total"
  [[ "$(head -1 "$record")" == "$first" ]] || log_fail "TEST-417: the pre-existing first line must stay an exact byte prefix"
  local bad
  bad="$(node -e '
    const fs = require("node:fs");
    const lines = fs.readFileSync(process.argv[1], "utf8").split("\n").filter(l => l.trim());
    let n = 0;
    for (const l of lines) { try { JSON.parse(l); } catch { n++; } }
    process.stdout.write(String(n));
  ' "$record")"
  [[ "$bad" -eq 0 ]] || log_fail "TEST-417: $bad of the 13 lines did not parse as whole JSON"

  # Half 2: a REAL holder — using the same append-lock.mjs library, so the
  # protocol is identical — takes the lock and keeps its stamp fresh (a
  # continuous 200ms refresh) so it can never be misread as abandoned. A
  # static pre-created lock directory was tried first and is WRONG: golden-
  # flow's own fixture build (git init, template rendering, 40 steps) takes
  # several real seconds before it ever reaches the lock, so any fixed
  # AAI_APPEND_LOCK_TIMEOUT either misjudges a pre-planted lock as stale on
  # the very first check (timeout too small) or lets the contender simply
  # outlast a fixed-duration holder (timeout too large) — both raced the
  # ride's own unpredictable startup latency. A continuously-refreshed
  # holder decouples the two: age never grows, so the contender is
  # GUARANTEED to exhaust its own short patience while the lock is still
  # genuinely, demonstrably held, however long the ride took to get there.
  cat > "$TEST_DIR/lock-holder.mjs" <<'HOLDER'
import fs from 'node:fs';
import path from 'node:path';
const [, , libUrl, record, holdMs] = process.argv;
const { withAppendLock } = await import(libUrl);
const lockDir = `${record}.aai-lock`;
withAppendLock(record, () => {
  const until = Date.now() + Number(holdMs);
  while (Date.now() < until) {
    try { fs.writeFileSync(path.join(lockDir, 'stamp'), String(Math.floor(Date.now() / 1000))); } catch { /* holder keeps trying */ }
    Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 200);
  }
});
HOLDER
  # Hold "forever" (the holder is killed the instant the contender returns,
  # line below): a fixed 15 s window lost the race to the contender's own
  # fixture build under load (validation round 6 F-I), which then acquired a
  # released lock and read as "written around".
  local hold_ms=600000
  node "$TEST_DIR/lock-holder.mjs" "file://$APPEND_LOCK_MJS" "$record" "$hold_ms" &
  local holder_pid=$!
  sleep 0.3   # let the holder win the mkdir race before the contender starts

  local before_total="$total" code2=0 out2
  out2="$(env -i PATH="$PATH" HOME="$TEST_DIR/home" TMPDIR="$TEST_DIR" AAI_APPEND_LOCK_TIMEOUT=2 \
    node "$FLOW" --out "$TEST_DIR/t417-outlock" --record "$record" </dev/null 2>&1)" || code2=$?

  kill "$holder_pid" >/dev/null 2>&1 || true
  wait "$holder_pid" 2>/dev/null || true
  rm -rf "$record.aai-lock"

  [[ "$code2" -ne 0 ]] || log_fail "TEST-417: a run that could not acquire the append lock must not exit 0: $out2"
  case "$out2" in *lock*) ;; *) log_fail "TEST-417: the refusal must name the lock: $out2" ;; esac
  local after_total; after_total="$(wc -l < "$record" | tr -d ' ')"
  [[ "$after_total" -eq "$before_total" ]] \
    || log_fail "TEST-417: a lock that could not be taken must not be written around (before $before_total, after $after_total)"

  log_pass "TEST-417 (Spec-AC-10) 12 concurrent appends produced 13 whole parseable records with the pre-existing bytes an exact prefix, and a held lock was reported rather than bypassed"
}

# --- TEST-3733 (SPEC-0291 Spec-AC-07): a reopened ride is one ride in the median
test_3733_median_folds_a_reopened_ride() {
  log_info "TEST-3733: tokens_median_last10 counts a two-segment ref once, with its segments' tokens summed..."
  local out="$TEST_DIR/t3733-out" record="$TEST_DIR/t3733-record.jsonl"
  local ledger="$TEST_DIR/t3733-metrics.jsonl"
  printf '{"date_utc":"2026-11-10","ref_id":"ride-a","agent_runs":[{"role":"Implementation","note":"usage_total_tokens=100"}],"verdict":"PASS"}\n' > "$ledger"
  printf '{"date_utc":"2026-11-11","ref_id":"ride-b","agent_runs":[{"role":"Implementation","note":"usage_total_tokens=1000"}],"verdict":"PASS"}\n' >> "$ledger"
  printf '{"date_utc":"2026-11-12","ref_id":"ride-a","agent_runs":[{"role":"Code Review","note":"usage_total_tokens=300"}],"verdict":"PASS","flush_segment":2}\n' >> "$ledger"
  flow_env_run "$out" "$record" --metrics "$ledger"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-3733: expected exit 0, got $CODE: $OUT"
  [[ "$(json_field "$record" 'r.tokens_median_last10')" == "700" ]] \
    || log_fail "TEST-3733: two rides (ride-a 100+300 summed, ride-b 1000) give median 700, not the per-line median: $(tail -1 "$record")"
  log_pass "TEST-3733 tokens_median_last10 folds a reopened ride's segments into one ride (median 700)"
}

# --- recover-archived-state-runs (TEST-3746/3747, Spec-AC-10) -----------------
# write_recovery_median_ledger <file> — eleven PASS rides (usage 100..1100 in
# ledger order), then a recovery line for ride 1 (5000) and an all-recovery
# ride (5000). A recovery line is `verdict` null with a `reconstructed` object.
write_recovery_median_ledger() {
  local f="$1" i
  : > "$f"
  for i in 1 2 3 4 5 6 7 8 9 10 11; do
    printf '{"date_utc":"2026-10-%02d","ref_id":"med-%d","agent_runs":[{"role":"Implementation","note":"usage_total_tokens=%d"}],"verdict":"PASS"}\n' "$i" "$i" "$((i * 100))" >> "$f"
  done
  printf '{"date_utc":"2026-11-15","ref_id":"med-1","flush_segment":2,"agent_runs":[{"role":"Planning","note":"usage_total_tokens=5000"}],"verdict":null,"reconstructed":{"source":"docs/ai/archive/a/STATE.yaml","reason":"role runs held only by archived STATE copies; recovered by metrics-flush --recover-archives (recover-archived-state-runs); verdict unknown","recovered_utc":"2026-11-15T00:00:00Z"}}\n' >> "$f"
  printf '{"date_utc":"2026-11-15","ref_id":"med-old","agent_runs":[{"role":"Planning","note":"usage_total_tokens=5000"}],"verdict":null,"reconstructed":{"source":"docs/ai/archive/b/STATE.yaml","reason":"role runs held only by archived STATE copies; recovered by metrics-flush --recover-archives (recover-archived-state-runs); verdict unknown","recovered_utc":"2026-11-15T00:00:00Z"}}\n' >> "$f"
}

test_3746_median_skips_all_recovery_rides() {
  log_info "TEST-3746: tokens_median_last10 leaves an all-recovery ride out of the last ten..."
  local out="$TEST_DIR/t3746-out" record="$TEST_DIR/t3746-record.jsonl" ledger="$TEST_DIR/t3746-metrics.jsonl"
  write_recovery_median_ledger "$ledger"
  flow_env_run "$out" "$record" --metrics "$ledger"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-3746: expected exit 0, got $CODE: $OUT"
  [[ "$(json_field "$record" 'r.tokens_median_last10')" == "650" ]] \
    || log_fail "TEST-3746: the median over rides 2..11 is 650 (the all-recovery ride must not displace a real ride): $(tail -1 "$record")"
  log_pass "TEST-3746 tokens_median_last10 skips an all-recovery ride (median 650)"
}

test_3747_median_keeps_a_ride_at_its_base_position() {
  log_info "TEST-3747: a ride with a later recovery line keeps its first-line position in the median..."
  local out="$TEST_DIR/t3747-out" record="$TEST_DIR/t3747-record.jsonl" ledger="$TEST_DIR/t3747-metrics.jsonl"
  write_recovery_median_ledger "$ledger"
  flow_env_run "$out" "$record" --metrics "$ledger"
  [[ "$CODE" -eq 0 ]] || log_fail "TEST-3747: expected exit 0, got $CODE: $OUT"
  local got; got="$(json_field "$record" 'r.tokens_median_last10')"
  [[ "$got" != "750" ]] \
    || log_fail "TEST-3747: ride 1 was moved to its recovery line's position (the median it takes there is 750): $(tail -1 "$record")"
  [[ "$got" == "650" ]] || log_fail "TEST-3747: ride 1 stays first, so the median is 650, got $got: $(tail -1 "$record")"
  log_pass "TEST-3747 a ride with a later recovery line keeps its first-line position (median 650, not 750)"
}

main() {
  echo "Testing $TEST_NAME (simple-and-friendly-to-use / SPEC-0172-spec-simple-and-friendly-to-use)"
  check_deps
  if [[ $# -gt 0 ]]; then
    "$1"
    echo "PASS: $TEST_NAME selected test passed ($1)"
    return
  fi
  test_004_gate_five_arms
  test_005_registry_id_prefix_closed_list
  test_008_no_forked_canon
  test_521_gate_refuses_foreign_ref
  test_522_registry_class_identity
  test_523_paired_half_blocks_push
  test_6700_base_finding_outside_diff
  test_6701_changed_doc_finding_blocks
  test_6702_untracked_and_renamed_block
  test_6703_unattributable_audit_blocks
  test_6704_unscoped_fallback_note
  test_6705_json_fields
  test_6706_base_ref_from_state_and_flag
  test_9705_default_branch_is_the_base
  test_9706_head_contained_in_base
  test_9707_stranded_section_is_information
  test_6707_skill_pr_outside_diff_text
  test_8951_unchanged_foreign_files_listed
  test_8952_changed_or_new_blocks
  test_8953_staged_blocks
  test_8954_scope_blocks
  test_8955_branch_change_blocks
  test_8956_page_input_blocks
  test_8957_source_refs_block
  test_8958_unreadable_blocks
  test_8959_no_valid_record_blocks
  test_8960_unknown_own_paths_block
  test_8961_late_by_branch_or_spec
  test_8962_late_by_run_or_tick
  test_8963_resumed_ride_keeps_record
  test_8964_exact_names
  test_8965_record_is_no_project_file
  test_8966_json_and_exit_codes
  test_8967_generator_inputs
  test_8968_documentation_text
  test_8969_retarget_is_checked
  test_8970_late_by_linked_spec
  test_8971_inline_scope_blocks
  test_8972_odd_document_names_block
  test_8973_committed_symlink_blocks_all
  test_8974_symlink_on_disk_blocks_all
  test_8975_unsearchable_folder_blocks_all
  test_8976_git_applied_files_block
  test_8977_hook_folder_blocks
  test_8978_unresolved_hooks_path_blocks_all
  test_8979_late_by_nested_document
  test_8980_git_settings_block
  test_8981_base_branch
  test_573_pr_sweep_record_refuses_contradiction
  test_584_pr_sweep_threads_unresolved_owns_its_arm
  test_585_pr_sweep_count_rejects_float
  test_586_pr_sweep_pr_field_rejects_garbage
  test_001_full_run_clean
  test_002_seam_fixture_layer
  test_003_steps_from_questions
  test_564_questions_are_not_failures
  test_006_record_reads_gate_and_skill_pr_wiring
  test_007_record_append_only_and_diff
  test_417_locked_concurrent_appends
  test_3733_median_folds_a_reopened_ride
  test_3746_median_skips_all_recovery_rides
  test_3747_median_keeps_a_ride_at_its_base_position
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
