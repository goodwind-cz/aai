#!/usr/bin/env bash
#
# Test: aai-model-effort — effort per role, closed vocabulary, harness
# translation and the visible environment override
# (spec-model-effort-routing, TEST-3633..3637 here; later TESTs join with
# their Spec-ACs). Fixtures are scratch temp-dir repos; nothing real is
# touched. bash 3.2 compatible.
#
# Exit codes: 0 pass, 1 fail, 42 skip.

set -euo pipefail

TEST_NAME="aai-model-effort"
TEST_DIR=""
SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$PWD/$SCRIPT_DIR"
PROJECT_ROOT="${SCRIPT_DIR%/tests/skills}"
# shellcheck source=lib/pipe-safe.sh
. "$SCRIPT_DIR/lib/pipe-safe.sh"
DISPATCH="$PROJECT_ROOT/.aai/scripts/orchestration-dispatch.mjs"
ROUTING="$PROJECT_ROOT/.aai/system/MODEL_ROUTING.yaml"

cleanup() {
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then rm -rf "$TEST_DIR"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  [[ -f "$DISPATCH" && -f "$ROUTING" ]] || log_fail "dispatch script or MODEL_ROUTING.yaml missing"
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-model-effort.XXXXXX")"
}

# mk_root <name> — scratch root whose STATE dispatches a rule-11 Validation.
mk_root() {
  local d="$TEST_DIR/$1"
  rm -rf "$d"
  mkdir -p "$d/docs/ai" "$d/docs/specs" "$d/docs/issues" "$d/.aai/workflow" "$d/.aai/system"
  echo "# Workflow fixture" > "$d/.aai/workflow/WORKFLOW.md"
  echo "# Technology fixture" > "$d/docs/TECHNOLOGY.md"
  cat > "$d/docs/specs/SPEC-0001-fx.md" <<'MD'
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
  cat > "$d/docs/ai/STATE.yaml" <<'YAML'
project_status: active
current_focus:
  type: intake_change
  ref_id: CHANGE-0001
  primary_path: docs/issues/CHANGE-0001-fixture.md
active_work_items:
  - ref_id: CHANGE-0001
    status: in_progress
    phase: implementation
    primary_path: docs/issues/CHANGE-0001-fixture.md
    spec_path: docs/specs/SPEC-0001-fx.md
implementation_strategy:
  selected: tdd
  source: docs/specs/SPEC-0001-fx.md
  rationale: null
worktree:
  recommendation: optional
  user_decision: inline
  base_ref: main
  branch: null
  path: null
  inline_review_scope: null
  rationale: null
code_review:
  required: true
  status: not_run
  scope: null
  base_ref: main
  head_ref: null
  pr: null
  report_paths: []
  notes: null
last_validation:
  status: not_run
  run_at_utc: 2026-07-01T00:00:00Z
  ref_id: CHANGE-0001
  evidence_paths: []
  notes: null
human_input:
  required: false
  question: null
locks:
  implementation: true
tdd_cycle:
  status: IDLE
  test_id: null
updated_at_utc: 2026-07-01T00:00:00Z
YAML
  printf '%s' "$d"
}

OUT=""; ERR=""; EC=0; CUR_TEST=""
# run_d <root> <harness|-> [dispatch args...]; env markers scrubbed, the
# effort variable unset unless EFFORT_VAR is exported by the caller.
run_d() {
  local d="$1" h="$2"
  shift 2
  OUT="$d/out.json"; ERR="$d/err.log"; EC=0
  local -a e=(env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CODEX_HOME -u CODEX_SANDBOX
    -u CURSOR_TRACE_ID -u CURSOR_AGENT -u GEMINI_HOME -u GEMINI_CLI_IDE_SERVER_PORT
    -u GEMINI_CLI_IDE_AUTH_TOKEN -u GEMINI_CLI_IDE_WORKSPACE_PATH -u CLAUDE_CONFIG_DIR
    -u AAI_HARNESS -u AAI_ROLE -u CLAUDE_CODE_EFFORT_LEVEL)
  [[ "$h" == "-" ]] || e+=("AAI_HARNESS=$h")
  [[ -z "${EFFORT_VAR:-}" ]] || e+=("CLAUDE_CODE_EFFORT_LEVEL=$EFFORT_VAR")
  "${e[@]}" node "$DISPATCH" --state "$d/docs/ai/STATE.yaml" --root "$d" "$@" > "$OUT" 2> "$ERR" || EC=$?
}

jassert() {
  node -e '
    const o = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const fn = new Function("o", "return (" + process.argv[2] + ");");
    if (!fn(o)) { console.error("assert failed: " + process.argv[2] + "\n  got: " + JSON.stringify(o).slice(0, 600)); process.exit(1); }
  ' "$1" "$2" || log_fail "${CUR_TEST:-TEST}: JSON assertion failed: $2"
}

# jeval <json-file> <js-expr> -> prints the value
jeval() {
  node -e 'const o = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); const v = (new Function("o", "return (" + process.argv[2] + ");"))(o); process.stdout.write(String(v));' "$1" "$2"
}

# run_mjs <script> <args...> — runs the script as a file so argv[1] is not the dispatcher.
run_mjs() {
  local f="$TEST_DIR/s$$.mjs"
  printf '%s\n' "$1" > "$f"
  shift
  node "$f" "$@"
}

# --- TEST-3633 (Spec-AC-01) ---------------------------------------------------
test_3633_shipped_effort_table() {
  CUR_TEST="TEST-3633"
  log_info "TEST-3633: shipped MODEL_ROUTING.yaml resolves the D-TABLE effort for every TIERS role..."
  local got
  got="$(run_mjs '
import { pathToFileURL } from "node:url";
const m = await import(pathToFileURL(process.argv[2]).href);
const routing = m.loadModelRouting(process.argv[3]);
const rows = [["Planning","premium"],["Code Review","premium"],["Implementation","standard"],["TDD Implementation","standard"],["Remediation","standard"],["Validation","standard"],["Technology extraction","mechanical"],["Bootstrap","mechanical"],["Implementation Preparation / Worktree decision","mechanical"],["Metrics Flush","mechanical"]];
console.log(rows.map(([r, t]) => r + "=" + m.suggestEffort({ verdict: "dispatch", role: r, suggested_tier: t }, routing)).join(";"));
' "$DISPATCH" "$PROJECT_ROOT")"
  local want="Planning=high;Code Review=high;Implementation=medium;TDD Implementation=medium;Remediation=medium;Validation=high;Technology extraction=low;Bootstrap=low;Implementation Preparation / Worktree decision=low;Metrics Flush=low"
  [[ "$got" == "$want" ]] || log_fail "TEST-3633: effort table is '$got', expected '$want'"
  local d; d="$(mk_root t3633)"
  cp "$ROUTING" "$d/.aai/system/MODEL_ROUTING.yaml"
  run_d "$d" claude
  [[ "$EC" == 0 ]] || log_fail "TEST-3633: dispatch exited $EC: $(cat "$ERR")"
  jassert "$OUT" 'o.role === "Validation" && o.suggested_effort === "high"'
  log_pass "TEST-3633: ten roles resolve the D-TABLE levels; a CLI Validation dispatch carries high"
}

# --- TEST-3634 (Spec-AC-02) ---------------------------------------------------
test_3634_closed_vocabulary() {
  CUR_TEST="TEST-3634"
  log_info "TEST-3634: default resolves null, turbo is ignored with one NOTE, stdout stays JSON..."
  local d; d="$(mk_root t3634)"
  cat > "$d/.aai/system/MODEL_ROUTING.yaml" <<'YAML'
effort_roles:
  Validation: turbo
  Planning: default
  Code Review: high
YAML
  run_d "$d" claude
  [[ "$EC" == 0 ]] || log_fail "TEST-3634: dispatch exited $EC: $(cat "$ERR")"
  jassert "$OUT" 'o.role === "Validation" && o.suggested_effort === null'
  local n; n="$(grep -c 'turbo' "$ERR" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-3634: $n stderr lines name turbo, expected 1: $(cat "$ERR")"
  n="$(grep -c 'NOTE' "$ERR" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-3634: $n NOTE lines, expected exactly 1: $(cat "$ERR")"
  # default and high resolve through the pure function.
  local got
  got="$(run_mjs '
import { pathToFileURL } from "node:url";
const m = await import(pathToFileURL(process.argv[2]).href);
const r = m.loadModelRouting(process.argv[3]);
const f = (role) => m.suggestEffort({ verdict: "dispatch", role, suggested_tier: "standard" }, r);
console.log([f("Planning"), f("Code Review"), f("Validation")].map(String).join(","));
' "$DISPATCH" "$d" 2>/dev/null)"
  [[ "$got" == "null,high,null" ]] || log_fail "TEST-3634: default/high/turbo resolved '$got', expected null,high,null"
  log_pass "TEST-3634: default -> null, high -> high, turbo -> null with one NOTE, stdout valid JSON"
}

# --- TEST-3635 (Spec-AC-03) ---------------------------------------------------
test_3635_harness_effort() {
  CUR_TEST="TEST-3635"
  log_info "TEST-3635: harness_effort per harness, null elsewhere, rest of the verdict unchanged..."
  local d h v; d="$(mk_root t3635)"
  cp "$ROUTING" "$d/.aai/system/MODEL_ROUTING.yaml"
  for h in claude codex gemini; do
    run_d "$d" "$h"
    [[ "$EC" == 0 ]] || log_fail "TEST-3635: $h dispatch exited $EC: $(cat "$ERR")"
    v="$(jeval "$OUT" 'o.harness + ":" + o.suggested_effort + ":" + o.harness_effort')"
    [[ "$v" == "$h:high:high" ]] || log_fail "TEST-3635: Validation on $h gave '$v', expected $h:high:high"
  done
  local got
  got="$(run_mjs '
import { pathToFileURL } from "node:url";
const m = await import(pathToFileURL(process.argv[2]).href);
const r = m.loadModelRouting(process.argv[3]);
const f = (h) => m.harnessEffort({ verdict: "dispatch", suggested_effort: m.suggestEffort({ verdict: "dispatch", role: "Remediation", suggested_tier: "standard" }, r) }, r, h);
console.log(["claude", "codex", "gemini", "cursor", "unknown"].map((h) => String(f(h))).join(","));
' "$DISPATCH" "$PROJECT_ROOT")"
  [[ "$got" == "medium,medium,high,null,null" ]] || log_fail "TEST-3635: Remediation harness_effort is '$got', expected medium,medium,high,null,null"
  for h in cursor unknown; do
    run_d "$d" "$h"
    jassert "$OUT" 'o.suggested_effort === "high" && o.harness_effort === null'
  done
  run_d "$d" -
  jassert "$OUT" 'o.harness === "unknown" && o.harness_effort === null'
  # absent file and a file without effort_params
  rm -f "$d/.aai/system/MODEL_ROUTING.yaml"
  run_d "$d" claude
  jassert "$OUT" 'o.suggested_effort === null && o.harness_effort === null'
  printf 'effort_roles:\n  Validation: high\n' > "$d/.aai/system/MODEL_ROUTING.yaml"
  run_d "$d" claude
  jassert "$OUT" 'o.suggested_effort === "high" && o.harness_effort === null'
  # with the new sections removed every other field equals the verdict that had them
  local s="$TEST_DIR/t3635-stripped"
  mkdir -p "$s/docs" && rm -rf "$s" && cp -R "$d" "$s"
  awk '/^effort_params@/{skip=1; next} /^[^ #]/{skip=0} /^#/ && skip{next} !skip{print}' "$ROUTING" > "$s/.aai/system/MODEL_ROUTING.yaml"
  qgrep -q '^effort_params@' < "$s/.aai/system/MODEL_ROUTING.yaml" && log_fail "TEST-3635: stripped fixture still has effort_params"
  cp "$ROUTING" "$d/.aai/system/MODEL_ROUTING.yaml"
  run_d "$d" claude; cp "$OUT" "$TEST_DIR/with.json"
  run_d "$s" claude; cp "$OUT" "$TEST_DIR/without.json"
  jassert "$TEST_DIR/without.json" 'o.harness_effort === null'
  local a b
  a="$(jeval "$TEST_DIR/with.json" 'JSON.stringify(Object.fromEntries(Object.entries(o).filter(([k]) => k !== "harness_effort" && k !== "state_summary")))')"
  b="$(jeval "$TEST_DIR/without.json" 'JSON.stringify(Object.fromEntries(Object.entries(o).filter(([k]) => k !== "harness_effort" && k !== "state_summary")))')"
  [[ "$a" == "$b" ]] || log_fail "TEST-3635: verdict differs beyond harness_effort"
  run_d "$d" claude --human
  qgrep -q '^Harness effort: high' < "$ERR" || log_fail "TEST-3635: --human lacks 'Harness effort: high': $(cat "$ERR")"
  run_d "$d" cursor --human
  qgrep -q '^Harness effort: (unset)' < "$ERR" || log_fail "TEST-3635: --human lacks 'Harness effort: (unset)' on cursor"
  log_pass "TEST-3635: claude/codex/gemini map (gemini medium -> high); cursor, unknown, absent and section-less give null"
}

# --- TEST-3636 (Spec-AC-03) ---------------------------------------------------
test_3636_params_headers() {
  CUR_TEST="TEST-3636"
  log_info "TEST-3636: unsuffixed and out-of-set effort_params headers are noted and ignored; Mode A stays Mode A..."
  local d; d="$(mk_root t3636)"
  cat > "$d/.aai/system/MODEL_ROUTING.yaml" <<'YAML'
tiers:
  standard: claude-sonnet-5
effort_roles:
  Validation: high
effort_params:
  high: bogus
effort_params@codx:
  high: bogus
effort_params@claude:
  high: high
YAML
  run_d "$d" codex
  [[ "$EC" == 0 ]] || log_fail "TEST-3636: dispatch exited $EC: $(cat "$ERR")"
  local n; n="$(grep -c 'effort_params' "$ERR" || true)"
  [[ "$n" == 2 ]] || log_fail "TEST-3636: $n stderr lines name effort_params, expected 2: $(cat "$ERR")"
  qgrep -q 'effort_params@codx' < "$ERR" || log_fail "TEST-3636: the codx header is not named"
  jassert "$OUT" 'o.harness_effort === null'
  # Mode A: the unsuffixed tiers row still resolves the model.
  jassert "$OUT" 'o.suggested_model === "claude-sonnet-5"'
  run_d "$d" claude
  jassert "$OUT" 'o.harness_effort === "high" && o.suggested_model === "claude-sonnet-5"'
  log_pass "TEST-3636: two effort_params NOTEs, no mapping added, Mode A preserved"
}

# --- TEST-3637 (Spec-AC-04) ---------------------------------------------------
test_3637_effort_override() {
  CUR_TEST="TEST-3637"
  log_info "TEST-3637: CLAUDE_CODE_EFFORT_LEVEL surfaces as effort_override, name only..."
  local d; d="$(mk_root t3637)"
  cp "$ROUTING" "$d/.aai/system/MODEL_ROUTING.yaml"
  EFFORT_VAR="sekrit-level" run_d "$d" claude
  jassert "$OUT" 'o.effort_override === "CLAUDE_CODE_EFFORT_LEVEL"'
  if [[ "$(cat "$OUT" "$ERR")" == *sekrit-level* ]]; then log_fail "TEST-3637: the variable value leaked into the output"; fi
  EFFORT_VAR="sekrit-level" run_d "$d" claude --human
  qgrep -q 'CLAUDE_CODE_EFFORT_LEVEL' < "$ERR" || log_fail "TEST-3637: the human block does not name the variable"
  qgrep -q 'will not apply' < "$ERR" || log_fail "TEST-3637: the human block does not say the effort will not apply"
  if [[ "$(cat "$ERR")" == *sekrit-level* ]]; then log_fail "TEST-3637: the value leaked into the human block"; fi
  EFFORT_VAR="" run_d "$d" claude
  jassert "$OUT" 'o.effort_override === null'
  EFFORT_VAR="sekrit-level" run_d "$d" codex
  jassert "$OUT" 'o.effort_override === null'
  run_d "$d" claude
  jassert "$OUT" 'o.effort_override === null'
  log_pass "TEST-3637: override named on claude only, value never printed, null otherwise"
}

# --- state / flush / report helpers ---------------------------------------------
STATE_MJS="$PROJECT_ROOT/.aai/scripts/state.mjs"
FLUSH_MJS="$PROJECT_ROOT/.aai/scripts/metrics-flush.mjs"
REPORT_MJS="$PROJECT_ROOT/.aai/scripts/metrics-report.mjs"

# st <root> <state.mjs args...> -> OUT/ERR/EC; STATE and ticks live in the root.
st() {
  local d="$1"
  shift
  OUT="$d/st.out"; ERR="$d/st.err"; EC=0
  (cd "$PROJECT_ROOT" && env -u AAI_ROLE -u AAI_GIT_WRITE node "$STATE_MJS" --state "$d/docs/ai/STATE.yaml" \
    --ticks "$d/docs/ai/LOOP_TICKS.jsonl" "$@") > "$OUT" 2> "$ERR" || EC=$?
}

# flush_d <root> -> runs metrics-flush over the root's STATE into its METRICS.
flush_d() {
  local d="$1" fl_ec=0
  (cd "$PROJECT_ROOT" && env -u AAI_ROLE -u AAI_GIT_WRITE node "$FLUSH_MJS" --state "$d/docs/ai/STATE.yaml" \
    --metrics "$d/docs/ai/METRICS.jsonl" --ticks "$d/docs/ai/LOOP_TICKS.jsonl" \
    --pricing "$PROJECT_ROOT/.aai/system/PRICING.yaml" \
    --events "$d/docs/ai/EVENTS.jsonl" --now 2026-07-02T00:00:00Z) > "$d/fl.out" 2>&1 || fl_ec=$?
  [[ "$fl_ec" == 0 ]] || log_fail "${CUR_TEST:-TEST}: flush exited $fl_ec: $(cat "$d/fl.out")"
}

# jassert_ledger <ledger> <js-expr over o = the single ledger line>
jassert_ledger() {
  node -e '
    const lines = require("fs").readFileSync(process.argv[1], "utf8").split(/\r?\n/).filter(l => l.trim() !== "" && !l.startsWith("#"));
    if (lines.length !== 1) { console.error("expected one ledger line, got " + lines.length); process.exit(1); }
    const o = JSON.parse(lines[0]);
    const fn = new Function("o", "return (" + process.argv[2] + ");");
    if (!fn(o)) { console.error("assert failed: " + process.argv[2] + "\n  got: " + lines[0].slice(0, 800)); process.exit(1); }
  ' "$1" "$2" || log_fail "${CUR_TEST:-TEST}: ledger assertion failed"
}

# rep <ledger> <args...> -> stdout in $TEST_DIR/rep.out; EC set
rep() {
  local m="$1"
  shift
  EC=0
  (cd "$PROJECT_ROOT" && node "$REPORT_MJS" --metrics "$m" --pricing "$PROJECT_ROOT/.aai/system/PRICING.yaml" "$@") > "$TEST_DIR/rep.out" 2> "$TEST_DIR/rep.err" || EC=$?
}

# done_state <root> — turn the fixture STATE into a flushable finished item.
done_state() {
  local d="$1"
  sed -e 's/status: in_progress/status: done/' \
    -e '/^last_validation:/,/^  ref_id/ s/status: not_run/status: pass/' \
    -e '/^code_review:/,/^  base_ref/ s/status: not_run/status: pass/' \
    "$d/docs/ai/STATE.yaml" > "$d/s.yaml"
  mv "$d/s.yaml" "$d/docs/ai/STATE.yaml"
  printf '# Fixture item\n' > "$d/docs/issues/CHANGE-0001-fixture.md"
  : > "$d/docs/ai/METRICS.jsonl"
}

# --- TEST-3638 (Spec-AC-05) ---------------------------------------------------
test_3638_append_run_flags() {
  CUR_TEST="TEST-3638"
  log_info "TEST-3638: append-run carries the four fields only when passed; bad values exit 2 writing nothing..."
  local d; d="$(mk_root t3638)"
  local common=(append-run --ref CHANGE-0001 --role Implementation --model claude-sonnet-5-5 --started 2026-07-01T00:00:00Z --tokens-in 1 --tokens-out 1 --tokens-total 2)
  st "$d" "${common[@]}"
  [[ "$EC" == 0 ]] || log_fail "TEST-3638: plain append-run exited $EC: $(cat "$ERR")"
  if qgrep -q -e 'requested_effort' -e 'effort_applied' -e 'cache_read_tokens' -e 'cache_creation_tokens' < "$d/docs/ai/STATE.yaml"; then
    log_fail "TEST-3638: a plain append-run wrote an effort or cache field"
  fi
  st "$d" "${common[@]}" --requested-effort high --effort-applied param --cache-read 7 --cache-creation 9
  [[ "$EC" == 0 ]] || log_fail "TEST-3638: append-run with the four flags exited $EC: $(cat "$ERR")"
  local want
  for want in 'requested_effort: high' 'effort_applied: param' 'cache_read_tokens: 7' 'cache_creation_tokens: 9'; do
    qgrep -q -x -F "          $want" < "$d/docs/ai/STATE.yaml" || log_fail "TEST-3638: STATE lacks '$want'"
  done
  local before after bad
  before="$(cat "$d/docs/ai/STATE.yaml")"
  for bad in '--requested-effort turbo' '--effort-applied maybe' '--cache-read x' '--cache-creation x' '--cache-read -1' '--cache-creation -1'; do
    # shellcheck disable=SC2086
    st "$d" "${common[@]}" $bad
    [[ "$EC" == 2 ]] || log_fail "TEST-3638: '$bad' exited $EC, expected 2"
    qgrep -q 'usage:' < "$ERR" || log_fail "TEST-3638: '$bad' printed no usage line"
    after="$(cat "$d/docs/ai/STATE.yaml")"
    [[ "$before" == "$after" ]] || log_fail "TEST-3638: '$bad' changed STATE"
  done
  local lt=(log-tick --tick 1 --role Implementation --scope CHANGE-0001 --started 2026-07-01T00:00:00Z)
  for bad in '--cache-read -1' '--cache-creation -1'; do
    # shellcheck disable=SC2086
    st "$d" "${lt[@]}" $bad
    [[ "$EC" == 2 ]] || log_fail "TEST-3638: log-tick '$bad' exited $EC, expected 2"
    [[ ! -s "$d/docs/ai/LOOP_TICKS.jsonl" ]] || log_fail "TEST-3638: log-tick '$bad' wrote a tick"
  done
  st "$d" log-tick --tick 1 --role Implementation --scope CHANGE-0001 --started 2026-07-01T00:00:00Z --cache-creation 5
  [[ "$EC" == 0 ]] || log_fail "TEST-3638: log-tick exited $EC: $(cat "$ERR")"
  qgrep -q '"cache_creation_tokens":5' < "$d/docs/ai/LOOP_TICKS.jsonl" || log_fail "TEST-3638: log-tick did not write cache_creation_tokens 5"
  st "$d" log-tick --tick 2 --role Implementation --scope CHANGE-0001 --started 2026-07-01T00:00:00Z
  [[ "$(grep -c cache_creation_tokens "$d/docs/ai/LOOP_TICKS.jsonl" || true)" == 1 ]] || log_fail "TEST-3638: log-tick wrote cache_creation_tokens without the flag"
  log_pass "TEST-3638: four run fields on flag, none without, exit 2 and STATE untouched on bad values, log-tick cache-creation"
}

# --- TEST-3639 (Spec-AC-06) ---------------------------------------------------
test_3639_flush_carries_fields() {
  CUR_TEST="TEST-3639"
  log_info "TEST-3639: metrics-flush carries the four fields into METRICS; a run without them carries none..."
  local d; d="$(mk_root t3639)"
  done_state "$d"
  local common=(append-run --ref CHANGE-0001 --model claude-sonnet-5-5 --tokens-in 10 --tokens-out 5 --tokens-total 15)
  st "$d" "${common[@]}" --role Implementation --started 2026-07-01T00:00:00Z --requested-effort medium --effort-applied overridden --cache-read 70 --cache-creation 90
  [[ "$EC" == 0 ]] || log_fail "TEST-3639: append-run exited $EC: $(cat "$ERR")"
  st "$d" "${common[@]}" --role Planning --started 2026-07-01T00:10:00Z
  [[ "$EC" == 0 ]] || log_fail "TEST-3639: second append-run exited $EC: $(cat "$ERR")"
  flush_d "$d"
  jassert_ledger "$d/docs/ai/METRICS.jsonl" '(() => { const a = o.agent_runs; const i = a.find(r => r.role === "Implementation"), p = a.find(r => r.role === "Planning");
    return i.requested_effort === "medium" && i.effort_applied === "overridden" && i.cache_read_tokens === 70 && i.cache_creation_tokens === 90
      && !("requested_effort" in p) && !("effort_applied" in p) && !("cache_read_tokens" in p) && !("cache_creation_tokens" in p); })()'
  log_pass "TEST-3639: four fields flushed (strings and numbers); absent stays absent"
}

write_effort_ledger() {
  cat > "$1" <<'JSONL'
# fixture ledger
{"date_utc":"2026-07-01","ref_id":"AAA-0001","title":"First","human_time_minutes":{"intake":null,"reviews":null},"agent_runs":[{"role":"Implementation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":1.5,"tokens_total":1000},{"role":"Validation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":null,"tokens_total":400}],"verdict":"PASS"}
{"date_utc":"2026-07-10","ref_id":"AAA-0002","title":"Second","human_time_minutes":{"intake":null,"reviews":null},"agent_runs":[{"role":"Implementation (review round 2)","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":2,"tokens_total":900,"requested_effort":"medium","cache_read_tokens":30,"cache_creation_tokens":10},{"role":"Implementation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":null,"tokens_total":null,"requested_effort":"medium"},{"role":"Validation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":0.5,"tokens_total":500,"requested_effort":"high"}],"verdict":"PASS"}
JSONL
}

# --- TEST-3640 (Spec-AC-07) ---------------------------------------------------
test_3640_by_effort_tables() {
  CUR_TEST="TEST-3640"
  log_info "TEST-3640: metrics-report --by-effort and --split print the exact tables..."
  local d="$TEST_DIR/t3640"; mkdir -p "$d"
  write_effort_ledger "$d/METRICS.jsonl"
  rep "$d/METRICS.jsonl" --by-effort
  [[ "$EC" == 0 ]] || log_fail "TEST-3640: --by-effort exited $EC: $(cat "$TEST_DIR/rep.err")"
  cat > "$d/want1.md" <<'MD'
### By role and requested effort
| role | effort | applied | runs | runs with tokens_total | sum tokens_total | median tokens_total | sum cost USD | sum cache_read | sum cache_creation | runs with cache |
|------|--------|---------|------|------------------------|------------------|---------------------|--------------|----------------|--------------------|-----------------|
| Implementation | medium | unset | 2 | 1 | 900 | 900 | ~$2.00 | 30 | 10 | 1 |
| Implementation | unset | unset | 1 | 1 | 1000 | 1000 | $1.50 | 0 | 0 | 0 |
| Validation | high | unset | 1 | 1 | 500 | 500 | $0.50 | 0 | 0 | 0 |
| Validation | unset | unset | 1 | 1 | 400 | 400 | n/a | 0 | 0 | 0 |
MD
  diff -u "$d/want1.md" "$TEST_DIR/rep.out" > "$d/d1" 2>&1 || log_fail "TEST-3640: --by-effort table differs: $(cat "$d/d1")"
  rep "$d/METRICS.jsonl" --by-effort --split 2026-07-05
  [[ "$EC" == 0 ]] || log_fail "TEST-3640: --split exited $EC: $(cat "$TEST_DIR/rep.err")"
  cat > "$d/want2.md" <<'MD'
### Before 2026-07-05
| role | effort | applied | runs | runs with tokens_total | sum tokens_total | median tokens_total | sum cost USD | sum cache_read | sum cache_creation | runs with cache |
|------|--------|---------|------|------------------------|------------------|---------------------|--------------|----------------|--------------------|-----------------|
| Implementation | unset | unset | 1 | 1 | 1000 | 1000 | $1.50 | 0 | 0 | 0 |
| Validation | unset | unset | 1 | 1 | 400 | 400 | n/a | 0 | 0 | 0 |

### From 2026-07-05
| role | effort | applied | runs | runs with tokens_total | sum tokens_total | median tokens_total | sum cost USD | sum cache_read | sum cache_creation | runs with cache |
|------|--------|---------|------|------------------------|------------------|---------------------|--------------|----------------|--------------------|-----------------|
| Implementation | medium | unset | 2 | 1 | 900 | 900 | ~$2.00 | 30 | 10 | 1 |
| Validation | high | unset | 1 | 1 | 500 | 500 | $0.50 | 0 | 0 | 0 |

### Delta by role
| role | median tokens_total before | median tokens_total from | change |
|------|----------------------------|--------------------------|--------|
| Implementation | 1000 | 900 | -10.0% |
| Validation | 400 | 500 | +25.0% |
MD
  diff -u "$d/want2.md" "$TEST_DIR/rep.out" > "$d/d2" 2>&1 || log_fail "TEST-3640: --split tables differ: $(cat "$d/d2")"
  rep "$d/METRICS.jsonl" --by-effort --split 2026-07-20
  qgrep -q -x -F '| Validation | 450 | n/a | n/a |' < "$TEST_DIR/rep.out" || log_fail "TEST-3640: delta lacks the n/a row: $(cat "$TEST_DIR/rep.out")"
  rep "$d/METRICS.jsonl" --split 2026-07-05
  [[ "$EC" == 2 ]] || log_fail "TEST-3640: --split without --by-effort exited $EC, expected 2"
  log_pass "TEST-3640: exact by-effort, Before/From/Delta tables, one-decimal percent, n/a, split-alone refused"
}

# --- TEST-3641 (Spec-AC-07) ---------------------------------------------------
test_3641_dispatch_to_report() {
  CUR_TEST="TEST-3641"
  log_info "TEST-3641: dispatch effort feeds append-run, flush and the report; default output unchanged..."
  local d; d="$(mk_root t3641)"
  cp "$ROUTING" "$d/.aai/system/MODEL_ROUTING.yaml"
  sed -e '/^last_validation:/,/^  ref_id/ s/status: not_run/status: pass/' "$d/docs/ai/STATE.yaml" > "$d/s0.yaml"
  mv "$d/s0.yaml" "$d/docs/ai/STATE.yaml"
  run_d "$d" claude
  local eff; eff="$(jeval "$OUT" 'o.suggested_effort')"
  [[ "$eff" == high ]] || log_fail "TEST-3641: dispatch suggested_effort is '$eff', expected high for Validation: $(cat "$OUT")"
  done_state "$d"
  st "$d" append-run --ref CHANGE-0001 --role Validation --model claude-sonnet-5-5 --started 2026-07-01T00:00:00Z --tokens-in 10 --tokens-out 5 \
    --tokens-total 15 --verdict pass --requested-effort "$eff" --effort-applied param
  [[ "$EC" == 0 ]] || log_fail "TEST-3641: append-run exited $EC: $(cat "$ERR")"
  flush_d "$d"
  rep "$d/docs/ai/METRICS.jsonl" --by-effort
  [[ "$EC" == 0 ]] || log_fail "TEST-3641: --by-effort exited $EC: $(cat "$TEST_DIR/rep.err")"
  qgrep -q -F '| Validation | high | param | 1 | 1 | 15 |' < "$TEST_DIR/rep.out" || log_fail "TEST-3641: no Validation high row: $(cat "$TEST_DIR/rep.out")"
  # Default output ignores the new fields: byte-identical with them stripped.
  rep "$d/docs/ai/METRICS.jsonl"
  cp "$TEST_DIR/rep.out" "$d/default-with.md"
  if qgrep -q 'requested effort' < "$d/default-with.md"; then log_fail "TEST-3641: default output grew an effort section"; fi
  node -e '
    const fs = require("fs");
    const out = fs.readFileSync(process.argv[1], "utf8").split(/\r?\n/).map(l => {
      if (l.trim() === "" || l.startsWith("#")) return l;
      const o = JSON.parse(l);
      for (const r of o.agent_runs) { delete r.requested_effort; delete r.effort_applied; delete r.cache_read_tokens; delete r.cache_creation_tokens; }
      return JSON.stringify(o);
    }).join("\n");
    fs.writeFileSync(process.argv[2], out);
  ' "$d/docs/ai/METRICS.jsonl" "$d/stripped.jsonl"
  rep "$d/stripped.jsonl"
  cmp -s "$d/default-with.md" "$TEST_DIR/rep.out" || log_fail "TEST-3641: default output changed with the effort fields present"
  log_pass "TEST-3641: dispatch effort -> append-run -> flush -> report row; default output unchanged"
}

# --- TEST-3642 (Spec-AC-08) ---------------------------------------------------
test_3642_canon_wiring() {
  local f
  f="$PROJECT_ROOT/.aai/SKILL_LOOP.prompt.md"
  local t
  for t in 'harness_effort' 'reasoning_effort' 'effort_override' '--requested-effort <suggested_effort>' '--effort-applied <param|not_supported|overridden|direct>' '--cache-creation' 'Agent `effort`' '`not_supported` when `harness_effort` is null'; do
    qgrep -q -F -- "$t" < "$f" || log_fail "TEST-3642: SKILL_LOOP lacks '$t'"
  done
  f="$PROJECT_ROOT/.aai/SUBAGENT_PROTOCOL.md"
  for t in 'cache_creation_input_tokens' '--cache-creation' 'cache_read_input_tokens'; do
    qgrep -q -F -- "$t" < "$f" || log_fail "TEST-3642: SUBAGENT_PROTOCOL lacks '$t'"
  done
  for f in "$PROJECT_ROOT/.aai/ORCHESTRATION_PARALLEL.prompt.md" "$PROJECT_ROOT/.aai/SKILL_SHIP.prompt.md"; do
    qgrep -q -F -- 'harness_effort' < "$f" || log_fail "TEST-3642: ${f##*/} lacks harness_effort"
  done
  local n
  n="$(wc -l < "$PROJECT_ROOT/.aai/ORCHESTRATION.prompt.md")"
  [[ "${n// /}" -le 45 ]] || log_fail "TEST-3642: ORCHESTRATION.prompt.md has $n lines (> 45)"
  log_pass "TEST-3642: canon names the effort knobs, recording flags and cache counts; ORCHESTRATION at ${n// /} lines"
}

# --- TEST-3643 (Spec-AC-09) ---------------------------------------------------
test_3643_payload_prefix_stable() {
  local canon="$PROJECT_ROOT/.aai/scripts/canon.mjs" yaml="$PROJECT_ROOT/.aai/system/CANON.yaml"
  node -e '
    const fs = require("fs");
    const t = fs.readFileSync(process.argv[1], "utf8").split(/\r?\n/);
    let i = t.findIndex(l => l === "roles:"); const out = [];
    for (i++; i < t.length; i++) { const m = /^  ([^:#]+):\s*\S/.exec(t[i]); if (!m) break; out.push(m[1].trim()); }
    process.stdout.write(out.join("\n") + "\n");
  ' "$yaml" > "$TEST_DIR/roles.txt"
  local role count=0
  while IFS= read -r role; do
    [[ -n "$role" ]] || continue
    count=$((count + 1))
    node "$canon" build --role "$role" --ref alpha-ref > "$TEST_DIR/pa.txt" 2> "$TEST_DIR/pa.err" || log_fail "TEST-3643: build $role alpha-ref failed: $(cat "$TEST_DIR/pa.err")"
    node "$canon" build --role "$role" --ref beta-ref > "$TEST_DIR/pb.txt" 2> "$TEST_DIR/pb.err" || log_fail "TEST-3643: build $role beta-ref failed: $(cat "$TEST_DIR/pb.err")"
    node -e '
      const fs = require("fs");
      const [a, b, role] = [fs.readFileSync(process.argv[1], "utf8"), fs.readFileSync(process.argv[2], "utf8"), process.argv[3]];
      const mark = "<<<AAI-CANON-SECTION scope";
      const ia = a.indexOf(mark), ib = b.indexOf(mark);
      const bad = (m) => { console.error(role + ": " + m); process.exit(1); };
      if (ia < 0 || ib < 0) bad("no scope marker");
      if (a.slice(0, ia) !== b.slice(0, ib)) bad("prefix before scope differs between refs");
      if (a === b) bad("payloads identical: ref not reaching the scope section");
      const tail = a.slice(ia + mark.length);
      if (tail.indexOf("<<<AAI-CANON-SECTION") !== -1) bad("a section follows scope");
    ' "$TEST_DIR/pa.txt" "$TEST_DIR/pb.txt" "$role" || log_fail "TEST-3643: prefix/last-section pin broken for '$role'"
  done < "$TEST_DIR/roles.txt"
  [[ "$count" -ge 6 ]] || log_fail "TEST-3643: only $count roles read from CANON.yaml"
  log_pass "TEST-3643: $count roles share every byte before scope across refs; scope is last"
}

# --- evidence digest fixtures (Spec-AC-10..12) --------------------------------
DIGEST="$PROJECT_ROOT/.aai/scripts/evidence-digest.mjs"
APPEND_EVENT="$PROJECT_ROOT/.aai/scripts/append-event.mjs"

# mk_digest_root <name> <dirty|fixed|midride> [<spec status>] — scratch git repo with one fixture spec;
# midride = complete evidence but the second AC row still planned (AC-FLIP DEFERRAL).
mk_digest_root() {
  local d="$TEST_DIR/$1" ev="docs/ai/tdd/fx/green.log"
  rm -rf "$d"
  mkdir -p "$d/docs/specs" "$d/docs/ai/tdd/fx" "$d/tests"
  printf 'GREEN\n' > "$d/docs/ai/tdd/fx/green.log"
  if [[ "$2" == "fixed" || "$2" == "midride" ]]; then
    printf '# TEST-9001\n' > "$d/tests/fx.sh"
  else
    ev="docs/ai/tdd/fx/missing.log"
    printf '# no ids here\n' > "$d/tests/fx.sh"
  fi
  printf '# TEST-9002\n' > "$d/tests/fx2.sh"
  cat > "$d/docs/specs/SPEC-0001-fx.md" <<MD
---
id: SPEC-0001
type: spec
number: 1
status: ${3:-draft}
links:
  pr: []
---

# Fixture spec

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | fixture row | done | $ev | — | n |
| Spec-AC-02 | second row | $( [[ "$2" == "fixed" ]] && echo done || echo planned ) | $( [[ "$2" == "fixed" ]] && echo docs/ai/tdd/fx/green.log || echo — ) | — | n |

## Test Plan

| Test ID | Spec-AC | Type | File path | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-9001 | Spec-AC-01 | unit | tests/fx.sh | fixture | target \`tests/fx.sh\`; \`sed:s/a/b/\` x | pending |
| TEST-9002 | Spec-AC-02 | unit | tests/fx2.sh | fixture | target \`tests/fx2.sh\`; \`sed:s/a/b/\` x | pending |
MD
  (cd "$d" && git init -q . && git add -A \
    && git -c user.email=fx@example.com -c user.name=fx commit -q -m fx) > "$TEST_DIR/git.out" 2>&1 \
    || log_fail "mk_digest_root: git fixture setup failed: $(cat "$TEST_DIR/git.out")"
}

# --- TEST-3644 (Spec-AC-10) ---------------------------------------------------
test_3644_digest_run() {
  [[ -f "$DIGEST" ]] || log_fail "TEST-3644: evidence-digest.mjs missing"
  mk_digest_root dg_dirty dirty
  local rc=0
  env -u AAI_ROLE node "$DIGEST" run --ref fx --spec docs/specs/SPEC-0001-fx.md --root "$TEST_DIR/dg_dirty" > "$TEST_DIR/dg.out" 2> "$TEST_DIR/dg.err" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-3644: dirty digest exited $rc (must exit 0 whatever it finds): $(cat "$TEST_DIR/dg.err")"
  grep -qF 'AC Spec-AC-01 status=done evidence_paths=1 missing=1' "$TEST_DIR/dg.out" || log_fail "TEST-3644: AC line for the missing evidence absent: $(cat "$TEST_DIR/dg.out")"
  grep -qF 'AC Spec-AC-02 status=planned evidence_paths=0 missing=0' "$TEST_DIR/dg.out" || log_fail "TEST-3644: AC line for the dash evidence absent"
  grep -qF 'TEST TEST-9001 ac=Spec-AC-01 file=tests/fx.sh file_exists=yes id_in_file=no' "$TEST_DIR/dg.out" || log_fail "TEST-3644: TEST line absent: $(cat "$TEST_DIR/dg.out")"
  grep -qE '^GATE spec-lint rc=[0-9]+$' "$TEST_DIR/dg.out" || log_fail "TEST-3644: GATE spec-lint line absent"
  grep -qE '^GATE mutation-gate rc=[0-9]+$' "$TEST_DIR/dg.out" || log_fail "TEST-3644: GATE mutation-gate line absent"
  grep -qE '^GATE docs-audit-gate rc=[0-9]+$' "$TEST_DIR/dg.out" || log_fail "TEST-3644: GATE docs-audit-gate line absent"
  grep -qE '^SWEEP ' "$TEST_DIR/dg.out" || log_fail "TEST-3644: SWEEP line absent"
  grep -qE '^DIGEST ref=fx head=[0-9a-f]{40} acs=2 acs_not_done=0 evidence_missing=1 tests_unlocated=1 gates_red=0 gates_absent=0 sweep_owed=0 clean=false$' "$TEST_DIR/dg.out" \
    || log_fail "TEST-3644: dirty DIGEST line wrong: $(cat "$TEST_DIR/dg.out")"
  mk_digest_root dg_fixed fixed
  rc=0
  env -u AAI_ROLE node "$DIGEST" run --ref fx --spec docs/specs/SPEC-0001-fx.md --root "$TEST_DIR/dg_fixed" > "$TEST_DIR/dg2.out" 2> "$TEST_DIR/dg2.err" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-3644: fixed digest exited $rc"
  grep -qE '^DIGEST ref=fx head=[0-9a-f]{40} acs=2 acs_not_done=0 evidence_missing=0 tests_unlocated=0 gates_red=0 gates_absent=0 sweep_owed=0 clean=true$' "$TEST_DIR/dg2.out" \
    || log_fail "TEST-3644: fixed DIGEST line wrong: $(cat "$TEST_DIR/dg2.out") $(cat "$TEST_DIR/dg2.err")"
  # B1: mid-ride (draft spec, planned row, complete evidence) can be clean; the deferral carve is open-status only.
  mk_digest_root dg_mid midride
  env -u AAI_ROLE node "$DIGEST" run --ref fx --spec docs/specs/SPEC-0001-fx.md --root "$TEST_DIR/dg_mid" > "$TEST_DIR/dg3.out" 2> "$TEST_DIR/dg3.err" || log_fail "TEST-3644: midride digest exited non-zero"
  grep -qE '^GATE docs-audit-gate rc=1$' "$TEST_DIR/dg3.out" || log_fail "TEST-3644: midride fixture must make the raw docs-audit gate fail on the planned row: $(cat "$TEST_DIR/dg3.out")"
  grep -qE '^DIGEST ref=fx head=[0-9a-f]{40} acs=2 acs_not_done=0 evidence_missing=0 tests_unlocated=0 gates_red=0 gates_absent=0 sweep_owed=0 clean=true$' "$TEST_DIR/dg3.out" \
    || log_fail "TEST-3644: mid-ride digest with only planned rows must be clean: $(cat "$TEST_DIR/dg3.out")"
  mk_digest_root dg_midimpl midride implementing
  env -u AAI_ROLE node "$DIGEST" run --ref fx --spec docs/specs/SPEC-0001-fx.md --root "$TEST_DIR/dg_midimpl" > "$TEST_DIR/dg3.out" 2>/dev/null
  # spec-lint objects to this fixture at implementing, so its one red gate is spec-lint; the planned row must not add a second.
  grep -qE '^GATE spec-lint rc=[1-9]' "$TEST_DIR/dg3.out" && grep -qE 'acs_not_done=0 .*gates_red=1 ' "$TEST_DIR/dg3.out" \
    || log_fail "TEST-3644: implementing status must carve the planned row too: $(cat "$TEST_DIR/dg3.out")"
  mk_digest_root dg_midgone midride done
  env -u AAI_ROLE node "$DIGEST" run --ref fx --spec docs/specs/SPEC-0001-fx.md --root "$TEST_DIR/dg_midgone" > "$TEST_DIR/dg3.out" 2>/dev/null
  grep -qE 'acs_not_done=1 .*gates_red=[1-9][0-9]* .*clean=false$' "$TEST_DIR/dg3.out" || log_fail "TEST-3644: a done spec's planned row must count (no carve): $(cat "$TEST_DIR/dg3.out")"
  rc=0
  env -u AAI_ROLE node "$DIGEST" run --root "$TEST_DIR/dg_fixed" > /dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 2 ]] || log_fail "TEST-3644: run without --ref must exit 2, got $rc"
  rc=0
  env -u AAI_ROLE node "$DIGEST" run --ref fx --spec docs/specs/NOPE.md --root "$TEST_DIR/dg_fixed" > /dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "TEST-3644: unreadable spec must exit 3, got $rc"
  log_pass "TEST-3644: digest prints AC, TEST, GATE, SWEEP and DIGEST lines; clean only when all six counts are 0; exit 0"
}

# digest_record <root> — run the digest with --record, output into dg.out.
digest_record() {
  env -u AAI_ROLE node "$DIGEST" run --ref fx --spec docs/specs/SPEC-0001-fx.md --root "$1" --record > "$TEST_DIR/dgr.out" 2> "$TEST_DIR/dgr.err" \
    || log_fail "TEST-3645: digest --record exited non-zero: $(cat "$TEST_DIR/dgr.err")"
}

# --- TEST-3645 (Spec-AC-11) ---------------------------------------------------
test_3645_digest_record() {
  [[ -f "$DIGEST" ]] || log_fail "TEST-3645: evidence-digest.mjs missing"
  local d="$TEST_DIR/dg_rec" head
  mk_digest_root dg_rec dirty
  head="$(git -C "$d" rev-parse HEAD)"
  digest_record "$d"
  grep -qF 'NOTE evidence_digest off; nothing recorded' "$TEST_DIR/dgr.out" || log_fail "TEST-3645: no-dial NOTE absent: $(cat "$TEST_DIR/dgr.out")"
  [[ ! -e "$d/docs/ai/EVENTS.jsonl" ]] || log_fail "TEST-3645: EVENTS written with no dial key"
  printf 'evidence_digest: maybe\n' > "$d/docs/ai/docs-audit.yaml"
  digest_record "$d"
  grep -qF 'NOTE evidence_digest off; nothing recorded' "$TEST_DIR/dgr.out" || log_fail "TEST-3645: maybe must behave as off"
  grep -qF '"maybe"' "$TEST_DIR/dgr.out" "$TEST_DIR/dgr.err" || log_fail "TEST-3645: invalid dial value not named in a NOTE"
  [[ ! -e "$d/docs/ai/EVENTS.jsonl" ]] || log_fail "TEST-3645: EVENTS written for dial maybe"
  printf '# comment\nevidence_digest: shadow\n' > "$d/docs/ai/docs-audit.yaml"
  digest_record "$d"
  [[ -f "$d/docs/ai/EVENTS.jsonl" ]] || log_fail "TEST-3645: shadow wrote no EVENTS"
  printf 'evidence_digest: on\n' > "$d/docs/ai/docs-audit.yaml"
  digest_record "$d"
  node -e '
    const lines = require("fs").readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean).map(JSON.parse);
    const head = process.argv[2];
    if (lines.length !== 2) { console.error("want 2 lines, got " + lines.length); process.exit(1); }
    for (const e of lines) {
      if (e.event !== "evidence_digest" || e.ref !== "fx") { console.error("bad event " + JSON.stringify(e)); process.exit(1); }
      if (e.payload.head !== head || e.payload.clean !== false || !Number.isInteger(e.payload.flags) || e.payload.flags < 1) { console.error("bad payload " + JSON.stringify(e)); process.exit(1); }
    }
  ' "$d/docs/ai/EVENTS.jsonl" "$head" || log_fail "TEST-3645: recorded evidence_digest lines are wrong"
  # append-event refusals: nothing written, exit 1
  local r="$TEST_DIR/dg_ref" rc bad
  mkdir -p "$r/docs/ai"
  for bad in "--head abc --clean true --flags 0" \
             "--head $head --clean yes --flags 0" \
             "--head $head --clean true --flags x" \
             "--head ${head}0 --clean true --flags 0" \
             "--head $head --clean true --flags -1"; do
    rc=0
    # shellcheck disable=SC2086
    (cd "$r" && env -u AAI_ROLE node "$APPEND_EVENT" --event evidence_digest --ref fx $bad) > "$TEST_DIR/ae.out" 2> "$TEST_DIR/ae.err" || rc=$?
    [[ "$rc" -eq 1 ]] || log_fail "TEST-3645: append-event '$bad' exited $rc, want 1"
    [[ ! -e "$r/docs/ai/EVENTS.jsonl" ]] || log_fail "TEST-3645: append-event '$bad' wrote a line"
  done
  rc=0
  (cd "$r" && env -u AAI_ROLE node "$APPEND_EVENT" --event evidence_digest --ref fx --head "$head" --clean false --flags 3) > "$TEST_DIR/ae.out" 2> "$TEST_DIR/ae.err" || rc=$?
  [[ "$rc" -eq 0 && -f "$r/docs/ai/EVENTS.jsonl" ]] || log_fail "TEST-3645: a well-formed evidence_digest was refused: $(cat "$TEST_DIR/ae.err")"
  log_pass "TEST-3645: --record writes under shadow and on only; off, absent and invalid dials write nothing; append-event refuses malformed fields"
}

# gen_pairs <dir> <pairs> <refs> [<clean_fail_index>] [<clean true|false>] — EVENTS via the real
# append-event: <pairs> digests, each followed by a validation check_verdict.
gen_pairs() {
  local d="$1" n="$2" refs="$3" cf="${4:-0}" i head ref clean st cl="${5:-true}"
  mkdir -p "$d/docs/ai"
  for ((i = 1; i <= n; i++)); do
    head="$(printf '%040x' "$i")"
    ref="ride-$((i % refs))"
    clean="$cl"; st=pass
    if [[ "$i" -eq "$cf" ]]; then st=fail; fi
    (cd "$d" && env -u AAI_ROLE node "$APPEND_EVENT" --event evidence_digest --ref "$ref" --head "$head" --clean "$clean" --flags "$([[ "$clean" == true ]] && echo 0 || echo 3)" \
      && env -u AAI_ROLE node "$APPEND_EVENT" --event check_verdict --ref "$ref" --role validation --head "$head" --status "$st") > /dev/null 2>> "$TEST_DIR/gen.err" \
      || log_fail "TEST-3646: fixture append failed: $(cat "$TEST_DIR/gen.err")"
  done
}

# score_of <dir> — print the score output of <dir>/docs/ai/EVENTS.jsonl.
score_of() {
  env -u AAI_ROLE node "$DIGEST" score --events "$1/docs/ai/EVENTS.jsonl" > "$TEST_DIR/sc.out" 2> "$TEST_DIR/sc.err" \
    || log_fail "TEST-3646: score exited non-zero: $(cat "$TEST_DIR/sc.err")"
}

# --- TEST-3646 (Spec-AC-12) ---------------------------------------------------
test_3646_digest_score() {
  [[ -f "$DIGEST" ]] || log_fail "TEST-3646: evidence-digest.mjs missing"
  local d="$TEST_DIR/sc_mix" h1 h2 h3 h4
  h1="$(printf '%040x' 901)"; h2="$(printf '%040x' 902)"; h3="$(printf '%040x' 903)"; h4="$(printf '%040x' 904)"
  mkdir -p "$d/docs/ai"
  (cd "$d" && env -u AAI_ROLE bash -c '
    ae() { node "$0" "$@"; }
    ae --event evidence_digest --ref a --head '"$h1"' --clean true --flags 0
    ae --event evidence_digest --ref a --head '"$h2"' --clean false --flags 2
    ae --event evidence_digest --ref a --head '"$h3"' --clean false --flags 1
    ae --event evidence_digest --ref a --head '"$h4"' --clean true --flags 0
    ae --event check_verdict --ref b --role validation --head '"$h4"' --status fail
    ae --event check_verdict --ref a --role code_review --head '"$h4"' --status fail
    ae --event check_verdict --ref a --role validation --head '"$h1"' --status pass
    ae --event check_verdict --ref a --role validation --head '"$h2"' --status fail
    ae --event check_verdict --ref a --role validation --head '"$h3"' --status pass
  ' "$APPEND_EVENT") > /dev/null 2> "$TEST_DIR/gen.err" || log_fail "TEST-3646: mixed fixture failed: $(cat "$TEST_DIR/gen.err")"
  score_of "$d"
  grep -qxF 'SCORE pairs=3 rides=1 clean_pass=1 clean_fail=0 flagged_pass=1 flagged_fail=1 unpaired=1' "$TEST_DIR/sc.out" \
    || log_fail "TEST-3646: mixed SCORE line wrong: $(cat "$TEST_DIR/sc.out")"
  grep -qxF 'PROMOTION not-eligible reason=min-pairs' "$TEST_DIR/sc.out" || log_fail "TEST-3646: mixed PROMOTION wrong: $(cat "$TEST_DIR/sc.out")"
  env -u AAI_ROLE node "$DIGEST" score --events "$d/docs/ai/EVENTS.jsonl" --json > "$TEST_DIR/sc.json" 2> /dev/null || log_fail "TEST-3646: score --json failed"
  node -e 'const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); if (j.pairs !== 3 || j.promotion !== "not-eligible") process.exit(1)' "$TEST_DIR/sc.json" \
    || log_fail "TEST-3646: score --json shape wrong: $(cat "$TEST_DIR/sc.json")"
  : > "$TEST_DIR/gen.err"
  gen_pairs "$TEST_DIR/sc_ok" 20 5
  score_of "$TEST_DIR/sc_ok"
  grep -qxF 'SCORE pairs=20 rides=5 clean_pass=20 clean_fail=0 flagged_pass=0 flagged_fail=0 unpaired=0' "$TEST_DIR/sc.out" || log_fail "TEST-3646: 20-pair SCORE wrong: $(cat "$TEST_DIR/sc.out")"
  grep -qxF 'PROMOTION eligible reason=ok' "$TEST_DIR/sc.out" || log_fail "TEST-3646: 20 pairs over 5 refs must be eligible: $(cat "$TEST_DIR/sc.out")"
  gen_pairs "$TEST_DIR/sc_19" 19 5
  score_of "$TEST_DIR/sc_19"
  grep -qxF 'PROMOTION not-eligible reason=min-pairs' "$TEST_DIR/sc.out" || log_fail "TEST-3646: 19 pairs must be min-pairs: $(cat "$TEST_DIR/sc.out")"
  gen_pairs "$TEST_DIR/sc_4r" 20 4
  score_of "$TEST_DIR/sc_4r"
  grep -qxF 'PROMOTION not-eligible reason=min-rides' "$TEST_DIR/sc.out" || log_fail "TEST-3646: 4 refs must be min-rides: $(cat "$TEST_DIR/sc.out")"
  gen_pairs "$TEST_DIR/sc_cf" 20 5 7
  score_of "$TEST_DIR/sc_cf"
  grep -qxF 'PROMOTION not-eligible reason=clean-fail' "$TEST_DIR/sc.out" || log_fail "TEST-3646: one clean_fail must block: $(cat "$TEST_DIR/sc.out")"
  # B1: 20 flagged-only pairs over 5 refs prove nothing; promotion counts clean pairs.
  gen_pairs "$TEST_DIR/sc_flag" 20 5 0 false
  score_of "$TEST_DIR/sc_flag"
  grep -qxF 'SCORE pairs=20 rides=5 clean_pass=0 clean_fail=0 flagged_pass=20 flagged_fail=0 unpaired=0' "$TEST_DIR/sc.out" || log_fail "TEST-3646: flagged SCORE wrong: $(cat "$TEST_DIR/sc.out")"
  grep -qxF 'PROMOTION not-eligible reason=min-pairs' "$TEST_DIR/sc.out" || log_fail "TEST-3646: flagged-only pairs must not make promotion eligible: $(cat "$TEST_DIR/sc.out")"
  env -u AAI_ROLE node "$DIGEST" score --events "$TEST_DIR/nope/EVENTS.jsonl" > "$TEST_DIR/sc.out" 2> /dev/null || log_fail "TEST-3646: score on an absent EVENTS file must exit 0"
  grep -qxF 'SCORE pairs=0 rides=0 clean_pass=0 clean_fail=0 flagged_pass=0 flagged_fail=0 unpaired=0' "$TEST_DIR/sc.out" || log_fail "TEST-3646: absent-file SCORE wrong"
  grep -qxF 'PROMOTION not-eligible reason=min-pairs' "$TEST_DIR/sc.out" || log_fail "TEST-3646: absent-file PROMOTION wrong"
  log_pass "TEST-3646: score pairs digests with validation verdicts by ref and head; eligible only at 20 pairs, 5 refs, 0 clean_fail"
}

# --- TEST-3647 (Spec-AC-12) ---------------------------------------------------
test_3647_validation_rule() {
  local v="$PROJECT_ROOT/.aai/VALIDATION.prompt.md" y="$PROJECT_ROOT/docs/ai/docs-audit.yaml"
  grep -qF 'evidence-digest.mjs run' "$v" || log_fail "TEST-3647: VALIDATION does not name evidence-digest.mjs run"
  grep -qF -- '--record' "$v" || log_fail "TEST-3647: VALIDATION does not name --record"
  node -e '
    const t = require("fs").readFileSync(process.argv[1], "utf8");
    const i = t.indexOf("evidence-digest.mjs run");
    const w = t.slice(i, i + 900);
    for (const k of ["`off`", "`shadow`", "`on`", "never replaces", "sweep plan", "after the round", "sweep, before the verdict"]) {
      if (!w.includes(k)) { console.error("rule window lacks " + k); process.exit(1); }
    }
  ' "$v" || log_fail "TEST-3647: VALIDATION rule lacks the three dial values or the never-replaces clause"
  grep -qxF 'evidence_digest: shadow' "$y" || log_fail "TEST-3647: docs/ai/docs-audit.yaml lacks column-0 evidence_digest: shadow"
  grep -qF "'off'" "$DIGEST" || log_fail "TEST-3647: code default off not visible in evidence-digest.mjs"
  log_pass "TEST-3647: VALIDATION states the off, shadow and on rules; this repo sets shadow; code default is off"
}

# --- TEST-3648 (Spec-AC-13) ---------------------------------------------------
test_3648_wiring_pins() {
  local ledger="$PROJECT_ROOT/tests/skills/lib/prompt-diet-ledger.sh" n out rc f
  node -e '
    const t = require("fs").readFileSync(process.argv[1], "utf8");
    const core = t.split(/^core:/m)[1] || "";
    const sect = core.split(/^[a-z_]+:/m)[0];
    if (!sect.includes("  - .aai/scripts/evidence-digest.mjs")) process.exit(1);
  ' "$PROJECT_ROOT/.aai/system/PROFILES.yaml" || log_fail "TEST-3648: evidence-digest.mjs is not under PROFILES core"
  out="$(printf '%s\n' '.aai/scripts/evidence-digest.mjs' | env -u AAI_ROLE node "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" --files-from - --repo-root "$PROJECT_ROOT" 2>&1)" || log_fail "TEST-3648: select-suites failed"
  grep -qF 'SELECTED aai-model-effort reason=.aai/scripts/evidence-digest.mjs' <<< "$out" || log_fail "TEST-3648: evidence-digest.mjs does not select aai-model-effort: $out"
  grep -qE '^aai-model-effort[[:space:]]+[0-9]+$' "$PROJECT_ROOT/tests/skills/suite-weights.tsv" || log_fail "TEST-3648: suite-weights.tsv has no aai-model-effort row"
  n="$(grep -c ' model-effort-routing ' "$ledger" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-3648: $n ledger lines name model-effort-routing, expected exactly 1"
  grep -qE '^JUSTIFIED_ADDITIONS\+=\( "[0-9]+ model-effort-routing ' "$ledger" || log_fail "TEST-3648: the model-effort-routing entry is not a positive ledger credit"
  rc=0; out="$(env -u AAI_ROLE bash "$PROJECT_ROOT/tests/skills/test-aai-prompt-diet.sh" test_010_audit_and_reduction 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-3648: prompt-diet TEST-010 exited $rc"
  [[ "$out" == *'headroom 0/2048'* ]] || log_fail "TEST-3648: TEST-010 headroom is not 0/2048"
  rc=0; env -u AAI_ROLE bash "$PROJECT_ROOT/tests/skills/test-aai-prompt-diet.sh" test_012_growth_sum_matches_ledger > /dev/null 2>&1 || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-3648: prompt-diet TEST-012 exited $rc"
  for f in "test-aai-pr-preflight.sh test_008" "test-aai-legacy-migrations.sh test_3398_diet" "test-aai-retired-loop-runner.sh test_3410_diet"; do
    rc=0; env -u AAI_ROLE bash "$PROJECT_ROOT/tests/skills/${f%% *}" "${f##* }" > /dev/null 2>&1 || rc=$?
    [[ "$rc" == 0 ]] || log_fail "TEST-3648: ${f%% *} ${f##* } exited $rc"
  done
  log_pass "TEST-3648: PROFILES core, suite-map selection, weights row and the ledger companion pins agree with the model-effort-routing entry"
}

# --- TEST-3649 (Spec-AC-14) ---------------------------------------------------
test_3649_changelog_entry() {
  local cl="$PROJECT_ROOT/CHANGELOG.md" cut="$PROJECT_ROOT/.aai/scripts/release-cut.mjs" rolled bare
  bare="$(grep -c '^## \[unreleased\]$' "$cl" || true)"
  [[ "$bare" == 1 ]] || log_fail "TEST-3649: $bare bare unreleased scaffolds, expected exactly 1"
  rolled="$TEST_DIR/CHANGELOG.rolled.md"
  local ran=0
  cp "$cl" "$rolled"
  # Release-tolerant: after a real roll the entry already sits under '## [vYYYY.MM.DD] —'; roll only while an unreleased entry exists.
  if grep -qE '^## \[unreleased\] — .*per-role effort tier' "$cl"; then
    ran=1
    env -u AAI_ROLE node "$cut" roll --file "$rolled" --version v2099.01.01 > "$TEST_DIR/roll.out" 2>&1 || log_fail "TEST-3649: the release parser refused the file: $(cat "$TEST_DIR/roll.out")"
  fi
  node -e '
    const fs = require("fs");
    const check = (file, headRe, label) => {
      const t = fs.readFileSync(file, "utf8").split("\n");
      const idx = [];
      t.forEach((l, i) => { if (headRe.test(l) && /per-role effort tier/.test(l)) idx.push(i); });
      if (idx.length !== 1) { console.error(label + ": " + idx.length + " entries name the per-role effort tier, expected 1"); process.exit(1); }
      let end = t.length;
      for (let j = idx[0] + 1; j < t.length; j++) if (/^## \[/.test(t[j])) { end = j; break; }
      const body = t.slice(idx[0], end).join("\n");
      for (const k of ["harness_effort", "requested_effort", "effort_applied", "cache_read_tokens", "--by-effort", "--split", "evidence-digest.mjs", "shadow", "CLAUDE_CODE_EFFORT_LEVEL", "`default` resolves null silently", "`log-tick` gains `--cache-creation`", "20 clean digests"]) {
        if (!body.includes(k)) { console.error(label + ": entry lacks " + k); process.exit(1); }
      }
    };
    check(process.argv[1], /^## \[(unreleased|v[0-9][^\]]*)\] — /, "live");
    // When the rehearsal roll ran, the rolled copy must carry the entry under the version heading.
    check(process.argv[2], process.argv[3] === "1" ? /^## \[v2099\.01\.01\] — / : /^## \[(unreleased|v[0-9][^\]]*)\] — /, "rolled");
  ' "$cl" "$rolled" "$ran" || log_fail "TEST-3649: the CHANGELOG entry is missing, duplicated or incomplete"
  log_pass "TEST-3649: one bare scaffold, one effort entry that survives the release roll, parser accepts the file"
}

# --- TEST-3790 (spec-effort-direct-append Spec-AC-01) ------------------------
test_3790_direct_value() {
  CUR_TEST="TEST-3790"
  log_info "TEST-3790: append-run takes --effort-applied direct, with and without a requested effort; flush carries it..."
  local d; d="$(mk_root t3790)"
  done_state "$d"
  local common=(append-run --ref CHANGE-0001 --model claude-sonnet-5-5 --tokens-in 10 --tokens-out 5 --tokens-total 15)
  st "$d" "${common[@]}" --role Implementation --started 2026-07-01T00:00:00Z --effort-applied direct --requested-effort high
  [[ "$EC" == 0 ]] || log_fail "TEST-3790: append-run with direct and high exited $EC: $(cat "$ERR")"
  st "$d" "${common[@]}" --role Planning --started 2026-07-01T00:10:00Z --effort-applied direct
  [[ "$EC" == 0 ]] || log_fail "TEST-3790: append-run with direct alone exited $EC: $(cat "$ERR")"
  local before after
  before="$(cat "$d/docs/ai/STATE.yaml")"
  st "$d" "${common[@]}" --role Planning --started 2026-07-01T00:20:00Z --effort-applied maybe
  [[ "$EC" == 2 ]] || log_fail "TEST-3790: --effort-applied maybe exited $EC, expected 2"
  after="$(cat "$d/docs/ai/STATE.yaml")"
  [[ "$before" == "$after" ]] || log_fail "TEST-3790: an out-of-set value changed STATE"
  flush_d "$d"
  jassert_ledger "$d/docs/ai/METRICS.jsonl" '(() => { const a = o.agent_runs; const i = a.find(r => r.role === "Implementation"), p = a.find(r => r.role === "Planning");
    return a.length === 2 && i.effort_applied === "direct" && i.requested_effort === "high"
      && p.effort_applied === "direct" && !("requested_effort" in p); })()'
  log_pass "TEST-3790: direct recorded with and without a requested effort, flushed; out-of-set still refused"
}

# --- TEST-3791 (spec-effort-direct-append Spec-AC-02) ------------------------
test_3791_applied_column() {
  CUR_TEST="TEST-3791"
  log_info "TEST-3791: --by-effort keeps direct, not_supported and param runs apart from history..."
  local d="$TEST_DIR/t3791"; mkdir -p "$d"
  cat > "$d/METRICS.jsonl" <<'JSONL'
{"date_utc":"2026-07-01","ref_id":"AAA-0001","title":"History","human_time_minutes":{"intake":null,"reviews":null},"agent_runs":[{"role":"Implementation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":1.5,"tokens_total":1000},{"role":"Validation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":null,"tokens_total":400}],"verdict":"PASS"}
{"date_utc":"2026-07-10","ref_id":"AAA-0002","title":"After","human_time_minutes":{"intake":null,"reviews":null},"agent_runs":[{"role":"Validation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":0.5,"tokens_total":500,"requested_effort":"high","effort_applied":"param"},{"role":"Validation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":null,"tokens_total":300,"requested_effort":"high","effort_applied":"not_supported"},{"role":"Validation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":null,"tokens_total":200,"requested_effort":"high","effort_applied":"direct"},{"role":"Validation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":null,"tokens_total":100,"effort_applied":"direct"},{"role":"Implementation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":null,"tokens_total":900,"effort_applied":"not_supported"},{"role":"Implementation","model_id":"claude-sonnet-5-5","tokens_in":null,"tokens_out":null,"cost_usd":null,"tokens_total":700,"requested_effort":"medium","effort_applied":"overridden"}],"verdict":"PASS"}
JSONL
  rep "$d/METRICS.jsonl" --by-effort
  [[ "$EC" == 0 ]] || log_fail "TEST-3791: --by-effort exited $EC: $(cat "$TEST_DIR/rep.err")"
  cat > "$d/want1.md" <<'MD'
### By role and requested effort
| role | effort | applied | runs | runs with tokens_total | sum tokens_total | median tokens_total | sum cost USD | sum cache_read | sum cache_creation | runs with cache |
|------|--------|---------|------|------------------------|------------------|---------------------|--------------|----------------|--------------------|-----------------|
| Implementation | medium | overridden | 1 | 1 | 700 | 700 | n/a | 0 | 0 | 0 |
| Implementation | unset | not_supported | 1 | 1 | 900 | 900 | n/a | 0 | 0 | 0 |
| Implementation | unset | unset | 1 | 1 | 1000 | 1000 | $1.50 | 0 | 0 | 0 |
| Validation | high | param | 1 | 1 | 500 | 500 | $0.50 | 0 | 0 | 0 |
| Validation | high | not_supported | 1 | 1 | 300 | 300 | n/a | 0 | 0 | 0 |
| Validation | high | direct | 1 | 1 | 200 | 200 | n/a | 0 | 0 | 0 |
| Validation | unset | direct | 1 | 1 | 100 | 100 | n/a | 0 | 0 | 0 |
| Validation | unset | unset | 1 | 1 | 400 | 400 | n/a | 0 | 0 | 0 |
MD
  diff -u "$d/want1.md" "$TEST_DIR/rep.out" > "$d/d1" 2>&1 || log_fail "TEST-3791: --by-effort table differs: $(cat "$d/d1")"
  rep "$d/METRICS.jsonl" --by-effort --split 2026-07-05
  [[ "$EC" == 0 ]] || log_fail "TEST-3791: --split exited $EC: $(cat "$TEST_DIR/rep.err")"
  qgrep -q -x -F '| Validation | unset | unset | 1 | 1 | 400 | 400 | n/a | 0 | 0 | 0 |' < "$TEST_DIR/rep.out" || log_fail "TEST-3791: Before lacks the history row: $(cat "$TEST_DIR/rep.out")"
  qgrep -q -x -F '| Validation | unset | direct | 1 | 1 | 100 | 100 | n/a | 0 | 0 | 0 |' < "$TEST_DIR/rep.out" || log_fail "TEST-3791: From lacks the direct row: $(cat "$TEST_DIR/rep.out")"
  [[ "$(grep -c -x -F '| role | effort | applied | runs | runs with tokens_total | sum tokens_total | median tokens_total | sum cost USD | sum cache_read | sum cache_creation | runs with cache |' "$TEST_DIR/rep.out" || true)" == 2 ]] \
    || log_fail "TEST-3791: --split lacks the applied column in Before and From: $(cat "$TEST_DIR/rep.out")"
  # Negative control: a ledger with no effort fields prints applied unset only.
  head -n 1 "$d/METRICS.jsonl" > "$d/history.jsonl"
  rep "$d/history.jsonl" --by-effort
  [[ "$EC" == 0 ]] || log_fail "TEST-3791: history-only --by-effort exited $EC"
  local rows
  rows="$(grep -c '^| [A-Z]' "$TEST_DIR/rep.out" || true)"
  [[ "$rows" == 2 && "$(grep -c '^| [A-Z][a-z]* | unset | unset |' "$TEST_DIR/rep.out" || true)" == 2 ]] \
    || log_fail "TEST-3791: history-only ledger printed a row with an applied value: $(cat "$TEST_DIR/rep.out")"
  log_pass "TEST-3791: applied column; direct, not_supported, overridden and param rows apart from unset history"
}

# --- TEST-3792 (spec-effort-direct-append Spec-AC-03) ------------------------
test_3792_role_common_direct_append() {
  CUR_TEST="TEST-3792"
  log_info "TEST-3792: the ROLE_COMMON direct-append command, run as written, records direct and the requested effort..."
  local d; d="$(mk_root t3792)"
  done_state "$d"
  node -e '
    const t = require("fs").readFileSync(process.argv[1], "utf8").split(/\r?\n/);
    const i = t.findIndex(l => l.startsWith("  node .aai/scripts/state.mjs append-run "));
    if (i < 0) { console.error("no append-run command in ROLE_COMMON.md"); process.exit(1); }
    let cmd = "", j = i;
    for (;; j++) { const l = t[j]; cmd += " " + l.replace(/\\$/, ""); if (!/\\$/.test(l)) break; }
    cmd = cmd.replace("node .aai/scripts/state.mjs", "")
      .replace("<REF-ID>", "CHANGE-0001").replace("<ThisRole>", "Remediation")
      .replace("<your model identifier>", "claude-sonnet-5-5").replace("<started_utc>", "2026-07-01T00:00:00Z")
      .replace("<pass|fail|none>", "none")
      .replace(/\[(--requested-effort) <[^>]*>\]/, "$1 high")
      .replace(/\[[^\]]*\]/g, "");
    if (/[<>\[\]]/.test(cmd)) { console.error("unfilled placeholder in: " + cmd); process.exit(1); }
    process.stdout.write(cmd.trim().split(/\s+/).join("\n") + "\n");
  ' "$PROJECT_ROOT/.aai/ROLE_COMMON.md" > "$d/cmd.txt" || log_fail "TEST-3792: could not extract the ROLE_COMMON command"
  local args=() a
  while IFS= read -r a; do args+=("$a"); done < "$d/cmd.txt"
  st "$d" "${args[@]}"
  [[ "$EC" == 0 ]] || log_fail "TEST-3792: the ROLE_COMMON command exited $EC: $(cat "$ERR")"
  flush_d "$d"
  jassert_ledger "$d/docs/ai/METRICS.jsonl" '(() => { const r = o.agent_runs.find(x => x.role === "Remediation");
    return !!r && r.effort_applied === "direct" && r.requested_effort === "high"; })()'
  rep "$d/docs/ai/METRICS.jsonl" --by-effort
  qgrep -q -F '| Remediation | high | direct | 1 |' < "$TEST_DIR/rep.out" || log_fail "TEST-3792: no Remediation high direct row: $(cat "$TEST_DIR/rep.out")"
  qgrep -q -F -- '--effort-applied <param|not_supported|overridden|direct>' < "$PROJECT_ROOT/.aai/SKILL_LOOP.prompt.md" \
    || log_fail "TEST-3792: SKILL_LOOP step 4 does not name direct"
  qgrep -q -F -- '`direct` when the role ran in this session, else `not_supported` when `harness_effort` is null' < "$PROJECT_ROOT/.aai/SKILL_LOOP.prompt.md" \
    || log_fail "TEST-3792: SKILL_LOOP step 4 does not give direct precedence over not_supported"
  log_pass "TEST-3792: canon command -> state.mjs -> flush -> report row Remediation high direct; SKILL_LOOP names direct"
}

# --- TEST-3793 (spec-effort-direct-append Spec-AC-04) ------------------------
test_3793_docs_entry() {
  CUR_TEST="TEST-3793"
  local cl="$PROJECT_ROOT/CHANGELOG.md" doc="$PROJECT_ROOT/docs/product/telemetry.md" n
  n="$(grep -c -E '^## \[(unreleased|v[0-9][^]]*)\] — fix: a directly executed role records how its effort was applied' "$cl" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-3793: $n CHANGELOG headings for this fix, expected 1"
  node -e '
    const t = require("fs").readFileSync(process.argv[1], "utf8").split("\n");
    const i = t.findIndex(l => /— fix: a directly executed role records how its effort was applied/.test(l));
    let e = t.length; for (let j = i + 1; j < t.length; j++) if (/^## \[/.test(t[j])) { e = j; break; }
    const body = t.slice(i, e).join("\n");
    for (const k of ["--effort-applied direct", "applied", "--by-effort", "unset"]) if (!body.includes(k)) { console.error("entry lacks " + k); process.exit(1); }
  ' "$cl" || log_fail "TEST-3793: the CHANGELOG entry is incomplete"
  qgrep -q -F -- '--effort-applied direct' < "$doc" || log_fail "TEST-3793: telemetry.md does not name --effort-applied direct"
  qgrep -q -F -- '`applied` column' < "$doc" || log_fail "TEST-3793: telemetry.md does not name the applied column"
  log_pass "TEST-3793: one CHANGELOG entry and the product doc name direct and the applied column"
}

# --- TEST-9848 (spec-untrue-reports Spec-AC-07) --------------------------------
test_9848_absent_gate_is_not_clean() {
  local copy="$TEST_DIR/t9848-scripts" want
  mk_digest_root dg_absent fixed
  mkdir -p "$copy/.aai"
  cp -R "$PROJECT_ROOT/.aai/scripts" "$copy/.aai/scripts" || log_fail "TEST-9848: cannot copy the scripts"
  env -u AAI_ROLE node "$copy/.aai/scripts/evidence-digest.mjs" run --ref fx --spec docs/specs/SPEC-0001-fx.md --root "$TEST_DIR/dg_absent" > "$TEST_DIR/dg9848.out" 2>&1 \
    || log_fail "TEST-9848: the digest of the full copy failed: $(cat "$TEST_DIR/dg9848.out")"
  want='gates_red=0 gates_absent=0 sweep_owed=0 clean=true'
  grep -qF "$want" "$TEST_DIR/dg9848.out" || log_fail "TEST-9848: all gates present must read '$want': $(cat "$TEST_DIR/dg9848.out")"
  rm -f "$copy/.aai/scripts/mutation-gate.mjs"
  env -u AAI_ROLE node "$copy/.aai/scripts/evidence-digest.mjs" run --ref fx --spec docs/specs/SPEC-0001-fx.md --root "$TEST_DIR/dg_absent" > "$TEST_DIR/dg9848.out" 2>&1 \
    || log_fail "TEST-9848: the digest without a gate failed: $(cat "$TEST_DIR/dg9848.out")"
  grep -qxF 'GATE mutation-gate rc=absent' "$TEST_DIR/dg9848.out" || log_fail "TEST-9848: the absent gate must be named: $(cat "$TEST_DIR/dg9848.out")"
  want='gates_red=0 gates_absent=1 sweep_owed=0 clean=false'
  grep -qF "$want" "$TEST_DIR/dg9848.out" || log_fail "TEST-9848: one absent gate must read '$want': $(cat "$TEST_DIR/dg9848.out")"
  log_pass "TEST-9848: a digest with an absent gate is not clean, and the absent gate is not red"
}

main() {
  check_deps
  test_3633_shipped_effort_table
  test_3634_closed_vocabulary
  test_3635_harness_effort
  test_3636_params_headers
  test_3637_effort_override
  test_3638_append_run_flags
  test_3639_flush_carries_fields
  test_3640_by_effort_tables
  test_3641_dispatch_to_report
  test_3642_canon_wiring
  test_3643_payload_prefix_stable
  test_3644_digest_run
  test_3645_digest_record
  test_3646_digest_score
  test_3647_validation_rule
  test_3648_wiring_pins
  test_3649_changelog_entry
  test_3790_direct_value
  test_3791_applied_column
  test_3792_role_common_direct_append
  test_3793_docs_entry
  test_9848_absent_gate_is_not_clean
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then check_deps; "$1"; else main; fi
fi
