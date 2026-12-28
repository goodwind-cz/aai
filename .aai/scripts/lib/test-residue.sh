# test-residue.sh — remove the container residue ONE test run provably
# created, and nothing else (CHANGE test-residue-safe-cleanup).
#
# POSIX sh, sourced (never executed) by .aai/scripts/aai-run-tests.sh.
#
# WHY THIS FILE IS SHAPED THE WAY IT IS. On 2026-11-19 an earlier draft of
# this cleanup removed objects from a LIST that one label filter produced. A
# mutation test dropped that filter and the run, which could reach the real
# Docker daemon, deleted every container, volume and network on the machine.
# So no single check here is trusted on its own:
#   1. the listing cannot be made without this run's id as a label filter,
#      and an empty or malformed id is a hard refusal, never "all" (B);
#   2. every listed object is re-inspected BY ID right before its removal and
#      removed only when its label equals the run id exactly AND it was
#      created at or after the recorded run start (A);
#   3. only single-object verbs exist: `rm <id>`, `rm -f <id>`, `volume rm
#      <name>`, `network rm <id>`; no prune, no --all, no compose (C). A
#      stopped container is removed with plain `rm` (the daemon refuses one
#      that started running after the inspection); a running one only with
#      `rm -f` and only when its run label cannot have come from its image
#      (aai_residue_container_verb); any other running container is skipped;
#   4. more than AAI_RESIDUE_CAP candidates removes nothing (D);
#   5. inside a test (AAI_RESIDUE_IN_TEST set) the CLI must be the AAI test
#      stub, recognised by the sentinel line in its first lines, or nothing
#      is called at all (E).
# Any doubt skips the object (reported with the reason) or refuses the whole
# cleanup. Nothing here ever decides the wrapper's exit code; the caller does.
#
# Return codes of aai_residue_cleanup:
#   0  done, or a no-op with a NOTE (no CLI, daemon not answering)
#   2  refused: run id or run start missing or malformed (nothing called)
#   3  refused: test context without the stub CLI (nothing called)
#   4  refused: more candidates than the cap (nothing deleted)
#
# Environment:
#   AAI_RESIDUE_DOCKER   the container CLI (default: docker)
#   AAI_RESIDUE_DRY_RUN  1 = report what would be deleted, delete nothing
#   AAI_RESIDUE_IN_TEST  set (and not 0) = test context, see 5 above

AAI_RESIDUE_CAP=25
AAI_RESIDUE_STUB_SENTINEL='AAI-RESIDUE-STUB-SENTINEL-v1'

aai_residue_say() {
  printf 'AAI-RESIDUE: %s\n' "$*" >&2
}

# aai_residue_runid_valid <id> — 0 only for aai-<10-digit epoch>-<pid>-<8 hex>.
aai_residue_runid_valid() {
  case "${1:-}" in
    '' | *[!a-z0-9-]*) return 1 ;;
  esac
  printf '%s\n' "$1" | grep -Eqx 'aai-[0-9]{10}-[0-9]{1,10}-[0-9a-f]{8}'
}

# aai_residue_runid_new — print a fresh run id.
aai_residue_runid_new() {
  rn_rand=$(od -An -N4 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
  case "$rn_rand" in
    [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) : ;;
    *) rn_rand=$(awk 'BEGIN { srand(); printf "%08x", int(rand() * 4294967295) }') ;;
  esac
  printf 'aai-%s-%s-%s\n' "$(date +%s)" "$$" "$rn_rand"
}

# aai_residue_epoch <RFC 3339 time> — print epoch seconds, or fail.
# Accepts 2026-11-19T13:22:22Z, fractional seconds, and a +hh:mm/-hh:mm offset.
aai_residue_epoch() {
  printf '%s\n' "${1:-}" | awk '
    function dfc(y, m, d,   era, yoe, mp, doy, doe) {
      if (m <= 2) y--
      era = int(y / 400); yoe = y - era * 400
      mp = (m > 2) ? m - 3 : m + 9
      doy = int((153 * mp + 2) / 5) + d - 1
      doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      return era * 146097 + doe - 719468
    }
    NR > 1 { bad = 1; exit }
    {
      if ($0 !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9](\.[0-9]+)?(Z|[+-][0-9][0-9]:[0-9][0-9])$/) { bad = 1; exit }
      y = substr($0, 1, 4) + 0; mo = substr($0, 6, 2) + 0; d = substr($0, 9, 2) + 0
      h = substr($0, 12, 2) + 0; mi = substr($0, 15, 2) + 0; s = substr($0, 18, 2) + 0
      if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s > 60) { bad = 1; exit }
      off = 0
      z = substr($0, length($0), 1)
      if (z != "Z") {
        tz = substr($0, length($0) - 5, 6)
        off = (substr(tz, 2, 2) * 3600) + (substr(tz, 5, 2) * 60)
        if (substr(tz, 1, 1) == "-") off = -off
      }
      printf "%d\n", dfc(y, mo, d) * 86400 + h * 3600 + mi * 60 + s - off
      ok = 1
    }
    END { if (bad || !ok) exit 1 }
  '
}

# aai_residue_guard — 0 outside a test; inside one, 0 only for the stub CLI.
aai_residue_guard() {
  case "${AAI_RESIDUE_IN_TEST:-0}" in
    '' | 0) return 0 ;;
  esac
  rg_path=$(command -v "$AAI_RESIDUE_DOCKER" 2>/dev/null) || rg_path=''
  if [ -f "$rg_path" ] && sed -n '1,5p' "$rg_path" 2>/dev/null | grep -qF "$AAI_RESIDUE_STUB_SENTINEL"; then
    return 0
  fi
  aai_residue_say "REFUSED - this cleanup runs inside a test (AAI_RESIDUE_IN_TEST=$AAI_RESIDUE_IN_TEST) and the container CLI '${rg_path:-$AAI_RESIDUE_DOCKER}' is not the AAI test stub; a test must never reach a real daemon. Nothing listed, nothing deleted."
  return 3
}

# aai_residue_list <kind> <run id> — the ONLY listing. It builds the label
# filter itself from a validated run id; there is no way to call it without
# one, and an empty or malformed id is refused before any CLI call.
aai_residue_list() {
  if ! aai_residue_runid_valid "${2:-}"; then
    aai_residue_say "REFUSED - listing ${1:-} objects needs this run's id as the label filter, got '${2:-}'; an empty or malformed id would list objects this run does not own."
    # On stdout too, so a caller can tell this refusal from a CLI that
    # itself exits 2 (a daemon error is a NOTE, never a refusal).
    echo 'AAI-RESIDUE-LIST-REFUSED'
    return 2
  fi
  rl_filter="label=aai.test.run=$2"
  case "$1" in
    container) "$AAI_RESIDUE_DOCKER" ps -a -q --no-trunc --filter "$rl_filter" ;;
    volume) "$AAI_RESIDUE_DOCKER" volume ls -q --filter "$rl_filter" ;;
    network) "$AAI_RESIDUE_DOCKER" network ls -q --no-trunc --filter "$rl_filter" ;;
    *)
      aai_residue_say "REFUSED - unknown object kind '${1:-}'."
      return 2
      ;;
  esac
}

# aai_residue_verify <kind> <id> <run id> <run start> — re-inspect ONE object
# by id. 0 = this run's (label equal, created at or after the start); else
# print the reason on stdout and return 1.
aai_residue_verify() {
  # Its own inputs too, not only the caller's: this check must hold even if
  # the run id or start a caller hands it is empty (a missing label inspects
  # as an empty string on real docker, which an empty id would equal).
  aai_residue_runid_valid "${3:-}" || { echo "no valid run id to compare the label with"; return 1; }
  case "${4:-}" in
    '' | *[!0-9]*) echo "no valid run start to compare the creation time with"; return 1 ;;
  esac
  case "$1" in
    container) rv_out=$("$AAI_RESIDUE_DOCKER" container inspect --format '{{index .Config.Labels "aai.test.run"}} {{json .Created}}' "$2" </dev/null 2>/dev/null) ;;
    volume) rv_out=$("$AAI_RESIDUE_DOCKER" volume inspect --format '{{index .Labels "aai.test.run"}} {{json .CreatedAt}}' "$2" </dev/null 2>/dev/null) ;;
    network) rv_out=$("$AAI_RESIDUE_DOCKER" network inspect --format '{{index .Labels "aai.test.run"}} {{json .Created}}' "$2" </dev/null 2>/dev/null) ;;
    *) echo "unknown kind"; return 1 ;;
  esac || { echo "inspect by id failed"; return 1; }
  case "$rv_out" in
    *'
'*) echo "inspect returned more than one line"; return 1 ;;
  esac
  # The creation time is the last field (JSON-quoted, no spaces); the label
  # is everything before it, so `<no value>` and a value with spaces stay whole.
  rv_label=${rv_out% *}
  rv_created=$(printf '%s' "${rv_out##* }" | tr -d '"')
  [ "$rv_label" = "$3" ] || { echo "label aai.test.run is '$rv_label', not this run's id"; return 1; }
  rv_epoch=$(aai_residue_epoch "$rv_created") || { echo "creation time '$rv_created' is unreadable"; return 1; }
  [ "$rv_epoch" -ge "$4" ] || { echo "created $rv_created, before this run started"; return 1; }
  return 0
}

# aai_residue_container_verb <id> <run id> — decide how ONE container that
# aai_residue_verify already accepted may be removed
# (fu-in-run-cleaner-rm-force-running). Prints `stopped` or `proven-running`
# and returns 0, or prints the reason to skip it and returns 1.
# A container inherits its image's labels, so a container someone starts by
# hand from an image this run built carries this run's label too. Image
# labels are fixed for an image id, so when the image does NOT carry the run
# id, the run id on the container was set when the container was created.
# Only then is a running container removed; otherwise it is skipped.
aai_residue_container_verb() {
  cv_out=$("$AAI_RESIDUE_DOCKER" container inspect --format '{{.State.Running}} {{.Image}}' "$1" </dev/null 2>/dev/null) || { echo "inspect of the running state failed"; return 1; }
  case "$cv_out" in
    *'
'*) echo "running state inspection returned more than one line"; return 1 ;;
  esac
  cv_running=${cv_out%% *}
  cv_image=${cv_out#* }
  case "$cv_running" in
    false) echo stopped; return 0 ;;
    true) : ;;
    *) echo "running state '$cv_running' is unreadable"; return 1 ;;
  esac
  if ! printf '%s\n' "$cv_image" | grep -Eqx '(sha256:)?[0-9a-f]{64}'; then
    echo "running, and its image id '$cv_image' is unreadable"
    return 1
  fi
  cv_img_label=$("$AAI_RESIDUE_DOCKER" image inspect --format '{{index .Config.Labels "aai.test.run"}}' "$cv_image" </dev/null 2>/dev/null) || { echo "running, and its image $cv_image could not be inspected"; return 1; }
  case "$cv_img_label" in
    *'
'*) echo "running, and the inspection of its image returned more than one line"; return 1 ;;
  esac
  if [ "$cv_img_label" = "$2" ]; then
    echo "running, and its image carries the same aai.test.run label, so the label may be inherited; not proven started by this run"
    return 1
  fi
  echo proven-running
  return 0
}

# aai_residue_rm <kind> <id> — the single-object removals; nothing else in
# this file mutates a daemon. `container` is a stopped container (plain rm),
# `container-running` one aai_residue_container_verb proved this run started.
aai_residue_rm() {
  case "$1" in
    container) "$AAI_RESIDUE_DOCKER" rm "$2" </dev/null >/dev/null 2>&1 ;;
    container-running) "$AAI_RESIDUE_DOCKER" rm -f "$2" </dev/null >/dev/null 2>&1 ;;
    volume) "$AAI_RESIDUE_DOCKER" volume rm "$2" </dev/null >/dev/null 2>&1 ;;
    network) "$AAI_RESIDUE_DOCKER" network rm "$2" </dev/null >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

# aai_residue_id_shape <kind> <id> — 0 when the listed token looks like an id
# of that kind (64 hex for containers and networks, a docker volume name).
aai_residue_id_shape() {
  case "$1" in
    container | network)
      printf '%s\n' "$2" | grep -Eqx '[0-9a-f]{64}' ;;
    volume)
      printf '%s\n' "$2" | grep -Eqx '[A-Za-z0-9][A-Za-z0-9_.-]*' ;;
    *) return 1 ;;
  esac
}

# aai_residue_cleanup <run id> <run start epoch> — see the header.
aai_residue_cleanup() {
  rc_id="${1:-}"
  rc_start="${2:-}"
  if ! aai_residue_runid_valid "$rc_id"; then
    aai_residue_say "REFUSED - run id '$rc_id' is empty or malformed; nothing listed, nothing deleted."
    return 2
  fi
  case "$rc_start" in
    '' | *[!0-9]*)
      aai_residue_say "REFUSED - run start '$rc_start' is not an epoch in seconds; nothing listed, nothing deleted."
      return 2
      ;;
  esac
  AAI_RESIDUE_DOCKER="${AAI_RESIDUE_DOCKER:-docker}"
  if ! command -v "$AAI_RESIDUE_DOCKER" >/dev/null 2>&1; then
    aai_residue_say "NOTE - no container CLI ($AAI_RESIDUE_DOCKER) found; no container residue to clean."
    return 0
  fi
  aai_residue_guard || return 3

  rc_cands=''
  rc_n=0
  for rc_kind in container volume network; do
    rc_list=$(aai_residue_list "$rc_kind" "$rc_id" 2>/dev/null)
    rc_st=$?
    if [ "$rc_st" -eq 2 ] && [ "$rc_list" = 'AAI-RESIDUE-LIST-REFUSED' ]; then
      aai_residue_say "REFUSED - the $rc_kind listing refused this run's id; nothing deleted."
      return 2
    fi
    if [ "$rc_st" -ne 0 ]; then
      aai_residue_say "NOTE - the container daemon did not answer the $rc_kind listing (exit $rc_st); nothing deleted."
      return 0
    fi
    while IFS= read -r rc_obj; do
      [ -n "$rc_obj" ] || continue
      rc_cands="$rc_cands$rc_kind $rc_obj
"
      rc_n=$((rc_n + 1))
    done <<EOF
$rc_list
EOF
  done

  if [ "$rc_n" -gt "$AAI_RESIDUE_CAP" ]; then
    aai_residue_say "REFUSED - $rc_n objects carry this run's label, more than the cap of $AAI_RESIDUE_CAP; nothing deleted. Inspect them by hand."
    return 4
  fi

  rc_del=0
  rc_skip=0
  rc_fail=0
  while IFS=' ' read -r rc_kind rc_obj <&3; do
    [ -n "$rc_kind" ] || continue
    if ! aai_residue_id_shape "$rc_kind" "$rc_obj"; then
      aai_residue_say "skipped $rc_kind '$rc_obj' - the listing returned something that is not an id"
      rc_skip=$((rc_skip + 1))
      continue
    fi
    if ! rc_why=$(aai_residue_verify "$rc_kind" "$rc_obj" "$rc_id" "$rc_start"); then
      aai_residue_say "skipped $rc_kind $rc_obj - $rc_why"
      rc_skip=$((rc_skip + 1))
      continue
    fi
    rc_verb=$rc_kind
    rc_note=''
    if [ "$rc_kind" = container ]; then
      if ! rc_state=$(aai_residue_container_verb "$rc_obj" "$rc_id"); then
        aai_residue_say "skipped container $rc_obj - $rc_state"
        rc_skip=$((rc_skip + 1))
        continue
      fi
      if [ "$rc_state" = proven-running ]; then
        rc_verb=container-running
        rc_note='; running, its run label was set when it was created'
      fi
    fi
    if [ "${AAI_RESIDUE_DRY_RUN:-0}" = "1" ]; then
      aai_residue_say "would delete $rc_kind $rc_obj (label and creation time match this run$rc_note)"
      rc_del=$((rc_del + 1))
      continue
    fi
    if aai_residue_rm "$rc_verb" "$rc_obj"; then
      aai_residue_say "deleted $rc_kind $rc_obj (label and creation time match this run$rc_note)"
      rc_del=$((rc_del + 1))
    else
      aai_residue_say "FAILED to delete $rc_kind $rc_obj"
      rc_fail=$((rc_fail + 1))
    fi
  done 3<<EOF
$rc_cands
EOF
  if [ "${AAI_RESIDUE_DRY_RUN:-0}" = "1" ]; then
    aai_residue_say "run $rc_id (dry run): would delete $rc_del, skipped $rc_skip"
  else
    aai_residue_say "run $rc_id: deleted $rc_del, skipped $rc_skip, failed $rc_fail"
  fi
  return 0
}

# ---------------------------------------------------------------------------
# RIDE REF, MARKER LINE 2 AND LEDGER (ride-cleanup-labelled-resources).
# A ride is the work item named by STATE current_focus.ref_id. The wrapper that
# owns a run derives the ref once, exports it as AAI_RIDE_REF, writes it as
# line 2 of the temp-root marker and appends one line to a local ledger that
# .aai/scripts/ride-sweep.mjs reads. Nothing here changes a return code of any
# function above or the wrapper's exit code.

# aai_residue_ride_valid <ref> — 0 for the state.mjs ref grammar (an id like
# CHANGE-0297 or a 3-53 character slug) that is not a YAML keyword.
aai_residue_ride_valid() {
  case "${1:-}" in
    '' | null | true | false | yes | off | *[!A-Za-z0-9-]*) return 1 ;;
  esac
  if grep -Eqx '[A-Z]+-[0-9]+' <<RIDE_EOF
$1
RIDE_EOF
  then
    return 0
  fi
  [ "${#1}" -ge 3 ] && [ "${#1}" -le 53 ] || return 1
  grep -Eqx '[a-z0-9]+(-[a-z0-9]+)*' <<RIDE_EOF
$1
RIDE_EOF
}

# aai_residue_ride_ref <project root> — print the ride ref: the inherited
# AAI_RIDE_REF when valid (one NOTE when a set value is malformed), else the
# current_focus.ref_id of <root>/docs/ai/STATE.yaml when valid; return 1 and
# print nothing when there is none.
aai_residue_ride_ref() {
  if [ -n "${AAI_RIDE_REF:-}" ]; then
    if aai_residue_ride_valid "$AAI_RIDE_REF"; then
      printf '%s\n' "$AAI_RIDE_REF"
      return 0
    fi
    aai_residue_say "NOTE - the inherited AAI_RIDE_REF is not a valid ride ref; it was ignored."
  fi
  rr_val=$(awk '
    { sub(/\r$/, "") }
    /^current_focus:/ { b = 1; next }
    b && /^[^ \t#]/ { exit }
    b && /^[ \t]+ref_id:/ {
      v = $0
      sub(/^[ \t]+ref_id:[ \t]*/, "", v)
      sub(/[ \t]*(#.*)?$/, "", v)
      gsub(/^["\047]|["\047]$/, "", v)
      print v
      exit
    }' "${1:-.}/docs/ai/STATE.yaml" 2>/dev/null) || rr_val=''
  aai_residue_ride_valid "$rr_val" || return 1
  printf '%s\n' "$rr_val"
}

# aai_residue_ride_json <value> <kind> — a JSON scalar: null unless the value
# passes its kind's check (run | owner | int | path).
aai_residue_ride_json() {
  rj_ok=0
  case "$2" in
    run | owner) aai_residue_runid_valid "$1" && rj_ok=1 ;;
    int) case "$1" in '' | *[!0-9]*) : ;; *) rj_ok=1 ;; esac ;;
    path) case "$1" in /?* ) case "$1" in *[!A-Za-z0-9/._-]*) : ;; *) rj_ok=1 ;; esac ;; esac ;;
  esac
  if [ "$rj_ok" -eq 1 ]; then
    case "$2" in
      int) printf '%s' "$1" ;;
      *) printf '"%s"' "$1" ;;
    esac
  else
    printf 'null'
  fi
}

# aai_residue_ride_record <ride> <run id> <run start> <owner id> <temp root>
#   <caller's AAI_RESIDUE_IN_TEST> <project root> — append one ledger line.
# Ledger: real mode <git common dir>/aai-ride/runs.jsonl, sandbox mode
# $AAI_RESIDUE_SANDBOX/aai-ride/runs.jsonl (only for a run that minted a run
# id), off: nothing. An unwritable ledger
# prints one NOTE; the return code is always 0.
aai_residue_ride_record() {
  aai_residue_ride_valid "${1:-}" || return 0
  [ -n "${2:-}" ] || [ -n "${5:-}" ] || return 0
  rl_mode=$(AAI_RESIDUE_IN_TEST="${6:-}" aai_residue_tree_mode)
  case "$rl_mode" in
    sandbox)
      # A sandbox ledger is for runs that minted a run id (AAI_TEST_DOCKER=1);
      # a root-only record would leave a file behind in every sandboxed run.
      [ -n "${2:-}" ] || return 0
      rl_dir="$AAI_RESIDUE_SANDBOX/aai-ride"
      ;;
    real)
      rl_common=$(git -C "${7:-.}" rev-parse --git-common-dir 2>/dev/null) || rl_common=''
      [ -n "$rl_common" ] || { aai_residue_say "NOTE - no git directory for the ride ledger; this run was not recorded."; return 0; }
      case "$rl_common" in /*) : ;; *) rl_common="${7:-.}/$rl_common" ;; esac
      rl_dir="$rl_common/aai-ride"
      ;;
    *) return 0 ;;
  esac
  rl_line=$(printf '{"ride":"%s","run":%s,"start":%s,"owner":%s,"root":%s,"at":"%s"}' \
    "$1" "$(aai_residue_ride_json "${2:-}" run)" "$(aai_residue_ride_json "${3:-}" int)" \
    "$(aai_residue_ride_json "${4:-}" owner)" "$(aai_residue_ride_json "${5:-}" path)" \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)")
  if ! { mkdir -p -- "$rl_dir" && printf '%s\n' "$rl_line" >> "$rl_dir/runs.jsonl"; } 2>/dev/null; then
    aai_residue_say "NOTE - the ride ledger $rl_dir/runs.jsonl is not writable; this run was not recorded."
  fi
  return 0
}

# ---------------------------------------------------------------------------
# RUN TEMP ROOT AND LEFTOVER PROCESSES (test-residue-files-and-processes).
# The wrapper that owns a run (no inherited AAI_TEST_OWNER) gives its command
# a private temp root, <base>/aai-tr-<8 hex>, holding a marker file, and the
# marker opened on descriptor 9. Afterwards it terminates the processes that
# still hold the marker on descriptor 9 and removes the root. The same rules
# as above: nothing is acted on from a listing alone. A process is re-checked
# by pid right before every signal (uid, start time, not an ancestor, still
# holding the marker on 9, same start time as first seen); the root is
# removed only when its exact name AND its marker prove this run made it.
# Temp entries outside the root are reported, never removed. Inside a test
# nothing runs unless the test names its sandbox (AAI_RESIDUE_SANDBOX); then
# the base must be the sandbox and only pids listed in <sandbox>/pids may be
# signalled. Return codes: 0 done or kept with a reason, 2 refused (bad id,
# start, base, root or marker; nothing touched), 4 refused (more candidates
# than the cap; nothing signalled).

AAI_RESIDUE_PROC_CAP=25

# aai_residue_tree_mode — real outside a test, sandbox inside a test that
# names a sandbox directory, off otherwise.
aai_residue_tree_mode() {
  case "${AAI_RESIDUE_IN_TEST:-0}" in
    '' | 0) echo real; return 0 ;;
  esac
  if [ -n "${AAI_RESIDUE_SANDBOX:-}" ] && [ -d "$AAI_RESIDUE_SANDBOX" ] && [ ! -L "$AAI_RESIDUE_SANDBOX" ]; then
    echo sandbox
  else
    echo off
  fi
}

# aai_residue_suffix <id> — the id's 8-hex tail.
aai_residue_suffix() { printf '%s\n' "${1##*-}"; }

# aai_residue_mtime <file> — modification time in epoch seconds.
aai_residue_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }

# aai_residue_is_home <path> — 0 when <path> is HOME, literally or as HOME's
# physical path (a symlinked home).
aai_residue_is_home() {
  [ -n "${HOME:-}" ] || return 1
  [ "$1" = "$HOME" ] && return 0
  ih_phys=$(cd "$HOME" 2>/dev/null && pwd -P) || return 1
  [ -n "$ih_phys" ] && [ "$1" = "$ih_phys" ]
}

# aai_residue_where — print what a pid is valid in: a container that shares the
# temp directory has its own pids. Linux: host name and pid namespace. Elsewhere
# the system name only (a Mac changes its host name with the network).
aai_residue_where() {
  wh_sys=$(uname -s 2>/dev/null) && [ -n "$wh_sys" ] || return 1
  if [ "$wh_sys" = Linux ]; then
    wh_ns=$(readlink /proc/self/ns/pid 2>/dev/null) && [ -n "$wh_ns" ] || return 1
    wh_sys="Linux:$(uname -n 2>/dev/null):$wh_ns"
  fi
  printf '%s\n' "$wh_sys" | tr ' ' '_'
}

# aai_residue_pid_start <pid> — start time of a process in epoch seconds (to
# about a second), or fail.
aai_residue_pid_start() {
  ps_raw=$(ps -o etime= -p "$1" 2>/dev/null | tr -d ' ')
  ps_el=$(aai_residue_etime_s "$ps_raw") || return 1
  printf '%s\n' "$(( $(date +%s) - ps_el ))"
}

# aai_residue_owner_record <pid> — "owner=<pid> <process start> <where>", or
# fail: a root without this line is never removed by a later run.
aai_residue_owner_record() {
  or_start=$(aai_residue_pid_start "$1") || return 1
  or_where=$(aai_residue_where) || return 1
  printf 'owner=%s %s %s\n' "$1" "$or_start" "$or_where"
}

# aai_residue_tmp_create <owner id> <start> <base> [<ride ref>] — make
# <base>/aai-tr-<tail> (mode 700, never an existing path) with its marker
# (line 1 "<owner id> <start>", line 2 "ride=<ref>" when a ref is given, then
# the owner record of aai_residue_owner_record when it can be read); print the
# root.
aai_residue_tmp_create() {
  aai_residue_runid_valid "${1:-}" || return 2
  case "${2:-}" in '' | *[!0-9]*) return 2 ;; esac
  # The same base rules the removal applies, so no root is made that the
  # cleanup would then refuse to remove: absolute, not /, not HOME, physical.
  case "${3:-}" in /?*) : ;; *) return 2 ;; esac
  ! aai_residue_is_home "$3" || return 2
  [ "$(cd "$3" 2>/dev/null && pwd -P)" = "$3" ] || return 2
  # Optional fourth argument: the ride ref, written as marker line 2.
  [ -z "${4:-}" ] || aai_residue_ride_valid "$4" || return 2
  tc_new="$3/aai-tr-$(aai_residue_suffix "$1")"
  (umask 077 && mkdir -- "$tc_new") 2>/dev/null || return 1
  tc_own=$(aai_residue_owner_record "$$") || tc_own=''
  if ! { printf '%s %s\n' "$1" "$2" && { [ -z "${4:-}" ] || printf 'ride=%s\n' "$4"; } && { [ -z "$tc_own" ] || printf '%s\n' "$tc_own"; }; } > "$tc_new/.aai-test-run"; then
    # roll back only what this call just made: the marker file and the empty root
    rm -f -- "$tc_new/.aai-test-run" 2>/dev/null
    rmdir -- "$tc_new" 2>/dev/null
    return 1
  fi
  printf '%s\n' "$tc_new"
}

# aai_residue_tmp_verify <id> <start> <base> <root> — 0 only when <root> is
# provably this run's; otherwise print the reason and return 1.
aai_residue_tmp_verify() {
  tv_id="${1:-}"
  tv_start="${2:-}"
  tv_base="${3:-}"
  tv_root="${4:-}"
  aai_residue_runid_valid "$tv_id" || { echo "no valid owner id"; return 1; }
  case "$tv_start" in '' | *[!0-9]*) echo "no valid run start"; return 1 ;; esac
  case "$tv_base" in /?*) : ;; *) echo "base '$tv_base' is not an absolute path other than /"; return 1 ;; esac
  ! aai_residue_is_home "$tv_base" || { echo "base '$tv_base' is HOME"; return 1; }
  [ "$(cd "$tv_base" 2>/dev/null && pwd -P)" = "$tv_base" ] || { echo "base '$tv_base' is not its own physical path"; return 1; }
  if [ "$(aai_residue_tree_mode)" = sandbox ]; then
    [ "$(cd "$AAI_RESIDUE_SANDBOX" 2>/dev/null && pwd -P)" = "$tv_base" ] || { echo "base '$tv_base' is not the test sandbox"; return 1; }
  fi
  tv_want="$tv_base/aai-tr-$(aai_residue_suffix "$tv_id")"
  [ "$tv_root" = "$tv_want" ] || { echo "'$tv_root' is not $tv_want"; return 1; } # layer:name
  [ ! -L "$tv_root" ] || { echo "'$tv_root' is a symlink"; return 1; }
  [ -d "$tv_root" ] || { echo "'$tv_root' is not a directory"; return 1; }
  tv_uid=$(ls -ldn -- "$tv_root" 2>/dev/null | awk '{ print $3 }')
  [ "$tv_uid" = "$(id -u)" ] || { echo "'$tv_root' is owned by uid '$tv_uid'"; return 1; }
  tv_mark="$tv_root/.aai-test-run"
  { [ -f "$tv_mark" ] && [ ! -L "$tv_mark" ]; } || { echo "no regular marker file in '$tv_root'"; return 1; }
  tv_line=$(sed -n '1p' "$tv_mark" 2>/dev/null)
  [ "$tv_line" = "$tv_id $tv_start" ] || { echo "the marker names '$tv_line', not this run"; return 1; } # layer:marker
  tv_mt=$(aai_residue_mtime "$tv_mark")
  case "$tv_mt" in '' | *[!0-9]*) echo "the marker's time is unreadable"; return 1 ;; esac
  [ "$tv_mt" -ge "$tv_start" ] || { echo "the marker is older than the run start"; return 1; }
  return 0
}

# aai_residue_tmp_outside <base> <root> — one NOTE naming the temp entries made
# in <base> after the marker, outside the root (and outside any aai-tr- root).
aai_residue_tmp_outside() {
  if ! to_out=$(find "$1" -mindepth 1 -maxdepth 1 -user "$(id -u)" -newer "$2/.aai-test-run" ! -name 'aai-tr-*' -print 2>/dev/null); then
    aai_residue_say "NOTE - the scan of $1 for temp entries made outside this run's root did not complete; some may be unreported."
    return 0
  fi
  [ -n "$to_out" ] || return 0
  to_n=$(printf '%s\n' "$to_out" | awk 'END { print NR }')
  to_names=$(printf '%s\n' "$to_out" | awk -F/ 'NR <= 5 { printf "%s%s", (NR > 1 ? ", " : ""), $NF }')
  aai_residue_say "NOTE - $to_n temp entr$( [ "$to_n" -eq 1 ] && echo y || echo ies) in $1 changed since this run started (by this run or any other process), outside its temp root, not removed: $to_names"
}

# aai_residue_dir_identity <dir> — print "<device> <inode>" of a directory that
# is not a symlink; fail otherwise.
aai_residue_dir_identity() {
  [ -d "${1:-}" ] && [ ! -L "$1" ] || return 1
  di_out=$(stat -c '%d %i' -- "$1" 2>/dev/null) || di_out=$(stat -f '%d %i' -- "$1" 2>/dev/null) || return 1
  case "$di_out" in
    [0-9]*' '[0-9]*) printf '%s\n' "$di_out" ;;
    *) return 1 ;;
  esac
}

# aai_residue_file_identity <file> — print "<device> <inode>" of a regular
# file that is not a symlink; fail otherwise.
aai_residue_file_identity() {
  [ -f "${1:-}" ] && [ ! -L "$1" ] || return 1
  fi_out=$(stat -c '%d %i' -- "$1" 2>/dev/null) || fi_out=$(stat -f '%d %i' -- "$1" 2>/dev/null) || return 1
  case "$fi_out" in
    [0-9]*' '[0-9]*) printf '%s\n' "$fi_out" ;;
    *) return 1 ;;
  esac
}

# aai_residue_tmp_mount_free <root> — 0 only when every probe below ran to
# completion AND none shows a mount at or below <root>; otherwise print the
# reason and return 1 (the caller keeps the root). rm -rf would descend into a
# filesystem mounted inside the root (a test's disk image or bind mount) and
# delete data this run never made. Fail closed by construction: each probe's
# own exit status is checked, and the comparisons are made in the shell, so a
# missing or failing helper can only ever keep the root.
#   1. `find <root>` and `find <root> -xdev` both exit 0, list something, and
#      list exactly the same entries (a shorter -xdev walk = another device);
#   2. `mount` exits 0 with a non-empty table that names no mount point at
#      <root> or under <root>/ (a same-device bind mount keeps the device).
aai_residue_tmp_mount_free() {
  mf_root="${1:-}"
  [ -n "$mf_root" ] || { echo "no root given"; return 1; }
  mf_all=$(find "$mf_root" 2>/dev/null) || { echo "its find walk did not complete"; return 1; }
  mf_one=$(find "$mf_root" -xdev 2>/dev/null) || { echo "its find -xdev walk did not complete"; return 1; }
  [ -n "$mf_all" ] || { echo "its find walk listed nothing"; return 1; }
  [ "$mf_all" = "$mf_one" ] || { echo "another filesystem is mounted inside it"; return 1; }
  aai_residue_tmp_table_free "$mf_root"
}

# aai_residue_tmp_table_free <root> — probe 2 alone.
aai_residue_tmp_table_free() {
  mf_tab=$(mount 2>/dev/null) || { echo "the mount table could not be read"; return 1; }
  [ -n "$mf_tab" ] || { echo "the mount table could not be read (empty)"; return 1; }
  case "$mf_tab" in
    *" on $1 "* | *" on $1/"*) echo "the mount table lists a mount at or inside it"; return 1 ;;
  esac
  return 0
}

# aai_residue_tmp_cleanup <id> <start> <base> <root> [<root pin> <marker pin>
# [quiet]] — report what lies outside the root (not with "quiet"), then remove
# the root when aai_residue_tmp_verify proves it.
aai_residue_tmp_cleanup() {
  if ! aai_residue_runid_valid "${1:-}"; then
    aai_residue_say "REFUSED - owner id '${1:-}' is empty or malformed; no temp root removed."
    return 2
  fi
  case "${2:-}" in
    '' | *[!0-9]*) aai_residue_say "REFUSED - run start '${2:-}' is not an epoch in seconds; no temp root removed."; return 2 ;;
  esac
  if [ -z "${3:-}" ] || [ -z "${4:-}" ]; then
    aai_residue_say "REFUSED - empty temp base or root; nothing removed."
    return 2
  fi
  [ "$(aai_residue_tree_mode)" != off ] || return 0
  tc_base="$3"
  tc_root="$4"
  # Pin the directory's identity (device and inode) before any check, so the
  # removal can prove it acts on the very directory the checks inspected.
  tc_pin=$(aai_residue_dir_identity "$tc_root") || tc_pin=''
  # The wrapper pins the root and its marker when it creates them, before the
  # command runs (arguments 5 and 6): a root that is no longer that directory,
  # or whose marker is no longer that file, is not this run's root at all.
  if [ -n "${5:-}" ] && [ "$tc_pin" != "$5" ]; then
    aai_residue_say "kept $tc_root - the directory at the root's path is not the root created for this run (identity differs); left as is"
    return 0
  fi
  if [ -n "${6:-}" ] && [ "$(aai_residue_file_identity "$tc_root/.aai-test-run")" != "$6" ]; then
    aai_residue_say "kept $tc_root - its marker is not the marker created for this run (identity differs); left as is"
    return 0
  fi
  if ! tc_why=$(aai_residue_tmp_verify "$1" "$2" "$tc_base" "$tc_root"); then
    aai_residue_say "kept temp root $tc_root - $tc_why"
    return 0
  fi
  [ "${7:-}" = quiet ] || aai_residue_tmp_outside "$tc_base" "$tc_root"
  # A test that was killed can leave a directory it had closed to itself: open
  # it, or neither the walk below nor the removal gets through. Not with a mount
  # in the root: its files are not this run's.
  find "$tc_root" >/dev/null 2>&1 || ! aai_residue_tmp_table_free "$tc_root" >/dev/null || find "$tc_root" -xdev -type d ! -perm -700 -exec chmod u+rwx {} \; 2>/dev/null
  if ! tc_why=$(aai_residue_tmp_mount_free "$tc_root"); then
    aai_residue_say "kept temp root $tc_root - $tc_why; unmount it if a mount is there and remove the root by hand"
    return 0
  fi
  if [ -z "$tc_pin" ]; then
    aai_residue_say "kept temp root $tc_root - its identity (device and inode) could not be read"
    return 0
  fi
  if [ "${AAI_RESIDUE_DRY_RUN:-0}" = "1" ]; then
    aai_residue_say "would delete temp root $tc_root (name and marker match this run)"
    return 0
  fi
  # Move the root to a fresh name (an atomic rename in the same directory),
  # probe it again, then delete THROUGH THE PINNED DIRECTORY: a subshell
  # changes into it (its working directory is that inode from then on, whatever
  # happens to the names), re-reads the identity of "." and the marker, and
  # removes the entries by relative name. Only the then-empty directory is
  # removed by name, with rmdir, which can never remove a non-empty directory.
  # A directory swapped into either name while the checks ran is never
  # emptied. The pid-only fresh name is not a secret; the pinned working
  # directory is what holds (a same-uid process can of course still move
  # entries of this run's own root around inside it).
  tc_q="$tc_root.removing.$$"
  if [ -e "$tc_q" ] || [ -L "$tc_q" ] || ! mv -- "$tc_root" "$tc_q" 2>/dev/null; then
    aai_residue_say "kept temp root $tc_root - it could not be moved aside for a pinned removal"
    return 0
  fi
  if ! tc_why=$(aai_residue_tmp_mount_free "$tc_q"); then
    aai_residue_say "kept $tc_q - $tc_why; unmount it if a mount is there and remove it by hand"
    return 0
  fi
  tc_out=$(
    cd -P -- "$tc_q" 2>/dev/null || { echo "it could not be entered"; exit 1; }
    [ "$(aai_residue_dir_identity .)" = "$tc_pin" ] || { echo "the directory at its path changed while it was checked (identity differs)"; exit 1; }
    [ "$(sed -n '1p' .aai-test-run 2>/dev/null)" = "$1 $2" ] || { echo "the directory at its path changed while it was checked (marker differs)"; exit 1; }
    # The deletion itself refuses to cross into a filesystem mounted after
    # the probes: find -xdev pins the device of "." and never descends into
    # another one (a mount point is visited, not entered, and cannot be
    # removed while mounted); find never follows a symlink.
    # The marker goes last: a removal that is killed half way leaves a root the
    # next run can still prove (aai_residue_stale_sweep).
    { find . -xdev -mindepth 1 ! -path ./.aai-test-run -delete && rm -f -- .aai-test-run; } 2>/dev/null || { echo "its pinned removal did not complete (find -delete failed; a mount point or an unremovable entry is left)"; exit 1; }
    echo ok
  )
  if [ "$tc_out" != ok ]; then
    aai_residue_say "kept $tc_q - ${tc_out:-its pinned removal did not run}"
    return 0
  fi
  # The emptied root is removed by name only while that name is still the
  # pinned directory; otherwise the name is left alone (the verified root,
  # empty, stays wherever it was moved).
  if [ "$(aai_residue_dir_identity "$tc_q")" != "$tc_pin" ]; then
    aai_residue_say "kept $tc_q - it changed before its final removal (identity differs); left as is"
    return 0
  fi
  rmdir -- "$tc_q" 2>/dev/null || aai_residue_say "FAILED to delete temp root $tc_q (not empty after the pinned removal)"
  return 0
}

# --- ROOTS OF KILLED RUNS (test-temp-leftovers) ------------------------------
# A killed run cannot remove its root, so the next run does. Other runs work in
# the same directory at the same time, so a root goes only when all of this is
# proven: the exact name, a real directory of this user, a complete owner
# record made in this pid space, an owner process that ended, and no process
# with an open file or a working directory in it. Every doubt keeps the root.
AAI_RESIDUE_STALE_MAX=25

# aai_residue_owner_ended <marker> — 0 when the marker's owner process ended.
aai_residue_owner_ended() {
  oe_id=$(sed -n '1s/ .*//p' "$1" 2>/dev/null)
  aai_residue_runid_valid "$oe_id" || return 1
  oe_line=$(sed -n 's/^owner=//p' "$1" 2>/dev/null)
  printf '%s\n' "$oe_line" | awk 'NR > 1 || !/^[1-9][0-9]* [1-9][0-9]* [^ ]+$/ { exit 1 }' || return 1
  oe_pid=${oe_line%% *}
  oe_rest=${oe_line#* }
  oe_start=${oe_rest%% *}
  [ "${oe_rest#* }" = "$(aai_residue_where)" ] || return 1
  oe_mid=${oe_id#aai-*-}
  [ "${oe_mid%%-*}" = "$oe_pid" ] || return 1
  # Prove that ps answers here before its silence is read as "ended".
  [ "$(ps -o pid= -p "$$" 2>/dev/null | tr -d ' ')" = "$$" ] || return 1
  oe_seen=$(ps -o pid= -p "$oe_pid" 2>/dev/null | tr -d ' ')
  [ -n "$oe_seen" ] || return 0
  # The pid lives. It is another process only when it started clearly later.
  oe_now=$(aai_residue_pid_start "$oe_pid") || return 1
  [ "$oe_now" -gt "$((oe_start + 120))" ]
}

# aai_residue_open_names <base> — every path the processes of this user have
# open or work in. The listing itself works in <base>, so a complete listing
# names <base>; one that does not is a failure. 20 seconds at most.
aai_residue_open_names() {
  on_lsof="${AAI_RESIDUE_LSOF:-lsof}"
  command -v "$on_lsof" >/dev/null 2>&1 || return 1
  if command -v perl >/dev/null 2>&1; then
    on_out=$(cd "$1" 2>/dev/null && perl -e 'alarm 20; exec @ARGV or exit 127' "$on_lsof" -n -P -w -u "$(id -u)" -F n 2>/dev/null)
  elif command -v timeout >/dev/null 2>&1; then
    on_out=$(cd "$1" 2>/dev/null && timeout 20 "$on_lsof" -n -P -w -u "$(id -u)" -F n 2>/dev/null)
  else
    return 1
  fi || return 1
  printf '%s\n' "$on_out" | awk -v d="n$1" '$0 == d { f = 1 } END { exit !f }' || return 1
  printf '%s\n' "$on_out"
}

# aai_residue_stale_sweep <base> — remove the roots of ended runs in <base>.
aai_residue_stale_sweep() {
  [ "$(aai_residue_tree_mode)" != off ] || return 0
  case "${1:-}" in /?*) : ;; *) return 0 ;; esac
  ss_open=''
  ss_n=0
  ss_gone=0
  for ss_dir in "$1"/aai-tr-*; do
    ss_name=${ss_dir##*/}
    printf '%s\n' "$ss_name" | grep -Eqx 'aai-tr-[0-9a-f]{8}(\.removing\.[1-9][0-9]*)?' || continue
    [ -d "$ss_dir" ] && [ ! -L "$ss_dir" ] || continue
    ss_mark="$ss_dir/.aai-test-run"
    aai_residue_marker_ok "$ss_mark" || continue
    aai_residue_owner_ended "$ss_mark" || continue
    ss_root="$1/${ss_name%%.*}"
    if [ "$ss_dir" != "$ss_root" ]; then
      # A removal that was cut short: only when the remover is gone too.
      [ -z "$(ps -o pid= -p "${ss_name##*.}" 2>/dev/null | tr -d ' ')" ] || continue
      [ ! -e "$ss_root" ] && [ ! -L "$ss_root" ] || continue
    fi
    [ "$ss_n" -lt "$AAI_RESIDUE_STALE_MAX" ] || break
    ss_n=$((ss_n + 1))
    if [ -z "$ss_open" ]; then
      if ! ss_open=$(aai_residue_open_names "$1"); then
        aai_residue_say "NOTE - which files are in use could not be listed (lsof); temp roots of ended runs in $1 were kept."
        return 0
      fi
    fi
    if printf '%s\n' "$ss_open" | awk -v d="n$ss_dir" '$0 == d || index($0, d "/") == 1 { f = 1 } END { exit !f }'; then
      continue
    fi
    [ "$ss_dir" = "$ss_root" ] || mv -- "$ss_dir" "$ss_root" 2>/dev/null || continue
    ss_line=$(sed -n '1p' "$ss_root/.aai-test-run" 2>/dev/null)
    # A removal says nothing. A message about a root that is no longer there
    # only means that another run swept it at the same time.
    ss_msg=$(aai_residue_tmp_cleanup "${ss_line%% *}" "${ss_line#* }" "$1" "$ss_root" "" "" quiet 2>&1)
    if [ -z "$ss_msg" ]; then
      ss_gone=$((ss_gone + 1))
    elif [ -e "$ss_root" ] || [ -e "$ss_root.removing.$$" ]; then
      printf '%s\n' "$ss_msg" >&2
    fi
  done
  [ "$ss_gone" -eq 0 ] || aai_residue_say "removed $ss_gone temp root$( [ "$ss_gone" -eq 1 ] || echo s) of ended runs in $1"
  return 0
}

# aai_residue_ancestors — this shell's pid and every ancestor's, space-separated.
aai_residue_ancestors() {
  an_p=$$
  an_out=" $$ "
  while [ -n "$an_p" ] && [ "$an_p" -gt 1 ]; do
    an_p=$(ps -o ppid= -p "$an_p" 2>/dev/null | tr -d ' ')
    case "$an_p" in '' | *[!0-9]*) break ;; esac
    an_out="$an_out$an_p "
  done
  printf '%s\n' "$an_out"
}

# aai_residue_etime_s <[[dd-]hh:]mm:ss> — elapsed seconds, or fail (no
# output) for anything that is not exactly that grammar with hh 0-23, mm and
# ss 0-59. A blank or shifted ps field must never read as 0 seconds.
aai_residue_etime_s() {
  [ -n "${1:-}" ] || return 1
  printf '%s\n' "$1" | awk '
    NR > 1 { exit 1 }
    $0 !~ /^([0-9]+-)?([0-9][0-9]?:)?[0-9][0-9]?:[0-9][0-9]$/ { exit 1 }
    {
      s = $0; d = 0; hasd = 0
      if (index(s, "-")) { split(s, a, "-"); d = a[1] + 0; s = a[2]; hasd = 1 }
      n = split(s, b, ":")
      if (hasd && n != 3) exit 1
      if (n == 3) { h = b[1] + 0; m = b[2] + 0; x = b[3] + 0 } else { h = 0; m = b[1] + 0; x = b[2] + 0 }
      if (h > 23 || m > 59 || x > 59) exit 1
      printf "%d\n", d * 86400 + h * 3600 + m * 60 + x
    }'
}

# aai_residue_marker_ok <marker> — 0 for an existing regular .aai-test-run
# file under an absolute path.
aai_residue_marker_ok() {
  case "${1:-}" in
    /*/.aai-test-run) [ -f "$1" ] && [ ! -L "$1" ] ;;
    *) return 1 ;;
  esac
}

# aai_residue_proc_list <marker> — the ONLY process listing: pids holding the
# marker open on descriptor 9. No marker, no listing (never "every process").
aai_residue_proc_list() {
  if ! aai_residue_marker_ok "${1:-}"; then
    aai_residue_say "REFUSED - listing processes needs this run's marker file, got '${1:-}'; nothing listed."
    echo 'AAI-RESIDUE-LIST-REFUSED'
    return 2
  fi
  # The listing is trusted only whole. lsof exits 1 both for "nothing found"
  # and for an error whose warning -w hides, so "nothing found" is made
  # impossible: the listing runs in a subshell that itself holds the marker on
  # descriptor 9 (a positive control). Only exit 0 with at least one pid record
  # and nothing but pid (p) and descriptor (f) records is a complete listing;
  # anything else means the listing failed and nothing is signalled. The
  # control (and lsof itself) are gone once the subshell returns; the cleanup
  # drops pids that no longer exist.
  pl_out=$(
    exec 9<"$1" || { echo "the marker could not be opened for the control"; exit 97; }
    "$AAI_RESIDUE_LSOF" -a -d 9 -F p -w -- "$1" 2>&1
  )
  pl_rc=$?
  pl_bad=$(printf '%s\n' "$pl_out" | sed -n '/^p[0-9][0-9]*$/d; /^f[0-9][0-9]*$/d; /^$/d; p' | sed -n '1p')
  pl_pids=$(printf '%s\n' "$pl_out" | sed -n 's/^p\([0-9][0-9]*\)$/\1/p')
  if [ "$pl_rc" -ne 0 ] || [ -n "$pl_bad" ] || [ -z "$pl_pids" ]; then
    echo "AAI-RESIDUE-LIST-FAILED exit $pl_rc: ${pl_bad:-no pid record, not even the control}"
    return 3
  fi
  printf '%s\n' "$pl_pids"
}

# aai_residue_proc_verify <pid> <marker> <start> — re-check ONE process. 0 =
# this run's: print its start time (the identity a signal re-compares); else
# print the reason and return 1.
aai_residue_proc_verify() {
  pv_pid="${1:-}"
  case "$pv_pid" in '' | *[!0-9]* | 0 | 1) echo "pid '$pv_pid' is not a process this run can own"; return 1 ;; esac
  case "${3:-}" in '' | *[!0-9]*) echo "no valid run start"; return 1 ;; esac
  pv_excl=$(aai_residue_ancestors)
  case " $pv_excl " in *" $pv_pid "*) echo "is this wrapper or one of its ancestors"; return 1 ;; esac
  pv_m="${2:-}"
  pv_st="${3:-}"
  # One field per ps call, so a column that comes back blank (the mid-fork
  # shift of CHANGE-0050) cannot slide another field into its place; each
  # field is then checked against its own grammar, and any malformed sample
  # leaves the process unverified (never signalled).
  kill -0 "$pv_pid" 2>/dev/null || { echo "is gone"; return 1; }
  pv_uid=$(ps -o uid= -p "$pv_pid" 2>/dev/null | tr -d ' ')
  pv_etr=$(ps -o etime= -p "$pv_pid" 2>/dev/null | tr -d ' ')
  pv_ident=$(ps -o lstart= -p "$pv_pid" 2>/dev/null | sed 's/^ *//; s/ *$//; s/  */ /g')
  case "$pv_uid" in '' | *[!0-9]*) echo "its ps sample is unreadable (uid '$pv_uid')"; return 1 ;; esac
  pv_et=$(aai_residue_etime_s "$pv_etr") || { echo "its ps sample is unreadable (elapsed time '$pv_etr')"; return 1; }
  printf '%s\n' "$pv_ident" | grep -Eqx '[A-Z][a-z]{2} [A-Z][a-z]{2} [0-9]{1,2} [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4}' \
    || { echo "its ps sample is unreadable (start time '$pv_ident')"; return 1; }
  [ "$pv_uid" = "$(id -u)" ] || { echo "belongs to uid $pv_uid"; return 1; }
  [ $(( $(date +%s) - pv_et )) -ge $(( pv_st - 1 )) ] || { echo "started before this run"; return 1; }
  if [ "$(aai_residue_tree_mode)" = sandbox ]; then
    grep -qx "$pv_pid" "$AAI_RESIDUE_SANDBOX/pids" 2>/dev/null || { echo "is not listed in the test sandbox"; return 1; }
  fi
  # The per-process check counts only when lsof itself completed (exit 0).
  pv_fd=$("$AAI_RESIDUE_LSOF" -a -p "$pv_pid" -d 9 -F f -- "$pv_m" 2>/dev/null) || { echo "its lsof ownership check did not complete or found no marker"; return 1; }
  printf '%s\n' "$pv_fd" | grep -qx 'f9' || { echo "does not hold this run's marker on descriptor 9"; return 1; }
  printf '%s\n' "$pv_ident"
}

# aai_residue_proc_signal <pid> <TERM|KILL> <marker> <start> <identity> —
# re-check, then signal that one pid if its identity is unchanged.
aai_residue_proc_signal() {
  ps_now=$(aai_residue_proc_verify "$1" "$3" "$4") || { echo "$ps_now"; return 1; }
  [ "$ps_now" = "${5:-}" ] || { echo "its start time changed (pid reused)"; return 1; }
  case "$2" in TERM | KILL) : ;; *) echo "unknown signal '$2'"; return 1 ;; esac
  kill -s "$2" "$1" 2>/dev/null || { echo "kill -s $2 failed"; return 1; }
  return 0
}

# aai_residue_proc_cleanup <id> <start> <marker> — terminate the processes
# that still hold this run's marker on descriptor 9.
aai_residue_proc_cleanup() {
  if ! aai_residue_runid_valid "${1:-}"; then
    aai_residue_say "REFUSED - owner id '${1:-}' is empty or malformed; no process signalled."
    return 2
  fi
  case "${2:-}" in
    '' | *[!0-9]*) aai_residue_say "REFUSED - run start '${2:-}' is not an epoch in seconds; no process signalled."; return 2 ;;
  esac
  [ "$(aai_residue_tree_mode)" != off ] || return 0
  if ! aai_residue_marker_ok "${3:-}"; then
    aai_residue_say "REFUSED - listing processes needs this run's marker file, got '${3:-}'; no process signalled."
    return 2
  fi
  pc_line=$(sed -n '1p' "$3" 2>/dev/null)
  if [ "${pc_line%% *}" != "$1" ]; then
    aai_residue_say "REFUSED - the marker '$3' names '${pc_line%% *}', not this run; no process signalled."
    return 2
  fi
  AAI_RESIDUE_LSOF="${AAI_RESIDUE_LSOF:-lsof}"
  # No lsof is a constant of the machine, not news about this run: silent
  # (docs/TECHNOLOGY.md says the process check needs lsof).
  command -v "$AAI_RESIDUE_LSOF" >/dev/null 2>&1 || return 0
  pc_list=$(aai_residue_proc_list "$3")
  case "$pc_list" in *AAI-RESIDUE-LIST-REFUSED*) return 2 ;; esac
  case "$pc_list" in
    *AAI-RESIDUE-LIST-FAILED*)
      aai_residue_say "NOTE - the lsof listing failed (${pc_list#*AAI-RESIDUE-LIST-FAILED }); leftover processes of this run were not checked and none was signalled."
      return 0
      ;;
  esac
  # The listing's own control and lsof are gone by now: keep only live pids.
  pc_live=''
  for pc_pid in $pc_list; do kill -0 "$pc_pid" 2>/dev/null && pc_live="$pc_live $pc_pid"; done
  pc_list=$pc_live
  pc_n=0
  for pc_pid in $pc_list; do pc_n=$((pc_n + 1)); done
  [ "$pc_n" -gt 0 ] || return 0
  if [ "$pc_n" -gt "$AAI_RESIDUE_PROC_CAP" ]; then
    aai_residue_say "REFUSED - $pc_n processes hold this run's marker, more than the cap of $AAI_RESIDUE_PROC_CAP; none signalled. Inspect them by hand."
    return 4
  fi
  pc_sent=''
  for pc_pid in $pc_list; do
    if ! pc_id=$(aai_residue_proc_verify "$pc_pid" "$3" "$2"); then
      aai_residue_say "skipped process $pc_pid - $pc_id"
      continue
    fi
    pc_cmd=$(ps -o comm= -p "$pc_pid" 2>/dev/null)
    if [ "${AAI_RESIDUE_DRY_RUN:-0}" = "1" ]; then
      aai_residue_say "would terminate process $pc_pid ($pc_cmd), left by this run"
      continue
    fi
    if pc_why=$(aai_residue_proc_signal "$pc_pid" TERM "$3" "$2" "$pc_id"); then
      aai_residue_say "terminated process $pc_pid ($pc_cmd), left by this run"
      pc_sent="$pc_sent$pc_pid $pc_id
"
    else
      aai_residue_say "skipped process $pc_pid - $pc_why"
    fi
  done
  [ -n "$pc_sent" ] || return 0
  # TERM first; whatever still runs after two seconds gets KILL, re-checked first.
  pc_i=0
  while [ "$pc_i" -lt 20 ]; do
    pc_alive=0
    for pc_pid in $(printf '%s' "$pc_sent" | awk '{ print $1 }'); do kill -0 "$pc_pid" 2>/dev/null && pc_alive=1; done
    [ "$pc_alive" -eq 1 ] || return 0
    sleep 0.1 2>/dev/null || sleep 1
    pc_i=$((pc_i + 1))
  done
  printf '%s' "$pc_sent" | while read -r pc_pid pc_id; do
    [ -n "$pc_pid" ] || continue
    kill -0 "$pc_pid" 2>/dev/null || continue
    if pc_why=$(aai_residue_proc_signal "$pc_pid" KILL "$3" "$2" "$pc_id"); then
      aai_residue_say "killed process $pc_pid, which ignored TERM"
    else
      aai_residue_say "skipped KILL of process $pc_pid - $pc_why"
    fi
  done
  return 0
}
