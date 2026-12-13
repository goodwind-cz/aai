#!/usr/bin/env bash
#
# Test: stale STATE work items (CHANGE stale-state-work-items-warning,
# spec-stale-state-work-items-warning). check-state.mjs --stale lists open
# work items untouched for N days (INV-15); --repair --close-stale and
# --park-stale change one item through state.mjs and write one EVENTS line;
# a parked item is never picked up by dispatch or the PR scope reader; the
# orchestration tick prints the block once per ride.
#
# Exit codes: 0 pass, 1 fail, 42 skip.

set -euo pipefail

TEST_NAME="aai-stale-work-items"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CHECK="$PROJECT_ROOT/.aai/scripts/check-state.mjs"
STATE_CLI="$PROJECT_ROOT/.aai/scripts/state.mjs"
EVENT_CLI="$PROJECT_ROOT/.aai/scripts/append-event.mjs"
DISPATCH="$PROJECT_ROOT/.aai/scripts/orchestration-dispatch.mjs"
SCOPE_CLI="$PROJECT_ROOT/.aai/scripts/check-committed-scope.mjs"

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then echo "INFO: keeping fixture at $TEST_DIR"; return 0; fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then rm -rf "${TEST_DIR:?}"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

setup() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  if [[ -z "${TEST_DIR:-}" ]]; then
    TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-stale-items.XXXXXX")"
  fi
}

# iso_days_ago <n> — an ISO UTC timestamp n days (plus one hour) in the past.
iso_days_ago() {
  node -e 'const d=new Date(Date.now()-(Number(process.argv[1])*86400000)-3600000);process.stdout.write(d.toISOString().replace(/\.\d{3}Z$/,"Z"))' "$1"
}

# mk_root <name> — a fixture project root with a template STATE.
mk_root() {
  local r="$TEST_DIR/$1"
  rm -rf "${r:?}"
  mkdir -p "$r/docs/ai" "$r/docs/issues" "$r/.aai/workflow"
  : > "$r/docs/TECHNOLOGY.md"
  : > "$r/.aai/workflow/WORKFLOW.md"
  : > "$r/docs/ai/EVENTS.jsonl"
  (cd "$r" && env -u AAI_ROLE node "$CHECK" --repair docs/ai/STATE.yaml >/dev/null) || log_fail "fixture STATE create failed"
  echo "$r"
}

# add_item <root> <ref> <status> <phase>
add_item() {
  (cd "$1" && env -u AAI_ROLE node "$STATE_CLI" --state docs/ai/STATE.yaml set-phase --ref "$2" --phase "$4" --status "$3" >/dev/null 2>&1) \
    || log_fail "fixture add_item $2 failed"
}

# set_focus <root> <ref>
set_focus() {
  (cd "$1" && env -u AAI_ROLE node "$STATE_CLI" --state docs/ai/STATE.yaml set-focus --type intake_change --ref "$2" --path "docs/issues/CHANGE-0001-$2.md" >/dev/null 2>&1) \
    || log_fail "fixture set_focus $2 failed"
}

# add_event <root> <ref> <days-ago> [event]
add_event() {
  local ts; ts="$(iso_days_ago "$3")"
  printf '{"v":1,"ts":"%s","actor":"t","event":"%s","ref":"%s","payload":{}}\n' "$ts" "${4:-ac_status}" "$2" >> "$1/docs/ai/EVENTS.jsonl"
}

# add_metrics_run <root> <ref> <days-ago>
add_metrics_run() {
  local ts; ts="$(iso_days_ago "$3")"
  printf '{"date_utc":"2020-01-01","ref_id":"%s","agent_runs":[{"role":"Planning","started_utc":"%s","ended_utc":"%s"}]}\n' "$2" "$ts" "$ts" >> "$1/docs/ai/METRICS.jsonl"
}

# stale_out <root> [extra args] — stdout+stderr of check-state --stale.
stale_out() {
  local r="$1"; shift
  (cd "$r" && env -u AAI_ROLE node "$CHECK" --stale "$@" docs/ai/STATE.yaml 2>&1)
}

count_lines() {  # count_lines <file> <fixed-string>
  local n; n="$(grep -cF -- "$2" "$1" || true)"; echo "${n:-0}"
}

# item_block <state-file> <ref> — the lines of one active_work_items entry.
item_block() {
  awk -v ref="$2" '
    /^active_work_items:/ {inb=1; next}
    inb && /^[^ ]/ {inb=0}
    inb && /^  - / {cur=($0 == "  - ref_id: " ref)}
    inb && cur {print}
  ' "$1"
}

# line_has <file> <needle>... — true when ONE line of the file contains every
# needle (fixed strings). No pipe into a quiet grep (hygiene test_102).
line_has() {
  local f="$1"; shift
  awk -v n="$#" 'BEGIN { for (i = 1; i <= n; i++) want[i] = ARGV[i]; ARGC = 1 }
    { ok = 1; for (i = 1; i <= n; i++) if (index($0, want[i]) == 0) { ok = 0; break } if (ok) { found = 1; exit } }
    END { exit found ? 0 : 1 }' "$@" < "$f"
}

# item_has <state-file> <ref> <exact line> — the item's block holds the line.
item_has() {
  awk -v ref="$2" -v want="$3" '
    /^active_work_items:/ {inb=1; next}
    inb && /^[^ ]/ {inb=0}
    inb && /^  - / {cur=($0 == "  - ref_id: " ref)}
    inb && cur && $0 == want {found=1}
    END {exit found ? 0 : 1}
  ' "$1"
}

# others_block <state-file> <ref> — active_work_items minus one entry.
others_block() {
  awk -v ref="$2" '
    /^active_work_items:/ {inb=1; print; next}
    inb && /^[^ ]/ {inb=0}
    inb && /^  - / {cur=($0 == "  - ref_id: " ref)}
    inb && !cur {print}
  ' "$1"
}

test_7000_stale_item_warns() {  # TEST-7000 / Spec-AC-01
  setup
  local r; r="$(mk_root t7000)"
  add_item "$r" item-old in_progress implementation
  add_event "$r" item-old 20
  local out="$TEST_DIR/t7000.out" rc=0
  stale_out "$r" > "$out" || rc=$?
  [[ $rc -eq 0 ]] || log_fail "TEST-7000: --stale must exit 0 (rc=$rc): $(cat "$out")"
  [[ "$(count_lines "$out" "WARN [INV-15] stale work item")" -eq 1 ]] || log_fail "TEST-7000: want exactly one INV-15 WARN: $(cat "$out")"
  line_has "$out" "WARN [INV-15] stale work item item-old " "age=20 days" "threshold 14" \
    || log_fail "TEST-7000: WARN must name item-old, age=20 days, threshold 14: $(cat "$out")"
  log_pass "TEST-7000: a 20-day-old in_progress item gets one INV-15 WARN"
}

test_7001_recent_silent_unknown_warns() {  # TEST-7001 / Spec-AC-02
  setup
  local r; r="$(mk_root t7001)"
  add_item "$r" recent in_progress implementation
  add_item "$r" silent planned planning
  add_item "$r" metrics30 in_progress validation
  add_item "$r" subref25 blocked implementation
  add_item "$r" donei done closed
  add_event "$r" recent 2
  add_metrics_run "$r" metrics30 30
  add_event "$r" subref25/Spec-AC-01 25
  local out="$TEST_DIR/t7001.out"
  stale_out "$r" > "$out" || log_fail "TEST-7001: --stale must exit 0: $(cat "$out")"
  [[ "$(count_lines "$out" "stale work item recent ")" -eq 0 ]] || log_fail "TEST-7001: a 2-day item must not warn: $(cat "$out")"
  [[ "$(count_lines "$out" "stale work item donei ")" -eq 0 ]] || log_fail "TEST-7001: a done item is never listed: $(cat "$out")"
  line_has "$out" "stale work item silent " "age=unknown" || log_fail "TEST-7001: silent item must read age=unknown: $(cat "$out")"
  line_has "$out" "stale work item silent " "recommended=close" || log_fail "TEST-7001: planned+unknown recommends close: $(cat "$out")"
  line_has "$out" "stale work item metrics30 " "age=30 days" || log_fail "TEST-7001: METRICS run must count (age=30 days): $(cat "$out")"
  line_has "$out" "stale work item subref25 " "age=25 days" || log_fail "TEST-7001: a sub-ref EVENTS line must count (age=25 days): $(cat "$out")"
  log_pass "TEST-7001: recent silent, unknown listed, METRICS and sub-ref activity counted, done never listed"
}

test_7002_close_stale_one_item() {  # TEST-7002 / Spec-AC-03
  setup
  local r; r="$(mk_root t7002)"
  add_item "$r" item-a in_progress implementation
  add_item "$r" item-b in_progress validation
  add_item "$r" item-c done closed
  set_focus "$r" item-b
  add_event "$r" item-a 20
  add_event "$r" item-b 20
  local st="$r/docs/ai/STATE.yaml" ev="$r/docs/ai/EVENTS.jsonl" out="$TEST_DIR/t7002.out" rc=0
  local others_before ev_before; others_before="$(others_block "$st" item-a)"; ev_before="$(wc -l < "$ev")"
  (cd "$r" && env -u AAI_ROLE node "$CHECK" --repair --close-stale item-a docs/ai/STATE.yaml > "$out" 2>&1) || rc=$?
  [[ $rc -eq 0 ]] || log_fail "TEST-7002: --close-stale must exit 0 (rc=$rc): $(cat "$out")"
  item_has "$st" item-a "    status: done" || log_fail "TEST-7002: item a must read status: done: $(item_block "$st" item-a)"
  item_has "$st" item-a "    phase: closed" || log_fail "TEST-7002: item a must read phase: closed: $(item_block "$st" item-a)"
  [[ "$(others_block "$st" item-a)" == "$others_before" ]] || log_fail "TEST-7002: other items changed"
  [[ "$(wc -l < "$ev")" -eq $((ev_before + 1)) ]] || log_fail "TEST-7002: want exactly one new EVENTS line"
  tail -1 "$ev" | node -e 'const e=JSON.parse(require("fs").readFileSync(0,"utf8"));if(!(e.event==="work_item_stale"&&e.ref==="item-a"&&e.payload.action==="close"&&e.payload.reason==="stale-close"))process.exit(1)' \
    || log_fail "TEST-7002: last EVENTS line must be work_item_stale close stale-close for a: $(tail -1 "$ev")"
  grep -q '^before: ' "$out" && grep -q '^after: ' "$out" || log_fail "TEST-7002: output must carry before: and after: lines: $(cat "$out")"

  # Refusals: unknown ref, done item, both flags -> exit 2, nothing written.
  local snap_state snap_ev args
  snap_state="$(cat "$st")"; snap_ev="$(cat "$ev")"
  for args in "--close-stale nope" "--close-stale item-c" "--close-stale item-b --park-stale item-b"; do
    rc=0
    # shellcheck disable=SC2086
    (cd "$r" && env -u AAI_ROLE node "$CHECK" --repair $args docs/ai/STATE.yaml > "$out" 2>&1) || rc=$?
    [[ $rc -eq 2 ]] || log_fail "TEST-7002: '$args' must exit 2 (rc=$rc): $(cat "$out")"
    [[ "$(cat "$st")" == "$snap_state" && "$(cat "$ev")" == "$snap_ev" ]] || log_fail "TEST-7002: '$args' must write nothing"
  done

  # Malformed work_item_stale events are refused whole.
  for args in "--action drop --age-days 3" "--action close --age-days ten"; do
    rc=0
    # shellcheck disable=SC2086
    (cd "$r" && env -u AAI_ROLE node "$EVENT_CLI" --event work_item_stale --ref item-a $args --status-before in_progress --phase-before implementation > "$out" 2>&1) || rc=$?
    [[ $rc -ne 0 ]] || log_fail "TEST-7002: append-event '$args' must exit non-zero"
    [[ "$(cat "$ev")" == "$snap_ev" ]] || log_fail "TEST-7002: append-event '$args' must write nothing"
  done
  log_pass "TEST-7002: --close-stale closes one item, writes one event, refusals and malformed events write nothing"
}

test_7003_park_stale_one_item() {  # TEST-7003 / Spec-AC-04
  setup
  local r; r="$(mk_root t7003)"
  add_item "$r" item-a in_progress implementation
  add_item "$r" item-b in_progress validation
  add_event "$r" item-a 20
  add_event "$r" item-b 20
  local st="$r/docs/ai/STATE.yaml" ev="$r/docs/ai/EVENTS.jsonl" out="$TEST_DIR/t7003.out" rc=0
  local others_before ev_before; others_before="$(others_block "$st" item-a)"; ev_before="$(wc -l < "$ev")"
  (cd "$r" && env -u AAI_ROLE node "$CHECK" --repair --park-stale item-a docs/ai/STATE.yaml > "$out" 2>&1) || rc=$?
  [[ $rc -eq 0 ]] || log_fail "TEST-7003: --park-stale must exit 0 (rc=$rc): $(cat "$out")"
  item_has "$st" item-a "    status: blocked" || log_fail "TEST-7003: item a must read status: blocked"
  item_has "$st" item-a "    phase: implementation" || log_fail "TEST-7003: item a phase must stay implementation"
  [[ "$(others_block "$st" item-a)" == "$others_before" ]] || log_fail "TEST-7003: other items changed"
  [[ "$(wc -l < "$ev")" -eq $((ev_before + 1)) ]] || log_fail "TEST-7003: want exactly one new EVENTS line"
  tail -1 "$ev" | node -e 'const e=JSON.parse(require("fs").readFileSync(0,"utf8"));if(!(e.event==="work_item_stale"&&e.ref==="item-a"&&e.payload.action==="park"&&e.payload.reason==="parked-stale"))process.exit(1)' \
    || log_fail "TEST-7003: last EVENTS line must be work_item_stale park parked-stale: $(tail -1 "$ev")"
  # Age the park itself past the threshold: the item stays unlisted because it
  # is parked, not because the park event was recent activity.
  local old; old="$(iso_days_ago 30)"
  node -e 'const fs=require("fs");const p=process.argv[1];const l=fs.readFileSync(p,"utf8").trimEnd().split("\n");const e=JSON.parse(l[l.length-1]);e.ts=process.argv[2];l[l.length-1]=JSON.stringify(e);fs.writeFileSync(p,l.join("\n")+"\n")' "$ev" "$old"
  stale_out "$r" > "$out" || true
  [[ "$(count_lines "$out" "stale work item item-a ")" -eq 0 ]] || log_fail "TEST-7003: a parked item must not be listed again: $(cat "$out")"
  [[ "$(count_lines "$out" "stale work item item-b ")" -eq 1 ]] || log_fail "TEST-7003: b must still be listed: $(cat "$out")"
  stale_out "$r" --json > "$out" || true
  node -e 'const o=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));if(!o.parked.includes("item-a"))process.exit(1)' "$out" \
    || log_fail "TEST-7003: --json must name item-a as parked: $(cat "$out")"
  # A hand-parked item under the threshold still records its known age.
  add_item "$r" item-c in_progress implementation
  add_event "$r" item-c 3
  (cd "$r" && env -u AAI_ROLE node "$CHECK" --repair --park-stale item-c docs/ai/STATE.yaml > "$out" 2>&1) || log_fail "TEST-7003: parking item-c failed: $(cat "$out")"
  tail -1 "$ev" | node -e 'const e=JSON.parse(require("fs").readFileSync(0,"utf8"));if(!(e.ref==="item-c"&&e.payload.age_days===3))process.exit(1)' \
    || log_fail "TEST-7003: a known age must be recorded even under the threshold: $(tail -1 "$ev")"
  log_pass "TEST-7003: --park-stale blocks one item, writes one event, and the next scan omits it"
}

test_7004_parked_not_picked_up() {  # TEST-7004 / Spec-AC-05
  setup
  local r; r="$(mk_root t7004)"
  add_item "$r" item-f in_progress implementation
  set_focus "$r" item-f
  add_event "$r" item-f 20
  (cd "$r" && env -u AAI_ROLE node "$STATE_CLI" --state docs/ai/STATE.yaml set-code-review --scope "docs/x.md" >/dev/null 2>&1) || log_fail "TEST-7004: fixture scope"
  local out="$TEST_DIR/t7004.out" rc=0
  (cd "$r" && env -u AAI_ROLE node "$CHECK" --repair --park-stale item-f docs/ai/STATE.yaml > "$out" 2>&1) || log_fail "TEST-7004: park failed: $(cat "$out")"
  (cd "$r" && node "$DISPATCH" --state docs/ai/STATE.yaml --root . > "$out" 2>/dev/null) || rc=$?
  [[ $rc -eq 3 ]] || log_fail "TEST-7004: dispatch on a parked focus must exit 3 (rc=$rc): $(cat "$out")"
  node -e 'const o=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));if(!(o.rule==="4p"&&o.reasons.includes("focus_work_item_parked")))process.exit(1)' "$out" \
    || log_fail "TEST-7004: want rule 4p focus_work_item_parked: $(cat "$out")"

  rc=0
  git init -q "$r" || log_fail "TEST-7004: git init failed"
  (cd "$r" && node "$SCOPE_CLI" --from-state --state docs/ai/STATE.yaml --strict > "$out" 2>&1) || rc=$?
  [[ $rc -ne 0 ]] || log_fail "TEST-7004: check-committed-scope --strict must fail on a parked focus"
  grep -qF "parked work item" "$out" || log_fail "TEST-7004: scope check must name the parked focus: $(cat "$out")"

  # An unreadable EVENTS ledger is named, never read as empty: --stale warns,
  # and the scope check fails closed because it cannot see a park.
  local r3; r3="$(mk_root t7004c)"
  add_item "$r3" item-g in_progress implementation
  set_focus "$r3" item-g
  (cd "$r3" && env -u AAI_ROLE node "$STATE_CLI" --state docs/ai/STATE.yaml set-code-review --scope "docs/x.md" >/dev/null 2>&1) || log_fail "TEST-7004: fixture scope (r3)"
  rm -f "$r3/docs/ai/EVENTS.jsonl"; mkdir -p "$r3/docs/ai/EVENTS.jsonl"
  stale_out "$r3" > "$out" || true
  [[ "$(count_lines "$out" "WARN: could not read docs/ai/EVENTS.jsonl")" -eq 1 ]] || log_fail "TEST-7004: --stale must name the unreadable EVENTS ledger: $(cat "$out")"
  git init -q "$r3" || log_fail "TEST-7004: git init failed (r3)"
  rc=0
  (cd "$r3" && node "$SCOPE_CLI" --from-state --state docs/ai/STATE.yaml --strict > "$out" 2>&1) || rc=$?
  [[ $rc -ne 0 ]] || log_fail "TEST-7004: check-committed-scope --strict must fail closed on an unreadable EVENTS ledger"
  grep -qF "EVENTS.jsonl could not be read" "$out" || log_fail "TEST-7004: scope check must name the unreadable EVENTS ledger: $(cat "$out")"

  # Open-intake candidate: blocked without a park event is listed; parked is not.
  local r2; r2="$(mk_root t7004b)"
  add_item "$r2" focus2 done closed
  set_focus "$r2" focus2
  add_item "$r2" item-other blocked implementation
  printf -- '---\nid: item-other\ntype: change\nstatus: draft\n---\n# item-other\n' > "$r2/docs/issues/CHANGE-0002-item-other.md"
  local probe='import(process.argv[2]).then(m=>{const {snapshot}=m.buildSnapshot(process.argv[3]+"/docs/ai/STATE.yaml",process.argv[3]);const refs=(snapshot.open_intakes||[]).map(c=>c.ref_id);process.stdout.write(refs.join(","))})'
  local listed; listed="$(node -e "$probe" probe "$DISPATCH" "$r2")"
  [[ ",$listed," == *",item-other,"* ]] || log_fail "TEST-7004: a blocked, unparked item's intake must stay a candidate (got '$listed')"
  (cd "$r2" && env -u AAI_ROLE node "$STATE_CLI" --state docs/ai/STATE.yaml set-phase --ref item-other --phase implementation --status in_progress >/dev/null 2>&1)
  (cd "$r2" && env -u AAI_ROLE node "$CHECK" --repair --park-stale item-other docs/ai/STATE.yaml > "$out" 2>&1) || log_fail "TEST-7004: park item-other failed: $(cat "$out")"
  listed="$(node -e "$probe" probe "$DISPATCH" "$r2")"
  [[ ",$listed," != *",item-other,"* ]] || log_fail "TEST-7004: a parked item's intake must not be a candidate (got '$listed')"
  log_pass "TEST-7004: a parked focus gets rule 4p, a parked intake is no candidate, the PR scope check refuses it"
}

test_7005_threshold_override() {  # TEST-7005 / Spec-AC-06
  setup
  local r; r="$(mk_root t7005)"
  add_item "$r" d20 in_progress implementation
  add_item "$r" d40 in_progress implementation
  add_event "$r" d20 20
  add_event "$r" d40 40
  local out="$TEST_DIR/t7005.out"
  printf 'stale_work_item_days: 30\n' > "$r/docs/ai/project-config.yaml"
  stale_out "$r" > "$out" || true
  [[ "$(count_lines "$out" "stale work item d20 ")" -eq 0 ]] || log_fail "TEST-7005: 30 days must hide the 20-day item: $(cat "$out")"
  line_has "$out" "stale work item d40 " "threshold 30" || log_fail "TEST-7005: the 40-day item must be listed with threshold 30: $(cat "$out")"
  printf 'stale_work_item_days: abc\n' > "$r/docs/ai/project-config.yaml"
  stale_out "$r" > "$out" || true
  line_has "$out" "stale work item d20 " "threshold 14" || log_fail "TEST-7005: an invalid value falls back to 14: $(cat "$out")"
  local notes; notes="$(grep -c '^NOTE:' "$out" || true)"
  [[ "${notes:-0}" -eq 1 ]] && line_has "$out" "NOTE:" stale_work_item_days \
    || log_fail "TEST-7005: want exactly one NOTE naming stale_work_item_days: $(cat "$out")"
  printf 'stale_work_item_days: 30\nrouting_override@claude:\n  Planning: claude-opus-5-5\n' > "$r/docs/ai/project-config.yaml"
  node -e 'import(process.argv[1]).then(m=>{const c=m.loadProjectConfig(process.argv[2]);if(c.status!=="ok"||!c.overrides.claude||c.overrides.claude.Planning!=="claude-opus-5-5"){console.error(JSON.stringify(c));process.exit(1)}})' \
    "$PROJECT_ROOT/.aai/scripts/lib/project-config.mjs" "$r" || log_fail "TEST-7005: project config with the key must stay ok and keep its routing override"
  log_pass "TEST-7005: stale_work_item_days overrides N, an invalid value uses 14 with one NOTE, the config stays ok"
}

test_7006_ride_start_block_once() {  # TEST-7006 / Spec-AC-07
  setup
  local r; r="$(mk_root t7006)"
  add_item "$r" item-f in_progress implementation
  add_item "$r" item-s in_progress implementation
  set_focus "$r" item-f
  add_event "$r" item-f 1
  add_event "$r" item-s 20
  local o1="$TEST_DIR/t7006.1" e1="$TEST_DIR/t7006.1e" rc1=0 rc2=0 rc3=0
  (cd "$r" && node "$DISPATCH" --state docs/ai/STATE.yaml --root . --human > "$o1" 2> "$e1") || rc1=$?
  [[ "$(count_lines "$e1" "stale work item item-s ")" -eq 1 ]] || log_fail "TEST-7006: the first tick must print the stale block once: $(cat "$e1")"
  printf '{"tick":1,"scope":"item-f","role":"Planning"}\n' > "$r/docs/ai/LOOP_TICKS.jsonl"
  (cd "$r" && node "$DISPATCH" --state docs/ai/STATE.yaml --root . --human > "$TEST_DIR/t7006.2" 2> "$TEST_DIR/t7006.2e") || rc2=$?
  [[ "$(count_lines "$TEST_DIR/t7006.2e" "INV-15")" -eq 0 ]] || log_fail "TEST-7006: a later tick of the same ride must print nothing: $(cat "$TEST_DIR/t7006.2e")"
  rm -f "$r/docs/ai/LOOP_TICKS.jsonl"
  add_event "$r" item-s 0
  (cd "$r" && node "$DISPATCH" --state docs/ai/STATE.yaml --root . --human > "$TEST_DIR/t7006.3" 2> "$TEST_DIR/t7006.3e") || rc3=$?
  [[ "$(count_lines "$TEST_DIR/t7006.3e" "INV-15")" -eq 0 ]] || log_fail "TEST-7006: no stale item must print nothing: $(cat "$TEST_DIR/t7006.3e")"
  [[ $rc1 -eq $rc3 && $rc2 -eq $rc3 ]] || log_fail "TEST-7006: the block must not change the exit code ($rc1/$rc2/$rc3)"
  local rv f
  rv='const o=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.stdout.write(o.rule+"/"+o.verdict)'
  [[ "$(node -e "$rv" "$o1")" == "$(node -e "$rv" "$TEST_DIR/t7006.3")" ]] || log_fail "TEST-7006: the block must not change rule or verdict"
  f="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  grep -qF 'check-state.mjs --stale' "$f" || log_fail "TEST-7006: SKILL_PR must run check-state.mjs --stale"
  grep -qF 'never stops the PR' "$f" || log_fail "TEST-7006: SKILL_PR must say the stale list never stops the PR"
  f="$PROJECT_ROOT/.aai/SKILL_CHECK_STATE.prompt.md"
  for needle in 'INV-15' '--close-stale' '--park-stale'; do
    grep -qF -- "$needle" "$f" || log_fail "TEST-7006: SKILL_CHECK_STATE must name $needle"
  done
  log_pass "TEST-7006: the ride's first tick prints the block once, later ticks and clean states print nothing, exit and rule unchanged"
}

main() {
  echo "Testing $TEST_NAME (stale STATE work items)"
  setup
  test_7000_stale_item_warns
  test_7001_recent_silent_unknown_warns
  test_7002_close_stale_one_item
  test_7003_park_stale_one_item
  test_7004_parked_not_picked_up
  test_7005_threshold_override
  test_7006_ride_start_block_once
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -gt 0 ]]; then
    setup
    declare -F "$1" >/dev/null || log_fail "unknown test function: $1"
    "$1"
  else
    main
  fi
fi
