#!/usr/bin/env bash
#
# Test: SPEC downstream-rides-ask-no-governance-questions — a downstream
# project's ride asks the owner nothing before the merge checkpoint.
# TEST-1207, TEST-1210 .. TEST-1214, TEST-1216.
#
# The roadmap FILE is the posture switch (absent = autopilot, present =
# governed). This suite crosses the seams by running the REAL consumer scripts
# in a fixture project that carries a copy of .aai/scripts/ (whole lib/) and
# uses DEFAULT paths (no --roadmap, no --ledger): the vendored-downstream
# posture. Prose rows pin the canon sentences the agent reads.
#
# set -u like the sibling suites; exit codes are captured as rc=0; cmd || rc=$?.

set -u
TEST_NAME="test-aai-downstream-autopilot"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SHIP="$PROJECT_ROOT/.aai/SKILL_SHIP.prompt.md"
PR="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
LOOP="$PROJECT_ROOT/.aai/system/AUTONOMOUS_LOOP.md"
COMMON="$PROJECT_ROOT/.aai/ROLE_COMMON.md"

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_info() { echo "INFO: $*"; }
log_skip() { echo "SKIP: $*"; exit 42; }
command -v node >/dev/null 2>&1 || log_skip "node not found"

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-downstream.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT

REF="fixture-ride"

# mk_project <name> — a fixture downstream project: vendored scripts (whole
# lib/, per the test-aai-orchestration-dispatch TEST-567 precedent), an empty
# decisions ledger, one frozen spec, one open intake. NO docs/ai/roadmap.yaml.
mk_project() {
  local d="$TEST_DIR/$1"
  # HAZ-CD: guard BEFORE the rm -rf, never after (code review NB-4).
  [[ -n "$d" && "$d" = /* ]] || { echo "mk_project: fixture path not absolute: '$d'" >&2; exit 1; }
  rm -rf "$d"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/ai" "$d/docs/specs" "$d/docs/issues"
  cp "$PROJECT_ROOT"/.aai/scripts/{ride-select,spec-amend,follow-ups,orchestration-dispatch,round-budget,select-suites}.mjs "$d/.aai/scripts/"
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  : > "$d/docs/ai/decisions.jsonl"
  cat > "$d/docs/specs/SPEC-0001-fx.md" <<MD
---
id: spec-$REF
type: spec
number: 1
status: implementing
links:
  requirement: docs/issues/CHANGE-0002-fx.md
  pr: []
  commits: []
---

# Spec fixture

SPEC-FROZEN: true
MD
  cat > "$d/docs/issues/CHANGE-0002-fx.md" <<MD
---
id: $REF
type: change
number: 2
status: draft
links:
  pr: []
  commits: []
---

# Fixture intake
MD
  printf '%s' "$d"
}

# in_project <dir> <cmd...> — run from the fixture root; stdout+stderr to
# $OUT, exit code to $RC. HAZ-CD: verified non-empty and absolute.
OUT=""; RC=0
in_project() {
  local d="$1"; shift
  [[ -n "$d" && "$d" = /* ]] || log_fail "in_project: path not absolute: '$d'"
  RC=0
  ( cd "$d" && "$@" ) > "$TEST_DIR/run.out" 2>&1 || RC=$?
  OUT="$(cat "$TEST_DIR/run.out")"
}

# section <file> <start-regex> <end-regex> — lines from the first start match
# up to (not including) the next end match.
section() {
  awk -v s="$2" -v e="$3" '
    started && $0 ~ e { exit }
    $0 ~ s { started = 1 }
    started { print }
  ' "$1"
}

has() { [[ "$1" == *"$2"* ]]; }

test_1207_dispatch_gate_agrees_with_cli_gate() {
  log_info "Test: dispatch open-intake gate.admitted equals the CLI gate verdict for absent, directory, malformed and eloop (self-symlink) roadmap roots (TEST-1207)..."
  local kind d cli_rc admitted consulted want_consulted
  for kind in absent directory malformed eloop; do
    d="$(mk_project "t1207-$kind")"
    case "$kind" in
      directory) mkdir -p "$d/docs/ai/roadmap.yaml" ;;
      malformed) printf 'this is not a roadmap\n' > "$d/docs/ai/roadmap.yaml" ;;
      eloop) ln -s "$d/docs/ai/roadmap.yaml" "$d/docs/ai/roadmap.yaml" ;;
    esac
    cat > "$d/docs/ai/STATE.yaml" <<YAML
project_status: active
current_focus:
  type: intake_change
  ref_id: CHANGE-0001
  primary_path: docs/issues/CHANGE-0001-none.md
active_work_items:
  - ref_id: CHANGE-0001
    status: done
    phase: validation
    primary_path: docs/issues/CHANGE-0001-none.md
code_review:
  required: true
  status: pass
last_validation:
  status: pass
  ref_id: CHANGE-0001
human_input:
  required: false
  question: null
YAML
    in_project "$d" node .aai/scripts/ride-select.mjs gate --ref "$REF" --intake docs/issues/CHANGE-0002-fx.md
    cli_rc=$RC
    local snap
    ( cd "$d" && node --input-type=module -e '
      import { buildSnapshot } from "./.aai/scripts/orchestration-dispatch.mjs";
      import path from "node:path";
      const root = process.argv[1];
      const { snapshot, problems } = buildSnapshot(path.join(root, "docs/ai/STATE.yaml"), root);
      if (!snapshot) { process.stdout.write("problems:" + problems.join(",")); process.exit(0); }
      const c = (snapshot.open_intakes || []).find((x) => x.ref_id === process.argv[2]);
      process.stdout.write(c && c.gate ? `${c.gate.admitted} ${c.gate.consulted}` : "none");
    ' "$d" "$REF" ) > "$TEST_DIR/snap.out" 2>&1 || log_fail "TEST-1207 ($kind): buildSnapshot probe crashed: $(cat "$TEST_DIR/snap.out")"
    snap="$(cat "$TEST_DIR/snap.out")"
    admitted="${snap%% *}"; consulted="${snap##* }"
    [[ "$snap" != "none" ]] || log_fail "TEST-1207 ($kind): the fixture intake was not an open-intake candidate"
    if [[ "$cli_rc" -eq 0 ]]; then
      [[ "$admitted" == "true" ]] || log_fail "TEST-1207 ($kind): CLI gate exit 0 but dispatch admitted=$admitted"
    else
      [[ "$admitted" == "false" ]] || log_fail "TEST-1207 ($kind): CLI gate exit $cli_rc but dispatch admitted=$admitted"
    fi
    want_consulted="true"; [[ "$kind" == "absent" ]] && want_consulted="false"
    [[ "$consulted" == "$want_consulted" ]] || log_fail "TEST-1207 ($kind): consulted=$consulted, want $want_consulted"
    if [[ "$kind" == "absent" ]]; then
      [[ "$cli_rc" -eq 0 ]] || log_fail "TEST-1207: absent positive control: CLI gate must exit 0, got $cli_rc"
    else
      [[ "$cli_rc" -eq 1 ]] || log_fail "TEST-1207 ($kind): negative control: CLI gate must exit 1, got $cli_rc"
    fi
  done
  log_pass "TEST-1207: dispatch and CLI gate agree on absent (admit, not consulted), directory, malformed and eloop (refuse, consulted)"
}

test_1210_ship_step_1a_absent_admit() {
  log_info "Test: SKILL_SHIP 1a states the absent-roadmap admit and the stop reason, step 6 carries a ride gate line (TEST-1210)..."
  local one_a step6
  one_a="$(section "$SHIP" '^   1a\. RIDE GATE' '^   1b\. ')"
  step6="$(section "$SHIP" '^6\. MERGE CHECKPOINT' '^7\. ')"
  [[ -n "$one_a" ]] || log_fail "TEST-1210: SKILL_SHIP step 1a not found"
  has "$one_a" 'roadmap absent' || log_fail "TEST-1210: step 1a must name the 'roadmap absent' admit"
  has "$one_a" 'roadmap absent, gate not consulted (autopilot default)' || log_fail "TEST-1210: step 1a must carry the rationale text 'roadmap absent, gate not consulted (autopilot default)'"
  has "$one_a" 'a present but unreadable or invalid roadmap' || log_fail "TEST-1210: step 1a stop reason must read 'a present but unreadable or invalid roadmap'"
  has "$one_a" 'an unreadable roadmap' && log_fail "TEST-1210: step 1a must not keep the bare 'an unreadable roadmap' stop reason"
  [[ -n "$step6" ]] || log_fail "TEST-1210: SKILL_SHIP step 6 not found"
  has "$step6" 'ride gate:' || log_fail "TEST-1210: step 6 must carry a 'ride gate:' line"
  log_pass "TEST-1210: SKILL_SHIP 1a absent-admit + rationale + stop reason, step 6 ride gate line"
}

test_1211_signoff_none_is_the_no_question_default() {
  log_info "Test: four canon surfaces state signoff none is the autonomous default with no mid-ride owner question; step 6 signs on merge line (TEST-1211)..."
  local name body
  local sentence='`--signoff none` is the autonomous default'
  local secs=(
    "AUTONOMOUS_LOOP 6a|$(section "$LOOP" '^### 6a\)' '^### 6b|^## ')"
    "SKILL_PR AMENDMENT GATE|$(section "$PR" '^   - AMENDMENT GATE' '^   - [A-Z]')"
    "ROLE_COMMON POST-FREEZE|$(section "$COMMON" '^## POST-FREEZE SPEC AMENDMENT' '^## [A-Z]')"
    "SKILL_SHIP AUTOPILOT DEFAULTS|$(section "$SHIP" '^AUTOPILOT DEFAULTS' '^RUN')"
  )
  local entry
  for entry in "${secs[@]}"; do
    name="${entry%%|*}"; body="${entry#*|}"
    [[ -n "$body" ]] || log_fail "TEST-1211: section not found: $name"
    has "$body" "$sentence" || log_fail "TEST-1211: $name must state: $sentence"
    has "$body" 'never asked mid-ride' || log_fail "TEST-1211: $name must say the owner is 'never asked mid-ride'"
  done
  local step6
  step6="$(section "$SHIP" '^6\. MERGE CHECKPOINT' '^7\. ')"
  # spec-merge-direction-signs-amendments D10 supersedes the step 6 'owed sign-offs:' line:
  # the owner's merge direction signs the ride's contract amendments, listed as 'signs on merge:'.
  has "$step6" 'signs on merge:' || log_fail "TEST-1211: SKILL_SHIP step 6 must carry a 'signs on merge:' line"
  has "$step6" 'spec-amend.mjs list --json' || log_fail "TEST-1211: the signs on merge line must name 'spec-amend.mjs list --json'"
  if has "$step6" 'owed sign-offs'; then log_fail "TEST-1211: step 6 still asks for 'owed sign-offs'"; fi
  log_pass "TEST-1211: signoff none default stated on four surfaces, step 6 signs on merge line"
}

test_1212_fixture_project_rides_with_no_question() {
  log_info "Test: fixture project, default paths: gate ADMIT, amend --signoff none, list --strict unsigned-tracked=1, no question text (TEST-1212)..."
  local d all=""
  d="$(mk_project t1212)"
  [[ ! -e "$d/docs/ai/roadmap.yaml" ]] || log_fail "TEST-1212: fixture must carry no roadmap"
  in_project "$d" node .aai/scripts/ride-select.mjs gate --ref "$REF" --intake docs/issues/CHANGE-0002-fx.md
  [[ "$RC" -eq 0 ]] || log_fail "TEST-1212: gate must exit 0 on the no-roadmap fixture, got $RC: $OUT"
  has "$OUT" 'ADMIT' || log_fail "TEST-1212: gate must print ADMIT: $OUT"
  all+="$OUT"$'\n'
  in_project "$d" node .aai/scripts/spec-amend.mjs add --spec docs/specs/SPEC-0001-fx.md --ref "$REF" --what "fixture amendment" --why "fixture reason" --signoff none
  [[ "$RC" -eq 0 ]] || log_fail "TEST-1212: spec-amend add --signoff none must exit 0, got $RC: $OUT"
  all+="$OUT"$'\n'
  in_project "$d" node .aai/scripts/spec-amend.mjs list --strict
  [[ "$RC" -eq 0 ]] || log_fail "TEST-1212: spec-amend list --strict must exit 0, got $RC: $OUT"
  has "$OUT" 'unsigned-tracked=1' || log_fail "TEST-1212: list --strict must report unsigned-tracked=1: $OUT"
  all+="$OUT"$'\n'
  [[ ! -e "$d/docs/ai/roadmap.yaml" ]] || log_fail "TEST-1212: the ride must not create a roadmap file"
  has "$all" '?' && log_fail "TEST-1212: ride output contains a question mark: $all"
  has "$all" 'AskUserQuestion' && log_fail "TEST-1212: ride output names AskUserQuestion"
  has "$all" 'owner must' && log_fail "TEST-1212: ride output contains 'owner must'"
  log_pass "TEST-1212: no-roadmap fixture rides gate -> amend -> strict list with no question text"
}

test_1213_malformed_roadmap_still_refuses() {
  log_info "Test: the same fixture with a malformed roadmap makes gate exit 1 (TEST-1213, negative control)..."
  local d
  d="$(mk_project t1213)"
  printf 'this is not a roadmap\n' > "$d/docs/ai/roadmap.yaml"
  in_project "$d" node .aai/scripts/ride-select.mjs gate --ref "$REF" --intake docs/issues/CHANGE-0002-fx.md
  [[ "$RC" -eq 1 ]] || log_fail "TEST-1213: gate with a malformed roadmap must exit 1, got $RC: $OUT"
  has "$OUT" 'REFUSED' || log_fail "TEST-1213: the refusal must say REFUSED: $OUT"
  log_pass "TEST-1213: a present but malformed roadmap still refuses (exit 1)"
}

test_1214_followups_lists_one_amend_item() {
  log_info "Test: after the fixture add, follow-ups list --status open --ref prints exactly one fu-amend line (TEST-1214)..."
  local d n=0 line
  d="$(mk_project t1214)"
  in_project "$d" node .aai/scripts/spec-amend.mjs add --spec docs/specs/SPEC-0001-fx.md --ref "$REF" --what "fixture amendment" --why "fixture reason" --signoff none
  [[ "$RC" -eq 0 ]] || log_fail "TEST-1214: add must exit 0, got $RC: $OUT"
  in_project "$d" node .aai/scripts/follow-ups.mjs list --status open --ref "$REF"
  [[ "$RC" -eq 0 ]] || log_fail "TEST-1214: follow-ups list must exit 0, got $RC: $OUT"
  while IFS= read -r line; do
    [[ "$line" =~ ^open[[:space:]]+fu-amend- ]] && n=$((n + 1))
  done <<< "$OUT"
  [[ "$n" -eq 1 ]] || log_fail "TEST-1214: want exactly one fu-amend item line, got $n: $OUT"
  # negative control: a different ref lists none
  in_project "$d" node .aai/scripts/follow-ups.mjs list --status open --ref some-other-ride
  has "$OUT" 'fu-amend-' && log_fail "TEST-1214: negative control: another ref must list no fu-amend item: $OUT"
  log_pass "TEST-1214: follow-ups list for the ride ref prints exactly one fu-amend item"
}

test_1216_suite_map_row_selects_this_suite() {
  log_info "Test: suite-map carries exactly one aai-downstream-autopilot row and a SKILL_SHIP diff selects it (TEST-1216)..."
  local rows sel ff
  rows="$(awk '/^  aai-downstream-autopilot:/ { n++ } END { print n + 0 }' "$PROJECT_ROOT/tests/skills/suite-map.yaml")"
  [[ "$rows" -eq 1 ]] || log_fail "TEST-1216: want exactly one aai-downstream-autopilot row in suite-map.yaml, got $rows"
  ff="$TEST_DIR/changed.txt"
  printf '.aai/SKILL_SHIP.prompt.md\n' > "$ff"
  ( cd "$PROJECT_ROOT" && node .aai/scripts/select-suites.mjs --files-from "$ff" ) > "$TEST_DIR/sel.out" 2>&1 || log_fail "TEST-1216: select-suites failed: $(cat "$TEST_DIR/sel.out")"
  sel="$(cat "$TEST_DIR/sel.out")"
  has "$sel" 'SELECTED aai-downstream-autopilot' || log_fail "TEST-1216: a SKILL_SHIP diff must select aai-downstream-autopilot: $sel"
  log_pass "TEST-1216: suite-map row present once and selected for a SKILL_SHIP diff"
}

# Spec-AC-08 (SPEC spec-skill-description-canonical-prompt-pointer D6): an /aai-ship turn never ends silently.
test_4137_ship_end_of_turn_invariant() {
  log_info "Test: SKILL_SHIP holds the END-OF-TURN INVARIANT rule and parks default 2 as HITL-7 (TEST-4137)..."
  local rules d2 w
  rules="$(section "$SHIP" '^STRICT RULES' '^NO-SUCH-END$')"
  d2="$(section "$SHIP" '^2\. Worktree gate' '^3\. Clarifications')"
  [[ -n "$rules" ]] || log_fail "TEST-4137: SKILL_SHIP has no STRICT RULES section"
  [[ -n "$d2" ]] || log_fail "TEST-4137: SKILL_SHIP has no autopilot default 2"
  for w in 'END-OF-TURN INVARIANT' 'ride-status.mjs' 'set-human-input' '(a) the step 6 summary with the PR URL' 'the HITL block with' 'human_input.required true' 'printed verbatim' 'blocker: none' '(d) the INPUT question for the need' '(e) waiting for an in-flight' 'never re-dispatch it' 'has not returned is not a park'; do
    has "$rules" "$w" || log_fail "TEST-4137: the STRICT RULES section lacks [$w]"
  done
  for w in 'HITL-7' 'set-human-input' 'HITL block'; do
    has "$d2" "$w" || log_fail "TEST-4137: autopilot default 2 lacks [$w]"
  done
  log_pass "TEST-4137: SKILL_SHIP names the end-of-turn invariant and the HITL-7 park"
}

# Spec-AC-09: the command the invariant prescribes really blocks the ride (S4: prompt text -> state.mjs -> ride-status).
test_4138_park_command_blocks_the_ride() {
  log_info "Test: the park command extracted from SKILL_SHIP turns ride-status blocker none into human_input (TEST-4138)..."
  local d cmd status
  local -a words
  d="$(mk_project t4138)"
  mkdir -p "$d/.aai/templates"
  cp "$PROJECT_ROOT"/.aai/scripts/{state,ride-status,pr-platform}.mjs "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/templates/STATE_TEMPLATE.yaml" "$d/docs/ai/STATE.yaml"
  in_project "$d" git init -q -b main
  in_project "$d" node .aai/scripts/state.mjs set-focus --type intake_change --ref "$REF" --path docs/issues/CHANGE-0002-fx.md
  [[ "$RC" -eq 0 ]] || log_fail "TEST-4138: set-focus must exit 0, got $RC: $OUT"
  in_project "$d" node .aai/scripts/ride-status.mjs --json
  has "$OUT" '"blocker":{"kind":"none"' || log_fail "TEST-4138: the fixture ride must read blocker none first: $OUT"
  cmd="$(grep -o -m 1 'node \.aai/scripts/state\.mjs set-human-input --required true --reason "<why>" --question "<what to decide>"' "$SHIP")"
  [[ -n "$cmd" ]] || log_fail "TEST-4138: SKILL_SHIP carries no set-human-input park command"
  cmd="${cmd//<why>/scratch-park}"; cmd="${cmd//<what to decide>/which-way}"; cmd="${cmd//\"/}"
  read -r -a words <<< "$cmd"
  in_project "$d" "${words[@]}"
  [[ "$RC" -eq 0 ]] || log_fail "TEST-4138: the prescribed command must exit 0, got $RC: $OUT"
  in_project "$d" node .aai/scripts/ride-status.mjs --json
  status="$OUT"
  has "$status" '"blocker":{"kind":"human_input","detail":"which-way"}' || log_fail "TEST-4138: ride-status must read human_input with the question, got: $status"
  has "$status" '"kind":"none"' && log_fail "TEST-4138: negative control: no blocker may still read none: $status"
  log_pass "TEST-4138: the park command blocks the ride and ride-status reads it back"
}

# Corpus scanner (spec-nested-ride-stalls-on-background-child): split each file into
# paragraphs and list items, join continuation lines, and print FILE<TAB>UNIT for every
# unit that names an in-flight dispatch as a turn end. Shared by the live corpus and the
# planted fixture so both run one code path.
in_flight_exception_units() {
  awk '
    function flush() { if (u != "" && tolower(u) ~ /in-flight[[:space:]]+dispatch/ && tolower(u) ~ /turn/) print FILENAME "\t" u; u = "" }
    FNR == 1 { flush() }
    /^[[:space:]]*$/ { flush(); next }
    /^[[:space:]]*([-*]|[0-9]+[.)])[[:space:]]/ { flush() }
    { line = $0; sub(/^[[:space:]]+/, "", line); u = (u == "" ? line : u " " line) }
    END { flush() }
  ' "$@"
}

# Spec-AC-01: every in-flight-dispatch end-of-turn exception is limited to the top-level session.
test_5470_in_flight_exception_top_level_only() {
  log_info "Test: every in-flight-dispatch end-of-turn exception names the top-level session (TEST-5470)..."
  local units bad n planted
  units="$(in_flight_exception_units "$PROJECT_ROOT"/.aai/*.md "$PROJECT_ROOT"/.aai/system/*.md)"
  n="$(printf '%s\n' "$units" | awk 'NF { c++ } END { print c + 0 }')"
  bad="$(printf '%s\n' "$units" | awk 'NF && index($0, "top-level session") == 0 { sub(/\t.*/, ""); print }')"
  [[ -z "$bad" ]] || log_fail "TEST-5470: an in-flight-dispatch turn end is not limited to the top-level session in: $bad"
  [[ "$n" -ge 3 ]] || log_fail "TEST-5470: want at least 3 exception units (SKILL_SHIP, ROLE_COMMON, SUBAGENT_PROTOCOL), got $n"
  planted="$TEST_DIR/planted.md"
  printf 'Intro.\n\n- A turn may end while\n  an in-flight dispatch runs.\n- Unrelated item.\n' > "$planted"
  units="$(in_flight_exception_units "$planted")"
  [[ "$units" == *"in-flight dispatch runs."* && "$units" != *"Unrelated"* ]] || log_fail "TEST-5470: negative control: the scanner must flag exactly the planted unit, got: $units"
  log_pass "TEST-5470: $n in-flight-dispatch exception units, each limited to the top-level session; planted unit flagged"
}

# Spec-AC-02: SUBAGENT_PROTOCOL states the nested-dispatch foreground rule, harness-neutral.
test_5471_protocol_nested_dispatch_rule() {
  log_info "Test: SUBAGENT_PROTOCOL holds the Nested dispatch foreground rule (TEST-5471)..."
  local sec w
  sec="$(awk '/^## Nested dispatch/ { p = 1; print; next } p && /^## / { exit } p { print }' "$PROJECT_ROOT/.aai/SUBAGENT_PROTOCOL.md" | tr '\n' ' ' | tr -s ' ')"
  [[ -n "$sec" ]] || log_fail "TEST-5471: SUBAGENT_PROTOCOL.md has no '## Nested dispatch' section"
  for w in 'dispatches its child roles in the foreground' 'same turn' 'never ends its turn' 'a child or a sweep' 'top-level session' 'stalled' 'PR URL' 'HITL block' 'refusal' 'STATE' 'resumes'; do
    has "$sec" "$w" || log_fail "TEST-5471: the Nested dispatch section lacks [$w]"
  done
  for w in 'run_in_background' 'spawn_agent' 'SendMessage' 'Agent tool' 'Task tool'; do
    has "$sec" "$w" && log_fail "TEST-5471: the Nested dispatch section names a harness tool [$w]"
  done
  log_pass "TEST-5471: the Nested dispatch rule is present and harness-neutral"
}

# Spec-AC-03: the prompts that dispatch or coordinate rides point to the one rule; the suite map selects this suite.
test_5472_nested_dispatch_pointers() {
  log_info "Test: SKILL_SHIP, ROLE_COMMON, SKILL_LOOP and SKILL_ISSUES point to Nested dispatch (TEST-5472)..."
  local f ff sel
  for f in SKILL_SHIP.prompt.md ROLE_COMMON.md SKILL_LOOP.prompt.md SKILL_ISSUES.prompt.md; do
    grep -qF 'SUBAGENT_PROTOCOL.md "Nested dispatch"' "$PROJECT_ROOT/.aai/$f" || log_fail "TEST-5472: .aai/$f lacks the pointer to SUBAGENT_PROTOCOL.md \"Nested dispatch\""
  done
  ff="$TEST_DIR/changed-5472.txt"
  printf '.aai/SUBAGENT_PROTOCOL.md\n' > "$ff"
  ( cd "$PROJECT_ROOT" && node .aai/scripts/select-suites.mjs --files-from "$ff" ) > "$TEST_DIR/sel-5472.out" 2>&1 || log_fail "TEST-5472: select-suites failed: $(cat "$TEST_DIR/sel-5472.out")"
  sel="$(cat "$TEST_DIR/sel-5472.out")"
  has "$sel" 'SELECTED aai-downstream-autopilot' || log_fail "TEST-5472: a SUBAGENT_PROTOCOL diff must select aai-downstream-autopilot: $sel"
  log_pass "TEST-5472: four pointers present; a SUBAGENT_PROTOCOL diff selects this suite"
}

# Spec-AC-05: the consumer-visible change carries one CHANGELOG heading.
test_5473_changelog_entry() {
  log_info "Test: CHANGELOG.md holds the nested-dispatch entry heading once (TEST-5473)..."
  local n
  # Either the unreleased heading or, after a release rolls it, the dated one (one-world: survives a rollup).
  n="$(grep -cE '^## (\[unreleased\]|\[v?[0-9]{4}\.[0-9]{2}\.[0-9]{2}\]) — fix: a ride dispatched as a subagent waits for its own children in the foreground$' "$PROJECT_ROOT/CHANGELOG.md" || true)"
  [[ "$n" -eq 1 ]] || log_fail "TEST-5473: want exactly one nested-dispatch CHANGELOG heading, got $n"
  log_pass "TEST-5473: CHANGELOG.md holds the heading once"
}

# Spec-AC-01: the per-dispatch contract carries the foreground-wait line, as a plain line and not a hazard bullet.
test_5474_contract_foreground_wait_line() {
  log_info "Test: SUBAGENT_CONTRACT.md holds the foreground-wait line once (TEST-5474)..."
  local c="$PROJECT_ROOT/.aai/SUBAGENT_CONTRACT.md" hits line n w
  hits="$(grep -F 'bounded foreground polls' "$c" || true)"
  [[ -n "$hits" ]] || log_fail "TEST-5474: no contract line holds 'bounded foreground polls'"
  [[ "$(printf '%s\n' "$hits" | wc -l | tr -d ' ')" -eq 1 ]] || log_fail "TEST-5474: want exactly one such contract line"
  line="$hits"
  for w in 'in the foreground' 'within this turn' 'never end your turn while a command or child you started is still running' '70 minutes' 'SUBAGENT_PROTOCOL.md "Nested dispatch"'; do
    has "$line" "$w" || log_fail "TEST-5474: the contract line lacks [$w]"
  done
  [[ "$line" != "- "* ]] || log_fail "TEST-5474: the contract line must not be a bullet"
  n="$(wc -l < "$c" | tr -d ' ')"
  [[ "$n" -le 84 ]] || log_fail "TEST-5474: contract has $n lines, cap is 84"
  n="$(grep -c '^- HAZ-' "$c" || true)"
  [[ "$n" -eq 5 ]] || log_fail "TEST-5474: want 5 HAZ lines, got $n"
  for w in 'run_in_background' 'spawn_agent' 'SendMessage' 'Agent tool' 'Task tool'; do
    has "$line" "$w" && log_fail "TEST-5474: the contract line names a harness tool [$w]"
  done
  n="$(grep -rlF 'never end your turn while a command or child you started is still running' "$PROJECT_ROOT/.aai/" | sed "s|^$PROJECT_ROOT/||" | tr '\n' ' ')"
  [[ "$n" == ".aai/SUBAGENT_CONTRACT.md " ]] || log_fail "TEST-5474: the phrase must live only in the contract, got: $n"
  log_pass "TEST-5474: the contract line is present, plain, harness-neutral and single-sourced"
}

# Spec-AC-02: VALIDATION c2 points at the contract right where the full sweep runs.
test_5475_validation_c2_points_at_contract() {
  log_info "Test: VALIDATION c2 points at the contract after the sweep command (TEST-5475)..."
  local unit pa pp
  unit="$(awk '/^   c2\)/{f=1} /^   c3\)/{f=0} f' "$PROJECT_ROOT/.aai/VALIDATION.prompt.md" | tr '\n' ' ')"
  [[ -n "$unit" ]] || log_fail "TEST-5475: c2 unit not found"
  has "$unit" 'wait for it in the foreground (SUBAGENT_CONTRACT.md)' || log_fail "TEST-5475: c2 lacks the foreground-wait pointer"
  pa="$(awk -v s="$unit" 'BEGIN{print index(s,"aai-run-tests.sh bash tests/skills/test-framework.sh")}')"
  pp="$(awk -v s="$unit" 'BEGIN{print index(s,"wait for it in the foreground (SUBAGENT_CONTRACT.md)")}')"
  [[ "$pa" -gt 0 && "$pp" -gt "$pa" ]] || log_fail "TEST-5475: the pointer must follow the sweep command (cmd at $pa, pointer at $pp)"
  log_pass "TEST-5475: c2 carries the pointer after the sweep command"
}

# Spec-AC-03: the line reaches every role payload through the real build.
test_5476_every_role_payload_carries_wait_line() {
  log_info "Test: every role payload carries the wait line exactly once (TEST-5476)..."
  local roles r out n cnt=0
  roles="$(awk '/^roles:/{f=1;next} f && /^  [^ ]/{sub(/:.*/,"");sub(/^  /,"");print;next} f && /^[^ ]/{f=0}' "$PROJECT_ROOT/.aai/system/CANON.yaml")"
  while IFS= read -r r; do
    [[ -n "$r" ]] || continue
    cnt=$((cnt + 1))
    out="$TEST_DIR/payload-5476-$cnt.txt"
    ( cd "$PROJECT_ROOT" && node .aai/scripts/canon.mjs build --role "$r" --ref x ) > "$out" 2>&1 || log_fail "TEST-5476: canon build failed for [$r]: $(head -c 300 "$out")"
    n="$(grep -cF 'never end your turn while a command or child you started is still running' "$out" || true)"
    [[ "$n" -eq 1 ]] || log_fail "TEST-5476: role [$r] payload holds the line $n times, want 1"
  done <<< "$roles"
  [[ "$cnt" -ge 6 ]] || log_fail "TEST-5476: found only $cnt roles in CANON.yaml"
  log_pass "TEST-5476: $cnt role payloads carry the line once each"
}

# Spec-AC-04: a later edit of either file runs this suite.
test_5477_suite_map_selects_for_contract_and_validation() {
  log_info "Test: the selector picks this suite for a contract or VALIDATION diff (TEST-5477)..."
  local f ff sel i=0
  for f in .aai/SUBAGENT_CONTRACT.md .aai/VALIDATION.prompt.md; do
    i=$((i + 1))
    ff="$TEST_DIR/changed-5477-$i.txt"
    printf '%s\n' "$f" > "$ff"
    ( cd "$PROJECT_ROOT" && node .aai/scripts/select-suites.mjs --files-from "$ff" ) > "$TEST_DIR/sel-5477-$i.out" 2>&1 || log_fail "TEST-5477: select-suites failed: $(cat "$TEST_DIR/sel-5477-$i.out")"
    sel="$(cat "$TEST_DIR/sel-5477-$i.out")"
    has "$sel" 'SELECTED aai-downstream-autopilot' || log_fail "TEST-5477: a $f diff must select aai-downstream-autopilot: $sel"
  done
  log_pass "TEST-5477: both single-file diffs select this suite"
}

# Spec-AC-05: guard — no role prompt allows backgrounding a sweep.
scan_background_wording() { grep -n -i -E 'background|without waiting' "$@" || true; }
test_5478_role_prompts_never_allow_background_sweep() {
  log_info "Test: role prompts hold no backgrounding wording (TEST-5478)..."
  local f files=() hits fx
  for f in IMPLEMENTATION REMEDIATION SKILL_CODE_REVIEW SKILL_TDD VALIDATION; do files+=("$PROJECT_ROOT/.aai/$f.prompt.md"); done
  hits="$(scan_background_wording "${files[@]}")"
  [[ -z "$hits" ]] || log_fail "TEST-5478: backgrounding wording in a role prompt: $hits"
  fx="$TEST_DIR/fixture-5478.txt"
  printf 'Run the sweep in the background.\nA neutral line.\n' > "$fx"
  hits="$(scan_background_wording "$fx")"
  [[ "$(printf '%s\n' "$hits" | grep -c .)" -eq 1 ]] || log_fail "TEST-5478: the scanner must hit the planted fixture once, got: $hits"
  log_pass "TEST-5478: no backgrounding wording; the scanner bites on a planted line"
}

# Spec-AC-07: the consumer-visible change carries one CHANGELOG heading.
test_5479_changelog_entry() {
  log_info "Test: CHANGELOG.md holds the foreground-wait entry heading once (TEST-5479)..."
  local n
  n="$(grep -cE '^## (\[unreleased\]|\[v?[0-9]{4}\.[0-9]{2}\.[0-9]{2}\]) — fix: a dispatched role waits for its own sweep in the foreground$' "$PROJECT_ROOT/CHANGELOG.md" || true)"
  [[ "$n" -eq 1 ]] || log_fail "TEST-5479: want exactly one foreground-wait CHANGELOG heading, got $n"
  log_pass "TEST-5479: CHANGELOG.md holds the heading once"
}

main() {
  echo "=== $TEST_NAME ==="
  test_1207_dispatch_gate_agrees_with_cli_gate
  test_1210_ship_step_1a_absent_admit
  test_1211_signoff_none_is_the_no_question_default
  test_1212_fixture_project_rides_with_no_question
  test_1213_malformed_roadmap_still_refuses
  test_1214_followups_lists_one_amend_item
  test_1216_suite_map_row_selects_this_suite
  test_4137_ship_end_of_turn_invariant
  test_4138_park_command_blocks_the_ride
  test_5470_in_flight_exception_top_level_only
  test_5471_protocol_nested_dispatch_rule
  test_5472_nested_dispatch_pointers
  test_5473_changelog_entry
  test_5474_contract_foreground_wait_line
  test_5475_validation_c2_points_at_contract
  test_5476_every_role_payload_carries_wait_line
  test_5477_suite_map_selects_for_contract_and_validation
  test_5478_role_prompts_never_allow_background_sweep
  test_5479_changelog_entry
  echo ""
  echo "=== $TEST_NAME: ALL TESTS PASSED ==="
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then "$1"; else main; fi
fi
