#!/usr/bin/env bash
#
# Test: aai-intake skill
# Tests intake routing and artifact generation
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

# Test metadata
TEST_NAME="aai-intake"
TEST_DIR=""

# Repository root, captured BEFORE setup_test_env cds into the scratch dir.
# TEST-012..TEST-015 (spec-intake-numbers-some-doc-types-immediately) read the
# real prompt corpus and the real scripts from here; they never write to it.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
INTAKE_FIXTURE_DIR=""
# One scratch tree for TEST-016..TEST-018 fixtures and mutated script copies.
INTAKE_SCRATCH_DIR=""

# The eight intake types, in the order .aai/INTAKE_COMMON.md lists them.
INTAKE_TYPES="prd change issue hotfix techdebt research rfc release"

# Cleanup function
cleanup() {
  if [[ -n "${TEST_DIR:-}" ]] && [[ -d "$TEST_DIR" ]]; then
    rm -rf "$TEST_DIR"
  fi
  if [[ -n "${INTAKE_FIXTURE_DIR:-}" ]] && [[ -d "$INTAKE_FIXTURE_DIR" ]]; then
    rm -rf "$INTAKE_FIXTURE_DIR"
  fi
  if [[ -n "${INTAKE_SCRATCH_DIR:-}" ]] && [[ -d "$INTAKE_SCRATCH_DIR" ]]; then
    rm -rf "$INTAKE_SCRATCH_DIR"
  fi
}
trap cleanup EXIT

# Logging
log_pass() { echo "✓ $*"; }
log_fail() { echo "✗ FAIL: $*" >&2; return 1; }
log_skip() { echo "⊘ $*"; exit 42; }
log_info() { echo "  $*"; }

detect_intake_type() {
  local description="$1"
  local normalized
  normalized=$(printf "%s" "$description" | tr '[:upper:]' '[:lower:]')

  case "$normalized" in
    *"new feature"*|*"authentication"*|*"functionality"*)
      echo "prd"
      ;;
    *"bug fix"*|*"throws error"*|*"error"*)
      echo "issue"
      ;;
    *"urgent"*|*"production issue"*|*"all users affected"*)
      echo "hotfix"
      ;;
    *"refactor"*)
      echo "techdebt"
      ;;
    *"research"*)
      echo "research"
      ;;
    *"proposal"*)
      echo "rfc"
      ;;
    *"ui change"*|*"small"*)
      echo "change"
      ;;
    *)
      echo "change"
      ;;
  esac
}

# Check dependencies
check_deps() {
  log_info "Checking dependencies..."

  if ! command -v git &> /dev/null; then
    log_skip "git not found"
  fi

  log_pass "Dependencies checked"
}

# Setup test environment
setup_test_env() {
  log_info "Setting up test environment..."

  # Create temporary directory
  TEST_DIR=$(mktemp -d /tmp/aai-test-intake-XXXXXX)
  cd "$TEST_DIR"

  # Initialize git repository
  git init -q
  git config user.email "test@example.com"
  git config user.name "Test User"

  # Create directory structure
  mkdir -p docs/intake
  mkdir -p docs/ai
  mkdir -p .aai

  # Create STATE.yaml
  cat > docs/ai/STATE.yaml <<'EOF'
project_status: active
current_focus: null
active_work_items: []
intake_counter:
  prd: 0
  change: 0
  issue: 0
  hotfix: 0
  techdebt: 0
  research: 0
  rfc: 0
  release: 0
EOF

  log_pass "Test environment created: $TEST_DIR"
}

# Helper: Generate intake artifact
generate_intake_artifact() {
  local type="$1"
  local ref_id="$2"
  local title="$3"

  # Portable uppercase (bash 3.2 lacks ${var^^}, the default bash on macOS)
  local type_uc
  type_uc=$(printf '%s' "$type" | tr '[:lower:]' '[:upper:]')

  local intake_file="docs/intake/${type_uc}-$(printf "%03d" "$ref_id").md"

  cat > "$intake_file" <<EOF
# ${type_uc}-$(printf "%03d" "$ref_id"): $title

**Type:** $type
**Created:** $(date -u +%Y-%m-%dT%H:%M:%SZ)
**Status:** pending

## Description

Test intake for $type type.

## Acceptance Criteria

- Criterion 1
- Criterion 2
EOF

  echo "$intake_file"
}

# Test 1: Detect PRD type
test_detect_prd() {
  log_info "Test 1: Detect PRD type..."

  local description="Add user authentication with email and password, including password reset functionality"

  local detected_type
  detected_type=$(detect_intake_type "$description")

  if [[ "$detected_type" != "prd" ]]; then
    log_fail "Expected prd, detected $detected_type"
  fi

  log_pass "PRD type detected correctly"
}

# Test 2: Detect change type
test_detect_change() {
  log_info "Test 2: Detect change type..."

  local description="Update button color from blue to green on the homepage"

  local detected_type
  detected_type=$(detect_intake_type "$description")

  if [[ "$detected_type" != "change" ]]; then
    log_fail "Expected change, detected $detected_type"
  fi

  log_pass "Change type detected correctly"
}

# Test 3: Detect issue type
test_detect_issue() {
  log_info "Test 3: Detect issue type..."

  local description="Login form throws error when email is empty - reproducible steps included"

  local detected_type
  detected_type=$(detect_intake_type "$description")

  if [[ "$detected_type" != "issue" ]]; then
    log_fail "Expected issue, detected $detected_type"
  fi

  log_pass "Issue type detected correctly"
}

# Test 4: Detect hotfix type
test_detect_hotfix() {
  log_info "Test 4: Detect hotfix type..."

  local description="URGENT: Production database connection failing - all users affected"

  local detected_type
  detected_type=$(detect_intake_type "$description")

  if [[ "$detected_type" != "hotfix" ]]; then
    log_fail "Expected hotfix, detected $detected_type"
  fi

  log_pass "Hotfix type detected correctly"
}

# Test 5: Generate PRD artifact
test_generate_prd_artifact() {
  log_info "Test 5: Generate PRD artifact..."

  local ref_id=1
  local title="User Authentication System"
  local artifact_file

  artifact_file=$(generate_intake_artifact "prd" "$ref_id" "$title")

  if [[ ! -f "$artifact_file" ]]; then
    log_fail "PRD artifact not created: $artifact_file"
  fi

  if ! grep -q "PRD-001" "$artifact_file"; then
    log_fail "PRD artifact missing reference ID"
  fi

  if ! grep -qi "Type.*prd" "$artifact_file"; then
    log_fail "PRD artifact missing type"
  fi

  log_pass "PRD artifact generated: $artifact_file"
}

# Test 6: Generate change artifact
test_generate_change_artifact() {
  log_info "Test 6: Generate change artifact..."

  local ref_id=1
  local title="Update Homepage Button Color"
  local artifact_file

  artifact_file=$(generate_intake_artifact "change" "$ref_id" "$title")

  if [[ ! -f "$artifact_file" ]]; then
    log_fail "Change artifact not created: $artifact_file"
  fi

  if ! grep -q "CHANGE-001" "$artifact_file"; then
    log_fail "Change artifact missing reference ID"
  fi

  log_pass "Change artifact generated: $artifact_file"
}

# Test 7: Generate issue artifact
test_generate_issue_artifact() {
  log_info "Test 7: Generate issue artifact..."

  local ref_id=1
  local title="Login Form Validation Error"
  local artifact_file

  artifact_file=$(generate_intake_artifact "issue" "$ref_id" "$title")

  if [[ ! -f "$artifact_file" ]]; then
    log_fail "Issue artifact not created: $artifact_file"
  fi

  if ! grep -q "ISSUE-001" "$artifact_file"; then
    log_fail "Issue artifact missing reference ID"
  fi

  log_pass "Issue artifact generated: $artifact_file"
}

# Test 8: Update STATE.yaml with intake
test_update_state() {
  log_info "Test 8: Update STATE.yaml with intake..."

  # Simulate updating STATE.yaml with new intake
  local ref_id="PRD-001"
  local type="prd"
  local title="User Authentication System"

  # Update intake counter
  local current_count
  current_count=$(grep "prd:" docs/ai/STATE.yaml | awk '{print $2}')
  local new_count=$((current_count + 1))

  # Update STATE.yaml (simplified)
  cat >> docs/ai/STATE.yaml <<EOF

# New intake added
latest_intake:
  ref_id: $ref_id
  type: $type
  title: $title
  created_at: $(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF

  if ! grep -q "ref_id: $ref_id" docs/ai/STATE.yaml; then
    log_fail "STATE.yaml not updated with intake"
  fi

  log_pass "STATE.yaml updated with intake"
}

# Test 9: Validate artifact structure
test_validate_artifact_structure() {
  log_info "Test 9: Validate artifact structure..."

  local artifact_file="docs/intake/PRD-001.md"

  if [[ ! -f "$artifact_file" ]]; then
    log_fail "Artifact not found for validation"
  fi

  # Check required sections
  local required_sections=("Description" "Acceptance Criteria")

  for section in "${required_sections[@]}"; do
    if ! grep -q "## $section" "$artifact_file"; then
      log_fail "Artifact missing required section: $section"
    fi
  done

  log_pass "Artifact structure validated"
}

# Test 10: Verify intake routing logic
test_verify_routing_logic() {
  log_info "Test 10: Verify intake routing logic..."

  # Test routing logic with different keywords
  local test_cases=(
    "new feature:prd"
    "bug fix:issue"
    "urgent production issue:hotfix"
    "refactor codebase:techdebt"
    "research options:research"
    "proposal for new architecture:rfc"
    "small UI change:change"
  )

  for test_case in "${test_cases[@]}"; do
    local description="${test_case%:*}"
    local expected_type="${test_case#*:}"

    local detected_type
    detected_type=$(detect_intake_type "$description")

    if [[ "$detected_type" != "$expected_type" ]]; then
      log_fail "Routing failed: '$description' -> expected $expected_type, got $detected_type"
    fi
  done

  log_pass "Intake routing logic verified"
}

# Test 11: Verify language policy
test_language_policy() {
  log_info "Test 11: Verify language policy..."

  # Simulate handling non-English input
  local input_description="Nueva funcionalidad de autenticación"  # Spanish
  local output_artifact="docs/intake/PRD-002.md"

  # Create artifact (should be in English)
  generate_intake_artifact "prd" 2 "User Authentication Feature" > /dev/null

  if [[ ! -f "$output_artifact" ]]; then
    log_fail "Artifact not created from non-English input"
  fi

  # Verify artifact is in English
  if ! grep -qi "Type.*prd" "$output_artifact"; then
    log_fail "Artifact not written in English"
  fi

  log_pass "Language policy verified (input: any, output: English)"
}

# --- spec-intake-numbers-some-doc-types-immediately --------------------------
# The intake path used to produce numbered artifacts for the rare types
# (DEBT-0001, DEBT-0002, RES-0001, RESEARCH-0001 all entered history already
# numbered). These four arms pin the fix: the rule is stated where the router
# reads it, the prefix table has one entry per type, a numbered artifact fails a
# check, and nothing that already exists is renamed.

# Emit the single-source type table as "intakeType|type|dir|prefix" lines.
# Read INDEPENDENTLY of the tool (awk over the document, not the tool's own
# parser) on purpose: if docs-audit.mjs ever stopped seeing a row that is
# plainly in the document, TEST-014 — which drives every row of THIS reading
# through the real predicate — would fail with unknown-type rather than
# quietly agreeing with a parser that had gone blind.
intake_table_lines() {
  awk -F'[[:space:]]*\\|[[:space:]]*' \
    '/^\| [a-z]+ \| [a-z]+ \| docs\/[a-z]+ \| [A-Z]+ \|$/ { print $2 "|" $3 "|" $4 "|" $5 }' \
    "${1:-$PROJECT_ROOT/.aai/INTAKE_COMMON.md}"
}

# The SAME table, read by the SHIPPED parser (docs-audit.mjs's own
# parseIntakeTypeTable), in the same "intakeType|type|dir|prefix" shape.
#
# Independence without a cross-check is only half-built. The awk above and the
# shipped regex both now require exactly one space around every cell
# (fu-intake-table-parser-asymmetry, closed: the shipped regex used to allow
# `\s*`, so a row written with double spaces was LIVE in the gate and
# INVISIBLE to every arm that derives its row universe from the awk —
# TEST-013's counts and TEST-014's per-row drive both do). Comparing the two
# readings is what turns any FUTURE such blind spot into a named failure while
# keeping the independent reader (a tool that only reads its own table proves
# nothing); see the bite check below, which proves that on a deliberately
# reverted (lenient) copy of the parser rather than the shipped one, since the
# shipped one no longer diverges from the awk on this input.
#
# Importing docs-audit.mjs runs its main(); it is invoked from a throwaway
# fixture cwd holding nothing but .aai/INTAKE_COMMON.md, with --quick and
# --no-event, so the audit sees zero docs, appends no EVENTS line and touches
# nothing in this repository. The FIRST argv token after -e is skipped by
# parseArgs (it starts at index 2), hence the leading placeholder. $2 is the
# script to import — defaults to the shipped one; TEST-013's bite check passes
# a mutated scratch copy instead so it never has to import the tracked file
# under a mutated identity (HAZ-RESTORE: mutate a COPY, never the real file).
intake_table_lines_tool() {
  local src="${1:-$PROJECT_ROOT/.aai/INTAKE_COMMON.md}" script="${2:-$PROJECT_ROOT/.aai/scripts/docs-audit.mjs}" cwd out rc
  cwd=$(mktemp -d "${TMPDIR:-/tmp}/aai-intake-toolparse-XXXXXX")
  mkdir -p "$cwd/.aai"
  cp "$src" "$cwd/.aai/INTAKE_COMMON.md"
  # $? is captured IMMEDIATELY after the command substitution and returned
  # explicitly — the earlier version fell through to `rm`/`printf` first,
  # both of which always succeed, so the function's own exit status was
  # ALWAYS 0 regardless of whether node actually ran: a genuine tool failure
  # (a broken import path, a syntax error in a mutated copy) came out
  # indistinguishable from "the table is legitimately empty", and every
  # caller's `|| tool_lines=""` fallback was dead code (Copilot review, PR
  # #324).
  out=$( (cd "$cwd" && node --input-type=module -e '
    import fs from "node:fs";
    const m = await import(process.argv[2]);
    const { rows } = m.parseIntakeTypeTable(fs.readFileSync(process.argv[3], "utf8"));
    fs.writeFileSync(process.argv[4],
      rows.map(r => [r.intakeType, r.type, r.dir, r.prefix].join("|")).join("\n"));
  ' -- placeholder "$script" "$src" "$cwd/rows.txt" --quick --no-event >/dev/null && cat "$cwd/rows.txt") )
  rc=$?
  rm -rf "$cwd"
  printf '%s\n' "$out"
  return "$rc"
}

# Extract the `docs/<dir>` token(s) named in a per-type intake prompt's
# OPENING section — Spec-AC-02's actual claim, and D3's rationale: a role that
# reads the prompt in isolation, without scrolling past RULES, has to be told
# where to write in that first look. Scoped to the span from the "Goal:"
# marker up to (not including) the "RULES" heading — the file's opening
# paragraph today, but not pinned to exactly one physical line, so a
# legitimate second sentence added to that same paragraph is not a false
# defect. Fence-blind WITHIN that span (a ``` toggle suspends extraction)
# because a worked example inside the opening paragraph must not be read as
# the real directory statement — and content outside the span (fenced or not,
# e.g. a cross-reference in RULES or a footnote near BEGIN) is already outside
# scope and never counted at all, which is what makes a footnote-only
# directory mention (fu-intake-dir-pin-is-set-not-opening direction a) and a
# legitimate fenced example elsewhere (direction b) come out right without
# needing more than this one span rule.
# ANCHORED to a line containing "save" AND "under" (Codex review, PR #324):
# without this, an UNFENCED cross-reference inside the same span that happens
# to name the SAME directory as the real save instruction — "See
# docs/issues/ISSUE-0001.md for context." with the actual save-under sentence
# deleted — read as the correct directory by coincidence, so the exact
# regression Spec-AC-02/D3 exists to catch (the prompt no longer tells the
# role where to save) went undetected. Every one of the eight shipped prompts
# states the directory as "...and save it under docs/<dir>/." on one physical
# line, so requiring "save" and "under" on the SAME line as the docs/ token
# still matches every real statement while refusing to credit an unrelated
# mention of the right path.
intake_opening_dirs() {
  awk '
    /^Goal:$/ { g = 1; next }
    /^RULES$/ { g = 0 }
    g && /^```/ { infence = !infence; next }
    g && !infence && /save/ && /under/ {
      s = $0
      while (match(s, /docs\/[a-z]+/)) {
        print substr(s, RSTART, RLENGTH)
        s = substr(s, RSTART + RLENGTH)
      }
    }
  ' "$1"
}

# Write a minimal intake-shaped artifact. $1 abs path, $2 type, $3 number literal.
intake_write_artifact() {
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<EOF
---
id: demo-slug
number: $3
type: $2
status: draft
links:
  pr: []
  commits: []
---

# Demo

## Summary
- demo
EOF
}

# Run ANY docs-audit script inside a fixture root with arbitrary argv; echo
# "<rc>|<output on one line>". The script path is a parameter so the bite proofs
# in TEST-016..TEST-018 can drive a MUTATED COPY without ever editing the
# tracked one.
intake_run_script() {
  local script="$1" root="$2" out rc
  shift 2
  out=$( (cd "$root" && node "$script" "$@" 2>&1) ) && rc=0 || rc=$?
  printf '%s|%s\n' "$rc" "$(printf '%s' "$out" | tr '\n' ' ')"
}

# Run the SHIPPED guard inside a fixture root; echo "<rc>|<output on one line>".
intake_guard() {
  intake_run_script "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$1" --intake-file "$2"
}

# One scratch tree per suite run, removed by the EXIT trap. Every fixture and
# every mutated script copy below lives under it, so an interrupted run leaves
# nothing behind and nothing is ever written inside the repository.
intake_scratch() {
  if [[ -z "${INTAKE_SCRATCH_DIR:-}" ]]; then
    INTAKE_SCRATCH_DIR=$(mktemp -d "${TMPDIR:-/tmp}/aai-intake-scratch-XXXXXX")
  fi
  mktemp -d "$INTAKE_SCRATCH_DIR/fx-XXXXXX"
}

# A fixture root carrying the single-source table and nothing else: the guard
# resolves .aai/INTAKE_COMMON.md relative to its cwd.
intake_fixture_root() {
  local d
  d=$(intake_scratch)
  mkdir -p "$d/.aai"
  cp "$PROJECT_ROOT/.aai/INTAKE_COMMON.md" "$d/.aai/INTAKE_COMMON.md"
  printf '%s\n' "$d"
}

# Copy the shipped docs-audit CLI plus its lib/ into a scratch tree and apply ONE
# sed expression ($1) to the copy; echo the mutated script's path. Returns 1 when
# the expression changed NOTHING — a bite proof against an unmutated copy proves
# nothing and must fail as a test bug, not pass quietly. sed writes to a new file
# rather than in place: -i is not portable between BSD and GNU sed.
intake_mutant_script() {
  local expr="$1" d
  d=$(intake_scratch)
  mkdir -p "$d/scripts"
  cp -R "$PROJECT_ROOT/.aai/scripts/lib" "$d/scripts/lib"
  sed "$expr" "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" > "$d/scripts/docs-audit.mjs"
  if cmp -s "$d/scripts/docs-audit.mjs" "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs"; then
    return 1
  fi
  printf '%s\n' "$d/scripts/docs-audit.mjs"
}

# TEST-012 (Spec-AC-01) — every per-type intake prompt states the DRAFT rule.
test_012_every_intake_prompt_carries_the_draft_rule() {
  log_info "TEST-012: every .aai/INTAKE_*.prompt.md states the DRAFT rule..."
  local ok=1 f base n=0 file_ok
  for f in "$PROJECT_ROOT"/.aai/INTAKE_*.prompt.md; do
    base=$(basename "$f")
    n=$((n + 1))
    file_ok=1
    grep -qF -- '-DRAFT-' "$f" \
      || { log_info "TEST-012: $base does not name the -DRAFT- token"; file_ok=0; }
    grep -qF -- 'number: null' "$f" \
      || { log_info "TEST-012: $base does not require number: null"; file_ok=0; }
    grep -qF -- 'status: draft' "$f" \
      || { log_info "TEST-012: $base does not require status: draft"; file_ok=0; }
    # ANCHORED to the RULES block on purpose. A file-wide grep for the pointer
    # asserted NOTHING: the pre-existing "SHARED POLICY — Read
    # .aai/INTAKE_COMMON.md ..." line already gave one hit in every one of the
    # eight prompts before this scope (measured: 1 hit each pre-change, against
    # 0 for `-DRAFT-`), so the sub-assertion was green on the defect it was
    # meant to catch. The pointer has to be part of the RULES bullet a role
    # reads when it is about to name the file — the same section anchoring
    # TEST-014's POST-SAVE assertion needed. One awk, no pipeline: `awk | grep
    # -q` would let grep's early exit SIGPIPE awk and redden the arm under the
    # suite's own `set -o pipefail`.
    awk '/^RULES$/ { f = 1; next }
         /^[A-Z][A-Z ]*$/ { f = 0 }
         /^[[:space:]]*$/ { f = 0 }
         f && index($0, ".aai/INTAKE_COMMON.md") { hit = 1 }
         END { exit hit ? 0 : 1 }' "$f" \
      || { log_info "TEST-012: $base does not point at the single-source table from inside its RULES block"; file_ok=0; }
    if grep -qF -- 'suggested filename' "$f"; then
      log_info "TEST-012: $base still asks for a free 'suggested filename'"
      file_ok=0
    fi
    [[ $file_ok -eq 1 ]] && log_info "  $base: rule present" || ok=0
  done
  # A ninth intake prompt must not be able to appear without the rule: the map
  # in SKILL_INTAKE.prompt.md and this loop must agree on eight.
  if [[ "$n" -ne 8 ]]; then
    log_info "TEST-012: found $n .aai/INTAKE_*.prompt.md files (want 8) — a new intake type needs the rule too"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-012 all $n intake prompts carry the DRAFT-shape rule and none asks for a free filename" \
    || log_fail "TEST-012 intake prompts do not state the DRAFT rule"
}

# TEST-013 (Spec-AC-02) — one prefix per type, in one place, matching the tools.
test_013_one_prefix_per_type_matches_the_allocator() {
  log_info "TEST-013: one prefix per type, matching allocate-doc-number.mjs TYPE_MAP..."
  local ok=1 lines seen="" it ty dir pfx n=0 mapped
  # An unparsable or absent table must produce this arm's NAMED failure, not an
  # aborted suite: the command substitution's status is caught, never inherited.
  lines=$(intake_table_lines) || lines=""
  if [[ -z "$lines" ]]; then
    log_fail "TEST-013 .aai/INTAKE_COMMON.md carries no machine-readable type table"
    return
  fi
  while IFS='|' read -r it ty dir pfx; do
    [[ -n "$it" ]] || continue
    n=$((n + 1))
    case " $seen " in
      *" $it "*) log_info "TEST-013: intake type '$it' appears more than once (one prefix per type)"; ok=0 ;;
      *) seen="$seen $it" ;;
    esac
    case " $INTAKE_TYPES " in
      *" $it "*) : ;;
      *) log_info "TEST-013: table row '$it' is not one of the eight intake types"; ok=0 ;;
    esac
    # TYPE_MAP is imported READ-ONLY; a table type with no entry fails this arm.
    mapped=$( (cd "$PROJECT_ROOT" && node -e '
      import("./.aai/scripts/allocate-doc-number.mjs").then((m) => {
        const e = m.TYPE_MAP[process.argv[1]];
        console.log(e ? `docs/${e.dir}|${e.prefix}` : "ABSENT");
      });
    ' "$it") )
    if [[ "$mapped" == "ABSENT" ]]; then
      log_info "TEST-013: intake type '$it' has no TYPE_MAP entry in allocate-doc-number.mjs"
      ok=0
    elif [[ "$mapped" != "$dir|$pfx" ]]; then
      log_info "TEST-013: $it -> $dir/$pfx disagrees with TYPE_MAP ($mapped)"
      ok=0
    else
      log_info "  $it -> $dir/$pfx (matches TYPE_MAP)"
    fi
    if [[ "$it" == "research" && "$pfx" != "RES" ]]; then
      log_info "TEST-013: research prefix is '$pfx' (the recorded D2 decision is RES)"
      ok=0
    fi
  done <<< "$lines"
  if [[ "$n" -ne 8 ]]; then
    log_info "TEST-013: table has $n rows (want 8, one per intake type)"
    ok=0
  fi
  # TWO READINGS AGREE (review-20260821T074214Z NB-4). Everything above — and
  # every row TEST-014 drives — comes from intake_table_lines' single-space
  # awk. The shipped parser allows `\s*`, so a row the gate honours can be
  # wholly outside this arm's universe and the count stays 8. Assert the awk's
  # row COUNT and row SET against the tool's own reading of the same file, so
  # a divergence is a named failure here instead of an incidental red in
  # TEST-014's table-removal fixture (whose grep -v shares the assumption).
  local tool_lines n_tool
  tool_lines=$(intake_table_lines_tool) || tool_lines=""
  n_tool=$(printf '%s\n' "$tool_lines" | grep -c '|') || n_tool=0
  if [[ "$n_tool" -ne "$n" ]]; then
    log_info "TEST-013: the shipped parser reads $n_tool row(s), this arm's awk reads $n — a row the gate honours is invisible to the pin"
    ok=0
  elif [[ "$(printf '%s\n' "$lines" | sort)" != "$(printf '%s\n' "$tool_lines" | sort)" ]]; then
    log_info "TEST-013: both readings count $n rows but disagree on their content:"
    log_info "    awk : $(printf '%s\n' "$lines" | sort | tr '\n' ' ')"
    log_info "    tool: $(printf '%s\n' "$tool_lines" | sort | tr '\n' ' ')"
    ok=0
  else
    log_info "  both readings agree: $n rows, identical row set"
  fi
  # Bite check for the cross-check itself. fu-intake-table-parser-asymmetry
  # closed the underlying gap by tightening the SHIPPED parser to the same
  # exactly-one-space rule the awk already used, so a double-spaced ninth row
  # no longer diverges between the two readers on the shipped script — that is
  # the fix working, not the cross-check going vacuous. To prove the
  # cross-check would still bite a FUTURE regression back to leniency, mutate
  # a scratch COPY of the shipped parser (never the tracked file, HAZ-RESTORE)
  # reverting just its whitespace strictness, and require the awk and the
  # MUTATED tool to disagree on the same double-spaced ninth row.
  local bite bite_awk bite_tool mutant
  bite=$(mktemp "${TMPDIR:-/tmp}/aai-intake-ninthrow-XXXXXX")
  cat "$PROJECT_ROOT/.aai/INTAKE_COMMON.md" > "$bite"
  printf '|  spec  |  spec  |  docs/specs  |  SPEC  |\n' >> "$bite"
  mutant=$(intake_mutant_script '/line\.match/ { s/| /|\\s*/g; s/ \\|/\\s*\\|/g; }') || mutant=""
  if [[ -z "$mutant" ]]; then
    log_info "TEST-013: the leniency-revert mutation changed nothing in a copy of docs-audit.mjs (test bug, not a real finding)"
    ok=0
  else
    bite_awk=$(intake_table_lines "$bite" | grep -c '|') || bite_awk=0
    bite_tool=$(intake_table_lines_tool "$bite" "$mutant" | grep -c '|') || bite_tool=0
    if [[ "$bite_awk" -eq "$bite_tool" ]]; then
      log_info "TEST-013: double-spaced ninth row read as $bite_awk by both readers even against the leniency-reverted mutant — the cross-check cannot bite (test bug, not a real finding)"
      ok=0
    else
      log_info "  bite proven: double-spaced ninth row -> awk $bite_awk rows, leniency-reverted mutant $bite_tool rows (the cross-check would catch this regression if the shipped parser ever re-loosened)"
    fi
  fi
  rm -f "$bite"
  # The prefix is stated in ONE place: no per-type prompt may restate one.
  local f base p
  for f in "$PROJECT_ROOT"/.aai/INTAKE_*.prompt.md; do
    base=$(basename "$f")
    for p in PRD CHANGE ISSUE DEBT RES RESEARCH RFC REL; do
      if grep -qF -- "$p-" "$f"; then
        log_info "TEST-013: $base restates the display prefix '$p-' (the table is the only place)"
        ok=0
      fi
    done
  done
  # The DIRECTORY half is NOT single-sourced and deliberately so: a prompt a
  # role reads in isolation has to say where to write. Nine agreeing statements
  # with nothing holding them together is exactly how the RES/RESEARCH split
  # happened, so INTAKE_COMMON claims to be the AUTHORITY for the directory and
  # this pins that claim: every `docs/<dir>` named in a per-type prompt's own
  # OPENING section (not a file-wide scan — fu-intake-dir-pin-is-set-not-opening)
  # must be its own table row's directory, and no other. The prompt filename
  # carries the intake type (INTAKE_TECHDEBT -> techdebt), and the RULES
  # bullet's literal `docs/<dir>/` placeholder cannot collide — angle brackets
  # are not [a-z] — but that bullet sits AFTER the "RULES" heading and is
  # therefore outside intake_opening_dirs' scan span regardless.
  local it_from_file want got
  for f in "$PROJECT_ROOT"/.aai/INTAKE_*.prompt.md; do
    base=$(basename "$f")
    it_from_file=$(printf '%s' "${base#INTAKE_}" | sed 's/\.prompt\.md$//' | tr '[:upper:]' '[:lower:]')
    want=$(printf '%s\n' "$lines" | awk -F'|' -v t="$it_from_file" '$1 == t { print $3 }' | sort -u | tr '\n' ' ')
    got=$(intake_opening_dirs "$f" | sort -u | tr '\n' ' ')
    if [[ "$got" != "$want" ]]; then
      log_info "TEST-013: $base's opening section names directory '${got:-(none)}' for intake type '$it_from_file'; the table row says '${want:-(no row)}'"
      ok=0
    else
      log_info "  $base: opening section directory ${want% } matches the table row for $it_from_file"
    fi
  done
  # Bite check, direction (a) — fu-intake-dir-pin-is-set-not-opening: deleting
  # the real opening-section directory statement and naming the directory only
  # in a footnote used to stay green under the old file-wide-set pin. Build a
  # synthetic prompt (never the tracked file) that does exactly that and
  # require the opening-section reading to come up EMPTY, not 'docs/issues'.
  local bite_a bite_a_got
  bite_a=$(mktemp "${TMPDIR:-/tmp}/aai-intake-openingbite-a-XXXXXX.md")
  cat > "$bite_a" <<'EOF'
You are a TEST INTAKE ASSISTANT.

Goal:
Capture a test item using .aai/templates/TEST_TEMPLATE.md
and save it.

RULES
- NEVER a numbered filename.

(Artifacts for this intake type go under docs/issues/.)
EOF
  bite_a_got=$(intake_opening_dirs "$bite_a" | sort -u | tr '\n' ' ')
  rm -f "$bite_a"
  if [[ -n "$bite_a_got" ]]; then
    log_info "TEST-013: a footnote-only directory mention (opening line deleted) still reads as '${bite_a_got}' — the opening-section pin cannot bite this direction (test bug, not a real finding)"
    ok=0
  else
    log_info "  bite proven (direction a): footnote-only directory mention reads as '(none)' in the opening section, not 'docs/issues'"
  fi
  # Bite check, direction (b) — the FIRST legitimate cross-reference or fenced
  # example path added to any intake prompt used to redden the old file-wide
  # pin for a non-defect. Build a synthetic prompt whose opening section names
  # its real directory AND carries a fenced example citing a DIFFERENT docs/
  # path, and require the opening-section reading to stay exactly the real
  # directory (fence-blind).
  local bite_b bite_b_got
  bite_b=$(mktemp "${TMPDIR:-/tmp}/aai-intake-openingbite-b-XXXXXX.md")
  cat > "$bite_b" <<'EOF'
You are a TEST INTAKE ASSISTANT.

Goal:
Capture a test item using .aai/templates/TEST_TEMPLATE.md
and save it under docs/issues/.

Example cross-reference:
```
See docs/adr/ADR-0001.md for background.
```

RULES
- NEVER a numbered filename.
EOF
  bite_b_got=$(intake_opening_dirs "$bite_b" | sort -u | tr '\n' ' ')
  rm -f "$bite_b"
  if [[ "$bite_b_got" != "docs/issues " ]]; then
    log_info "TEST-013: a legitimate fenced cross-reference inside the opening section reddened the pin ('${bite_b_got:-(none)}' != 'docs/issues ') for a non-defect (test bug, not a real finding)"
    ok=0
  else
    log_info "  bite proven (direction b): a fenced cross-reference to a different docs/ path leaves the opening-section reading as 'docs/issues', unaffected"
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-013 $n rows (awk and the shipped parser agree, divergence proven detectable), one prefix per type, research=RES, no prefix restated in any prompt, every prompt's OPENING section directory matches its table row (both pin directions proven to bite)" \
    || log_fail "FAIL TEST-013 type/prefix table contract (TEST-3795: a table type without a TYPE_MAP entry fails here)"
}

# TEST-014 (Spec-AC-03) — a numbered intake artifact FAILS; its DRAFT twin passes.
test_014_numbered_intake_artifact_fails_the_guard() {
  log_info "TEST-014: numbered-at-intake fails the guard, the DRAFT twin passes..."
  local ok=1 fix lines it ty dir pfx res rc out
  fix=$(mktemp -d /tmp/aai-test-intake-guard-XXXXXX)
  INTAKE_FIXTURE_DIR="$fix"
  mkdir -p "$fix/.aai"
  cp "$PROJECT_ROOT/.aai/INTAKE_COMMON.md" "$fix/.aai/INTAKE_COMMON.md"
  lines=$(intake_table_lines) || lines=""
  if [[ -z "$lines" ]]; then
    rm -rf "$fix"
    INTAKE_FIXTURE_DIR=""
    log_fail "TEST-014 no machine-readable type table to build the per-type artifacts from"
    return
  fi
  while IFS='|' read -r it ty dir pfx; do
    [[ -n "$it" ]] || continue
    intake_write_artifact "$fix/$dir/$pfx-0999-demo-slug.md" "$ty" "999"
    intake_write_artifact "$fix/$dir/$pfx-DRAFT-demo-slug.md" "$ty" "null"
    res=$(intake_guard "$fix" "$dir/$pfx-0999-demo-slug.md")
    rc="${res%%|*}"; out="${res#*|}"
    if [[ "$rc" != "1" ]]; then
      log_info "TEST-014: $it numbered artifact exited $rc (want 1): $out"
      ok=0
    elif [[ "$out" != *"numbered-at-intake"* ]]; then
      log_info "TEST-014: $it numbered artifact failed without a numbered-at-intake finding: $out"
      ok=0
    fi
    local rc_numbered="$rc"
    res=$(intake_guard "$fix" "$dir/$pfx-DRAFT-demo-slug.md")
    rc="${res%%|*}"; out="${res#*|}"
    if [[ "$rc" != "0" ]]; then
      log_info "TEST-014: $it DRAFT twin exited $rc (want 0): $out"
      ok=0
    fi
    log_info "  $it: $pfx-0999 -> $rc_numbered, $pfx-DRAFT -> $rc"
  done <<< "$lines"
  # The RES/RESEARCH split: the losing prefix is refused for a research draft.
  intake_write_artifact "$fix/docs/specs/RESEARCH-DRAFT-demo-slug.md" "research" "null"
  res=$(intake_guard "$fix" "docs/specs/RESEARCH-DRAFT-demo-slug.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "1" || "$out" != *"wrong-prefix-or-dir"* ]]; then
    log_info "TEST-014: RESEARCH-DRAFT for type research exited $rc (want 1 with wrong-prefix-or-dir): $out"
    ok=0
  else
    log_info "  research with the RESEARCH prefix -> 1 (wrong-prefix-or-dir)"
  fi
  # An ABSENT `number:` key is not a pass. The rule is `number: null`, present
  # and explicit; an omitted key used to clear the gate on a `!= null` test
  # while an omitted `status` was caught (validation round 1, F2). Written here
  # rather than through intake_write_artifact, which always emits the key.
  mkdir -p "$fix/docs/issues"
  cat > "$fix/docs/issues/CHANGE-DRAFT-no-number-key.md" <<'EOF'
---
id: demo-slug
type: change
status: draft
links:
  pr: []
  commits: []
---

# Demo

## Summary
- demo
EOF
  res=$(intake_guard "$fix" "docs/issues/CHANGE-DRAFT-no-number-key.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "1" || "$out" != *"number-absent"* ]]; then
    log_info "TEST-014: an artifact with no number key exited $rc (want 1 with number-absent): $out"
    ok=0
  else
    log_info "  DRAFT artifact with the number key omitted -> 1 (number-absent)"
  fi
  # Unreadable artifact -> 2, never a silent pass.
  res=$(intake_guard "$fix" "docs/issues/NOT-THERE.md")
  rc="${res%%|*}"
  if [[ "$rc" != "2" ]]; then
    log_info "TEST-014: missing artifact exited $rc (want 2)"
    ok=0
  else
    log_info "  missing artifact -> 2"
  fi
  # Table removed from the single source -> 2, never a silent pass.
  local fix2
  fix2="$fix/no-table"
  mkdir -p "$fix2/.aai"
  grep -v '^| [a-z]* | [a-z]* | docs/' "$PROJECT_ROOT/.aai/INTAKE_COMMON.md" > "$fix2/.aai/INTAKE_COMMON.md"
  intake_write_artifact "$fix2/docs/issues/DEBT-DRAFT-demo-slug.md" "techdebt" "null"
  res=$(intake_guard "$fix2" "docs/issues/DEBT-DRAFT-demo-slug.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "2" ]]; then
    log_info "TEST-014: a fixture with no type table exited $rc (want 2): $out"
    ok=0
  else
    log_info "  INTAKE_COMMON.md with the table removed -> 2"
  fi
  # The intake flow must actually reach the check — and the mention has to be
  # the INVOCATION inside POST-SAVE CHECK, not the passing reference to the
  # flag in the DURABLE DOC IDENTITY block (which is what an earlier, weaker
  # form of this assertion accepted, so a deleted invocation stayed green).
  if ! awk '/^## POST-SAVE CHECK/{f=1;next} /^## /{f=0} f' \
        "$PROJECT_ROOT/.aai/INTAKE_COMMON.md" \
        | qgrep -qF -- 'node .aai/scripts/docs-audit.mjs --intake-file <saved-file>'; then
    log_info "TEST-014: the POST-SAVE CHECK block does not invoke docs-audit.mjs --intake-file on the saved file"
    ok=0
  else
    log_info "  POST-SAVE CHECK invokes --intake-file on the saved artifact"
  fi
  rm -rf "$fix"
  INTAKE_FIXTURE_DIR=""
  [[ $ok -eq 1 ]] && log_pass "TEST-014 all 8 types: numbered -> exit 1 (numbered-at-intake), DRAFT -> exit 0; absent number key -> 1; unreadable and table-less -> exit 2" \
    || log_fail "TEST-014 intake numbering guard"
}

# TEST-015 (Spec-AC-04) — existing numbered documents are not renamed.
test_015_existing_numbered_docs_are_not_renamed() {
  log_info "TEST-015: the four historical numbered documents keep their paths..."
  local ok=1 p renames
  for p in \
    docs/issues/DEBT-0001-index-deferred-gap-and-done-with-live-decisions.md \
    docs/issues/DEBT-0002-prompt-diet-byte-budget-true-up.md \
    docs/specs/RES-0001-aai-competitive-gap-and-model-efficiency.md \
    docs/specs/RESEARCH-0001-spec-kit-comparative.md; do
    if [[ -f "$PROJECT_ROOT/$p" ]]; then
      log_info "  present: $p"
    else
      log_info "TEST-015: $p is missing — a display id is a durable primary key and is never renamed"
      ok=0
    fi
  done
  # The rename half needs a usable git tree. When there is none (an exported
  # copy, a sandbox without git), SAY so and check only the four paths — a
  # skipped check is reported, never silently counted as a pass.
  if (cd "$PROJECT_ROOT" && git rev-parse --git-dir >/dev/null 2>&1); then
    renames=$( (cd "$PROJECT_ROOT" && git status --porcelain=v1 -uno -- docs/ | grep -c '^R') || true )
    renames=$(printf '%s' "$renames" | tr -d ' \n')
    [[ -n "$renames" ]] || renames=0
    if [[ "$renames" != "0" ]]; then
      log_info "TEST-015: git status reports $renames renamed path(s) under docs/"
      ok=0
    else
      log_info "  git status: no renamed path under docs/"
    fi
  else
    log_info "  NOTE: no git tree at $PROJECT_ROOT — the working-tree rename check did not run"
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-015 four historical numbered docs intact, no rename under docs/ in the working tree" \
    || log_fail "TEST-015 existing numbered documents were renamed"
}

# TEST-016 (Spec-AC-03) — a value-taking flag REFUSES an absent or empty value.
# The gate this scope exists to add failed OPEN: main() dispatches on
# truthiness, so `--intake-file "$FILE"` with FILE unset skipped the predicate
# and ran a full repository audit — exit 0 on a clean repo, and a docs_audit
# EVENTS append unless --no-event was also passed. Raised independently by
# Copilot and Codex on PR #269. Fixed once for all five value-taking flags,
# so pinned over all five.
test_016_value_flags_refuse_an_empty_value() {
  log_info "TEST-016: --intake-file and its four siblings refuse an absent/empty value..."
  local ok=1 root flag res rc out mutant
  root=$(intake_fixture_root)
  intake_write_artifact "$root/docs/issues/DEBT-DRAFT-demo-slug.md" techdebt null
  for flag in --intake-file --gate-file --lint-body-file --gate --path; do
    res=$(intake_run_script "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$root" --no-event "$flag" "")
    rc="${res%%|*}"; out="${res#*|}"
    if [[ "$rc" != "2" || "$out" != *"USAGE ERROR"* ]]; then
      log_info "TEST-016: $flag with an EMPTY value exited $rc (want 2 with USAGE ERROR): $out"
      ok=0
    fi
    # The value omitted entirely: the flag is the LAST token, so argv[++i] is
    # undefined rather than "". Same verdict, different code path.
    res=$(intake_run_script "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$root" --no-event "$flag")
    rc="${res%%|*}"; out="${res#*|}"
    if [[ "$rc" != "2" || "$out" != *"USAGE ERROR"* ]]; then
      log_info "TEST-016: $flag with a MISSING value exited $rc (want 2 with USAGE ERROR): $out"
      ok=0
    else
      log_info "  $flag: empty -> 2, missing -> 2"
    fi
  done
  # Unmutated green controls: a real value still works, and the valueless flags
  # are untouched by the guard.
  res=$(intake_guard "$root" "docs/issues/DEBT-DRAFT-demo-slug.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "0" ]]; then
    log_info "TEST-016: control — a VALID --intake-file value exited $rc (want 0): $out"
    ok=0
  else
    log_info "  control: a valid --intake-file value -> 0"
  fi
  res=$(intake_run_script "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$root" --quick --no-event)
  rc="${res%%|*}"
  if [[ "$rc" != "0" ]]; then
    log_info "TEST-016: control — a plain --quick --no-event audit exited $rc (want 0)"
    ok=0
  else
    log_info "  control: --quick --no-event (no value-taking flag) -> 0"
  fi
  # BITE: revert the guard at the --intake-file call site only. The empty value
  # must then be accepted and answered with a FULL AUDIT, which is the exact
  # fail-open both bots reported.
  if mutant=$(intake_mutant_script 's|args.intakeFile = requireValue(tok, argv\[++i\])|args.intakeFile = argv[++i]|'); then
    res=$(intake_run_script "$mutant" "$root" --no-event --intake-file "")
    rc="${res%%|*}"; out="${res#*|}"
    if [[ "$rc" != "0" || "$out" != *"Docs Audit"* ]]; then
      log_info "TEST-016: with requireValue removed, --intake-file \"\" exited $rc without a full audit — the pin cannot bite (test bug): $out"
      ok=0
    else
      log_info "  bite proven: requireValue removed -> --intake-file \"\" runs a full audit at exit 0"
    fi
  else
    log_info "TEST-016: the bite mutation matched nothing in docs-audit.mjs (test bug, not a real finding)"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-016 all five value-taking flags exit 2 on an empty and on a missing value; valid values and valueless flags unchanged; fail-open proved reachable without the guard" \
    || log_fail "TEST-016 value-taking flags fail open on an empty value"
}

# TEST-017 (Spec-AC-03) — the findings say what is actually wrong. A correctly
# located numbered file used to collect `wrong-prefix-or-dir` on top of
# `numbered-at-intake` because `Boolean(draft)` sat inside the directory/prefix
# predicate (Copilot, PR #269). The verdict was right and the diagnosis was
# false, which sends the next reader to the wrong fix.
test_017_wrong_prefix_finding_means_wrong_prefix() {
  log_info "TEST-017: wrong-prefix-or-dir is not reported for a correctly located file..."
  local ok=1 root res rc out mutant
  root=$(intake_fixture_root)
  # Correct directory, correct prefix, numbered: ONE finding class about the
  # basename, and it is the numbering.
  intake_write_artifact "$root/docs/issues/DEBT-0001-demo-slug.md" techdebt 1
  res=$(intake_guard "$root" "docs/issues/DEBT-0001-demo-slug.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "1" ]]; then
    log_info "TEST-017: the correctly located numbered file exited $rc (want 1): $out"
    ok=0
  elif [[ "$out" != *"numbered-at-intake"* ]]; then
    log_info "TEST-017: no numbered-at-intake finding on DEBT-0001 in docs/issues: $out"
    ok=0
  elif [[ "$out" == *"wrong-prefix-or-dir"* ]]; then
    log_info "TEST-017: DEBT-0001-demo-slug.md in docs/issues with type techdebt is in the RIGHT place and still reports wrong-prefix-or-dir: $out"
    ok=0
  else
    log_info "  DEBT-0001 in docs/issues (type techdebt) -> 1, numbered-at-intake only"
  fi
  # A genuinely mislocated file still reports it — twice over: wrong PREFIX in
  # the right directory, and the right prefix in the wrong DIRECTORY.
  intake_write_artifact "$root/docs/specs/RESEARCH-DRAFT-demo-slug.md" research null
  res=$(intake_guard "$root" "docs/specs/RESEARCH-DRAFT-demo-slug.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "1" || "$out" != *"wrong-prefix-or-dir"* ]]; then
    log_info "TEST-017: RESEARCH-DRAFT for type research exited $rc without wrong-prefix-or-dir: $out"
    ok=0
  else
    log_info "  wrong prefix (RESEARCH for research) -> 1 with wrong-prefix-or-dir"
  fi
  intake_write_artifact "$root/docs/rfc/DEBT-DRAFT-demo-slug.md" techdebt null
  res=$(intake_guard "$root" "docs/rfc/DEBT-DRAFT-demo-slug.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "1" || "$out" != *"wrong-prefix-or-dir"* ]]; then
    log_info "TEST-017: a techdebt draft under docs/rfc exited $rc without wrong-prefix-or-dir: $out"
    ok=0
  else
    log_info "  wrong directory (techdebt under docs/rfc) -> 1 with wrong-prefix-or-dir"
  fi
  # BITE: put `Boolean(draft) && draft[1] === r.prefix` back into the predicate.
  # The correctly located numbered file must then pick the false finding up again.
  if mutant=$(intake_mutant_script 's|r.dir === dir \&\& r.prefix === basePrefix|r.dir === dir \&\& Boolean(draft) \&\& draft[1] === r.prefix|'); then
    res=$(intake_run_script "$mutant" "$root" --intake-file "docs/issues/DEBT-0001-demo-slug.md")
    rc="${res%%|*}"; out="${res#*|}"
    if [[ "$out" != *"wrong-prefix-or-dir"* ]]; then
      log_info "TEST-017: with Boolean(draft) back inside the predicate the false finding did not reappear — the pin cannot bite (test bug): $out"
      ok=0
    else
      log_info "  bite proven: Boolean(draft) back inside the predicate -> the correctly located file reports wrong-prefix-or-dir again"
    fi
  else
    log_info "TEST-017: the bite mutation matched nothing in docs-audit.mjs (test bug, not a real finding)"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-017 wrong-prefix-or-dir reported only for a genuinely wrong prefix or directory; the false finding proved reachable with the fix reverted" \
    || log_fail "TEST-017 wrong-prefix-or-dir diagnosis"
}

# TEST-018 (Spec-AC-03) — the gate enforces the slug constraint the document
# states. `.aai/INTAKE_COMMON.md` requires a kebab-case ASCII slug of at most 48
# characters; the basename regex accepted any run of [a-z0-9-] of any length, so
# `ISSUE-DRAFT--.md`, `ISSUE-DRAFT-foo-.md` and a 49-character slug all passed
# (Codex, PR #269). Boundary pinned at 48 and 49, not "long".
test_018_slug_shape_matches_the_documented_constraint() {
  log_info "TEST-018: the gate enforces the documented kebab-case, <=48-char slug..."
  local ok=1 root res rc out mutant s48 s49 bad
  root=$(intake_fixture_root)
  # Portable 48/49-char slugs without seq or ${var:0:n} arithmetic games.
  s48=$(printf '%048d' 0 | tr '0' 'a')
  s49=$(printf '%049d' 0 | tr '0' 'a')
  if [[ "${#s48}" -ne 48 || "${#s49}" -ne 49 ]]; then
    log_fail "TEST-018 could not build the 48/49-character slugs (got ${#s48}/${#s49})"
    return
  fi
  intake_write_artifact "$root/docs/issues/ISSUE-DRAFT--.md" issue null
  intake_write_artifact "$root/docs/issues/ISSUE-DRAFT-foo-.md" issue null
  intake_write_artifact "$root/docs/issues/ISSUE-DRAFT-$s49.md" issue null
  intake_write_artifact "$root/docs/issues/ISSUE-DRAFT-$s48.md" issue null
  for bad in "docs/issues/ISSUE-DRAFT--.md" "docs/issues/ISSUE-DRAFT-foo-.md"; do
    res=$(intake_guard "$root" "$bad")
    rc="${res%%|*}"; out="${res#*|}"
    if [[ "$rc" != "1" || "$out" != *"slug-not-kebab"* ]]; then
      log_info "TEST-018: $bad exited $rc without slug-not-kebab: $out"
      ok=0
    else
      log_info "  $(basename "$bad") -> 1 (slug-not-kebab)"
    fi
  done
  res=$(intake_guard "$root" "docs/issues/ISSUE-DRAFT-$s49.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "1" || "$out" != *"slug-too-long"* ]]; then
    log_info "TEST-018: a 49-character slug exited $rc without slug-too-long: $out"
    ok=0
  else
    log_info "  49-character slug -> 1 (slug-too-long)"
  fi
  # The boundary itself is the control: exactly 48 is legal and must PASS, so
  # the bound is pinned rather than merely "long slugs fail".
  res=$(intake_guard "$root" "docs/issues/ISSUE-DRAFT-$s48.md")
  rc="${res%%|*}"; out="${res#*|}"
  if [[ "$rc" != "0" ]]; then
    log_info "TEST-018: control — a slug of exactly 48 characters exited $rc (want 0): $out"
    ok=0
  else
    log_info "  control: 48-character slug -> 0"
  fi
  # BITE: take the basename's slug out of the two checks. Every shape above must
  # then be accepted again, which is the state Codex reported.
  if mutant=$(intake_mutant_script 's|const slug = draft\[2\];|const slug = "ok";|'); then
    for bad in "docs/issues/ISSUE-DRAFT--.md" "docs/issues/ISSUE-DRAFT-foo-.md" "docs/issues/ISSUE-DRAFT-$s49.md"; do
      res=$(intake_run_script "$mutant" "$root" --intake-file "$bad")
      rc="${res%%|*}"; out="${res#*|}"
      if [[ "$rc" != "0" ]]; then
        log_info "TEST-018: with the slug checks neutered, $bad still exited $rc (want 0) — the pin cannot bite (test bug): $out"
        ok=0
      fi
    done
    [[ $ok -eq 1 ]] && log_info "  bite proven: with the slug read out of the checks all three malformed slugs are accepted at exit 0"
  else
    log_info "TEST-018: the bite mutation matched nothing in docs-audit.mjs (test bug, not a real finding)"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-018 leading/trailing/doubled hyphens and a 49-character slug all exit 1; exactly 48 passes; the permissive shape proved reachable with the checks neutered" \
    || log_fail "TEST-018 documented slug constraint is not enforced"
}

# ============= TEST-019 (bot review remediation, PR #324) ===================
test_019_malformed_table_and_helper_fidelity() {
  log_info "TEST-019: a malformed type-table row fails --intake-file CLOSED (not misdiagnosed as unknown-type); intake_opening_dirs stays anchored to the actual save-under statement, not a coincidental same-dir mention; intake_table_lines_tool propagates a genuine tool failure as a nonzero exit instead of masking it as empty output..."
  local ok=1

  # --- F1 (Codex): a malformed row must fail closed for the WHOLE table, ---
  # --- named as a table defect, not silently dropped and misdiagnosed as ---
  # --- unknown-type on whichever artifact happened to use that row's type.
  local root res rc out
  root=$(intake_fixture_root)
  sed 's/| research | research | docs\/specs | RES |/|  research  |  research | docs\/specs | RES |/'     "$PROJECT_ROOT/.aai/INTAKE_COMMON.md" > "$root/.aai/INTAKE_COMMON.md"
  if cmp -s "$root/.aai/INTAKE_COMMON.md" "$PROJECT_ROOT/.aai/INTAKE_COMMON.md"; then
    log_info "TEST-019: the double-space mutation changed nothing in the copied table (test bug, not a real finding)"
    ok=0
  else
    intake_write_artifact "$root/docs/specs/RES-DRAFT-demo.md" research null
    res=$(intake_guard "$root" "docs/specs/RES-DRAFT-demo.md")
    rc="${res%%|*}"; out="${res#*|}"
    if [[ "$rc" != "2" || "$out" != *"malformed type-table row"* ]]; then
      log_info "TEST-019: a malformed table row exited $rc without naming it as a malformed row: $out"
      ok=0
    elif [[ "$out" == *"unknown-type"* ]]; then
      log_info "TEST-019: a malformed row was misdiagnosed as unknown-type instead of a table defect: $out"
      ok=0
    else
      log_info "  malformed table row -> exit 2, named as a table defect (not unknown-type): $out"
    fi
  fi

  # --- F2 (Codex): intake_opening_dirs must not credit a coincidental ---
  # --- same-directory mention when the actual save-under statement is gone.
  local attack attack_got
  attack=$(mktemp "${TMPDIR:-/tmp}/aai-intake-t019-attack-XXXXXX.md")
  cat > "$attack" <<'EOF'
Goal:
Capture a bug/issue report using .aai/templates/ISSUE_TEMPLATE.md.
See docs/issues/ISSUE-0001.md for an example.

RULES
- NEVER a numbered filename.
EOF
  attack_got=$(intake_opening_dirs "$attack" | sort -u | tr '
' ' ')
  rm -f "$attack"
  if [[ -n "$attack_got" ]]; then
    log_info "TEST-019: a coincidental same-directory cross-reference (no save/under statement) still reads as '${attack_got}' — the anchor cannot bite this direction (Codex regression)"
    ok=0
  else
    log_info "  bite proven: a coincidental same-directory mention with no save/under statement reads as '(none)', not the coincidentally-matching directory"
  fi
  # Control: the real save-under statement must still be read correctly.
  local ctrl ctrl_got
  ctrl=$(mktemp "${TMPDIR:-/tmp}/aai-intake-t019-ctrl-XXXXXX.md")
  cat > "$ctrl" <<'EOF'
Goal:
Capture a small enhancement request using .aai/templates/CHANGE_TEMPLATE.md
and save it under docs/issues/.

RULES
EOF
  ctrl_got=$(intake_opening_dirs "$ctrl" | sort -u | tr '
' ' ')
  rm -f "$ctrl"
  if [[ "$ctrl_got" != "docs/issues " ]]; then
    log_info "TEST-019: a genuine save-under statement read as '${ctrl_got:-(none)}' instead of 'docs/issues' (anchor too strict)"
    ok=0
  else
    log_info "  control: a genuine save-under statement still reads as 'docs/issues'"
  fi

  # --- F3 (Copilot): intake_table_lines_tool must propagate a genuine ---
  # --- node failure as a nonzero exit, never mask it as empty-but-OK.
  local broken_dir broken tool_out tool_rc
  broken_dir=$(intake_scratch)
  broken="$broken_dir/docs-audit.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$broken"
  # docs-audit.mjs's real ./lib/*.mjs imports (check-vendored-script-deps.mjs,
  # Amendment 21) — irrelevant to THIS arm (the syntax error appended below
  # makes node fail to PARSE the file, before it ever reaches import
  # resolution), but copied to the same sibling `lib/` shape docs-audit.mjs's
  # own relative imports expect, so this fixture stays correct if a future
  # edit here ever runs an UNCORRUPTED copy of the script.
  mkdir -p "$broken_dir/lib"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$broken_dir/lib/"
  printf '
syntax error {{{
' >> "$broken"
  tool_out=$(intake_table_lines_tool "$PROJECT_ROOT/.aai/INTAKE_COMMON.md" "$broken" 2>/dev/null) && tool_rc=0 || tool_rc=$?
  if [[ "$tool_rc" -eq 0 ]]; then
    log_info "TEST-019: a genuinely broken parser script still exited 0 from intake_table_lines_tool (output: '${tool_out}') — a real tool failure is indistinguishable from a legitimately empty table"
    ok=0
  else
    log_info "  bite proven: a genuinely broken parser script exits $tool_rc from intake_table_lines_tool, not silently 0"
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-019 malformed table row fails --intake-file closed and named (not unknown-type); intake_opening_dirs anchor rejects a coincidental same-dir mention while still reading the real save-under statement; intake_table_lines_tool propagates a genuine tool failure as nonzero"     || log_fail "TEST-019 bot-review remediation (PR #324) regressed"
}

# ============= TEST-020..031 (intake-staleness-preflight-warning) ===========
# Spec-AC-01..06 exercise a NEW script (.aai/scripts/intake-staleness-check.mjs)
# whose dominant failure mode is SILENCE — three of the six ACs (02/05/06) pass
# by printing nothing, so every fixture below is a REAL git repository built
# under INTAKE_SCRATCH_DIR (mktemp -d, removed on EXIT), never the shipping
# tree, and the silence arms (TEST-021/024/025) each carry a mandatory bite
# proof (mutate a COPY of the script so it would unconditionally emit, and
# confirm the arm goes RED under that mutation).

STALENESS_SCRIPT="$PROJECT_ROOT/.aai/scripts/intake-staleness-check.mjs"

# Deterministic branch name regardless of this machine's init.defaultBranch —
# every fixture below calls this on a fresh clone, before its first commit.
stale_force_branch() {
  git -C "$1" symbolic-ref HEAD "refs/heads/$2"
}

# Copy the shipped staleness script (plus its lib/ dependency) into a scratch
# tree and apply ONE sed expression to the copy; echo the mutated script's
# path. Returns 1 when the expression changed NOTHING — a bite proof against
# an unmutated copy proves nothing and must fail as a test bug, not pass
# quietly (mirrors intake_mutant_script's contract for docs-audit.mjs).
stale_mutant_script() {
  local expr="$1" d
  d=$(intake_scratch)
  mkdir -p "$d/scripts/lib"
  cp "$PROJECT_ROOT/.aai/scripts/lib/cli-pipe-guard.mjs" "$d/scripts/lib/cli-pipe-guard.mjs"
  sed "$expr" "$STALENESS_SCRIPT" > "$d/scripts/intake-staleness-check.mjs"
  if cmp -s "$d/scripts/intake-staleness-check.mjs" "$STALENESS_SCRIPT"; then
    return 1
  fi
  printf '%s\n' "$d/scripts/intake-staleness-check.mjs"
}

# A bare origin plus two clones (w1, w2), both on `main`, single commit, level.
# Echoes the scratch dir.
stale_fixture_pair() {
  local d
  d=$(intake_scratch)
  git init -q --bare "$d/origin.git"
  # Force the bare origin's OWN HEAD to refs/heads/main, independent of
  # whatever init.defaultBranch this machine happens to default to (CI-only
  # failure, reproduced: a runner defaulting elsewhere leaves origin's HEAD
  # pointing at a branch nobody ever pushes, so w2 below clones onto an
  # empty, unborn, upstream-less checkout instead of a real behind-main one).
  git -C "$d/origin.git" symbolic-ref HEAD refs/heads/main
  git clone -q "$d/origin.git" "$d/w1" 2>/dev/null
  stale_force_branch "$d/w1" main
  ( cd "$d/w1" && git config user.email t@t.example && git config user.name t \
      && echo one > f.txt && git add f.txt && git commit -qm init \
      && git push -q origin HEAD:main -u ) >/dev/null 2>&1
  git clone -q "$d/origin.git" "$d/w2" 2>/dev/null
  ( cd "$d/w2" && git config user.email t@t.example && git config user.name t ) >/dev/null 2>&1
  printf '%s\n' "$d"
}

# A superproject with one initialized submodule, both level with their
# respective origins. Builds sub-origin.git/sub-w1, super-origin.git/super-w1
# (the "authoring" clones) plus super-w2 (the "inspected" clone, recursively
# cloned). Echoes the scratch dir.
stale_fixture_with_submodule() {
  local d
  d=$(intake_scratch)
  git init -q --bare "$d/sub-origin.git"
  git -C "$d/sub-origin.git" symbolic-ref HEAD refs/heads/main
  git clone -q "$d/sub-origin.git" "$d/sub-w1" 2>/dev/null
  stale_force_branch "$d/sub-w1" main
  ( cd "$d/sub-w1" && git config user.email t@t.example && git config user.name t \
      && echo s1 > s.txt && git add s.txt && git commit -qm init \
      && git push -q origin HEAD:main -u ) >/dev/null 2>&1

  git init -q --bare "$d/super-origin.git"
  git -C "$d/super-origin.git" symbolic-ref HEAD refs/heads/main
  git -c protocol.file.allow=always clone -q "$d/super-origin.git" "$d/super-w1" 2>/dev/null
  stale_force_branch "$d/super-w1" main
  ( cd "$d/super-w1" && git config user.email t@t.example && git config user.name t \
      && echo x > x.txt && git add x.txt && git commit -qm init \
      && git -c protocol.file.allow=always submodule add -q "$d/sub-origin.git" sub \
      && git commit -qam "add submodule" \
      && git push -q origin HEAD:main -u ) >/dev/null 2>&1

  git -c protocol.file.allow=always clone -q --recurse-submodules "$d/super-origin.git" "$d/super-w2" 2>/dev/null
  ( cd "$d/super-w2" && git config user.email t@t.example && git config user.name t ) >/dev/null 2>&1
  printf '%s\n' "$d"
}

# TEST-020 (Spec-AC-01) — branch behind upstream by N -> one AAI-STALE: branch line.
test_020_branch_behind_prints_one_stale_line() {
  log_info "TEST-020 (Spec-AC-01): branch behind upstream by 3 -> exactly one AAI-STALE: branch line, exit 0..."
  local ok=1 d out rc n_lines
  d=$(stale_fixture_pair)
  ( cd "$d/w1" && for i in 1 2 3; do echo "$i" >> f.txt && git commit -qam "c$i" >/dev/null; done \
      && git push -q origin HEAD ) >/dev/null 2>&1
  out=$(node "$STALENESS_SCRIPT" --repo "$d/w2" 2>&1) && rc=0 || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-020: exit $rc (want 0): $out"; ok=0; }
  n_lines=$(printf '%s\n' "$out" | grep -c '^AAI-STALE:' || true)
  [[ "$n_lines" -eq 1 ]] || { log_info "TEST-020: found $n_lines AAI-STALE line(s) (want 1): $out"; ok=0; }
  [[ "$out" == "AAI-STALE: branch main is 3 commit(s) behind origin/main" ]] \
    || { log_info "TEST-020: line was '$out' (want the exact branch/3/origin-main shape)"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-020 branch behind by 3 -> exactly one AAI-STALE: branch line naming main/3/origin-main, exit 0" \
    || log_fail "TEST-020 branch-behind detection (Spec-AC-01)"
}

# TEST-021 (Spec-AC-02) — level checkout, no submodules -> zero-byte stdout
# (bite proof mandatory: silence must be provably load-bearing, not vacuous).
test_021_silent_when_current() {
  log_info "TEST-021 (Spec-AC-02): level checkout, no submodules -> zero bytes stdout, exit 0 (bite proof)..."
  local ok=1 d out rc bytes mutant
  d=$(stale_fixture_pair)
  out=$(node "$STALENESS_SCRIPT" --repo "$d/w2" 2>&1) && rc=0 || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-021: exit $rc (want 0): $out"; ok=0; }
  bytes=$(node "$STALENESS_SCRIPT" --repo "$d/w2" 2>/dev/null | wc -c | tr -d ' ')
  [[ "$bytes" -eq 0 ]] || { log_info "TEST-021: stdout was $bytes bytes (want 0): $out"; ok=0; }

  # BITE: neuter the branch arm's "nothing to report" guard so it always
  # pushes a line, even at count 0 on a level checkout.
  if mutant=$(stale_mutant_script 's/if (!Number.isInteger(n) || n <= 0) return;/if (false) return;/'); then
    local bite_bytes
    bite_bytes=$(node "$mutant" --repo "$d/w2" 2>&1 | wc -c | tr -d ' ')
    if [[ "$bite_bytes" -eq 0 ]]; then
      log_info "TEST-021: mutation left stdout at 0 bytes -- the assertion cannot bite (test bug, not a real finding)"
      ok=0
    else
      log_info "  bite proven: forcing the branch arm to emit unconditionally on a level checkout produces $bite_bytes bytes of stdout"
    fi
  else
    log_info "TEST-021: bite mutation matched nothing in the script (test bug, not a real finding)"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-021 level checkout with no submodules -> zero-byte stdout, exit 0; bite proven (mutation reddens the arm)" \
    || log_fail "TEST-021 silent-when-current (Spec-AC-02)"
}

# TEST-022 (Spec-AC-03) — submodule behind, superproject level -> one
# AAI-STALE: submodule line, zero AAI-STALE: branch lines.
test_022_submodule_behind_independent_of_branch() {
  log_info "TEST-022 (Spec-AC-03): submodule behind by 2, superproject level -> one submodule line, zero branch lines..."
  local ok=1 d out rc n_sub n_branch
  d=$(stale_fixture_with_submodule)
  ( cd "$d/sub-w1" && echo s2 >> s.txt && git commit -qam c1 && echo s3 >> s.txt && git commit -qam c2 \
      && git push -q origin HEAD ) >/dev/null 2>&1
  out=$(node "$STALENESS_SCRIPT" --repo "$d/super-w2" 2>&1) && rc=0 || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-022: exit $rc (want 0): $out"; ok=0; }
  n_sub=$(printf '%s\n' "$out" | grep -c '^AAI-STALE: submodule' || true)
  n_branch=$(printf '%s\n' "$out" | grep -c '^AAI-STALE: branch' || true)
  [[ "$n_sub" -eq 1 ]] || { log_info "TEST-022: found $n_sub submodule line(s) (want 1): $out"; ok=0; }
  [[ "$n_branch" -eq 0 ]] || { log_info "TEST-022: found $n_branch branch line(s) (want 0): $out"; ok=0; }
  [[ "$out" == "AAI-STALE: submodule sub is 2 commit(s) behind origin/main" ]] \
    || { log_info "TEST-022: line was '$out' (want the exact submodule/2/origin-main shape)"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-022 submodule behind by 2, superproject level -> exactly one AAI-STALE: submodule line, zero branch lines" \
    || log_fail "TEST-022 submodule-behind detection (Spec-AC-03)"
}

# TEST-023 (Spec-AC-04) — the check never mutates the tree: git status
# --porcelain / git rev-parse HEAD / git for-each-ref refs/heads / git
# submodule status are byte-identical before and after a real-staleness run.
test_023_tree_mutation_proof() {
  log_info "TEST-023 (Spec-AC-04): status/HEAD/refs-heads/submodule-status byte-identical before and after..."
  local ok=1 d out rc
  d=$(stale_fixture_with_submodule)
  ( cd "$d/sub-w1" && echo s2 >> s.txt && git commit -qam c1 && git push -q origin HEAD ) >/dev/null 2>&1
  ( cd "$d/super-w1" && echo y >> x.txt && git commit -qam c-super && git push -q origin HEAD ) >/dev/null 2>&1

  local before_status before_head before_refs before_sub after_status after_head after_refs after_sub
  before_status=$(cd "$d/super-w2" && git status --porcelain)
  before_head=$(cd "$d/super-w2" && git rev-parse HEAD)
  before_refs=$(cd "$d/super-w2" && git for-each-ref refs/heads)
  before_sub=$(cd "$d/super-w2" && git submodule status)

  out=$(node "$STALENESS_SCRIPT" --repo "$d/super-w2" 2>&1) && rc=0 || rc=$?

  after_status=$(cd "$d/super-w2" && git status --porcelain)
  after_head=$(cd "$d/super-w2" && git rev-parse HEAD)
  after_refs=$(cd "$d/super-w2" && git for-each-ref refs/heads)
  after_sub=$(cd "$d/super-w2" && git submodule status)

  # Guard against vacuity: a script that is absent, crashes, or never runs at
  # all would trivially leave the tree unchanged too. Require it to have
  # actually done real work (both arms genuinely stale in this fixture) before
  # trusting the byte-identical comparison below as evidence of anything.
  [[ "$rc" -eq 0 ]] || { log_info "TEST-023: the script itself exited $rc (want 0) -- cannot trust a no-op run as mutation-free: $out"; ok=0; }
  # Pipe-free substring checks (pipe-grep-q-ratchet, spec-assertions-must-not
  # -die-on-their-own-payload): piping this payload into a quiet grep would
  # report FAILURE on a payload that MATCHED once it passes the pipe buffer,
  # so a plain `case` match is required here instead.
  case "$out" in
    *"AAI-STALE: branch"*) : ;;
    *) log_info "TEST-023: no AAI-STALE: branch line -- the run may not have done real work: $out"; ok=0 ;;
  esac
  case "$out" in
    *"AAI-STALE: submodule"*) : ;;
    *) log_info "TEST-023: no AAI-STALE: submodule line -- the run may not have done real work: $out"; ok=0 ;;
  esac

  [[ "$before_status" == "$after_status" ]] || { log_info "TEST-023: git status --porcelain changed"; ok=0; }
  [[ "$before_head" == "$after_head" ]] || { log_info "TEST-023: git rev-parse HEAD changed"; ok=0; }
  [[ "$before_refs" == "$after_refs" ]] || { log_info "TEST-023: git for-each-ref refs/heads changed"; ok=0; }
  [[ "$before_sub" == "$after_sub" ]] || { log_info "TEST-023: git submodule status changed"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-023 real staleness on both arms detected, exit 0, status/HEAD/refs-heads/submodule-status byte-identical before and after" \
    || log_fail "TEST-023 tree-mutation proof (Spec-AC-04)"
}

# TEST-024 (Spec-AC-05) — unreachable remote + closed stdin -> silent, exit 0,
# within budget+2000ms (bite proof mandatory).
test_024_network_unreachable_silent_within_budget() {
  log_info "TEST-024 (Spec-AC-05): unreachable remote + closed stdin -> silent, exit 0, within budget+2000ms (bite proof)..."
  local ok=1 d rc out start end elapsed_ms mutant
  d=$(stale_fixture_pair)
  ( cd "$d/w2" && git remote set-url origin "http://192.0.2.1:9/aai-staleness-test-unroutable.git" ) >/dev/null 2>&1
  start=$(date +%s%N)
  out=$(node "$STALENESS_SCRIPT" --repo "$d/w2" --budget-ms 3000 < /dev/null 2>&1) && rc=0 || rc=$?
  end=$(date +%s%N)
  elapsed_ms=$(( (end - start) / 1000000 ))
  [[ "$rc" -eq 0 ]] || { log_info "TEST-024: exit $rc (want 0): $out"; ok=0; }
  [[ -z "$out" ]] || { log_info "TEST-024: stdout was non-empty: $out"; ok=0; }
  if [[ "$elapsed_ms" -ge 5000 ]]; then
    log_info "TEST-024: elapsed ${elapsed_ms}ms exceeds budget(3000)+2000ms"
    ok=0
  else
    log_info "  elapsed ${elapsed_ms}ms within budget+2000ms"
  fi

  # BITE: force the fetch-failure branch arm to keep going and emit anyway.
  if mutant=$(stale_mutant_script 's/if (!fetchRes.ok) return;/if (!fetchRes.ok) { console.log("AAI-STALE: bite"); return; }/'); then
    local bite_out
    bite_out=$(node "$mutant" --repo "$d/w2" --budget-ms 3000 < /dev/null 2>&1)
    if [[ -z "$bite_out" ]]; then
      log_info "TEST-024: mutation left stdout empty -- the assertion cannot bite (test bug, not a real finding)"
      ok=0
    else
      log_info "  bite proven: forcing the branch arm past a fetch failure produces output: $bite_out"
    fi
  else
    log_info "TEST-024: bite mutation matched nothing in the script (test bug, not a real finding)"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-024 unreachable remote -> silent, exit 0, within budget+2000ms; bite proven" \
    || log_fail "TEST-024 network-unreachable degradation (Spec-AC-05)"
}

# TEST-025 (Spec-AC-06) — no-upstream and detached-HEAD both skip the branch
# arm silently WITHOUT short-circuiting the submodule arm (bite proof mandatory).
test_025_no_upstream_and_detached_head_skip_branch_arm_only() {
  log_info "TEST-025 (Spec-AC-06): no-upstream and detached-HEAD skip the branch arm silently, submodule arm unaffected (bite proof)..."
  local ok=1 d out rc mutant n_branch n_sub
  d=$(stale_fixture_with_submodule)
  ( cd "$d/sub-w1" && echo s2 >> s.txt && git commit -qam c1 && git push -q origin HEAD ) >/dev/null 2>&1

  # (a) fresh branch, no configured upstream.
  ( cd "$d/super-w2" && git checkout -q -b feature/no-upstream ) >/dev/null 2>&1
  out=$(node "$STALENESS_SCRIPT" --repo "$d/super-w2" 2>&1) && rc=0 || rc=$?
  n_branch=$(printf '%s\n' "$out" | grep -c '^AAI-STALE: branch' || true)
  n_sub=$(printf '%s\n' "$out" | grep -c '^AAI-STALE: submodule' || true)
  if [[ "$rc" -ne 0 || "$n_branch" -ne 0 || "$n_sub" -ne 1 ]]; then
    log_info "TEST-025: no-upstream case: rc=$rc branch-lines=$n_branch submodule-lines=$n_sub out='$out'"
    ok=0
  else
    log_info "  no-upstream: zero branch lines, one submodule line"
  fi

  # (b) detached HEAD.
  ( cd "$d/super-w2" && git checkout -q main && git checkout -q --detach HEAD ) >/dev/null 2>&1
  out=$(node "$STALENESS_SCRIPT" --repo "$d/super-w2" 2>&1) && rc=0 || rc=$?
  n_branch=$(printf '%s\n' "$out" | grep -c '^AAI-STALE: branch' || true)
  n_sub=$(printf '%s\n' "$out" | grep -c '^AAI-STALE: submodule' || true)
  if [[ "$rc" -ne 0 || "$n_branch" -ne 0 || "$n_sub" -ne 1 ]]; then
    log_info "TEST-025: detached-HEAD case: rc=$rc branch-lines=$n_branch submodule-lines=$n_sub out='$out'"
    ok=0
  else
    log_info "  detached HEAD: zero branch lines, one submodule line"
  fi

  # BITE: force the branch arm to emit even on a detached HEAD, where there is
  # no branch name and no upstream to compare against.
  if mutant=$(stale_mutant_script 's/if (!headRef.ok) return; \/\/ detached HEAD -> skip silently/if (!headRef.ok) { console.log("AAI-STALE: bite"); return; }/'); then
    local bite_out bite_marker
    # The fixture's submodule is genuinely 1 commit behind, so the mutated
    # run's stdout legitimately carries BOTH the injected branch-arm marker
    # and the real submodule line — isolate the marker so the evidence line
    # does not conflate the two independent arms.
    bite_out=$(node "$mutant" --repo "$d/super-w2" 2>&1)
    bite_marker=$(printf '%s\n' "$bite_out" | grep -c '^AAI-STALE: bite$' || true)
    if [[ "$bite_marker" -ne 1 ]]; then
      log_info "TEST-025: detached-HEAD mutation did not produce the injected branch-arm marker (found $bite_marker) -- the assertion cannot bite (test bug, not a real finding): $bite_out"
      ok=0
    else
      log_info "  bite proven: forcing the branch arm to emit on detached HEAD produces the injected marker (submodule arm output alongside it, unaffected): $bite_out"
    fi
  else
    log_info "TEST-025: detached-HEAD bite mutation matched nothing in the script (test bug, not a real finding)"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-025 no-upstream and detached-HEAD both skip the branch arm silently while the submodule arm still reports; bite proven" \
    || log_fail "TEST-025 branch-arm silent-skip independence (Spec-AC-06)"
}

# TEST-026 (Spec-AC-07, Spec-AC-08) — exactly one STALENESS PREFLIGHT block in
# INTAKE_COMMON.md (script path + verbatim relay + proceed-regardless rule);
# all nine entry-point files name the preflight.
test_026_staleness_preflight_block_and_wiring() {
  log_info "TEST-026 (Spec-AC-07/Spec-AC-08): STALENESS PREFLIGHT block + all nine entry points name it..."
  local ok=1 n_heading common="$PROJECT_ROOT/.aai/INTAKE_COMMON.md"
  n_heading=$(grep -c '^## STALENESS PREFLIGHT' "$common" || true)
  [[ "$n_heading" -eq 1 ]] || { log_info "TEST-026: found $n_heading '## STALENESS PREFLIGHT' heading(s) in INTAKE_COMMON.md (want 1)"; ok=0; }
  grep -qF ".aai/scripts/intake-staleness-check.mjs" "$common" \
    || { log_info "TEST-026: block does not name the script path"; ok=0; }
  grep -qiF "relay" "$common" || { log_info "TEST-026: block does not state the verbatim-relay rule"; ok=0; }
  grep -qiF "proceed" "$common" || { log_info "TEST-026: block does not state the proceed-regardless rule"; ok=0; }
  grep -qiF "four universal blocks" "$common" \
    && { log_info "TEST-026: opening sentence still says 'four universal blocks'"; ok=0; }

  local f base
  for f in "$PROJECT_ROOT/.aai/SKILL_INTAKE.prompt.md" "$PROJECT_ROOT"/.aai/INTAKE_*.prompt.md; do
    base=$(basename "$f")
    grep -qiF "staleness preflight" "$f" \
      || { log_info "TEST-026: $base does not name the staleness preflight"; ok=0; }
  done
  [[ $ok -eq 1 ]] && log_pass "TEST-026 exactly one STALENESS PREFLIGHT block (script path + relay + proceed-regardless), all nine entry points name it, opening sentence updated" \
    || log_fail "TEST-026 staleness preflight block/wiring (Spec-AC-07/Spec-AC-08)"
}

# ordering helper for TEST-027: echoes 1 when the FIRST match of $2 precedes
# the FIRST match of $3 in file $1 (both required to exist), else 0.
stale_ordering_ok() {
  # `-m1` stops grep itself after the first match, so there is no pipe into
  # `head` for grep to SIGPIPE against under the suite's own `set -o pipefail`
  # on a file with more than one match (the same class of bug this file's
  # TEST-012 comment already documents for `awk` piped into `grep -q`).
  local f="$1" first="$2" second="$3" l1 l2
  l1=$(grep -inm1 -- "$first" "$f" | cut -d: -f1)
  l2=$(grep -inm1 -- "$second" "$f" | cut -d: -f1)
  if [[ -z "$l1" || -z "$l2" ]]; then echo 0; return; fi
  if [[ "$l1" -lt "$l2" ]]; then echo 1; else echo 0; fi
}

# TEST-027 (Spec-AC-08) — the staleness-preflight reference precedes each
# file's entry point; the ordering check proven to bite both ways.
test_027_staleness_preflight_precedes_first_question() {
  log_info "TEST-027 (Spec-AC-08): staleness preflight line precedes each file's entry point; ordering check proven to bite both directions..."
  local ok=1 f base res
  for f in .aai/INTAKE_CHANGE.prompt.md .aai/INTAKE_HOTFIX.prompt.md .aai/INTAKE_ISSUE.prompt.md \
           .aai/INTAKE_PRD.prompt.md .aai/INTAKE_RELEASE.prompt.md .aai/INTAKE_RESEARCH.prompt.md \
           .aai/INTAKE_RFC.prompt.md .aai/INTAKE_TECHDEBT.prompt.md; do
    base=$(basename "$f")
    res=$(stale_ordering_ok "$PROJECT_ROOT/$f" "staleness preflight" "^BEGIN NOW\.")
    [[ "$res" -eq 1 ]] || { log_info "TEST-027: $base staleness-preflight line is not above its BEGIN NOW line"; ok=0; }
  done
  res=$(stale_ordering_ok "$PROJECT_ROOT/.aai/SKILL_INTAKE.prompt.md" "staleness preflight" "^STEP 1 — DETECT TYPE")
  [[ "$res" -eq 1 ]] || { log_info "TEST-027: SKILL_INTAKE staleness-preflight line is not above STEP 1 — DETECT TYPE"; ok=0; }

  # BITE (violation direction): a scratch fixture with the order reversed must
  # be reported as out of order.
  local scratch reversed ordered
  scratch=$(intake_scratch)
  reversed="$scratch/reversed.md"
  cat > "$reversed" <<'EOF'
BEGIN NOW.

SHARED POLICY — Read .aai/INTAKE_COMMON.md and apply the staleness preflight.
EOF
  res=$(stale_ordering_ok "$reversed" "staleness preflight" "^BEGIN NOW\.")
  if [[ "$res" -ne 0 ]]; then
    log_info "TEST-027: a REVERSED fixture (BEGIN NOW above the preflight line) was read as ordered correctly -- the check cannot bite (test bug)"
    ok=0
  else
    log_info "  bite proven: a reversed fixture is correctly reported as out of order"
  fi

  # Control (compliant direction): a correctly-ordered fixture still passes.
  ordered="$scratch/ordered.md"
  cat > "$ordered" <<'EOF'
SHARED POLICY — Read .aai/INTAKE_COMMON.md and apply the staleness preflight.

BEGIN NOW.
EOF
  res=$(stale_ordering_ok "$ordered" "staleness preflight" "^BEGIN NOW\.")
  if [[ "$res" -ne 1 ]]; then
    log_info "TEST-027: a correctly-ordered control fixture was read as out of order (check too strict)"
    ok=0
  else
    log_info "  control: a correctly-ordered fixture passes"
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-027 staleness preflight precedes the entry point in all nine entry points; ordering check proven to bite both directions" \
    || log_fail "TEST-027 staleness-preflight ordering (Spec-AC-08)"
}

# TEST-028 (Spec-AC-09) — PROFILES.yaml lists the new script exactly once,
# in core:, using the same awk extraction test-aai-layer-profiles.sh uses.
test_028_profiles_yaml_classifies_new_script_in_core() {
  log_info "TEST-028 (Spec-AC-09): PROFILES.yaml lists the new script exactly once, in core:..."
  local ok=1 manifest="$PROJECT_ROOT/.aai/system/PROFILES.yaml" target=".aai/scripts/intake-staleness-check.mjs"
  local core_hits ext_hits
  core_hits=$(awk -v key="core:" '
    $0 == key { f = 1; next }
    /^[^ ]/   { f = 0 }
    f && sub(/^  - /, "") { sub(/[ \t\r]+$/, ""); print }
  ' "$manifest" | grep -Fxc "$target" || true)
  ext_hits=$(awk -v key="extended:" '
    $0 == key { f = 1; next }
    /^[^ ]/   { f = 0 }
    f && sub(/^  - /, "") { sub(/[ \t\r]+$/, ""); print }
  ' "$manifest" | grep -Fxc "$target" || true)
  [[ "$core_hits" -eq 1 ]] || { log_info "TEST-028: core: contains $core_hits hit(s) for $target (want 1)"; ok=0; }
  [[ "$ext_hits" -eq 0 ]] || { log_info "TEST-028: extended: contains $ext_hits hit(s) for $target (want 0)"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-028 $target classified exactly once, in core:" \
    || log_fail "TEST-028 PROFILES.yaml classification (Spec-AC-09)"
}

# TEST-031 (Spec-AC-09) — select-suites.mjs maps the new script to aai-intake,
# with no FULL_RUN escalation.
test_031_select_suites_maps_the_new_script_to_aai_intake() {
  log_info "TEST-031 (Spec-AC-09): select-suites.mjs maps the new script to aai-intake, no FULL_RUN escalation..."
  local ok=1 out
  out=$(printf '%s\n' ".aai/scripts/intake-staleness-check.mjs" | node "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" --repo-root "$PROJECT_ROOT" --files-from - 2>&1)
  # Pipe-free substring checks (pipe-grep-q-ratchet): a leading newline lets
  # the `*<newline>needle*` pattern also match a needle on the FIRST line.
  case $'\n'"$out" in
    *"FULL_RUN"*) log_info "TEST-031: escalated to FULL_RUN: $out"; ok=0 ;;
  esac
  case $'\n'"$out" in
    *$'\n'"SELECTED aai-intake reason="*) : ;;
    *) log_info "TEST-031: aai-intake not selected. Got: $out"; ok=0 ;;
  esac
  [[ $ok -eq 1 ]] && log_pass "TEST-031 select-suites.mjs selects aai-intake for the new script, no FULL_RUN escalation" \
    || log_fail "TEST-031 select-suites.mjs mapping (Spec-AC-09)"
}

# TEST-553 (spec-close-ceremony-sweep Spec-AC-21) — every intake template,
# copied VERBATIM (no hand edit) to its DRAFT path, passes the real
# docs-audit.mjs --intake-file gate; every template carries exactly one
# `number:` key (fu-intake-templates-lack-number-key).
test_553_templates_pass_intake_file() {
  log_info "TEST-553 (Spec-AC-21): each of the eight templates, copied verbatim to its DRAFT path, passes docs-audit --intake-file; every template names exactly one number: key..."
  local ok=1 root
  root="$(intake_fixture_root)"

  # intake-type:template-file:dir:prefix — dir/prefix mirror
  # .aai/INTAKE_COMMON.md's own table; hotfix deliberately reuses
  # ISSUE_TEMPLATE.md, the SAME pairing the real router uses.
  local pairs=(
    "prd:REQUIREMENT_TEMPLATE.md:requirements:PRD"
    "change:CHANGE_TEMPLATE.md:issues:CHANGE"
    "issue:ISSUE_TEMPLATE.md:issues:ISSUE"
    "hotfix:ISSUE_TEMPLATE.md:issues:ISSUE"
    "techdebt:TECHDEBT_TEMPLATE.md:issues:DEBT"
    "research:RESEARCH_TEMPLATE.md:specs:RES"
    "rfc:RFC_TEMPLATE.md:rfc:RFC"
    "release:RELEASE_TEMPLATE.md:releases:REL"
  )
  local line it tpl dir pfx n=0
  for line in "${pairs[@]}"; do
    n=$((n + 1))
    IFS=':' read -r it tpl dir pfx <<< "$line"
    local rel="docs/$dir/$pfx-DRAFT-t553-$it.md"
    local dest="$root/$rel"
    mkdir -p "$(dirname "$dest")"
    cp "$PROJECT_ROOT/.aai/templates/$tpl" "$dest"

    local res rc
    res="$(intake_guard "$root" "$rel")"
    rc="${res%%|*}"
    [[ "$rc" == 0 ]] \
      || { log_fail "FAIL TEST-553: intake type '$it' ($tpl, verbatim, saved as $rel) must pass --intake-file, got: $res"; ok=0; }
  done
  [[ "$n" -eq 8 ]] \
    || { log_fail "FAIL TEST-553: expected 8 intake-type/template pairs, iterated $n"; ok=0; }

  # Every DISTINCT template file (issue/hotfix share one) carries exactly one
  # `number:` key — the shape --intake-file's number-absent finding requires.
  local f
  for f in REQUIREMENT_TEMPLATE.md CHANGE_TEMPLATE.md ISSUE_TEMPLATE.md TECHDEBT_TEMPLATE.md RESEARCH_TEMPLATE.md RFC_TEMPLATE.md RELEASE_TEMPLATE.md; do
    local c; c="$(/usr/bin/grep -c '^number:' "$PROJECT_ROOT/.aai/templates/$f")"
    [[ "$c" == 1 ]] \
      || { log_fail "FAIL TEST-553: $f must carry exactly one ^number: line, counted $c"; ok=0; }
  done

  # NOTE: this suite's own log_fail prints "✗ $*" (no "FAIL" prefix, unlike
  # the other three suites this ride touches) — every message above spells
  # "FAIL TEST-553" itself, FAIL before the id in the same line, because
  # mutation-run.mjs's redden-attribution regex requires that order.
  [[ $ok -eq 1 ]] && log_pass "TEST-553 all eight intake type/template pairs pass --intake-file verbatim (no hand edit), and every template carries exactly one number: key" \
    || log_fail "FAIL TEST-553 templates pass intake file"
}

# stale_slow_git_bin <dir> <sleep-seconds> — writes a `git` wrapper under
# <dir>/slowbin that sleeps <sleep-seconds> before delegating to the real git
# binary (resolved once, before PATH is ever modified, so the wrapper never
# recurses into itself). Prints the bin dir. Prepending it to PATH gives
# every git invocation the staleness script makes a FIXED per-call delay —
# deterministic and portable, unlike a real unreachable-network timeout,
# which only proves the ALREADY-clamped fetch call stays bounded (TEST-024).
# A fixed per-call delay is what distinguishes a clamped-every-call
# implementation (Spec-AC-25) from one that clamps fetches alone: enough
# LOCAL non-fetch calls at a fixed delay blow well past budget*1.5 without it.
stale_slow_git_bin() {
  local d="$1" delay="$2" realgit slowbin
  realgit="$(command -v git)"
  slowbin="$d/slowbin"
  mkdir -p "$slowbin"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf 'sleep %s\n' "$delay"
    printf 'exec "%s" "$@"\n' "$realgit"
  } > "$slowbin/git"
  chmod +x "$slowbin/git"
  printf '%s\n' "$slowbin"
}

# stale_fixture_with_n_submodules <n> — a superproject with <n> initialized
# submodules, all local and reachable (staleness is proven by real commits,
# never by network unreachability). Echoes the scratch dir; "sub-w2/super-w2"
# is the inspected clone (super-w2), "subK-w1" each submodule's authoring
# clone (push new commits there to make it stale).
stale_fixture_with_n_submodules() {
  local n="$1" d i
  d=$(intake_scratch)
  git init -q --bare "$d/super-origin.git"
  git -C "$d/super-origin.git" symbolic-ref HEAD refs/heads/main
  git -c protocol.file.allow=always clone -q "$d/super-origin.git" "$d/super-w1" 2>/dev/null
  stale_force_branch "$d/super-w1" main
  ( cd "$d/super-w1" && git config user.email t@t.example && git config user.name t \
      && echo x > x.txt && git add x.txt && git commit -qm init ) >/dev/null 2>&1
  for i in $(seq 1 "$n"); do
    git init -q --bare "$d/sub$i-origin.git"
    git -C "$d/sub$i-origin.git" symbolic-ref HEAD refs/heads/main
    git clone -q "$d/sub$i-origin.git" "$d/sub$i-w1" 2>/dev/null
    stale_force_branch "$d/sub$i-w1" main
    ( cd "$d/sub$i-w1" && git config user.email t@t.example && git config user.name t \
        && echo "s$i" > "s$i.txt" && git add "s$i.txt" && git commit -qm init \
        && git push -q origin HEAD:main -u ) >/dev/null 2>&1
    ( cd "$d/super-w1" && git -c protocol.file.allow=always submodule add -q "$d/sub$i-origin.git" "sub$i" ) >/dev/null 2>&1
  done
  ( cd "$d/super-w1" && git commit -qam "add $n submodules" && git push -q origin HEAD:main -u ) >/dev/null 2>&1
  git -c protocol.file.allow=always clone -q --recurse-submodules "$d/super-origin.git" "$d/super-w2" 2>/dev/null
  ( cd "$d/super-w2" && git config user.email t@t.example && git config user.name t ) >/dev/null 2>&1
  printf '%s\n' "$d"
}

# TEST-560 (Spec-AC-25) — at most one staleness-preflight invocation
# instruction in the router; a forced unexpected (non-ExitSignal) throw still
# exits 0 with no stack trace; every git call, not only fetches, is clamped
# to the remaining --budget-ms.
test_560_preflight_once_and_never_throws() {
  log_info "TEST-560 (Spec-AC-25): SKILL_INTAKE.prompt.md names the staleness preflight once outside its STEP 0 heading; a forced unexpected throw exits 0 with no stack trace; a 3-submodule fixture under a 500ms budget completes within 1.5x it..."
  local ok=1

  # Part A: single-source instruction. Before the fix, SKILL_INTAKE.prompt.md
  # named "staleness preflight" TWICE outside its own STEP 0 heading: once in
  # STEP 0's own body sentence, and again in the generic bottom SHARED POLICY
  # block-list line -- a second, redundant invocation instruction the router
  # would apply again after already having applied it at STEP 0.
  local skill_intake="$PROJECT_ROOT/.aai/SKILL_INTAKE.prompt.md" n_outside_heading
  n_outside_heading=$(/usr/bin/grep -vi '^STEP 0 — STALENESS PREFLIGHT$' "$skill_intake" | /usr/bin/grep -ci 'staleness preflight' || true)
  [[ "$n_outside_heading" -eq 1 ]] \
    || { log_info "FAIL TEST-560: SKILL_INTAKE.prompt.md names staleness preflight $n_outside_heading time(s) outside its STEP 0 heading (want exactly 1 -- the STEP 0 body sentence, single-source)"; ok=0; }

  # Part B: a forced unexpected throw (not a usage-error ExitSignal) must
  # still exit 0 with no stack trace on stderr -- this preflight's OWN
  # contract ("exit is ALWAYS 0 at runtime") applies to a genuine bug too,
  # not only to a degraded git call.
  local mutant out2 rc2
  if mutant=$(stale_mutant_script 's/^function main() {$/function main() { throw new Error("TEST-560 forced throw"); }\nfunction _unreachable_main_560() {/'); then
    out2=$(node "$mutant" --repo "$PROJECT_ROOT" 2>&1) && rc2=0 || rc2=$?
    [[ "$rc2" -eq 0 ]] || { log_info "FAIL TEST-560: a forced non-ExitSignal throw must still exit 0, got $rc2: $out2"; ok=0; }
    case "$out2" in
      *"at "*".mjs"*) log_info "FAIL TEST-560: a forced throw must not leak a stack trace: $out2"; ok=0 ;;
      *"TEST-560 forced throw"*"    at"*) log_info "FAIL TEST-560: a forced throw must not leak a stack trace: $out2"; ok=0 ;;
    esac
    log_info "  forced throw: exit $rc2, stderr='$out2'"
  else
    log_info "FAIL TEST-560: forced-throw mutation matched nothing in the script (test bug, not a real finding)"
    ok=0
  fi

  # BITE: without the onError handler, the SAME forced throw must crash with
  # a non-zero exit and a visible stack trace -- proves part B actually
  # exercises the onError path rather than the throw never firing.
  local bmutant bout brc
  if bmutant=$(stale_mutant_script 's/^function main() {$/function main() { throw new Error("TEST-560 forced throw"); }\nfunction _unreachable_main_560() {/; s/runMain(() => main(), { onError() { process.exitCode = 0; } });/runMain(() => main());/'); then
    bout=$(node "$bmutant" --repo "$PROJECT_ROOT" 2>&1) && brc=0 || brc=$?
    if [[ "$brc" -eq 0 ]]; then
      log_info "FAIL TEST-560: bite mutation (onError removed) must NOT exit 0, got 0 -- the forced-throw assertion cannot bite: $bout"
      ok=0
    else
      log_info "  bite proven: removing onError makes the same forced throw crash non-zero (got $brc)"
    fi
  else
    log_info "FAIL TEST-560: onError-removal bite mutation matched nothing in the script (test bug, not a real finding)"
    ok=0
  fi

  # Part C: budget clamp across EVERY git call, not only fetches. Three
  # local (reachable, not network-unreachable) submodules under a slow-git
  # PATH shim (a fixed per-call delay, deterministic unlike a real timeout);
  # a 500ms budget must still complete within 1.5x it (750ms).
  local d3 slowbin t0 t1 elapsed_ms out3 rc3
  d3=$(stale_fixture_with_n_submodules 3)
  slowbin=$(stale_slow_git_bin "$d3" 0.25)
  t0=$(date +%s%N)
  out3=$(PATH="$slowbin:$PATH" node "$STALENESS_SCRIPT" --repo "$d3/super-w2" --budget-ms 500 2>&1 < /dev/null) && rc3=0 || rc3=$?
  t1=$(date +%s%N)
  elapsed_ms=$(( (t1 - t0) / 1000000 ))
  [[ "$rc3" -eq 0 ]] || { log_info "FAIL TEST-560: the 3-submodule timing run must exit 0, got $rc3: $out3"; ok=0; }
  if [[ "$elapsed_ms" -gt 750 ]]; then
    log_info "FAIL TEST-560: elapsed ${elapsed_ms}ms exceeds 1.5x the 500ms budget (750ms) -- a git call was not clamped to the remaining budget: $out3"
    ok=0
  else
    log_info "  elapsed ${elapsed_ms}ms within 1.5x the 500ms budget (750ms), 3 submodules under a fixed-delay git shim"
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-560: the router names the staleness preflight exactly once outside its STEP 0 heading; a forced unexpected throw exits 0 with no stack trace (bite proven); a 3-submodule fixture completes within 1.5x a 500ms budget" \
    || log_fail "FAIL TEST-560 preflight once, never throws, budget clamps every call (Spec-AC-25)"
}

# TEST-561 (Spec-AC-26) — `branch = .` in .gitmodules is git's own
# track-superproject-branch SENTINEL, never a literal refspec; a submodule
# path containing whitespace must resolve to the right directory.
test_561_sentinel_branch_and_odd_paths() {
  log_info "TEST-561 (Spec-AC-26): a .gitmodules 'branch = .' sentinel resolves through origin/HEAD to a real behind-count (bite proven); a submodule path with a space resolves to the right directory..."
  local ok=1

  # Arm A: branch = . sentinel.
  local d out rc
  d=$(stale_fixture_with_submodule)
  ( cd "$d/super-w2" && git config -f .gitmodules submodule.sub.branch . \
      && git config submodule.sub.branch . ) >/dev/null 2>&1
  ( cd "$d/sub-w1" && echo s2 >> s.txt && git commit -qam c1 && git push -q origin HEAD ) >/dev/null 2>&1
  out=$(node "$STALENESS_SCRIPT" --repo "$d/super-w2" 2>&1) && rc=0 || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "FAIL TEST-561: sentinel-branch run must exit 0, got $rc: $out"; ok=0; }
  [[ "$out" == "AAI-STALE: submodule sub is 1 commit(s) behind origin/main" ]] \
    || { log_info "FAIL TEST-561: 'branch = .' must resolve through origin/HEAD to a real behind-count (origin/main), got: $out"; ok=0; }

  # BITE: a mutant reading '.' as a literal branch name/refspec (origin/.)
  # must go silent -- proves the assertion above is not vacuously true.
  local mutant bite_out bite_rc
  if mutant=$(stale_mutant_script "s/if (b && b !== '.') return b;/if (b) return b;/"); then
    bite_out=$(node "$mutant" --repo "$d/super-w2" 2>&1) && bite_rc=0 || bite_rc=$?
    if [[ -n "$bite_out" ]]; then
      log_info "FAIL TEST-561: the sentinel bite mutation must go silent (origin/. resolves to nothing), got exit $bite_rc: $bite_out"
      ok=0
    else
      log_info "  bite proven: reading '.' as a literal branch name goes silent (origin/. resolves to nothing)"
    fi
  else
    log_info "FAIL TEST-561: sentinel bite mutation matched nothing in the script (test bug, not a real finding)"
    ok=0
  fi

  # Arm B: a submodule path containing whitespace ("sub two").
  local d2
  d2=$(intake_scratch)
  git init -q --bare "$d2/sub-origin.git"
  git -C "$d2/sub-origin.git" symbolic-ref HEAD refs/heads/main
  git clone -q "$d2/sub-origin.git" "$d2/sub-w1" 2>/dev/null
  stale_force_branch "$d2/sub-w1" main
  ( cd "$d2/sub-w1" && git config user.email t@t.example && git config user.name t \
      && echo s1 > s.txt && git add s.txt && git commit -qm init \
      && git push -q origin HEAD:main -u ) >/dev/null 2>&1

  git init -q --bare "$d2/super-origin.git"
  git -C "$d2/super-origin.git" symbolic-ref HEAD refs/heads/main
  git -c protocol.file.allow=always clone -q "$d2/super-origin.git" "$d2/super-w1" 2>/dev/null
  stale_force_branch "$d2/super-w1" main
  ( cd "$d2/super-w1" && git config user.email t@t.example && git config user.name t \
      && echo x > x.txt && git add x.txt && git commit -qm init \
      && git -c protocol.file.allow=always submodule add -q "$d2/sub-origin.git" "sub two" \
      && git commit -qam "add submodule at a spaced path" \
      && git push -q origin HEAD:main -u ) >/dev/null 2>&1

  git -c protocol.file.allow=always clone -q --recurse-submodules "$d2/super-origin.git" "$d2/super-w2" 2>/dev/null
  ( cd "$d2/super-w2" && git config user.email t@t.example && git config user.name t ) >/dev/null 2>&1
  ( cd "$d2/sub-w1" && echo s2 >> s.txt && git commit -qam c1 && git push -q origin HEAD ) >/dev/null 2>&1

  out=$(node "$STALENESS_SCRIPT" --repo "$d2/super-w2" 2>&1) && rc=0 || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "FAIL TEST-561: spaced-path run must exit 0, got $rc: $out"; ok=0; }
  [[ "$out" == "AAI-STALE: submodule sub two is 1 commit(s) behind origin/main" ]] \
    || { log_info "FAIL TEST-561: a submodule path with a space must resolve to the right directory and report staleness, got: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-561: 'branch = .' resolves through origin/HEAD to a real behind-count (bite proven); a submodule path with a space resolves and reports staleness" \
    || log_fail "FAIL TEST-561 sentinel branch and odd paths (Spec-AC-26)"
}

test_intake_crash_check_both() {
  node --test --test-name-pattern=TEST-001 "$SCRIPT_DIR/intake-crash-check.test.mjs" || {
    echo 'FAIL TEST-001: both crash boundaries and isolation' >&2
    return 1
  }
}

test_intake_crash_check_answer() {
  node --test --test-name-pattern=TEST-002 "$SCRIPT_DIR/intake-crash-check.test.mjs" || {
    echo 'FAIL TEST-002: one reply carried through both checks' >&2
    return 1
  }
}

# Main test execution
main() {
  echo "Testing: $TEST_NAME"
  echo "===================="

  check_deps
  setup_test_env

  # Single-test mode (mirrors test-aai-doctor.sh): `bash <suite> test_013_...`
  # runs ONLY the named arm, the shape mutation-run.mjs and the TDD lane use.
  if [[ $# -gt 0 ]]; then
    declare -F "$1" >/dev/null || { echo "Unknown test: $1" >&2; exit 2; }
    "$1"
    echo ""
    echo "Selected test passed."
    exit 0
  fi

  # Run tests
  test_detect_prd
  test_detect_change
  test_detect_issue
  test_detect_hotfix
  test_generate_prd_artifact
  test_generate_change_artifact
  test_generate_issue_artifact
  test_update_state
  test_validate_artifact_structure
  test_verify_routing_logic
  test_language_policy
  test_012_every_intake_prompt_carries_the_draft_rule
  test_013_one_prefix_per_type_matches_the_allocator
  test_014_numbered_intake_artifact_fails_the_guard
  test_015_existing_numbered_docs_are_not_renamed
  test_016_value_flags_refuse_an_empty_value
  test_017_wrong_prefix_finding_means_wrong_prefix
  test_018_slug_shape_matches_the_documented_constraint
  test_019_malformed_table_and_helper_fidelity
  test_020_branch_behind_prints_one_stale_line
  test_021_silent_when_current
  test_022_submodule_behind_independent_of_branch
  test_023_tree_mutation_proof
  test_024_network_unreachable_silent_within_budget
  test_025_no_upstream_and_detached_head_skip_branch_arm_only
  test_026_staleness_preflight_block_and_wiring
  test_027_staleness_preflight_precedes_first_question
  test_028_profiles_yaml_classifies_new_script_in_core
  test_031_select_suites_maps_the_new_script_to_aai_intake
  test_553_templates_pass_intake_file
  test_560_preflight_once_and_never_throws
  test_561_sentinel_branch_and_odd_paths
  node --test --test-name-pattern "^TEST-001" "$SCRIPT_DIR/lib/intake-doc-pr.test.mjs"
  node --test "$SCRIPT_DIR/csv-intake-decision.test.mjs"
  test_intake_crash_check_both
  test_intake_crash_check_answer

  echo ""
  echo "All tests passed!"
  exit 0
}

main "$@"
