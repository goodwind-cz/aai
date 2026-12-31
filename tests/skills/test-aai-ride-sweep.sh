#!/usr/bin/env bash
#
# Test: a ride's cleanup removes exactly the Docker objects labelled for that
# ride and nothing else (docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md,
# TEST-4701 to TEST-4719; the wrapper, temp-root, merge-engine and prompt cases
# are added by the later batches of the same scope).
#
# SAFETY RULE OF THIS FILE. No case here ever invokes a real container CLI.
# Every sweep runs against STUB_CLI, a shell script written into this suite's
# own scratch directory that keeps its "objects" as files, records every call
# and carries the sentinel line the sweep requires inside a test. The recorder
# CLI used by the refusal cases has no sentinel and only logs. Before the
# first case the suite exports DOCKER_HOST, CONTAINER_HOST, CONTAINERD_ADDRESS
# and DOCKER_CONTEXT so that nothing could reach a daemon, and puts a recorder
# named docker first on PATH. Background: on 2026-11-19 a mutation of an
# earlier cleanup, run without a label filter against the owner's real daemon,
# removed every container and volume on it.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -uo pipefail

TEST_NAME="aai-ride-sweep"
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
SCRIPT_DIR="$PWD"
cd "$SCRIPT_DIR/../.." || exit 1
PROJECT_ROOT="$PWD"

SWEEP="$PROJECT_ROOT/.aai/scripts/ride-sweep.mjs"
STEP_LIB="$PROJECT_ROOT/.aai/scripts/lib/ride-sweep-step.mjs"
THIS_SUITE="$PROJECT_ROOT/tests/skills/test-aai-ride-sweep.sh"

# --- isolation, before any case ------------------------------------------------
NO_DOCKER='unix:///nonexistent/aai-test-no-docker.sock'
NO_CONTAINERD='/nonexistent/aai-test-no-containerd.sock'
export DOCKER_HOST="$NO_DOCKER" CONTAINER_HOST="$NO_DOCKER" CONTAINERD_ADDRESS="$NO_CONTAINERD" DOCKER_CONTEXT=default
export AAI_RESIDUE_IN_TEST=1
export AAI_FRICTION_CAPTURE=0

RID='aai-1795089600-4242-0123abcd'
OTHER_RID='aai-1795089600-4242-ffffffff'
START=1795089600
AT_START='2026-11-19T12:00:00Z'
AFTER='2026-11-19T12:30:00.5Z'
BEFORE='2026-11-01T00:00:00Z'
R='ride-demo-one'

FAILED=0
log_pass() { echo "PASS $*"; }
log_fail() { echo "FAIL $*" >&2; FAILED=1; }
log_skip() { echo "SKIP $*"; exit 42; }

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/aai-ride-sweep.XXXXXX")" || { echo "FAIL $TEST_NAME: no scratch directory" >&2; exit 1; }
cd "$SCRATCH" || { echo "FAIL $TEST_NAME: scratch directory unreadable" >&2; exit 1; }
SCRATCH="$(pwd -P)"
cd "$PROJECT_ROOT" || exit 1
case "$SCRATCH" in
  /*/aai-ride-sweep.*) : ;;
  *) echo "FAIL $TEST_NAME: unsafe scratch directory '$SCRATCH'" >&2; exit 1 ;;
esac
cleanup() { chmod -R u+w "${SCRATCH:?}" 2>/dev/null || true; rm -rf "${SCRATCH:?}"; }
trap cleanup EXIT

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v awk >/dev/null 2>&1 || log_skip "awk not found"
}

# --- the stub CLI ---------------------------------------------------------------
# Objects live at $AAI_STUB_DIR/obj/<kind>/<id>, one file each, with lines
#   label.<key>=<value>   (any number)
#   created=<RFC 3339 time>   size=<bytes>
#   inspect=fail   rm=fail   state=running   state=garbled
#   state=races   (inspects as not running, then starts: plain rm refuses it, rm -f removes it)
# Flags in $AAI_STUB_DIR: `lie` (listings ignore their filter), `down`.
# Every call is appended to $AAI_STUB_DIR/calls.log, arguments joined by spaces.
STUB_CLI="$SCRATCH/bin/stub-docker"
REC_CLI="$SCRATCH/bin/recorder-docker"
mkdir -p "$SCRATCH/bin"
cat > "$STUB_CLI" <<'STUB'
#!/bin/sh
# AAI-RESIDUE-STUB-SENTINEL-v1
# Stub container CLI of tests/skills/test-aai-ride-sweep.sh. It never talks to
# a daemon: objects are files under $AAI_STUB_DIR/obj.
S="${AAI_STUB_DIR:?AAI_STUB_DIR unset}"
printf '%s\n' "$*" >> "$S/calls.log"
if [ -f "$S/down" ]; then
  echo "Cannot connect to the Docker daemon. Is the docker daemon running?" >&2
  exit 1
fi
filter=''
prev=''
last=''
for a in "$@"; do
  case "$prev" in
    --filter) filter="$a" ;;
  esac
  prev="$a"
  last="$a"
done
list() {
  for f in "$S/obj/$1"/*; do
    [ -f "$f" ] || continue
    if [ -n "$filter" ] && [ ! -f "$S/lie" ]; then
      want="${filter#label=}"
      grep -qxF -- "label.$want" "$f" || continue
    fi
    printf '%s\n' "${f##*/}"
  done
}
inspect() {
  f="$S/obj/$1/$2"
  [ -f "$f" ] || { echo "Error: No such object: $2" >&2; exit 1; }
  grep -qxF 'inspect=fail' "$f" && { echo "Error response from daemon: inspect failed" >&2; exit 1; }
  labels=$(awk '/^label\./ { k = substr($0, 7, index($0, "=") - 7); v = substr($0, index($0, "=") + 1); s = s (n++ ? "," : "") "\"" k "\":\"" v "\"" } END { if (n) printf "{%s}", s; else printf "null" }' "$f")
  c=$(sed -n 's/^created=//p' "$f")
  z=$(sed -n 's/^size=//p' "$f")
  if [ "$1" = container ]; then
    z=false
    grep -qxF 'state=running' "$f" && z=true
    grep -qxF 'state=garbled' "$f" && z=maybe
  fi
  printf '%s\t%s\t%s\n' "$labels" "$c" "$z"
}
remove() {
  f="$S/obj/$1/$2"
  [ -f "$f" ] || { echo "Error: No such object: $2" >&2; exit 1; }
  grep -qxF 'rm=fail' "$f" && { echo "Error response from daemon: removal failed" >&2; exit 1; }
  rm -f -- "$f"
}
if [ -f "$S/listfail" ]; then
  case "$1 ${2:-}" in
    "ps -a"|"network ls"|"volume ls"|"image ls") echo "Cannot connect to the Docker daemon" >&2; exit 1 ;;
  esac
fi
case "$1 ${2:-}" in
  "ps -a") list container ;;
  "network ls") list network ;;
  "volume ls") list volume ;;
  "image ls") list image ;;
  "container inspect") inspect container "$last" ;;
  "network inspect") inspect network "$last" ;;
  "volume inspect") inspect volume "$last" ;;
  "image inspect") inspect image "$last" ;;
  "rm -f") remove container "$last" ;;
  "rm "*)
    # like the daemon: plain rm refuses a running container
    if grep -qxE 'state=(running|races)' "$S/obj/container/$last" 2>/dev/null; then echo "Error response from daemon: cannot remove container: container is running" >&2; exit 1; fi
    remove container "$last" ;;
  "network rm") remove network "$last" ;;
  "volume rm") remove volume "$last" ;;
  "image rm") remove image "$last" ;;
  *) echo "stub-docker: unsupported call: $*" >&2; exit 64 ;;
esac
STUB
cat > "$REC_CLI" <<'REC'
#!/bin/sh
# A recording CLI that is NOT the AAI test stub: no sentinel line.
printf '%s\n' "$*" >> "${REC_LOG:?REC_LOG unset}"
exit 0
REC
chmod +x "$STUB_CLI" "$REC_CLI"
# A bare docker, podman or nerdctl resolves to a recorder (no sentinel), first
# on PATH, so an unset AAI_RESIDUE_DOCKER can never reach a real CLI either.
cp "$REC_CLI" "$SCRATCH/bin/docker"
cp "$REC_CLI" "$SCRATCH/bin/podman"
cp "$REC_CLI" "$SCRATCH/bin/nerdctl"
chmod +x "$SCRATCH/bin/docker" "$SCRATCH/bin/podman" "$SCRATCH/bin/nerdctl"
export PATH="$SCRATCH/bin:$PATH"
export REC_LOG="$SCRATCH/rec-default.log"
: > "$REC_LOG"
export AAI_RESIDUE_DOCKER="$REC_CLI"

SEQ=0
STUBDIR=''
SB=''
CLI="$STUB_CLI"
TESTCTX=1
SWEEP_BIN="$SWEEP"
OUT=''
ERR=''
RC=0

# new_stub -> sets STUBDIR to a fresh empty stub state, SB to a fresh sandbox.
new_stub() {
  SEQ=$((SEQ + 1))
  STUBDIR="$SCRATCH/stub-$SEQ"
  SB="$SCRATCH/sandbox-$SEQ"
  mkdir -p "$STUBDIR/obj/container" "$STUBDIR/obj/volume" "$STUBDIR/obj/network" "$STUBDIR/obj/image" "$SB"
  : > "$STUBDIR/calls.log"
}
hexid() { printf '%064x' "$1"; }
# stub_add <kind> <id> [line...]
stub_add() {
  local kind="$1" id="$2"
  shift 2
  : > "$STUBDIR/obj/$kind/$id"
  local l
  for l in "$@"; do printf '%s\n' "$l" >> "$STUBDIR/obj/$kind/$id"; done
}
has_obj() { [[ -f "$STUBDIR/obj/$1/$2" ]]; }
# ledger_add <ride> <run id> <start>
ledger_add() {
  mkdir -p "$SB/aai-ride"
  printf '{"ride":"%s","run":"%s","start":%s,"owner":null,"root":null,"at":"2026-11-19T12:00:00Z"}\n' "$1" "$2" "$3" >> "$SB/aai-ride/runs.jsonl"
}
# run_sweep <args...>: sets OUT, ERR, RC. CLI "UNSET" leaves AAI_RESIDUE_DOCKER unset.
# SBSET=0 runs without AAI_RESIDUE_SANDBOX; EXTRA_PATH is put first on PATH.
SBSET=1
EXTRA_PATH=''
run_sweep() {
  local ea=("AAI_RESIDUE_IN_TEST=$TESTCTX" "AAI_STUB_DIR=$STUBDIR" "REC_LOG=$REC_LOG")
  local ua=(-u AAI_RESIDUE_SANDBOX_NEVER_SET)
  if [[ $SBSET -eq 1 ]]; then ea+=("AAI_RESIDUE_SANDBOX=$SB"); else ua=(-u AAI_RESIDUE_SANDBOX); fi
  [[ -z "$EXTRA_PATH" ]] || ea+=("PATH=$EXTRA_PATH:$PATH")
  RC=0
  if [[ "$CLI" == "UNSET" ]]; then
    env -u AAI_RESIDUE_DOCKER "${ua[@]}" "${ea[@]}" node "$SWEEP_BIN" "$@" >"$SCRATCH/out.txt" 2>"$SCRATCH/err.txt" || RC=$?
  else
    env "${ua[@]}" "${ea[@]}" "AAI_RESIDUE_DOCKER=$CLI" node "$SWEEP_BIN" "$@" >"$SCRATCH/out.txt" 2>"$SCRATCH/err.txt" || RC=$?
  fi
  OUT="$(cat "$SCRATCH/out.txt")"
  ERR="$(cat "$SCRATCH/err.txt")"
}
count_lines() { # <pattern> <text>
  local n
  n=$(printf '%s\n' "$2" | grep -c -E -- "$1" || true)
  printf '%s' "${n:-0}"
}
calls() { cat "$STUBDIR/calls.log"; }
# every listing call carries a --filter label= argument
listings_filtered() {
  local total bad
  total=$(grep -c -E '^(ps -a|network ls|volume ls|image ls) ' "$STUBDIR/calls.log" || true)
  bad=$(grep -E '^(ps -a|network ls|volume ls|image ls) ' "$STUBDIR/calls.log" | grep -c -v -E -- "--filter label=(aai\.ride=$R|aai\.test\.run=$RID)\$" || true)
  [[ "${total:-0}" -gt 0 && "${bad:-0}" -eq 0 ]]
}
mutating_calls() { grep -E '(^| )rm( |$)' "$STUBDIR/calls.log" || true; }

# --- TEST-4701 ------------------------------------------------------------------
test_4701_lie_mode_removes_exactly_owned() {
  local name="TEST-4701 lie-mode stub removes exactly the four owned objects"
  new_stub
  touch "$STUBDIR/lie"
  ledger_add "$R" "$RID" "$START"
  ledger_add "ride-other" "$OTHER_RID" "$START"
  printf 'this line is not json\n' >> "$SB/aai-ride/runs.jsonl"
  local c1 n1 i1 c2 i2 c3 n2 i3 i4 c4
  c1=$(hexid 1); n1=$(hexid 2); i1="sha256:$(hexid 3)"; c2=$(hexid 4); i2="sha256:$(hexid 5)"
  c3=$(hexid 6); n2=$(hexid 7); i3="sha256:$(hexid 8)"; i4="sha256:$(hexid 9)"; c4=$(hexid 10)
  stub_add container "$c1" "label.aai.ride=$R" "created=$AFTER"
  stub_add network "$n1" "label.aai.ride=$R" "created=$AFTER"
  stub_add image "$i1" "label.aai.ride=$R" "created=$AFTER" "size=4096"
  stub_add volume vol-run-owned "label.aai.test.run=$RID" "created=$AFTER"
  stub_add container "$c2" "created=$AFTER"
  stub_add image "$i2" "label.aai.ride=ride-other" "created=$AFTER" "size=100"
  stub_add volume vol-run-before "label.aai.test.run=$RID" "created=$BEFORE"
  stub_add volume vol-other-run "label.aai.test.run=$OTHER_RID" "created=$AFTER"
  stub_add container "$c3" "label.aai.ride=$R " "created=$AFTER"
  stub_add network "$n2" "label.aai.ride=$R-2" "created=$AFTER"
  stub_add image "$i3" "label.aai.test.run=$RID" "created=$AFTER" "size=100"
  stub_add image "$i4" "created=$AFTER" "size=100"
  stub_add container "$c4" "label.aai.ride=$R" "created=$AFTER" "inspect=fail"
  run_sweep --ref "$R" --apply
  local ok=1
  [[ $RC -eq 0 ]] || { ok=0; echo "  exit $RC: $ERR" >&2; }
  has_obj container "$c1" && ok=0
  has_obj network "$n1" && ok=0
  has_obj image "$i1" && ok=0
  has_obj volume vol-run-owned && ok=0
  has_obj container "$c2" || ok=0
  has_obj image "$i2" || ok=0
  has_obj volume vol-run-before || ok=0
  has_obj volume vol-other-run || ok=0
  has_obj container "$c3" || ok=0
  has_obj network "$n2" || ok=0
  has_obj image "$i3" || ok=0
  has_obj image "$i4" || ok=0
  has_obj container "$c4" || ok=0
  local sk
  sk=$(count_lines '^skipped .+ - .+' "$OUT")
  [[ "$sk" -eq 9 ]] || { ok=0; echo "  expected 9 skipped lines, saw $sk" >&2; }
  [[ "$(count_lines '^deleted ' "$OUT")" -eq 4 ]] || ok=0
  listings_filtered || { ok=0; echo "  a listing call carried no label filter" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4701 (a container's inspected labels are compared, inherited ones included) ---
test_4701_container_sharing_labels_with_its_image_is_the_rides_own() {
  local name="TEST-4701 a container labelled like its ride-labelled image is the ride's own and is removed"
  new_stub
  ledger_add "$R" "$RID" "$START"
  local img img2 ca cb
  img="sha256:$(hexid 41)"; img2="sha256:$(hexid 42)"
  ca=$(hexid 31); cb=$(hexid 32)
  # the label contract: a test labels what it builds and what it runs with the same two labels
  stub_add image "$img" "label.aai.ride=$R" "label.aai.test.run=$RID" "created=$AFTER" "size=10"
  stub_add image "$img2" "created=$AFTER" "size=10"
  stub_add container "$ca" "label.aai.ride=$R" "label.aai.test.run=$RID" "created=$AFTER"
  # an explicit ride label on an unlabelled image
  stub_add container "$cb" "label.aai.ride=$R" "created=$AFTER"
  # a RUNNING container is never removed: ride-labelled, run-labelled (owned via the ledger), unreadable state
  local cr1 cr2 cr3
  cr1=$(hexid 33); cr2=$(hexid 34); cr3=$(hexid 35)
  stub_add container "$cr1" "label.aai.ride=$R" "created=$AFTER" "state=running"
  stub_add container "$cr2" "label.aai.test.run=$RID" "created=$AFTER" "state=running"
  stub_add container "$cr3" "label.aai.ride=$R" "created=$AFTER" "state=garbled"
  run_sweep --ref "$R" --apply
  local ok=1
  [[ $RC -eq 0 ]] || { ok=0; echo "  exit $RC: $ERR" >&2; }
  has_obj container "$ca" && { ok=0; echo "  the ride's own container (same labels as its image) stays: $OUT" >&2; }
  has_obj container "$cb" && { ok=0; echo "  explicit-label container stays: $OUT" >&2; }
  local id
  for id in "$cr1" "$cr2"; do
    has_obj container "$id" || { ok=0; echo "  running container $id was removed" >&2; }
    [[ "$OUT" == *"skipped container $id - running"* ]] || { ok=0; echo "  no running skip line for $id: $OUT" >&2; }
  done
  has_obj container "$cr3" || { ok=0; echo "  unreadable-state container was removed" >&2; }
  [[ "$OUT" == *"skipped container $cr3 - "* ]] || { ok=0; echo "  no skip line for unreadable state: $OUT" >&2; }
  for id in "$cr1" "$cr2" "$cr3"; do
    if grep -E "^(rm|stop|kill) .*$id" "$STUBDIR/calls.log" >/dev/null; then ok=0; echo "  a mutating call named $id" >&2; fi
  done
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4713 (step: every ref is swept and recorded) ---------------------------
test_4713_step_sweeps_every_ref() {
  local name="TEST-4713 a refusing ref does not stop the other refs or drop their details"
  new_stub
  local d="$SCRATCH/step-$SEQ" lib="${RS_STEP_LIB:-$STEP_LIB}"
  mkdir -p "$d"
  cat > "$d/ride-sweep.mjs" <<'FAKE'
const i = process.argv.indexOf('--ref');
const ref = process.argv[i + 1];
if (ref === 'aa-ref') { process.stderr.write('REFUSED - over the cap\n'); process.exit(4); }
process.stdout.write(JSON.stringify({ deleted: 2, skipped: 1, failed: 0, reclaimed_bytes: 7 }) + '\n');
FAKE
  local res ok=1
  res=$(node -e '
    import(process.argv[1]).then((m) => {
      const r = m.rideSweepStep({ refs: ["bb-ref", "aa-ref", "cc-ref"], origin: "origin", worktreeKept: false, scriptDir: process.argv[2] });
      process.stdout.write(r.status + "|" + r.detail + "\n");
    });' "$lib" "$d")
  [[ "$res" == 'retained|ride_sweep_refused aa-ref exit 4 (over the cap); bb-ref: deleted 2, skipped 1, failed 0, reclaimed 7 B; cc-ref: deleted 2, skipped 1, failed 0, reclaimed 7 B' ]] || { ok=0; echo "  step result: $res" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4702 ------------------------------------------------------------------
test_4702_run_label_creation_time_boundaries() {
  local name="TEST-4702 run-label creation-time boundaries"
  new_stub
  touch "$STUBDIR/lie"
  ledger_add "$R" "$RID" "$START"
  stub_add volume vol-at-start "label.aai.test.run=$RID" "created=$AT_START"
  stub_add volume vol-one-sec-before-offset "label.aai.test.run=$RID" "created=2026-11-19T13:59:59+02:00"
  stub_add volume vol-fraction-after "label.aai.test.run=$RID" "created=$AFTER"
  stub_add volume vol-unreadable "label.aai.test.run=$RID" "created=garbage"
  stub_add volume vol-offset-at-start "label.aai.test.run=$RID" "created=2026-11-19T14:00:00+02:00"
  stub_add volume vol-fraction-before "label.aai.test.run=$RID" "created=2026-11-19T11:59:59.9Z"
  local ia ib
  ia="sha256:$(hexid 21)"; ib="sha256:$(hexid 22)"
  stub_add image "$ia" "label.aai.test.run=$RID" "created=$AFTER" "size=10"
  stub_add image "$ib" "created=$AFTER" "size=10"
  run_sweep --ref "$R" --apply
  local ok=1
  [[ $RC -eq 0 ]] || ok=0
  has_obj volume vol-at-start && ok=0
  has_obj volume vol-fraction-after && ok=0
  has_obj volume vol-offset-at-start && ok=0
  has_obj volume vol-one-sec-before-offset || ok=0
  has_obj volume vol-unreadable || ok=0
  has_obj volume vol-fraction-before || ok=0
  has_obj image "$ia" || ok=0
  has_obj image "$ib" || ok=0
  [[ "$(count_lines '^deleted volume ' "$OUT")" -eq 3 ]] || ok=0
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4703 ------------------------------------------------------------------
test_4703_refused_refs() {
  local name="TEST-4703 the twelve refused refs exit 2 with no CLI call"
  new_stub
  local long
  long="$(printf '%054d' 0 | tr 0 a)"
  local refs=("" "   " "null" "true" "Foo" "ab" "$long" "a=b" "a b" "../x" $'a\nb')
  local ok=1 r
  run_sweep
  [[ $RC -eq 2 && "$ERR" == *REFUSED* && ! -s "$STUBDIR/calls.log" ]] || { ok=0; echo "  no --ref: rc=$RC" >&2; }
  for r in "${refs[@]}"; do
    run_sweep --ref "$r"
    if [[ $RC -ne 2 || "$ERR" != *REFUSED* ]]; then ok=0; echo "  ref '$r': rc=$RC err=$ERR" >&2; fi
    if [[ -s "$STUBDIR/calls.log" ]]; then ok=0; echo "  ref '$r': a CLI call was made" >&2; fi
  done
  # a flag-shaped value for --origin or --ref is a usage error, never swallowed
  local fa
  for fa in "--origin --apply" "--origin --json" "--origin" "--ref --apply"; do
    : > "$STUBDIR/calls.log"
    # shellcheck disable=SC2086
    case "$fa" in
      "--ref --apply") run_sweep $fa ;;
      *) run_sweep --ref "$R" $fa ;;
    esac
    if [[ $RC -ne 2 || "$ERR" != *REFUSED* ]]; then ok=0; echo "  flag-shaped value '$fa': rc=$RC err=$ERR" >&2; fi
    if [[ -s "$STUBDIR/calls.log" ]]; then ok=0; echo "  flag-shaped value '$fa': a CLI call was made" >&2; fi
  done
  # positive control: a valid ref is not refused
  run_sweep --ref "$R"
  [[ $RC -eq 0 ]] || { ok=0; echo "  valid ref refused: rc=$RC $ERR" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4704 ------------------------------------------------------------------
LISTIDS_JS='
const m = await import(process.env.SWEEP_URL);
let bad = 0;
for (const v of ["", "   ", "a=b", "a b", "\n"]) {
  try { m.listIds("container", "aai.ride", v); bad += 1; console.log("NOT REFUSED " + JSON.stringify(v)); }
  catch (e) { console.log("refused " + JSON.stringify(v)); }
}
process.exit(bad === 0 ? 0 : 1);
'
LISTIDS_CONTROL_JS='
const m = await import(process.env.SWEEP_URL);
const ids = m.listIds("volume", "aai.ride", "ride-demo-one");
console.log(JSON.stringify(ids));
'
test_4704_listids_refuses_on_its_own() {
  local name="TEST-4704 listIds refuses empty, whitespace and =-holding values by itself"
  new_stub
  local url="file://$SWEEP_BIN" rc=0 out
  : > "$REC_LOG"
  out="$(env "SWEEP_URL=$url" "AAI_RESIDUE_DOCKER=$REC_CLI" "REC_LOG=$REC_LOG" node --input-type=module -e "$LISTIDS_JS" 2>&1)" || rc=$?
  local ok=1
  [[ $rc -eq 0 ]] || { ok=0; echo "  $out" >&2; }
  [[ ! -s "$REC_LOG" ]] || { ok=0; echo "  recorder saw: $(cat "$REC_LOG")" >&2; }
  stub_add volume vol-ctl "label.aai.ride=$R"
  local ctl
  ctl="$(env "SWEEP_URL=$url" "AAI_RESIDUE_DOCKER=$STUB_CLI" "AAI_STUB_DIR=$STUBDIR" node --input-type=module -e "$LISTIDS_CONTROL_JS" 2>&1)" || ok=0
  [[ "$ctl" == '["vol-ctl"]' ]] || { ok=0; echo "  control listing: $ctl" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4705 ------------------------------------------------------------------
test_4705_test_context_requires_the_stub() {
  local name="TEST-4705 a test context without the sentinel stub refuses with exit 3"
  new_stub
  local root="$SB/aai-tr-0123abcd" ok=1 ctx
  mkdir -p "$root"
  printf '%s\n%s\n' "aai-1795089600-4242-0123abcd 1795089600" "ride=$R" > "$root/.aai-test-run"
  : > "$root/payload"
  : > "$REC_LOG"
  for ctx in 1 yes 2; do
    TESTCTX="$ctx"
    CLI="$REC_CLI"
    run_sweep --ref "$R" --apply
    if [[ $RC -ne 3 || "$ERR" != *REFUSED* ]]; then ok=0; echo "  ctx=$ctx recorder: rc=$RC err=$ERR" >&2; fi
    CLI="UNSET"
    run_sweep --ref "$R" --apply
    if [[ $RC -ne 3 || "$ERR" != *REFUSED* ]]; then ok=0; echo "  ctx=$ctx PATH docker: rc=$RC err=$ERR" >&2; fi
  done
  [[ ! -s "$REC_LOG" ]] || { ok=0; echo "  recorder saw: $(cat "$REC_LOG")" >&2; }
  [[ -f "$root/.aai-test-run" && -f "$root/payload" ]] || { ok=0; echo "  sandbox temp root was touched" >&2; }
  TESTCTX=1
  CLI="$STUB_CLI"
  run_sweep --ref "$R"
  [[ $RC -eq 0 ]] || { ok=0; echo "  sentinel stub refused: rc=$RC $ERR" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4706 ------------------------------------------------------------------
# first line of <file> that starts a case: a two-space-indented test_ call
first_case_line() { awk '/^  test_/ { print NR; exit }' "$1"; }
line_of() { grep -n -F -- "$2" "$1" | awk -F: 'NR == 1 { print $1 }'; }
isolation_before_first_case() { # <file>
  local f="$1" first a b c d
  first="$(first_case_line "$f")"
  [[ -n "$first" ]] || return 1
  a="$(line_of "$f" 'unix:///nonexistent/aai-test-no-docker.sock')"
  b="$(line_of "$f" '/nonexistent/aai-test-no-containerd.sock')"
  c="$(line_of "$f" 'DOCKER_CONTEXT=default')"
  d="$(grep -n -E '^export PATH=.*(bin|BIN).*:\$PATH' "$f" | awk -F: 'NR == 1 { print $1 }')"
  [[ -n "$a" && -n "$b" && -n "$c" && -n "$d" ]] || return 1
  [[ "$a" -lt "$first" && "$b" -lt "$first" && "$c" -lt "$first" && "$d" -lt "$first" ]]
}
test_4706_suites_isolate_the_daemon() {
  local name="TEST-4706 suites and the Pester file isolate the daemon before their first case"
  local ok=1 f
  for f in "$THIS_SUITE" "$PROJECT_ROOT/tests/skills/test-aai-merge-cleanup.sh"; do
    isolation_before_first_case "$f" || { ok=0; echo "  no isolation before the first case: ${f##*/}" >&2; }
  done
  local ps1="$PROJECT_ROOT/tests/skills/aai-merge-cleanup.Tests.ps1"
  if [[ -f "$ps1" ]]; then
    grep -q -F "\$env:AAI_RESIDUE_IN_TEST = '1'" "$ps1" || { ok=0; echo "  Pester: AAI_RESIDUE_IN_TEST not set" >&2; }
    grep -q -F "\$env:DOCKER_HOST = 'unix:///nonexistent/aai-test-no-docker.sock'" "$ps1" || { ok=0; echo "  Pester: DOCKER_HOST not set" >&2; }
    grep -q 'AfterAll' "$ps1" || { ok=0; echo "  Pester: no AfterAll restore" >&2; }
    local n
    n=$(grep -c 'AAI_RESIDUE_IN_TEST' "$ps1" || true)
    [[ "${n:-0}" -ge 2 ]] || { ok=0; echo "  Pester: AAI_RESIDUE_IN_TEST not restored" >&2; }
  else
    ok=0
  fi
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4707 ------------------------------------------------------------------
# static scan of the non-comment lines of a script
scan_clean() { # <file>
  local f="$1" body bad=0
  body="$(grep -v -E '^[[:space:]]*//' "$f")"
  local pat
  for pat in 'prune' 'compose' '--all' 'rmSync' 'rmdirSync' 'unlinkSync'; do
    if grep -q -F -- "$pat" <<<"$body"; then bad=1; echo "  $f holds $pat" >&2; fi
  done
  if grep -q -E '(^|[^A-Za-z])system([^A-Za-z]|$)' <<<"$body"; then bad=1; echo "  $f holds system" >&2; fi
  [[ $bad -eq 0 ]]
}
test_4707_single_object_verbs_only() {
  local name="TEST-4707 only the four single-object removal verbs, in order"
  new_stub
  ledger_add "$R" "$RID" "$START"
  local c n i
  c=$(hexid 31); n=$(hexid 32); i="sha256:$(hexid 33)"
  stub_add container "$c" "label.aai.ride=$R" "created=$AFTER"
  stub_add network "$n" "label.aai.ride=$R" "created=$AFTER"
  stub_add volume vol-one "label.aai.ride=$R" "created=$AFTER"
  stub_add image "$i" "label.aai.ride=$R" "created=$AFTER" "size=7"
  run_sweep --ref "$R" --apply
  local ok=1 expect got
  [[ $RC -eq 0 ]] || { ok=0; echo "  rc=$RC $ERR" >&2; }
  expect="rm $c
network rm $n
volume rm vol-one
image rm $i"
  got="$(mutating_calls)"
  [[ "$got" == "$expect" ]] || { ok=0; echo "  mutating calls were: $got" >&2; }
  scan_clean "$SWEEP" || ok=0
  if [[ -f "$STEP_LIB" ]]; then scan_clean "$STEP_LIB" || ok=0; fi
  local dash_a ps_line
  dash_a=$(grep -v -E '^[[:space:]]*//' "$SWEEP" | grep -c -F -- "'-a'" || true)
  ps_line=$(grep -v -E '^[[:space:]]*//' "$SWEEP" | grep -c -F -- "['ps', '-a', '-q', '--no-trunc']" || true)
  [[ "${dash_a:-0}" -eq 1 && "${ps_line:-0}" -eq 1 ]] || { ok=0; echo "  -a tokens: $dash_a, on the ps line: $ps_line" >&2; }
  # this suite: every rm -r f acts on a literal path or a :? guarded variable
  local pat='rm -r''f' unguarded
  unguarded=$(grep -n -F -- "$pat" "$THIS_SUITE" | grep -v -F -- "$pat \"\${SCRATCH:?}\"" || true)
  [[ -z "$unguarded" ]] || { ok=0; echo "  unguarded recursive removal: $unguarded" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4715 ------------------------------------------------------------------
fill_volumes() { # <count>
  local k=1
  while [[ $k -le $1 ]]; do
    stub_add volume "$(printf 'vol-cap-%02d' "$k")" "label.aai.ride=$R" "created=$AFTER"
    k=$((k + 1))
  done
}
test_4715_cap_of_fifty() {
  local name="TEST-4715 more than fifty candidates refuses the whole sweep"
  local ok=1 left
  new_stub
  fill_volumes 51
  run_sweep --ref "$R" --apply
  [[ $RC -eq 4 ]] || { ok=0; echo "  51 objects: rc=$RC" >&2; }
  [[ "$ERR" == *REFUSED* && "$ERR" == *51* && "$ERR" == *50* ]] || { ok=0; echo "  refusal text: $ERR" >&2; }
  [[ -z "$(mutating_calls)" ]] || ok=0
  left=$(find "$STUBDIR/obj/volume" -type f | wc -l | tr -d ' ')
  [[ "$left" -eq 51 ]] || { ok=0; echo "  $left of 51 volumes remain" >&2; }
  new_stub
  fill_volumes 50
  run_sweep --ref "$R" --apply
  [[ $RC -eq 0 ]] || { ok=0; echo "  50 objects: rc=$RC $ERR" >&2; }
  left=$(find "$STUBDIR/obj/volume" -type f | wc -l | tr -d ' ')
  [[ "$left" -eq 0 ]] || { ok=0; echo "  $left of 50 volumes remain" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4716 ------------------------------------------------------------------
test_4716_dry_run_is_the_default() {
  local name="TEST-4716 dry run is the default and reports sizes"
  new_stub
  local c i ok=1
  c=$(hexid 41); i="sha256:$(hexid 42)"
  stub_add container "$c" "label.aai.ride=$R" "created=$AFTER"
  stub_add image "$i" "label.aai.ride=$R" "created=$AFTER" "size=2048"
  stub_add volume vol-dry "label.aai.ride=$R" "created=$AFTER"
  run_sweep --ref "$R"
  [[ $RC -eq 0 ]] || { ok=0; echo "  dry run rc=$RC $ERR" >&2; }
  [[ "$OUT" == *"would delete container $c (aai.ride label, size unknown)"* ]] || { ok=0; echo "  no container line: $OUT" >&2; }
  [[ "$OUT" == *"would delete image $i (aai.ride label, 2048 B)"* ]] || { ok=0; echo "  no image line: $OUT" >&2; }
  [[ "$OUT" == *"would delete volume vol-dry (aai.ride label, size unknown)"* ]] || ok=0
  [[ "$OUT" == *"ride-sweep $R (dry run): would delete 3, skipped 0, kept 0 temp root(s), would reclaim 2048 B"* ]] || { ok=0; echo "  summary: $OUT" >&2; }
  [[ -z "$(mutating_calls)" ]] || ok=0
  has_obj container "$c" && has_obj image "$i" && has_obj volume vol-dry || ok=0
  run_sweep --ref "$R" --apply
  [[ $RC -eq 0 ]] || ok=0
  has_obj container "$c" && ok=0
  has_obj image "$i" && ok=0
  has_obj volume vol-dry && ok=0
  [[ "$OUT" == *"ride-sweep $R: deleted 3, skipped 0, failed 0, kept 0 temp root(s), reclaimed 2048 B"* ]] || { ok=0; echo "  apply summary: $OUT" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4716 (listing failure is named, not a clean sweep; PR #697 review) ---
test_4716_failed_listing_is_named() {
  local name="TEST-4716 a failed listing is named in a NOTE and in the JSON, never reported as a clean sweep"
  new_stub
  local c ok=1
  c=$(hexid 61)
  stub_add container "$c" "label.aai.ride=$R" "created=$AFTER"
  touch "$STUBDIR/listfail"
  run_sweep --ref "$R" --apply
  [[ $RC -eq 0 ]] || { ok=0; echo "  rc=$RC $ERR" >&2; }
  [[ "$OUT$ERR" == *"NOTE - listing failed for 4 filter(s)"* ]] || { ok=0; echo "  no listing NOTE: $OUT $ERR" >&2; }
  has_obj container "$c" || ok=0
  run_sweep --ref "$R" --apply --json
  [[ "$OUT" == *'"list_failed":4'* ]] || { ok=0; echo "  json: $OUT" >&2; }
  local d="$SCRATCH/step-lf-$SEQ" lib="${RS_STEP_LIB:-$STEP_LIB}" res
  mkdir -p "$d"
  cat > "$d/ride-sweep.mjs" <<'FAKE'
process.stdout.write(JSON.stringify({ deleted: 0, skipped: 0, failed: 0, reclaimed_bytes: 0, list_failed: 4 }) + '\n');
FAKE
  res=$(node -e '
    import(process.argv[1]).then((m) => {
      const r = m.rideSweepStep({ refs: ["aa-ref"], origin: "origin", worktreeKept: false, scriptDir: process.argv[2] });
      process.stdout.write(r.status + "|" + r.detail + "\n");
    });' "$lib" "$d")
  [[ "$res" == 'retained|aa-ref: deleted 0, skipped 0, failed 0, reclaimed 0 B, listing failed 4' ]] || { ok=0; echo "  step result: $res" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- temp roots and the wrapper (TEST-4708 to TEST-4711, TEST-4717, root halves
# of TEST-4715 and TEST-4716) ---------------------------------------------------
DEAD_PID="$(sh -c 'echo $$')"
# mk_root <hex8> <pid> <ride|-|NONE> [line1] [bytes]: a root <SB>/aai-tr-<hex8>
# whose marker line 1 is "aai-1795089600-<pid>-<hex8> 1795089600" (or [line1]) and
# line 2 "ride=<ride>" ("-" = a blank line, NONE = no line 2); optional payload.
mk_root() {
  local hex="$1" pid="$2" ride="$3" line1="${4:-}" bytes="${5:-0}"
  local d="${MKBASE:-$SB}/aai-tr-$hex"
  mkdir -p "$d"
  [[ -n "$line1" ]] || line1="aai-1795089600-$pid-$hex 1795089600"
  printf '%s\n' "$line1" > "$d/.aai-test-run"
  case "$ride" in
    NONE) : ;;
    -) printf '\n' >> "$d/.aai-test-run" ;;
    *) printf 'ride=%s\n' "$ride" >> "$d/.aai-test-run" ;;
  esac
  if [[ "$bytes" -gt 0 ]]; then head -c "$bytes" /dev/zero > "$d/payload.bin"; fi
  printf '%s\n' "$d"
}
bytes_of() { # <dir>: sum of the sizes of its files (flat or nested)
  local t=0 f n
  while IFS= read -r f; do
    n=$(wc -c < "$f" | tr -d ' ')
    t=$((t + n))
  done < <(find "$1" -type f)
  printf '%s' "$t"
}
snap_in() { # <dir> -> the same listing, taken from inside <dir> (the cd lives in a subshell function, not a substitution)
  ( cd "$1" && snap . )
}
snap() { # <dir> -> listing plus a checksum of every file
  (cd "$1" && find . | LC_ALL=C sort && find . -type f | LC_ALL=C sort | while IFS= read -r f; do printf '%s ' "$f"; cksum < "$f"; done)
}
sh_recorder() { # <dir>: a PATH-first sh that logs the dry-run flag it was given, then runs the real sh
  mkdir -p "$1"
  cat > "$1/sh" <<'SHREC'
#!/bin/sh
printf 'sh DRY_RUN=%s\n' "${AAI_RESIDUE_DRY_RUN-unset}" >> "${SH_REC_LOG:?}"
exec /bin/sh "$@"
SHREC
  chmod +x "$1/sh"
}

test_4710_root_matrix() {
  local name="TEST-4710 only the dead-owner root of the ride is removed"
  local ok=1 a b c d e f g n out_a
  new_stub
  MKBASE=''
  a=$(mk_root aaaaaaa1 "$DEAD_PID" "$R" '' 1000)
  b=$(mk_root bbbbbbb2 "$DEAD_PID" ride-other '' 500)
  c=$(mk_root ccccccc3 "$DEAD_PID" NONE '' 300)
  d=$(mk_root ddddddd4 "$DEAD_PID" "$R" 'not an owner line')
  e=$(mk_root eeeeeee5 "$$" "$R" '' 100)
  mkdir -p "$SCRATCH/symtarget-$SEQ"
  MKBASE="$SCRATCH/symtarget-$SEQ" mk_root fffffff6 "$DEAD_PID" "$R" > /dev/null
  ln -s "$SCRATCH/symtarget-$SEQ/aai-tr-fffffff6" "$SB/aai-tr-fffffff6"
  g=$(mk_root 99999997 "$DEAD_PID" "$R" "aai-1795089600-$DEAD_PID-12345678 1795089600")
  mkdir -p "$SCRATCH/outside-$SEQ"
  MKBASE="$SCRATCH/outside-$SEQ" mk_root 11111118 "$DEAD_PID" "$R" > /dev/null
  mkdir -p "$SB/aai-ride"
  printf '{"ride":"%s","run":null,"start":null,"owner":null,"root":"%s","at":"2026-11-19T12:00:00Z"}\n' "$R" "$SCRATCH/outside-$SEQ/aai-tr-11111118" > "$SB/aai-ride/runs.jsonl"
  local before_outside before_rest
  before_outside=$(snap "$SCRATCH/outside-$SEQ")
  before_rest=$(snap_in "$SB" | grep -v -F 'aai-tr-aaaaaaa1' || true)
  n=$(bytes_of "$a")
  run_sweep --ref "$R" --apply
  [[ $RC -eq 0 ]] || { ok=0; echo "  rc=$RC err=$ERR" >&2; }
  [[ ! -e "$a" ]] || { ok=0; echo "  dead-owner root remains" >&2; }
  [[ "$OUT" == *"deleted temp root $a ($n B)"* ]] || { ok=0; echo "  no deleted line (n=$n): $OUT" >&2; }
  [[ "$OUT" == *"NOTE - 2 unattributed temp root(s) kept: aai-tr-ccccccc3, aai-tr-ddddddd4"* ]] || { ok=0; echo "  no unattributed NOTE: $OUT" >&2; }
  [[ "$OUT" == *"kept temp root $e - the run that made it may still be running"* ]] || { ok=0; echo "  no live-owner line" >&2; }
  [[ "$OUT" != *ride-other* && "$OUT" != *aai-tr-bbbbbbb2* ]] || { ok=0; echo "  another ride's root was mentioned" >&2; }
  [[ "$OUT" == *"ride-sweep $R: deleted 1, skipped 0, failed 0, kept 3 temp root(s), reclaimed $n B"* ]] || { ok=0; echo "  summary: $OUT" >&2; }
  [[ "$(snap "$SCRATCH/outside-$SEQ")" == "$before_outside" ]] || { ok=0; echo "  ledger root outside the sandbox changed" >&2; }
  [[ "$(snap_in "$SB" | grep -v -F 'aai-tr-aaaaaaa1' || true)" == "$before_rest" ]] || { ok=0; echo "  another root changed" >&2; }
  [[ -d "$b" && -d "$c" && -d "$d" && -d "$e" && -L "$SB/aai-tr-fffffff6" && -d "$g" ]] || { ok=0; echo "  a kept root is gone" >&2; }

  # no sandbox named in a test context: nothing considered, no sh spawned
  new_stub
  MKBASE=''
  a=$(mk_root aaaaaaa1 "$DEAD_PID" "$R")
  export SH_REC_LOG="$SCRATCH/sh-rec-$SEQ.log"
  : > "$SH_REC_LOG"
  sh_recorder "$SCRATCH/shbin-$SEQ"
  SBSET=0
  EXTRA_PATH="$SCRATCH/shbin-$SEQ"
  run_sweep --ref "$R" --apply
  SBSET=1
  EXTRA_PATH=''
  [[ $RC -eq 0 ]] || { ok=0; echo "  no-sandbox rc=$RC" >&2; }
  [[ -d "$a" ]] || { ok=0; echo "  no-sandbox run touched a root" >&2; }
  [[ ! -s "$SH_REC_LOG" ]] || { ok=0; echo "  no-sandbox run spawned sh" >&2; }

  # a pinned removal that fails after the move-aside is a failure, never "deleted"
  new_stub
  MKBASE=''
  a=$(mk_root 0123abcd "$DEAD_PID" "$R" '' 10)
  mkdir "$a/ro"
  printf 'payload-bytes\n' > "$a/ro/file"
  chmod 555 "$a/ro"
  run_sweep --ref "$R" --apply
  [[ $RC -eq 0 ]] || { ok=0; echo "  read-only root rc=$RC" >&2; }
  [[ "$OUT" == *"FAILED to delete temp root $a (left at $a.removing."* ]] || { ok=0; echo "  no FAILED line for the read-only root: $OUT" >&2; }
  [[ "$OUT" != *"deleted temp root"* ]] || { ok=0; echo "  read-only root reported deleted: $OUT" >&2; }
  [[ "$OUT" == *"ride-sweep $R: deleted 0, skipped 0, failed 1, kept 0 temp root(s), reclaimed 0 B"* ]] || { ok=0; echo "  read-only summary: $OUT" >&2; }
  chmod -R u+w "$SB" 2>/dev/null || true
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

test_4711_live_owner_is_kept() {
  local name="TEST-4711 a root whose owner is alive is kept"
  local ok=1 live dead
  new_stub
  MKBASE=''
  live=$(mk_root 1a1a1a1a "$$" "$R" '' 50)
  dead=$(mk_root 2b2b2b2b "$DEAD_PID" "$R" '' 50)
  run_sweep --ref "$R" --apply
  [[ $RC -eq 0 ]] || { ok=0; echo "  rc=$RC" >&2; }
  [[ -d "$live" ]] || { ok=0; echo "  live-owner root was removed" >&2; }
  [[ ! -e "$dead" ]] || { ok=0; echo "  dead-owner root remains" >&2; }
  [[ "$OUT" == *"kept temp root $live - the run that made it may still be running"* ]] || { ok=0; echo "  no reason line: $OUT" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

test_4715_roots_cap() {
  local name="TEST-4715 more than fifty attributable temp roots refuses the sweep"
  local ok=1 k=1 left
  new_stub
  MKBASE=''
  while [[ $k -le 51 ]]; do
    mk_root "$(printf '%08x' $((k + 4096)))" "$DEAD_PID" "$R" > /dev/null
    k=$((k + 1))
  done
  run_sweep --ref "$R" --apply
  [[ $RC -eq 4 ]] || { ok=0; echo "  rc=$RC" >&2; }
  [[ "$ERR" == *REFUSED* && "$ERR" == *51* && "$ERR" == *50* ]] || { ok=0; echo "  refusal text: $ERR" >&2; }
  left=$(find "$SB" -maxdepth 1 -name 'aai-tr-*' | wc -l | tr -d ' ')
  [[ "$left" -eq 51 ]] || { ok=0; echo "  $left of 51 roots remain" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

test_4716_roots_dry_run() {
  local name="TEST-4716 a dry run reports the root's size and spawns the library dry"
  local ok=1 r n
  new_stub
  MKBASE=''
  r=$(mk_root 3c3c3c3c "$DEAD_PID" "$R" '' 2000)
  n=$(bytes_of "$r")
  export SH_REC_LOG="$SCRATCH/sh-rec-$SEQ.log"
  : > "$SH_REC_LOG"
  sh_recorder "$SCRATCH/shbin-$SEQ"
  EXTRA_PATH="$SCRATCH/shbin-$SEQ"
  run_sweep --ref "$R"
  [[ $RC -eq 0 ]] || { ok=0; echo "  dry rc=$RC $ERR" >&2; }
  [[ -d "$r" ]] || { ok=0; echo "  dry run removed the root" >&2; }
  [[ "$OUT" == *"would delete temp root $r ($n B)"* ]] || { ok=0; echo "  no would-delete line (n=$n): $OUT" >&2; }
  [[ "$OUT" == *"ride-sweep $R (dry run): would delete 1, skipped 0, kept 0 temp root(s), would reclaim $n B"* ]] || { ok=0; echo "  summary: $OUT" >&2; }
  grep -qxF 'sh DRY_RUN=1' "$SH_REC_LOG" || { ok=0; echo "  library not spawned with AAI_RESIDUE_DRY_RUN=1" >&2; }
  : > "$SH_REC_LOG"
  AAI_RESIDUE_DRY_RUN=1 run_sweep --ref "$R" --apply
  [[ ! -e "$r" ]] || { ok=0; echo "  --apply left the root (inherited dry-run flag leaked into the child)" >&2; }
  grep -qxF 'sh DRY_RUN=0' "$SH_REC_LOG" || { ok=0; echo "  apply spawn did not carry AAI_RESIDUE_DRY_RUN=0" >&2; }
  EXTRA_PATH=''
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# wrapper fixture: a project holding a copy of the wrapper and the library and
# a STATE file whose current_focus ref_id is $1 ("NOSTATE" writes none).
FXN=0
make_fx() {
  FXN=$((FXN + 1))
  FX="$SCRATCH/fx-$FXN"
  mkdir -p "$FX/.aai/scripts/lib" "$FX/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/aai-run-tests.sh" "$FX/.aai/scripts/aai-run-tests.sh"
  cp "$PROJECT_ROOT/.aai/scripts/lib/test-residue.sh" "$FX/.aai/scripts/lib/test-residue.sh"
  case "$1" in
    NOSTATE) : ;;
    *) printf 'project_status: active\ncurrent_focus:\n  type: intake_change\n  ref_id: %s\n  primary_path: x\nactive_work_items: []\n' "$1" > "$FX/docs/ai/STATE.yaml" ;;
  esac
}
# wrap <extra env assignment or ->  <command...>: sets WOUT (stdout+stderr), WRC
wrap_in_fx() { # runs `env <args>` from inside $FX; the cd lives in a subshell function, not a substitution
  ( cd "$FX" && env "$@" )
}
wrap() {
  local extra="$1"
  shift
  local ea=(AAI_RESIDUE_IN_TEST=1 "AAI_RESIDUE_SANDBOX=$SB" "TMPDIR=$SB" AAI_TEST_DOCKER=1 "AAI_RESIDUE_DOCKER=$STUB_CLI" "AAI_STUB_DIR=$STUBDIR" "REC_LOG=$REC_LOG")
  [[ "$extra" == "-" ]] || ea+=("$extra")
  WRC=0
  WOUT="$(wrap_in_fx -u AAI_TEST_OWNER -u AAI_TEST_OWNER_START -u AAI_TEST_RUN_ID -u AAI_TEST_RUN_START -u AAI_RIDE_REF -u AAI_RESIDUE_DRY_RUN "${ea[@]}" bash .aai/scripts/aai-run-tests.sh "$@" 2>&1)" || WRC=$?
}
SEEN_CMD='printf "SEEN ref=%s run=%s start=%s tmp=%s\n" "${AAI_RIDE_REF-UNSET}" "$AAI_TEST_RUN_ID" "$AAI_TEST_RUN_START" "$TMPDIR"; cp "$TMPDIR/.aai-test-run" "$AAI_RESIDUE_SANDBOX/marker.copy"'
ledger_lines() { if [[ -f "$SB/aai-ride/runs.jsonl" ]]; then wc -l < "$SB/aai-ride/runs.jsonl" | tr -d ' '; else echo 0; fi; }
seen() { printf '%s\n' "$WOUT" | sed -n "s/^SEEN.* $1=\([^ ]*\).*/\1/p"; }

test_4708_wrapper_derives_and_records() {
  local name="TEST-4708 the wrapper derives the ride ref, marks the root and records the run"
  local ok=1 ref run start tmp rec
  new_stub
  make_fx "$R"
  wrap - sh -c "$SEEN_CMD"
  [[ $WRC -eq 0 ]] || { ok=0; echo "  rc=$WRC $WOUT" >&2; }
  ref=$(seen ref); run=$(seen run); start=$(seen start); tmp=$(printf '%s\n' "$WOUT" | sed -n 's/^SEEN .* tmp=//p')
  [[ "$ref" == "$R" ]] || { ok=0; echo "  ref from STATE: '$ref'" >&2; }
  [[ "$(ledger_lines)" == 1 ]] || { ok=0; echo "  ledger lines: $(ledger_lines)" >&2; }
  rec="$(cat "$SB/aai-ride/runs.jsonl" 2>/dev/null)"
  node -e '
    const r = JSON.parse(process.argv[1]);
    const [ride, run, start, root] = process.argv.slice(2);
    const same = r.ride === ride && r.run === run && r.start === Number(start) && r.root === root &&
      /^aai-[0-9]{10}-[0-9]+-[0-9a-f]{8}$/.test(r.owner) && /^\d{4}-\d\d-\d\dT[\d:]+Z$/.test(r.at);
    process.exit(same ? 0 : 1);' "$rec" "$R" "$run" "$start" "$tmp" 2>/dev/null || { ok=0; echo "  ledger line does not match the run: $rec" >&2; }
  [[ "$(sed -n '2p' "$SB/marker.copy")" == "ride=$R" ]] || { ok=0; echo "  marker line 2: $(sed -n '2p' "$SB/marker.copy")" >&2; }
  [[ "$(sed -n '1p' "$SB/marker.copy")" =~ ^aai-[0-9]{10}-[0-9]+-[0-9a-f]{8}\ [0-9]+$ ]] || { ok=0; echo "  marker line 1 changed" >&2; }
  [[ "$(sed -n '3p' "$SB/marker.copy")" =~ ^owner=[1-9][0-9]*\ [1-9][0-9]*\ [^\ ]+$ ]] || { ok=0; echo "  marker line 3: $(sed -n '3p' "$SB/marker.copy")" >&2; }
  [[ "$(wc -l < "$SB/marker.copy" | tr -d ' ')" == 3 ]] || { ok=0; echo "  marker lines: $(cat "$SB/marker.copy")" >&2; }

  # an inherited valid value wins
  new_stub; make_fx "$R"
  wrap AAI_RIDE_REF=ride-inherited sh -c "$SEEN_CMD"
  [[ "$(seen ref)" == "ride-inherited" ]] || { ok=0; echo "  inherited ref lost: $(seen ref)" >&2; }
  [[ "$(sed -n '2p' "$SB/marker.copy")" == "ride=ride-inherited" ]] || ok=0
  grep -q '"ride":"ride-inherited"' "$SB/aai-ride/runs.jsonl" 2>/dev/null || { ok=0; echo "  ledger ride is not the inherited one" >&2; }

  # a malformed inherited value: one NOTE line, then the STATE value
  new_stub; make_fx "$R"
  wrap 'AAI_RIDE_REF=bad ref;!' sh -c "$SEEN_CMD"
  [[ "$(seen ref)" == "$R" ]] || { ok=0; echo "  malformed inherited: '$(seen ref)'" >&2; }
  [[ "$(count_lines 'AAI-RESIDUE: NOTE.*AAI_RIDE_REF' "$WOUT")" == 1 ]] || { ok=0; echo "  expected one NOTE about AAI_RIDE_REF: $WOUT" >&2; }

  # no ref: null focus and no STATE leave it unset and write no ledger
  new_stub; make_fx null
  wrap - sh -c "$SEEN_CMD"
  [[ "$(seen ref)" == "UNSET" && "$(ledger_lines)" == 0 ]] || { ok=0; echo "  null focus: ref=$(seen ref) ledger=$(ledger_lines)" >&2; }
  ! grep -q "^ride=" "$SB/marker.copy" || { ok=0; echo "  marker has a ride line without a ride" >&2; }
  new_stub; make_fx NOSTATE
  wrap - sh -c "$SEEN_CMD"
  [[ "$(seen ref)" == "UNSET" && "$(ledger_lines)" == 0 ]] || { ok=0; echo "  no STATE: ref=$(seen ref)" >&2; }
  # a sandboxed run that minted no run id leaves no ledger behind
  new_stub; make_fx "$R"
  wrap AAI_TEST_DOCKER=0 sh -c "$SEEN_CMD"
  [[ "$(seen ref)" == "$R" && "$(ledger_lines)" == 0 ]] || { ok=0; echo "  no-docker run: ledger=$(ledger_lines)" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

test_4709_wrapper_to_sweep_seam() {
  local name="TEST-4709 a wrapper run's residue is swept for its ride and for no other"
  local ok=1 c_run c_foreign c_other c_plain v_ride v_foreign r q
  new_stub
  make_fx "$R"
  c_foreign=$(hexid 71); c_other=$(hexid 72); c_plain=$(hexid 73)
  stub_add container "$c_foreign" "label.aai.test.run=$OTHER_RID" "created=2026-12-01T00:00:00Z"
  stub_add container "$c_other" "label.aai.ride=ride-someone-else" "created=2026-12-01T00:00:00Z"
  stub_add container "$c_plain" "created=2026-12-01T00:00:00Z"
  stub_add volume vol-foreign "label.aai.test.run=$OTHER_RID" "created=2026-12-01T00:00:00Z"
  c_run=$(hexid 70); v_ride=vol-made-by-the-run
  wrap AAI_RESIDUE_DRY_RUN=1 sh -c '
    now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    printf "label.aai.test.run=%s\ncreated=%s\n" "$AAI_TEST_RUN_ID" "$now" > "$AAI_STUB_DIR/obj/container/'"$c_run"'"
    printf "label.aai.ride=%s\ncreated=%s\n" "$AAI_RIDE_REF" "$now" > "$AAI_STUB_DIR/obj/volume/'"$v_ride"'"
    echo made > "$TMPDIR/file-of-the-run.txt"
    printf "TMP=%s\n" "$TMPDIR"'
  [[ $WRC -eq 0 ]] || { ok=0; echo "  wrapper rc=$WRC $WOUT" >&2; }
  r=$(printf '%s\n' "$WOUT" | sed -n 's/^TMP=//p')
  [[ -d "$r" && -f "$r/file-of-the-run.txt" ]] || { ok=0; echo "  the dry-run wrapper did not leave its root '$r'" >&2; }
  has_obj container "$c_run" && has_obj volume "$v_ride" || { ok=0; echo "  the run's objects are missing" >&2; }

  q=ride-nothing-here
  run_sweep --ref "$q" --apply
  [[ $RC -eq 0 && -d "$r" ]] && has_obj container "$c_run" && has_obj volume "$v_ride" || { ok=0; echo "  sweep for another ride removed something (rc=$RC)" >&2; }

  run_sweep --ref "$R" --apply
  [[ $RC -eq 0 ]] || { ok=0; echo "  sweep rc=$RC $ERR" >&2; }
  has_obj container "$c_run" && { ok=0; echo "  run-labelled container remains" >&2; }
  has_obj volume "$v_ride" && { ok=0; echo "  ride-labelled volume remains" >&2; }
  [[ ! -e "$r" ]] || { ok=0; echo "  temp root remains" >&2; }
  has_obj container "$c_foreign" && has_obj container "$c_other" && has_obj container "$c_plain" && has_obj volume vol-foreign || { ok=0; echo "  a foreign object was removed" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

test_4717_wrapper_exit_codes_and_ledger() {
  local name="TEST-4717 a ride ref changes no exit code and the root is still removed"
  local ok=1 code want left
  for code in 0 1 3; do
    new_stub
    make_fx "$R"
    wrap - sh -c "exit $code"
    [[ $WRC -eq $code ]] || { ok=0; echo "  exit $code became $WRC: $WOUT" >&2; }
    left=$(find "$SB" -maxdepth 1 -name 'aai-tr-*' | wc -l | tr -d ' ')
    [[ "$left" -eq 0 ]] || { ok=0; echo "  exit $code left $left root(s)" >&2; }
  done
  new_stub
  make_fx "$R"
  wrap AAI_TEST_TIMEOUT=2 sh -c 'sleep 30'
  [[ $WRC -eq 124 ]] || { ok=0; echo "  watchdog: rc=$WRC" >&2; }
  left=$(find "$SB" -maxdepth 1 -name 'aai-tr-*' | wc -l | tr -d ' ')
  [[ "$left" -eq 0 ]] || { ok=0; echo "  watchdog left $left root(s)" >&2; }
  # an unwritable ledger: one NOTE, the command's exit code kept
  new_stub
  make_fx "$R"
  : > "$SB/aai-ride"
  wrap - sh -c 'exit 0'
  [[ $WRC -eq 0 ]] || { ok=0; echo "  unwritable ledger changed the exit code: $WRC" >&2; }
  [[ "$(count_lines 'AAI-RESIDUE: NOTE.*ride ledger' "$WOUT")" == 1 ]] || { ok=0; echo "  expected one ledger NOTE: $WOUT" >&2; }
  left=$(find "$SB" -maxdepth 1 -name 'aai-tr-*' | wc -l | tr -d ' ')
  [[ "$left" -eq 0 ]] || { ok=0; echo "  unwritable-ledger run left $left root(s)" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4719 ------------------------------------------------------------------
mutate_copy() { # <name> <sed expr> -> prints the copy path; fails when nothing changed
  local dst="$SCRATCH/mut/$1.mjs"
  mkdir -p "$SCRATCH/mut/lib"
  sed -e "$2" "$SWEEP" > "$dst"
  if cmp -s "$SWEEP" "$dst"; then echo "mutation '$1' changed nothing" >&2; return 1; fi
  printf '%s\n' "$dst"
}
mutation_fixture() { # fresh stub with one owned and four foreign objects (filters honoured)
  new_stub
  ledger_add "$R" "$RID" "$START"
  ledger_add "ride-other" "$OTHER_RID" "$START"
  stub_add container "$(hexid 51)" "label.aai.ride=$R" "created=$AFTER"
  stub_add container "$(hexid 52)" "label.aai.ride=ride-other" "created=$AFTER"
  stub_add container "$(hexid 53)" "created=$AFTER"
  stub_add volume vol-foreign-run "label.aai.test.run=$OTHER_RID" "created=$AFTER"
  stub_add image "sha256:$(hexid 54)" "label.aai.ride=ride-other" "created=$AFTER" "size=9"
}
foreign_intact() {
  has_obj container "$(hexid 52)" && has_obj container "$(hexid 53)" && has_obj volume vol-foreign-run && has_obj image "sha256:$(hexid 54)"
}
test_4719_two_layers_under_mutation() {
  local name="TEST-4719 no single dropped check removes a foreign object"
  local ok=1 m1 m2 m3
  m1="$(mutate_copy nofilter "s/args\.push('--filter', filter);//")" || ok=0
  m2="$(mutate_copy allowned "s/function ownedBy(labels, created, ref, runs) {/& return 'mutated';/")" || ok=0
  m3="$(mutate_copy noref "s/function rideRefValid(ref) {/& return true;/")" || ok=0
  [[ $ok -eq 1 ]] || { log_fail "$name (mutation did not apply)"; return; }

  # the unmutated copy passes all three checks
  cp "$SWEEP" "$SCRATCH/mut/plain.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/cli-pipe-guard.mjs" "$SCRATCH/mut/lib/cli-pipe-guard.mjs"
  SWEEP_BIN="$SCRATCH/mut/plain.mjs"
  mutation_fixture
  run_sweep --ref "$R" --apply
  [[ $RC -eq 0 ]] && listings_filtered && foreign_intact && ! has_obj container "$(hexid 51)" || { ok=0; echo "  unmutated control failed" >&2; }
  new_stub
  run_sweep --ref ""
  [[ $RC -eq 2 && ! -s "$STUBDIR/calls.log" ]] || { ok=0; echo "  unmutated empty ref: rc=$RC" >&2; }

  # filter dropped: the filter check fails, the ownership layer still holds
  SWEEP_BIN="$m1"
  mutation_fixture
  run_sweep --ref "$R" --apply
  if listings_filtered; then ok=0; echo "  filter-dropped copy still filtered" >&2; fi
  foreign_intact || { ok=0; echo "  filter-dropped copy removed a foreign object" >&2; }

  # ownership forced: the listing filter still keeps foreign objects out
  SWEEP_BIN="$m2"
  mutation_fixture
  run_sweep --ref "$R" --apply
  listings_filtered || { ok=0; echo "  ownership-forced copy lost the filter" >&2; }
  foreign_intact || { ok=0; echo "  ownership-forced copy removed a foreign object" >&2; }

  # CLI-level ref check removed: the listing refuses an empty ref by itself
  SWEEP_BIN="$m3"
  new_stub
  run_sweep --ref ""
  [[ $RC -eq 2 && "$ERR" == *REFUSED* && ! -s "$STUBDIR/calls.log" ]] || { ok=0; echo "  ref-check-removed copy: rc=$RC" >&2; }
  SWEEP_BIN="$SWEEP"
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4714 ------------------------------------------------------------------
test_4714_worktree_cleanup_sub_step() {
  local name="TEST-4714 Cleanup Worktree has sub-step 3b with the two ride-sweep lines"
  local f="$PROJECT_ROOT/.aai/SKILL_WORKTREE.prompt.md" ok=1 sec
  sec="$(awk '/^### Command: Cleanup Worktree/ { f = 1; next } f && /^### / { exit } f' "$f")"
  [[ -n "$sec" ]] || { log_fail "$name (section missing)"; return; }
  local order
  order="$(printf '%s\n' "$sec" | grep -o -E '^(1|2|3|3b|4|5|6)\. \*\*' | tr -d '\n')"
  [[ "$order" == '1. **2. **3. **3b. **4. **5. **6. **' ]] || { ok=0; echo "  step headings: $order" >&2; }
  local rm_line step3b_line step4_line l1 l2
  rm_line="$(printf '%s\n' "$sec" | grep -n -F 'git worktree remove [worktree-path]' | awk -F: 'NR == 1 { print $1 }')"
  step3b_line="$(printf '%s\n' "$sec" | grep -n -E '^3b\. ' | awk -F: 'NR == 1 { print $1 }')"
  step4_line="$(printf '%s\n' "$sec" | grep -n -E '^4\. ' | awk -F: 'NR == 1 { print $1 }')"
  l1="$(printf '%s\n' "$sec" | grep -n -x -F -- '   node .aai/scripts/ride-sweep.mjs --ref "$ref"' | awk -F: 'NR == 1 { print $1 }')"
  l2="$(printf '%s\n' "$sec" | grep -n -x -F -- '   node .aai/scripts/ride-sweep.mjs --ref "$ref" --apply' | awk -F: 'NR == 1 { print $1 }')"
  [[ -n "$rm_line" && -n "$step3b_line" && -n "$step4_line" && -n "$l1" && -n "$l2" ]] || { ok=0; echo "  missing marker lines" >&2; }
  if [[ $ok -eq 1 ]]; then
    [[ "$rm_line" -lt "$step3b_line" && "$step3b_line" -lt "$l1" && "$l1" -lt "$l2" && "$l2" -lt "$step4_line" ]] || { ok=0; echo "  3b out of order" >&2; }
  fi
  grep -q -F 'current_focus' <<<"$sec" || { ok=0; echo "  3b does not read current_focus from the archive" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-4718 ------------------------------------------------------------------
test_4718_companions() {
  local name="TEST-4718 PROFILES, TECHNOLOGY, suite map, weights and the prompt-diet ledger name the ride sweep"
  local ok=1 prof="$PROJECT_ROOT/.aai/system/PROFILES.yaml" f n core
  core="$(awk '/^core:/ { f = 1; next } /^extended:/ { f = 0 } f' "$prof")"
  for f in .aai/scripts/ride-sweep.mjs .aai/scripts/lib/ride-sweep-step.mjs; do
    n=$(grep -c -x -F -- "  - $f" "$prof" || true)
    [[ "${n:-0}" -eq 1 ]] || { ok=0; echo "  PROFILES lists $f $n times" >&2; }
    grep -q -x -F -- "  - $f" <<<"$core" || { ok=0; echo "  $f not under core" >&2; }
  done
  local t
  for t in AAI_RIDE_REF 'aai.ride=' ride-sweep.mjs; do
    grep -q -F -- "$t" "$PROJECT_ROOT/docs/TECHNOLOGY.md" || { ok=0; echo "  TECHNOLOGY lacks $t" >&2; }
  done
  local para
  para="$(awk '/Ride label and ride sweep/ { f = 1 } f && /^## / { exit } f' "$PROJECT_ROOT/docs/TECHNOLOGY.md")"
  local para_flat
  para_flat="$(tr '\n' ' ' <<<"$para")"
  for t in 'Exit codes: 0' '; 2 refused' '; 3 refused' '; 4 refused'; do
    grep -q -F -- "$t" <<<"$para_flat" || { ok=0; echo "  TECHNOLOGY exit code text lacks '$t'" >&2; }
  done
  grep -q -F 'never attributed and never removed' <<<"$para_flat" || { ok=0; echo "  TECHNOLOGY lacks the outside-wrapper rule" >&2; }
  grep -q -F 'sandbox ledger records only runs' <<<"$para_flat" || { ok=0; echo "  TECHNOLOGY lacks the sandbox ledger rule" >&2; }
  grep -q -x -F '  aai-ride-sweep:' "$PROJECT_ROOT/tests/skills/suite-map.yaml" || { ok=0; echo "  suite-map has no aai-ride-sweep entry" >&2; }
  n=$(awk -F'\t' '$1 == "aai-ride-sweep" && $2 ~ /^[1-9][0-9]*$/ { c++ } END { print c + 0 }' "$PROJECT_ROOT/tests/skills/suite-weights.tsv")
  [[ "$n" -eq 1 ]] || { ok=0; echo "  suite-weights holds $n aai-ride-sweep rows" >&2; }
  n=$(grep -c -F 'ride-cleanup-labelled-resources SKILL_WORKTREE' "$PROJECT_ROOT/tests/skills/lib/prompt-diet-ledger.sh" || true)
  [[ "${n:-0}" -eq 1 ]] || { ok=0; echo "  prompt-diet ledger holds $n entries for this scope" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-6784 (spec-ride-cleanup-running-container-guard) ---------------------
test_6784_running_containers_never_touched() {
  local name="TEST-6784 running and unreadable-state owned containers are skipped and never named by a mutating call"
  new_stub
  ledger_add "$R" "$RID" "$START"
  local cr1 cr2 cr3 cs id
  cr1=$(hexid 6841); cr2=$(hexid 6842); cr3=$(hexid 6843); cs=$(hexid 6844)
  stub_add container "$cr1" "label.aai.ride=$R" "created=$AFTER" "state=running"
  stub_add container "$cr2" "label.aai.test.run=$RID" "created=$AFTER" "state=running"
  stub_add container "$cr3" "label.aai.ride=$R" "created=$AFTER" "state=garbled"
  stub_add container "$cs" "label.aai.ride=$R" "created=$AFTER"
  run_sweep --ref "$R" --apply
  local ok=1
  [[ $RC -eq 0 ]] || { ok=0; echo "  exit $RC: $ERR" >&2; }
  has_obj container "$cs" && { ok=0; echo "  the stopped owned container stays: $OUT" >&2; }
  for id in "$cr1" "$cr2" "$cr3"; do
    has_obj container "$id" || { ok=0; echo "  container $id was removed" >&2; }
    if grep -E "^(rm|stop|kill|container rm|container stop|container kill)( .*)? $id\$" "$STUBDIR/calls.log" >/dev/null; then ok=0; echo "  a mutating call named $id" >&2; fi
  done
  for id in "$cr1" "$cr2"; do
    [[ "$OUT" == *"skipped container $id - running"* ]] || { ok=0; echo "  no running skip line for $id: $OUT" >&2; }
  done
  [[ "$OUT" == *"skipped container $cr3 - "* ]] || { ok=0; echo "  no skip line for the unreadable state: $OUT" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

# --- TEST-6785 (spec-ride-cleanup-running-container-guard) ---------------------
test_6785_container_started_after_inspection_survives() {
  local name="TEST-6785 a container that starts running after its inspection is refused by plain rm and kept"
  new_stub
  local cx
  cx=$(hexid 6851)
  stub_add container "$cx" "label.aai.ride=$R" "created=$AFTER" "state=races"
  run_sweep --ref "$R" --apply
  local ok=1 n
  [[ $RC -eq 0 ]] || { ok=0; echo "  exit $RC: $ERR" >&2; }
  has_obj container "$cx" || { ok=0; echo "  the racing container was removed: $OUT" >&2; }
  n=$(grep -c -E "^(rm|stop|kill)( .*)? $cx\$" "$STUBDIR/calls.log" || true)
  [[ "${n:-0}" -eq 1 ]] || { ok=0; echo "  want exactly one removal call naming $cx, got $n: $(calls)" >&2; }
  grep -qxF "rm $cx" "$STUBDIR/calls.log" || { ok=0; echo "  the removal call is not plain rm <id>: $(calls)" >&2; }
  [[ "$OUT" == *"FAILED to delete container $cx"* ]] || { ok=0; echo "  no FAILED line: $OUT" >&2; }
  # the positional selector: an unknown name exits 2 and runs nothing
  local sel_rc=0
  bash "$THIS_SUITE" test_6785_no_such_case >/dev/null 2>&1 || sel_rc=$?
  [[ $sel_rc -eq 2 ]] || { ok=0; echo "  an unknown selector exited $sel_rc (want 2)" >&2; }
  if [[ $ok -eq 1 ]]; then log_pass "$name"; else log_fail "$name"; fi
}

main() {
  check_deps
  [[ -f "$SWEEP" ]] || { log_fail "$TEST_NAME: $SWEEP does not exist"; }
  if [[ $# -ge 1 ]]; then
    declare -F "$1" >/dev/null 2>&1 || { echo "unknown test function: $1" >&2; exit 2; }
    "$1"
    if [[ $FAILED -ne 0 ]]; then echo "=== $TEST_NAME: SELECTED TEST FAILED ($1) ===" >&2; exit 1; fi
    echo "=== $TEST_NAME: SELECTED TEST PASSED ($1) ==="
    exit 0
  fi
  test_4701_lie_mode_removes_exactly_owned
  test_4701_container_sharing_labels_with_its_image_is_the_rides_own
  test_4713_step_sweeps_every_ref
  test_4702_run_label_creation_time_boundaries
  test_4703_refused_refs
  test_4704_listids_refuses_on_its_own
  test_4705_test_context_requires_the_stub
  test_4706_suites_isolate_the_daemon
  test_4707_single_object_verbs_only
  test_4715_cap_of_fifty
  test_4716_dry_run_is_the_default
  test_4716_failed_listing_is_named
  test_4710_root_matrix
  test_4711_live_owner_is_kept
  test_4715_roots_cap
  test_4716_roots_dry_run
  test_4708_wrapper_derives_and_records
  test_4709_wrapper_to_sweep_seam
  test_4717_wrapper_exit_codes_and_ledger
  test_4714_worktree_cleanup_sub_step
  test_4718_companions
  test_4719_two_layers_under_mutation
  test_6784_running_containers_never_touched
  test_6785_container_started_after_inspection_survives
  echo ""
  if [[ $FAILED -eq 0 ]]; then
    echo "All tests passed!"
    exit 0
  fi
  echo "Some tests failed."
  exit 1
}

main "$@"
