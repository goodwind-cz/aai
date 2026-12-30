#!/usr/bin/env bash
#
# Test: aai-follow-ups
# (docs/specs/SPEC-0129-spec-followup-registry.md, TEST-001..005, 008, 009)
#
# Verifies .aai/scripts/follow-ups.mjs — the typed follow-up registry folded
# out of the EXISTING docs/ai/decisions.jsonl ledger (no new store):
#   TEST-001 schema + id discipline (write-refuse, read-tolerate)
#   TEST-002 query path (determinism, filters, --json, D6 exit contract)
#   TEST-003 degrade-with-NOTE + zero-network source pins
#   TEST-004 backfill accounting (K clauses -> K appended lines)
#   TEST-005 history integrity (base ledger is a byte-exact prefix)
#   TEST-008 close path (append + prove-by-re-read)
#   TEST-009 consumer seam (routine-emit fail-closed; doctor CAT-07)
#
# ALL write fixtures are scratch temp-dir ledgers — the real docs/ai tree is
# only ever READ (TEST-004/005/009 read it; none of them write it).
# bash 3.2 compatible (no ${var^^}, no declare -A, no mapfile).
#
# Pipeline discipline: this suite runs `set -euo pipefail`, so a `cmd | grep`
# whose reader exits early kills the writer with SIGPIPE and fails the suite
# on CI only (docs/knowledge/LEARNED.md test-harness shell-options trap).
# Every text match below therefore uses a here-string, never a pipe.
#
# Usage:
#   bash tests/skills/test-aai-follow-ups.sh                 # run all
#   bash tests/skills/test-aai-follow-ups.sh test_002_query_path
#
# Exit codes: 0 pass | 1 fail | 42 skipped (missing deps)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-follow-ups"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
FU="$PROJECT_ROOT/.aai/scripts/follow-ups.mjs"
ROUTINE_EMIT="$PROJECT_ROOT/.aai/scripts/routine-emit.mjs"
DOCTOR="$PROJECT_ROOT/.aai/scripts/aai-doctor.mjs"
LIVE_LEDGER="$PROJECT_ROOT/docs/ai/decisions.jsonl"
# Shared close-work-item.mjs content-hash allowlist (role-verification-guards
# unification, see the lib header): the D5 check below and
# test-aai-doc-numbering.sh TEST-029 both consult this SAME list so their
# two independently frozen invariants on that one file can never silently
# disagree again.
source "$SCRIPT_DIR/lib/close-work-item-pin.sh"
# Base-ref resolution prefers origin/main (CHANGE-0135 TEST-024 lesson,
# re-learned here on PR #257): a GitHub Actions PR checkout is detached-HEAD
# with only origin/main fetched, so a bare `main` never resolves and every
# git-based arm below degrades. Explicit override still wins.
if [[ -n "${AAI_FOLLOWUPS_BASE_REF:-}" ]]; then
  BASE_REF="$AAI_FOLLOWUPS_BASE_REF"
elif git rev-parse --verify --quiet origin/main >/dev/null 2>&1; then
  BASE_REF="origin/main"
else
  BASE_REF="main"
fi

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then echo "INFO: keeping fixture at $TEST_DIR"; return 0; fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then rm -rf "$TEST_DIR"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  [[ -f "$FU" ]] || log_fail "follow-ups.mjs not found: $FU"
  log_pass "Dependencies checked"
}

setup_fixture() { TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-follow-ups-test.XXXXXX")"; }

# --- helpers -----------------------------------------------------------------

OUT=""    # stdout of the last run_fu
ERR=""    # stderr of the last run_fu
EC=0      # exit code of the last run_fu

run_fu() {  # run_fu <args...>
  local o e
  o="$TEST_DIR/.stdout"; e="$TEST_DIR/.stderr"
  EC=0
  node "$FU" "$@" > "$o" 2> "$e" || EC=$?
  OUT="$(cat "$o")"
  ERR="$(cat "$e")"
}

# fu_read_registry_json -> FU_JSON (spec-detached-sweep-test-runs D4). One
# checked read of `list --status all --json` through run_fu. Returns 1 with
# FU_READ_ERR naming the exit status and captured stderr on a non-zero exit, or
# the byte count and stderr when the output does not parse. Never retries.
FU_JSON=""
FU_READ_ERR=""
fu_read_registry_json() {
  FU_JSON=""
  FU_READ_ERR=""
  run_fu list --status all --json
  if [[ "$EC" != 0 ]]; then
    FU_READ_ERR="follow-ups.mjs list --status all --json exited $EC (stderr: ${ERR:-<empty>})"
    return 1
  fi
  if ! printf '%s' "$OUT" | node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{try{JSON.parse(d)}catch{process.exitCode=1}})'; then
    FU_READ_ERR="follow-ups.mjs list --status all --json exited 0 but printed ${#OUT} bytes that do not parse as JSON (stderr: ${ERR:-<empty>})"
    return 1
  fi
  FU_JSON="$OUT"
}

fsize() {  # fsize <path> -> byte length (portable: node, not stat)
  node -e 'process.stdout.write(String(require("fs").statSync(process.argv[1]).size))' "$1"
}

nlines() {  # nlines <path> -> number of non-empty lines
  node -e 'const t=require("fs").readFileSync(process.argv[1],"utf8");process.stdout.write(String(t.split("\n").filter(l=>l.trim()!=="").length))' "$1"
}

# mk_ledger <name> -> echoes a fresh fixture ledger path carrying the SAME
# `#` comment header shape the real docs/ai/decisions.jsonl opens with (the
# comment-line edge every reader in this scope must skip).
mk_ledger() {
  local f="$TEST_DIR/$1.jsonl"
  rm -f "$f"
  {
    echo "# Decision Log — append-only, one JSON object per line (JSONL format)"
    echo "#"
    echo "# Rules:"
    echo "#   - Append only. Never edit existing lines."
  } > "$f"
  printf '%s' "$f"
}

# --- pipe-flush helpers (cli-output-survives-a-pipe, TEST-018..022) ----------
#
# These arms MUST measure through a real pipe. A redirect to a file is exactly
# the configuration that already worked before the fix, so a file-based claim
# about a pipe is not evidence. Everything below therefore runs the CLI as the
# WRITE end of a genuine pipeline, and every pipeline runs under a wall-clock
# bound so a process kept alive by a stray handle fails an arm instead of
# hanging the suite.

BOUNDED_EC=0

# kill_tree <pid> — depth-first kill, so a bounded pipeline cannot leave the
# node processes behind when the bound is breached. Never a pattern-based
# pkill (docs/knowledge/LEARNED.md stress-test busy-loop leak).
kill_tree() {
  local p="$1" c
  if command -v pgrep >/dev/null 2>&1; then
    for c in $(pgrep -P "$p" 2>/dev/null || true); do kill_tree "$c"; done
  fi
  kill -9 "$p" 2>/dev/null || true
}

# run_bounded <seconds> <command string> -> BOUNDED_EC (124 when the bound is
# breached). The command string is run by a fresh `bash -c`, so this suite's
# own `set -euo pipefail` cannot turn an expected non-zero exit into a suite
# abort, and the caller reads the code rather than the shell's reaction to it.
run_bounded() {
  local secs="$1" cmd="$2" pid i=0
  BOUNDED_EC=0
  bash -c "$cmd" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [[ $i -ge $((secs * 10)) ]]; then
      kill_tree "$pid"
      wait "$pid" 2>/dev/null || true
      BOUNDED_EC=124
      return 0
    fi
    sleep 0.1
    i=$((i + 1))
  done
  set +e
  wait "$pid"
  BOUNDED_EC=$?
  set -e
  return 0
}

# run_fu_bounded <seconds> <fu args...> -> BOUNDED_EC, OUT, ERR
run_fu_bounded() {
  local secs="$1"; shift
  local o="$TEST_DIR/.bout" e="$TEST_DIR/.berr" cmd q
  cmd="node $(printf '%q' "$FU")"
  for q in "$@"; do cmd="$cmd $(printf '%q' "$q")"; done
  cmd="$cmd > $(printf '%q' "$o") 2> $(printf '%q' "$e")"
  run_bounded "$secs" "$cmd"
  OUT="$(cat "$o" 2>/dev/null || true)"
  ERR="$(cat "$e" 2>/dev/null || true)"
}

PIPE_READER_OUT=""
PIPE_WRITER_ERR=""
PIPE_WRITER_EC=""

# run_pipe_bounded <seconds> <reader command string> <fu args...>
# Runs `{ node follow-ups.mjs <args> 2>err; echo $? >ec; } | <reader> >out`.
# The writer's own exit code is captured INSIDE the write end rather than from
# PIPESTATUS, so it survives the outer shell and is readable even when the
# reader closed the pipe first.
run_pipe_bounded() {
  local secs="$1" reader="$2"; shift 2
  local o="$TEST_DIR/.pout" e="$TEST_DIR/.perr" w="$TEST_DIR/.pwec" cmd q
  rm -f "$o" "$e" "$w"
  cmd="node $(printf '%q' "$FU")"
  for q in "$@"; do cmd="$cmd $(printf '%q' "$q")"; done
  cmd="{ $cmd 2> $(printf '%q' "$e") ; echo \$? > $(printf '%q' "$w") ; } | $reader > $(printf '%q' "$o")"
  run_bounded "$secs" "$cmd"
  PIPE_READER_OUT="$(cat "$o" 2>/dev/null || true)"
  PIPE_WRITER_ERR="$(cat "$e" 2>/dev/null || true)"
  PIPE_WRITER_EC="$(cat "$w" 2>/dev/null || true)"
  [[ -n "$PIPE_WRITER_EC" ]] || PIPE_WRITER_EC="MISSING"
}

# mk_readers — two stdin readers written into the fixture dir.
#   reader-slow   waits <ms> before reading a byte, then prints the count
#   reader-parse  JSON.parse of the whole payload
# Every byte-count assertion in this suite reads through reader-slow, and that
# is deliberate: node's stdin stays paused until a 'data' listener attaches, so
# a delayed listener genuinely does not drain. Through a FAST reader (`cat`, or
# a counter that attaches its listener immediately) the HUMAN listing did not
# truncate even before the fix — many small writes that the reader keeps up
# with — so a fast-reader byte-count assertion is vacuous on that branch and no
# such reader is kept here.
mk_readers() {
  cat > "$TEST_DIR/reader-slow.mjs" <<'READER_SLOW_EOF'
const delay = Number(process.argv[2] || 400);
setTimeout(() => {
  let n = 0;
  process.stdin.on('data', (c) => { n += c.length; });
  process.stdin.on('end', () => { process.stdout.write(`${n}\n`); });
}, delay);
READER_SLOW_EOF
  cat > "$TEST_DIR/reader-parse.mjs" <<'READER_PARSE_EOF'
let d = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (c) => { d += c; });
process.stdin.on('end', () => {
  const bytes = Buffer.byteLength(d);
  try {
    const j = JSON.parse(d);
    const items = Array.isArray(j.items) ? j.items.length : -1;
    process.stdout.write(`OK bytes=${bytes} items=${items}\n`);
  } catch (err) {
    process.stdout.write(`FAIL bytes=${bytes} ${err.message}\n`);
  }
});
READER_PARSE_EOF
}

# mk_big_ledger <name> <count> -> a fixture ledger with <count> follow_up
# entries, wide enough that `list --json` over it clears 174080 bytes and the
# human listing clears 65536. Built here rather than read from the live ledger
# on purpose: the live payload is a moving number, and an arm that depends on
# today's 87012 bytes stops proving anything next week.
mk_big_ledger() {
  local f="$TEST_DIR/$1.jsonl"
  rm -f "$f"
  node -e '
    const fs = require("fs");
    const out = ["# Decision Log — append-only, one JSON object per line (JSONL format)"];
    const n = Number(process.argv[2]);
    for (let i = 0; i < n; i += 1) {
      const s = String(i).padStart(4, "0");
      out.push(JSON.stringify({
        v: 1,
        ts: "2026-0" + (1 + (i % 8)) + "-" + String(1 + (i % 27)).padStart(2, "0") + "T0" + (i % 10) + ":0" + (i % 6) + ":00Z",
        actor: "fixture",
        type: "follow_up",
        id: "fu-fixture-" + s,
        ref_id: "CHANGE-" + (1000 + i),
        severity: ["P1", "P2", "P3"][i % 3],
        finding: "synthetic finding " + s + " padded to a realistic one-line width so the human listing also crosses the 64 KB pipe buffer threshold",
        decision: "deferred for fixture purposes, entry " + s,
        source: "docs/ai/reports/fixture-" + s + ".md",
      }));
    }
    fs.writeFileSync(process.argv[1], out.join("\n") + "\n");
  ' "$f" "$2"
  printf '%s' "$f"
}

# ============================ TEST-001 (Spec-AC-01) ==========================
test_001_schema_and_id_discipline() {
  log_info "Test: D1 entry shape + id discipline — valid add accepted and re-read; bad shape, over-length, duplicate, missing flag and bad severity each exit 2 with the ledger byte-length UNCHANGED (TEST-001)..."
  local led; led="$(mk_ledger t001)"
  printf '%s\n' '{"v":1,"ts":"2026-08-01T00:00:00Z","actor":"orchestrator","type":"review_disposition","ref_id":"CHANGE-0001","finding":"unrelated","decision":"unrelated","source":"none"}' >> "$led"

  run_fu add --ledger "$led" --id fu-good-one --ref CHANGE-0142 --severity P2 \
    --what "a one-line finding" --why "deferred for reasons" --source "docs/ai/reviews/x.md"
  [[ "$EC" == 0 ]] || log_fail "a valid add must exit 0, got $EC: $ERR"
  [[ "$(nlines "$led")" == "6" ]] || log_fail "a valid add must append EXACTLY one line (4 comment + 1 seed + 1 new), got $(nlines "$led")"

  # The appended line is machine-serialized JSON of the D1 follow_up shape.
  local probe
  probe="$(node -e '
    const fs=require("fs");
    const lines=fs.readFileSync(process.argv[1],"utf8").split("\n").filter(l=>l.trim()!==""&&!l.startsWith("#"));
    const o=JSON.parse(lines[lines.length-1]);
    const want=["v","ts","actor","type","id","ref_id","severity","finding","decision","source"];
    const missing=want.filter(k=>!(k in o));
    if (missing.length) { console.log("MISSING:"+missing.join(",")); process.exit(0); }
    if (o.type!=="follow_up") { console.log("TYPE:"+o.type); process.exit(0); }
    if (o.v!==1) { console.log("V:"+o.v); process.exit(0); }
    if ("status" in o) { console.log("STATUS-ON-FOLLOW-UP"); process.exit(0); }
    if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(o.ts)) { console.log("TS:"+o.ts); process.exit(0); }
    console.log("OK");
  ' "$led")"
  [[ "$probe" == "OK" ]] || log_fail "appended follow_up line is not the D1 shape: $probe"

  # It is re-read by the tool's own fold.
  run_fu list --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "list after add must exit 0, got $EC: $ERR"
  grep -qF '"id": "fu-good-one"' <<<"$OUT" || log_fail "the added id must be re-read by the fold: $OUT"

  # --- write-refuse arm: every refusal is exit 2 with NOTHING appended -------
  local before; before="$(fsize "$led")"
  local case_name
  for case_name in badshape toolong dup missing badsev unknownflag; do
    case "$case_name" in
      badshape)    run_fu add --ledger "$led" --id "FU-Bad_Shape" --ref R --severity P1 --what w --why y --source s ;;
      toolong)     run_fu add --ledger "$led" --id "fu-aaaaaaaaaa-bbbbbbbbbb-cccccccccc-dddddddddd" --ref R --severity P1 --what w --why y --source s ;;
      dup)         run_fu add --ledger "$led" --id "fu-good-one" --ref R --severity P1 --what w --why y --source s ;;
      missing)     run_fu add --ledger "$led" --id "fu-missing-why" --ref R --severity P1 --what w --source s ;;
      badsev)      run_fu add --ledger "$led" --id "fu-bad-sev" --ref R --severity P9 --what w --why y --source s ;;
      unknownflag) run_fu add --ledger "$led" --id "fu-unknown-flag" --ref R --severity P1 --what w --why y --source s --nope 1 ;;
    esac
    [[ "$EC" == 2 ]] || log_fail "add/$case_name must exit 2 (usage error), got $EC: $OUT $ERR"
    [[ "$(fsize "$led")" == "$before" ]] || log_fail "add/$case_name must append NOTHING (ledger grew from $before to $(fsize "$led"))"
  done

  # Trailing-newline hygiene: a ledger whose last line lacks \n must not get a
  # glued record (mid-operation/partial-write shape).
  local led2; led2="$(mk_ledger t001b)"
  printf '%s' '{"v":1,"ts":"2026-08-01T00:00:00Z","actor":"a","type":"note","ref_id":"X","decision":"no trailing newline"}' >> "$led2"
  run_fu add --ledger "$led2" --id fu-after-torn --ref R --severity P3 --what w --why y --source s
  [[ "$EC" == 0 ]] || log_fail "add onto a newline-less ledger must exit 0, got $EC: $ERR"
  [[ "$(nlines "$led2")" == "6" ]] || log_fail "add onto a newline-less ledger must not glue records, got $(nlines "$led2") lines"

  log_pass "D1 shape written, re-read, and every malformed/duplicate/missing-flag write refused at exit 2 with a byte-unchanged ledger (TEST-001)"
}

# ============================ TEST-002 (Spec-AC-02) ==========================
test_002_query_path() {
  log_info "Test: query path — byte-identical repeat runs, --ref/--status/--age-days filters, --json agreement, empty and non-empty backlogs exit 0, unknown flag exits 2 (TEST-002)..."
  local led; led="$(mk_ledger t002)"
  {
    printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-old-one","ref_id":"CHANGE-0100","severity":"P1","finding":"old open item","decision":"deferred","source":"s1"}'
    printf '%s\n' '{"v":1,"ts":"2026-06-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-mid-two","ref_id":"CHANGE-0101","severity":"P2","finding":"mid open item","decision":"deferred","source":"s2"}'
    printf '%s\n' '{"v":1,"ts":"2026-06-02T00:00:00Z","actor":"a","type":"follow_up","id":"fu-done-three","ref_id":"CHANGE-0100","severity":"P3","finding":"resolved item","decision":"deferred","source":"s3"}'
    printf '%s\n' '{"v":1,"ts":"2026-06-03T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-done-three","status":"done","resolved_by":"CHANGE-0102","source":"abc123"}'
  } >> "$led"

  # Determinism: two identical runs are byte-identical.
  run_fu list --ledger "$led"; local run1="$OUT"
  [[ "$EC" == 0 ]] || log_fail "list must exit 0 on a non-empty backlog, got $EC"
  run_fu list --ledger "$led"; local run2="$OUT"
  [[ "$run1" == "$run2" ]] || log_fail "two identical list runs must be byte-identical"

  # Default view is the OPEN backlog; the header still names every bucket.
  grep -qF "fu-old-one" <<<"$run1" || log_fail "default list must show the open items"
  grep -qF "fu-done-three" <<<"$run1" && log_fail "default list must NOT show a closed item"
  grep -qE "open=2 closed=1 total=3" <<<"$run1" || log_fail "header must name open/closed/total honestly: $run1"

  # --ref narrows to the expected id set.
  run_fu list --ledger "$led" --ref CHANGE-0101
  [[ "$EC" == 0 ]] || log_fail "--ref must exit 0"
  grep -qF "fu-mid-two" <<<"$OUT" || log_fail "--ref CHANGE-0101 must keep fu-mid-two"
  grep -qF "fu-old-one" <<<"$OUT" && log_fail "--ref CHANGE-0101 must drop fu-old-one"

  # --status narrows to the expected id set.
  run_fu list --ledger "$led" --status done
  [[ "$EC" == 0 ]] || log_fail "--status done must exit 0"
  grep -qF "fu-done-three" <<<"$OUT" || log_fail "--status done must keep fu-done-three"
  grep -qF "fu-old-one" <<<"$OUT" && log_fail "--status done must drop the open items"

  # --age-days narrows to the expected id set (fu-old-one is far older).
  run_fu list --ledger "$led" --age-days 10000
  [[ "$EC" == 0 ]] || log_fail "--age-days must exit 0 even when it empties the view"
  grep -qE "shown=0" <<<"$OUT" || log_fail "--age-days 10000 must narrow to nothing: $OUT"

  # Non-vacuity (review NB-4): the emptying case alone would also pass for a
  # filter hard-wired to return nothing. Assert the KEEPING case too — a
  # threshold the aged item clears must retain exactly it.
  run_fu list --ledger "$led" --age-days 1
  [[ "$EC" == 0 ]] || log_fail "--age-days 1 must exit 0"
  grep -qF "fu-old-one" <<<"$OUT" \
    || log_fail "--age-days 1 must KEEP the aged item (filter would be vacuous otherwise): $OUT"
  grep -qE "shown=0" <<<"$OUT" \
    && log_fail "--age-days 1 must not empty the view: $OUT"

  # --json parses and its item ids match the text rows exactly.
  run_fu list --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "--json must exit 0"
  local agree
  agree="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const text=require("fs").readFileSync(3,"utf8");
    const ids=j.items.map(i=>i.id).sort();
    const rows=text.split("\n").filter(l=>/^(open|done|dropped)\b/.test(l)).map(l=>l.trim().split(/\s+/)[1]).sort();
    if (JSON.stringify(ids)!==JSON.stringify(rows)) { console.log("MISMATCH json="+JSON.stringify(ids)+" text="+JSON.stringify(rows)); process.exit(0); }
    if (j.counts.open!==2||j.counts.closed!==1||j.counts.total!==3) { console.log("COUNTS:"+JSON.stringify(j.counts)); process.exit(0); }
    const it=j.items.find(i=>i.id==="fu-old-one");
    if (!it||it.severity!=="P1"||it.ref_id!=="CHANGE-0100"||typeof it.age_days!=="number") { console.log("ITEM:"+JSON.stringify(it)); process.exit(0); }
    if (j.items[0].id!=="fu-old-one") { console.log("ORDER:"+j.items.map(i=>i.id).join(",")); process.exit(0); }
    console.log("OK");
  ' <<<"$OUT" 3<<<"$run1")"
  [[ "$agree" == "OK" ]] || log_fail "--json must agree with the text rows: $agree"

  # Empty backlog: exit 0, never an error (D6).
  local empty; empty="$(mk_ledger t002-empty)"
  run_fu list --ledger "$empty"
  [[ "$EC" == 0 ]] || log_fail "an EMPTY backlog must exit 0 (never an error), got $EC"
  grep -qE "total=0" <<<"$OUT" || log_fail "empty backlog must report total=0: $OUT"
  run_fu list --ledger "$empty" --json
  [[ "$EC" == 0 ]] || log_fail "empty backlog --json must exit 0"

  # Absent ledger on the READ path is a usage error (unreadable ledger, D6).
  run_fu list --ledger "$TEST_DIR/does-not-exist.jsonl"
  [[ "$EC" == 2 ]] || log_fail "an unreadable ledger must exit 2, got $EC"

  # Unknown flag / unknown subcommand: exit 2 (D6).
  run_fu list --ledger "$led" --nope
  [[ "$EC" == 2 ]] || log_fail "an unknown flag must exit 2, got $EC"
  run_fu frobnicate --ledger "$led"
  [[ "$EC" == 2 ]] || log_fail "an unknown subcommand must exit 2, got $EC"
  run_fu list --ledger "$led" --status bogus
  [[ "$EC" == 2 ]] || log_fail "an unknown --status value must exit 2, got $EC"
  run_fu --help
  [[ "$EC" == 0 ]] || log_fail "--help must exit 0"
  grep -qF "follow-ups.mjs close" <<<"$OUT" || log_fail "--help must document the manual close step (D5)"

  log_pass "Query path deterministic, filtered, --json-consistent; empty and non-empty backlogs exit 0; usage errors exit 2 (TEST-002)"
}

# ============================ TEST-003 (Spec-AC-02) ==========================
test_003_degrade_notes_and_zero_network() {
  log_info "Test: degrade-with-NOTE — comment lines skipped, malformed line named+skipped, id-less legacy folded under a derived id, duplicate id first-wins, dangling status named; source carries no network import (TEST-003)..."
  local led; led="$(mk_ledger t003)"
  {
    printf '%s\n' '{"v":1,"ts":"2026-08-11T05:20:00Z","actor":"orchestrator","type":"follow_up","ref_id":"telemetry-completeness","finding":"legacy id-less entry","decision":"deferred","source":"PR #242"}'
    printf '%s\n' 'this is not json at all'
    printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-dupe","ref_id":"R1","severity":"P2","finding":"first wins","decision":"d","source":"s"}'
    printf '%s\n' '{"v":1,"ts":"2026-07-02T00:00:00Z","actor":"a","type":"follow_up","id":"fu-dupe","ref_id":"R2","severity":"P1","finding":"second loses","decision":"d","source":"s"}'
    printf '%s\n' '{"v":1,"ts":"2026-07-03T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-never-raised","status":"done","resolved_by":"R9","source":"s"}'
    printf '%s\n' '# a trailing comment line in the middle of the data'
    printf '%s\n' ''
  } >> "$led"

  run_fu list --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "a malformed/dangling/duplicate ledger must still exit 0 on the read path, got $EC: $ERR"
  local probe
  probe="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const notes=j.notes.join(" | ");
    const errs=[];
    if (!/malformed/i.test(notes)) errs.push("no malformed-line note: "+notes);
    if (!/derived/i.test(notes)) errs.push("no derived-id note: "+notes);
    if (!/duplicate/i.test(notes)) errs.push("no duplicate-id note: "+notes);
    if (!/dangling/i.test(notes)) errs.push("no dangling-status note: "+notes);
    const legacy=j.items.find(i=>i.id==="fu-telemetry-completeness-20260811T0520");
    if (!legacy) errs.push("legacy id-less entry not folded under its derived id: "+j.items.map(i=>i.id).join(","));
    else if (legacy.derived_id!==true) errs.push("derived id not flagged: "+JSON.stringify(legacy));
    const dupe=j.items.filter(i=>i.id==="fu-dupe");
    if (dupe.length!==1) errs.push("duplicate id must fold to ONE item, got "+dupe.length);
    else if (dupe[0].finding!=="first wins") errs.push("first occurrence must win, got "+dupe[0].finding);
    if (j.items.some(i=>i.id==="fu-never-raised")) errs.push("a dangling status must never be listed as an item");
    console.log(errs.length?errs.join(" ; "):"OK");
  ' <<<"$OUT")"
  [[ "$probe" == "OK" ]] || log_fail "degrade-with-NOTE contract violated: $probe"

  # The same notes must be visible on the TEXT path too (not JSON-only).
  run_fu list --ledger "$led"
  [[ "$EC" == 0 ]] || log_fail "text list must exit 0"
  grep -qE "^NOTE|^EXCLUDED" <<<"$OUT" || log_fail "text output must carry the NOTE/EXCLUDED lines: $OUT"

  # A derived-id legacy entry is an accepted close target (D1b).
  run_fu close --ledger "$led" --id "fu-telemetry-completeness-20260811T0520" --resolved-by CHANGE-0142 --source "test"
  [[ "$EC" == 0 ]] || log_fail "a derived id must be an accepted close target, got $EC: $ERR"

  # Zero-network / zero-LLM source pin.
  local src; src="$(cat "$FU")"
  grep -qE "node:(http|https|net|tls|dgram)" <<<"$src" && log_fail "follow-ups.mjs must not import any network module"
  grep -qE "\bfetch\(" <<<"$src" && log_fail "follow-ups.mjs must not call fetch()"
  grep -qE "https?://[a-zA-Z0-9]" <<<"$src" && log_fail "follow-ups.mjs must not carry a live URL endpoint"

  log_pass "Comment lines skipped; malformed, derived-id, duplicate and dangling cases each named in a NOTE and never fatal; no network surface in source (TEST-003)"
}

# ============================ TEST-004 (Spec-AC-03) ==========================
# Backfill accounting, mechanical: for each PRE-CHANGE ledger line whose
# `decision` carries K occurrences of the literal FOLLOW-UP, the ledger must
# carry EXACTLY K appended lines with `source_ts` equal to that line's `ts`.
# The 11 source timestamps are the D3 inventory, pinned here; K is RECOMPUTED
# from the live ledger so the pin can never drift from the prose silently.
test_004_backfill_accounting() {
  log_info "Test: backfill accounting — per-source-ts clause counts recomputed from the ledger equal the appended origin:backfill counts (14 across the 11 SPEC-0129 D3 source entries, plus 5 independently accounted amendment obligations) (TEST-004)..."
  [[ -f "$LIVE_LEDGER" ]] || log_fail "live ledger not found: $LIVE_LEDGER"
  local result
  result="$(node -e '
    const fs=require("fs");
    const INVENTORY=[
      ["2026-08-08T14:15:00Z",1],["2026-08-09T10:47:00Z",1],["2026-08-11T21:22:00Z",1],
      ["2026-08-11T23:18:00Z",1],["2026-08-13T01:26:00Z",4],["2026-08-13T02:26:00Z",1],
      ["2026-08-13T10:50:00Z",1],["2026-08-13T11:22:00Z",1],["2026-08-13T15:48:00Z",1],
      ["2026-08-13T16:05:00Z",1],["2026-08-13T18:47:00Z",1],
    ];
    // A SECOND, separately named backfill inventory
    // (unsigned-spec-amendment-has-no-outflow): the five per-spec owner
    // sign-off obligations back-filed for the nine standing unsigned
    // post-freeze spec amendments, one line each, citing the FIRST amendment
    // ts on its spec. It gets its own inventory rather than being folded into
    // the D3 one because the D3 arm below recomputes K from FOLLOW-UP clauses
    // in a `decision` field, a shape these items do not have — and rather than
    // being waived, because the unknown-source_ts sweep further down is
    // DENY-BY-DEFAULT and must stay that way: a stray backfill line citing an
    // unlisted source ts still fails, exactly as before.
    const AMEND_INVENTORY=[
      ["2026-08-25T01:52:00Z",1],["2026-09-02T06:20:00Z",1],["2026-09-02T13:52:00Z",1],
      ["2026-09-02T17:05:00Z",1],["2026-09-03T05:40:00Z",1],
    ];
    const errs=[];
    const recs=[];
    for (const line of fs.readFileSync(process.argv[1],"utf8").split("\n")) {
      const t=line.trim();
      if (t===""||t.startsWith("#")) continue;
      try { recs.push(JSON.parse(t)); } catch { errs.push("malformed ledger line: "+t.slice(0,60)); }
    }
    // Recompute K per source ts from the ledger itself (never trust the pin alone).
    const clauseCount=new Map();
    for (const r of recs) {
      if (!r || typeof r.ts!=="string" || typeof r.decision!=="string") continue;
      const k=(r.decision.match(/FOLLOW-UP/g)||[]).length;
      if (k>0) clauseCount.set(r.ts,(clauseCount.get(r.ts)||0)+k);
    }
    // Appended backfill lines, grouped by the source ts they cite.
    const backfilled=new Map();
    let backfillTotal=0;
    for (const r of recs) {
      if (!r || r.origin!=="backfill" || typeof r.source_ts!=="string") continue;
      if (r.type!=="follow_up" && r.type!=="follow_up_status") { errs.push("backfill line of unexpected type: "+r.type); continue; }
      backfilled.set(r.source_ts,(backfilled.get(r.source_ts)||0)+1);
      backfillTotal+=1;
    }
    let pinnedTotal=0;
    for (const [ts,k] of INVENTORY) {
      pinnedTotal+=k;
      const live=clauseCount.get(ts)||0;
      if (live!==k) errs.push(`clause count drift at ${ts}: pinned ${k}, ledger ${live}`);
      const got=backfilled.get(ts)||0;
      if (got!==k) errs.push(`accounting violation at ${ts}: ${k} clause(s) but ${got} appended line(s)`);
    }
    if (pinnedTotal!==14) errs.push("D3 inventory must total 14, got "+pinnedTotal);
    let amendTotal=0;
    for (const [ts,k] of AMEND_INVENTORY) {
      amendTotal+=k;
      const got=backfilled.get(ts)||0;
      if (got!==k) errs.push(`amendment backfill accounting violation at ${ts}: ${k} obligation(s) but ${got} appended line(s)`);
    }
    if (amendTotal!==5) errs.push("amendment inventory must total 5, got "+amendTotal);
    if (backfillTotal!==pinnedTotal+amendTotal) errs.push(`total source_ts-carrying backfill lines must be ${pinnedTotal+amendTotal}, got ${backfillTotal}`);
    // No backfill line may cite a source ts outside the pinned inventories.
    // Deny-by-default: a new backfill campaign adds its OWN named inventory
    // above; it is never waived by widening this set to "anything".
    const known=new Set([...INVENTORY, ...AMEND_INVENTORY].map(x=>x[0]));
    for (const ts of backfilled.keys()) if (!known.has(ts)) errs.push("backfill line cites an unknown source_ts: "+ts);
    // Every backfilled follow_up must carry a schema-valid id.
    for (const r of recs) {
      if (r && r.origin==="backfill" && r.type==="follow_up") {
        if (typeof r.id!=="string" || !/^fu-[a-z0-9]+(-[a-z0-9]+)*$/.test(r.id) || r.id.length>40) errs.push("backfill id violates D1: "+r.id);
      }
    }
    console.log(errs.length?errs.join(" ; "):"OK");
  ' "$LIVE_LEDGER")"
  [[ "$result" == "OK" ]] || log_fail "backfill accounting: $result"
  log_pass "14 backfill lines across the 11 D3 source entries, exactly K per K-clause line, every id D1-valid (TEST-004)"
}

# ============================ TEST-005 (Spec-AC-03) ==========================
test_005_history_integrity() {
  log_info "Test: history integrity — the base ledger is a byte-exact PREFIX of the working-tree ledger; the same predicate REJECTS a planted rewrite (mutation control) (TEST-005)..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local base="$TEST_DIR/base-decisions.jsonl"
  if ! git -C "$PROJECT_ROOT" show "$BASE_REF:docs/ai/decisions.jsonl" > "$base" 2>/dev/null; then
    # NEVER log_skip here: that exits 42 and the framework reports the WHOLE
    # suite as SKIP, which is how this suite silently ran zero tests on CI.
    log_info "TEST-005 skipped: base ref $BASE_REF has no docs/ai/decisions.jsonl (shallow clone or detached base)"
    return 0
  fi
  local verdict
  verdict="$(node -e '
    const fs=require("fs");
    const base=fs.readFileSync(process.argv[1]);
    const head=fs.readFileSync(process.argv[2]);
    // isPureAppend, learned-append.mjs:217, applied as a TEST not as a gate.
    if (head.length < base.length) { console.log("SHORTER: working tree is "+(base.length-head.length)+" bytes shorter than base"); process.exit(0); }
    const prefix=head.subarray(0, base.length);
    if (!prefix.equals(base)) {
      let i=0; while (i<base.length && prefix[i]===base[i]) i+=1;
      console.log("DIVERGES at byte offset "+i);
      process.exit(0);
    }
    console.log("PREFIX-OK appended="+(head.length-base.length));
  ' "$base" "$LIVE_LEDGER")"
  grep -qF "PREFIX-OK" <<<"$verdict" || log_fail "existing ledger bytes were rewritten: $verdict"

  # MUTATION CONTROL: the same predicate must REJECT a planted rewrite of an
  # existing line — otherwise the assertion above is vacuous.
  local mutated="$TEST_DIR/mutated-decisions.jsonl"
  node -e '
    const fs=require("fs");
    const lines=fs.readFileSync(process.argv[1],"utf8").split("\n");
    let idx=lines.findIndex((l,i)=>i>20 && l.trim()!=="" && !l.startsWith("#"));
    lines[idx]=lines[idx].replace(/"decision":"/,"\"decision\":\"MUTATED ");
    fs.writeFileSync(process.argv[2], lines.join("\n"));
  ' "$LIVE_LEDGER" "$mutated"
  local mutverdict
  mutverdict="$(node -e '
    const fs=require("fs");
    const base=fs.readFileSync(process.argv[1]);
    const head=fs.readFileSync(process.argv[2]);
    if (head.length < base.length) { console.log("SHORTER"); process.exit(0); }
    const prefix=head.subarray(0, base.length);
    if (!prefix.equals(base)) { let i=0; while (i<base.length && prefix[i]===base[i]) i+=1; console.log("DIVERGES at byte offset "+i); process.exit(0); }
    console.log("PREFIX-OK");
  ' "$base" "$mutated")"
  grep -qF "DIVERGES" <<<"$mutverdict" || log_fail "mutation control failed: a planted rewrite was accepted as a pure append ($mutverdict)"

  log_pass "Base ledger is a byte-exact prefix of the working tree, and a planted rewrite is rejected by the same predicate (TEST-005)"
}

# ============================ TEST-008 (Spec-AC-05) ==========================
test_008_close_path() {
  log_info "Test: close appends a follow_up_status, leaves the follow_up line untouched, PROVES the flip by re-reading; unknown id exits 2 with nothing appended; re-close is idempotent at exit 0; a shadowed verification exits 1 (TEST-008)..."
  local led; led="$(mk_ledger t008)"
  printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-close-me","ref_id":"CHANGE-0100","severity":"P2","finding":"needs closing","decision":"deferred","source":"s"}' >> "$led"
  local original; original="$(cat "$led")"

  run_fu close --ledger "$led" --id fu-close-me --resolved-by CHANGE-0143 --source "abc1234"
  [[ "$EC" == 0 ]] || log_fail "close must exit 0 when the re-read confirms the flip, got $EC: $ERR"
  grep -qF "fu-close-me" <<<"$OUT" || log_fail "close must print the folded item: $OUT"
  grep -qF "done" <<<"$OUT" || log_fail "close must print the item's NEW status: $OUT"

  # Append-only: the pre-close bytes are a prefix of the post-close file.
  local head_bytes; head_bytes="$(node -e '
    const fs=require("fs");
    const orig=Buffer.from(process.argv[1]+"\n","utf8");
    const now=fs.readFileSync(process.argv[2]);
    console.log(now.length>=orig.length && now.subarray(0,orig.length).equals(orig) ? "APPEND-ONLY" : "REWRITTEN");
  ' "$original" "$led")"
  [[ "$head_bytes" == "APPEND-ONLY" ]] || log_fail "close must APPEND — the follow_up line was rewritten"

  run_fu list --ledger "$led" --status done --json
  [[ "$EC" == 0 ]] || log_fail "post-close list must exit 0"
  local closed
  closed="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const it=j.items.find(i=>i.id==="fu-close-me");
    if (!it) { console.log("MISSING"); process.exit(0); }
    console.log(it.status==="done" && it.resolved_by==="CHANGE-0143" ? "OK" : JSON.stringify(it));
  ' <<<"$OUT")"
  [[ "$closed" == "OK" ]] || log_fail "post-close fold must show done + resolved_by: $closed"

  # Idempotent re-close: exit 0, a NOTE, and NOTHING appended.
  local before; before="$(fsize "$led")"
  run_fu close --ledger "$led" --id fu-close-me --resolved-by CHANGE-0143 --source "abc1234"
  [[ "$EC" == 0 ]] || log_fail "a re-close must be idempotent at exit 0, got $EC: $ERR"
  grep -qE "NOTE" <<<"$OUT$ERR" || log_fail "a re-close must be NAMED in a NOTE: $OUT $ERR"
  [[ "$(fsize "$led")" == "$before" ]] || log_fail "a re-close must append nothing"

  # Unknown id: exit 2, nothing appended.
  run_fu close --ledger "$led" --id fu-not-here --resolved-by CHANGE-0143
  [[ "$EC" == 2 ]] || log_fail "an unknown close id must exit 2, got $EC"
  [[ "$(fsize "$led")" == "$before" ]] || log_fail "an unknown close id must append nothing"
  run_fu close --ledger "$led" --resolved-by CHANGE-0143
  [[ "$EC" == 2 ]] || log_fail "a close with no --id must exit 2, got $EC"

  # MID-OPERATION FAILURE: the append lands but the re-read does NOT show the
  # flip, because a FUTURE-dated status record for the same id shadows it.
  # This is the only shape that can make the write path return 1 (D6).
  local shadow; shadow="$(mk_ledger t008-shadow)"
  {
    printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-shadowed","ref_id":"CHANGE-0100","severity":"P2","finding":"shadowed","decision":"deferred","source":"s"}'
    printf '%s\n' '{"v":1,"ts":"2999-01-01T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-shadowed","status":"open","resolved_by":"none","source":"s"}'
  } >> "$shadow"
  run_fu close --ledger "$shadow" --id fu-shadowed --resolved-by CHANGE-0143 --source "abc"
  [[ "$EC" == 1 ]] || log_fail "a shadowed post-append re-read must exit 1 (write-verification failure), got $EC: $OUT $ERR"

  # The manual step is documented where D5 says it is.
  local pdoc="$PROJECT_ROOT/docs/product/aai-decisions.md"
  [[ -f "$pdoc" ]] || log_fail "product doc missing: $pdoc"
  grep -qF "follow-ups.mjs close" "$pdoc" || log_fail "docs/product/aai-decisions.md must document the manual close invocation (D5)"

  # close-work-item.mjs must never gain follow-ups WIRING (D5): D5's actual
  # rejection is "wiring --resolves fu-x into close-work-item.mjs" (coupling
  # its transaction to a second append-only ledger) — NOT "this file may
  # never change again for any reason". role-verification-guards unification:
  # this consults the SAME shared content-hash allowlist as
  # test-aai-doc-numbering.sh TEST-029 (tests/skills/lib/close-work-item-pin.sh)
  # rather than a keyword scan of its own — a legitimate future edit updates
  # ONE shared list, re-affirming BOTH specs' frozen invariants in one place,
  # instead of two suites independently guessing at what changed. The OK-vs-
  # ABSENT/MISMATCH/unrecognized-status assertion is hoisted into
  # close_work_item_pin_assert (role-verification-guards remediation, N-B) so
  # there is exactly one guard, not a copy re-implemented in every caller.
  local result hash
  result="$(close_work_item_pin_assert "$PROJECT_ROOT")" || log_fail "TEST-008: $result"
  hash="${result#OK }"

  log_pass "close appends + proves by re-read, is idempotent, refuses unknown ids, exits 1 on an unproven flip; manual step documented; close-work-item content hash $hash on the shared allowlist (TEST-008)"
}

# ============================ TEST-009 (Spec-AC-06) ==========================
test_009_consumer_seam() {
  log_info "Test: consumer seam — routine-emit still GRANTS over a tool-written ledger; a planted malformed appended line makes it FAIL CLOSED; doctor CAT-07 still reports a non-zero decisions count without WARN (TEST-009)..."
  [[ -f "$ROUTINE_EMIT" ]] || log_skip "routine-emit.mjs not found"
  local led; led="$(mk_ledger t009)"
  printf '%s\n' '{"v":1,"ts":"2026-08-01T00:00:00Z","type":"routine_authorization","ref":"test-ref","by":"human","grants":["merge"],"notes":"fixture"}' >> "$led"

  # The new tool writes into the SAME ledger the fail-closed reader scans.
  run_fu add --ledger "$led" --id fu-seam-one --ref CHANGE-0142 --severity P2 \
    --what "seam item" --why "deferred" --source "s"
  [[ "$EC" == 0 ]] || log_fail "add must succeed before the seam check: $ERR"
  run_fu close --ledger "$led" --id fu-seam-one --resolved-by CHANGE-0143 --source "s"
  [[ "$EC" == 0 ]] || log_fail "close must succeed before the seam check: $ERR"

  local remit_out remit_ec=0
  remit_out="$(node "$ROUTINE_EMIT" --routine SCRYER --harness generic --os macos \
    --repo owner/repo --schedule "0 7 * * *" --model m --tz UTC \
    --merge --ref test-ref --decisions "$led" 2>&1)" || remit_ec=$?
  [[ "$remit_ec" == 0 ]] || log_fail "routine-emit must exit 0 over a tool-written ledger, got $remit_ec: $remit_out"
  grep -qF "MERGE DISABLED" <<<"$remit_out" && log_fail "routine-emit must still GRANT over a ledger the new tool wrote: $remit_out"

  # MUTATION CONTROL: one malformed non-comment line must poison the WHOLE
  # ledger — the fail-closed arm the emission helper exists to protect.
  local poisoned="$TEST_DIR/t009-poisoned.jsonl"
  cp "$led" "$poisoned"
  printf '%s\n' '{"v":1,"ts":"2026-08-14T00:00:00Z","type":"follow_up","id":"fu-broken",' >> "$poisoned"
  local pois_out pois_ec=0
  pois_out="$(node "$ROUTINE_EMIT" --routine SCRYER --harness generic --os macos \
    --repo owner/repo --schedule "0 7 * * *" --model m --tz UTC \
    --merge --ref test-ref --decisions "$poisoned" 2>&1)" || pois_ec=$?
  [[ "$pois_ec" == 0 ]] || log_fail "routine-emit must still exit 0 on a poisoned ledger (degrade, never crash), got $pois_ec"
  grep -qF "MERGE DISABLED" <<<"$pois_out" \
    || log_fail "mutation control failed: a malformed appended line did NOT revoke merge authorization — the fail-closed seam is not really crossed"

  # The reporter reader tolerates exactly what the authorization reader refuses.
  run_fu list --ledger "$poisoned"
  [[ "$EC" == 0 ]] || log_fail "the reporter reader must TOLERATE the same malformed line the authorization reader refuses, got $EC"

  # doctor CAT-07 over the real tree: non-zero decisions count, no WARN.
  if [[ -f "$DOCTOR" ]]; then
    local doc_out doc_ec=0
    doc_out="$(cd "$PROJECT_ROOT" && node "$DOCTOR" --json 2>/dev/null)" || doc_ec=$?
    [[ "$doc_ec" == 0 || "$doc_ec" == 1 ]] || log_fail "aai-doctor --json must not crash, got $doc_ec"
    local cat07
    cat07="$(node -e '
      let j; try { j=JSON.parse(require("fs").readFileSync(0,"utf8")); } catch { console.log("UNPARSEABLE"); process.exit(0); }
      const cats=j.categories||j.results||[];
      const c=cats.find(x=>x&&(x.id==="CAT-07"||x.code==="CAT-07"));
      if (!c) { console.log("NO-CAT-07"); process.exit(0); }
      const detail=String(c.reason||c.detail||c.message||"");
      const m=detail.match(/decisions\.jsonl:\s*(\d+) entries/);
      if (!m) { console.log("NO-COUNT:"+detail); process.exit(0); }   // handled below
      if (Number(m[1])<=0) { console.log("ZERO-COUNT:"+detail); process.exit(0); }
      console.log(c.status==="PASS" ? "OK" : "STATUS:"+c.status+" "+detail);
    ' <<<"$doc_out")"
    # A fresh checkout has no docs/ai/LOOP_TICKS.jsonl (gitignored), so CAT-07
    # legitimately reports THAT instead of the decisions count — the assertion
    # is then inapplicable, not violated (PR #257 Codex P1, which only became
    # observable once the suite stopped skipping wholesale on CI). Degrade with
    # a NAMED line; never a silent pass, never a false failure.
    case "$cat07" in
      OK) : ;;
      NO-COUNT*LOOP_TICKS*|NO-COUNT*loop_ticks*)
        log_info "TEST-009: CAT-07 decisions-count assertion inapplicable on this checkout — $cat07" ;;
      *) log_fail "doctor CAT-07 over the enlarged ledger: $cat07" ;;
    esac
  fi

  log_pass "routine-emit grants over a tool-written ledger and fails closed on a planted malformed line; reporter tolerates it; doctor CAT-07 PASS with a non-zero count (TEST-009)"
}

# ============================ TEST-010 (Spec-AC-09) ==========================
# N1 regression (validation-20260816T131500Z, closed at
# validation-20260816T143000Z): the shared close-work-item pin's callers
# (here and in test-aai-doc-numbering.sh TEST-029) must ASSERT the positive
# OK status, not just denylist the two known failure statuses
# (ABSENT/MISMATCH). A gutted close_work_item_pin_check (empty stdout, exit
# 0 -- the validation report's own defeat attempt) falls through BOTH the
# ABSENT and MISMATCH arms of a denylist-shaped caller and reads as success.
#
# Hoisted at remediation (role-verification-guards, N-B): N1's static pin
# (validation-20260816T143000Z) grepped the extracted caller function bodies
# for the literal `!= "OK"` -- a real improvement over round-2's inline-copy
# shadow (which proved nothing about the real callers), but STILL a textual
# pin over what was, until this remediation, a textual if/elif chain
# copy-pasted into each caller. A comment mentioning that literal, surviving
# after the real branch is deleted, satisfies a literal grep -- the same
# substitution this scope's own B1/B4/N1 findings kept recurring at one level
# out. The if/elif is now hoisted into ONE function,
# close_work_item_pin_assert (tests/skills/lib/close-work-item-pin.sh), that
# BOTH real callers (test_008_close_path here, and
# test_029_close_work_item_byte_unchanged in test-aai-doc-numbering.sh)
# delegate to in one line -- nothing textual is left to grep for, so this arm
# now shadows close_work_item_pin_check and drives the REAL
# close_work_item_pin_assert directly: a behavioural pin, not a textual one.
test_010_pin_ok_assertion_catches_gutted_check() {
  log_info "Test: close_work_item_pin_assert rejects a gutted close_work_item_pin_check and accepts the real file, and both real callers delegate to it (TEST-010, N-B)..."

  # Behavioural proof: shadow the REAL (sourced) close_work_item_pin_check
  # with the exact defeat shape the validation report proved passes a
  # denylist-only caller (empty output, exit 0), then drive the REAL
  # close_work_item_pin_assert -- not a copy of its logic.
  local probe_rc=0
  (
    set -euo pipefail
    close_work_item_pin_check() { echo ""; }
    close_work_item_pin_assert "$PROJECT_ROOT" >/dev/null
  ) || probe_rc=$?
  [[ "$probe_rc" == 1 ]] \
    || log_fail "TEST-010: a gutted close_work_item_pin_check (empty status, exit 0) must be rejected by close_work_item_pin_assert, got rc=$probe_rc (a denylist-only caller would report rc=0 here)"

  # Positive control: the REAL (unshadowed) check must still assert OK for
  # the real, unmodified close-work-item.mjs.
  close_work_item_pin_assert "$PROJECT_ROOT" >/dev/null \
    || log_fail "TEST-010: close_work_item_pin_assert must accept the real, unmodified close-work-item.mjs"

  # Both real callers are one-line delegations to the shared assert helper --
  # confirms the hoist actually landed in both suites, not only here.
  grep -qF 'close_work_item_pin_assert "$PROJECT_ROOT"' "$PROJECT_ROOT/tests/skills/test-aai-follow-ups.sh" \
    || log_fail "TEST-010: test_008_close_path no longer delegates to close_work_item_pin_assert"
  grep -qF 'close_work_item_pin_assert "$PROJECT_ROOT"' "$PROJECT_ROOT/tests/skills/test-aai-doc-numbering.sh" \
    || log_fail "TEST-010: test_029_close_work_item_byte_unchanged no longer delegates to close_work_item_pin_assert"

  log_pass "TEST-010: close_work_item_pin_assert rejects a gutted check and accepts the real file; both real callers delegate to the single shared guard (N-B)"
}

# ============================ TEST-011 (Spec-AC-01) ==========================
test_011_flag_values_with_leading_dashes() {
  log_info "Test: D1 — a flag value beginning with two dashes is accepted verbatim for every value-taking flag unless it is EXACTLY a token the subcommand knows; a genuinely missing value still exits 2 in all three shapes; --flag=value works including --what=--why and --what=--help; -h/--help/help in FLAG position still print usage at exit 0; routine-emit still GRANTS over a ledger a dashed value was written into (TEST-011)..."
  local led; led="$(mk_ledger t011)"

  # --- bare dashed values accepted for --what/--why/--source/--ref/--actor ---
  run_fu add --ledger "$led" --id fu-dash-one --ref "--change-like-ref" \
    --severity P2 --what "--decisions is undocumented" --why "--deferred, quoted" \
    --source "--evidence-looking-path" --actor "--weird-actor"
  [[ "$EC" == 0 ]] || log_fail "a dashed value must be accepted for --what/--why/--source/--ref/--actor, got $EC: $ERR"
  run_fu list --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "list after the dashed-value add must exit 0"
  local probe
  probe="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const it=j.items.find(i=>i.id==="fu-dash-one");
    if (!it) { console.log("MISSING"); process.exit(0); }
    const errs=[];
    if (it.finding!=="--decisions is undocumented") errs.push("finding:"+it.finding);
    if (it.decision!=="--deferred, quoted") errs.push("decision:"+it.decision);
    if (it.source!=="--evidence-looking-path") errs.push("source:"+it.source);
    if (it.ref_id!=="--change-like-ref") errs.push("ref_id:"+it.ref_id);
    console.log(errs.length?errs.join(" ; "):"OK");
  ' <<<"$OUT")"
  [[ "$probe" == "OK" ]] || log_fail "dashed values must round-trip verbatim through the fold: $probe"
  local rawactor
  rawactor="$(node -e '
    const fs=require("fs");
    const lines=fs.readFileSync(process.argv[1],"utf8").split("\n").filter(l=>l.trim()!==""&&!l.startsWith("#"));
    const o=JSON.parse(lines[lines.length-1]);
    console.log(o.actor==="--weird-actor" ? "OK" : "ACTOR:"+o.actor);
  ' "$led")"
  [[ "$rawactor" == "OK" ]] || log_fail "a dashed --actor value must round-trip verbatim into the raw appended line: $rawactor"

  # --- list --ref with a dashed value narrows correctly (not swallowed) ------
  run_fu list --ledger "$led" --ref "--change-like-ref"
  [[ "$EC" == 0 ]] || log_fail "list --ref with a dashed value must exit 0, got $EC"
  grep -qF "fu-dash-one" <<<"$OUT" || log_fail "list --ref with a dashed value must keep the matching item: $OUT"

  # --- --id: a dashed value is ACCEPTED as the value (not swallowed into a ---
  # --- missing-value error) even though it is then refused on ID GRAMMAR. ---
  run_fu add --ledger "$led" --id "--looks-like-a-flag" --ref R --severity P1 --what w --why y --source s
  [[ "$EC" == 2 ]] || log_fail "a dashed --id must still be refused (bad id shape), got $EC"
  grep -qF "requires a value" <<<"$ERR" && log_fail "a dashed --id value must be ACCEPTED as a value, not read as missing (the value-swallow defect): $ERR"
  grep -qF "does not match ^fu-" <<<"$ERR" || log_fail "a dashed --id must be refused on id GRAMMAR, not on parsing: $ERR"

  # --- --ledger: a value beginning with two dashes is accepted as a PATH -----
  local dashled="$TEST_DIR/--dash-ledger.jsonl"
  cp "$led" "$dashled"
  run_fu list --ledger "$dashled"
  [[ "$EC" == 0 ]] || log_fail "a dashed --ledger PATH VALUE must be accepted, got $EC: $ERR"
  grep -qF "fu-dash-one" <<<"$OUT" || log_fail "list over the dash-named ledger must show its items: $OUT"

  # --- close --resolved-by with a dashed value: full success, no grammar -----
  run_fu close --ledger "$led" --id fu-dash-one --resolved-by "--change-like-ref" --source s
  [[ "$EC" == 0 ]] || log_fail "close --resolved-by with a dashed value must exit 0, got $EC: $ERR"

  # --- a genuinely missing value still exits 2, in ALL THREE shapes ----------
  local before; before="$(fsize "$led")"
  run_fu add --ledger "$led" --what
  [[ "$EC" == 2 ]] || log_fail "end-of-argv missing value must exit 2, got $EC"
  grep -qF 'flag "--what" requires a value' <<<"$ERR" || log_fail "end-of-argv missing value must name the flag: $ERR"
  run_fu add --ledger "$led" --id fu-x --ref R --severity P1 --what --why y --source s
  [[ "$EC" == 2 ]] || log_fail "a following EXACTLY-known-flag must still read as a missing value, got $EC"
  grep -qF 'flag "--what" requires a value' <<<"$ERR" || log_fail "an exactly-known-flag lookahead must name the flag: $ERR"
  run_fu add --ledger "$led" --id fu-x --ref R --severity P1 --what --json
  [[ "$EC" == 2 ]] || log_fail "a following --json must still read as a missing value, got $EC"
  run_fu add --ledger "$led" --id fu-x --ref R --severity P1 --what --help
  [[ "$EC" == 2 ]] || log_fail "a following --help must still read as a missing value, got $EC"
  grep -qF 'flag "--what" requires a value' <<<"$ERR" || log_fail "a following --help must name the flag as missing, not print usage: $ERR"
  run_fu add --ledger "$led" --id fu-x --ref R --severity P1 --what -h
  [[ "$EC" == 2 ]] || log_fail "a following -h must still read as a missing value, got $EC"

  # --- review NB-1: a REAL flag name from a DIFFERENT subcommand in value ---
  # --- position must also be caught. knownTokens used to be built from ONLY
  # --- the current subcommand's flags, so `add ... --what --resolved-by`
  # --- (--resolved-by is a close-only flag) was silently accepted as the
  # --- literal value "--resolved-by" — the exact "a bad input reads as
  # --- success" shape D2 exists to remove, one function over. -------------
  run_fu add --ledger "$led" --id fu-x --ref R --severity P1 --what --resolved-by --why y --source s
  [[ "$EC" == 2 ]] || log_fail "a foreign-subcommand flag (--resolved-by, close-only) in value position on add must be caught as a missing value, got $EC: $ERR"
  grep -qF 'flag "--what" requires a value' <<<"$ERR" || log_fail "the foreign-subcommand-flag lookahead must name the flag: $ERR"
  [[ "$(fsize "$led")" == "$before" ]] || log_fail "no missing-value arm may append anything (ledger grew from $before to $(fsize "$led"))"

  # --- the --flag=value escape hatch -----------------------------------------
  run_fu add --ledger "$led" --id=fu-eq-test --ref=R2 --severity=P3 --what=w2 --why=y2 --source=s2 --actor=--eq-actor
  [[ "$EC" == 0 ]] || log_fail "the --flag=value form must be accepted for every flag, got $EC: $ERR"
  run_fu add --ledger "$led" --id fu-eq-value-test --ref R --severity P2 --what=--why --why y --source s
  [[ "$EC" == 0 ]] || log_fail "--what=--why must be accepted (the escape hatch for a value that IS a known flag token), got $EC: $ERR"
  run_fu list --ledger "$led" --json
  local eqprobe
  eqprobe="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const a=j.items.find(i=>i.id==="fu-eq-test");
    const b=j.items.find(i=>i.id==="fu-eq-value-test");
    const errs=[];
    if (!a || a.ref_id!=="R2" || a.severity!=="P3" || a.finding!=="w2") errs.push("eq-form:"+JSON.stringify(a));
    if (!b || b.finding!=="--why") errs.push("eq-value:"+JSON.stringify(b));
    console.log(errs.length?errs.join(" ; "):"OK");
  ' <<<"$OUT")"
  [[ "$eqprobe" == "OK" ]] || log_fail "flag=value round-trip failed: $eqprobe"

  # --- --ledger=<path> exercises D1 and D2 at once (edge case) --------------
  run_fu list --ledger="$led"
  [[ "$EC" == 0 ]] || log_fail "--ledger=<path> must be accepted, got $EC: $ERR"

  # --- -h / --help / help in FLAG position still print usage, exit 0 --------
  run_fu --help
  [[ "$EC" == 0 ]] || log_fail "--help must exit 0"
  grep -qF "follow-ups.mjs close" <<<"$OUT" || log_fail "--help must print the usage text"
  run_fu -h
  [[ "$EC" == 0 ]] || log_fail "-h must exit 0"
  run_fu help
  [[ "$EC" == 0 ]] || log_fail "help must exit 0"
  run_fu add --ledger "$led" -h
  [[ "$EC" == 0 ]] || log_fail "-h in flag position on a subcommand must still print usage, got $EC"

  # --- --help documents the dashed-value rule + the flag=value escape hatch -
  run_fu --help
  grep -qE "begin with two dashes" <<<"$OUT" || log_fail "--help must document the dashed-value rule"
  grep -qF "flag=value" <<<"$OUT" || log_fail "--help must document the --flag=value escape hatch"

  # --- SEAM-2: routine-emit still GRANTS over the ledger a dashed value was --
  # --- written into (JSON.stringify escapes it; the ledger cannot be
  # --- malformed by construction) --------------------------------------------
  if [[ -f "$ROUTINE_EMIT" ]]; then
    local seamled; seamled="$(mk_ledger t011-seam)"
    printf '%s\n' '{"v":1,"ts":"2026-08-01T00:00:00Z","type":"routine_authorization","ref":"seam-ref","by":"human","grants":["merge"],"notes":"fixture"}' >> "$seamled"
    run_fu add --ledger "$seamled" --id fu-seam-dash --ref R --severity P2 \
      --what "--this quotes a flag name" --why y --source s
    [[ "$EC" == 0 ]] || log_fail "seam add must succeed: $ERR"
    local remit_out remit_ec=0
    remit_out="$(node "$ROUTINE_EMIT" --routine SCRYER --harness generic --os macos \
      --repo owner/repo --schedule "0 7 * * *" --model m --tz UTC \
      --merge --ref seam-ref --decisions "$seamled" 2>&1)" || remit_ec=$?
    [[ "$remit_ec" == 0 ]] || log_fail "routine-emit must exit 0 over a ledger a dashed value was written into: $remit_ec: $remit_out"
    grep -qF "MERGE DISABLED" <<<"$remit_out" && log_fail "SEAM-2 broken: a dashed value revoked merge authorization: $remit_out"
  fi

  log_pass "D1: dashed values accepted verbatim except exactly-known tokens, missing-value still exits 2 in all three shapes, flag=value escape hatch works, -h/--help/help in flag position still print usage, SEAM-2 (routine-emit) unaffected (TEST-011)"
}

# ============================ TEST-012 (Spec-AC-02) ==========================
test_012_unreadable_ledger_refused() {
  log_info "Test: D2 — a --ledger path that is a directory is refused (exit 2, path+reason on stderr, no total=0/absent/reported-as-empty, ledger byte-unchanged) on list/add/close; a chmod-000 file degrades the same way or is skipped as root; --ledger=<dir> exercises the = form into the same refusal (TEST-012)..."
  local led; led="$(mk_ledger t012)"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-untouched","ref_id":"R","severity":"P1","finding":"must not be appended to","decision":"d","source":"s"}' >> "$led"
  local before; before="$(fsize "$led")"
  # Node's path.resolve() normalizes a double slash (macOS TMPDIR already ends
  # in "/", so "$TEST_DIR/x" often becomes ".../T//x"); squeeze it here too so
  # the string-containment checks below compare like with like.
  local test_dir_norm; test_dir_norm="$(printf '%s' "$TEST_DIR" | tr -s '/')"
  local dir="$test_dir_norm/adirectory"
  mkdir -p "$dir"

  run_fu list --ledger "$dir"
  [[ "$EC" == 2 ]] || log_fail "list --ledger <directory> must exit 2, got $EC"
  grep -qF "$dir" <<<"$ERR" || log_fail "the refusal must name the resolved path: $ERR"
  grep -qE "total=0" <<<"$OUT$ERR" && log_fail "a directory must never print total=0: $OUT $ERR"
  grep -qiE "absent" <<<"$OUT$ERR" && log_fail "a directory must never say absent: $OUT $ERR"
  grep -qF "reported as empty" <<<"$OUT$ERR" && log_fail "a directory must never say reported as empty: $OUT $ERR"

  run_fu add --ledger "$dir" --id fu-refused --ref R --severity P1 --what w --why y --source s
  [[ "$EC" == 2 ]] || log_fail "add --ledger <directory> must exit 2, got $EC"
  grep -qF "$dir" <<<"$ERR" || log_fail "add's refusal must name the resolved path: $ERR"

  run_fu close --ledger "$dir" --id fu-x --resolved-by R
  [[ "$EC" == 2 ]] || log_fail "close --ledger <directory> must exit 2, got $EC"
  grep -qF "$dir" <<<"$ERR" || log_fail "close's refusal must name the resolved path: $ERR"

  [[ "$(fsize "$led")" == "$before" ]] || log_fail "a directory refusal must never touch the real ledger"

  # --ledger=<directory> exercises D1 (the = form) and D2 (the directory
  # guard) at once.
  run_fu list --ledger="$dir"
  [[ "$EC" == 2 ]] || log_fail "--ledger=<directory> must exit 2 (D1+D2 combined), got $EC"
  grep -qF "$dir" <<<"$ERR" || log_fail "--ledger=<directory> refusal must name the path: $ERR"

  # A chmod-000 FILE (not a directory): same outcome, or degrade when running
  # as root (root ignores file permission bits, so the arm would be vacuous).
  local ro="$test_dir_norm/t012-chmod000.jsonl"
  cp "$led" "$ro"
  chmod 000 "$ro"
  if [[ "$(id -u)" == "0" ]]; then
    log_info "TEST-012: chmod-000 arm skipped — running as root ignores file permission bits"
  else
    run_fu list --ledger "$ro"
    [[ "$EC" == 2 ]] || log_fail "an unreadable (chmod 000) ledger file must exit 2, got $EC"
    grep -qF "$ro" <<<"$ERR" || log_fail "the chmod-000 refusal must name the path: $ERR"
  fi
  chmod 644 "$ro"

  log_pass "D2: a directory --ledger is refused on list/add/close (exit 2, path+reason named, no total=0/absent/reported-as-empty, byte-unchanged); --ledger=<dir> refused the same way; chmod-000 refused or degrades as root (TEST-012)"
}

# ============================ TEST-013 (Spec-AC-03) ==========================
test_013_absent_ledger_contract_unchanged() {
  log_info "Test: D2/D3 — the CLI still exits 2 on an absent ledger (the intake's claim of exit 0 is wrong); loadRegistry keeps missing:true + the byte-identical absent note for an absent path, and returns missing:false + an unreadable object + a note matching neither /absent/i nor 'reported as empty' for a directory, neither call throwing (TEST-013)..."
  local absent="$TEST_DIR/t013-does-not-exist.jsonl"
  run_fu list --ledger "$absent"
  [[ "$EC" == 2 ]] || log_fail "an absent ledger must still exit 2 on the CLI, got $EC"
  grep -qF "ledger not found" <<<"$ERR" || log_fail "the absent-ledger CLI message must be unchanged: $ERR"

  local dir="$TEST_DIR/t013-a-directory"
  mkdir -p "$dir"
  local result
  # Env vars, not argv: `node -e` with ANY extra positional arg sets
  # process.argv[1] to that arg, and follow-ups.mjs's own isMain guard
  # compares process.argv[1]'s realpath against ITS OWN realpath — passing
  # $FU as an argv value here would make the IMPORTED module think it is
  # being run as main and execute main() against the other args as a bogus
  # CLI invocation. Zero extra argv sidesteps that collision entirely.
  result="$(FU_PATH="$FU" ABSENT_PATH="$absent" DIR_PATH="$dir" node --input-type=module -e '
    const mod = await import("file://" + process.env.FU_PATH);
    const a = mod.loadRegistry(process.env.ABSENT_PATH);
    const d = mod.loadRegistry(process.env.DIR_PATH);
    const errs = [];
    if (a.missing !== true) errs.push("absent.missing:" + a.missing);
    if (a.unreadable !== null) errs.push("absent.unreadable:" + JSON.stringify(a.unreadable));
    if (!a.notes.some((n) => /absent/i.test(n))) errs.push("absent note missing /absent/i: " + JSON.stringify(a.notes));
    if (d.missing !== false) errs.push("dir.missing:" + d.missing);
    if (!d.unreadable || typeof d.unreadable.code !== "string") errs.push("dir.unreadable:" + JSON.stringify(d.unreadable));
    if (!d.notes.length || d.notes.some((n) => /absent/i.test(n))) errs.push("dir note wrongly matches /absent/i: " + JSON.stringify(d.notes));
    if (d.notes.some((n) => n.includes("reported as empty"))) errs.push("dir note wrongly says reported as empty: " + JSON.stringify(d.notes));
    console.log(errs.length ? errs.join(" ; ") : "OK");
  ' 2>&1)"
  [[ "$result" == "OK" ]] || log_fail "loadRegistry absent-vs-directory contract violated: $result"

  log_pass "CLI still exits 2 on an absent ledger; loadRegistry keeps missing:true+absent-note for an absent path and returns missing:false+unreadable+a discriminable note for a directory, neither call throwing (TEST-013)"
}

# ============================ TEST-014 (Spec-AC-04) ==========================
test_014_malformed_id_named_and_counted() {
  log_info "Test: D3/D3a — a hand-written malformed id is named MALFORMED-ID on the row, id_malformed:true in JSON, counted in counts.malformed_ids and STILL in counts.open; a derived (id-less) legacy entry is NEVER marked malformed; exactly one id-grammar regex literal remains in the source (TEST-014)..."
  local led; led="$(mk_ledger t014)"
  {
    printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-well-formed","ref_id":"R1","severity":"P1","finding":"a normal item","decision":"d","source":"s"}'
    printf '%s\n' '{"v":1,"ts":"2026-01-02T00:00:00Z","actor":"a","type":"follow_up","id":"BAD ID","ref_id":"R2","severity":"P2","finding":"malformed id item","decision":"d","source":"s"}'
    printf '%s\n' '{"v":1,"ts":"2026-01-03T00:00:00Z","actor":"a","type":"follow_up","id":"fu-aaaaaaaaaa-bbbbbbbbbb-cccccccccc-dddddddddd","ref_id":"R3","severity":"P3","finding":"over-length id item","decision":"d","source":"s"}'
    printf '%s\n' '{"v":1,"ts":"2026-01-04T00:00:00Z","actor":"a","type":"follow_up","ref_id":"legacy-no-id","finding":"an id-less legacy entry","decision":"d","source":"s"}'
  } >> "$led"

  run_fu list --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "a ledger with malformed ids must still exit 0 on the read path, got $EC: $ERR"
  local probe
  probe="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const errs=[];
    const bad=j.items.find(i=>i.id==="BAD ID");
    const long=j.items.find(i=>i.id&&i.id.length>40);
    const good=j.items.find(i=>i.id==="fu-well-formed");
    const legacy=j.items.find(i=>i.derived_id===true);
    if (!bad || bad.id_malformed!==true) errs.push("BAD-ID id_malformed:"+JSON.stringify(bad));
    if (!long || long.id_malformed!==true) errs.push("over-length id_malformed:"+JSON.stringify(long));
    if (!good || good.id_malformed!==false) errs.push("well-formed id_malformed:"+JSON.stringify(good));
    if (!legacy || legacy.id_malformed!==false) errs.push("derived legacy id_malformed:"+JSON.stringify(legacy));
    if (j.counts.malformed_ids!==2) errs.push("counts.malformed_ids:"+j.counts.malformed_ids);
    if (j.counts.open!==4) errs.push("counts.open:"+j.counts.open+" (nothing may be hidden)");
    const note=j.notes.find(n=>/^NOTE 2 follow-up\(s\) carry an id/.test(n));
    if (!note) errs.push("no note naming the malformed-id count: "+JSON.stringify(j.notes));
    else if (!/still counted/i.test(note)) errs.push("note does not say the items are still counted: "+note);
    console.log(errs.length?errs.join(" ; "):"OK");
  ' <<<"$OUT")"
  [[ "$probe" == "OK" ]] || log_fail "malformed-id contract violated: $probe"

  run_fu list --ledger "$led"
  [[ "$EC" == 0 ]] || log_fail "text list must exit 0"
  grep -qF "MALFORMED-ID" <<<"$OUT" || log_fail "the text row must carry the MALFORMED-ID token: $OUT"
  # Row-only count: the summary NOTE line also legitimately says the words
  # "MALFORMED-ID" once, so count only lines that are actual ITEM ROWS
  # (leading open|done|dropped, SEAM-6's own row-detection convention). A
  # here-string into node avoids a `cmd | grep` pipe (this suite's own
  # SIGPIPE-under-pipefail trap, see the file header).
  local markers
  markers="$(node -e '
    const text=require("fs").readFileSync(0,"utf8");
    const rows=text.split("\n").filter((l)=>/^(open|done|dropped)\b/.test(l));
    console.log(rows.filter((l)=>l.includes("MALFORMED-ID")).length);
  ' <<<"$OUT")"
  [[ "$markers" == "2" ]] || log_fail "exactly 2 rows must carry MALFORMED-ID, got $markers"

  # D5: the id grammar is a SINGLE constant — assert exactly one occurrence of
  # the actual REGEX LITERAL (a leading "/" distinguishes the real RegExp from
  # the comment header, the USAGE doc string and the cmdAdd error message,
  # which all legitimately quote the same grammar as TEXT, not as a second
  # RegExp — the spec's own `grep -c 'fu-\[a-z0-9\]'` command, run unmodified,
  # already returns 4 on this file and always will; it is not this scope's
  # invariant, so the leading-slash-anchored pattern below is used instead).
  local litcount
  litcount="$(grep -c '/\^fu-\[a-z0-9\]' "$FU" || true)"
  [[ "$litcount" == "1" ]] || log_fail "exactly one id-grammar REGEX LITERAL may exist in follow-ups.mjs, got $litcount"

  # --- review NB-4: a newline embedded in a malformed id must never spoof a
  # --- fabricated extra row. formatRow renders a malformed id through
  # --- JSON.stringify, so the whole id (including the embedded newline,
  # --- escaped as the two characters \n) stays on the item's OWN row; before
  # --- the fix the raw newline split the row in two, leaving the item's own
  # --- row markerless and pushing MALFORMED-ID onto a fabricated
  # --- continuation line that read as a second, well-formed item. ----------
  local spoofled; spoofled="$(mk_ledger t014-spoof)"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-good","ref_id":"R1","severity":"P1","finding":"real","decision":"d","source":"s"}' >> "$spoofled"
  node -e '
    const fs=require("fs");
    const entry={v:1,ts:"2026-01-02T00:00:00Z",actor:"a",type:"follow_up",
      id:"fu-spoof\nopen  fu-fake  P1  R9  age=1d  injected row",
      ref_id:"R2",severity:"P2",finding:"spoofer",decision:"d",source:"s"};
    fs.appendFileSync(process.argv[1], JSON.stringify(entry)+"\n");
  ' "$spoofled"
  run_fu list --ledger "$spoofled" --status all
  [[ "$EC" == 0 ]] || log_fail "a newline-embedded malformed id must never be fatal on the read path, got $EC: $ERR"
  grep -qE '^open[[:space:]]+fu-fake\b' <<<"$OUT" && log_fail "a newline in a malformed id must never spoof a fabricated row that reads as a separate well-formed item: $OUT"
  local spoofrows
  spoofrows="$(node -e '
    const text=require("fs").readFileSync(0,"utf8");
    console.log(text.split("\n").filter((l)=>/^(open|done|dropped)\b/.test(l)).length);
  ' <<<"$OUT")"
  [[ "$spoofrows" == "2" ]] || log_fail "exactly 2 item rows expected (fu-good + the spoofed id kept on its OWN single row), got $spoofrows: $OUT"
  grep -qF "MALFORMED-ID" <<<"$OUT" || log_fail "the spoofed-id row must still carry the MALFORMED-ID marker: $OUT"

  log_pass "malformed id named on the row (MALFORMED-ID) and in JSON (id_malformed), counted in malformed_ids and STILL in open; a derived legacy id is never malformed; one regex literal for the grammar; a newline in a malformed id cannot spoof a fabricated extra row (TEST-014)"
}

# ============================ TEST-015 (Spec-AC-05) ==========================
test_015_exclusion_note_states_understatement() {
  log_info "Test: D4 — the EXCLUDED note keeps its existing prefix VERBATIM (test_029's /malformed decision/i pin) and gains the UNDERSTATED clause on both the text and json paths whenever a line was excluded; when nothing is excluded, neither the note nor the word UNDERSTATED appears anywhere (TEST-015)..."
  local led; led="$(mk_ledger t015)"
  {
    printf '%s\n' 'this is not valid json'
    printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-real-one","ref_id":"R1","severity":"P1","finding":"a real item","decision":"d","source":"s"}'
  } >> "$led"

  run_fu list --ledger "$led"
  [[ "$EC" == 0 ]] || log_fail "a malformed line must never be fatal on the read path, got $EC: $ERR"
  grep -qF "EXCLUDED 1 malformed decision ledger line(s)" <<<"$OUT" || log_fail "the existing EXCLUDED prefix must be preserved verbatim: $OUT"
  grep -qF "UNDERSTATED" <<<"$OUT" || log_fail "the text note must state the counts may be UNDERSTATED: $OUT"

  run_fu list --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "json list must exit 0"
  local probe
  probe="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const note=j.notes.find(n=>/^EXCLUDED/.test(n));
    if (!note) { console.log("NO-EXCLUDED-NOTE"); process.exit(0); }
    if (!note.startsWith("EXCLUDED 1 malformed decision ledger line(s)")) { console.log("PREFIX-CHANGED:"+note); process.exit(0); }
    if (!/UNDERSTATED/.test(note)) { console.log("NO-UNDERSTATED:"+note); process.exit(0); }
    console.log("OK");
  ' <<<"$OUT")"
  [[ "$probe" == "OK" ]] || log_fail "json EXCLUDED note contract violated: $probe"

  # No exclusion at all: neither the note nor the word UNDERSTATED anywhere.
  local clean; clean="$(mk_ledger t015-clean)"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-clean-one","ref_id":"R1","severity":"P1","finding":"a real item","decision":"d","source":"s"}' >> "$clean"
  run_fu list --ledger "$clean"
  [[ "$EC" == 0 ]] || log_fail "a clean ledger must exit 0"
  grep -qF "UNDERSTATED" <<<"$OUT" && log_fail "UNDERSTATED must never appear when nothing was excluded (text): $OUT"
  grep -qF "EXCLUDED" <<<"$OUT" && log_fail "EXCLUDED must never appear when nothing was excluded (text): $OUT"
  run_fu list --ledger "$clean" --json
  grep -qF "UNDERSTATED" <<<"$OUT" && log_fail "UNDERSTATED must never appear when nothing was excluded (json): $OUT"

  log_pass "EXCLUDED note keeps its existing prefix verbatim and gains the UNDERSTATED clause on both text and json paths; absent when nothing was excluded (TEST-015)"
}

# ============================ TEST-017 (Spec-AC-08) ==========================
test_017_grammar_and_product_doc_pins() {
  log_info "Test: D1/D2/D3/D4 published contract — --help documents the dashed-value rule and the flag=value escape hatch; docs/product/aai-decisions.md carries the malformed-id and unreadable-path degradation rows, the understatement clause, the exit-2-unreadable case, and a bumped delivered_by/updated; docs-audit.mjs --check exits 0 (a smoke assertion, not a CLEAN-verdict claim) (TEST-017)..."
  run_fu --help
  [[ "$EC" == 0 ]] || log_fail "--help must exit 0"
  grep -qE "begin with two dashes" <<<"$OUT" || log_fail "--help must document the dashed-value rule: $OUT"
  grep -qF "flag=value" <<<"$OUT" || log_fail "--help must document the --flag=value escape hatch: $OUT"

  local pdoc="$PROJECT_ROOT/docs/product/aai-decisions.md"
  [[ -f "$pdoc" ]] || log_fail "product doc missing: $pdoc"
  local doctext; doctext="$(cat "$pdoc")"
  grep -qF "MALFORMED-ID" <<<"$doctext" || log_fail "product doc must carry the malformed-id degradation row"
  grep -qiE "not (a readable file|readable)" <<<"$doctext" || log_fail "product doc must carry the unreadable-path degradation row"
  grep -qiE "understated" <<<"$doctext" || log_fail "product doc must state the understatement clause"
  grep -qF "exit 2" <<<"$doctext" || log_fail "product doc exit-code paragraph must name the unreadable-path exit-2 case"

  local frontmatter
  frontmatter="$(awk '/^---$/{n++; next} n==1' "$pdoc")"
  assert_payload_line_matches "$frontmatter" '^[[:space:]]*-[[:space:]]*followups-cli-hardening[[:space:]]*$' \
    "product doc frontmatter delivered_by must include followups-cli-hardening"
  assert_payload_line_matches "$frontmatter" '^updated: [0-9]{4}-[0-9]{2}-[0-9]{2}$' \
    "product doc frontmatter updated must be a well-formed ISO date"

  # NOTE (review NB-6): `--check` exits 0 on NEEDS-TRIAGE too (it only exits
  # non-zero on result.hardFail) — this is a smoke assertion that the audit
  # command itself runs cleanly, NOT a claim that the audit's VERDICT is
  # CLEAN. Do not read a green here as "docs-audit clean".
  local audit_out audit_ec=0
  audit_out="$(cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --check --no-event 2>&1)" || audit_ec=$?
  [[ "$audit_ec" == 0 ]] || log_fail "docs-audit.mjs --check must exit 0: $audit_out"

  log_pass "--help documents the dashed-value rule + flag=value escape hatch; product doc carries the malformed-id and unreadable-path rows, understatement clause, exit-2 case, frontmatter bump; docs-audit.mjs --check runs (exit 0 is a smoke assertion, not a CLEAN-verdict claim) (TEST-017)"
}

# ==================== TEST-018 (cli-output-survives-a-pipe Spec-AC-01) ======
test_018_json_survives_a_pipe() {
  log_info "Test: AC-001 — \`list --json\` read through a PIPE by a JSON parser yields a document that parses, at a payload above 64 KB, on a synthetic ledger of at least 174080 bytes of payload AND on the live decisions ledger (TEST-018)..."
  mk_readers
  local led; led="$(mk_big_ledger t018 500)"
  local parse_reader="node $(printf '%q' "$TEST_DIR/reader-parse.mjs")"

  # Size the payload by writing it to a FILE first — that is the configuration
  # that already worked, so it is the reference the pipe is compared against.
  local jf="$TEST_DIR/t018.json"
  node "$FU" list --json --ledger "$led" > "$jf"
  local jsize; jsize="$(fsize "$jf")"
  [[ "$jsize" -ge 174080 ]] \
    || log_fail "the synthetic payload must clear 174080 bytes for this arm to test anything above the pipe buffer, got $jsize"

  run_pipe_bounded 20 "$parse_reader" list --json --ledger "$led"
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "the piped run must finish inside the bound (BOUNDED_EC=$BOUNDED_EC)"
  [[ "$PIPE_WRITER_EC" == 0 ]] || log_fail "the writer must exit 0 through a pipe, got $PIPE_WRITER_EC: $PIPE_WRITER_ERR"
  [[ "$PIPE_READER_OUT" == "OK bytes=$jsize items=500" ]] \
    || log_fail "synthetic \`list --json\` through a pipe must parse and deliver every byte and all 500 items; expected \"OK bytes=$jsize items=500\", got \"$PIPE_READER_OUT\""

  # The LIVE ledger, read-only — the payload the defect was measured on.
  [[ -f "$LIVE_LEDGER" ]] || log_fail "live ledger missing: $LIVE_LEDGER"
  local lf="$TEST_DIR/t018-live.json"
  node "$FU" list --json --ledger "$LIVE_LEDGER" > "$lf"
  local lsize litems
  lsize="$(fsize "$lf")"
  litems="$(node -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.stdout.write(String(j.items.length))' "$lf")"
  if [[ "$lsize" -le 65536 ]]; then
    log_info "NOTE the live ledger's --json payload is $lsize bytes, at or below the 65536 pipe buffer, so the synthetic half above carries the above-threshold claim; the live half below still asserts a complete, parseable payload"
  fi
  run_pipe_bounded 20 "$parse_reader" list --json --ledger "$LIVE_LEDGER"
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "the live piped run must finish inside the bound (BOUNDED_EC=$BOUNDED_EC)"
  [[ "$PIPE_WRITER_EC" == 0 ]] || log_fail "the live writer must exit 0 through a pipe, got $PIPE_WRITER_EC: $PIPE_WRITER_ERR"
  [[ "$PIPE_READER_OUT" == "OK bytes=$lsize items=$litems" ]] \
    || log_fail "live \`list --json\` through a pipe must parse and deliver every byte; expected \"OK bytes=$lsize items=$litems\", got \"$PIPE_READER_OUT\""

  log_pass "\`list --json\` through a pipe parses whole: synthetic $jsize bytes / 500 items and live $lsize bytes / $litems items (TEST-018)"
}

# ==================== TEST-019 (cli-output-survives-a-pipe Spec-AC-02) ======
test_019_pipe_bytes_equal_file_bytes() {
  log_info "Test: AC-002 — above 64 KB the byte count a reader RECEIVES equals the byte count written to a file, for \`list --json\` and for the human listing, measured against a reader that waits 400 ms before draining (TEST-019)..."
  mk_readers
  local led; led="$(mk_big_ledger t019 500)"
  local slow_reader="node $(printf '%q' "$TEST_DIR/reader-slow.mjs") 400"

  # --json branch
  local jf="$TEST_DIR/t019.json"
  node "$FU" list --json --ledger "$led" > "$jf"
  local jsize; jsize="$(fsize "$jf")"
  [[ "$jsize" -gt 65536 ]] || log_fail "the --json payload must exceed the 65536 pipe buffer, got $jsize"
  run_pipe_bounded 20 "$slow_reader" list --json --ledger "$led"
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "the slow-reader --json run must finish inside the bound (BOUNDED_EC=$BOUNDED_EC)"
  [[ "$PIPE_WRITER_EC" == 0 ]] || log_fail "the --json writer must exit 0, got $PIPE_WRITER_EC: $PIPE_WRITER_ERR"
  [[ "$PIPE_READER_OUT" == "$jsize" ]] \
    || log_fail "--json through a pipe delivered $PIPE_READER_OUT bytes but the same command writes $jsize bytes to a file"

  # human branch — the latent half. Through `cat` this passed BEFORE the fix,
  # so the slow reader is what makes the assertion bite.
  local hf="$TEST_DIR/t019.txt"
  node "$FU" list --ledger "$led" > "$hf"
  local hsize; hsize="$(fsize "$hf")"
  [[ "$hsize" -gt 65536 ]] || log_fail "the human payload must exceed the 65536 pipe buffer, got $hsize"
  run_pipe_bounded 20 "$slow_reader" list --ledger "$led"
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "the slow-reader human run must finish inside the bound (BOUNDED_EC=$BOUNDED_EC)"
  [[ "$PIPE_WRITER_EC" == 0 ]] || log_fail "the human writer must exit 0, got $PIPE_WRITER_EC: $PIPE_WRITER_ERR"
  [[ "$PIPE_READER_OUT" == "$hsize" ]] \
    || log_fail "the human listing through a pipe delivered $PIPE_READER_OUT bytes but the same command writes $hsize bytes to a file"

  log_pass "pipe bytes equal file bytes above the 64 KB buffer through a 400 ms slow reader: --json $jsize and human $hsize (TEST-019)"
}

# ==================== TEST-020 (cli-output-survives-a-pipe Spec-AC-03) ======
test_020_exit_codes_survive_the_flush() {
  log_info "Test: AC-003 — every documented exit code still comes out and none of them hangs: 0 on list/add/close/re-close/--help/help, 1 on a shadowed post-append re-read, 2 on unknown subcommand, unknown flag, missing flag value and unknown id (TEST-020)..."
  local led; led="$(mk_ledger t020)"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-exit-seed","ref_id":"CHANGE-0100","severity":"P1","finding":"seed","decision":"deferred","source":"s"}' >> "$led"

  run_fu_bounded 20 list --ledger "$led"
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "list must exit 0, got $BOUNDED_EC: $ERR"
  run_fu_bounded 20 add --ledger "$led" --id fu-exit-added --ref CHANGE-0101 --severity P2 --what w --why y --source s
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "add must exit 0, got $BOUNDED_EC: $ERR"
  run_fu_bounded 20 close --ledger "$led" --id fu-exit-added --resolved-by CHANGE-0102 --source abc
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "close must exit 0, got $BOUNDED_EC: $ERR"
  run_fu_bounded 20 close --ledger "$led" --id fu-exit-added --resolved-by CHANGE-0102 --source abc
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "an idempotent re-close must exit 0, got $BOUNDED_EC: $ERR"
  grep -qF "re-close is idempotent" <<<"$OUT" || log_fail "the idempotent re-close must still say so: $OUT"
  run_fu_bounded 20 --help
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "--help must exit 0, got $BOUNDED_EC: $ERR"
  [[ -n "$OUT" ]] || log_fail "--help must still print the usage text"
  run_fu_bounded 20 help
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "the help subcommand must exit 0, got $BOUNDED_EC: $ERR"
  [[ -n "$OUT" ]] || log_fail "the help subcommand must still print the usage text"

  # exit 1 — the ONE reachable failed post-append re-read: a later-dated status
  # record for the same id carries a NON-terminal value, so the item is still
  # open when `close` starts and still not `done` when it re-reads.
  local shadow; shadow="$(mk_ledger t020-shadow)"
  {
    printf '%s\n' '{"v":1,"ts":"2026-08-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-shadowed","ref_id":"CHANGE-0100","severity":"P2","finding":"shadowed","decision":"deferred","source":"s"}'
    printf '%s\n' '{"v":1,"ts":"2099-01-01T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-shadowed","status":"deferred","resolved_by":"none","source":""}'
  } >> "$shadow"
  run_fu_bounded 20 close --ledger "$shadow" --id fu-shadowed --resolved-by CHANGE-0102 --source abc
  [[ "$BOUNDED_EC" == 1 ]] || log_fail "a shadowed post-append re-read must exit 1, got $BOUNDED_EC: $OUT $ERR"
  grep -qF "the flip is NOT proven" <<<"$ERR" || log_fail "the exit-1 path must still name why on stderr: $ERR"

  # exit 2 — four shapes, each still reaching stderr in full.
  run_fu_bounded 20 bogus
  [[ "$BOUNDED_EC" == 2 ]] || log_fail "an unknown subcommand must exit 2, got $BOUNDED_EC"
  grep -qF 'unknown subcommand "bogus"' <<<"$ERR" || log_fail "the usage error must still name the subcommand: $ERR"
  run_fu_bounded 20 list --ledger "$led" --nope 1
  [[ "$BOUNDED_EC" == 2 ]] || log_fail "an unknown flag must exit 2, got $BOUNDED_EC"
  run_fu_bounded 20 list --ledger
  [[ "$BOUNDED_EC" == 2 ]] || log_fail "a missing flag value must exit 2, got $BOUNDED_EC"
  run_fu_bounded 20 close --ledger "$led" --id fu-not-here --resolved-by CHANGE-0102
  [[ "$BOUNDED_EC" == 2 ]] || log_fail "an unknown id on close must exit 2, got $BOUNDED_EC"

  log_pass "all eleven documented exit paths still return their own code (0, 1, 2) inside a 20s bound, with the stderr text intact (TEST-020)"
}

# ==================== TEST-021 (cli-output-survives-a-pipe Spec-AC-04) ======
test_021_early_close_is_not_a_failure() {
  log_info "Test: AC-004 — \`list --json\` whose reader is \`head -n 1\` neither hangs nor reports a tool failure: writer exits 0, stderr is empty (no EPIPE stack trace), and the reader still received its first line (TEST-021)..."
  local led; led="$(mk_big_ledger t021 500)"

  run_pipe_bounded 20 "head -n 1" list --json --ledger "$led"
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "\`list --json\` into \`head -n 1\` must not hang (BOUNDED_EC=$BOUNDED_EC)"
  [[ "$PIPE_WRITER_EC" == 0 ]] \
    || log_fail "an early-closing reader must not turn into a tool failure; writer exited $PIPE_WRITER_EC: $PIPE_WRITER_ERR"
  [[ -z "$PIPE_WRITER_ERR" ]] \
    || log_fail "an early-closing reader must produce NOTHING on stderr (an unhandled EPIPE prints a stack trace), got: $PIPE_WRITER_ERR"
  [[ "$PIPE_READER_OUT" == "{" ]] \
    || log_fail "the reader must still receive the first line of the JSON document, got \"$PIPE_READER_OUT\""

  # Same shape on the human branch, where the first line is the count header.
  run_pipe_bounded 20 "head -n 1" list --ledger "$led"
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "the human listing into \`head -n 1\` must not hang (BOUNDED_EC=$BOUNDED_EC)"
  [[ "$PIPE_WRITER_EC" == 0 ]] || log_fail "the human listing into \`head -n 1\` must exit 0, got $PIPE_WRITER_EC: $PIPE_WRITER_ERR"
  [[ -z "$PIPE_WRITER_ERR" ]] || log_fail "the human listing into \`head -n 1\` must produce nothing on stderr, got: $PIPE_WRITER_ERR"
  grep -qE '^follow-ups: shown=[0-9]+ open=[0-9]+' <<<"$PIPE_READER_OUT" \
    || log_fail "the reader must still receive the header line, got \"$PIPE_READER_OUT\""

  # (c) the falsifiable half, and the one an early-close fix most easily gets
  # wrong. Node's GLOBAL console is constructed with ignoreErrors:true, so
  # every `console.log` above already swallows EPIPE and (a)/(b) would pass
  # with no stream guard at all. The two `process.stderr.write` sites get no
  # such treatment: with stderr merged into the same pipe and the reader gone
  # BEFORE the write, an unhandled EPIPE is an uncaught exception and the
  # process exits 1 — silently replacing the usage code a caller reads.
  #
  # PRECONDITION, ASSERTED (not raced): an earlier version of this arm used
  # `| true` and only HOPED the reader closed before the write — code review
  # (fu-test021c-precondition-unasserted) measured that this arm reached the
  # SAME observable (exit 2) 10-of-10 runs whether or not installPipeGuard was
  # even present, i.e. it never actually proved the reader was gone first. The
  # fix: the reader here is a genuine background job reading a FIFO; the
  # writer keeps its OWN fd (4) open on that FIFO across the reader's exit,
  # and `wait` on the reader's pid blocks until the kernel has REAPED it
  # (which closes every fd it held) before fd 4 is ever written to — so by
  # the time node runs, "reader gone" is a fact this arm has confirmed, not a
  # timing hope. The reader leaves only after it has read one line, and the
  # writer sends that line after its own open returned: the open of a FIFO
  # blocks, a child that exits meanwhile interrupts it (SIGCHLD, EINTR), and
  # bash does not retry — under load that left fd 4 unopened ("Interrupted
  # system call", "4: Bad file descriptor"). With the handshake no child can
  # exit while the open blocks. The precondition is asserted BELOW, before the exit-code
  # assertion even looks at what node did.
  local fifo="$TEST_DIR/.t021c.fifo" ecf="$TEST_DIR/.t021ec" precf="$TEST_DIR/.t021precond"
  rm -f "$fifo" "$ecf" "$precf"
  run_bounded 20 "mkfifo $(printf '%q' "$fifo"); { read -r _; } < $(printf '%q' "$fifo") & readerpid=\$!; exec 4> $(printf '%q' "$fifo"); echo opened >&4; wait \"\$readerpid\"; if kill -0 \"\$readerpid\" 2>/dev/null; then echo alive > $(printf '%q' "$precf"); else echo dead > $(printf '%q' "$precf"); fi; node $(printf '%q' "$FU") bogus 1>&4 2>&4; echo \$? > $(printf '%q' "$ecf"); exec 4>&-"
  [[ "$BOUNDED_EC" == 0 ]] || log_fail "the closed-pipe usage-error run must finish inside the bound (BOUNDED_EC=$BOUNDED_EC)"
  [[ -f "$precf" ]] || log_fail "the reader-closed precondition was never recorded — the fifo setup did not run to completion"
  local precond; precond="$(cat "$precf")"
  [[ "$precond" == "dead" ]] \
    || log_fail "TEST-021c PRECONDITION FAILED: the reader must be confirmed exited (wait + kill -0) before node ever writes — this arm proves nothing about EPIPE-before-write otherwise, got \"$precond\""
  [[ -f "$ecf" ]] || log_fail "the writer's exit code was never recorded — the write end did not run to completion"
  local closed_ec; closed_ec="$(cat "$ecf")"
  [[ "$closed_ec" == 2 ]] \
    || log_fail "TEST-021 (c): a usage error whose output pipe's reader was CONFIRMED gone before the write must still exit 2 (an unhandled EPIPE reports 1), got $closed_ec"

  log_pass "an early-closing reader (head -n 1) leaves the writer at exit 0 with an empty stderr on both branches, the first line still arrives, and a usage error into a fifo whose reader is CONFIRMED gone before the write still exits 2 rather than 1 (TEST-021)"
}

# ==================== TEST-022 (cli-output-survives-a-pipe Spec-AC-05) ======
test_022_output_format_is_pinned() {
  log_info "Test: AC-005 — no output format change: the list header, a list row's field order, the --json top-level key set and its two-space indentation, and the add and close confirmation lines all match their frozen shapes, and the file-directed bytes equal the bytes a 400 ms slow reader receives through a pipe on the same fixture (TEST-022)..."
  mk_readers
  local led; led="$(mk_ledger t022)"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-fmt-seed","ref_id":"CHANGE-0100","severity":"P1","finding":"a seeded finding","decision":"deferred","source":"s"}' >> "$led"

  run_fu list --ledger "$led"
  [[ "$EC" == 0 ]] || log_fail "list must exit 0, got $EC: $ERR"
  grep -qE '^follow-ups: shown=[0-9]+ open=[0-9]+ closed=[0-9]+ total=[0-9]+ ledger=/' <<<"$OUT" \
    || log_fail "the list header line shape changed: $OUT"
  grep -qE '^open  fu-fmt-seed  P1  CHANGE-0100  age=([0-9]+d|n/a)  a seeded finding$' <<<"$OUT" \
    || log_fail "the list row field order or its two-space separator changed: $OUT"

  run_fu list --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "list --json must exit 0, got $EC: $ERR"
  local shape
  shape="$(node -e '
    const raw = require("fs").readFileSync(0,"utf8");
    const j = JSON.parse(raw);
    const keys = Object.keys(j).join(",");
    if (keys !== "ledger,counts,items,notes") { console.log("KEYS:" + keys); process.exit(0); }
    const second = raw.split("\n")[1];
    if (!/^  "ledger": "/.test(second)) { console.log("INDENT:" + JSON.stringify(second)); process.exit(0); }
    console.log("OK");
  ' <<<"$OUT")"
  [[ "$shape" == "OK" ]] || log_fail "the --json document shape or its two-space indentation changed: $shape"

  run_fu add --ledger "$led" --id fu-fmt-one --ref CHANGE-0001 --severity P2 --what w --why y --source s
  [[ "$EC" == 0 ]] || log_fail "add must exit 0, got $EC: $ERR"
  grep -qE '^follow-ups: added fu-fmt-one \(P2 CHANGE-0001\) — open backlog is now [0-9]+$' <<<"$OUT" \
    || log_fail "the add confirmation line shape changed: $OUT"

  run_fu close --ledger "$led" --id fu-fmt-one --resolved-by CHANGE-0002 --source abc123
  [[ "$EC" == 0 ]] || log_fail "close must exit 0, got $EC: $ERR"
  grep -qE '^follow-ups: fu-fmt-one -> done \(resolved_by CHANGE-0002\), proven by re-reading .+ — open backlog is now [0-9]+$' <<<"$OUT" \
    || log_fail "the close confirmation line shape changed: $OUT"

  # The other half of AC-005: what a file gets and what a pipe gets are the
  # same bytes on the same fixture, for both list branches. Run over an
  # ABOVE-BUFFER fixture, not the small one above — at two items the two
  # numbers agree even on the unfixed tree, and an assertion that cannot fail
  # is not one. Read through the SAME 400 ms slow reader TEST-019 uses, for the
  # same reason: through a fast reader the human branch delivered its full
  # 88020 bytes even on the unfixed tree, so that leg could not go red (round-1
  # validation F2, mutation M5).
  local bigled; bigled="$(mk_big_ledger t022big 500)"
  local slow_reader="node $(printf '%q' "$TEST_DIR/reader-slow.mjs") 400"
  local f
  for f in human json; do
    local target="$TEST_DIR/t022-$f.out" size
    if [[ "$f" == "json" ]]; then
      node "$FU" list --ledger "$bigled" --json > "$target"
      run_pipe_bounded 20 "$slow_reader" list --ledger "$bigled" --json
    else
      node "$FU" list --ledger "$bigled" > "$target"
      run_pipe_bounded 20 "$slow_reader" list --ledger "$bigled"
    fi
    size="$(fsize "$target")"
    [[ "$BOUNDED_EC" == 0 ]] || log_fail "the $f byte-equality run must finish inside the bound (BOUNDED_EC=$BOUNDED_EC)"
    # Above-buffer guard, the one TEST-019 already carries. Without it a shrunken
    # fixture makes this leg silently unfailable: below 65536 the two counts agree
    # even on the unfixed tree (round-2 validation F2-r2, proved by shrinking the
    # fixture to 5 entries and watching this arm pass on the pre-change tree while
    # TEST-019 failed loudly).
    [[ "$size" -gt 65536 ]] \
      || log_fail "$f: the byte-equality fixture must exceed the 65536 pipe buffer or this leg cannot fail, got $size"
    [[ "$PIPE_READER_OUT" == "$size" ]] \
      || log_fail "$f: a pipe received $PIPE_READER_OUT bytes but a file received $size"
  done

  log_pass "list header, row field order, --json key set and indentation, add and close confirmation lines all unchanged; file bytes equal pipe bytes on both branches through a 400 ms slow reader (TEST-022)"
}

# ==================== TEST-023 (registry-attribution-correction) ============
test_023_correct_flag() {
  log_info "Test: close --correct fixes a WRONG attribution on an already-closed id by appending a NEW follow_up_status record (never rewriting the old one); refuses on an OPEN id and on a no-op correction; a plain re-close without --correct stays the existing idempotent no-op (TEST-023)..."
  local led; led="$(mk_ledger t023)"
  printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-misattributed","ref_id":"CHANGE-0100","severity":"P2","finding":"needs the right credit","decision":"deferred","source":"s"}' >> "$led"

  run_fu close --ledger "$led" --id fu-misattributed --resolved-by WRONG-REF --source "s"
  [[ "$EC" == 0 ]] || log_fail "TEST-023: initial close must exit 0, got $EC: $ERR"

  # --correct on an OPEN id must refuse (exit 2, nothing appended).
  local led2; led2="$(mk_ledger t023-open)"
  printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-still-open","ref_id":"CHANGE-0100","severity":"P3","finding":"never closed","decision":"deferred","source":"s"}' >> "$led2"
  local before_open; before_open="$(fsize "$led2")"
  run_fu close --ledger "$led2" --id fu-still-open --resolved-by X --correct
  [[ "$EC" == 2 ]] || log_fail "TEST-023: --correct on an open id must exit 2, got $EC: $ERR"
  grep -qE "already be closed" <<<"$ERR" || log_fail "TEST-023: the open-id refusal must name the requirement: $ERR"
  [[ "$(fsize "$led2")" == "$before_open" ]] || log_fail "TEST-023: --correct on an open id must append nothing"

  # A plain re-close (no --correct) is still the existing idempotent no-op —
  # --correct must not have loosened the default path.
  local before; before="$(fsize "$led")"
  run_fu close --ledger "$led" --id fu-misattributed --resolved-by WRONG-REF --source "s"
  [[ "$EC" == 0 ]] || log_fail "TEST-023: a plain re-close must still exit 0, got $EC: $ERR"
  grep -qE "NOTE" <<<"$OUT$ERR" || log_fail "TEST-023: a plain re-close must still be a NOTE: $OUT $ERR"
  [[ "$(fsize "$led")" == "$before" ]] || log_fail "TEST-023: a plain re-close must still append nothing"

  # --correct with NO actual change (same resolved-by, same status) must
  # refuse — a correction that changes nothing is not a correction.
  run_fu close --ledger "$led" --id fu-misattributed --resolved-by WRONG-REF --status done --correct
  [[ "$EC" == 2 ]] || log_fail "TEST-023: a no-op --correct must exit 2, got $EC: $ERR"
  grep -qE "DIFFERENT" <<<"$ERR" || log_fail "TEST-023: the no-op refusal must name the requirement: $ERR"
  [[ "$(fsize "$led")" == "$before" ]] || log_fail "TEST-023: a no-op --correct must append nothing"

  # --correct with a genuine change: succeeds, and the ledger grows (a NEW
  # record is appended — the wrong one is never rewritten).
  run_fu close --ledger "$led" --id fu-misattributed --resolved-by RIGHT-REF --source "94ee37d" --correct
  [[ "$EC" == 0 ]] || log_fail "TEST-023: a genuine --correct must exit 0, got $EC: $ERR"
  [[ "$(fsize "$led")" -gt "$before" ]] || log_fail "TEST-023: a genuine --correct must append a new line"

  run_fu list --ledger "$led" --status done --json
  [[ "$EC" == 0 ]] || log_fail "TEST-023: post-correct list must exit 0"
  local corrected
  corrected="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const it=j.items.find(i=>i.id==="fu-misattributed");
    if (!it) { console.log("MISSING"); process.exit(0); }
    console.log(it.resolved_by==="RIGHT-REF" ? "OK" : JSON.stringify(it));
  ' <<<"$OUT")"
  [[ "$corrected" == "OK" ]] || log_fail "TEST-023: post-correct fold must project the corrected resolved_by: $corrected"

  # Append-only: BOTH the wrong close and the corrective close survive on
  # disk — a correction is a new record, never an edit of the old one.
  local wrong_count; wrong_count="$(grep -c "WRONG-REF" "$led")"
  [[ "$wrong_count" -ge 1 ]] || log_fail "TEST-023: the original wrong attribution must remain on disk (append-only, HAZ-LEDGER), found $wrong_count"

  log_pass "close --correct fixes a wrong attribution by appending a new record, refuses on an open id and on a no-op correction, and leaves the plain re-close no-op untouched (TEST-023)"
}


# ==================== TEST-006 (spec-shared-worktree-moves-another-agents-head) ====
# close --correct --why: the established cause corrects a terminal item's
# decision through one appended status record; the old ledger bytes stay a
# byte-exact prefix and an identical repeat appends nothing.
test_035_correct_decision() {
  log_info "Test: close --correct --why projects a corrected decision on the original id, append-only, and refuses an identical repeat (TEST-006)..."
  local led; led="$(mk_ledger t035)"
  printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-cause-unknown","ref_id":"CHANGE-0100","severity":"P1","finding":"head moved","decision":"The cause is not established","source":"s"}' >> "$led"
  run_fu close --ledger "$led" --id fu-cause-unknown --resolved-by sweep --source s
  [[ "$EC" == 0 ]] || log_fail "TEST-006: the initial close must exit 0, got $EC: $ERR"
  local old="$TEST_DIR/t035.old"; cp "$led" "$old"
  local before_lines; before_lines="$(nlines "$led")"

  run_fu close --ledger "$led" --id fu-cause-unknown --status done --resolved-by sweep --why "Two sessions shared one checkout." --source docs/issues/x.md --correct
  [[ "$EC" == 0 ]] || log_fail "TEST-006: a decision correction must exit 0, got $EC: $ERR"
  [[ "$(nlines "$led")" == "$((before_lines + 1))" ]] || log_fail "TEST-006: exactly one line must be appended"
  node -e 'const fs=require("fs");const a=fs.readFileSync(process.argv[1]),b=fs.readFileSync(process.argv[2]);process.exit(b.length>a.length&&b.subarray(0,a.length).equals(a)?0:1)' "$old" "$led" \
    || log_fail "TEST-006: the old ledger bytes are not a byte-exact prefix"

  run_fu list --ledger "$led" --status all --json
  local got
  got="$(node -e '
    const it=JSON.parse(require("fs").readFileSync(0,"utf8")).items.find(i=>i.id==="fu-cause-unknown");
    if (!it) { console.log("MISSING"); process.exit(0); }
    const ok = it.decision==="Two sessions shared one checkout." && it.status==="done" && it.resolved_by==="sweep";
    console.log(ok ? "OK" : JSON.stringify(it));
  ' <<<"$OUT")"
  [[ "$got" == OK ]] || log_fail "TEST-006: the JSON projection does not carry the corrected decision, status and resolver: $got"
  run_fu list --ledger "$led" --status all
  assert_payload_contains "$OUT" "fu-cause-unknown" "TEST-006: the text list must show the id"
  assert_payload_line_matches "$OUT" '^done  fu-cause-unknown  .*  decision: Two sessions shared one checkout\.$' \
    "TEST-006: the text row must show the corrected decision"

  local size; size="$(fsize "$led")"
  run_fu close --ledger "$led" --id fu-cause-unknown --status done --resolved-by sweep --why "Two sessions shared one checkout." --source docs/issues/x.md --correct
  [[ "$EC" == 2 ]] || log_fail "TEST-006: an identical repeat must refuse with exit 2, got $EC"
  [[ "$(fsize "$led")" == "$size" ]] || log_fail "TEST-006: an identical repeat must append zero bytes"
  run_fu close --ledger "$led" --id fu-cause-unknown --resolved-by sweep --why "x
y" --correct
  [[ "$EC" == 2 && "$(fsize "$led")" == "$size" ]] || log_fail "TEST-006: a multi-line --why must refuse without appending (got $EC)"
  run_fu close --ledger "$led" --id fu-cause-unknown --resolved-by other --why "z"
  [[ "$EC" == 2 && "$(fsize "$led")" == "$size" ]] || log_fail "TEST-006: --why without --correct must refuse without appending (got $EC)"

  # The real registry carries the established cause on the original id with
  # its original closure attribution (the one-time correction this scope made).
  run_fu list --ledger "$PROJECT_ROOT/docs/ai/decisions.jsonl" --status all --json --ref live-page-shows-dead-heartbeats-not-live-work
  got="$(node -e '
    const it=JSON.parse(require("fs").readFileSync(0,"utf8")).items.find(i=>i.id==="fu-head-moved-between-commands");
    if (!it) { console.log("MISSING"); process.exit(0); }
    const ok = /shared one checkout/.test(it.decision) && !/not established/.test(it.decision) && it.status==="done" && it.resolved_by==="test-framework-sweep";
    console.log(ok ? "OK" : JSON.stringify({decision:it.decision,status:it.status,resolved_by:it.resolved_by}));
  ' <<<"$OUT")"
  [[ "$got" == OK ]] || log_fail "TEST-006: the real fu-head-moved-between-commands does not carry the established cause: $got"
  log_pass "close --correct --why appends one record, keeps the old bytes as a prefix, projects the corrected decision in both formats, and refuses identical, multi-line and uncorrected forms (TEST-006)"
}

# mk_doc <name> <content> -> echoes a fresh fixture doc path under $TEST_DIR.
mk_doc() {
  local f="$TEST_DIR/$1.md"
  printf '%s\n' "$2" > "$f"
  printf '%s' "$f"
}

SELECT_SUITES="$PROJECT_ROOT/.aai/scripts/select-suites.mjs"

# The declared known-unverified allowlist (D10, Spec-AC-11): a SUBSET ratchet,
# not equality, so a later real close drains it and this arm still passes. At
# delivery it holds exactly the three claims measured at planning time —
# `docs/specs/SPEC-0156-...` claiming `fu-empty-path-cd-stays-in-shipping-repo`
# under CLOSED QUALIFIEDLY, and `docs/issues/CHANGE-0146-...` claiming
# `fu-validation-staleness-undetected` and `fu-tdd-skips-full-sweep` inline.
KNOWN_UNVERIFIED_CLOSURE_CLAIMS=(
  "fu-empty-path-cd-stays-in-shipping-repo"
  "fu-validation-staleness-undetected"
  "fu-tdd-skips-full-sweep"
)

# miss_ids_json <json> -> newline-separated MISS ids from a verify-closures
# --json payload (node does the parsing; bash never touches the JSON shape). The
# payload goes by stdin: Linux caps one argument at 128 KiB, and this one grows.
miss_ids_json() {
  node -e '
    const j = JSON.parse(require("fs").readFileSync(0,"utf8"));
    for (const c of j.claims) if (c.verdict === "MISS") console.log(c.id);
  ' <<<"$1"
}

# corpus_floor_check <json> -> OK, or TOO_LOW with the two counts.
corpus_floor_check() {
  node -e '
    const j = JSON.parse(require("fs").readFileSync(0,"utf8"));
    if (j.docs_scanned > 100 && j.counts.claims > 10) { console.log("OK"); process.exit(0); }
    console.log(`TOO_LOW docs_scanned=${j.docs_scanned} claims=${j.counts.claims}`);
  ' <<<"$1"
}

# misses_subset_of_allowlist <newline-separated miss ids> -> 0 (true) when
# every miss id is a member of KNOWN_UNVERIFIED_CLOSURE_CLAIMS, 1 otherwise.
misses_subset_of_allowlist() {
  local miss allowed found
  while IFS= read -r miss; do
    [[ -n "$miss" ]] || continue
    found=0
    for allowed in "${KNOWN_UNVERIFIED_CLOSURE_CLAIMS[@]}"; do
      [[ "$miss" == "$allowed" ]] && { found=1; break; }
    done
    [[ "$found" -eq 1 ]] || return 1
  done <<<"$1"
  return 0
}

# allowlist_entries_outside <space-separated delivery set> <space-separated
# members> -> prints every member NOT in the delivery set (Spec-AC-13,
# fu-closure-allowlist-pin-blocks-draining / fu-test029-count-not-subset):
# the delivery set is a CEILING on what the allowlist may ever carry, never
# a floor, so this only ever flags growth past it, never a drain below it.
allowlist_entries_outside() {
  local delivery_set=" $1 " members="$2" m
  local out=""
  for m in $members; do
    case "$delivery_set" in
      *" $m "*) ;;
      *) out="$out $m" ;;
    esac
  done
  printf '%s' "${out# }"
}

# ============================ TEST-024 (Spec-AC-06) ==========================
test_024_verify_closures_reads_both_claim_shapes() {
  log_info "Test: verify-closures --path --json parses BOTH recognized claim shapes (a labelled ## heading section, and the inline 'Registry items closed by this scope:' label) and reports every claimed fu- id with its folded ledger status (TEST-006)..."
  local led; led="$(mk_ledger t024)"
  printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-inline-claim-one","ref_id":"CHANGE-0100","severity":"P2","finding":"x","decision":"y","source":"s"}' >> "$led"
  printf '%s\n' '{"v":1,"ts":"2026-07-02T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-inline-claim-one","status":"done","resolved_by":"CHANGE-0100","source":"s"}' >> "$led"

  local doc_heading; doc_heading="$(mk_doc t024-heading "## Registry items closed by this scope

CLOSED FULLY:

- \`fu-heading-claim-one\` (P2) — description of the fix.

NOT CLOSED:

- \`fu-heading-disclaimed\` (P2) — a neighbour, not claimed.
")"
  run_fu verify-closures --path "$doc_heading" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-024: heading-shape run must exit 0, got $EC: $ERR"
  local h_check
  h_check="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const ids=j.claims.map(c=>c.id).sort();
    if (JSON.stringify(ids)!==JSON.stringify(["fu-heading-claim-one"])) { console.log("IDS:"+ids.join(",")); process.exit(0); }
    const c=j.claims[0];
    console.log(c.status==="absent" && c.verdict==="MISS" ? "OK" : JSON.stringify(c));
  ' <<<"$OUT")"
  [[ "$h_check" == "OK" ]] || log_fail "TEST-024: heading-shape claim/status wrong: $h_check ($OUT)"

  local doc_inline; doc_inline="$(mk_doc t024-inline "## Notes
- Registry items closed by this scope: \`fu-inline-claim-one\`, \`fu-inline-claim-two\`.
")"
  run_fu verify-closures --path "$doc_inline" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-024: inline-shape run must exit 0, got $EC: $ERR"
  local i_check
  i_check="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const ids=j.claims.map(c=>c.id).sort();
    if (JSON.stringify(ids)!==JSON.stringify(["fu-inline-claim-one","fu-inline-claim-two"])) { console.log("IDS:"+ids.join(",")); process.exit(0); }
    const one=j.claims.find(c=>c.id==="fu-inline-claim-one");
    const two=j.claims.find(c=>c.id==="fu-inline-claim-two");
    if (one.status!=="done" || one.verdict==="MISS") { console.log("ONE:"+JSON.stringify(one)); process.exit(0); }
    if (two.status!=="absent" || two.verdict!=="MISS") { console.log("TWO:"+JSON.stringify(two)); process.exit(0); }
    console.log("OK");
  ' <<<"$OUT")"
  [[ "$i_check" == "OK" ]] || log_fail "TEST-024: inline-shape claim/status wrong: $i_check ($OUT)"

  log_pass "verify-closures parses both the labelled heading shape and the inline label shape, reporting every claimed id with its folded status (TEST-006)"
}

# ============================ TEST-025 (Spec-AC-07) ==========================
test_025_four_parse_branches_exact_sets() {
  log_info "Test: the four D9 parse branches — labelled (claim vs disclaim), unlabelled 'none' sentinel (zero claims), any other unlabelled (every fu- id claimed), and the inline label vs. its untouched 'ratchet holds open' neighbour — each yield the EXACT claimed set, not merely a count (TEST-007)..."
  local led; led="$(mk_ledger t025)"

  local d1; d1="$(mk_doc t025-labelled "## Registry items closed by this scope

CLOSED FULLY:

- \`fu-labelled-claim-a\` (P2) — closed.

NOT CLOSED:

- \`fu-labelled-disclaim-b\` (P2) — not claimed.
")"
  run_fu verify-closures --path "$d1" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-025(labelled): must exit 0, got $EC: $ERR"
  local c1; c1="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).sort().join(","))' <<<"$OUT")"
  [[ "$c1" == "fu-labelled-claim-a" ]] || log_fail "TEST-025(labelled): claim set wrong: [$c1]"

  local d2; d2="$(mk_doc t025-none "## Registry items closed by this scope

none. A neighbour \`fu-none-neighbor\` is discussed here but not claimed.
")"
  run_fu verify-closures --path "$d2" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-025(none): must exit 0, got $EC: $ERR"
  local c2; c2="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.length)' <<<"$OUT")"
  [[ "$c2" == "0" ]] || log_fail "TEST-025(none): the none-sentinel section must yield ZERO claims, got $c2: $OUT"

  local d3; d3="$(mk_doc t025-other "## Registry items closed by this scope

68 items; see the analysis doc. One worth naming directly is \`fu-other-bare-claim\`.
")"
  run_fu verify-closures --path "$d3" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-025(other): must exit 0, got $EC: $ERR"
  local c3; c3="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).sort().join(","))' <<<"$OUT")"
  [[ "$c3" == "fu-other-bare-claim" ]] || log_fail "TEST-025(other): claim set wrong: [$c3]"

  local d4; d4="$(mk_doc t025-inline "## Notes
- Registry items closed: \`fu-inline-real-claim\`.
- Registry items the ratchet holds open: \`fu-ratchet-neighbor-not-a-claim\`.
")"
  run_fu verify-closures --path "$d4" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-025(inline): must exit 0, got $EC: $ERR"
  local c4; c4="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).sort().join(","))' <<<"$OUT")"
  [[ "$c4" == "fu-inline-real-claim" ]] || log_fail "TEST-025(inline): the 'ratchet holds open' neighbour must NOT be a claim: [$c4]"

  # The FIFTH branch, added by unsigned-spec-amendment-has-no-outflow: the
  # `none` sentinel under the INLINE label. It was implemented only for the
  # heading shape, so the same statement claimed nothing through one door and
  # four false MISSes through the other — reached the moment a spec wrote
  # "Registry items closed by this scope: none." followed by prose naming the
  # OPEN items it had checked. Both shapes now share one sentinel predicate.
  local d5; d5="$(mk_doc t025-inline-none "## Links
Registry items closed by this scope: none. \`node .aai/scripts/follow-ups.mjs list\`
returns open items (\`fu-inline-none-neighbor-a\`, \`fu-inline-none-neighbor-b\`);
none names this scope's subject.
")"
  run_fu verify-closures --path "$d5" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-025(inline-none): must exit 0, got $EC: $ERR"
  local c5; c5="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.length)' <<<"$OUT")"
  [[ "$c5" == "0" ]] || log_fail "TEST-025(inline-none): a statement saying 'none' claims nothing whichever shape carries it, got $c5: $OUT"

  # Bite control: the SAME inline label without the sentinel still claims, so
  # the branch above is a sentinel check and not a blanket exemption for the
  # inline shape.
  local d6; d6="$(mk_doc t025-inline-still-claims "## Links
Registry items closed by this scope: \`fu-inline-none-neighbor-a\` was closed here.
")"
  run_fu verify-closures --path "$d6" --ledger "$led" --json
  local c6; c6="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).join(","))' <<<"$OUT")"
  [[ "$c6" == "fu-inline-none-neighbor-a" ]] \
    || log_fail "TEST-025(inline-none bite): the inline shape must still claim when it does NOT say none: [$c6]"

  log_pass "all five D9 parse branches yield the exact claimed set, including the inline 'none' sentinel and its bite control (TEST-007)"
}

# ============================ TEST-026 (Spec-AC-08) ==========================
test_9710_none_before_a_list_claims_nothing() {
  log_info "Test: an inline 'none' followed by a blank line and a list claims nothing; the label without it still claims its list (TEST-9710)..."
  local led; led="$(mk_ledger t9710)"
  local doc got
  doc="$(mk_doc t9710-none "## Links
- Registry items closed by this scope: none.

- \`fu-t9710-neighbour-a\` stays open.
- \`fu-t9710-neighbour-b\` stays open.
")"
  run_fu verify-closures --path "$doc" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-9710: must exit 0, got $EC: $ERR"
  got="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).join(","))' <<<"$OUT")"
  [[ "$got" == "" ]] || log_fail "TEST-9710: 'none.' before a list must claim nothing, got [$got]"
  # A later label and a label without 'none' keep their claims.
  doc="$(mk_doc t9710-claims "## Links
Registry items closed: none.

- \`fu-t9710-neighbour-a\` stays open.

Registry items closed by this scope:

- \`fu-t9710-claimed\`
")"
  run_fu verify-closures --path "$doc" --ledger "$led" --json --strict
  [[ "$EC" == 1 ]] || log_fail "TEST-9710: a claim the registry does not back must fail --strict, got $EC: $OUT"
  got="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).join(","))' <<<"$OUT")"
  [[ "$got" == "fu-t9710-claimed" ]] || log_fail "TEST-9710: only the list of the second label is a claim, got [$got]"
  log_pass "TEST-9710 'none' before a list claims nothing and hides no other claim"
}

test_026_miss_and_attribution_tiers() {
  log_info "Test: a claimed id that is not done (absent from the ledger included) is a MISS; a claimed id that IS done but whose resolved_by bears no textual relation to the claiming document is an ATTRIBUTION note that never affects the exit code (TEST-008)..."
  local led; led="$(mk_ledger t026)"
  printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-done-but-unrelated","ref_id":"CHANGE-0100","severity":"P2","finding":"x","decision":"y","source":"s"}' >> "$led"
  printf '%s\n' '{"v":1,"ts":"2026-07-02T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-done-but-unrelated","status":"done","resolved_by":"zzz-completely-unrelated-slug","source":"s"}' >> "$led"

  local doc; doc="$(mk_doc CHANGE-9999-fixture-attribution-test "## Registry items closed by this scope

- \`fu-open-miss-id\` (P2) — never in the ledger at all.
- \`fu-done-but-unrelated\` (P2) — done, but resolved_by names something else entirely.
")"
  run_fu verify-closures --path "$doc" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-026: report-only run must exit 0 regardless of misses, got $EC: $ERR"
  local tally
  tally="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const miss=j.claims.filter(c=>c.verdict==="MISS");
    const attr=j.claims.filter(c=>c.verdict==="ATTRIBUTION");
    if (miss.length!==1 || miss[0].id!=="fu-open-miss-id") { console.log("MISS:"+JSON.stringify(miss)); process.exit(0); }
    if (attr.length!==1 || attr[0].id!=="fu-done-but-unrelated") { console.log("ATTR:"+JSON.stringify(attr)); process.exit(0); }
    console.log("OK");
  ' <<<"$OUT")"
  [[ "$tally" == "OK" ]] || log_fail "TEST-026: expected exactly one MISS and one ATTRIBUTION: $tally ($OUT)"

  log_pass "an absent/non-done claim is MISS, a done-but-misattributed claim is a report-only ATTRIBUTION note (TEST-008)"
}

# ============================ TEST-027 (Spec-AC-09) ==========================
test_027_exit_code_contract() {
  log_info "Test: verify-closures exits 0 in report-only mode regardless of misses, 1 under --strict when at least one MISS exists, and 2 on a usage error or an unreadable ledger/path (TEST-009)..."
  local led; led="$(mk_ledger t027)"
  local doc; doc="$(mk_doc t027-miss "## Registry items closed by this scope

- \`fu-t027-open-miss\` (P2) — never in the ledger.
")"

  run_fu verify-closures --path "$doc" --ledger "$led"
  [[ "$EC" == 0 ]] || log_fail "TEST-027(a): report-only with a miss present must exit 0, got $EC: $ERR"

  run_fu verify-closures --path "$doc" --ledger "$led" --strict
  [[ "$EC" == 1 ]] || log_fail "TEST-027(b): --strict with a miss must exit 1, got $EC: $ERR"

  run_fu verify-closures --path "$TEST_DIR/does-not-exist.md" --ledger "$led"
  [[ "$EC" == 2 ]] || log_fail "TEST-027(c): an unreadable --path must exit 2, got $EC: $ERR"

  log_pass "verify-closures exit contract: 0 report-only, 1 --strict-with-a-miss, 2 usage/unreadable (TEST-009)"
}

# ============================ TEST-028 (Spec-AC-10) ==========================
test_028_corpus_walk_unions_both_roots() {
  log_info "Test: verify-closures with no --path walks docs/specs and docs/issues and unions claims across both roots; a document with no closure statement contributes zero claims and no error (SEAM-4, TEST-010)..."
  local corpus="$TEST_DIR/t028-corpus"
  rm -rf "$corpus"
  mkdir -p "$corpus/docs/specs" "$corpus/docs/issues"
  local led; led="$(mk_ledger t028)"

  cat > "$corpus/docs/specs/SPEC-9001-fixture.md" <<'EOF'
## Registry items closed by this scope

CLOSED FULLY:

- `fu-corpus-spec-claim` (P2) — closed.
EOF
  cat > "$corpus/docs/issues/CHANGE-9001-fixture.md" <<'EOF'
## Notes
- Registry items closed by this scope: `fu-corpus-issue-claim`.
EOF
  cat > "$corpus/docs/specs/SPEC-9002-silent.md" <<'EOF'
# A perfectly ordinary spec with no closure statement at all.

Nothing here mentions any fu- id.
EOF

  local out ec=0
  out="$(cd "$corpus" && node "$FU" verify-closures --ledger "$led" --json 2>&1)" || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-028: corpus walk must exit 0, got $ec: $out"
  local check
  check="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const ids=j.claims.map(c=>c.id).sort();
    if (JSON.stringify(ids)!==JSON.stringify(["fu-corpus-issue-claim","fu-corpus-spec-claim"])) { console.log("IDS:"+ids.join(",")); process.exit(0); }
    console.log("OK");
  ' <<<"$out")"
  [[ "$check" == "OK" ]] || log_fail "TEST-028: expected the union of both roots' claims and nothing from the silent doc: $check ($out)"

  log_pass "verify-closures with no --path unions claims across docs/specs and docs/issues; a silent doc contributes zero claims and no error (SEAM-4, TEST-010)"
}

# ============================ TEST-029 (Spec-AC-11) ==========================
test_029_real_corpus_ratchet_is_a_subset() {
  log_info "Test: corpus mode over the REAL repository exits 0 and its MISS set is a SUBSET of the declared allowlist (exactly 3 entries at delivery); a fixture claim outside the allowlist would fail this arm's own subset check (TEST-011)..."
  local out ec=0
  out="$(cd "$PROJECT_ROOT" && node "$FU" verify-closures --json 2>&1)" || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-029: real-corpus report-only run must exit 0, got $ec: $out"

  # N2 (review round-3): a MISS-set-is-a-subset check alone passes vacuously
  # over an empty scan (zero docs found, zero claims extracted) — the exact
  # silent-guard failure mode this scope exists to close. A broken cwd, a
  # renamed docs root, or a regex regression in extractClaims must fail this
  # ratchet loudly instead of passing it. Floors are conservative against the
  # measured real-repo counts (docs=410, claims=33 at review time).
  local floor_check; floor_check="$(corpus_floor_check "$out")"
  [[ "$floor_check" == "OK" ]] \
    || log_fail "TEST-029: the real-corpus scan found suspiciously few docs/claims (want docs_scanned > 100 and claims > 10) — $floor_check ($out)"

  local misses; misses="$(miss_ids_json "$out")"
  misses_subset_of_allowlist "$misses" \
    || log_fail "TEST-029: the real corpus reported a MISS outside the declared allowlist — either a real closure claim broke, or the allowlist needs a deliberate, reviewed update. misses=[$misses] allowlist=[${KNOWN_UNVERIFIED_CLOSURE_CLAIMS[*]}]"

  # Spec-AC-13 (fu-closure-allowlist-pin-blocks-draining,
  # fu-test029-count-not-subset): the property this pin MEANS is "no entry
  # outside the allowlist", which is a SUBSET claim about the allowlist's
  # relationship to the three entries measured at delivery — not a COUNT or
  # a byte-identity claim about the allowlist itself. `-eq 3` plus an exact
  # sorted-contents match reddened the suite the moment any ONE of the three
  # was legitimately closed and drained (the allowlist's whole reason to
  # exist), which is D7's exact shape: the cheapest legal repair (closing one
  # entry) broke a test written for a different claim. The delivery-time set
  # is now the CEILING, never the floor: the allowlist may shrink to zero as
  # entries close, but every entry it still carries must come from that set.
  local delivery_set="fu-empty-path-cd-stays-in-shipping-repo fu-tdd-skips-full-sweep fu-validation-staleness-undetected"
  [[ "${#KNOWN_UNVERIFIED_CLOSURE_CLAIMS[@]}" -le 3 ]] \
    || log_fail "TEST-029: the allowlist may only DRAIN from the three entries measured at delivery, never grow past them, got ${#KNOWN_UNVERIFIED_CLOSURE_CLAIMS[@]}: [${KNOWN_UNVERIFIED_CLOSURE_CLAIMS[*]}]"
  local outside; outside="$(allowlist_entries_outside "$delivery_set" "${KNOWN_UNVERIFIED_CLOSURE_CLAIMS[*]}")"
  [[ -z "$outside" ]] \
    || log_fail "TEST-029: allowlist entry outside the three entries measured at delivery ($delivery_set) — draining a listed entry is fine, adding one that was never in it is not: $outside"

  # Negative control (Spec-AC-12/DEBT-0004, TEST-424): the real check above
  # only ever runs over the shipped (currently-legal) array, so it has never
  # been OBSERVED failing on a growth outside the delivery set, nor
  # OBSERVED passing on a legal drain. Two local scratch arrays, never the
  # global one, prove both.
  # (Two members assigned to plain variables FIRST, not inlined as string
  # literals inside a command substitution: one of the real fu- ids below
  # spells "-cd-", and the hygiene pack's cd-subshell-leak scanner matches a
  # bare `cd` token anywhere inside a `$( ... )` payload — a false positive
  # on this literal DATA, not a real leak, that a variable reference does
  # not trigger.)
  local drained_members="fu-empty-path-cd-stays-in-shipping-repo fu-tdd-skips-full-sweep"
  local drained_outside; drained_outside="$(allowlist_entries_outside "$delivery_set" "$drained_members")"
  [[ -z "$drained_outside" ]] \
    || log_fail "TEST-029 negative control: draining the allowlist to two of the three delivery entries was wrongly flagged: $drained_outside"
  local grown_members="fu-empty-path-cd-stays-in-shipping-repo fu-tdd-skips-full-sweep fu-validation-staleness-undetected fu-never-in-the-delivery-set"
  local grown_outside; grown_outside="$(allowlist_entries_outside "$delivery_set" "$grown_members")"
  case "$grown_outside" in
    *fu-never-in-the-delivery-set*) ;;
    *) log_fail "TEST-029 negative control: an allowlist entry outside the delivery set was NOT detected by allowlist_entries_outside() — the guard would stay silent on the exact growth it exists to catch" ;;
  esac

  # A fixture claim to an id that is definitely never in the ledger, and
  # definitely not in the allowlist, must FAIL the subset check — proving the
  # ratchet mechanism itself (not just the real corpus's current shape).
  local led; led="$(mk_ledger t029)"
  local doc; doc="$(mk_doc t029-outside-allowlist "## Registry items closed by this scope

- \`fu-t029-never-real-never-allowed\` (P2) — a synthetic miss outside the allowlist.
")"
  run_fu verify-closures --path "$doc" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-029: the synthetic fixture run must itself exit 0 (report-only), got $EC: $ERR"
  local synth_misses; synth_misses="$(miss_ids_json "$OUT")"
  if misses_subset_of_allowlist "$synth_misses"; then
    log_fail "TEST-029: a MISS outside the allowlist was incorrectly accepted as a subset — the ratchet mechanism itself is broken: [$synth_misses]"
  fi

  log_pass "the real corpus's MISS set is a subset of the exactly-three-entry allowlist; the subset check itself correctly rejects a MISS outside it (TEST-011)"
}

# ============================ TEST-030 (Spec-AC-12) ==========================
test_030_suite_map_glob_and_seam3_regression() {
  log_info "Test: select-suites.mjs maps a changed docs/specs/*.md and docs/issues/*.md path to aai-follow-ups via the new suite-map.yaml globs; the pre-existing list --json assertions (TEST-002) are re-run unchanged (SEAM-3, TEST-012)..."
  [[ -f "$SELECT_SUITES" ]] || log_skip "select-suites.mjs not found: $SELECT_SUITES"

  local sel_spec
  sel_spec="$(printf '%s\n' "docs/specs/SPEC-9999-does-not-need-to-exist.md" | node "$SELECT_SUITES" --repo-root "$PROJECT_ROOT" --files-from - 2>&1)"
  grep -qF "SELECTED aai-follow-ups" <<<"$sel_spec" \
    || log_fail "TEST-030: a changed docs/specs/*.md must select aai-follow-ups: $sel_spec"

  local sel_issue
  sel_issue="$(printf '%s\n' "docs/issues/CHANGE-9999-does-not-need-to-exist.md" | node "$SELECT_SUITES" --repo-root "$PROJECT_ROOT" --files-from - 2>&1)"
  grep -qF "SELECTED aai-follow-ups" <<<"$sel_issue" \
    || log_fail "TEST-030: a changed docs/issues/*.md must select aai-follow-ups: $sel_issue"

  # SEAM-3: the new subcommand must not move `list`'s own argv parse or exit
  # contract — re-run the pre-existing TEST-002 assertions verbatim.
  test_002_query_path

  log_pass "select-suites.mjs maps a changed docs/specs or docs/issues path to aai-follow-ups; the pre-existing list --json assertions still hold unchanged (SEAM-3, TEST-012)"
}

# other_frozen_specs_touched(diff_text, own_spec_filename) — given the
# newline-separated `docs/specs/*.md` paths a diff touched, and the filename
# of the spec whose OWN delivery the diff is expected to be, returns every
# OTHER spec path present. Factored out of test_031 (Spec-AC-12/TEST-448) so
# the SAME comparison the real check runs can also be driven, in-suite,
# against a fixture diff that proves it actually flags a second frozen spec
# — not only that it stays quiet on the (now permanent) case where the
# diff never touches SPEC-0159 at all.
other_frozen_specs_touched() {
  local diff_text="$1" own="$2"
  printf '%s\n' "$diff_text" | grep -v -F "$own" | grep -v '^$' || true
}

# ============================ TEST-031 (Spec-AC-13) ==========================
# Direct lane (spec's own strategy split): a ledger close transaction has no
# meaningful RED phase. This arm verifies the CLOSURE STEP actually landed —
# it is expected to be RED until that step runs (the ids start `open`), and
# GREEN once `follow-ups.mjs close` has been run for real against the live
# ledger for both ids this scope's ISSUE-0046 names.
test_031_both_registry_items_closed_for_real() {
  log_info "Test: both fu-adhoc-probes-unisolated-report-only and fu-spec-closes-claim-unverified are closed for real in the live ledger, resolved_by naming this scope; no other frozen spec document is amended by this scope's diff (TEST-013)..."
  local out ec=0
  local uncovered_note=""
  out="$(cd "$PROJECT_ROOT" && node "$FU" list --ref registry-audit-20260820 --status all --json 2>&1)" || ec=$?
  [[ "$ec" == 0 ]] || log_fail "TEST-031: list must exit 0, got $ec: $out"
  local check
  check="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const want=["fu-adhoc-probes-unisolated-report-only","fu-spec-closes-claim-unverified"];
    for (const id of want) {
      const it=j.items.find(i=>i.id===id);
      if (!it) { console.log("MISSING:"+id); process.exit(0); }
      if (it.status!=="done") { console.log("NOT-DONE:"+id+" status="+it.status); process.exit(0); }
      if (!it.resolved_by || !/adhoc-probes-unisolated-report-only/.test(it.resolved_by)) {
        console.log("BAD-RESOLVED-BY:"+id+" resolved_by="+it.resolved_by); process.exit(0);
      }
    }
    console.log("OK");
  ' <<<"$out")"
  [[ "$check" == "OK" ]] \
    || log_fail "TEST-031: both registry items must be closed done with resolved_by naming this scope — run the documented close step if this is the first failure: $check"

  # Delivery-diff guard: this scope's OWN delivery must not have amended any
  # OTHER frozen spec document's "Registry items closed by this scope" claim
  # (Spec-AC-13). This is a fact about THIS scope's delivery diff, not a
  # standing invariant about whatever branch happens to run this shared
  # suite later — a naive `$BASE_REF...HEAD` comparison is branch-agnostic
  # and re-fires on every future unrelated branch that touches ANY
  # docs/specs/*.md file, since suite-map.yaml routes such diffs straight at
  # this suite (BLOCKING B1, review round 2). Gate the check on this scope's
  # own spec document actually being part of the live diff: that is true
  # only while this scope's own branch is being delivered (before merge, or
  # standalone in a fixture clone that still carries these commits) and
  # false for every branch before or after it, so the assertion cannot
  # misfire on someone else's delivery while still catching a real
  # violation in this scope's own.
  if git -C "$PROJECT_ROOT" rev-parse --verify -q "$BASE_REF" >/dev/null 2>&1; then
    local spec_diff own_spec_touched other_specs
    spec_diff="$(git -C "$PROJECT_ROOT" diff --name-only "$BASE_REF"...HEAD -- 'docs/specs/*.md' 2>/dev/null)"
    own_spec_touched="$(printf '%s\n' "$spec_diff" | grep -F 'SPEC-0159-spec-adhoc-probes-unisolated-report-only.md' || true)"
    if [[ -n "$own_spec_touched" ]]; then
      other_specs="$(other_frozen_specs_touched "$spec_diff" 'SPEC-0159-spec-adhoc-probes-unisolated-report-only.md')"
      [[ -z "$other_specs" ]] \
        || log_fail "TEST-031: this scope's diff touches another frozen spec document, which Spec-AC-13 forbids: $other_specs"
    else
      # Spec-AC-13 (fu-test031-guard-dies-at-rename), corrected at
      # remediation (validation round 1 BLOCKING-9): SPEC-0159 is this
      # guard's OWN scope, now merged history — it will never again be part
      # of a live $BASE_REF...HEAD diff, so this branch is not an
      # occasional degrade, it is this guard's PERMANENT resting state on
      # every branch from here on. Reporting UNCOVERED and then still
      # falling through to a log_pass that claimed "no other frozen spec
      # document is touched" was exactly the shape Spec-AC-14 exists to
      # refuse: UNCOVERED is not a synonym for verified, so the marker below
      # is threaded into this function's OWN final verdict message instead
      # of being silently absorbed into an unqualified PASS claim. A hard
      # `log_fail` here — this suite runs `set -euo pipefail` with a
      # fatal-on-first-failure log_fail, unlike the soft per-arm registries
      # some sibling suites use — would abort the WHOLE suite immediately
      # and void every test after this one (TEST-443, TEST-032 and more),
      # exactly the BLOCKING-16 log_skip trap this same ride fixed
      # elsewhere; this permanent condition would then fail every run
      # forever with no way to observe anything past it. The negative
      # control immediately below is this guard's real, ongoing protection
      # (it exercises the SAME comparison function on a live fixture on
      # every run) and is what actually gates this function's PASS/FAIL.
      uncovered_note="TEST-031's delivery-diff guard: PERMANENTLY UNCOVERED on its primary path (SPEC-0159 is merged history and can never again appear in a live $BASE_REF...HEAD diff) — only the fixture negative control below still exercises it"
      log_info "TEST-031: UNCOVERED — this scope's own spec document (SPEC-0159, now merged history) is not part of the live $BASE_REF...HEAD diff, so the delivery-diff guard's PRIMARY path has nothing of its own delivery left to check, on this branch or any future one"
    fi
  else
    uncovered_note="TEST-031's delivery-diff guard: UNCOVERED — base ref $BASE_REF not resolvable here — only the fixture negative control below still exercises it"
    log_info "TEST-031: UNCOVERED — base ref $BASE_REF not resolvable here, so the delivery-diff guard cannot compute a diff at all (degrade, not a failure)"
  fi

  # Negative control (Spec-AC-12/DEBT-0004, TEST-448): the real arm above can
  # only ever run on SPEC-0159's own now-merged delivery branch, which no
  # longer exists — it has never been OBSERVED failing on a real violation.
  # A fixture diff naming two frozen specs, ONE of them "own", proves the
  # SAME comparison the real check uses actually flags the other one.
  local fx_diff fx_violation
  fx_diff="$(printf '%s\n' \
    'docs/specs/SPEC-0159-spec-adhoc-probes-unisolated-report-only.md' \
    'docs/specs/SPEC-0042-spec-some-other-frozen-scope.md')"
  fx_violation="$(other_frozen_specs_touched "$fx_diff" 'SPEC-0159-spec-adhoc-probes-unisolated-report-only.md')"
  case "$fx_violation" in
    *SPEC-0042-spec-some-other-frozen-scope.md*) ;;
    *) log_fail "TEST-031 negative control: a fixture diff touching a second frozen spec was NOT flagged by other_frozen_specs_touched() — the delivery-diff guard would stay silent on the exact violation it exists to catch" ;;
  esac
  fx_diff="$(printf '%s\n' 'docs/specs/SPEC-0159-spec-adhoc-probes-unisolated-report-only.md')"
  fx_violation="$(other_frozen_specs_touched "$fx_diff" 'SPEC-0159-spec-adhoc-probes-unisolated-report-only.md')"
  [[ -z "$fx_violation" ]] \
    || log_fail "TEST-031 negative control: a diff touching ONLY this scope's own spec was wrongly flagged: $fx_violation"

  if [[ -n "$uncovered_note" ]]; then
    log_pass "both registry items named by ISSUE-0046 are closed for real, resolved_by naming this scope; the delivery-diff guard's PRIMARY path is UNCOVERED ($uncovered_note), so this verdict rests on its fixture negative control alone, which proves it still has teeth (TEST-013/TEST-448/Spec-AC-12+13)"
  else
    log_pass "both registry items named by ISSUE-0046 are closed for real, resolved_by naming this scope; no other frozen spec document is touched, and the delivery-diff guard's fixture negative control proves it still has teeth (TEST-013/TEST-448/Spec-AC-12+13)"
  fi
}

# ============================ TEST-443 (Spec-AC-26) ===========================
# spec-test-framework-sweep's own registry closure claim, over the REAL ledger:
# `verify-closures --strict` over the spec exits 0, every one of the 78 frozen
# bucket ids is terminal (done or dropped) with resolved_by naming this ride,
# and the union of the spec's own closed(48)+rejected(30) tables is EXACTLY
# those 78 ids — no more, no fewer. (84 = 48+36 at freeze; corrected to 78 =
# 48+30 at remediation, validation round 5 BLOCKING-2, see the spec's own
# `## Amendment`: SIX owner sign-off trackers for OTHER specs were mistakenly
# swept into the rejected-36 (five named by the validator, a sixth found
# while re-verifying the fix under a corrected TEST-009) and are now removed
# from this scope's bucket entirely — reopened under their own ids via the
# new `follow-ups.mjs reopen` rather than closed here under any status.)
#
# The frozen id list's canonical source is now the spec's OWN closed+rejected
# tables (docs/specs/SPEC-0179-spec-test-framework-sweep.md, tracked and
# committed), not docs/ai/tdd/spec-test-framework-sweep/bucket-open-2026-09-13.txt
# (.gitignore:35 `docs/ai/tdd/**` — untracked). BLOCKING-16 (validation round
# 1): that file does not exist in a fresh clone, and this test used to
# `log_skip` on its absence — `log_skip` is `exit 42`, which VOIDS THE WHOLE
# SUITE (see the warning at the top of this file). NEVER log_skip here for
# that reason. The spec's two tables are proven byte-set-identical to the
# frozen bucket file's 78 ids (diff empty both ways, checked when building
# this fix — the local gitignored bucket file was itself trimmed from 84 to
# 78 rows at the same remediation, since it is a cached query dump, not a
# ledger); the bucket file, where present, is still cross-checked below as
# a non-blocking corroboration — its absence no longer removes coverage.
test_032_spec_test_framework_sweep_closure_is_real() {
  log_info "Test: spec-test-framework-sweep's registry closure — verify-closures --strict exits 0, all 78 frozen bucket ids are terminal and resolved_by this ride, and the closed+rejected union is exactly the 78 ids (TEST-443)..."
  local spec_path="$PROJECT_ROOT/docs/specs/SPEC-0179-spec-test-framework-sweep.md"
  local bucket="$PROJECT_ROOT/docs/ai/tdd/spec-test-framework-sweep/bucket-open-2026-09-13.txt"
  [[ -f "$spec_path" ]] || log_skip "spec not found: $spec_path"

  local vc_out vc_rc=0
  vc_out="$(node "$FU" verify-closures --path "$spec_path" --strict 2>&1)" || vc_rc=$?
  [[ "$vc_rc" == 0 ]] || log_fail "TEST-443: verify-closures --strict must exit 0 over this spec, got $vc_rc: $vc_out"
  grep -qE 'miss=0' <<<"$vc_out" \
    || log_fail "TEST-443: verify-closures reported a nonzero miss count: $vc_out"

  # Union of the spec's OWN closed+rejected tables, read straight from its
  # prose (the same two headings verify-closures itself parses for `claims`).
  # This union IS the frozen bucket — the canonical, tracked source.
  local closed_ids rejected_ids union_ids
  closed_ids="$(awk '/^## Registry items closed by this scope/{f=1;next} /^## Registry items rejected by this scope/{f=0} f' "$spec_path" \
    | grep -oE 'fu-[a-z0-9-]+' | sort -u)"
  rejected_ids="$(awk '/^## Registry items rejected by this scope/{f=1;next} /^## GitHub issues/{f=0} f' "$spec_path" \
    | grep -oE '^\| fu-[a-z0-9-]+' | grep -oE 'fu-[a-z0-9-]+' | sort -u)"
  union_ids="$(printf '%s\n%s\n' "$closed_ids" "$rejected_ids" | sort -u)"
  local union_count
  union_count="$(printf '%s\n' "$union_ids" | grep -c .)"
  # 84 at freeze; corrected to 78 at remediation (validation round 5
  # BLOCKING-2, see the spec's own `## Amendment`): six owner sign-off
  # trackers for OTHER specs were mistakenly swept into this scope's
  # rejected-36 (five named by the validator, a sixth found while
  # re-verifying the fix under a corrected TEST-009) and are now REMOVED
  # from the bucket entirely (reopened under their own ids instead of closed
  # under any status here) — 48 closed + 30 rejected = 78.
  [[ "$union_count" == 78 ]] \
    || log_fail "TEST-443: the spec's closed+rejected union is $union_count ids, want 78"

  local bucket_ids="$union_ids"
  if [[ -f "$bucket" ]]; then
    # Non-blocking corroboration only: a mismatch here is real evidence
    # (recorded via log_fail), but the file's ABSENCE (the CI/fresh-clone
    # case, since it is gitignored) must never remove coverage — only a
    # `log_fail` below can do that, never a `log_skip`.
    local raw_bucket_ids raw_bucket_count diff1 diff2
    raw_bucket_ids="$(awk '{print $2}' "$bucket" | sort -u)"
    raw_bucket_count="$(printf '%s\n' "$raw_bucket_ids" | grep -c .)"
    [[ "$raw_bucket_count" == 78 ]] \
      || log_fail "TEST-443: the frozen bucket list itself no longer holds 78 ids (got $raw_bucket_count) — the FROZEN partition moved, which this test cannot reconcile"
    diff1="$(comm -23 <(printf '%s\n' "$raw_bucket_ids") <(printf '%s\n' "$union_ids"))"
    diff2="$(comm -13 <(printf '%s\n' "$raw_bucket_ids") <(printf '%s\n' "$union_ids"))"
    [[ -z "$diff1" ]] \
      || log_fail "TEST-443: frozen bucket id(s) missing from the spec's closed+rejected union: $diff1"
    [[ -z "$diff2" ]] \
      || log_fail "TEST-443: the spec's closed+rejected union names id(s) outside the frozen bucket: $diff2"
  else
    log_info "TEST-443: the untracked bucket file is absent here (expected in a fresh clone/CI — it is gitignored); the frozen id list is read from the spec's own tracked closed+rejected tables instead, which is now the canonical source"
  fi

  # Every one of the 78 ids is terminal in the REAL ledger, resolved_by this
  # ride — not merely claimed in the spec's own prose.
  # ONE registry read (spec-detached-sweep-test-runs D4). This loop used to
  # spawn `list --status all --json 2>/dev/null` once per id and parse it
  # unchecked; under sweep load one call printed nothing and the suite died on
  # a JSON SyntaxError with the exit status and stderr thrown away
  # (fu-follow-ups-test443-empty-json). The read is checked once, and every id
  # is resolved from that one document in one node process. No retry.
  fu_read_registry_json || log_fail "TEST-443: $FU_READ_ERR"
  local rows
  # shellcheck disable=SC2086 # one argument per id, newline-separated
  rows="$(printf '%s' "$FU_JSON" | node -e '
    let d="";process.stdin.on("data",c=>d+=c);
    process.stdin.on("end",()=>{
      const j=JSON.parse(d);
      const items=Array.isArray(j)?j:(j.items||j.followUps||[]);
      for (const id of process.argv.slice(1)) {
        const it=items.find(x=>x.id===id);
        console.log(it?[id,String(it.status),it.resolved_by||"-"].join("\t"):[id,"MISSING","-"].join("\t"));
      }
    });' $bucket_ids)" || log_fail "TEST-443: resolving the bucket ids from the registry document failed"
  local id status resolved_by bad_status="" bad_attrib=""
  while IFS=$'\t' read -r id status resolved_by; do
    [[ -n "$id" ]] || continue
    [[ "$status" != "MISSING" ]] || { bad_status="${bad_status:+$bad_status }$id(missing)"; continue; }
    [[ "$resolved_by" != "-" ]] || resolved_by=""
    case "$status" in
      done|dropped) ;;
      *) bad_status="${bad_status:+$bad_status }$id($status)" ;;
    esac
    # "test-framework-sweep" exactly, OR "test-framework-sweep-<suffix>" --
    # the one disclosed carve-out this ride's own remediation used
    # (fu-spec-evidence-cites-gitignored-path, --correct'd to
    # "test-framework-sweep-remediation": the tool's own close --correct
    # requires a DIFFERENT resolved_by than the record being corrected, so a
    # same-ride-prefixed variant is how a WITHIN-RIDE reason correction is
    # expressed at all; review NB-14). Still ties every id to THIS ride —
    # an unrelated resolved_by fails exactly as before.
    # Cross-sweep reconciliation (merge of main e6aae10b, sweep 3): this ride
    # DROPPED fu-role-guard-blocks-own-fixtures ("the fix is in state.mjs, an
    # L3 surface"); dispatch-state-sweep then fixed it at cause in state.mjs
    # and closed it done. The later, truer record wins in the fold; the id
    # stays in this spec's rejected table as history. Only this one id, only
    # that one ride — any other foreign resolved_by still fails.
    if [[ "$id" == "fu-role-guard-blocks-own-fixtures" && "$resolved_by" == "dispatch-state-sweep" ]]; then
      continue
    fi
    # Cross-sweep reconciliation (canon-is-a-build-artifact remediation
    # round 1, 2026-09-25): this spec's own `## Registry items rejected by
    # this scope` table records THREE ids as `status: dropped,
    # resolved_by: test-framework-sweep, source: "wrong subsystem ..."` —
    # each one explicitly routed to a NAMED successor ride by that same drop
    # reason (fu-contract-prefix-order-unenforced -> "the subagent contract
    # and dispatch payload assembly, sweep 7"; fu-sweep-scope-excludes-repo-
    # root and fu-sweep-regex-misses-present-tense -> "withdrawn-claim
    # sweeps, DEBT-0007, sweep 7"). canon-is-a-build-artifact IS sweep 7: it
    # reopened all three, built the capability each one named (Spec-AC-01..07,
    # Spec-AC-08..11) and closed them for real. The later, truer record wins
    # in the fold; each id stays in THIS spec's (SPEC-0179's) rejected table
    # as history — its own dropped-reason literally forecast the ride that
    # would close it. Only these three ids, only that one ride — any other
    # foreign resolved_by still fails.
    case "$id" in
      fu-contract-prefix-order-unenforced|fu-sweep-scope-excludes-repo-root|fu-sweep-regex-misses-present-tense)
        [[ "$resolved_by" == "canon-is-a-build-artifact" ]] && continue
        ;;
    esac
    case "$resolved_by" in
      test-framework-sweep|test-framework-sweep-*) ;;
      *) bad_attrib="${bad_attrib:+$bad_attrib }$id($resolved_by)" ;;
    esac
  done <<< "$rows"
  [[ -z "$bad_status" ]] \
    || log_fail "TEST-443: id(s) not terminal in the real ledger: $bad_status"
  [[ -z "$bad_attrib" ]] \
    || log_fail "TEST-443: id(s) not resolved_by test-framework-sweep: $bad_attrib"

  log_pass "TEST-443: verify-closures --strict exits 0 over spec-test-framework-sweep, all 78 frozen bucket ids are terminal and resolved_by this ride, and the closed+rejected union is exactly those 78 ids"
}

# ======================== TEST-456 (BLOCKING-2, validation round 5) ==========
# fu-registry-has-no-reopen (2026-08-29): `close` only ever appends
# done/dropped, so an item closed on a mistaken premise had no way back into
# the backlog short of hand-editing the append-only ledger. `reopen` is the
# missing counterpart. This arm proves: a reopen on a closed id appends an
# "open" follow_up_status record and the fold immediately projects the item
# as open again (never rewriting the closing record — both survive on disk);
# reopen refuses on an id that is ALREADY open (nothing to reopen); reopen
# refuses on an unknown id; and --help documents the subcommand.
test_033_reopen_appends_open_status() {
  log_info "Test: follow-ups.mjs reopen appends a new open follow_up_status record, refuses on an already-open id and on an unknown id, and the fold reads the item as open again (TEST-456)..."
  local led; led="$(mk_ledger t456)"
  printf '%s\n' '{"v":1,"ts":"2026-07-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-reopen-me","ref_id":"CHANGE-0100","severity":"P2","finding":"closed too early","decision":"deferred","source":"s"}' >> "$led"

  run_fu close --ledger "$led" --id fu-reopen-me --resolved-by CHANGE-0101 --status dropped --source "premature"
  [[ "$EC" == 0 ]] || log_fail "TEST-456: setup close must exit 0, got $EC: $ERR"

  # reopen refuses on an UNKNOWN id (exit 2, nothing appended).
  local before_unknown; before_unknown="$(fsize "$led")"
  run_fu reopen --ledger "$led" --id fu-never-existed --reason "typo'd id"
  [[ "$EC" == 2 ]] || log_fail "TEST-456: reopen on an unknown id must exit 2, got $EC: $ERR"
  grep -qE "unknown --id" <<<"$ERR" || log_fail "TEST-456: the unknown-id refusal must name the requirement: $ERR"
  [[ "$(fsize "$led")" == "$before_unknown" ]] || log_fail "TEST-456: reopen on an unknown id must append nothing"

  # reopen requires --reason.
  run_fu reopen --ledger "$led" --id fu-reopen-me
  [[ "$EC" == 2 ]] || log_fail "TEST-456: reopen with no --reason must exit 2, got $EC: $ERR"
  grep -qE "requires --reason" <<<"$ERR" || log_fail "TEST-456: the missing-reason refusal must name the requirement: $ERR"

  # The genuine reopen: succeeds, and the ledger GROWS (append-only — the
  # dropped record from setup is never edited or removed).
  local before; before="$(fsize "$led")"
  run_fu reopen --ledger "$led" --id fu-reopen-me --reason "dropped in error, the defect survives" --source "bot review"
  [[ "$EC" == 0 ]] || log_fail "TEST-456: a genuine reopen must exit 0, got $EC: $ERR"
  [[ "$(fsize "$led")" -gt "$before" ]] || log_fail "TEST-456: a genuine reopen must append a new line"

  run_fu list --ledger "$led" --status open --json
  [[ "$EC" == 0 ]] || log_fail "TEST-456: post-reopen list --status open must exit 0, got $EC: $ERR"
  local reopened
  reopened="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const it=j.items.find(i=>i.id==="fu-reopen-me");
    if (!it) { console.log("MISSING"); process.exit(0); }
    console.log(it.status==="open" && it.reopen_reason==="dropped in error, the defect survives" ? "OK" : JSON.stringify(it));
  ' <<<"$OUT")"
  [[ "$reopened" == "OK" ]] || log_fail "TEST-456: the fold must project fu-reopen-me as open with the given reason: $reopened"

  # Append-only: BOTH the original drop and the reopen survive on disk.
  local dropped_count; dropped_count="$(grep -c "CHANGE-0101" "$led")"
  [[ "$dropped_count" -ge 1 ]] || log_fail "TEST-456: the original dropped record must remain on disk (append-only, HAZ-LEDGER), found $dropped_count"

  # reopen on an id that is ALREADY open must refuse — not a silent no-op,
  # since there is no closed record for it to reopen.
  local before_open; before_open="$(fsize "$led")"
  run_fu reopen --ledger "$led" --id fu-reopen-me --reason "again"
  [[ "$EC" == 2 ]] || log_fail "TEST-456: reopen on an already-open id must exit 2, got $EC: $ERR"
  grep -qE "requires fu-reopen-me to be closed" <<<"$ERR" || log_fail "TEST-456: the already-open refusal must name the requirement: $ERR"
  [[ "$(fsize "$led")" == "$before_open" ]] || log_fail "TEST-456: reopen on an already-open id must append nothing"

  # --help documents it.
  local help_out; help_out="$(node "$FU" --help 2>&1)"
  grep -qF "follow-ups.mjs reopen" <<<"$help_out" \
    || log_fail "TEST-456: --help must document the reopen subcommand: $help_out"

  log_pass "follow-ups.mjs reopen appends a new open follow_up_status record (append-only), refuses on an unknown id / a missing --reason / an already-open id, the fold reads the item as open again, and --help documents it (TEST-456)"
}

# TEST-490 (Spec-AC-19, spec-mutation-gate-for-tests D12/implementation plan
# step 11) — the close-work-item.mjs pin re-cut for the mutation-gate close
# wiring. close_work_item_pin_assert over the LIVE tree returns OK for the
# edited file (the new itemized allowlist entry covers its current bytes);
# the allowlist's prose no longer claims the STATE reconcile runs strictly
# after the try or catch block (false on the D6.2 idempotency short-circuit,
# fu-closeworkitem-pin-tail-wording); and reverting the new allowlist entry
# reproduces the MISMATCH message naming the recomputed hash.
test_034_mutation_gate_pin_recut() {
  log_info "Test: close-work-item.mjs pin re-cut for the mutation-gate close wiring — live tree asserts OK, the tail-wording defect is gone, and dropping the new entry reproduces MISMATCH naming the recomputed hash (Spec-AC-19, TEST-490)..."

  # (1) The live, edited close-work-item.mjs must be on the allowlist.
  local result
  result="$(close_work_item_pin_assert "$PROJECT_ROOT")" \
    || log_fail "TEST-490: close_work_item_pin_assert must accept the live, edited close-work-item.mjs: $result"
  assert_payload_line_matches "$result" '^OK [0-9a-f]{64}$' \
    "TEST-490: close_work_item_pin_assert did not report OK <hash>: $result"

  # (2) No allowlist entry may claim the reconcile runs STRICTLY AFTER the
  # try or catch block -- that is false on the D6.2 idempotency short-circuit
  # path, which never enters the try/catch at all.
  if grep -qE 'strictly after the (existing )?try[/ ]?(or )?catch' "$SCRIPT_DIR/lib/close-work-item-pin.sh"; then
    log_fail "TEST-490: an allowlist entry still claims the STATE reconcile runs strictly after the try/catch block (false on the D6.2 short-circuit path)"
  fi

  # (3) Mutation proof, over a SCRATCH copy of the pin library (never the
  # live one this suite sources): reverting the allowlist entry covering the
  # CURRENT close-work-item.mjs bytes must turn the assert MISMATCH, naming
  # the recomputed (i.e. the same, still-live) hash.
  local scratch_pin; scratch_pin="$(mktemp "${TMPDIR:-/tmp}/aai-fu-t490-pin.XXXXXX")"
  cp "$SCRIPT_DIR/lib/close-work-item-pin.sh" "$scratch_pin"
  local real_hash; real_hash="$(close_work_item_pin_check "$PROJECT_ROOT")"; real_hash="${real_hash#OK }"
  node -e '
    const fs = require("fs");
    const [file, hash] = process.argv.slice(1);
    let src = fs.readFileSync(file, "utf8");
    const needle = "  \"" + hash + " ";
    const lineStart = src.indexOf(needle);
    if (lineStart === -1) {
      console.error("the current hash has no allowlist entry to remove");
      process.exit(1);
    }
    const lineEnd = src.indexOf("\n", lineStart) + 1;
    src = src.slice(0, lineStart) + src.slice(lineEnd);
    fs.writeFileSync(file, src);
  ' "$scratch_pin" "$real_hash" \
    || log_fail "TEST-490: could not remove the current allowlist entry from the scratch pin copy"

  local mutated_result
  mutated_result="$(
    unset -f close_work_item_pin_check close_work_item_pin_assert 2>/dev/null || true
    # shellcheck source=lib/close-work-item-pin.sh
    . "$scratch_pin"
    close_work_item_pin_check "$PROJECT_ROOT"
  )"
  assert_payload_contains "$mutated_result" "MISMATCH $real_hash" \
    "TEST-490: reverting the newest allowlist entry did not reproduce MISMATCH naming the recomputed hash ($real_hash): $mutated_result"
  rm -f "$scratch_pin"

  log_pass "close-work-item.mjs pin re-cut: live tree asserts OK, the tail-wording defect is corrected, and dropping the newest entry reproduces MISMATCH naming the recomputed hash (Spec-AC-19, TEST-490)"
}

# ==================== spec-close-ceremony-sweep TDD run 6 ====================
# TEST-544..549 (Spec-AC-17, Spec-AC-18): verify-closures reads claims
# honestly and refuses a blind run; an over-cap id is reported unfilable.

# ============================ TEST-544 (Spec-AC-17) ==========================
test_544_verify_closures_strict_value() {
  log_info "Test: verify-closures --strict=<value> is a usage error (exit 2), while the bare --strict flag still enables strict mode (Spec-AC-17, TEST-544)..."
  local led; led="$(mk_ledger t544)"
  local doc; doc="$(mk_doc t544-miss "## Registry items closed by this scope

- \`fu-t544-open-miss\` (P2) — never in the ledger.
")"

  run_fu verify-closures --path "$doc" --ledger "$led" --strict=true
  [[ "$EC" == 2 ]] || log_fail "TEST-544: --strict=true must be a usage error (exit 2), got $EC: out=$OUT err=$ERR"
  grep -qF "strict" <<<"$ERR" || log_fail "TEST-544: the usage error must name --strict: $ERR"

  run_fu verify-closures --path "$doc" --ledger "$led" --strict
  [[ "$EC" == 1 ]] || log_fail "TEST-544: the bare --strict flag must still enable strict mode (exit 1 on a MISS), got $EC: out=$OUT err=$ERR"

  log_pass "verify-closures refuses --strict=<value> as a usage error while the bare flag still works (Spec-AC-17, TEST-544)"
}

# ============================ TEST-545 (Spec-AC-17) ==========================
test_545_verify_closures_blind_corpus() {
  log_info "Test: a corpus run (no --path) whose cwd has no docs/specs or docs/issues exits 2 naming both resolved roots and the cwd, instead of a silent zero-claims exit 0 (Spec-AC-17, TEST-545)..."
  local led; led="$(mk_ledger t545)"
  local foreign="$TEST_DIR/t545-foreign-cwd"
  mkdir -p "$foreign"
  local o="$TEST_DIR/.stdout-545" e="$TEST_DIR/.stderr-545"
  local ec=0
  ( cd "$foreign" && node "$FU" verify-closures --ledger "$led" ) > "$o" 2> "$e" || ec=$?
  local err; err="$(cat "$e")"
  [[ "$ec" == 2 ]] || log_fail "TEST-545: a blind corpus run must exit 2, got $ec: $err"
  grep -qF "docs/specs" <<<"$err" || log_fail "TEST-545: the refusal must name the resolved docs/specs root: $err"
  grep -qF "docs/issues" <<<"$err" || log_fail "TEST-545: the refusal must name the resolved docs/issues root: $err"
  # Match the leaf directory name only, not the full path: macOS resolves
  # $TMPDIR through a /var -> /private/var symlink, so the shell's own
  # $foreign string and node's process.cwd() (which canonicalizes) can
  # legitimately print two different absolute spellings of the SAME
  # directory — the property under test is "names the cwd", not "matches
  # this shell's unresolved path string".
  grep -qF "t545-foreign-cwd" <<<"$err" || log_fail "TEST-545: the refusal must name the cwd: $err"

  log_pass "verify-closures refuses a blind corpus run naming both resolved roots and the cwd (Spec-AC-17, TEST-545)"
}

# ============================ TEST-546 (Spec-AC-17) ==========================
test_546_claim_before_first_label() {
  log_info "Test: a fu- id named in prose BEFORE the first CLOSED FULLY label is scanned as a claim, and the same prefix opening with the none sentinel is not (Spec-AC-17, TEST-546)..."
  local led; led="$(mk_ledger t546)"

  local d1; d1="$(mk_doc t546-prefix-claim "## Registry items closed by this scope

Also worth naming directly: \`fu-546-prefix-claim\` is discussed below.

CLOSED FULLY:

- \`fu-546-labelled-claim\` (P2) — closed.
")"
  run_fu verify-closures --path "$d1" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-546(a): must exit 0, got $EC: $ERR"
  local c1; c1="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).sort().join(","))' <<<"$OUT")"
  [[ "$c1" == "fu-546-labelled-claim,fu-546-prefix-claim" ]] \
    || log_fail "TEST-546(a): expected both the prefix id and the labelled id, got [$c1]"

  local d2; d2="$(mk_doc t546-prefix-none "## Registry items closed by this scope

none of the following are claimed here: \`fu-546-prefix-neighbor\`.

CLOSED FULLY:

- \`fu-546-labelled-claim-b\` (P2) — closed.
")"
  run_fu verify-closures --path "$d2" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-546(b): must exit 0, got $EC: $ERR"
  local c2; c2="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).sort().join(","))' <<<"$OUT")"
  [[ "$c2" == "fu-546-labelled-claim-b" ]] \
    || log_fail "TEST-546(b): a none-opening prefix must not be scanned, got [$c2]"

  log_pass "a claim mentioned before the first CLOSED label is scanned, unless the prefix opens with the none sentinel (Spec-AC-17, TEST-546)"
}

# ============================ TEST-547 (Spec-AC-17) ==========================
test_547_bulleted_claims_after_blank_line() {
  log_info "Test: a 'Registry items closed by this scope:' label followed by a blank line and a bulleted claim list yields every id in the list, and an unrelated paragraph after the list is not claimed (Spec-AC-17, TEST-547)..."
  local led; led="$(mk_ledger t547)"

  local d1; d1="$(mk_doc t547-list "## Notes

Registry items closed by this scope:

- \`fu-547-list-one\`
- \`fu-547-list-two\`

An unrelated paragraph that happens to mention \`fu-547-unrelated\` in passing.
")"
  run_fu verify-closures --path "$d1" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-547: must exit 0, got $EC: $ERR"
  local c1; c1="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).sort().join(","))' <<<"$OUT")"
  [[ "$c1" == "fu-547-list-one,fu-547-list-two" ]] \
    || log_fail "TEST-547: expected exactly the two listed ids, not the unrelated paragraph's id: [$c1]"

  log_pass "a blank-line-separated bulleted claim list is read in full, and the following unrelated paragraph is excluded (Spec-AC-17, TEST-547)"
}

# ============================ TEST-548 (Spec-AC-17) ==========================
test_548_not_closed_disclosure_is_not_a_claim() {
  log_info "Test: an inline paragraph that closes two ids and states in the same sentence that a third stays NOT CLOSED yields two claims, not three (Spec-AC-17, TEST-548)..."
  local led; led="$(mk_ledger t548)"

  local d1; d1="$(mk_doc t548-inline "## Notes
Registry items closed by this scope: \`fu-548-a\` and \`fu-548-b\` are closed; \`fu-548-c\` stays NOT CLOSED in this paragraph.
")"
  run_fu verify-closures --path "$d1" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-548: must exit 0, got $EC: $ERR"
  local c1; c1="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).sort().join(","))' <<<"$OUT")"
  [[ "$c1" == "fu-548-a,fu-548-b" ]] \
    || log_fail "TEST-548: expected exactly the two closed ids, not the NOT CLOSED disclosure: [$c1]"

  log_pass "an inline NOT CLOSED disclosure in the same sentence is never turned into a claim (Spec-AC-17, TEST-548)"
}

# ============================ TEST-549 (Spec-AC-18) ==========================
test_549_over_cap_id_is_unfilable() {
  log_info "Test: a report naming a 52-char fu- id is reported unfilable with the length and the cap, while a filable-but-absent id still reads absent (Spec-AC-18, TEST-549)..."
  local led; led="$(mk_ledger t549)"
  local overcap="fu-this-id-is-deliberately-longer-than-the-forty-char-cap"
  local overcap_len=${#overcap}
  [[ "$overcap_len" -gt 40 ]] || log_fail "TEST-549: fixture id must itself exceed 40 chars, got $overcap_len"

  local doc; doc="$(mk_doc t549 "## Registry items closed by this scope

- \`$overcap\` (P2) — an id longer than the registry allows.
- \`fu-549-filable-but-absent\` (P2) — never in the ledger.
")"
  run_fu verify-closures --path "$doc" --ledger "$led"
  [[ "$EC" == 0 ]] || log_fail "TEST-549: report-only run must exit 0, got $EC: $ERR"
  grep -qF "unfilable" <<<"$OUT" || log_fail "TEST-549: the report must name the id unfilable: $OUT"
  grep -qF "$overcap_len" <<<"$OUT" || log_fail "TEST-549: the report must name the id's own length ($overcap_len): $OUT"
  grep -qF "40" <<<"$OUT" || log_fail "TEST-549: the report must name the registry's cap (40): $OUT"
  grep -qF "fu-549-filable-but-absent" <<<"$OUT" || log_fail "TEST-549: the filable-but-absent id must still be reported: $OUT"
  grep -qF "absent" <<<"$OUT" || log_fail "TEST-549: the filable-but-absent id must still read absent: $OUT"
  # The over-cap id itself must NOT read plain "absent" — it is unfilable,
  # a distinct class named directly on its own report line.
  local overcap_line
  overcap_line="$(grep -F "$overcap" <<<"$OUT")"
  grep -qF "unfilable" <<<"$overcap_line" || log_fail "TEST-549: the over-cap id's own line must say unfilable, not just absent: $overcap_line"

  log_pass "an over-cap id is reported unfilable naming both numbers, distinct from an absent id (Spec-AC-18, TEST-549)"
}

# ============================ TEST-578 (Spec-AC-17) ==========================
# spec-close-ceremony-sweep Amendment 14: a fu- id mentioned in the TRAILING
# PROSE of an unrelated bullet (inside spec-close-ceremony-sweep's own
# "CLOSED WITHOUT CODE" bullet for fu-factory-report-stale-draft-path, which
# honestly notes that fu-amend-friction-upsert-channel-ba7701 is "still
# open") was read as a claim by the old extractIds(seg.text)-over-the-whole-
# segment scan — an honest disclosure manufactured a false MISS. Measured
# 2026-09-18 against the live corpus that a naive "only the very first id in
# the bullet, no exceptions" fix would ALSO silently drop 48 real claims from
# docs/specs/SPEC-0179-spec-test-framework-sweep.md's own established
# "- Spec-AC-NN: fu-id" bullet shape, so this row also pins that shape still
# reads as a claim.
test_578_claim_is_the_bullet_head_not_a_mention() {
  log_info "Test: a claim is the id that OPENS a bullet -- the leading id (optionally after one 'Label:' token), or a comma-separated run of ids at the head -- never an id mentioned later in that bullet's own prose (Spec-AC-17, TEST-578)..."
  local led; led="$(mk_ledger t578)"

  local doc; doc="$(mk_doc t578-mention-in-prose "## Registry items closed by this scope

CLOSED FULLY:

- \`fu-578-bullet-head\` (P2) — fixes the thing, and note that \`fu-578-mentioned-later\` is a DIFFERENT item still open elsewhere in this prose.
- Spec-AC-09: fu-578-labelled-head
- \`fu-578-run-a\`, \`fu-578-run-b\` — closed together in one bullet.
")"
  run_fu verify-closures --path "$doc" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-578: must exit 0, got $EC: $ERR"
  local ids
  ids="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).claims.map(c=>c.id).sort().join(","))' <<<"$OUT")"
  [[ "$ids" == "fu-578-bullet-head,fu-578-labelled-head,fu-578-run-a,fu-578-run-b" ]] \
    || log_fail "TEST-578: expected only the bullet-opening ids (never the later mention), got [$ids]"

  log_pass "a claim is the id (or comma-run of ids) that opens a bullet, optionally after one 'Label:' token; a later mention in that bullet's own prose is never a claim (Spec-AC-17, TEST-578)"
}

# ============================ TEST-579 (Spec-AC-17) ==========================
# spec-close-ceremony-sweep Amendment 14: verify-closures called every claim
# satisfied only by status `done`, so fu-stale-check-events-false-ac-status
# -- claimed under this ride's own "DROPPED, with the measured reason:"
# label, and genuinely dropped in the ledger with a measured reason -- read
# MISS status=dropped. splitByLabels (D9) is the one label authority; this
# row keys the required status off it, per label, rather than inventing a
# second one.
test_579_dropped_label_requires_dropped_status() {
  log_info "Test: a claim under a DROPPED label is satisfied by status dropped, one under CLOSED FULLY only by done; a mismatch either way is a MISS naming which way round it is (Spec-AC-17, TEST-579)..."
  local led; led="$(mk_ledger t579)"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-579-dropped-ok","ref_id":"CHANGE-0100","severity":"P2","finding":"x","decision":"y","source":"s"}' >> "$led"
  printf '%s\n' '{"v":1,"ts":"2026-01-02T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-579-dropped-ok","status":"dropped","resolved_by":"t579","source":"s"}' >> "$led"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-579-done-under-dropped","ref_id":"CHANGE-0100","severity":"P2","finding":"x","decision":"y","source":"s"}' >> "$led"
  printf '%s\n' '{"v":1,"ts":"2026-01-02T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-579-done-under-dropped","status":"done","resolved_by":"t579","source":"s"}' >> "$led"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00Z","actor":"a","type":"follow_up","id":"fu-579-dropped-under-closed","ref_id":"CHANGE-0100","severity":"P2","finding":"x","decision":"y","source":"s"}' >> "$led"
  printf '%s\n' '{"v":1,"ts":"2026-01-02T00:00:00Z","actor":"a","type":"follow_up_status","id":"fu-579-dropped-under-closed","status":"dropped","resolved_by":"t579","source":"s"}' >> "$led"

  local doc; doc="$(mk_doc t579 "## Registry items closed by this scope

CLOSED FULLY:

- \`fu-579-dropped-under-closed\` (P2) — claimed closed, but the ledger only shows dropped.

DROPPED, with the measured reason:

- \`fu-579-dropped-ok\` (P2) — genuinely dropped, matches the ledger.
- \`fu-579-done-under-dropped\` (P2) — claimed dropped, but the ledger shows done.
")"
  run_fu verify-closures --path "$doc" --ledger "$led" --json
  [[ "$EC" == 0 ]] || log_fail "TEST-579: must exit 0, got $EC: $ERR"
  local tally
  tally="$(node -e '
    const j=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const byId = Object.fromEntries(j.claims.map(c=>[c.id,c]));
    const ok = byId["fu-579-dropped-ok"];
    if (!ok || ok.verdict !== "OK") { console.log("OK-CLAIM:"+JSON.stringify(ok)); process.exit(0); }
    const m1 = byId["fu-579-dropped-under-closed"];
    if (!m1 || m1.verdict !== "MISS" || m1.status !== "dropped") { console.log("M1:"+JSON.stringify(m1)); process.exit(0); }
    const m2 = byId["fu-579-done-under-dropped"];
    if (!m2 || m2.verdict !== "MISS" || !/^done/.test(m2.status) || !/dropped/.test(m2.status)) { console.log("M2:"+JSON.stringify(m2)); process.exit(0); }
    console.log("OK");
  ' <<<"$OUT")"
  [[ "$tally" == "OK" ]] \
    || log_fail "TEST-579: expected dropped-satisfies-DROPPED (OK), CLOSED-claimed-but-dropped (MISS status=dropped), DROPPED-claimed-but-done (MISS naming both directions): $tally ($OUT)"

  log_pass "a DROPPED-labelled claim is satisfied by status dropped, a CLOSED one only by done, and a mismatch either way is a MISS naming which way round it is (Spec-AC-17, TEST-579)"
}

test_2938_wcr_reread_followups_closed() {
  log_info "Test: the four watch-ci-reread-refresh-and-p3-cleanup follow-ups fold to done through the real reader (TEST-2938)..."
  local led id
  led="$PROJECT_ROOT/docs/ai/decisions.jsonl"
  [[ -f "$led" ]] || log_fail "TEST-2938: the live ledger $led is missing"
  run_fu list --ledger "$led" --status all --json
  [[ "$EC" == 0 ]] || log_fail "TEST-2938: follow-ups list failed (exit $EC): $ERR"
  for id in fu-current-head-ci-reread-stale-cache fu-skill-pr-3b-shipped-docs-wording fu-amend-wcr-file-list-correction fu-docs-split-a1n-attribution; do
    printf '%s' "$OUT" | node -e '
      let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{
        const j=JSON.parse(s);const it=(j.items||[]).find(x=>x.id===process.argv[1]);
        process.exit(it&&it.status==="done"&&it.resolved_by==="watch-ci-reread-refresh-and-p3-cleanup"?0:1)})' "$id" \
      || log_fail "TEST-2938: $id must fold to done with resolved_by watch-ci-reread-refresh-and-p3-cleanup"
  done
  log_pass "TEST-2938 all four follow-ups are done with resolved_by watch-ci-reread-refresh-and-p3-cleanup"
}

# TEST-5483 (spec-detached-sweep-test-runs Spec-AC-05): TEST-443 reads the
# registry ONCE. It used to spawn `list --status all --json` per frozen id (78
# times) with stderr discarded and the exit status unread; under sweep load one
# of those calls printed nothing and the suite died on a JSON SyntaxError with
# its cause thrown away. A node wrapper in front of the real CLI counts every
# `list` call while the real TEST-443 runs.
test_5483_test443_reads_the_registry_once() {
  log_info "Test: TEST-443 reads the registry through follow-ups.mjs list exactly once (TEST-5483)..."
  local wrapper="$TEST_DIR/t5483-counting-fu.mjs" count="$TEST_DIR/t5483-list-calls" out rc=0 n
  : > "$count"
  cat > "$wrapper" <<'EOF'
import fs from 'node:fs';
import { spawnSync } from 'node:child_process';
if (process.argv[2] === 'list') fs.appendFileSync(process.env.T5483_COUNT, 'list\n');
const r = spawnSync(process.execPath, [process.env.T5483_REAL, ...process.argv.slice(2)], { stdio: 'inherit' });
process.exitCode = r.status === null ? 1 : r.status;
EOF
  out="$( (export T5483_COUNT="$count" T5483_REAL="$FU"; FU="$wrapper"; test_032_spec_test_framework_sweep_closure_is_real) 2>&1 )" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-5483: TEST-443 through the counting wrapper failed (exit $rc): $out"
  n="$(wc -l < "$count" | tr -d ' ')"
  [[ "$n" == 1 ]] || log_fail "TEST-5483: TEST-443 called follow-ups.mjs list $n times, want exactly 1"
  log_pass "TEST-5483: TEST-443 passes on the real ledger with exactly one follow-ups.mjs list call"
}

# TEST-5484 (spec-detached-sweep-test-runs Spec-AC-06): a failed registry read
# is NAMED (exit status or byte count, plus the captured stderr), never a JSON
# SyntaxError, and never retried.
test_5484_failed_registry_read_is_named() {
  log_info "Test: fu_read_registry_json names a non-zero exit and an unparseable exit-0 output instead of a JSON SyntaxError (TEST-5484)..."
  declare -F fu_read_registry_json >/dev/null || log_fail "TEST-5484: fu_read_registry_json is not defined"
  local exit2="$TEST_DIR/t5484-exit2.mjs" empty="$TEST_DIR/t5484-empty.mjs" calls="$TEST_DIR/t5484-calls" rc
  printf '%s\n' "import fs from 'node:fs'; fs.appendFileSync(process.env.T5484_CALLS, 'x\\n'); process.stderr.write('boom\\n'); process.exitCode = 2;" > "$exit2"
  printf '%s\n' "process.exitCode = 0;" > "$empty"
  : > "$calls"
  export T5484_CALLS="$calls"
  rc=0; FU="$exit2" fu_read_registry_json || rc=$?
  [[ "$rc" == 1 ]] || log_fail "TEST-5484: an exit-2 read must return 1, got $rc"
  assert_payload_contains "$FU_READ_ERR" 'exited 2' "TEST-5484: the message must name the exit status: $FU_READ_ERR"
  assert_payload_contains "$FU_READ_ERR" 'boom' "TEST-5484: the message must carry the captured stderr: $FU_READ_ERR"
  [[ "$FU_READ_ERR" != *SyntaxError* ]] || log_fail "TEST-5484: the message must not be a JSON SyntaxError: $FU_READ_ERR"
  [[ "$(wc -l < "$calls" | tr -d ' ')" == 1 ]] || log_fail "TEST-5484: a failed read must not be retried ($(wc -l < "$calls" | tr -d ' ') calls)"
  rc=0; FU="$empty" fu_read_registry_json || rc=$?
  [[ "$rc" == 1 ]] || log_fail "TEST-5484: an empty exit-0 read must return 1, got $rc"
  assert_payload_contains "$FU_READ_ERR" '0 bytes' "TEST-5484: the message must name the byte count: $FU_READ_ERR"
  [[ "$FU_READ_ERR" != *SyntaxError* ]] || log_fail "TEST-5484: the message must not be a JSON SyntaxError: $FU_READ_ERR"
  log_pass "TEST-5484: a failed registry read names its exit status or byte count and its stderr, once, with no SyntaxError"
}

# TEST-3378 (spec-five-old-follow-ups Spec-AC-01): a payload above the argument
# limit of every system (Linux: 128 KiB for one argument, macOS: 1 MiB for all)
# still gets the right answer, and no test hands a JSON payload over as argv.
test_3378_payload_size_has_no_limit() {
  log_info "Test: the closure checks read a 1.5 MB payload, and no JSON payload of this suite is an argument (TEST-3378)..."
  local big got rc=0 left
  big="$(node -e '
    const claims = Array.from({ length: 12000 }, (_, i) => ({ id: "fu-ok-" + i, verdict: "OK", pad: "x".repeat(90) }));
    claims.push({ id: "fu-big-miss", verdict: "MISS" });
    console.log(JSON.stringify({ docs_scanned: 500, counts: { claims: claims.length }, claims }));
  ')"
  [[ "${#big}" -gt 1500000 ]] || log_fail "TEST-3378: precondition: the payload has only ${#big} bytes"
  got="$(miss_ids_json "$big" 2>&1)" || rc=$?
  [[ "$rc" == 0 && "$got" == "fu-big-miss" ]] || log_fail "TEST-3378: the miss check must read the payload (exit $rc): ${got:0:200}"
  rc=0
  got="$(corpus_floor_check "$big" 2>&1)" || rc=$?
  [[ "$rc" == 0 && "$got" == "OK" ]] || log_fail "TEST-3378: the floor check must read the payload (exit $rc): ${got:0:200}"
  left="$(grep -nE 'JSON\.parse\(process\.argv' "$SCRIPT_DIR/test-aai-follow-ups.sh" || true)"
  [[ -z "$left" ]] || log_fail "TEST-3378: a JSON payload is still an argument: $left"
  log_pass "TEST-3378: the closure checks have no payload limit, and no payload is an argument"
}
# TEST-3387 (spec-five-old-follow-ups Spec-AC-10): the closures and signatures
# the owner chose on 2026-12-30. Reads the records themselves, which are never
# edited, so an item that is reopened later does not turn this red.
test_3387_owner_choices_are_recorded() {
  log_info "Test: the ten old items are closed with their reason, and PR #828 has its three signatures (TEST-3387)..."
  node - "$PROJECT_ROOT/docs/ai/decisions.jsonl" <<'JS' || log_fail "TEST-3387: the ledger does not hold what the owner chose"
const fs = require('fs');
const rows = fs.readFileSync(process.argv[2], 'utf8').split('\n').filter(Boolean).flatMap((l) => { try { return [JSON.parse(l)]; } catch { return []; } });
const bad = [];
const want = {
  done: ['fu-empty-sweep-unrecordable', 'fu-ceremony-postpush-ac-circular', 'fu-codex-thread-id-unverified'],
  dropped: ['fu-sweep-check-not-a-required-check', 'fu-sweep-denial-did-not-stop-merge', 'fu-comment-fail-no-retry-exit0', 'fu-sync-seed-cache-no-ci-gain',
    'fu-claims-report-drops-root-annotation', 'fu-backlog-is-not-queryable', 'fu-sweep-queue-child-sigkilled'],
};
for (const [status, ids] of Object.entries(want)) for (const id of ids) {
  const r = rows.find((x) => x.type === 'follow_up_status' && x.id === id && String(x.source).startsWith('triage 2026-12-30'));
  if (!r) bad.push(`${id}: no closure with the reason of the triage`);
  else if (r.status !== status) bad.push(`${id}: want ${status}, got ${r.status}`);
}
const signed = rows.filter((x) => x.type === 'spec_amendment_classification' && x.owner_signoff === true && String(x.source).startsWith('owner answer "Podepsat a mergnout" to the menu for PR #828'))
  .map((x) => `${x.classifies_ts} ${x.classifies_ref}`).sort().join('\n');
const three = ['2026-12-30T09:10:24Z spec-layer-profiles', '2026-12-30T09:10:38Z spec-sync-on-node', '2026-12-30T09:10:53Z spec-provider-adapter-surfaces-closing-slice'].join('\n');
if (signed !== three) bad.push(`signatures of PR #828: want exactly\n${three}\ngot\n${signed}`);
if (bad.length) { console.error(bad.join('\n')); process.exit(1); }
JS
  log_pass "TEST-3387: ten closures with their reason and exactly three signatures for PR #828"
}


main() {
  echo "Testing $TEST_NAME (SPEC spec-followup-registry TEST-001..005, 008, 009; role-verification-guards TEST-010/Spec-AC-09 N1)"
  echo "  + followups-cli-hardening TEST-011..015,017"
  echo "  + cli-output-survives-a-pipe TEST-018..022"
  echo "  + registry-attribution-correction TEST-023"
  echo "  + shared-worktree-moves-another-agents-head TEST-006 (test_035)"
  echo "  + spec-adhoc-probes-unisolated-report-only verify-closures TEST-006..013"
  check_deps
  setup_fixture
  test_001_schema_and_id_discipline
  test_002_query_path
  test_003_degrade_notes_and_zero_network
  test_004_backfill_accounting
  test_005_history_integrity
  test_008_close_path
  test_009_consumer_seam
  test_010_pin_ok_assertion_catches_gutted_check
  test_011_flag_values_with_leading_dashes
  test_012_unreadable_ledger_refused
  test_013_absent_ledger_contract_unchanged
  test_014_malformed_id_named_and_counted
  test_015_exclusion_note_states_understatement
  test_017_grammar_and_product_doc_pins
  test_018_json_survives_a_pipe
  test_019_pipe_bytes_equal_file_bytes
  test_020_exit_codes_survive_the_flush
  test_021_early_close_is_not_a_failure
  test_022_output_format_is_pinned
  test_023_correct_flag
  test_035_correct_decision
  test_024_verify_closures_reads_both_claim_shapes
  test_025_four_parse_branches_exact_sets
  test_9710_none_before_a_list_claims_nothing
  test_026_miss_and_attribution_tiers
  test_027_exit_code_contract
  test_028_corpus_walk_unions_both_roots
  test_029_real_corpus_ratchet_is_a_subset
  test_030_suite_map_glob_and_seam3_regression
  test_031_both_registry_items_closed_for_real
  test_032_spec_test_framework_sweep_closure_is_real
  test_5483_test443_reads_the_registry_once
  test_5484_failed_registry_read_is_named
  test_033_reopen_appends_open_status
  test_034_mutation_gate_pin_recut
  test_544_verify_closures_strict_value
  test_545_verify_closures_blind_corpus
  test_546_claim_before_first_label
  test_547_bulleted_claims_after_blank_line
  test_548_not_closed_disclosure_is_not_a_claim
  test_549_over_cap_id_is_unfilable
  test_578_claim_is_the_bullet_head_not_a_mention
  test_579_dropped_label_requires_dropped_status
  test_2938_wcr_reread_followups_closed
  test_3378_payload_size_has_no_limit
  test_3387_owner_choices_are_recorded
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then check_deps; setup_fixture; "$1"; else main; fi
fi
