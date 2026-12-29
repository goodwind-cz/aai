#!/usr/bin/env bash
#
# Test: aai-overview — token economics overview v2
# (docs/specs/SPEC-0089-spec-token-economics-end-to-end.md, TEST-005..007)
# and the dev-progress-hub "In flight now" section
# (docs/specs/SPEC-0093-spec-dev-progress-hub.md, TEST-001..006).
#
# Verifies .aai/scripts/generate-overview.mjs:
#   - TEST-005 (Spec-AC-04): overview-data.json per-item token total equals
#     the sum of valid usage_total_tokens=<N> markers across that item's
#     METRICS.jsonl runs (via the shared lib/usage-note.mjs); the counts row
#     exposes the grand total of recorded tokens across delivered items.
#   - TEST-006 (Spec-AC-04, SEAM 2): the overview per-item token sum equals
#     metrics-report.mjs's per-item sum on the SAME METRICS.jsonl fixture —
#     one fixture crossing both consumers, not two mocked unit tests.
#   - TEST-007 (Spec-AC-05): Delivered grouping — a delivered item whose ref
#     is named in a release doc's frontmatter links.members list renders
#     under that release heading; an item named by no release falls back to
#     a close-month group derived from its close date.
#   - TEST-001/002 (dev-progress-hub Spec-AC-01): fixture STATE.yaml + 6 loop
#     ticks render an "In flight now" section with focus/phase/strategy/
#     worktree/validation/review chips, and exactly the last 5 ticks newest
#     first.
#   - TEST-003 (dev-progress-hub Spec-AC-02): STATE absent, ticks absent, and
#     ticks present-but-empty all omit the section entirely and exit 0.
#   - TEST-004 (dev-progress-hub Spec-AC-03): a malformed JSONL tick line
#     never shifts or shrinks the rendered 5-tick window.
#   - TEST-005 dph (dev-progress-hub Spec-AC-04, SEAM): overview-data.json's
#     in_flight block matches the SAME run's rendered HTML — one model field,
#     two renderers, no drift possible between them.
#
# ALL fixtures are scratch temp-dir repos (generate-overview.mjs/metrics-
# report.mjs always run with cwd = the fixture dir via --output/--metrics
# flags or a subshell cd) — the real docs/ tree is NEVER touched.
# bash 3.2 compatible (no ${var^^}, no declare -A).
#
# Usage:
#   bash tests/skills/test-aai-overview.sh            # run all tests
#   bash tests/skills/test-aai-overview.sh test_005_per_item_tokens_and_grand_total
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

TEST_NAME="aai-overview"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
OVERVIEW="$PROJECT_ROOT/.aai/scripts/generate-overview.mjs"
REPORT="$PROJECT_ROOT/.aai/scripts/metrics-report.mjs"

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
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  [[ -f "$OVERVIEW" ]] || log_fail "generate-overview.mjs not found: $OVERVIEW"
  [[ -f "$REPORT" ]] || log_fail "metrics-report.mjs not found: $REPORT"
  log_pass "Dependencies checked"
}

setup_fixture() {
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-overview-test.XXXXXX")"
}

# --- fixture builders ---------------------------------------------------------

# mk_repo <name> -> echoes fixture repo dir with the docs/ scan layout
# generate-overview.mjs reads (missing dirs are tolerated by the generator).
mk_repo() {
  local d="$TEST_DIR/$1"
  rm -rf "$d"
  mkdir -p "$d/docs/issues" "$d/docs/specs" "$d/docs/releases" "$d/docs/ai/reports" "$d/docs/ai/reviews"
  : > "$d/docs/ai/EVENTS.jsonl"
  printf '%s' "$d"
}

# mk_git_repo <name> -> same layout as mk_repo, but a REAL, git-initialized
# repository (close-ceremony-sweep Spec-AC-22/23, TEST-555/556): the
# tracked-vs-untracked and tracked-STATE fixtures need an actual git index to
# distinguish, which a plain mktemp directory has no way to express.
mk_git_repo() {
  local d; d="$(mk_repo "$1")"
  (
    cd "$d" \
      && git init -q \
      && git config user.email test@example.com \
      && git config user.name "AAI Test" \
      && git commit -q --allow-empty -m init
  ) >/dev/null 2>&1
  printf '%s' "$d"
}

write_change_doc() {  # $1 path $2 id $3 status
  cat > "$1" <<EOF
---
id: $2
type: change
status: $3
links:
  pr: []
  commits: []
---

# Change — Fixture $2

## Summary
- fixture doc for overview tests.
EOF
}

# write_release_doc <path> <id> <member1> [member2...] — an additive
# frontmatter links.members block list; call with no members for the
# close-month-fallback fixture (REL-0001-shaped: carries none).
write_release_doc() {
  local path="$1" id="$2"
  shift 2
  {
    echo "---"
    echo "id: $id"
    echo "type: release"
    echo "status: done"
    echo "links:"
    echo "  pr: []"
    echo "  commits: []"
    if [[ $# -gt 0 ]]; then
      echo "  members:"
      local m
      for m in "$@"; do
        echo "    - $m"
      done
    fi
    echo "---"
    echo ""
    echo "# Release $id"
  } > "$path"
}

write_closed_event() {  # $1 events file $2 ref $3 ts
  printf '{"v":1,"ts":"%s","actor":"test","event":"work_item_closed","ref":"%s","payload":{}}\n' "$3" "$2" >> "$1"
}

write_pricing() {
  cat > "$1" <<'YAML'
schema_version: 2
lookup_rules:
  order:
    - strip-bracket-suffix
    - model-aliases
    - exact-match
    - longest-prefix
    - unknown-fallback
model_aliases: {}
models:
  unknown:
    input_usd_per_m: null
    output_usd_per_m: null
YAML
}

# write_state_yaml <path> <ref> <focus-type> <phase> <strategy> <worktree-rec>
#   <worktree-decision> <validation-status> <review-status>
# — minimal fixture matching the REAL docs/ai/STATE.yaml shape generate-
# overview.mjs's readState()/findActiveWorkItem() line-discipline parser
# reads: current_focus + a matching active_work_items[] entry (for phase),
# implementation_strategy, worktree, code_review, last_validation, human_input.
write_state_yaml() {
  local p="$1" ref="$2" ftype="$3" phase="$4" strategy="$5" wrec="$6" wdec="$7" vstatus="$8" rstatus="$9"
  cat > "$p" <<EOF
project_status: active
current_focus:
  type: $ftype
  ref_id: $ref
  primary_path: docs/issues/fixture.md
  spec_path: null
active_work_items:
  - ref_id: $ref
    status: in_progress
    phase: $phase
implementation_strategy:
  selected: $strategy
  source: docs/specs/fixture.md
  rationale: fixture
worktree:
  recommendation: $wrec
  user_decision: $wdec
  ref_id: ${10:-$ref}
  base_ref: main
  branch: null
  path: null
  inline_review_scope: fixture
code_review:
  required: true
  status: $rstatus
  scope: fixture
  base_ref: null
  head_ref: null
  pr: null
  report_paths: []
  notes: fixture
last_validation:
  status: $vstatus
  run_at_utc: 2026-07-27T00:00:00Z
  ref_id: $ref
  evidence_paths: []
  notes: fixture
human_input:
  required: false
  question: null
EOF
}

# write_tick <ticks-file> <tick-num> <role> <scope> <duration_seconds> <harness>
# — appends one well-formed LOOP_TICKS.jsonl row (real-shape fields).
write_tick() {
  printf '{"type":"tick","tick":%s,"role":"%s","scope":"%s","started_utc":"2026-07-27T00:00:00Z","ended_utc":"2026-07-27T00:00:30Z","duration_seconds":%s,"exit_code":0,"harness_version":"%s"}\n' \
    "$2" "$3" "$4" "$5" "$6" >> "$1"
}

# run_overview <dir> -> writes overview-data.json + overview.html into <dir>,
# combined output in $OUT, exit code in $EC.
OUT=""
EC=0
run_overview() {
  local d="$1"
  OUT="$d/overview-run.log"
  EC=0
  (cd "$d" && node "$OVERVIEW" --output "$d/docs/ai/overview.html" > "$OUT" 2>&1) || EC=$?
}

data_json() { cat "$1/docs/ai/overview-data.json"; }

node_get() {  # node_get <json-file> <js-expr-using-m> — prints result
  node -e '
    const fs = require("fs");
    const m = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    const expr = process.argv[2];
    // eslint-disable-next-line no-eval
    process.stdout.write(String(eval(expr)));
  ' "$1" "$2"
}

# --- TEST-005 (Spec-AC-04): per-item tokens + grand total ---------------------

test_005_per_item_tokens_and_grand_total() {
  log_info "Test: overview per-item token total equals METRICS marker sums; counts grand total equals the sum across delivered items (token-economics TEST-005)..."
  local d
  d="$(mk_repo t005)"
  write_change_doc "$d/docs/issues/CHANGE-0001-t005a.md" "CHG-T005A" "done"
  write_change_doc "$d/docs/issues/CHANGE-0002-t005b.md" "CHG-T005B" "done"
  write_closed_event "$d/docs/ai/EVENTS.jsonl" "CHG-T005A" "2026-07-10T12:00:00Z"
  write_closed_event "$d/docs/ai/EVENTS.jsonl" "CHG-T005B" "2026-07-10T13:00:00Z"
  cat > "$d/docs/ai/METRICS.jsonl" <<'JSONL'
{"date_utc":"2026-07-10","ref_id":"CHG-T005A","title":"Alpha","human_time_minutes":{"intake":0,"reviews":0},"agent_runs":[{"role":"Implementation","model_id":"m","tokens_in":null,"tokens_out":null,"cost_usd":null,"note":"usage_total_tokens=1500 (harness total)"},{"role":"Validation","model_id":"m","tokens_in":null,"tokens_out":null,"cost_usd":null,"note":"usage_total_tokens=500x (malformed, ignored)"}],"totals":{"human_time_minutes":0,"agent_duration_seconds":0,"total_cost_usd":null},"verdict":"PASS"}
{"date_utc":"2026-07-10","ref_id":"CHG-T005B","title":"Beta","human_time_minutes":{"intake":0,"reviews":0},"agent_runs":[{"role":"Implementation","model_id":"m","tokens_in":null,"tokens_out":null,"cost_usd":null,"note":"usage_total_tokens=2500 (harness total)"}],"totals":{"human_time_minutes":0,"agent_duration_seconds":0,"total_cost_usd":null},"verdict":"PASS"}
JSONL
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "overview must exit 0: $(cat "$OUT")"
  local dj="$d/docs/ai/overview-data.json"
  [[ -f "$dj" ]] || log_fail "overview-data.json was not written"
  local a b total
  a="$(node_get "$dj" 'm.delivered.find(x=>x.ref==="CHG-T005A").token_total')"
  b="$(node_get "$dj" 'm.delivered.find(x=>x.ref==="CHG-T005B").token_total')"
  total="$(node_get "$dj" 'm.counts.tokens_total')"
  [[ "$a" == "1500" ]] || log_fail "CHG-T005A token_total must be 1500 (malformed marker ignored), got $a"
  [[ "$b" == "2500" ]] || log_fail "CHG-T005B token_total must be 2500, got $b"
  [[ "$total" == "4000" ]] || log_fail "counts.tokens_total must be the grand total 4000, got $total"
  log_pass "Per-item token totals equal METRICS marker sums; counts grand total is their sum (token-economics TEST-005)"
}

test_005b_no_marker_item_is_null() {
  log_info "Test: a delivered item with no METRICS entry/marker gets token_total null, not zero or n/a-as-string (token-economics TEST-005)..."
  local d
  d="$(mk_repo t005b)"
  write_change_doc "$d/docs/issues/CHANGE-0001-t005c.md" "CHG-T005C" "done"
  write_closed_event "$d/docs/ai/EVENTS.jsonl" "CHG-T005C" "2026-07-10T12:00:00Z"
  : > "$d/docs/ai/METRICS.jsonl"
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "overview must exit 0: $(cat "$OUT")"
  local v
  v="$(node_get "$d/docs/ai/overview-data.json" 'm.delivered.find(x=>x.ref==="CHG-T005C").token_total')"
  [[ "$v" == "null" ]] || log_fail "an item with no recorded marker must have token_total null, got $v"
  log_pass "Item with no METRICS marker gets token_total null (token-economics TEST-005)"
}

# --- TEST-006 (Spec-AC-04, SEAM 2): overview <-> report agreement -------------

test_006_seam_overview_report_agreement() {
  log_info "Test: SEAM — overview per-item token sum equals metrics-report's per-item sum on the SAME METRICS fixture (token-economics TEST-006)..."
  local d
  d="$(mk_repo t006)"
  write_change_doc "$d/docs/issues/CHANGE-0001-t006.md" "CHG-T006" "done"
  write_closed_event "$d/docs/ai/EVENTS.jsonl" "CHG-T006" "2026-07-11T12:00:00Z"
  cat > "$d/docs/ai/METRICS.jsonl" <<'JSONL'
{"date_utc":"2026-07-11","ref_id":"CHG-T006","title":"Seam item","human_time_minutes":{"intake":0,"reviews":0},"agent_runs":[{"role":"Implementation","model_id":"m","tokens_in":null,"tokens_out":null,"cost_usd":null,"note":"usage_total_tokens=777 (a)"},{"role":"Validation","model_id":"m","tokens_in":null,"tokens_out":null,"cost_usd":null,"note":"usage_total_tokens=223 (b)"}],"totals":{"human_time_minutes":0,"agent_duration_seconds":0,"total_cost_usd":null},"verdict":"PASS"}
JSONL
  write_pricing "$d/PRICING.yaml"

  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "overview must exit 0: $(cat "$OUT")"
  local overview_total
  overview_total="$(node_get "$d/docs/ai/overview-data.json" 'm.delivered.find(x=>x.ref==="CHG-T006").token_total')"

  local rep_out="$d/report.md"
  (cd "$PROJECT_ROOT" && node "$REPORT" --metrics "$d/docs/ai/METRICS.jsonl" --pricing "$d/PRICING.yaml") > "$rep_out" \
    || log_fail "report must exit 0: $(cat "$rep_out")"
  local report_total
  # telemetry-fields-not-prose Spec-AC-12: a "cost basis" column was inserted
  # before the undecomposed-tokens column, shifting it from field 7 to 8.
  report_total="$(grep -E '^\| CHG-T006 \|' "$rep_out" | awk -F'|' '{gsub(/ /,"",$8); print $8}')"

  [[ "$overview_total" == "1000" ]] || log_fail "overview token_total must be 777+223=1000, got $overview_total"
  [[ "$report_total" == "1000" ]] || log_fail "report undecomposed-token column must be 1000, got $report_total"
  [[ "$overview_total" == "$report_total" ]] \
    || log_fail "SEAM violated: overview total ($overview_total) != report total ($report_total) on the same fixture"
  log_pass "Seam: overview per-item token sum (1000) equals metrics-report's per-item sum on the same fixture (token-economics TEST-006)"
}

# --- TEST-007 (Spec-AC-05): Delivered grouping --------------------------------

test_007_release_grouping_and_close_month_fallback() {
  log_info "Test: an item named in a release's links.members renders under that release; an unnamed item falls back to a close-month group (token-economics TEST-007)..."
  local d
  d="$(mk_repo t007)"
  write_change_doc "$d/docs/issues/CHANGE-0001-t007a.md" "CHG-T007A" "done"
  write_change_doc "$d/docs/issues/CHANGE-0002-t007b.md" "CHG-T007B" "done"
  write_change_doc "$d/docs/issues/CHANGE-0003-t007c.md" "CHG-T007C" "done"
  write_release_doc "$d/docs/releases/REL-T007-release.md" "REL-T007" "CHG-T007A"
  write_closed_event "$d/docs/ai/EVENTS.jsonl" "CHG-T007A" "2026-05-01T12:00:00Z"
  write_closed_event "$d/docs/ai/EVENTS.jsonl" "CHG-T007B" "2026-05-15T12:00:00Z"
  write_closed_event "$d/docs/ai/EVENTS.jsonl" "CHG-T007C" "2026-06-01T12:00:00Z"
  : > "$d/docs/ai/METRICS.jsonl"
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "overview must exit 0: $(cat "$OUT")"
  local dj="$d/docs/ai/overview-data.json"

  local a_group b_group c_group
  a_group="$(node_get "$dj" '(m.delivered_groups.find(g=>g.items.some(i=>i.ref==="CHG-T007A"))||{}).kind')"
  b_group="$(node_get "$dj" '(m.delivered_groups.find(g=>g.items.some(i=>i.ref==="CHG-T007B"))||{}).kind')"
  c_group="$(node_get "$dj" '(m.delivered_groups.find(g=>g.items.some(i=>i.ref==="CHG-T007C"))||{}).kind')"
  [[ "$a_group" == "release" ]] || log_fail "CHG-T007A is a release member — must group under kind=release, got $a_group"
  [[ "$b_group" == "month" ]] || log_fail "CHG-T007B is unnamed by any release — must fall back to kind=month, got $b_group"
  [[ "$c_group" == "month" ]] || log_fail "CHG-T007C is unnamed by any release — must fall back to kind=month, got $c_group"

  local b_label c_label
  b_label="$(node_get "$dj" '(m.delivered_groups.find(g=>g.items.some(i=>i.ref==="CHG-T007B"))||{}).label')"
  c_label="$(node_get "$dj" '(m.delivered_groups.find(g=>g.items.some(i=>i.ref==="CHG-T007C"))||{}).label')"
  [[ "$b_label" == "2026-05" ]] || log_fail "CHG-T007B close-month label must derive from its close date (2026-05), got $b_label"
  [[ "$c_label" == "2026-06" ]] || log_fail "CHG-T007C close-month label must derive from its close date (2026-06), got $c_label"

  grep -qF "REL-T007" "$d/docs/ai/overview.html" \
    || log_fail "rendered overview.html must show the release heading for the grouped item"
  grep -qF "2026-05" "$d/docs/ai/overview.html" \
    || log_fail "rendered overview.html must show the close-month fallback heading"

  log_pass "Delivered grouping: release-member item groups under its release; unnamed items fall back to close-month groups (token-economics TEST-007)"
}

# --- TEST-008 (PR #376 Copilot finding): project name from the MAIN worktree -

# A ride run in a linked worktree (e.g. aai-feat-<slug>) must still report
# the MAIN checkout's directory name, not the worktree's own basename (the
# same regression already shipped and got reverted in PR #326/#337). Builds
# a REAL git repo + a REAL linked worktree, both throwaway fixtures under
# TEST_DIR (a mktemp dir — never inside this repo), and runs the generator
# from the linked worktree.
test_008_project_name_from_main_worktree() {
  log_info "Test: project name derives from the MAIN worktree's directory even when generate-overview.mjs runs inside a linked worktree (PR #376 Copilot finding)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local main_repo="$TEST_DIR/proj-mainroot-t008"
  rm -rf "$main_repo"
  mkdir -p "$main_repo"
  (
    cd "$main_repo" \
      && git init -q \
      && git config user.email test@example.com \
      && git config user.name "Test" \
      && git commit -q --allow-empty -m init
  ) >/dev/null 2>&1 || log_fail "TEST-008: could not init the main fixture repo"
  mkdir -p "$main_repo/docs/issues" "$main_repo/docs/specs" "$main_repo/docs/releases" \
    "$main_repo/docs/ai/reports" "$main_repo/docs/ai/reviews"
  : > "$main_repo/docs/ai/EVENTS.jsonl"

  local wt="$TEST_DIR/some-other-worktree-name-t008"
  rm -rf "$wt"
  (cd "$main_repo" && git worktree add -q -b t008-branch "$wt") >/dev/null 2>&1 \
    || log_fail "TEST-008: could not add the linked worktree fixture"
  mkdir -p "$wt/docs/issues" "$wt/docs/specs" "$wt/docs/releases" "$wt/docs/ai/reports" "$wt/docs/ai/reviews"
  : > "$wt/docs/ai/EVENTS.jsonl"

  run_overview "$wt"
  [[ "$EC" == 0 ]] || log_fail "TEST-008: overview must exit 0 from a linked worktree: $(cat "$OUT")"
  local pj
  pj="$(node_get "$wt/docs/ai/overview-data.json" 'm.project')"
  [[ "$pj" == "proj-mainroot-t008" ]] \
    || log_fail "TEST-008: project must be the MAIN worktree's basename (proj-mainroot-t008), got '$pj' — a linked worktree's own directory name must never leak into the field"

  log_pass "project name derives from the main worktree's directory, not a linked worktree's cwd (TEST-008)"
}

# PR #403 Codex P2: a checkout whose directory is not the repo name (Cloud
# Agent `/workspace`) must still publish origin's last path segment.
test_009_project_name_from_origin_remote() {
  log_info "Test: project name prefers origin remote basename over checkout directory (PR #403 Codex P2)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d="$TEST_DIR/workspace-not-the-repo-t009"
  rm -rf "$d"
  mkdir -p "$d/docs/issues" "$d/docs/specs" "$d/docs/releases" "$d/docs/ai/reports" "$d/docs/ai/reviews"
  : > "$d/docs/ai/EVENTS.jsonl"
  (
    cd "$d" \
      && git init -q \
      && git config user.email test@example.com \
      && git config user.name "Test" \
      && git commit -q --allow-empty -m init \
      && git remote add origin "https://github.com/goodwind-cz/aai.git"
  ) >/dev/null 2>&1 || log_fail "TEST-009: could not init the origin-remote fixture"
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-009: overview must exit 0: $(cat "$OUT")"
  local pj
  pj="$(node_get "$d/docs/ai/overview-data.json" 'm.project')"
  [[ "$pj" == "aai" ]] \
    || log_fail "TEST-009: project must be origin's last path segment (aai), not the checkout basename, got '$pj'"
  grep -q '<title>aai — Project Overview</title>' "$d/docs/ai/overview.html" \
    || log_fail "TEST-009: HTML title must use aai, not the checkout directory name"
  log_pass "project name prefers origin remote basename over checkout directory (TEST-009)"
}

# --- TEST-001/002 (Spec-AC-01): In-flight section render + newest-first order ---

test_dph01_in_flight_renders_focus_and_chips() {
  log_info "Test: fixture STATE + ticks render the In-flight section with focus/phase/strategy/worktree/validation/review chips (dev-progress-hub TEST-001)..."
  local d
  d="$(mk_repo dph01)"
  write_state_yaml "$d/docs/ai/STATE.yaml" "FIX-DPH1" "intake_change" "implementation" "tdd" "recommended" "inline" "pass" "not_run"
  local i
  for i in 1 2 3 4 5 6; do
    write_tick "$d/docs/ai/LOOP_TICKS.jsonl" "$i" "Role$i" "scope-$i" "$((i * 10))" "h$i.0"
  done
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "overview must exit 0: $(cat "$OUT")"
  local html="$d/docs/ai/overview.html"
  grep -qF "In flight now" "$html" || log_fail "missing 'In flight now' section heading"
  # Localize chip assertions to the In-flight section only (PR #167 review):
  # tokens like "pass"/"inline" appear elsewhere in overview.html.
  local section
  section="$(awk '/In flight now/,/<\/section>/' "$html")"
  grep -qF "FIX-DPH1" "$html" || log_fail "missing focus ref"
  assert_payload_contains "$section" "implementation" "missing focus phase chip"
  grep -qF "tdd" "$html" || log_fail "missing strategy chip"
  grep -qF "recommended" "$html" || log_fail "missing worktree recommendation chip"
  assert_payload_contains "$section" "inline" "missing worktree user-decision chip"
  assert_payload_contains "$section" "pass" "missing validation-status chip"
  grep -qF "not_run" "$html" || log_fail "missing review-status chip"
  log_pass "In-flight section renders focus/phase/strategy/worktree/validation/review (dev-progress-hub TEST-001)"
}

test_dph02_last_five_ticks_newest_first() {
  log_info "Test: exactly the last 5 ticks render, newest first; the oldest (tick 1) is excluded (dev-progress-hub TEST-002)..."
  local d
  d="$(mk_repo dph02)"
  write_state_yaml "$d/docs/ai/STATE.yaml" "FIX-DPH2" "intake_change" "validation" "loop" "optional" "waived" "fail" "pass"
  local i
  for i in 1 2 3 4 5 6; do
    write_tick "$d/docs/ai/LOOP_TICKS.jsonl" "$i" "Role$i" "scope-$i" "$((i * 10))" "h$i.0"
  done
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "overview must exit 0: $(cat "$OUT")"
  local dj="$d/docs/ai/overview-data.json"
  local count order has_one
  count="$(node_get "$dj" 'm.in_flight?.ticks?.length')"
  [[ "$count" == "5" ]] || log_fail "expected exactly 5 ticks in in_flight.ticks, got $count"
  order="$(node_get "$dj" 'm.in_flight?.ticks?.map(t=>t.tick)?.join(",")')"
  [[ "$order" == "6,5,4,3,2" ]] || log_fail "expected newest-first order 6,5,4,3,2, got $order"
  has_one="$(node_get "$dj" 'm.in_flight?.ticks?.some(t=>t.tick===1)')"
  [[ "$has_one" == "false" ]] || log_fail "tick 1 (the 6th-oldest) must not appear in the last-5 window"
  node -e '
    const fs = require("fs");
    const html = fs.readFileSync(process.argv[1], "utf8");
    const order = ["scope-6", "scope-5", "scope-4", "scope-3", "scope-2"];
    let last = -1;
    for (const s of order) {
      const idx = html.indexOf(s);
      if (idx === -1) { console.error("missing " + s + " in rendered HTML"); process.exit(1); }
      if (idx < last) { console.error("out of order at " + s); process.exit(1); }
      last = idx;
    }
  ' "$d/docs/ai/overview.html" || log_fail "rendered ticks must appear newest-first in the HTML table"
  log_pass "Last 5 ticks render newest first; the 6th-oldest tick is excluded (dev-progress-hub TEST-002)"
}

# --- TEST-003 (Spec-AC-02): graceful omission -------------------------------

test_dph03_graceful_omission() {
  log_info "Test: STATE absent, ticks absent, and ticks present-but-empty all omit the section entirely and exit 0 (dev-progress-hub TEST-003)..."
  local dA dB dC inflight

  dA="$(mk_repo dph03a)"
  write_tick "$dA/docs/ai/LOOP_TICKS.jsonl" 1 "Role1" "scope-1" 10 "h1.0"
  run_overview "$dA"
  [[ "$EC" == 0 ]] || log_fail "STATE-absent case must exit 0: $(cat "$OUT")"
  grep -qF "In flight now" "$dA/docs/ai/overview.html" && log_fail "STATE-absent case must omit the In-flight section"
  inflight="$(node_get "$dA/docs/ai/overview-data.json" 'm.in_flight')"
  [[ "$inflight" == "null" ]] || log_fail "STATE-absent case must have in_flight null, got $inflight"

  dB="$(mk_repo dph03b)"
  write_state_yaml "$dB/docs/ai/STATE.yaml" "FIX-DPH3B" "intake_change" "implementation" "tdd" "recommended" "inline" "pass" "not_run"
  run_overview "$dB"
  [[ "$EC" == 0 ]] || log_fail "ticks-absent case must exit 0: $(cat "$OUT")"
  grep -qF "In flight now" "$dB/docs/ai/overview.html" && log_fail "ticks-absent case must omit the In-flight section"
  inflight="$(node_get "$dB/docs/ai/overview-data.json" 'm.in_flight')"
  [[ "$inflight" == "null" ]] || log_fail "ticks-absent case must have in_flight null, got $inflight"

  dC="$(mk_repo dph03c)"
  write_state_yaml "$dC/docs/ai/STATE.yaml" "FIX-DPH3C" "intake_change" "implementation" "tdd" "recommended" "inline" "pass" "not_run"
  : > "$dC/docs/ai/LOOP_TICKS.jsonl"
  run_overview "$dC"
  [[ "$EC" == 0 ]] || log_fail "ticks-empty case must exit 0: $(cat "$OUT")"
  grep -qF "In flight now" "$dC/docs/ai/overview.html" && log_fail "ticks-empty case must omit the In-flight section"
  inflight="$(node_get "$dC/docs/ai/overview-data.json" 'm.in_flight')"
  [[ "$inflight" == "null" ]] || log_fail "ticks-empty case must have in_flight null, got $inflight"

  log_pass "STATE-absent, ticks-absent, and ticks-empty all gracefully omit the section (dev-progress-hub TEST-003)"
}

# --- TEST-004 (Spec-AC-03): malformed tick line never consumes a slot -------

test_dph04_malformed_line_no_slot_consumed() {
  log_info "Test: a JSON-parse-invalid line among 6 valid ticks does not shift or shrink the rendered 5-tick window (dev-progress-hub TEST-004)..."
  local d
  d="$(mk_repo dph04)"
  write_state_yaml "$d/docs/ai/STATE.yaml" "FIX-DPH4" "intake_change" "code_review" "hybrid" "required" "worktree" "pass" "pass"
  write_tick "$d/docs/ai/LOOP_TICKS.jsonl" 1 "Role1" "scope-1" 10 "h1.0"
  write_tick "$d/docs/ai/LOOP_TICKS.jsonl" 2 "Role2" "scope-2" 20 "h1.0"
  write_tick "$d/docs/ai/LOOP_TICKS.jsonl" 3 "Role3" "scope-3" 30 "h1.0"
  write_tick "$d/docs/ai/LOOP_TICKS.jsonl" 4 "Role4" "scope-4" 40 "h1.0"
  write_tick "$d/docs/ai/LOOP_TICKS.jsonl" 5 "Role5" "scope-5" 50 "h1.0"
  printf '{"type":"tick","tick":99,"role":"Broken","scope":"unterminated\n' >> "$d/docs/ai/LOOP_TICKS.jsonl"
  write_tick "$d/docs/ai/LOOP_TICKS.jsonl" 6 "Role6" "scope-6" 60 "h1.0"
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "malformed-line fixture must still exit 0: $(cat "$OUT")"
  local dj="$d/docs/ai/overview-data.json"
  local order count
  order="$(node_get "$dj" 'm.in_flight?.ticks?.map(t=>t.tick)?.join(",")')"
  [[ "$order" == "6,5,4,3,2" ]] || log_fail "malformed line must not shift the 5-tick window; expected 6,5,4,3,2, got $order"
  count="$(node_get "$dj" 'm.in_flight?.ticks?.length')"
  [[ "$count" == "5" ]] || log_fail "malformed line must not shrink the window below 5, got $count"
  log_pass "Malformed tick line is skipped and never occupies one of the 5 slots (dev-progress-hub TEST-004)"

  # Shape arms (PR #167 review + Codex P2 legacy-producer tolerance):
  # (a) a legacy tick WITHOUT role/scope is kept, normalized to placeholders;
  # (b) a JSON-valid row with a non-tick type is dropped without a slot.
  local d2
  d2="$(mk_repo dph04b)"
  write_state_yaml "$d2/docs/ai/STATE.yaml" "FIX-DPH4B" "intake_change" "implementation" "tdd" "required" "inline" "not_run" "not_run"
  write_tick "$d2/docs/ai/LOOP_TICKS.jsonl" 1 "Role1" "scope-1" 10 "h1.0"
  printf '{"type":"tick","tick":2,"started_utc":"2026-07-27T00:00:00Z","duration_seconds":5}\n' >> "$d2/docs/ai/LOOP_TICKS.jsonl"
  printf '{"type":"docs_audit","tick":98,"role":"NotATick","scope":"x"}\n' >> "$d2/docs/ai/LOOP_TICKS.jsonl"
  write_tick "$d2/docs/ai/LOOP_TICKS.jsonl" 3 "Role3" "scope-3" 30 "h1.0"
  run_overview "$d2"
  [[ "$EC" == 0 ]] || log_fail "shape-arm fixture must exit 0: $(cat "$OUT")"
  local dj2="$d2/docs/ai/overview-data.json" order2 legacyrole
  order2="$(node_get "$dj2" 'm.in_flight?.ticks?.map(t=>t.tick)?.join(",")')"
  [[ "$order2" == "3,2,1" ]] || log_fail "legacy tick kept + non-tick dropped; expected 3,2,1, got $order2"
  legacyrole="$(node_get "$dj2" 'm.in_flight?.ticks?.[1]?.role')"
  [[ "$legacyrole" == "(legacy tick)" ]] || log_fail "legacy tick must normalize role placeholder, got $legacyrole"
  log_pass "Legacy role-less tick normalized and kept; JSON-valid non-tick row dropped (shape arms)"
}

# --- TEST-005 dph (Spec-AC-04, SEAM): overview-data.json mirrors the render -

test_dph05_data_json_mirrors_render() {
  log_info "Test: SEAM — overview-data.json's in_flight block matches the SAME run's rendered HTML, field for field (dev-progress-hub TEST-005)..."
  local d
  d="$(mk_repo dph05)"
  write_state_yaml "$d/docs/ai/STATE.yaml" "FIX-DPH5" "intake_issue" "remediation" "hybrid" "optional" "waived" "fail" "fail"
  local i
  for i in 1 2 3 4 5 6; do
    write_tick "$d/docs/ai/LOOP_TICKS.jsonl" "$i" "Role$i" "scope-$i" "$((i * 10))" "h$i.0"
  done
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "overview must exit 0: $(cat "$OUT")"
  local dj="$d/docs/ai/overview-data.json"
  local html="$d/docs/ai/overview.html"
  local jref jphase jstrategy jwrec jwdec jvstatus jrstatus
  jref="$(node_get "$dj" 'm.in_flight?.focus?.ref')"
  jphase="$(node_get "$dj" 'm.in_flight?.focus?.phase')"
  jstrategy="$(node_get "$dj" 'm.in_flight?.strategy')"
  jwrec="$(node_get "$dj" 'm.in_flight?.worktree?.recommendation')"
  jwdec="$(node_get "$dj" 'm.in_flight?.worktree?.user_decision')"
  jvstatus="$(node_get "$dj" 'm.in_flight?.validation_status')"
  jrstatus="$(node_get "$dj" 'm.in_flight?.review_status')"
  [[ "$jref" == "FIX-DPH5" ]] || log_fail "in_flight.focus.ref mismatch: $jref"
  [[ "$jphase" == "remediation" ]] || log_fail "in_flight.focus.phase mismatch: $jphase"
  [[ "$jstrategy" == "hybrid" ]] || log_fail "in_flight.strategy mismatch: $jstrategy"
  [[ "$jwrec" == "optional" ]] || log_fail "in_flight.worktree.recommendation mismatch: $jwrec"
  [[ "$jwdec" == "waived" ]] || log_fail "in_flight.worktree.user_decision mismatch: $jwdec"
  [[ "$jvstatus" == "fail" ]] || log_fail "in_flight.validation_status mismatch: $jvstatus"
  [[ "$jrstatus" == "fail" ]] || log_fail "in_flight.review_status mismatch: $jrstatus"
  local v
  for v in "$jref" "$jphase" "$jstrategy" "$jwrec" "$jwdec"; do
    grep -qF "$v" "$html" || log_fail "SEAM violated: HTML must show in_flight value '$v' present in overview-data.json"
  done
  log_pass "SEAM: overview-data.json in_flight block matches the same run's rendered HTML (dev-progress-hub TEST-005)"
}

test_dph07_worktree_decision_of_the_focused_ride() {  # spec-worktree-decision-bound-to-ride TEST-010 / Spec-AC-04
  log_info "Test: the overview shows only the focused ride's worktree decision (TEST-010)..."
  local d ref want got
  d="$(mk_repo dph07)"
  write_tick "$d/docs/ai/LOOP_TICKS.jsonl" 1 "Planning" "FIX-DPH7" 10 "h1.0"
  for ref in FIX-DPH7 OTHER-1 null; do
    if [[ "$ref" == FIX-DPH7 ]]; then want=waived; else want=undecided; fi
    write_state_yaml "$d/docs/ai/STATE.yaml" "FIX-DPH7" "intake_issue" "planning" "tdd" "required" "waived" "not_run" "not_run" "$ref"
    run_overview "$d"
    [[ "$EC" == 0 ]] || log_fail "TEST-010: overview must exit 0: $(cat "$OUT")"
    got="$(node_get "$d/docs/ai/overview-data.json" 'm.in_flight?.worktree?.user_decision')"
    [[ "$got" == "$want" ]] || log_fail "TEST-010: decision of $ref must show as $want, got $got"
    grep -qF "worktree: required / $want" "$d/docs/ai/overview.html" || log_fail "TEST-010: the page must show required / $want for $ref"
  done
  log_pass "the overview shows a worktree decision only for its own ride (TEST-010)"
}

test_dph06_closed_ride_not_in_flight() {  # TEST-009 / Spec-AC-03 (spec-dispatch-state-sweep D3)
  log_info "Test: a closed ride (via a REAL clear-focus, or a phase-closed work item alone) is never rendered/JSON'd in-flight; a live-focus control still is (TEST-009)..."

  # (a) a fixture STATE whose current_focus is put through a REAL
  # `state.mjs clear-focus` call renders 'Nothing in flight.' and
  # overview-data.json carries in_flight: null. Neither current_focus.ref_id
  # (null) nor phase (closed) would let it through.
  local d
  d="$(mk_repo dph06a)"
  write_state_yaml "$d/docs/ai/STATE.yaml" "FIX-0061" "intake_change" "implementation" "tdd" "optional" "inline" "pass" "not_run"
  local i
  for i in 1 2 3 4 5 6; do
    write_tick "$d/docs/ai/LOOP_TICKS.jsonl" "$i" "Role$i" "scope-$i" "$((i * 10))" "h$i.0"
  done
  (cd "$PROJECT_ROOT" && node .aai/scripts/state.mjs --state "$d/docs/ai/STATE.yaml" clear-focus --ref FIX-0061 > "$d/clear-focus.log" 2>&1) \
    || log_fail "(a) clear-focus must exit 0: $(cat "$d/clear-focus.log")"
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "(a) overview must exit 0: $(cat "$OUT")"
  grep -qF "In flight now" "$d/docs/ai/overview.html" && log_fail "(a) a REAL-clear-focus'd ride must omit the In-flight section"
  grep -qF "Nothing in flight." "$d/docs/ai/overview.html" || log_fail "(a) the In-progress section must read 'Nothing in flight.'"
  local jinflight
  jinflight="$(node_get "$d/docs/ai/overview-data.json" 'm.in_flight')"
  [[ "$jinflight" == "null" ]] || log_fail "(a) overview-data.json in_flight must be null, got: $jinflight"

  # (b) SECOND, INDEPENDENT input: current_focus.ref_id left POPULATED but the
  # focus work item's phase is `closed` (never went through clear-focus) —
  # still must render/JSON as not-in-flight, proving phase alone is
  # load-bearing and not decorative (M9's arm).
  local d2
  d2="$(mk_repo dph06b)"
  write_state_yaml "$d2/docs/ai/STATE.yaml" "FIX-0062" "intake_change" "closed" "tdd" "optional" "inline" "pass" "not_run"
  for i in 1 2 3 4 5 6; do
    write_tick "$d2/docs/ai/LOOP_TICKS.jsonl" "$i" "Role$i" "scope-$i" "$((i * 10))" "h$i.0"
  done
  run_overview "$d2"
  [[ "$EC" == 0 ]] || log_fail "(b) overview must exit 0: $(cat "$OUT")"
  grep -qF "In flight now" "$d2/docs/ai/overview.html" && log_fail "(b) a phase-closed work item (focus_ref still set) must omit the In-flight section"
  local jinflight2
  jinflight2="$(node_get "$d2/docs/ai/overview-data.json" 'm.in_flight')"
  [[ "$jinflight2" == "null" ]] || log_fail "(b) overview-data.json in_flight must be null when phase is closed, got: $jinflight2"

  # (c) live-focus control: an ordinary in-progress ride still renders.
  local d3
  d3="$(mk_repo dph06c)"
  write_state_yaml "$d3/docs/ai/STATE.yaml" "FIX-0063" "intake_change" "implementation" "tdd" "optional" "inline" "pass" "not_run"
  for i in 1 2 3 4 5 6; do
    write_tick "$d3/docs/ai/LOOP_TICKS.jsonl" "$i" "Role$i" "scope-$i" "$((i * 10))" "h$i.0"
  done
  run_overview "$d3"
  [[ "$EC" == 0 ]] || log_fail "(c) overview must exit 0: $(cat "$OUT")"
  grep -qF "In flight now" "$d3/docs/ai/overview.html" || log_fail "(c) live-focus control must still render the In-flight section"
  local jinflight3
  jinflight3="$(node_get "$d3/docs/ai/overview-data.json" 'm.in_flight')"
  [[ "$jinflight3" != "null" ]] || log_fail "(c) live-focus control must carry a non-null in_flight"

  log_pass "closed ride (real clear-focus, or phase-closed alone) never renders/JSONs in-flight; live-focus control still does (TEST-009)"
}

# --- close-ceremony-sweep Spec-AC-22/23 (TEST-555, TEST-556) -----------------

test_555_overview_tracked_only() {  # TEST-555 / Spec-AC-22
  log_info "Test: generate-overview.mjs enumerates tracked documents only (TEST-555)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d; d="$(mk_git_repo t555)"
  write_change_doc "$d/docs/issues/CHANGE-9001-tracked.md" "CHG-T555A" "draft"
  (cd "$d" && git add docs/issues/CHANGE-9001-tracked.md && git commit -qm "tracked fixture")
  write_change_doc "$d/docs/issues/CHANGE-9002-untracked.md" "CHG-T555B" "draft"
  # deliberately never git add'd

  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-555: overview must exit 0: $(cat "$OUT")"
  grep -qF "CHG-T555A" "$d/docs/ai/overview-data.json" \
    || log_fail "TEST-555: the tracked document must appear in overview-data.json: $(cat "$d/docs/ai/overview-data.json")"
  grep -qF "CHG-T555B" "$d/docs/ai/overview-data.json" \
    && log_fail "TEST-555: the UNTRACKED document must NOT appear in overview-data.json"
  grep -qF "CHG-T555A" "$d/docs/ai/overview.html" \
    || log_fail "TEST-555: the tracked document must render in overview.html"
  grep -qF "CHG-T555B" "$d/docs/ai/overview.html" \
    && log_fail "TEST-555: the UNTRACKED document must NOT render in overview.html"

  log_pass "TEST-555: overview-data.json and overview.html enumerate tracked documents only"
}

test_556_no_untracked_state_in_tracked_pages() {  # TEST-556 / Spec-AC-23
  log_info "Test: overview-data.json carries no current_focus/in_flight derived from an untracked STATE.yaml (TEST-556)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"

  # (a) STATE.yaml present but UNTRACKED (the real-world shape: gitignored).
  local d; d="$(mk_git_repo t556a)"
  write_state_yaml "$d/docs/ai/STATE.yaml" "FIX-T556" "intake_change" "implementation" "tdd" "optional" "inline" "pass" "not_run"
  local i
  for i in 1 2 3 4 5 6; do
    write_tick "$d/docs/ai/LOOP_TICKS.jsonl" "$i" "Role$i" "scope-$i" "$((i * 10))" "h$i.0"
  done
  # STATE.yaml/LOOP_TICKS.jsonl are deliberately never git add'd — this is
  # M8's concrete failure: one machine's local, untracked STATE baked into
  # the committed overview-data.json.

  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-556: overview must exit 0 with an untracked STATE.yaml present: $(cat "$OUT")"
  local jfocus jinflight
  jfocus="$(node_get "$d/docs/ai/overview-data.json" 'm.current_focus')"
  jinflight="$(node_get "$d/docs/ai/overview-data.json" 'm.in_flight')"
  [[ "$jfocus" == "null" ]] \
    || log_fail "TEST-556: overview-data.json current_focus must be null when STATE.yaml is untracked, got: $jfocus"
  [[ "$jinflight" == "null" ]] \
    || log_fail "TEST-556: overview-data.json in_flight must be null when STATE.yaml is untracked, got: $jinflight"
  grep -qF "FIX-T556" "$d/docs/ai/overview.html" \
    && log_fail "TEST-556: the untracked focus ref must not leak into the rendered overview.html"

  # (b) TRACKED STATE.yaml control — the gate must not blind the normal case.
  local d2; d2="$(mk_git_repo t556b)"
  write_state_yaml "$d2/docs/ai/STATE.yaml" "FIX-T556B" "intake_change" "implementation" "tdd" "optional" "inline" "pass" "not_run"
  for i in 1 2 3 4 5 6; do
    write_tick "$d2/docs/ai/LOOP_TICKS.jsonl" "$i" "Role$i" "scope-$i" "$((i * 10))" "h$i.0"
  done
  (cd "$d2" && git add docs/ai/STATE.yaml docs/ai/LOOP_TICKS.jsonl && git commit -qm "tracked STATE control")
  run_overview "$d2"
  [[ "$EC" == 0 ]] || log_fail "TEST-556: overview must exit 0 with a TRACKED STATE.yaml control: $(cat "$OUT")"
  local jfocus2
  jfocus2="$(node_get "$d2/docs/ai/overview-data.json" 'm.current_focus')"
  [[ "$jfocus2" != "null" ]] \
    || log_fail "TEST-556: a control fixture with a TRACKED STATE.yaml must still carry current_focus (the gate must not blind the normal case)"

  log_pass "TEST-556: an untracked STATE.yaml never reaches overview-data.json/overview.html; a tracked STATE.yaml control still renders"
}

# --- TEST-596 (Spec-AC-22, P1 Codex / PR #385 bot review, Amendment 27) -----
test_596_nested_tracked_doc_keeps_its_real_path() {
  log_info "Test: a tracked doc under a SUBDIRECTORY of a scan dir keeps its real (nested) path, not a flattened scan-root+basename one (TEST-596)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d; d="$(mk_git_repo t596)"
  mkdir -p "$d/docs/issues/team"
  write_change_doc "$d/docs/issues/team/CHANGE-9003-nested.md" "CHG-T596" "draft"
  (cd "$d" && git add docs/issues/team/CHANGE-9003-nested.md && git commit -qm "nested tracked fixture")

  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-596: overview must exit 0: $(cat "$OUT")"
  grep -qF "CHG-T596" "$d/docs/ai/overview-data.json" \
    || log_fail "TEST-596: the nested tracked document must still appear in overview-data.json: $(cat "$d/docs/ai/overview-data.json")"
  grep -qF "docs/issues/team/CHANGE-9003-nested.md" "$d/docs/ai/overview-data.json" \
    || log_fail "TEST-596: overview-data.json must carry the REAL nested path docs/issues/team/CHANGE-9003-nested.md: $(cat "$d/docs/ai/overview-data.json")"
  grep -qF '"docs/issues/CHANGE-9003-nested.md"' "$d/docs/ai/overview-data.json" \
    && log_fail "TEST-596: overview-data.json must NOT carry the flattened, nonexistent path docs/issues/CHANGE-9003-nested.md: $(cat "$d/docs/ai/overview-data.json")"

  log_pass "TEST-596: a nested tracked document's path field survives walkTracked() intact, not rebuilt from scan-root+basename"
}

# --- TEST-597 (PR #388 Copilot review): reopened items are not delivered -----
test_597_reopened_item_hides_historical_delivery_date() {
  log_info "Test: a draft item with a historical close event remains in Drafts and exposes no delivered date (TEST-597)..."
  local d; d="$(mk_repo t597)"
  write_change_doc "$d/docs/issues/CHANGE-9004-reopened.md" "CHG-T597" "draft"
  write_closed_event "$d/docs/ai/EVENTS.jsonl" "CHG-T597" "2026-09-18T12:00:00Z"

  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-597: overview must exit 0: $(cat "$OUT")"
  local dj="$d/docs/ai/overview-data.json" closed delivered_count in_progress_count
  closed="$(node_get "$dj" 'm.drafts.find(x=>x.ref==="CHG-T597").closed_on')"
  delivered_count="$(node_get "$dj" 'm.counts.delivered')"
  in_progress_count="$(node_get "$dj" 'm.counts.in_progress')"
  [[ "$closed" == "null" ]] \
    || log_fail "TEST-597: a reopened draft must expose closed_on null, got $closed"
  [[ "$delivered_count" == "0" && "$in_progress_count" == "0" && "$(node_get "$dj" 'm.counts.drafts')" == "1" ]] \
    || log_fail "TEST-597: reopened item must count only as a draft (delivered=$delivered_count in_progress=$in_progress_count)"
  grep -qF 'delivered 2026-09-18' "$d/docs/ai/overview.html" \
    && log_fail "TEST-597: reopened draft must not render a delivered date"

  log_pass "TEST-597: historical close events do not label a currently-open item as delivered"
}

# --- TEST-598 (PR #388 Codex review): evidence links are tracked files only --
test_598_evidence_links_require_tracked_files() {
  log_info "Test: evidence links ignore directories and untracked files while preserving tracked files (TEST-598)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d; d="$(mk_git_repo t598)"
  write_change_doc "$d/docs/issues/CHANGE-9005-evidence.md" "CHG-T598" "done"
  mkdir -p "$d/docs/ai/reports/validation-CHG-T598"
  printf '%s\n' 'untracked report' > "$d/docs/ai/reports/report-CHG-T598.md"
  printf '%s\n' 'tracked review' > "$d/docs/ai/reviews/review-CHG-T598.md"
  (cd "$d" && git add docs/issues/CHANGE-9005-evidence.md docs/ai/reviews/review-CHG-T598.md && git commit -qm "tracked evidence fixture")

  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-598: overview must exit 0: $(cat "$OUT")"
  local dj="$d/docs/ai/overview-data.json" validation review
  validation="$(node_get "$dj" 'm.delivered.find(x=>x.ref==="CHG-T598").validation')"
  review="$(node_get "$dj" 'm.delivered.find(x=>x.ref==="CHG-T598").review')"
  [[ "$validation" == "null" ]] \
    || log_fail "TEST-598: directory/untracked report must not become validation evidence, got $validation"
  [[ "$review" == "docs/ai/reviews/review-CHG-T598.md" ]] \
    || log_fail "TEST-598: tracked review must remain linked, got $review"
  grep -qF 'docs/ai/reports/validation-CHG-T598' "$d/docs/ai/overview.html" \
    && log_fail "TEST-598: rendered overview must not link the untracked report directory"
  grep -qF 'docs/ai/reviews/review-CHG-T598.md' "$d/docs/ai/overview.html" \
    || log_fail "TEST-598: rendered overview must link the tracked review"

  log_pass "TEST-598: evidence links are restricted to tracked regular files"
}

# TEST-6411 / TEST-6416 use one real generated-index boundary per disposable repo.
index_lifecycle_check() {
  local d; d="$(mk_git_repo "$1")"
  node --input-type=module - "$PROJECT_ROOT" "$d" "$1" <<'NODE'
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
const [source, root, id] = process.argv.slice(2);
const put = (rel, text) => { const p = path.join(root, rel); fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, text); };
const run = (exe, args, cwd = root) => execFileSync(exe, args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
for (const [rel, ref, type, status] of [
 ['docs/issues/CHANGE-0010-draft.md', 'draft', 'change', 'draft'],
 ['docs/rfc/RFC-0012-active.md', 'active', 'rfc', 'accepted'],
 ['docs/issues/CHANGE-0169-done.md', 'delivered', 'change', 'done'],
 ['docs/specs/RES-0001-research.md', 'research', 'research', 'done'],
 ['docs/specs/RESEARCH-0002-legacy.md', 'legacy', 'research', 'implementing'],
]) put(rel, `---\nid: ${ref}\ntype: ${type}\nstatus: ${status}\n---\n# ${ref}\n`);
put('docs/releases/REL-0001-release.md', '---\nid: release\ntype: release\nstatus: done\nlinks:\n  members: [delivered]\n---\n# Release\n');
put('docs/ai/STATE.yaml', 'current_focus:\n  type: intake_rfc\n  ref_id: active\nactive_work_items:\n  - ref_id: active\n    status: in_progress\n    phase: implementation\n');
put('docs/ai/EVENTS.jsonl', JSON.stringify({ event: 'work_item_closed', ref: 'delivered', ts: '2026-11-01T10:00:00Z' }) + '\n');
put('docs/ai/METRICS.jsonl', JSON.stringify({ ref_id: 'delivered', totals: { agent_duration_seconds: 180 }, agent_runs: [{ duration_seconds: 180, note: 'usage_total_tokens=6416' }] }) + '\n');
run('git', ['add', 'docs']);
run(process.execPath, [path.join(source, '.aai/scripts/generate-docs-index.mjs')]);
run(process.execPath, [path.join(source, '.aai/scripts/generate-overview.mjs')]);
const model = JSON.parse(fs.readFileSync(path.join(root, 'docs/ai/overview-data.json')));
if (id === 'TEST-6411') {
 const index = fs.readFileSync(path.join(root, 'docs/INDEX.md'), 'utf8');
 for (const [heading, field] of [['Drafts', 'drafts'], ['Active (implementing)', 'in_progress'], ['Done', 'delivered']]) {
  const section = index.split('## ').find(s => s.startsWith(heading + ' ('));
  const expected = [...section.matchAll(/\| (docs\/[^|]+\.md) \|/g)].map(m => m[1]).filter(p => !p.startsWith('docs/releases/') && !path.basename(p).startsWith('SPEC-')).sort();
  assert.deepEqual(model[field].map(x => x.path).sort(), expected, field);
 }
 assert.equal(model.in_progress.some(x => x.ref === 'draft'), false);
 assert.equal(model.index.health, 'valid');
 assert.match(fs.readFileSync(path.join(root, 'docs/ai/overview.html'), 'utf8'), /<h2>Drafts \(1\)/);
 const stagedDraft = 'docs/issues/CHANGE-0011-staged-draft.md';
 put(stagedDraft, '---\nid: staged-draft\ntype: change\nstatus: draft\n---\n# Staged local draft\n');
 run('git', ['add', '--', stagedDraft]);
 run(process.execPath, [path.join(source, '.aai/scripts/generate-overview.mjs')]);
 const stale = JSON.parse(fs.readFileSync(path.join(root, 'docs/ai/overview-data.json')));
 assert.equal(stale.index.health, 'stale');
 assert.deepEqual(stale.drafts.map(x => x.path), model.drafts.map(x => x.path));
 assert.deepEqual(stale.local_drafts?.map(x => x.path), [stagedDraft], 'a staged draft missing from the index remains visible');
 assert.match(fs.readFileSync(path.join(root, 'docs/ai/overview.html'), 'utf8'),
  /<h2>Local drafts \(1\)<\/h2>.*Staged local draft/);
 run(process.execPath, [path.join(source, '.aai/scripts/generate-docs-index.mjs')]);
 run(process.execPath, [path.join(source, '.aai/scripts/generate-overview.mjs')]);
 const indexed = JSON.parse(fs.readFileSync(path.join(root, 'docs/ai/overview-data.json')));
 assert.equal(indexed.index.health, 'valid');
 assert.equal(indexed.drafts.filter(x => x.path === stagedDraft).length, 1);
 assert.deepEqual(indexed.local_drafts, []);
} else {
 const delivered = model.delivered.find(x => x.ref === 'delivered');
 assert.equal(delivered.closed_on, '2026-11-01');
 assert.equal(delivered.agent_minutes, 3);
 assert.equal(delivered.token_total, 6416);
 assert.deepEqual(model.current_focus, { ref: 'active', type: 'intake_rfc' });
 assert.deepEqual(model.releases.map(x => x.path), ['docs/releases/REL-0001-release.md']);
 assert.deepEqual(model.delivered_groups.find(g => g.kind === 'release').items.map(x => x.ref), ['delivered']);
 assert.equal(model.drafts.length, 1);
}
console.log(`PASS: ${id}`);
NODE
}
test_6411_index_path_sets() { index_lifecycle_check TEST-6411; }
test_6416_delivery_history_retained() { index_lifecycle_check TEST-6416; }

# --- ISSUE-0154 (spec-overview-project-identity-from-folder): project identity -

IDENT="$PROJECT_ROOT/.aai/scripts/lib/project-identity.mjs"
T6751_N=0

# run_overview_err <dir> -> stdout in $OUT, stderr in $ERR, exit code in $EC.
ERR=""
run_overview_err() {
  local d="$1"
  OUT="$d/ov.out"
  ERR="$d/ov.err"
  EC=0
  (cd "$d" && node "$OVERVIEW" --output "$d/docs/ai/overview.html" > "$OUT" 2> "$ERR") || EC=$?
}

# count_fixed <fixed-string> <file> -> number of lines holding the string.
count_fixed() { grep -cF -- "$1" "$2" || true; }

# commit_data_file <dir> <relpath> <project> -> commits a data file in <dir>.
commit_data_file() {
  local d="$1" rel="$2" project="$3"
  printf '{"project":"%s"}\n' "$project" > "$d/$rel"
  (cd "$d" && git add "$rel" && git commit -q -m "data $project") >/dev/null 2>&1 \
    || log_fail "could not commit $rel in $d"
}

# add_remote <dir> <name> <url>
add_remote() {
  (cd "$1" && git remote add "$2" "$3") >/dev/null 2>&1 || log_fail "could not add remote $2 in $1"
}

# parse_forms <url>... -> one `url|hosted|name|slug` line per url.
parse_forms() {
  node --input-type=module -e '
import { pathToFileURL } from "node:url";
const { parseRemoteUrl } = await import(pathToFileURL(process.argv[1]).href);
console.log(process.argv.slice(2).map((u) => { const r = parseRemoteUrl(u); return [u, r.hosted, r.name, r.slug].join("|"); }).join("\n"));
' "$IDENT" "$@" 2>&1
}

test_6750_config_project_name_wins() {
  log_info "Test: project_name in project-config.yaml beats remote and committed name (TEST-6750)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d; d="$(mk_git_repo t6750/repo)"
  add_remote "$d" origin "https://github.com/org/other.git"
  commit_data_file "$d" docs/ai/overview-data.json stale
  printf 'project_name: demo\n' > "$d/docs/ai/project-config.yaml"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6750: overview must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "demo" ]] \
    || log_fail "TEST-6750: project must be the configured demo, got '$(node_get "$d/docs/ai/overview-data.json" 'm.project')'"
  grep -qF '<title>demo — Project Overview</title>' "$d/docs/ai/overview.html" \
    || log_fail "TEST-6750: HTML title must start with the configured name"
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 0 ]] || log_fail "TEST-6750: a configured name prints no NOTE: $(cat "$ERR")"
  printf 'project_name: "demo app"\n' > "$d/docs/ai/project-config.yaml"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6750: quoted run must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "demo app" ]] \
    || log_fail "TEST-6750: quoted value must publish 'demo app', got '$(node_get "$d/docs/ai/overview-data.json" 'm.project')'"
  log_pass "configured project_name wins over remote and committed name (TEST-6750)"
}

# userinfo_matrix_leaks -> one line per (url, result) whose name or slug holds
# any part of the userinfo, or whose hosted name is not `demo`; empty = none.
# Shapes x passwords: every password puts a special character between two
# marker halves, so any fragment of it that survives carries a marker.
userinfo_matrix_leaks() {
  node --input-type=module -e '
import { pathToFileURL } from "node:url";
const { parseRemoteUrl } = await import(pathToFileURL(process.argv[1]).href);
const user = "uSeRmArK";
const seps = [":", "/", "@", "%40", "?", "#", ":/@?#", ""];
const markers = [user, "pWaMaRk", "pWbMaRk"];
const paths = ["org/demo.git", "org/demo", "demo.git", "demo", "org/proj/_git/demo", ""];
const out = [];
for (const sep of seps) {
  for (const cred of [`${user}:pWaMaRk${sep}pWbMaRk`, `${user}`]) {
    for (const p of paths) {
      const urls = [];
      for (const scheme of ["https", "ssh", "git"]) {
        for (const port of ["", ":443"]) {
          urls.push(`${scheme}://${cred}@github.com${port}/${p}`);
          if (p === "") urls.push(`${scheme}://${cred}@github.com${port}`);
        }
      }
      urls.push(`${cred}@github.com:${p}`, `${cred}@ssh.dev.azure.com:v3/${p}`);
      for (const u of urls) {
        const r = parseRemoteUrl(u);
        const shown = `${r.name ?? ""} ${r.slug ?? ""}`;
        if (markers.some((m) => shown.includes(m))) out.push(`LEAK ${u} -> ${JSON.stringify(r)}`);
        else if (r.hosted && r.name !== (p === "" ? "v3" : "demo")) out.push(`NAME ${u} -> ${JSON.stringify(r)}`);
        else if (r.hosted && /[@:]/.test(shown)) out.push(`RESIDUE ${u} -> ${JSON.stringify(r)}`);
      }
    }
  }
}
console.log(out.join("\n"));
' "$IDENT" 2>&1
}

test_6751_hosted_remote_forms() {
  log_info "Test: parseRemoteUrl recognises the hosted forms (TEST-6751)..."
  [[ -f "$IDENT" ]] || log_fail "TEST-6751: lib/project-identity.mjs is missing"
  local got want
  got="$(parse_forms \
    'https://github.com/org/demo.git' 'git@github.com:org/demo.git' 'ssh://git@github.com/org/demo.git' \
    'https://github.com/org/demo.git/' 'https://github.com/org/demo/.git' \
    'https://dev.azure.com/org/proj/_git/demo' 'git@ssh.dev.azure.com:v3/org/proj/demo' \
    'https://user:s3cr3t@github.com/org/demo.git' 'https://github.com/org/demo.git?token=s3cr3t' \
    'https://github.com/org/demo#frag' 'https://user:s3cr3t@github.com/' 'https://user:s3cr3t@github.com:443' \
    'https://github.com/?token=s3cr3t' 'ssh://git@github.com' \
    'https://github.com/org/de:mo' 'https://github.com/org/u%40demo')" || log_fail "TEST-6751: parseRemoteUrl failed: $got"
  want='https://github.com/org/demo.git|true|demo|org/demo
git@github.com:org/demo.git|true|demo|org/demo
ssh://git@github.com/org/demo.git|true|demo|org/demo
https://github.com/org/demo.git/|true|demo|org/demo
https://github.com/org/demo/.git|true|demo|org/demo
https://dev.azure.com/org/proj/_git/demo|true|demo|proj/demo
git@ssh.dev.azure.com:v3/org/proj/demo|true|demo|proj/demo
https://user:s3cr3t@github.com/org/demo.git|true|demo|org/demo
https://github.com/org/demo.git?token=s3cr3t|true|demo|org/demo
https://github.com/org/demo#frag|true|demo|org/demo
https://user:s3cr3t@github.com/|false||
https://user:s3cr3t@github.com:443|false||
https://github.com/?token=s3cr3t|false||
ssh://git@github.com|false||
https://github.com/org/de:mo|false||
https://github.com/org/u%40demo|false||'
  [[ "$got" == "$want" ]] || log_fail "TEST-6751: hosted forms differ. got:
$got"
  got="$(userinfo_matrix_leaks)" || log_fail "TEST-6751: userinfo matrix failed: $got"
  [[ -z "$got" ]] || log_fail "TEST-6751: userinfo reaches name or slug:
$got"
  # end to end: a password with ':' or '/' never reaches either page's data.
  local d url f
  for url in 'uSeRmArK:pWaMaRk@github.com:demo.git' 'https://uSeRmArK:pWaMaRk/pWbMaRk@github.com/demo' \
    'uSeRmArK:pWaMaRk/pWbMaRk@github.com:demo.git'; do
    T6751_N=$((T6751_N + 1))
    d="$(mk_git_repo "t6751-$T6751_N/repo")"
    add_remote "$d" origin "$url"
    run_overview_err "$d"
    [[ "$EC" == 0 ]] || log_fail "TEST-6751: overview must exit 0 for $url: $(cat "$ERR")"
    run_factory_err "$d"
    [[ "$EC" == 0 ]] || log_fail "TEST-6751: factory report must exit 0 for $url: $(cat "$ERR")"
    for f in "$d/docs/ai/overview-data.json" "$d/docs/ai/factory-report-data.json"; do
      [[ "$(grep -cE 'uSeRmArK|pWaMaRk|pWbMaRk' "$f" || true)" == 0 ]] \
        || log_fail "TEST-6751: userinfo of $url leaked into $f: $(head -c 300 "$f")"
    done
  done
  log_pass "parseRemoteUrl: hosted forms give name and slug (TEST-6751)"
}

test_6752_non_origin_hosted_remote() {
  log_info "Test: a hosted non-origin remote is consulted; userinfo never leaks (TEST-6752)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d f
  d="$(mk_git_repo t6752a/repo)"
  add_remote "$d" origin "$TEST_DIR/t6752a/some-local-origin"
  add_remote "$d" upstream "git@github.com:org/demo.git"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6752: overview must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "demo" ]] \
    || log_fail "TEST-6752: local origin plus hosted upstream must publish demo, got '$(node_get "$d/docs/ai/overview-data.json" 'm.project')'"
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 0 ]] || log_fail "TEST-6752: a hosted remote prints no NOTE: $(cat "$ERR")"

  d="$(mk_git_repo t6752b/repo)"
  add_remote "$d" origin "https://user:s3cr3t@github.com/org/demo.git/"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6752: userinfo run must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "demo" ]] \
    || log_fail "TEST-6752: origin ending demo.git/ must publish demo, got '$(node_get "$d/docs/ai/overview-data.json" 'm.project')'"
  for f in "$d/docs/ai/overview-data.json" "$d/docs/ai/overview.html" "$OUT" "$ERR"; do
    [[ "$(count_fixed 's3cr3t' "$f")" == 0 ]] || log_fail "TEST-6752: remote userinfo leaked into $f"
  done
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 0 ]] || log_fail "TEST-6752: a hosted remote prints no NOTE: $(cat "$ERR")"

  # negative control: a hosted origin still wins over an earlier-listed hosted remote.
  d="$(mk_git_repo t6752c/repo)"
  add_remote "$d" alpha "https://github.com/org/zzz.git"
  add_remote "$d" origin "https://github.com/org/demo.git"
  run_overview_err "$d"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "demo" ]] \
    || log_fail "TEST-6752: hosted origin must win over an earlier-listed hosted remote, got '$(node_get "$d/docs/ai/overview-data.json" 'm.project')'"
  log_pass "hosted non-origin remote consulted, origin first, no userinfo leak (TEST-6752)"
}

test_6753_local_paths_not_hosted() {
  log_info "Test: local path forms are never hosted (TEST-6753)..."
  [[ -f "$IDENT" ]] || log_fail "TEST-6753: lib/project-identity.mjs is missing"
  local got want
  got="$(parse_forms '/tmp/x/repo' './repo' '../repo' 'repo' '~/x/repo' 'file:///tmp/x/repo' 'C:/x/repo' 'C:\x\repo')" \
    || log_fail "TEST-6753: parseRemoteUrl failed: $got"
  want='/tmp/x/repo|false||
./repo|false||
../repo|false||
repo|false||
~/x/repo|false||
file:///tmp/x/repo|false||
C:/x/repo|false||
C:\x\repo|false||'
  [[ "$got" == "$want" ]] || log_fail "TEST-6753: local forms must not be hosted. got:
$got"
  log_pass "parseRemoteUrl: local path forms are not hosted (TEST-6753)"
}

test_6754_clean_clone_keeps_committed_name() {
  log_info "Test: a clean clone from a local path keeps the committed name with one NOTE (TEST-6754)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local src="$TEST_DIR/t6754/src" bare="$TEST_DIR/t6754/x/repo" clone="$TEST_DIR/t6754/y/repo"
  rm -rf "${TEST_DIR:?}/t6754"
  mkdir -p "$TEST_DIR/t6754/x" "$TEST_DIR/t6754/y" "$src/docs/ai"
  (cd "$src" && git init -q && git config user.email test@example.com && git config user.name "AAI Test" \
    && git commit -q --allow-empty -m init) >/dev/null 2>&1 || log_fail "TEST-6754: could not init the source repo"
  commit_data_file "$src" docs/ai/overview-data.json demo
  git clone -q --bare "$src" "$bare" >/dev/null 2>&1 || log_fail "TEST-6754: bare clone failed"
  git clone -q "$bare" "$clone" >/dev/null 2>&1 || log_fail "TEST-6754: clone failed"
  run_overview_err "$clone"
  [[ "$EC" == 0 ]] || log_fail "TEST-6754: overview must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$clone/docs/ai/overview-data.json" 'm.project')" == "demo" ]] \
    || log_fail "TEST-6754: clone must keep the committed demo, got '$(node_get "$clone/docs/ai/overview-data.json" 'm.project')'"
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 1 ]] || log_fail "TEST-6754: exactly one NOTE expected: $(cat "$ERR")"
  [[ "$(count_fixed 'NOTE project name "demo" kept from the committed docs/ai/overview-data.json' "$ERR")" == 1 ]] \
    || log_fail "TEST-6754: NOTE must name the committed file: $(cat "$ERR")"
  # HEAD blob, not the working tree: an uncommitted edit must not become identity.
  printf '{"project":"wrong"}\n' > "$clone/docs/ai/overview-data.json"
  run_overview_err "$clone"
  [[ "$EC" == 0 ]] || log_fail "TEST-6754: second run must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$clone/docs/ai/overview-data.json" 'm.project')" == "demo" ]] \
    || log_fail "TEST-6754: an uncommitted edit must not change the name, got '$(node_get "$clone/docs/ai/overview-data.json" 'm.project')'"
  log_pass "clean clone keeps the committed name, HEAD blob only (TEST-6754)"
}

test_6755_folder_fallback_notes() {
  log_info "Test: folder fallback prints exactly one NOTE (TEST-6755)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d
  d="$(mk_git_repo t6755a/repo)"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6755: overview must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "repo" ]] \
    || log_fail "TEST-6755: git folder must publish repo, got '$(node_get "$d/docs/ai/overview-data.json" 'm.project')'"
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 1 ]] || log_fail "TEST-6755: exactly one NOTE expected (git folder): $(cat "$ERR")"
  [[ "$(count_fixed 'NOTE project name "repo" taken from the checkout folder' "$ERR")" == 1 ]] \
    || log_fail "TEST-6755: NOTE must name the checkout folder: $(cat "$ERR")"
  d="$(mk_repo t6755b/repo)"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6755: non-git run must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "repo" ]] \
    || log_fail "TEST-6755: non-git folder must publish repo, got '$(node_get "$d/docs/ai/overview-data.json" 'm.project')'"
  [[ "$(count_fixed 'NOTE project name "repo" taken from the checkout folder' "$ERR")" == 1 ]] \
    || log_fail "TEST-6755: non-git NOTE must name the checkout folder: $(cat "$ERR")"
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 1 ]] || log_fail "TEST-6755: exactly one NOTE expected (non-git): $(cat "$ERR")"
  log_pass "folder fallback names the folder with one NOTE (TEST-6755)"
}

test_6756_malformed_config_uses_remote_rule() {
  log_info "Test: a malformed project-config.yaml falls back to the remote rule with a NOTE (TEST-6756)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d; d="$(mk_git_repo t6756/repo)"
  add_remote "$d" origin "https://github.com/org/real.git"
  printf 'project_name: demo\nother_section:\n' > "$d/docs/ai/project-config.yaml"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6756: overview must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "real" ]] \
    || log_fail "TEST-6756: malformed config must fall back to the remote (real), got '$(node_get "$d/docs/ai/overview-data.json" 'm.project')'"
  [[ "$(count_fixed 'NOTE docs/ai/project-config.yaml is malformed: project_name from it is not applied' "$ERR")" == 1 ]] \
    || log_fail "TEST-6756: one malformed-config NOTE expected: $(cat "$ERR")"
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 0 ]] || log_fail "TEST-6756: the hosted remote step prints no NOTE: $(cat "$ERR")"
  log_pass "malformed config uses the remote rule with one NOTE (TEST-6756)"
}

# --- ISSUE-0154 run B: one helper for both generators (Spec-AC-06, 08) --------

FACTORY="$PROJECT_ROOT/.aai/scripts/generate-factory-report.mjs"

# run_factory_err <dir> -> factory report data-only run; stderr in $ERR, rc in $EC.
run_factory_err() {
  local d="$1"
  OUT="$d/fr.out"
  ERR="$d/fr.err"
  EC=0
  (cd "$d" && node "$FACTORY" --data-only > "$OUT" 2> "$ERR") || EC=$?
}

test_6758_one_identity_helper() {
  log_info "Test: both generators import resolveProjectIdentity and carry no own resolution (TEST-6758)..."
  local f s
  for f in generate-overview.mjs generate-factory-report.mjs; do
    s="$PROJECT_ROOT/.aai/scripts/$f"
    grep -qE "import \{[^}]*resolveProjectIdentity[^}]*\} from './lib/project-identity\.mjs'" "$s" \
      || log_fail "TEST-6758: $f must import resolveProjectIdentity from ./lib/project-identity.mjs"
    [[ "$(count_fixed 'get-url' "$s")" == 0 ]] || log_fail "TEST-6758: $f still carries get-url"
    [[ "$(count_fixed 'remote.origin.url' "$s")" == 0 ]] || log_fail "TEST-6758: $f still carries remote.origin.url"
    [[ "$(count_fixed '--git-common-dir' "$s")" == 0 ]] || log_fail "TEST-6758: $f still carries --git-common-dir"
  done
  for s in "$PROJECT_ROOT"/.aai/scripts/generate-*.mjs; do
    [[ "$(basename "$s")" == "generate-live-status.mjs" ]] && continue
    if grep -qF 'project:' "$s"; then
      grep -qE "import \{[^}]*resolveProjectIdentity[^}]*\} from './lib/project-identity\.mjs'" "$s" \
        || log_fail "TEST-6758: $(basename "$s") names a project: and must import the helper"
    fi
  done
  log_pass "both generators use the one identity helper (TEST-6758)"
}

test_6759_overview_factory_agree() {
  log_info "Test: overview and factory report name the project identically (TEST-6759)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d got
  # (a) configured name beats a hosted origin on both pages.
  d="$(mk_git_repo t6759a/repo)"
  add_remote "$d" origin "https://github.com/org/other.git"
  printf 'project_name: demo\n' > "$d/docs/ai/project-config.yaml"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6759: overview (a) must exit 0: $(cat "$ERR")"
  run_factory_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6759: factory (a) must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "demo" ]] || log_fail "TEST-6759: overview (a) must publish demo"
  got="$(node_get "$d/docs/ai/factory-report-data.json" 'm.project')"
  [[ "$got" == "demo" ]] || log_fail "TEST-6759: factory (a) must publish demo, got '$got'"
  # (b) Azure origin, no config: overview demo, factory proj/demo.
  d="$(mk_git_repo t6759b/repo)"
  add_remote "$d" origin "https://dev.azure.com/org/proj/_git/demo"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6759: overview (b) must exit 0: $(cat "$ERR")"
  run_factory_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6759: factory (b) must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "demo" ]] || log_fail "TEST-6759: overview (b) must publish demo"
  got="$(node_get "$d/docs/ai/factory-report-data.json" 'm.project')"
  [[ "$got" == "proj/demo" ]] || log_fail "TEST-6759: factory (b) must publish proj/demo, got '$got'"
  # (c) local origin, committed factory project org/demo (and no committed overview page).
  d="$(mk_git_repo t6759c/repo)"
  add_remote "$d" origin "$TEST_DIR/t6759c/some-local-origin"
  commit_data_file "$d" docs/ai/factory-report-data.json org/demo
  run_factory_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6759: factory (c) must exit 0: $(cat "$ERR")"
  got="$(node_get "$d/docs/ai/factory-report-data.json" 'm.project')"
  [[ "$got" == "org/demo" ]] || log_fail "TEST-6759: factory (c) must keep the committed org/demo, got '$got'"
  log_pass "overview and factory report agree on the project identity (TEST-6759)"
}

test_6760_this_repo_identity_unchanged() {
  log_info "Test: this repository's committed identity is reproduced (TEST-6760)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d want_ov want_fr got before after src_kind
  want_ov="$(git -C "$PROJECT_ROOT" show HEAD:docs/ai/overview-data.json | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>process.stdout.write(String(JSON.parse(s).project)))')"
  want_fr="$(git -C "$PROJECT_ROOT" show HEAD:docs/ai/factory-report-data.json | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>process.stdout.write(String(JSON.parse(s).project)))')"
  [[ "$want_ov" == "aai" && "$want_fr" == "goodwind-cz/aai" ]] || log_fail "TEST-6760: unexpected committed projects '$want_ov' '$want_fr'"
  d="$(mk_git_repo t6760/repo)"
  add_remote "$d" origin "https://github.com/goodwind-cz/aai.git"
  run_overview_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6760: overview must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.project')" == "$want_ov" ]] || log_fail "TEST-6760: overview project must stay $want_ov"
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 0 ]] || log_fail "TEST-6760: no NOTE expected: $(cat "$ERR")"
  run_factory_err "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-6760: factory must exit 0: $(cat "$ERR")"
  [[ "$(node_get "$d/docs/ai/factory-report-data.json" 'm.project')" == "$want_fr" ]] || log_fail "TEST-6760: factory project must stay $want_fr"
  [[ "$(count_fixed 'NOTE project name' "$ERR")" == 0 ]] || log_fail "TEST-6760: no NOTE expected (factory): $(cat "$ERR")"
  # helper leg: read-only at this repository's root.
  before="$(git -C "$PROJECT_ROOT" status --porcelain -- docs/ai/overview-data.json docs/ai/factory-report-data.json)"
  got="$(node --input-type=module -e '
import { pathToFileURL } from "node:url";
const { resolveProjectIdentity } = await import(pathToFileURL(process.argv[1]).href);
const o = resolveProjectIdentity(process.argv[2], { committedDataRel: "docs/ai/overview-data.json" });
const f = resolveProjectIdentity(process.argv[2], { committedDataRel: "docs/ai/factory-report-data.json" });
console.log(o.name + "|" + (f.slug ?? f.name) + "|" + (o.source === "remote" ? "remote|" + o.slug : o.source));
' "$IDENT" "$PROJECT_ROOT" 2>&1)" || log_fail "TEST-6760: helper call failed: $got"
  src_kind="${got#*|*|}"; got="${got%|"$src_kind"}"
  after="$(git -C "$PROJECT_ROOT" status --porcelain -- docs/ai/overview-data.json docs/ai/factory-report-data.json)"
  if [[ "$src_kind" == committed ]] || [[ "$src_kind" == "remote|goodwind-cz/aai" ]]; then
    [[ "$got" == "$want_ov|$want_fr" ]] || log_fail "TEST-6760: helper at the repo root gave '$got', want '$want_ov|$want_fr'"
  fi
  [[ "$before" == "$after" ]] || log_fail "TEST-6760: the helper changed the data files' git status"
  log_pass "this repository's identity is unchanged (TEST-6760)"
}

# --- spec-open-work-age (CHANGE-0291) TEST-7800..7804: document age from git --
# One scratch repository with pinned commit dates; never the real tree.
INDEXGEN="$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs"

commit_at() {  # commit_at <dir> <YYYY-MM-DD> <message>
  (cd "$1" && GIT_AUTHOR_DATE="$2T12:00:00Z" GIT_COMMITTER_DATE="$2T12:00:00Z" git commit -qm "$3") >/dev/null \
    || log_fail "commit_at: could not commit '$3' in $1"
}

write_age_doc() {  # $1 path $2 id $3 status $4 pr-line (inline value or block list)
  cat > "$1" <<EOF
---
id: $2
type: change
status: $3
links:
  pr: $4
  commits: []
---

# Change — Fixture $2

## Summary
- age fixture $2.
EOF
}

# mk_age_repo <name> -> repo with:
#   age-one: added 2026-01-05 as a DRAFT file, renamed to CHANGE-0001 on 01-07,
#            edited on 01-09, still draft.
#   age-a:   added 01-05 (links.pr [12]); status done on 01-20; "(#12)" merge on 01-25.
#   age-b:   added 01-05 (links.pr as a /pull/13 URL); "(#13)" merge on 01-08; done on 01-10.
#   HEAD:    2026-02-01.
mk_age_repo() {
  local d; d="$(mk_git_repo "$1")"
  write_age_doc "$d/docs/issues/CHANGE-DRAFT-age-one.md" age-one draft '[]'
  write_age_doc "$d/docs/issues/CHANGE-0002-age-a.md" age-a draft '[12]'
  write_age_doc "$d/docs/issues/CHANGE-0003-age-b.md" age-b draft '[https://github.com/acme/project/pull/13]'
  # age-c: a fenced `status: done` example in its body from the first commit, and a PR URL of another
  # repository whose number (#13) this repository also merged; neither may count as its realization.
  write_age_doc "$d/docs/issues/CHANGE-0004-age-c.md" age-c draft '[https://github.com/other/elsewhere/pull/13]'
  printf '\n```yaml\nstatus: done\n```\n' >> "$d/docs/issues/CHANGE-0004-age-c.md"
  (cd "$d" && git remote add origin ssh://git@github.com:22/acme/project.git) || log_fail "mk_age_repo: git remote add failed"
  # age-e: closed with a quoted frontmatter status ("done"), and no PR.
  write_age_doc "$d/docs/issues/CHANGE-0006-age-e.md" age-e draft '[]'
  # age-d: a non-ASCII file name, which git prints quoted unless core.quotePath is off.
  write_age_doc "$d/docs/issues/CHANGE-0005-věk-d.md" age-d draft '[]'
  printf 'base\n' > "$d/README.md"
  (cd "$d" && git add -A) && commit_at "$d" 2026-01-05 "docs: three intakes"
  (cd "$d" && git mv docs/issues/CHANGE-DRAFT-age-one.md docs/issues/CHANGE-0001-age-one.md) || log_fail "mk_age_repo: git mv failed"
  commit_at "$d" 2026-01-07 "docs: number age-one"
  printf 'b\n' >> "$d/README.md"; (cd "$d" && git add -A) && commit_at "$d" 2026-01-08 "fix: b (#13)"
  printf -- '- edited.\n' >> "$d/docs/issues/CHANGE-0001-age-one.md"; (cd "$d" && git add -A) && commit_at "$d" 2026-01-09 "docs: edit age-one"
  write_age_doc "$d/docs/issues/CHANGE-0003-age-b.md" age-b done '[https://github.com/acme/project/pull/13]'
  (cd "$d" && git add -A) && commit_at "$d" 2026-01-10 "chore: close age-b"
  write_age_doc "$d/docs/issues/CHANGE-0002-age-a.md" age-a done '[12]'
  write_age_doc "$d/docs/issues/CHANGE-0004-age-c.md" age-c done '[https://github.com/other/elsewhere/pull/13]'
  write_age_doc "$d/docs/issues/CHANGE-0006-age-e.md" age-e '"done"' '[]'
  printf '\n```yaml\nstatus: done\n```\n' >> "$d/docs/issues/CHANGE-0004-age-c.md"
  (cd "$d" && git add -A) && commit_at "$d" 2026-01-20 "chore: close age-a and age-c"
  printf 'a\n' >> "$d/README.md"; (cd "$d" && git add -A) && commit_at "$d" 2026-01-25 "feat: a (#12)"
  printf 'head\n' >> "$d/README.md"; (cd "$d" && git add -A) && commit_at "$d" 2026-02-01 "chore: head"
  printf '%s' "$d"
}

# run_age_generators <dir>: the docs index (and its audit companion), then the
# overview; combined output in $OUT, the overview's own output in $OUT.ov.
run_age_generators() {
  local d="$1"
  OUT="$d/age-run.log"
  EC=0
  (cd "$d" && node "$INDEXGEN" > "$OUT" 2>&1) || EC=$?
  [[ "$EC" == 0 ]] || log_fail "docs index generator must exit 0: $(cat "$OUT")"
  (cd "$d" && node "$OVERVIEW" --output "$d/docs/ai/overview.html" > "$OUT.ov" 2>&1) || EC=$?
  cat "$OUT.ov" >> "$OUT"
}

age_of() {  # age_of <dir> <ref> <field> -> the item's age field, or "absent"
  node_get "$1/docs/ai/overview-data.json" "(() => { const all = [...m.drafts, ...(m.local_drafts || []), ...m.in_progress, ...m.delivered]; const it = all.find(x => x.ref === '$2'); return it && it.age ? it.age['$3'] : 'absent'; })()"
}

test_7800_created_from_first_add() {  # TEST-7800 / Spec-AC-01
  log_info "Test: created is the first add commit's date, kept across a rename (TEST-7800)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d; d="$(mk_age_repo t7800)"
  run_age_generators "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-7800: overview must exit 0: $(cat "$OUT")"
  [[ "$(age_of "$d" age-one created)" == "2026-01-05" ]] || log_fail "TEST-7800: age-one created must be 2026-01-05, got '$(age_of "$d" age-one created)'"
  [[ "$(age_of "$d" age-d created)" == "2026-01-05" ]] || log_fail "TEST-7800: age-d (a non-ASCII file name) created must be 2026-01-05, got '$(age_of "$d" age-d created)'"
  grep -qF "created 2026-01-05 · open for 27 days" "$d/docs/ai/overview.html" \
    || log_fail "TEST-7800: the age-one card must read 'created 2026-01-05 · open for 27 days'"
  grep -qF "| age-one | issues | draft | 2026-01-05 | 27 | docs/issues/CHANGE-0001-age-one.md |" "$d/docs/INDEX.audit.md" \
    || log_fail "TEST-7800: the INDEX.audit.md Open table must carry age-one created 2026-01-05: $(cat "$d/docs/INDEX.audit.md")"
  log_pass "created is the first add commit's date, across a rename (TEST-7800)"
}

test_7801_realized_earliest() {  # TEST-7801 / Spec-AC-02
  log_info "Test: realized is the earlier of the status-done commit and the listed PR's merge (TEST-7801)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d; d="$(mk_age_repo t7801)"
  run_age_generators "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-7801: overview must exit 0: $(cat "$OUT")"
  [[ "$(age_of "$d" age-a realized)|$(age_of "$d" age-a days_to_realize)" == "2026-01-20|15" ]] \
    || log_fail "TEST-7801: age-a must be realized 2026-01-20 after 15 days, got '$(age_of "$d" age-a realized)|$(age_of "$d" age-a days_to_realize)'"
  [[ "$(age_of "$d" age-b realized)|$(age_of "$d" age-b days_to_realize)" == "2026-01-08|3" ]] \
    || log_fail "TEST-7801: age-b must be realized 2026-01-08 (its PR merge) after 3 days, got '$(age_of "$d" age-b realized)|$(age_of "$d" age-b days_to_realize)'"
  [[ "$(age_of "$d" age-e realized)|$(age_of "$d" age-e days_to_realize)" == "2026-01-20|15" ]] \
    || log_fail "TEST-7801: age-e (closed with a quoted status \"done\") must be realized 2026-01-20 after 15 days, got '$(age_of "$d" age-e realized)|$(age_of "$d" age-e days_to_realize)'"
  [[ "$(age_of "$d" age-c realized)|$(age_of "$d" age-c days_to_realize)" == "2026-01-20|15" ]] \
    || log_fail "TEST-7801: age-c must be realized 2026-01-20 (its frontmatter done; not the body example of 2026-01-05, not another repository's #13 of 2026-01-08), got '$(age_of "$d" age-c realized)|$(age_of "$d" age-c days_to_realize)'"
  grep -qF "created 2026-01-05 · realized 2026-01-08 (3 days)" "$d/docs/ai/overview.html" \
    || log_fail "TEST-7801: the age-b card must read 'created 2026-01-05 · realized 2026-01-08 (3 days)'"
  grep -qF "| age-a | issues | 2026-01-05 | 2026-01-20 | 15 | docs/issues/CHANGE-0002-age-a.md |" "$d/docs/INDEX.audit.md" \
    || log_fail "TEST-7801: the Realized table must carry age-a: $(cat "$d/docs/INDEX.audit.md")"
  grep -qF "| age-b | issues | 2026-01-05 | 2026-01-08 | 3 | docs/issues/CHANGE-0003-age-b.md |" "$d/docs/INDEX.audit.md" \
    || log_fail "TEST-7801: the Realized table must carry age-b"
  log_pass "realized is the earlier of the done commit and the PR merge (TEST-7801)"
}

test_7802_open_for_head_date() {  # TEST-7802 / Spec-AC-03
  log_info "Test: open for counts to the HEAD commit date, not the wall clock (TEST-7802)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  [[ "$(date -u +%Y%m%d)" > "20260301" ]] || log_skip "the wall clock must be past the fixture's HEAD date"
  local d; d="$(mk_age_repo t7802)"
  run_age_generators "$d"
  [[ "$(age_of "$d" age-one open_for_days)" == "27" ]] \
    || log_fail "TEST-7802: age-one open for must be 27 days (2026-01-05 to HEAD 2026-02-01), got '$(age_of "$d" age-one open_for_days)'"
  [[ "$(node_get "$d/docs/ai/overview-data.json" 'm.age_basis.head_date')" == "2026-02-01" ]] \
    || log_fail "TEST-7802: age_basis.head_date must be the HEAD commit date 2026-02-01"
  grep -qF "Reference: HEAD commit date 2026-02-01 (UTC)" "$d/docs/INDEX.audit.md" \
    || log_fail "TEST-7802: the Work age section must name its reference date"
  log_pass "open for counts to the HEAD commit date (TEST-7802)"
}

test_7803_unknown_degrades() {  # TEST-7803 / Spec-AC-04
  log_info "Test: untracked/staged, shallow and non-git documents get created unknown, a NOTE, exit 0 (TEST-7803)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d s p today
  today="$(date -u +%Y-%m-%d)"
  d="$(mk_age_repo t7803)"
  write_age_doc "$d/docs/issues/CHANGE-0004-age-new.md" age-new draft '[]'
  (cd "$d" && git add docs/issues/CHANGE-0004-age-new.md) || log_fail "TEST-7803: git add failed"
  run_age_generators "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-7803: overview must exit 0 (staged arm): $(cat "$OUT")"
  [[ "$(age_of "$d" age-new created)" == "null" ]] || log_fail "TEST-7803: a staged-only draft must have created null, got '$(age_of "$d" age-new created)'"
  grep -qF "created unknown" "$d/docs/ai/overview.html" || log_fail "TEST-7803: the staged draft's card must read 'created unknown'"

  s="$TEST_DIR/t7803-shallow"
  git clone -q --depth 1 "file://$d" "$s" || log_fail "TEST-7803: shallow clone failed"
  run_age_generators "$s"
  [[ "$EC" == 0 ]] || log_fail "TEST-7803: overview must exit 0 (shallow arm): $(cat "$OUT")"
  [[ "$(age_of "$s" age-one created)|$(age_of "$s" age-a realized)" == "null|null" ]] \
    || log_fail "TEST-7803: a shallow clone must give unknown ages, got '$(age_of "$s" age-one created)|$(age_of "$s" age-a realized)'"
  [[ "$(grep -c 'NOTE.*shallow clone' "$OUT.ov")" == 1 ]] || log_fail "TEST-7803: the overview must print one shallow-clone NOTE: $(cat "$OUT.ov")"
  grep -q 'NOTE.*shallow clone' "$OUT" || log_fail "TEST-7803: the index generator must print the shallow-clone NOTE"

  p="$TEST_DIR/t7803-plain"
  mkdir -p "$p" && cp -R "$d/docs" "$p/docs"
  run_age_generators "$p"
  [[ "$EC" == 0 ]] || log_fail "TEST-7803: overview must exit 0 (non-git arm): $(cat "$OUT")"
  [[ "$(age_of "$p" age-one created)" == "null" ]] || log_fail "TEST-7803: outside git created must be null"
  grep -q 'NOTE.*not a git work tree' "$OUT.ov" || log_fail "TEST-7803: the overview must print the not-a-git-work-tree NOTE: $(cat "$OUT.ov")"
  local dir
  for dir in "$d" "$s" "$p"; do
    [[ "$(node_get "$dir/docs/ai/overview-data.json" "JSON.stringify([...m.drafts, ...(m.local_drafts || []), ...m.in_progress, ...m.delivered].map(x => x.age))")" == *"$today"* ]] \
      && log_fail "TEST-7803: no age may carry the run date $today ($dir)"
  done
  log_pass "unknown ages degrade with a NOTE and exit 0 (TEST-7803)"
}

test_7804_same_commit_identical() {  # TEST-7804 / Spec-AC-05
  log_info "Test: two runs on the same commit are identical; the committed index carries no age (TEST-7804)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d i; d="$(mk_age_repo t7804)"
  for i in 1 2; do
    run_age_generators "$d"
    [[ "$EC" == 0 ]] || log_fail "TEST-7804: run $i must exit 0: $(cat "$OUT")"
    node -e 'const fs=require("fs");const m=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));delete m.generatedAt;process.stdout.write(JSON.stringify(m))' \
      "$d/docs/ai/overview-data.json" > "$TEST_DIR/t7804-data.$i"
    grep -v 'Generated 20' "$d/docs/ai/overview.html" > "$TEST_DIR/t7804-html.$i" || true
    cp "$d/docs/INDEX.audit.md" "$TEST_DIR/t7804-audit.$i"
  done
  cmp -s "$TEST_DIR/t7804-data.1" "$TEST_DIR/t7804-data.2" || log_fail "TEST-7804: overview-data.json differs between two runs on one commit"
  cmp -s "$TEST_DIR/t7804-html.1" "$TEST_DIR/t7804-html.2" || log_fail "TEST-7804: overview.html differs between two runs on one commit"
  cmp -s "$TEST_DIR/t7804-audit.1" "$TEST_DIR/t7804-audit.2" || log_fail "TEST-7804: INDEX.audit.md differs between two runs on one commit"
  grep -qF "## Work age" "$d/docs/INDEX.audit.md" || log_fail "TEST-7804: INDEX.audit.md must carry the Work age section"
  for i in "Work age" "Open for" "Realized"; do
    grep -qF "$i" "$d/docs/INDEX.md" && log_fail "TEST-7804: the committed docs/INDEX.md must carry no '$i' text"
  done
  log_pass "same commit, same output; the committed index carries no age (TEST-7804)"
}

# --- spec-untrue-reports TEST-9844/9845 --------------------------------------

test_9844_unmeasured_time_is_not_zero() {
  log_info "Test: an agent time nobody measured is null and reads not measured (TEST-9844)..."
  local d ref h; d="$(mk_repo t9844)"
  for ref in no-runs zero-runs null-run no-ledger measured; do
    write_change_doc "$d/docs/issues/CHANGE-DRAFT-$ref.md" "$ref" done
    write_closed_event "$d/docs/ai/EVENTS.jsonl" "$ref" 2026-11-01T10:00:00Z
  done
  write_change_doc "$d/docs/issues/CHANGE-DRAFT-a-draft.md" a-draft draft
  write_release_doc "$d/docs/releases/REL-0001-r.md" rel-r measured
  cat > "$d/docs/ai/METRICS.jsonl" <<'JSONL'
{"date_utc":"2026-11-01","ref_id":"no-runs","agent_runs":[]}
{"date_utc":"2026-11-01","ref_id":"zero-runs","agent_runs":[{"role":"Planning","duration_seconds":0},{"role":"Validation","duration_seconds":0}]}
{"date_utc":"2026-11-01","ref_id":"null-run","agent_runs":[{"role":"Planning","duration_seconds":null}]}
{"date_utc":"2026-11-01","ref_id":"measured","agent_runs":[{"role":"Planning","duration_seconds":180},{"role":"Validation","duration_seconds":null}]}
JSONL
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-9844: the overview must exit 0: $(cat "$OUT")"
  h="$(node -e '
    const m = JSON.parse(require("fs").readFileSync(process.argv[1] + "/docs/ai/overview-data.json", "utf8"));
    const html = require("fs").readFileSync(process.argv[1] + "/docs/ai/overview.html", "utf8");
    const card = (t) => (html.split("<li>").find((c) => c.includes("<strong>" + t + "</strong>")) || "").split("</li>")[0];
    const bad = [];
    const minutes = Object.fromEntries(m.delivered.map((x) => [x.ref, x.agent_minutes]));
    const want = { "no-runs": null, "zero-runs": null, "null-run": null, "no-ledger": null, measured: 3 };
    for (const [ref, v] of Object.entries(want)) {
      if (minutes[ref] !== v) bad.push(ref + " agent_minutes is " + minutes[ref]);
      const c = card("Change — Fixture " + ref);
      const text = v === null ? "agent time not measured" : "3 min agent time";
      if (!c.includes(text)) bad.push(ref + " card lacks \"" + text + "\": " + c);
    }
    if (/\b0 min agent time/.test(html)) bad.push("the page still shows 0 min agent time");
    for (const t of ["Change — Fixture a-draft", "Release rel-r"]) {
      const c = card(t);
      if (!c) bad.push("no card for " + t);
      if (c.includes("not measured")) bad.push(t + " must not speak about agent time");
    }
    process.stdout.write(bad.join("; "));' "$d")" || log_fail "TEST-9844: cannot read the pages"
  [[ -z "$h" ]] || log_fail "TEST-9844: $h"
  log_pass "TEST-9844: no runs, zero seconds, a null duration and no ledger line read not measured; 180 s reads 3 min"
}

test_9845_only_a_review_report_is_the_review() {
  log_info "Test: a log under docs/ai/reviews is not linked as the code review (TEST-9845)..."
  local d ref; d="$(mk_repo t9845)"
  for ref in with-report log-only upper-case; do
    write_change_doc "$d/docs/issues/CHANGE-DRAFT-$ref.md" "$ref" done
  done
  printf 'x\n' > "$d/docs/ai/reviews/review-20261001T000000Z-with-report.md"
  printf 'x\n' > "$d/docs/ai/reviews/review-20261007T232901Z-with-report.log"
  printf 'x\n' > "$d/docs/ai/reviews/usage-with-report.md"
  printf 'x\n' > "$d/docs/ai/reviews/review-20261007T232901Z-log-only.log"
  printf 'x\n' > "$d/docs/ai/reviews/repro-log-only.sh"
  printf 'x\n' > "$d/docs/ai/reviews/REVIEW-20261001-upper-case.md"
  run_overview "$d"
  [[ "$EC" == 0 ]] || log_fail "TEST-9845: the overview must exit 0: $(cat "$OUT")"
  local got; got="$(node_get "$d/docs/ai/overview-data.json" 'JSON.stringify(Object.fromEntries(m.delivered.map(x=>[x.ref,x.review]).sort()))')"
  [[ "$got" == '{"log-only":null,"upper-case":"docs/ai/reviews/REVIEW-20261001-upper-case.md","with-report":"docs/ai/reviews/review-20261001T000000Z-with-report.md"}' ]] \
    || log_fail "TEST-9845: the review links are wrong: $got"
  log_pass "TEST-9845: only a review report is linked as the code review"
}

main() {
  echo "Testing $TEST_NAME (token-economics-end-to-end TEST-005..007 + dev-progress-hub TEST-001..006)"
  check_deps
  setup_fixture
  test_6411_index_path_sets
  test_6416_delivery_history_retained
  test_005_per_item_tokens_and_grand_total
  test_005b_no_marker_item_is_null
  test_006_seam_overview_report_agreement
  test_007_release_grouping_and_close_month_fallback
  test_008_project_name_from_main_worktree
  test_009_project_name_from_origin_remote
  test_dph01_in_flight_renders_focus_and_chips
  test_dph02_last_five_ticks_newest_first
  test_dph03_graceful_omission
  test_dph04_malformed_line_no_slot_consumed
  test_dph05_data_json_mirrors_render
  test_dph06_closed_ride_not_in_flight
  test_dph07_worktree_decision_of_the_focused_ride
  test_555_overview_tracked_only
  test_556_no_untracked_state_in_tracked_pages
  test_596_nested_tracked_doc_keeps_its_real_path
  test_597_reopened_item_hides_historical_delivery_date
  test_598_evidence_links_require_tracked_files
  test_6750_config_project_name_wins
  test_6751_hosted_remote_forms
  test_6752_non_origin_hosted_remote
  test_6753_local_paths_not_hosted
  test_6754_clean_clone_keeps_committed_name
  test_6755_folder_fallback_notes
  test_6756_malformed_config_uses_remote_rule
  test_6758_one_identity_helper
  test_6759_overview_factory_agree
  test_6760_this_repo_identity_unchanged
  test_7800_created_from_first_add
  test_7801_realized_earliest
  test_7802_open_for_head_date
  test_7803_unknown_degrades
  test_7804_same_commit_identical
  test_9844_unmeasured_time_is_not_zero
  test_9845_only_a_review_report_is_the_review
  echo ""
  log_pass "All $TEST_NAME tests passed (dev-progress-hub TEST-006: full-suite regression check)"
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
