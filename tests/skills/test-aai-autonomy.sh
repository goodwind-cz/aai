#!/usr/bin/env bash
#
# Test: aai-autonomy
# (docs/specs/SPEC-0371-spec-autonomy-setting-auto-picks-recommended.md, TEST-7300..7308)
#
# The `autonomy:` and `round_budget:` keys of docs/ai/project-config.yaml: the
# configurable round cap (round-budget.mjs, dispatch, state.mjs reset-block), the
# round-cap auto-split under `autonomy: high`, .aai/scripts/autonomy.mjs (the one
# writer of auto-picked decisions), the ride-status line, and the prompt wiring.
# Every fixture root sits in a temp dir, so the real ledgers are never touched.
# Every function runs alone: bash tests/skills/test-aai-autonomy.sh <function>.
#
# bash 3.2 compatible (no ${var^^}, no declare -A).
#
# Exit codes: 0 pass | 1 fail | 42 skipped (missing deps)

set -euo pipefail

TEST_NAME="aai-autonomy"
# Path math without a cd inside a command substitution (cd-subshell-leak gate).
_src="${BASH_SOURCE[0]}"
[[ "$_src" == */* ]] || _src="./$_src"
SCRIPT_DIR="${_src%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$PWD/$SCRIPT_DIR"
SCRIPT_DIR="${SCRIPT_DIR%/.}"
PROJECT_ROOT="${SCRIPT_DIR%/tests/skills}"
AUTONOMY="$PROJECT_ROOT/.aai/scripts/autonomy.mjs"
RB="$PROJECT_ROOT/.aai/scripts/round-budget.mjs"
STATE_CLI="$PROJECT_ROOT/.aai/scripts/state.mjs"
DISPATCH="$PROJECT_ROOT/.aai/scripts/orchestration-dispatch.mjs"
RIDE_STATUS="$PROJECT_ROOT/.aai/scripts/ride-status.mjs"
PC_LIB="$PROJECT_ROOT/.aai/scripts/lib/project-config.mjs"
TMP_ROOT=""

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
}

cleanup() { [[ -n "$TMP_ROOT" && -d "$TMP_ROOT" ]] && rm -rf "${TMP_ROOT:?}"; return 0; }
trap cleanup EXIT

new_tmp() { cleanup; TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aai-autonomy.XXXXXX")"; }

# reset_line <ref>: one counted round_reset ledger line.
reset_line() {
  printf '{"v":1,"ts":"2026-11-12T00:00:00Z","actor":"t","event":"round_reset","ref":"%s","payload":{"block":"last_validation","from":"fail","forced":false}}\n' "$1"
}

# ext_line <ref>: one owner round_extension line.
ext_line() {
  printf '{"v":1,"ts":"2026-11-12T00:00:00Z","actor":"t","event":"round_extension","ref":"%s","payload":{"authority":"owner","reason":"x"}}\n' "$1"
}

# config <dir> <text>: write the fixture project config.
config() { mkdir -p "$1/docs/ai"; printf '%s\n' "$2" > "$1/docs/ai/project-config.yaml"; }

# run_rc <logfile> <cmd...>: run, capture stdout in the log and stderr in <log>.err, print the exit code.
run_rc() {
  local log="$1" rc=0
  shift
  "$@" > "$log" 2> "$log.err" || rc=$?
  echo "$rc"
}

# mk_dispatch_root <dir> <vstatus> <rstatus> <phase>: a scratch root the dispatcher can read (ref CHANGE-0001).
mk_dispatch_root() {
  local d="$1"
  mkdir -p "$d/docs/ai" "$d/docs/specs" "$d/docs/issues" "$d/.aai/workflow"
  echo "# Workflow fixture" > "$d/.aai/workflow/WORKFLOW.md"
  echo "# Technology fixture" > "$d/docs/TECHNOLOGY.md"
  printf -- '---\nid: SPEC-0001\ntype: spec\nnumber: 1\nstatus: implementing\nlinks:\n  pr: []\n---\n\n# Fixture spec\n\nSPEC-FROZEN: true\n\n## Test Plan\n\n| Test ID | Spec-AC | Type | File | Description | Status |\n|---|---|---|---|---|---|\n| TEST-001 | Spec-AC-01 | unit | t.sh | x | pending |\n' > "$d/docs/specs/SPEC-0001-fx.md"
  cat > "$d/docs/ai/STATE.yaml" <<YAML
project_status: active
current_focus:
  type: intake_change
  ref_id: CHANGE-0001
  primary_path: docs/issues/CHANGE-0001-fixture.md
active_work_items:
  - ref_id: CHANGE-0001
    status: in_progress
    phase: $4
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
  status: $3
  scope: null
  base_ref: main
  head_ref: null
  pr: null
  report_paths: []
  notes: null
last_validation:
  status: $2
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
}

# dispatch_rc <dir> <log>: run the dispatcher against a scratch root, print the exit code.
dispatch_rc() {
  local rc=0
  (cd "$PROJECT_ROOT" && node "$DISPATCH" --state "$1/docs/ai/STATE.yaml" --root "$1") > "$2" 2>"$2.err" || rc=$?
  echo "$rc"
}

# wt_field <state> <field>: one worktree scalar; a folded (>-) or literal (|) block scalar is joined.
wt_field() {
  node -e '
    const lines = require("fs").readFileSync(process.argv[1], "utf8").split(/\r?\n/);
    let inBlock = false;
    for (let i = 0; i < lines.length; i += 1) {
      if (/^\S/.test(lines[i])) { inBlock = lines[i] === "worktree:"; continue; }
      if (!inBlock) continue;
      const m = lines[i].match(/^  ([a-z_]+):\s*(.*)$/);
      if (!m || m[1] !== process.argv[2]) continue;
      if (!/^[>|]/.test(m[2])) { console.log(m[2]); process.exit(0); }
      const parts = [];
      for (let j = i + 1; j < lines.length && /^    /.test(lines[j]); j += 1) parts.push(lines[j].trim());
      console.log(parts.join(" ")); process.exit(0);
    }' "$1" "$2"
}

# jcheck <file> <js expression over o>: assert on the first JSON line of a file.
jcheck() {
  node -e 'const fs=require("fs");const o=JSON.parse(fs.readFileSync(process.argv[1],"utf8").split("\n")[0]);process.exit(eval(process.argv[2])?0:1)' "$1" "$2"
}

test_7300_standard_is_unchanged() {
  new_tmp
  local rule vs rs ph d rc variant
  for rule in 10 12; do
    if [[ "$rule" == 10 ]]; then vs=fail; rs=not_run; ph=validation; else vs=pass; rs=fail; ph=code_review; fi
    for variant in none standard standard2; do
      d="$TMP_ROOT/r$rule-$variant"
      mk_dispatch_root "$d" "$vs" "$rs" "$ph"
      { reset_line CHANGE-0001; reset_line CHANGE-0001; } > "$d/docs/ai/EVENTS.jsonl"
      case "$variant" in
        standard) config "$d" 'autonomy: standard' ;;
        standard2) config "$d" "$(printf 'autonomy: standard\nround_budget: 2')" ;;
      esac
      rc="$(dispatch_rc "$d" "$TMP_ROOT/$rule-$variant.json")"
      [[ "$rc" == 3 ]] || log_fail "TEST-7300: rule $rule $variant must stop at the cap (exit 3), got $rc: $(cat "$TMP_ROOT/$rule-$variant.json.err")"
      [[ ! -s "$TMP_ROOT/$rule-$variant.json.err" ]] || log_fail "TEST-7300: rule $rule $variant printed stderr: $(cat "$TMP_ROOT/$rule-$variant.json.err")"
    done
    # state_summary carries the fixture tree hash, which differs with the config file; compare the rest.
    for variant in standard standard2; do
      node -e '
        const fs=require("fs");
        const a=JSON.parse(fs.readFileSync(process.argv[1],"utf8")); const b=JSON.parse(fs.readFileSync(process.argv[2],"utf8"));
        delete a.state_summary.tree_hash; delete b.state_summary.tree_hash;
        process.exit(JSON.stringify(a)===JSON.stringify(b)?0:1)' "$TMP_ROOT/$rule-none.json" "$TMP_ROOT/$rule-$variant.json" \
        || log_fail "TEST-7300: rule $rule output with $variant differs from no config: $(cat "$TMP_ROOT/$rule-$variant.json")"
    done
    jcheck "$TMP_ROOT/$rule-none.json" 'o.state_update_commands.length===1&&o.state_update_commands[0].startsWith("node .aai/scripts/state.mjs set-human-input --required true --reason \"review-round-cap: 2/2")&&!o.reasons.includes("autonomy_high_split")' \
      || log_fail "TEST-7300: rule $rule stop must be today's HITL command: $(cat "$TMP_ROOT/$rule-none.json")"
  done
  local out
  out="$(node "$RB" status --ref CHANGE-0001 --root "$TMP_ROOT/r10-standard" --events "$TMP_ROOT/r10-standard/docs/ai/EVENTS.jsonl" 2>&1)"
  [[ "$out" == 'rounds: 2/2 '* ]] || log_fail "TEST-7300: status must report 2/2 with autonomy: standard, got: $out"
  rc="$(run_rc "$TMP_ROOT/st.log" node "$AUTONOMY" status --root "$TMP_ROOT/r10-standard2")"
  [[ "$rc" == 0 ]] || log_fail "TEST-7300: autonomy.mjs status exited $rc: $(cat "$TMP_ROOT/st.log" "$TMP_ROOT/st.log.err")"
  [[ "$(cat "$TMP_ROOT/st.log")" == 'autonomy: standard round_budget: 2' ]] || log_fail "TEST-7300: status line wrong: $(cat "$TMP_ROOT/st.log")"
  [[ ! -s "$TMP_ROOT/st.log.err" ]] || log_fail "TEST-7300: a valid config must print no NOTE: $(cat "$TMP_ROOT/st.log.err")"
  rc="$(run_rc "$TMP_ROOT/abs.log" node "$AUTONOMY" status --root "$TMP_ROOT")"
  [[ "$rc" == 0 && "$(cat "$TMP_ROOT/abs.log")" == 'autonomy: standard round_budget: 2' ]] || log_fail "TEST-7300: absent config must report the defaults: $(cat "$TMP_ROOT/abs.log" "$TMP_ROOT/abs.log.err")"
  node --input-type=module -e '
    const { parseProjectConfig } = await import(process.argv[1]);
    const r = parseProjectConfig("autonomy: standard\nround_budget: 2\n");
    process.exit(r.ok ? 0 : 1);' "$PC_LIB" || log_fail "TEST-7300: autonomy: standard must parse without error"
  log_pass "TEST-7300: no config and autonomy: standard give today's round-cap stop, cap 2, no NOTE"
}

test_7301_round_budget_sets_the_cap() {
  new_tmp
  local d="$TMP_ROOT/r" out rc ev
  mk_dispatch_root "$d" fail not_run validation
  config "$d" 'round_budget: 4'
  ev="$d/docs/ai/EVENTS.jsonl"
  : > "$ev"
  out="$(node "$RB" status --ref CHANGE-0001 --root "$d" 2>&1)"
  [[ "$out" == 'rounds: 0/4 extensions: 0 '* ]] || log_fail "TEST-7301: want rounds 0/4, got: $out"
  ext_line CHANGE-0001 > "$ev"
  out="$(node "$RB" status --ref CHANGE-0001 --root "$d" 2>&1)"
  [[ "$out" == 'rounds: 0/5 extensions: 1 '* ]] || log_fail "TEST-7301: an extension must add to the configured base, got: $out"
  { reset_line CHANGE-0001; reset_line CHANGE-0001; reset_line CHANGE-0001; } > "$ev"
  rc="$(dispatch_rc "$d" "$TMP_ROOT/three.json")"
  [[ "$rc" == 0 ]] || log_fail "TEST-7301: three resets under cap 4 must dispatch, got $rc: $(cat "$TMP_ROOT/three.json")"
  jcheck "$TMP_ROOT/three.json" 'o.role==="Remediation"' || log_fail "TEST-7301: three resets must dispatch Remediation"
  reset_line CHANGE-0001 >> "$ev"
  rc="$(dispatch_rc "$d" "$TMP_ROOT/four.json")"
  [[ "$rc" == 3 ]] || log_fail "TEST-7301: four resets must stop at cap 4, got $rc"
  jcheck "$TMP_ROOT/four.json" 'o.state_update_commands[0].includes("review-round-cap: 4/4")' || log_fail "TEST-7301: the stop must name 4/4: $(cat "$TMP_ROOT/four.json")"
  # reset-block (state.mjs, unchanged) reads the base through resetGate from <root>/docs/ai.
  local st="$d/docs/ai/STATE.yaml"
  { reset_line CHANGE-0001; reset_line CHANGE-0001; reset_line CHANGE-0001; } > "$ev"
  rc="$(run_rc "$TMP_ROOT/rb3.log" node "$STATE_CLI" --state "$st" reset-block last_validation)"
  [[ "$rc" == 0 ]] || log_fail "TEST-7301: reset-block at 3/4 must pass, got $rc: $(cat "$TMP_ROOT/rb3.log" "$TMP_ROOT/rb3.log.err")"
  mk_dispatch_root "$d" fail not_run validation
  rc="$(run_rc "$TMP_ROOT/rb4.log" node "$STATE_CLI" --state "$st" reset-block last_validation)"
  [[ "$rc" == 5 ]] || log_fail "TEST-7301: reset-block at 4/4 must refuse with exit 5, got $rc: $(cat "$TMP_ROOT/rb4.log" "$TMP_ROOT/rb4.log.err")"
  grep -q '4/4 rounds used' "$TMP_ROOT/rb4.log" "$TMP_ROOT/rb4.log.err" || log_fail "TEST-7301: refusal must name 4/4"
  log_pass "TEST-7301: round_budget sets the base of status, dispatch and reset-block; extensions add to it"
}

test_7302_high_auto_splits_at_cap() {
  new_tmp
  local rule vs rs ph d rc cmd led
  for rule in 10 12; do
    if [[ "$rule" == 10 ]]; then vs=fail; rs=not_run; ph=validation; else vs=pass; rs=fail; ph=code_review; fi
    d="$TMP_ROOT/r$rule"
    mk_dispatch_root "$d" "$vs" "$rs" "$ph"
    config "$d" 'autonomy: high'
    { reset_line CHANGE-0001; reset_line CHANGE-0001; } > "$d/docs/ai/EVENTS.jsonl"
    rc="$(dispatch_rc "$d" "$TMP_ROOT/h$rule.json")"
    [[ "$rc" == 3 ]] || log_fail "TEST-7302: rule $rule must exit 3, got $rc: $(cat "$TMP_ROOT/h$rule.json.err")"
    jcheck "$TMP_ROOT/h$rule.json" 'o.verdict==="no_action"&&o.reasons.includes("review_round_cap")&&o.reasons.includes("autonomy_high_split")&&o.state_update_commands.length===1&&!o.state_update_commands.some(c=>c.includes("set-human-input"))&&o.state_update_commands[0]==="node .aai/scripts/autonomy.mjs decide --stop review_round_cap --ref CHANGE-0001 --round 2/2"' \
      || log_fail "TEST-7302: rule $rule high stop shape wrong: $(cat "$TMP_ROOT/h$rule.json")"
    cmd="$(node -e 'const o=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8").split("\n")[0]);console.log(o.state_update_commands[0])' "$TMP_ROOT/h$rule.json")"
    cmd="${cmd/node .aai\/scripts\/autonomy.mjs/node $AUTONOMY}"
    rc=0; (cd "$d" && eval "$cmd") > "$TMP_ROOT/d$rule.log" 2>&1 || rc=$?
    [[ "$rc" == 0 ]] || log_fail "TEST-7302: rule $rule decide exited $rc: $(cat "$TMP_ROOT/d$rule.log")"
    [[ "$(grep -c '^AUTO-PICKED (autonomy: high) review_round_cap for CHANGE-0001: (1) split the ride' "$TMP_ROOT/d$rule.log")" == 1 ]] \
      || log_fail "TEST-7302: rule $rule decide must print one AUTO-PICKED line: $(cat "$TMP_ROOT/d$rule.log")"
    led="$d/docs/ai/decisions.jsonl"
    [[ "$(wc -l < "$led" | tr -d ' ')" == 1 ]] || log_fail "TEST-7302: want exactly one ledger line, got: $(cat "$led")"
    node -e '
      const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8").trim());
      const ok=r.type==="autonomy_decision"&&r.ref_id==="CHANGE-0001"&&r.stop==="review_round_cap"&&Array.isArray(r.options)&&r.options.length===3
        &&r.picked===r.options[0]&&r.picked.startsWith("(1) split the ride")&&r.authority==="autonomy-high"&&r.round==="2/2"&&typeof r.ts==="string";
      process.exit(ok?0:1)' "$led" || log_fail "TEST-7302: ledger line fields wrong: $(cat "$led")"
    # Same cap again: today's HITL stop, and decide appends nothing.
    rc="$(dispatch_rc "$d" "$TMP_ROOT/h2$rule.json")"
    [[ "$rc" == 3 ]] || log_fail "TEST-7302: rule $rule second arrival must exit 3, got $rc"
    jcheck "$TMP_ROOT/h2$rule.json" '!o.reasons.includes("autonomy_high_split")&&o.state_update_commands[0].includes("set-human-input --required true")' \
      || log_fail "TEST-7302: rule $rule second arrival at the same cap must park: $(cat "$TMP_ROOT/h2$rule.json")"
    rc=0; (cd "$d" && eval "$cmd") > "$TMP_ROOT/d2$rule.log" 2>&1 || rc=$?
    [[ "$rc" == 0 ]] || log_fail "TEST-7302: a repeated decide must exit 0, got $rc"
    grep -q 'already logged' "$TMP_ROOT/d2$rule.log" || log_fail "TEST-7302: a repeated decide must say already logged: $(cat "$TMP_ROOT/d2$rule.log")"
    [[ "$(wc -l < "$led" | tr -d ' ')" == 1 ]] || log_fail "TEST-7302: a repeated decide appended a line"
  done
  # A focus ref outside the shapes state.mjs writes never reaches the
  # auto-split command line: the stop falls back to the human stop.
  d="$TMP_ROOT/unsafe"
  mk_dispatch_root "$d" fail not_run validation
  config "$d" 'autonomy: high'
  node -e 'const f=process.argv[1],fs=require("fs");fs.writeFileSync(f,fs.readFileSync(f,"utf8").replace(/ref_id: CHANGE-0001/g,"ref_id: a-b;touch-PWNED"))' "$d/docs/ai/STATE.yaml"
  { reset_line 'a-b;touch-PWNED'; reset_line 'a-b;touch-PWNED'; } > "$d/docs/ai/EVENTS.jsonl"
  rc="$(dispatch_rc "$d" "$TMP_ROOT/hu.json")"
  jcheck "$TMP_ROOT/hu.json" 'o.reasons.includes("review_round_cap")&&!o.reasons.includes("autonomy_high_split")&&!o.state_update_commands.some(c=>c.includes("autonomy.mjs"))' \
    || log_fail "TEST-7302: an unsafe focus ref must not reach the autonomy command line: $(cat "$TMP_ROOT/hu.json")"
  log_pass "TEST-7302: autonomy: high turns the round-cap stop into one logged split, once per cap"
}

test_7303_l3_worktree_records_recommendation() {
  new_tmp
  local d="$TMP_ROOT/r" st rc before rec want
  mk_dispatch_root "$d" not_run not_run implementation
  st="$d/docs/ai/STATE.yaml"
  config "$d" 'autonomy: high'
  for rec in recommended optional; do
    if [[ "$rec" == recommended ]]; then want=worktree; else want=inline; fi
    mk_dispatch_root "$d" not_run not_run implementation
    sed -i.bak 's/^  user_decision: inline$/  user_decision: undecided/' "$st"
    rm -f "$d/docs/ai/decisions.jsonl"
    rc=0; (cd "$d" && node "$AUTONOMY" decide --stop l3_worktree --ref CHANGE-0001 --recommendation "$rec" --state "$st") > "$TMP_ROOT/w.log" 2>&1 || rc=$?
    [[ "$rc" == 0 ]] || log_fail "TEST-7303: $rec decide exited $rc: $(cat "$TMP_ROOT/w.log")"
    [[ "$(wt_field "$st" user_decision)" == "$want" ]] || log_fail "TEST-7303: $rec must record user_decision $want: $(grep -A8 '^worktree:' "$st")"
    [[ "$(wt_field "$st" rationale)" == autonomy-high ]] || log_fail "TEST-7303: rationale must be autonomy-high: $(grep -A8 '^worktree:' "$st")"
    [[ "$(wc -l < "$d/docs/ai/decisions.jsonl" | tr -d ' ')" == 1 ]] || log_fail "TEST-7303: $rec want one ledger line"
    node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8").trim());process.exit(r.stop==="l3_worktree"&&r.picked===process.argv[2]&&r.recommendation===process.argv[3]&&r.authority==="autonomy-high"&&r.options.join(",")==="worktree,inline,waived"?0:1)' \
      "$d/docs/ai/decisions.jsonl" "$want" "$rec" || log_fail "TEST-7303: $rec ledger line wrong: $(cat "$d/docs/ai/decisions.jsonl")"
    grep -q "^AUTO-PICKED (autonomy: high) l3_worktree for CHANGE-0001: $want\$" "$TMP_ROOT/w.log" || log_fail "TEST-7303: $rec printed line wrong: $(cat "$TMP_ROOT/w.log")"
  done
  # required keeps its human gate; standard writes nothing.
  mk_dispatch_root "$d" not_run not_run implementation
  rm -f "$d/docs/ai/decisions.jsonl"
  before="$(cat "$st")"
  rc=0; (cd "$d" && node "$AUTONOMY" decide --stop l3_worktree --ref CHANGE-0001 --recommendation required --state "$st") > "$TMP_ROOT/req.log" 2>&1 || rc=$?
  [[ "$rc" == 3 ]] || log_fail "TEST-7303: required must exit 3, got $rc: $(cat "$TMP_ROOT/req.log")"
  [[ "$(cat "$st")" == "$before" ]] || log_fail "TEST-7303: required changed STATE"
  [[ ! -s "$d/docs/ai/decisions.jsonl" ]] || log_fail "TEST-7303: required wrote a ledger line"
  config "$d" 'autonomy: standard'
  rc=0; (cd "$d" && node "$AUTONOMY" decide --stop l3_worktree --ref CHANGE-0001 --recommendation recommended --state "$st") > "$TMP_ROOT/std.log" 2>&1 || rc=$?
  [[ "$rc" == 3 ]] || log_fail "TEST-7303: standard must exit 3, got $rc: $(cat "$TMP_ROOT/std.log")"
  [[ "$(cat "$st")" == "$before" ]] || log_fail "TEST-7303: standard changed STATE"
  [[ ! -s "$d/docs/ai/decisions.jsonl" ]] || log_fail "TEST-7303: standard wrote a ledger line"
  log_pass "TEST-7303: the L3 worktree stop records the recommendation under high; required and standard keep the gate"
}

test_7304_intake_optional_and_prompt_wiring() {
  new_tmp
  local d="$TMP_ROOT/r" rc
  config "$d" 'autonomy: high'
  rc=0; (cd "$d" && node "$AUTONOMY" decide --stop intake_optional --ref CHANGE-0001) > "$TMP_ROOT/i.log" 2>&1 || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-7304: intake_optional decide exited $rc: $(cat "$TMP_ROOT/i.log")"
  node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8").trim());process.exit(r.stop==="intake_optional"&&r.options.length===2&&r.picked===r.options[1]&&r.picked.includes("human_time_minutes null")&&r.authority==="autonomy-high"?0:1)' \
    "$d/docs/ai/decisions.jsonl" || log_fail "TEST-7304: intake_optional ledger line wrong: $(cat "$d/docs/ai/decisions.jsonl")"
  local intake="$PROJECT_ROOT/.aai/SKILL_INTAKE.prompt.md" ship="$PROJECT_ROOT/.aai/SKILL_SHIP.prompt.md"
  grep -q 'autonomy.mjs decide --stop intake_optional' "$intake" || log_fail "TEST-7304: SKILL_INTAKE must name autonomy.mjs decide --stop intake_optional"
  grep -q 'no menu' "$intake" || log_fail "TEST-7304: SKILL_INTAKE must say no menu is shown under autonomy: high"
  grep -q 'autonomy.mjs decide --stop l3_worktree' "$ship" || log_fail "TEST-7304: SKILL_SHIP must name autonomy.mjs decide --stop l3_worktree"
  log_pass "TEST-7304: intake optional questions take their defaults and are logged under high; SKILL_INTAKE and SKILL_SHIP are wired"
}

test_7305_merge_release_stay_human() {
  new_tmp
  local d="$TMP_ROOT/r" rc stop f
  config "$d" 'autonomy: high'
  for stop in merge release l3_premerge_checkpoint l3_review_waiver; do
    rc=0; (cd "$d" && node "$AUTONOMY" decide --stop "$stop" --ref CHANGE-0001) > "$TMP_ROOT/s.log" 2>&1 || rc=$?
    [[ "$rc" == 2 ]] || log_fail "TEST-7305: stop $stop must exit 2, got $rc: $(cat "$TMP_ROOT/s.log")"
    [[ ! -e "$d/docs/ai/decisions.jsonl" ]] || log_fail "TEST-7305: stop $stop wrote a ledger line"
  done
  for f in .aai/scripts/merge-policy.mjs .aai/scripts/merge-cleanup.mjs .aai/scripts/release-cut.mjs \
    .aai/scripts/release-finish.mjs .aai/scripts/release-dry-run.mjs .aai/scripts/release-notes-gate.mjs \
    .aai/scripts/aai-release.mjs .aai/scripts/unattended-gate.mjs .aai/SKILL_MERGE.prompt.md .aai/SKILL_RELEASE.prompt.md; do
    [[ -f "$PROJECT_ROOT/$f" ]] || log_fail "TEST-7305: $f is missing; update the pinned list"
    if /usr/bin/grep -q 'autonomy' "$PROJECT_ROOT/$f"; then log_fail "TEST-7305: $f must not read autonomy"; fi
  done
  log_pass "TEST-7305: merge, release, the L3 pre-merge checkpoint and the L3 review waiver are never auto-picked"
}

test_7306_invalid_values_fall_back() {
  new_tmp
  local d="$TMP_ROOT/r" line key out err n
  for line in 'autonomy: max' 'round_budget: 0' 'round_budget: 11' 'round_budget: 2.5' 'round_budget: abc'; do
    key="${line%%:*}"
    rm -rf "${d:?}"
    config "$d" "$line"
    out="$(node "$AUTONOMY" status --root "$d" 2>"$TMP_ROOT/e")" || log_fail "TEST-7306: '$line' status exited non-zero"
    err="$(cat "$TMP_ROOT/e")"
    [[ "$out" == 'autonomy: standard round_budget: 2' ]] || log_fail "TEST-7306: '$line' must fall back to the defaults, got: $out"
    n="$(printf '%s\n' "$err" | /usr/bin/grep -c '^NOTE' || true)"
    [[ "$n" == 1 ]] || log_fail "TEST-7306: '$line' want exactly one NOTE, got $n: $err"
    [[ "$err" == "NOTE: docs/ai/project-config.yaml $key: "* ]] || log_fail "TEST-7306: '$line' NOTE must name the key: $err"
    out="$(node "$RB" status --ref CHANGE-0001 --root "$d" 2>"$TMP_ROOT/e2")"
    [[ "$out" == 'rounds: 0/2 '* ]] || log_fail "TEST-7306: '$line' round-budget must use cap 2, got: $out"
    n="$(/usr/bin/grep -c "^NOTE: docs/ai/project-config.yaml $key: " "$TMP_ROOT/e2" || true)"
    [[ "$n" == 1 ]] || log_fail "TEST-7306: '$line' round-budget status want one NOTE naming $key, got: $(cat "$TMP_ROOT/e2")"
    node --input-type=module -e '
      const { loadProjectConfig } = await import(process.argv[1]);
      process.exit(loadProjectConfig(process.argv[2]).status === "malformed" ? 0 : 1);' "$PC_LIB" "$d" \
      || log_fail "TEST-7306: '$line' must make the file malformed"
  done
  # Both bounds of the valid range parse.
  for line in 'round_budget: 1' 'round_budget: 10' 'autonomy: "high"'; do
    rm -rf "${d:?}"
    config "$d" "$line"
    out="$(node "$AUTONOMY" status --root "$d" 2>"$TMP_ROOT/e")"
    [[ ! -s "$TMP_ROOT/e" ]] || log_fail "TEST-7306: '$line' is valid and must print no NOTE: $(cat "$TMP_ROOT/e")"
  done
  [[ "$out" == 'autonomy: high round_budget: 2' ]] || log_fail "TEST-7306: a quoted high must parse, got: $out"
  log_pass "TEST-7306: an invalid autonomy or round_budget falls back to the defaults with one NOTE naming the key"
}

test_7307_ride_status_lists_auto_picks() {
  new_tmp
  local d="$TMP_ROOT/r" out n rc
  mk_dispatch_root "$d" fail not_run validation
  rc=0; out="$(node "$RIDE_STATUS" --root "$d" --state "$d/docs/ai/STATE.yaml" 2>/dev/null)" || rc=$?
  n="$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
  [[ "$n" == 6 ]] || log_fail "TEST-7307: without a decision the status must keep six lines, got $n: $out"
  [[ "$out" != *'auto-picked:'* ]] || log_fail "TEST-7307: no decision must print no auto-picked line"
  config "$d" 'autonomy: high'
  (cd "$d" && node "$AUTONOMY" decide --stop review_round_cap --ref CHANGE-0001 --round 2/2 >/dev/null 2>&1) || log_fail "TEST-7307: decide failed"
  (cd "$d" && node "$AUTONOMY" decide --stop review_round_cap --ref OTHER --round 2/2 >/dev/null 2>&1) || log_fail "TEST-7307: decide for OTHER failed"
  out="$(node "$RIDE_STATUS" --root "$d" --state "$d/docs/ai/STATE.yaml" 2>/dev/null)" || true
  [[ "$(printf '%s\n' "$out" | /usr/bin/grep -c '^auto-picked: review_round_cap -> (1) split the ride')" == 1 ]] || log_fail "TEST-7307: status must list the focus ref's auto-pick: $out"
  [[ "$out" != *'OTHER'* ]] || log_fail "TEST-7307: another ref's decision must not be listed"
  out="$(node "$RIDE_STATUS" --json --root "$d" --state "$d/docs/ai/STATE.yaml" 2>/dev/null)" || true
  node -e 'const o=JSON.parse(process.argv[1]);const a=o.decisions.auto_picked;process.exit(Array.isArray(a)&&a.length===1&&a[0].stop==="review_round_cap"&&a[0].picked.startsWith("(1)")?0:1)' "$out" \
    || log_fail "TEST-7307: --json must carry decisions.auto_picked: $out"
  out="$(node "$AUTONOMY" list --ref CHANGE-0001 --root "$d")"
  [[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" == 1 && "$out" == *'review_round_cap'* ]] || log_fail "TEST-7307: list must print one line for the ref: $out"
  log_pass "TEST-7307: ride-status and autonomy.mjs list show the focus ref's auto-picked decisions"
}

test_7308_loop_hitl_profiles_wiring() {
  local loop="$PROJECT_ROOT/.aai/SKILL_LOOP.prompt.md" hitl="$PROJECT_ROOT/.aai/SKILL_HITL.prompt.md" prof="$PROJECT_ROOT/.aai/system/PROFILES.yaml"
  grep -q 'autonomy_high_split' "$loop" || log_fail "TEST-7308: SKILL_LOOP must name autonomy_high_split"
  grep -q 'ROUND-CAP SPLIT' "$loop" || log_fail "TEST-7308: SKILL_LOOP must point at ROUND-CAP SPLIT"
  grep -q 'ROUND-CAP SPLIT' "$hitl" || log_fail "TEST-7308: SKILL_HITL must define ROUND-CAP SPLIT"
  local split
  split="$(grep -A8 'ROUND-CAP SPLIT' "$hitl")"
  [[ "$split" == *'spec-amend.mjs add'* ]] || log_fail "TEST-7308: ROUND-CAP SPLIT must name spec-amend.mjs add"
  [[ "$split" == *'--signoff none'* ]] || log_fail "TEST-7308: ROUND-CAP SPLIT must name --signoff none"
  grep -q '\.aai/scripts/autonomy\.mjs' "$prof" || log_fail "TEST-7308: PROFILES must classify .aai/scripts/autonomy.mjs"
  # The standalone entrypoint must perform the split too, or its one stop
  # would log the pick and spend the cap's only auto-split (PR #692 review).
  local orch
  orch="$(grep 'review_round_cap' "$PROJECT_ROOT/.aai/ORCHESTRATION.prompt.md")"
  [[ "$orch" == *'autonomy_high_split'*'ROUND-CAP SPLIT'* ]] || log_fail "TEST-7308: ORCHESTRATION step 3 must relay autonomy_high_split to ROUND-CAP SPLIT"
  log_pass "TEST-7308: SKILL_LOOP and ORCHESTRATION relay autonomy_high_split to SKILL_HITL ROUND-CAP SPLIT; PROFILES classifies autonomy.mjs"
}

test_7309_l3_pick_names_its_ride() {  # spec-worktree-decision-bound-to-ride TEST-003 / Spec-AC-01
  new_tmp
  local d="$TMP_ROOT/r" st rc before
  mk_dispatch_root "$d" not_run not_run implementation
  st="$d/docs/ai/STATE.yaml"
  config "$d" 'autonomy: high'
  before="$(cat "$st")"
  rc=0; (cd "$d" && node "$AUTONOMY" decide --stop l3_worktree --ref CHANGE-0002 --recommendation recommended --state "$st") > "$TMP_ROOT/f.log" 2>&1 || rc=$?
  [[ "$rc" == 1 ]] || log_fail "TEST-003: a pick for a ride not in focus must exit 1, got $rc: $(cat "$TMP_ROOT/f.log")"
  [[ "$(cat "$st")" == "$before" ]] || log_fail "TEST-003: a refused pick wrote STATE"
  [[ ! -s "$d/docs/ai/decisions.jsonl" ]] || log_fail "TEST-003: a refused pick was logged"
  rc=0; (cd "$d" && node "$AUTONOMY" decide --stop l3_worktree --ref CHANGE-0001 --recommendation recommended --state "$st") > "$TMP_ROOT/o.log" 2>&1 || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-003: the focused ride's pick exited $rc: $(cat "$TMP_ROOT/o.log")"
  [[ "$(wt_field "$st" ref_id)" == CHANGE-0001 ]] || log_fail "TEST-003: the pick must record its ride: $(grep -A9 '^worktree:' "$st")"
  log_pass "TEST-003: the L3 auto-pick records its ride and refuses one that is not in focus"
}

# spec-five-old-follow-ups D5 / Spec-AC-07
test_3384_recorded_worktree_is_kept() {
  new_tmp
  local d="$TMP_ROOT/r" st rc before arm ref path rec want_rc want out
  st="$d/docs/ai/STATE.yaml"
  # arm | ref_id | path | recommendation | exit | decision afterwards
  while IFS='|' read -r arm ref path rec want_rc want; do
    mk_dispatch_root "$d" not_run not_run implementation
    config "$d" 'autonomy: high'
    rm -f "$d/docs/ai/decisions.jsonl"
    [[ "$path" != HERE ]] || path="$d"
    WT_REF="$ref" WT_PATH="$path" node -e '
      const fs = require("fs"), f = process.argv[1];
      const { WT_REF, WT_PATH } = process.env;
      fs.writeFileSync(f, fs.readFileSync(f, "utf8").replace("  user_decision: inline\n", () => "  user_decision: worktree\n" + (WT_REF === "-" ? "" : `  ref_id: ${WT_REF}\n`))
        .replace("  branch: null\n  path: null\n", () => `  branch: fix/kept\n  path: ${WT_PATH}\n`));
    ' "$st"
    [[ "$(wt_field "$st" user_decision)" == worktree ]] || log_fail "TEST-3384: ($arm) precondition: a recorded worktree decision"
    before="$(cat "$st")"
    rc=0; (cd "$d" && node "$AUTONOMY" decide --stop l3_worktree --ref CHANGE-0001 --recommendation "$rec" --state "$st") > "$d/decide.log" 2>&1 || rc=$?
    out="$(cat "$d/decide.log")"
    [[ "$rc" == "$want_rc" ]] || log_fail "TEST-3384: ($arm) want exit $want_rc, got $rc: $out"
    [[ "$(wt_field "$st" user_decision)" == "$want" ]] || log_fail "TEST-3384: ($arm) want decision $want: $(grep -A9 '^worktree:' "$st")"
    case "$arm" in
      this_ride|elsewhere|no_path)
        [[ "$(cat "$st")" == "$before" ]] || log_fail "TEST-3384: ($arm) STATE must not change" ;;
      this_checkout)
        [[ "$(wt_field "$st" ref_id)" == CHANGE-0001 ]] || log_fail "TEST-3384: ($arm) the kept decision must name the ride"
        [[ "$(wt_field "$st" path)" == "$d" && "$(wt_field "$st" branch)" == fix/kept ]] || log_fail "TEST-3384: ($arm) path and branch must stay: $(grep -A9 '^worktree:' "$st")" ;;
    esac
    if [[ "$want_rc" == 0 && "$want" == worktree && "$rec" != recommended ]]; then
      [[ "$out" == "KEPT l3_worktree for CHANGE-0001: "* ]] || log_fail "TEST-3384: ($arm) want the KEPT line, got: $out"
    fi
    if [[ "$arm" == other_ride || "$rec" == recommended ]]; then
      [[ -s "$d/docs/ai/decisions.jsonl" ]] || log_fail "TEST-3384: ($arm) a real pick must be logged"
    else
      [[ ! -s "$d/docs/ai/decisions.jsonl" ]] || log_fail "TEST-3384: ($arm) nothing was picked, nothing may be logged"
    fi
  done <<'ROWS'
this_ride|CHANGE-0001|/elsewhere/aai|optional|0|worktree
this_checkout|-|HERE|optional|0|worktree
this_checkout|-|HERE|not_needed|0|worktree
elsewhere|-|/elsewhere/aai|optional|3|worktree
no_path|-|null|optional|3|worktree
other_ride|CHANGE-0777|/elsewhere/aai|optional|0|inline
recommended|-|HERE|recommended|0|worktree
ROWS
  log_pass "TEST-3384: autonomy: high keeps a recorded worktree decision and replaces only that of another ride"
}

main() {
  check_deps
  test_7300_standard_is_unchanged
  test_7301_round_budget_sets_the_cap
  test_7302_high_auto_splits_at_cap
  test_7303_l3_worktree_records_recommendation
  test_7304_intake_optional_and_prompt_wiring
  test_7305_merge_release_stay_human
  test_7306_invalid_values_fall_back
  test_7307_ride_status_lists_auto_picks
  test_7308_loop_hitl_profiles_wiring
  test_7309_l3_pick_names_its_ride
  test_3384_recorded_worktree_is_kept
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then check_deps; "$1"; else main; fi
fi
