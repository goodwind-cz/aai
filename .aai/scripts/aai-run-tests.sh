#!/bin/sh
#
# aai-run-tests.sh — run a test/build command inside its own killable process
# group, with an inline timeout watchdog, guaranteeing that no descendant of the
# command can outlive this call (SPEC-0009 / ISSUE-0002 fix #1).
#
# Usage (canonical invocation, CHANGE-0139 - run from the repository root):
#   bash .aai/scripts/aai-run-tests.sh <command> [args...]
#
#   Run it from the repository root; when elsewhere, cd to the repo root
#   first - never rewrite the script path relative to the current directory,
#   and never invoke bash.exe, sh, or wsl directly for test runs - the
#   dispatcher layer owns interpreter routing (Windows enters through
#   aai-run-tests.ps1, which delegates here).
#
# Contract (SPEC-0009 D2):
#   - Starts a NEW process group (set -m) so the command and ALL its descendants
#     share one killable process-group id (pgid == the command's pid).
#   - Runs the command as that group leader in the background.
#   - Arms an inline watchdog (macOS has no GNU `timeout`): after
#     AAI_TEST_TIMEOUT seconds (default 3000) it TERMs the whole group.
#   - Waits for the command and records its REAL exit status.
#   - On EVERY exit path (success / failure / timeout) it ALWAYS sends TERM then,
#     after a short grace, KILL to the whole group — reaping hung descendants
#     (vitest fork workers, esbuild) so a leaky child that backgrounds work and
#     exits 0 still leaves NO survivor.
#   - Exits with the command's real exit code on normal completion, or 124
#     (GNU-timeout convention) when the watchdog fired — so the loop can tell a
#     hung run from an ordinary test failure. A fired watchdog also prints ONE
#     line to stderr naming the elapsed limit and the AAI_TEST_TIMEOUT override
#     (Spec-AC-08) — 124 alone never said what ceiling was hit or how to raise
#     it.
#
# Environment:
#   AAI_TEST_TIMEOUT  timeout in seconds (default 3000; non-integer or <=0 ->
#                     3000). Raised from the old 300s default
#                     (fu-sweep-dies-at-wrapper-default, Spec-AC-08): a real
#                     93-suite sweep at width 8 measures ~835s-1632s end to
#                     end, well past the old ceiling, and used to need this
#                     override set by hand on every invocation just to
#                     complete instead of exiting 124.
#   AAI_UNAME         test-only override for the `uname -s` probe below
#                      (SPEC-0046 Spec-AC-05); unset on macOS/Linux in normal
#                      use — this file's behavior there is UNCHANGED.
#   AAI_PROC_ROOT     test-only override for the /proc root the MSYS branch reads
#                      `<pid>/winpid` from (ci-windows-leg-waits-and-ps1-path-filter
#                      Spec-AC-01); unset in normal use - /proc.
#   AAI_SHIPPING_WRITE_FATAL=1  opt-in teeth (D5,
#                      spec-adhoc-probes-unisolated-report-only): unset (the
#                      default), an ad-hoc command that dirties the shipping
#                      repository still exits with its own real status. Set,
#                      and only for an ad-hoc invocation whose tripwire state
#                      is dirty, a wrapped command that exited 0 exits 12
#                      instead; a wrapped command that already failed keeps
#                      its own non-zero status. Never affects a suite run or
#                      test-framework.sh.
#   AAI_TEST_DOCKER=1  opt-in container daemon access (CHANGE
#                      test-residue-safe-cleanup). Unset (the default), the
#                      command sees DOCKER_HOST and CONTAINER_HOST pointing at
#                      unix:///nonexistent/aai-test-no-docker.sock,
#                      CONTAINERD_ADDRESS at /nonexistent/aai-test-no-containerd.sock
#                      and DOCKER_CONTEXT=default, so the docker, podman and
#                      nerdctl CLIs cannot reach a daemon, and no cleanup runs.
#                      Set, the outermost wrapper (AAI_TEST_RUN_ID unset) mints
#                      a run id, exports AAI_TEST_RUN_ID and AAI_TEST_RUN_START
#                      to the command, and afterwards removes the containers,
#                      volumes and networks labelled aai.test.run=<run id>,
#                      each re-inspected by id first (lib/test-residue.sh).
#                      Every command also gets AAI_RESIDUE_IN_TEST=1, so a
#                      nested wrapper's cleanup refuses any CLI but the test
#                      stub. A refusal of the cleanup itself (malformed run id,
#                      non-stub CLI in a test) turns the command's 0 into 13.
#   AAI_RIDE_REF       (CHANGE ride-cleanup-labelled-resources) the ride the run
#                      belongs to: an inherited valid value, else STATE
#                      current_focus.ref_id of this checkout; unset when there
#                      is none. The wrapper that owns the run exports it to the
#                      command (tests label what they create aai.ride=<ref>),
#                      writes it as line 2 of the temp-root marker and appends
#                      (ride, run id, start, root) to the ride ledger
#                      (<git dir>/aai-ride/runs.jsonl, or the sandbox's) that
#                      `node .aai/scripts/ride-sweep.mjs --ref <ref>` reads.
#                      Never changes the exit code.
#   AAI_TEST_OWNER     (CHANGE test-residue-files-and-processes) set by the
#                      wrapper that owns the run (none inherited, not in a
#                      test unless AAI_RESIDUE_SANDBOX names one, not Git
#                      Bash): the command gets TMPDIR=<TMPDIR>/aai-tr-<8 hex>
#                      holding a .aai-test-run marker, AAI_TEST_OWNER and
#                      AAI_TEST_OWNER_START, and the marker on descriptor 9.
#                      Afterwards the wrapper terminates the processes that
#                      still hold the marker on descriptor 9 (each re-checked
#                      by pid right before each signal), reports temp entries
#                      made outside the root, and removes the root once its
#                      name and marker prove it is this run's
#                      (lib/test-residue.sh). Never changes the exit code.
#                      The roots of killed runs are removed when the next run
#                      starts, once their owner record (pid, start time) names
#                      an ended process and nothing uses them.
#                      A root with another filesystem mounted inside it is
#                      kept. AAI_TEST_TMPDIR=keep leaves the command's TMPDIR
#                      unchanged (the root and the process check stay).
#
# Platform matrix (Spec-AC-07 / SPEC-0046-spec-test-wrapper-windows-fallback;
# kept identical across this header, aai-reap-tests.sh, aai-run-tests.ps1,
# aai-reap-tests.ps1, and docs/TECHNOLOGY.md):
#   macOS                              - full contract above (setsid/perl-setsid group-kill)
#   Linux                              - full contract above (setsid group-kill)
#   Windows + WSL                      - full contract, via WSL delegation (aai-run-tests.ps1)
#   Windows + Git-Bash-only (no WSL)   - DEGRADED (this file's MSYS branch below): no
#                                         setsid/perl-setsid pretence; best-effort Windows
#                                         `taskkill //T` tree-kill when available, else plain
#                                         `kill`; detached/reparented descendants NOT guaranteed
#                                         reaped (no POSIX sessions on Windows) — weaker than
#                                         the contract above; announced once on stderr
#   Windows, neither WSL nor Git Bash  - AAI-ENV-ERROR: ..., exit 78 (aai-run-tests.ps1); this
#                                         POSIX file is never reached in that configuration
#
# Exit-code contract (CHANGE-0133 / SPEC-0120-spec-ps1-wrapper-path-dup,
# Spec-AC-06 parity check — the ONE sanctioned behavior change in this file is
# the perl-fallback exec-failure fidelity fix below (ENOENT -> 127, anything
# else -> 126, matching native POSIX shell semantics); everything else here is
# characterization only): 124 means a process that RAN and was killed at
# AAI_TEST_TIMEOUT (the watchdog below); 125 means the command was NEVER
# STARTED because of an infrastructure failure: the aai-run-tests.ps1
# dispatcher's spawn failure, and in this POSIX file only the `AAI-XDG:
# REFUSED` branch (no private XDG_CACHE_HOME could be made; ci-flake-root-
# causes). This file has no other "could not start the command" branch to
# masquerade as a timeout: an unlaunchable command
# surfaces the SHELL's own real code instead — 127 for a command not found,
# 126 for a file that exists but is not executable — both distinct from, and
# never confused with, 124.
#
# POSIX sh; works on macOS + Linux (no GNU-only tools).

set -u

TIMEOUT="${AAI_TEST_TIMEOUT:-3000}"
# Coerce a non-integer / empty / non-positive timeout to the safe default rather
# than never-timing-out or timing-out instantly.
case "$TIMEOUT" in
  '' | *[!0-9]*) TIMEOUT=3000 ;;
esac
[ "$TIMEOUT" -gt 0 ] 2>/dev/null || TIMEOUT=3000

# MSYS/MINGW detection (Spec-AC-05): running directly INSIDE Git Bash (no WSL,
# no real POSIX session support) needs a documented degraded launch/cleanup
# chain, never the setsid/perl-setsid pretence below (those primitives do not
# give real process-group isolation under MSYS). AAI_UNAME is a test-only
# override so this branch is unit-testable on macOS/Linux (tests/skills/
# test-aai-win-fallback.sh TEST-007); with it UNSET, `uname -s` reports
# Darwin/Linux and this is a no-op — byte-identical to pre-change behavior.
UNAME_S="${AAI_UNAME:-$(uname -s 2>/dev/null || echo unknown)}"
DEGRADED_MSYS=0
case "$UNAME_S" in
  MSYS*|MINGW*) DEGRADED_MSYS=1 ;;
esac
if [ "$DEGRADED_MSYS" -eq 1 ]; then
  echo "AAI-DEGRADED-MODE: running under Git-Bash/MSYS ($UNAME_S) - no POSIX process-group guarantee; using best-effort Windows tree-kill (taskkill //T) or plain kill; detached/reparented descendants are NOT guaranteed reaped (see docs/TECHNOLOGY.md platform matrix)." >&2
fi

if [ "$#" -eq 0 ]; then
  echo "usage: aai-run-tests.sh <command> [args...]" >&2
  exit 2
fi

# Snapshot the wrapped command for the friction observation below (feeds only
# the fingerprint — never persisted). Captured now, at script scope, because
# the capture helper runs after `wait` where a function body's own $@ would
# shadow the wrapper's positional parameters.
AAI_CMD_DESC="$*"

# Resolved ONCE, up front, because the isolation block below may `cd` into a
# disposable checkout: after that, `dirname "$0"` no longer resolves for a
# relative invocation. Every later user of this script's own location reads
# these two instead of re-deriving them.
AAI_SELF_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd) || AAI_SELF_DIR=''
# In-process Windows <-> Git Bash path translation (D3). Missing lib degrades
# to today's behavior: arguments pass through unchanged.
if [ -n "$AAI_SELF_DIR" ] && [ -f "$AAI_SELF_DIR/lib/git-bash-path.sh" ]; then
  # shellcheck source=lib/git-bash-path.sh
  . "$AAI_SELF_DIR/lib/git-bash-path.sh"
fi
AAI_REPO_ROOT=''
if [ -n "$AAI_SELF_DIR" ]; then
  AAI_REPO_ROOT=$(cd "$AAI_SELF_DIR/../.." 2>/dev/null && pwd) || AAI_REPO_ROOT=''
fi

# --- SHIPPING-REPOSITORY WRITE TRIPWIRE ------------------------------------
# (spec-suites-must-not-touch-the-shipping-repo, D1/D2.) This is the funnel
# roles invoke ad hoc; tests/skills/test-framework.sh is the one CI runs and
# carries the same tripwire. Here the tripwire is REPORT-ONLY on purpose: this
# wrapper's exit code is a pinned contract (124 watchdog, the command's real
# status otherwise), and the canonical whole-suite invocation legitimately
# appends to the tracked docs/ai/tests/test-runs.jsonl on a branch (in a
# detached checkout it writes the ignored tests/skills/results/detached-runs.jsonl
# instead), so turning dirt into an exit code here would make the most common
# invocation permanently red. The framework tripwire is the one that fails a run.
# Because this report does not change the exit code, it says WARNING, never
# FAIL: an `AAI-TRIPWIRE FAIL` line always means a non-zero run. The one
# exception is the opt-in AAI_SHIPPING_WRITE_FATAL=1 path for an ad-hoc
# command, which exits 12 and so says FAIL (spec-tripwire-rc-and-test008-base,
# fu-tripwire-fail-with-rc0: a sweep printed FAIL at exit 0).
AAI_TW_ARMED=0
AAI_TW_WHY=''
AAI_TW_BEFORE=''
AAI_TW_AFTER=''
AAI_TW_DIR="$AAI_SELF_DIR"
if [ -z "$AAI_TW_DIR" ]; then
  AAI_TW_WHY='cannot resolve this script directory'
elif [ ! -f "$AAI_TW_DIR/lib/repo-tripwire.sh" ]; then
  AAI_TW_WHY="library not found: $AAI_TW_DIR/lib/repo-tripwire.sh"
else
  . "$AAI_TW_DIR/lib/repo-tripwire.sh"
  AAI_TW_ROOT="$AAI_REPO_ROOT"
  AAI_TW_BEFORE="$(mktemp 2>/dev/null || echo "${TMPDIR:-/tmp}/aai-tripwire-b.$$")"
  AAI_TW_AFTER="$(mktemp 2>/dev/null || echo "${TMPDIR:-/tmp}/aai-tripwire-a.$$")"
  if [ -n "$AAI_TW_ROOT" ] && [ -n "$AAI_TW_BEFORE" ] && [ -n "$AAI_TW_AFTER" ]; then
    aai_tripwire_snapshot "$AAI_TW_ROOT" "$AAI_TW_BEFORE"
    AAI_TW_ARMED=1
  else
    AAI_TW_WHY='cannot resolve the repository root or a snapshot file'
  fi
fi
if [ "$AAI_TW_ARMED" -eq 0 ]; then
  echo "AAI-TRIPWIRE: NOTE - not armed ($AAI_TW_WHY); a write to the shipping repository would go unreported." >&2
fi

# --- CAPTURE POINT 1 — deterministic friction capture (CHANGE deterministic-
# friction-capture) ----------------------------------------------------------
# When the wrapped command is killed by the watchdog (a stall; an ordinary
# non-zero exit is the test's own verdict, not friction), append ONE raw schema-v2 observation to the
# offline spool via the existing aai-friction.mjs `record` CLI, so the friction
# loop gathers deterministic evidence no prose hook depends on. RAW only — no
# ownership judgment here; the caller passes confidence and impact (a stall is
# medium/low, signal 3) and triage stays review-mode.
#
# NEVER-MASK-THE-CALLER: this helper is best-effort and ALWAYS returns 0; every
# failure (absent CLI/node, unwritable spool, rejected input) is swallowed so
# the wrapper's own exit code is the sole contract (FRICTION_PROTOCOL.md
# "Capture never masks the caller").
#
# ISOLATION (pinned by tests/skills/test-aai-friction-capture-points.sh):
#   - off-switch: AAI_FRICTION_CAPTURE=0 disables capture entirely (the wrapper
#     regression suite sets it so its deliberately-failing commands never
#     pollute the real spool);
#   - existence gate: capture fires only when the resolved spool DIR already
#     exists. A fixture repo has no docs/ai/friction, so it can never create or
#     write a spool. The spool dir is AAI_FRICTION_SPOOL_DIR when set, else this
#     script's own repo-root docs/ai/friction.
aai_capture_friction() {
  # $1 = exit code (integer), $2 = failure_class (taxonomy enum),
  # $3 = confidence, $4 = impact (schema v2 signal fields)
  [ "${AAI_FRICTION_CAPTURE:-1}" != "0" ] || return 0
  command -v node >/dev/null 2>&1 || return 0
  fc_scriptdir="$AAI_SELF_DIR"
  [ -n "$fc_scriptdir" ] || return 0
  fc_cli="$fc_scriptdir/aai-friction.mjs"
  [ -f "$fc_cli" ] || return 0
  if [ -n "${AAI_FRICTION_SPOOL_DIR:-}" ]; then
    fc_dir="$AAI_FRICTION_SPOOL_DIR"
  else
    fc_dir="$fc_scriptdir/../../docs/ai/friction"
  fi
  [ -d "$fc_dir" ] || return 0
  # Sanitize the command for the (non-persisted) fingerprint: drop the only
  # JSON-hostile characters (double-quote, backslash, control chars) and cap the
  # length, so a command with odd characters can never produce invalid JSON.
  fc_cmd=$(printf '%s' "$AAI_CMD_DESC" | tr -d '"\\' | tr -d '[:cntrl:]' | cut -c1-180)
  fc_json=$(printf '{"schema_version":2,"skill_id":"aai-run-tests","skill_phase":"test-execution","failure_class":"%s","expected_behavior":"the wrapped command exits 0 under aai-run-tests","observed_behavior":"wrapped command exited %s: %s","confidence":"%s","impact":"%s"}' "$2" "$1" "$fc_cmd" "$3" "$4")
  printf '%s' "$fc_json" | AAI_FRICTION_SPOOL_DIR="$fc_dir" node "$fc_cli" record --input - >/dev/null 2>&1 || true
  return 0
}

# --- DISPOSABLE-WORKTREE ISOLATION (spec-suites-run-in-a-disposable-worktree) -
# A SUITE run through this ad hoc funnel gets the same throwaway checkout the
# framework gives it. The tripwire above only tells you afterwards; this stops
# it happening.
#
# SCOPED TO SUITE RUNS, deliberately. This wrapper carries arbitrary commands -
# builds, generators, npm scripts - and isolating those would throw the artifact
# away with the checkout, which is a regression rather than a guard.
# tests/skills/test-framework.sh is excluded for the mirror-image reason: it
# isolates per suite itself, and its run ledger has to land in the real tree.
# AAI_TEST_ISOLATION=0 turns this off. The exit-code contract is untouched
# either way: nothing below this line can change the wrapped command's status.
AAI_ISO_BASE=''
AAI_ISO_WT=''

# The status this invocation reports for itself, in the SAME two words the
# framework's summary line uses (spec-a-run-must-say-whether-isolation-armed):
# `isolated` - the unit ran with its own disposable checkout as its working
# tree; `degraded` - it ran with the shipping repository as its working tree.
# The third value is the one the two funnels must not be read as disagreeing
# about: `not-applicable` covers an invocation isolation was never meant to
# cover (a build, a generator, and the framework itself, which reports for its
# own 83 suites and would have its run ledger discarded if this wrapper isolated
# it). Nothing is printed for that value - a line on every build is a line the
# operator learns to skip, which is the same defect one surface over.
AAI_ISO_STATUS='not-applicable'
AAI_ISO_WHY='the wrapped command is not a suite run'

# The SECOND axis, in the framework's three words
# (spec-a-half-seeded-checkout-says-it-is-isolated): `seeded` - a disposable
# checkout was made and every seeding step completed; `partial` - one was made
# and a seeding step failed, so the checkout exists but is missing content;
# `skipped` - none was made, so there was nothing to seed. It is a SEPARATE axis
# and not a fourth value of the one above, because a half-seeded checkout is
# still a checkout: the command could not reach the shipping repository, so
# calling it `degraded` would make that word untrue. Default `skipped`, so every
# branch that makes no checkout is already correct.
AAI_SEED_STATUS='skipped'
AAI_SEED_WHY=''

# aai_seed_fail <reason> - one failing seeding step. Downgrades the status and
# adds the reason to a DISTINCT set, tested against the delimited form so a
# reason that is a substring of another still gets its own entry.
aai_seed_fail() {
  AAI_SEED_STATUS='partial'
  [ -n "$1" ] || return 0
  case "; $AAI_SEED_WHY; " in
    *"; $1; "*) return 0 ;;
  esac
  AAI_SEED_WHY="${AAI_SEED_WHY:+$AAI_SEED_WHY; }$1"
  return 0
}

# aai_iso_cleanup - remove the checkout. A clone never registers anything in
# the shipping repository (spec-isolation-shares-the-shipping-git D1), so
# there is no admin entry to clear here: unlike a linked worktree, a plain
# `rm -rf` of the checkout's own directory is the whole cleanup. This also
# retires `aai_iso_deregister`, the last code path in this wrapper that
# reached into `<shipping>/.git/worktrees/` and `rm -rf`d an entry there - the
# hazard it existed for (`git worktree prune` deregistering a
# live-but-unreachable operator worktree, measured on git 2.50.1) cannot occur
# when the wrapper never calls `git worktree` against the shipping repository
# at all.
aai_iso_cleanup() {
  [ -n "$AAI_ISO_BASE" ] || return 0
  rm -rf "$AAI_ISO_BASE" >/dev/null 2>&1
  AAI_ISO_BASE=''
  return 0
}

# aai_iso_separated <wt> - spec-isolation-shares-the-shipping-git D3: THE GATE.
# `isolated` means more than "a disposable checkout was made" - it means the
# checkout's own git administrative surface is not the shipping repository's.
# Both sides are resolved through `pwd -P` so a symlinked $TMPDIR cannot
# produce a false equal or a false prefix match. Not separated - including
# when either side cannot be resolved at all - is the fail-closed default
# (return 1), because a probe that cannot answer must never be read as a pass.
aai_iso_separated() {
  ai_wt="$1"
  # HAZ-CD: the git-common-dir output is resolved into a variable and checked
  # non-empty BEFORE it is ever handed to `cd` - `cd ""` is a silent no-op
  # (returns 0, stays put) under sh/dash/bash alike, so a failed `git
  # rev-parse` falling straight into `cd "$(...)"` would leave `pwd -P`
  # reporting the CALLER's own directory - non-empty, not equal, not
  # prefixed - and a probe that could not answer would read as separated.
  case "$ai_wt" in /*) : ;; *) return 1 ;; esac
  ai_iso_gcd=$(cd "$ai_wt" 2>/dev/null && git --no-optional-locks rev-parse --git-common-dir 2>/dev/null)
  [ -n "$ai_iso_gcd" ] || return 1
  ai_iso_common=$(cd "$ai_wt" 2>/dev/null && cd "$ai_iso_gcd" 2>/dev/null && pwd -P 2>/dev/null)
  [ -n "$ai_iso_common" ] || return 1
  case "$AAI_REPO_ROOT" in /*) : ;; *) return 1 ;; esac
  ai_ship_gcd=$(cd "$AAI_REPO_ROOT" 2>/dev/null && git --no-optional-locks rev-parse --git-common-dir 2>/dev/null)
  [ -n "$ai_ship_gcd" ] || return 1
  ai_ship_common=$(cd "$AAI_REPO_ROOT" 2>/dev/null && cd "$ai_ship_gcd" 2>/dev/null && pwd -P 2>/dev/null)
  [ -n "$ai_ship_common" ] || return 1
  [ "$ai_iso_common" != "$ai_ship_common" ] || return 1
  case "$ai_iso_common" in
    "$AAI_REPO_ROOT"/*) return 1 ;;
  esac
  return 0
}

# aai_iso_exec_script - print the path of the script the wrapped command
# actually EXECUTES, or nothing when it executes no script file (`sh -c '...'`,
# `npm test`, a binary). `bash <suite> tests/skills/test-framework.sh` executes
# <suite>: the framework name there is an ARGUMENT OF that suite, not the
# program being run, and the opt-out below must not see it.
aai_iso_exec_script() {
  [ "$#" -gt 0 ] || return 0
  case "${1##*/}" in
    sh|bash|dash|ash|ksh|ksh93|zsh)
      shift
      while [ "$#" -gt 0 ]; do
        case "$1" in
          -c) return 0 ;;
          --) shift; break ;;
          -o|+o) shift; [ "$#" -gt 0 ] && shift ;;
          -*|+*) shift ;;
          *) break ;;
        esac
      done
      ;;
  esac
  [ "$#" -gt 0 ] || return 0
  printf '%s\n' "$1"
  return 0
}

# aai_iso_is_framework_script - true when the script "$@" actually EXECUTES
# (per aai_iso_exec_script) resolves, by RESOLVED PATH and never by suffix, to
# this repository's own tests/skills/test-framework.sh. The single predicate
# behind the framework opt-out — pre-existing, and unrelated to this file's
# own D5 (AAI_SHIPPING_WRITE_FATAL, see the header comment above); fu-
# framework-comment-mislabels-d5 named a copy of this same text that
# attributed this pre-existing opt-out to that OTHER decision letter, making a
# future reader hunt spec-adhoc-probes-unisolated-report-only's D5 for a
# decision it does not contain. Shared by
# aai_iso_is_suite_run below and by the AAI_INVOCATION_KIND 'framework'
# classification further down (N3, spec-adhoc-probes-unisolated-report-only)
# so a future bypass fix only has to land in one place, never two.
aai_iso_is_framework_script() {
  ai_fs_exec=$(aai_iso_exec_script "$@")
  if [ -n "$ai_fs_exec" ] && [ "${ai_fs_exec##*/}" = "test-framework.sh" ] && [ -f "$ai_fs_exec" ]; then
    ai_fs_d=$(cd "$(dirname "$ai_fs_exec")" 2>/dev/null && pwd) || ai_fs_d=''
    if [ -n "$ai_fs_d" ] && [ "$ai_fs_d/test-framework.sh" = "$AAI_REPO_ROOT/tests/skills/test-framework.sh" ]; then
      return 0
    fi
  fi
  return 1
}

# aai_iso_is_suite_run - true when an argument names an existing test suite file
# inside this repository's tests/ tree. The framework is never a suite run.
#
# The framework opt-out is matched by RESOLVED PATH, never by suffix, and
# against the EXECUTED SCRIPT ONLY. Two bypasses, one class, both closed here:
# it used to be the glob `*test-framework.sh` (so the bare word
# `my-test-framework.sh` disarmed isolation), and the exact match that replaced
# it was still tried against EVERY argument (so
# `bash <a-writing-suite> tests/skills/test-framework.sh` disarmed it, and the
# suite then wrote to the shipping checkout under a report-only tripwire -
# Codex, PR #267). Only an invocation whose executed script IS this
# repository's tests/skills/test-framework.sh opts out; TEST-005(e)/(f)/(g)
# hold all three directions.
aai_iso_is_suite_run() {
  if aai_iso_is_framework_script "$@"; then
    return 1
  fi
  for ai_a in "$@"; do
    case "$ai_a" in
      *test-*.sh) ;;
      *) continue ;;
    esac
    [ -f "$ai_a" ] || continue
    ai_d=$(cd "$(dirname "$ai_a")" 2>/dev/null && pwd) || continue
    case "$ai_d/$(basename "$ai_a")" in
      "$AAI_REPO_ROOT"/tests/*) return 0 ;;
    esac
  done
  return 1
}

# aai_iso_hidden_suite_shape "$@" - true when some argument's TEXT carries the
# SHAPE of a suite path (tests/.../test-*.sh) without that argument itself
# being a file `aai_iso_is_suite_run` could resolve.
# fu-wrapper-hidden-suite-run-unreported: `sh -c "bash tests/skills/test-x.sh"`
# puts the real suite path inside ONE opaque argv element rather than its own,
# so the classifier above never sees it, the run falls through to `ad-hoc`,
# and AAI_ISO_STATUS stays `not-applicable` - which prints NOTHING below,
# indistinguishable from an ordinary build. This predicate does not change
# which invocations get isolated (SEAM-1 still holds: only used to decide
# whether to print a NOTE, never fed back into `aai_iso_is_suite_run`) - it
# only lets that silence be named instead of assumed.
aai_iso_hidden_suite_shape() {
  for ai_hs in "$@"; do
    case "$ai_hs" in
      *tests/*test-*.sh*)
        [ -f "$ai_hs" ] || return 0
        ;;
    esac
  done
  return 1
}

# --- INVOCATION KIND (D1, spec-adhoc-probes-unisolated-report-only) --------
# One of three words, read-only classification: `suite` (a real test suite
# file under this repository's tests/ tree), `framework` (this repository's
# own tests/skills/test-framework.sh, the isolation opt-out
# `aai_iso_is_suite_run` already carries), or `ad-hoc` (everything else - a
# build, a generator, a node one-liner, any probe). This NEVER feeds back into
# `aai_iso_is_suite_run`'s own predicate and never changes which invocations
# get isolated (SEAM-1) - it only lets the tripwire report below say which of
# the three it is instead of assuming every dirty run is a suite.
AAI_INVOCATION_KIND='ad-hoc'

# --- CONTAINER DAEMON ISOLATION AND TEST RESIDUE (test-residue-safe-cleanup) --
# Without the opt-in the command cannot reach a container daemon and nothing
# is cleaned. With it, the wrapper that owns the run (no inherited run id)
# removes afterwards only what lib/test-residue.sh proves this run created.
# AAI_RES_CALLER_IN_TEST is this wrapper's OWN test context, read before the
# marker below is exported to the command: a wrapper nested inside another
# one (or inside the framework or the mutation runner) is in a test, and its
# cleanup then refuses any CLI but the test stub.
AAI_RES_CALLER_IN_TEST="${AAI_RESIDUE_IN_TEST:-}"
AAI_RES_OWN=0
AAI_RES_RC=0
if [ "${AAI_TEST_DOCKER:-0}" != "1" ]; then
  DOCKER_HOST='unix:///nonexistent/aai-test-no-docker.sock'
  CONTAINER_HOST='unix:///nonexistent/aai-test-no-docker.sock'
  CONTAINERD_ADDRESS='/nonexistent/aai-test-no-containerd.sock'
  DOCKER_CONTEXT='default'
  export DOCKER_HOST CONTAINER_HOST CONTAINERD_ADDRESS DOCKER_CONTEXT
elif [ -z "${AAI_TEST_RUN_ID:-}" ]; then
  if [ -n "$AAI_SELF_DIR" ] && [ -f "$AAI_SELF_DIR/lib/test-residue.sh" ]; then
    # shellcheck source=lib/test-residue.sh
    . "$AAI_SELF_DIR/lib/test-residue.sh"
    AAI_TEST_RUN_START=$(date +%s)
    AAI_TEST_RUN_ID=$(aai_residue_runid_new)
    export AAI_TEST_RUN_ID AAI_TEST_RUN_START
    AAI_RES_OWN=1
  else
    echo "AAI-RESIDUE: NOTE - library not found next to this wrapper; container residue will not be cleaned." >&2
  fi
fi
AAI_RESIDUE_IN_TEST=1
export AAI_RESIDUE_IN_TEST

# --- RIDE REF (ride-cleanup-labelled-resources) ------------------------------
# The wrapper that owns the run derives the ride ref once: the inherited
# AAI_RIDE_REF when valid, else STATE current_focus.ref_id of this checkout.
AAI_RIDE_DERIVED=''
if { [ -z "${AAI_TEST_OWNER:-}" ] || [ "$AAI_RES_OWN" -eq 1 ]; } && [ "$DEGRADED_MSYS" -eq 0 ] && [ -n "$AAI_SELF_DIR" ] && [ -f "$AAI_SELF_DIR/lib/test-residue.sh" ]; then
  # shellcheck source=lib/test-residue.sh
  command -v aai_residue_ride_ref >/dev/null 2>&1 || . "$AAI_SELF_DIR/lib/test-residue.sh"
  AAI_RIDE_DERIVED=$(aai_residue_ride_ref "$AAI_SELF_DIR/../..") || AAI_RIDE_DERIVED=''
  if [ -n "$AAI_RIDE_DERIVED" ]; then
    AAI_RIDE_REF="$AAI_RIDE_DERIVED"
    export AAI_RIDE_REF
  else
    unset AAI_RIDE_REF
  fi
fi

# --- RUN TEMP ROOT AND LEFTOVER PROCESSES (test-residue-files-and-processes) --
# The wrapper that does not inherit AAI_TEST_OWNER owns the run's temp root and
# processes; the mode comes from its OWN test context (real, sandbox or off).
AAI_TREE_OWN=0
AAI_TREE_ROOT=''
AAI_TREE_BASE=''
if [ -z "${AAI_TEST_OWNER:-}" ] && [ "$DEGRADED_MSYS" -eq 0 ] && { [ -z "$AAI_SELF_DIR" ] || [ ! -f "$AAI_SELF_DIR/lib/test-residue.sh" ]; }; then
  # An owning run outside a test without the library cannot clean its temp
  # files or leftover processes: say so (inside a test this is off anyway).
  case "${AAI_RES_CALLER_IN_TEST:-0}" in
    '' | 0) echo "AAI-RESIDUE: NOTE - lib/test-residue.sh not found next to this wrapper; temp files and leftover processes of this run will not be cleaned." >&2 ;;
  esac
fi
if [ -z "${AAI_TEST_OWNER:-}" ] && [ "$DEGRADED_MSYS" -eq 0 ] && [ -n "$AAI_SELF_DIR" ] && [ -f "$AAI_SELF_DIR/lib/test-residue.sh" ]; then
  # shellcheck source=lib/test-residue.sh
  command -v aai_residue_tree_mode >/dev/null 2>&1 || . "$AAI_SELF_DIR/lib/test-residue.sh"
  AAI_TREE_MODE=$(AAI_RESIDUE_IN_TEST="$AAI_RES_CALLER_IN_TEST" aai_residue_tree_mode)
  if [ "$AAI_TREE_MODE" != off ]; then
    AAI_TEST_OWNER_START=$(date +%s)
    AAI_TEST_OWNER=$(aai_residue_runid_new)
    export AAI_TEST_OWNER AAI_TEST_OWNER_START
    AAI_TREE_BASE=$(cd "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P) || AAI_TREE_BASE=''
    if [ -n "$AAI_TREE_BASE" ]; then
      AAI_RESIDUE_IN_TEST="$AAI_RES_CALLER_IN_TEST"
      aai_residue_stale_sweep "$AAI_TREE_BASE"
      AAI_RESIDUE_IN_TEST=1
      AAI_TREE_ROOT=$(aai_residue_tmp_create "$AAI_TEST_OWNER" "$AAI_TEST_OWNER_START" "$AAI_TREE_BASE" "$AAI_RIDE_DERIVED") || AAI_TREE_ROOT=''
    fi
    # Pin the created root (and its marker) now, before the command can touch
    # them: the cleanup removes only a root that is still this very directory.
    if [ -n "$AAI_TREE_ROOT" ]; then
      AAI_TREE_PIN=$(aai_residue_dir_identity "$AAI_TREE_ROOT") || AAI_TREE_PIN=''
      AAI_TREE_MARK_PIN=$(aai_residue_file_identity "$AAI_TREE_ROOT/.aai-test-run") || AAI_TREE_MARK_PIN=''
      if [ -z "$AAI_TREE_PIN" ] || [ -z "$AAI_TREE_MARK_PIN" ]; then
        # Roll back exactly what was just made: the marker, then the root
        # with rmdir, which removes it only if it is empty (never rm -rf).
        rm -f -- "$AAI_TREE_ROOT/.aai-test-run" 2>/dev/null
        rmdir -- "$AAI_TREE_ROOT" 2>/dev/null
        echo "AAI-RESIDUE: NOTE - the identity (device and inode) of the new temp root could not be read, so it was rolled back; temp files and leftover processes of this run will not be cleaned." >&2
        AAI_TREE_ROOT=''
        AAI_TREE_PIN_FAILED=1
      fi
    fi
    if [ -n "$AAI_TREE_ROOT" ]; then
      AAI_TREE_OWN=1
    elif [ "${AAI_TREE_PIN_FAILED:-0}" -eq 1 ]; then
      :
    else
      echo "AAI-RESIDUE: NOTE - no temp root could be made under ${TMPDIR:-/tmp}; temp files and leftover processes of this run will not be cleaned." >&2
    fi
  fi
fi

# Record (ride, run id, start, root) in the local ride ledger for ride-sweep.mjs.
if [ -n "$AAI_RIDE_DERIVED" ] && { [ "$AAI_RES_OWN" -eq 1 ] || [ "$AAI_TREE_OWN" -eq 1 ]; }; then
  AAI_RIDE_RUN=''
  AAI_RIDE_RUN_START=''
  [ "$AAI_RES_OWN" -ne 1 ] || AAI_RIDE_RUN="$AAI_TEST_RUN_ID"
  [ "$AAI_RES_OWN" -ne 1 ] || AAI_RIDE_RUN_START="$AAI_TEST_RUN_START"
  aai_residue_ride_record "$AAI_RIDE_DERIVED" "$AAI_RIDE_RUN" "$AAI_RIDE_RUN_START" "${AAI_TEST_OWNER:-}" "$AAI_TREE_ROOT" "$AAI_RES_CALLER_IN_TEST" "$AAI_SELF_DIR/../.."
fi

# THE SUITE-RUN TEST COMES FIRST, and the two environment preconditions are
# reported branches inside it rather than silent members of one conjunction.
# The SET of invocations that get isolated is unchanged - all three predicates
# are side-effect free (`aai_iso_is_suite_run` only reads and `cd`s inside
# subshells) and a conjunction does not care about order. What changes is that a
# suite run which is NOT isolated can now say which of the three reasons it was,
# instead of being indistinguishable from a build.
if aai_iso_is_suite_run "$@"; then
 AAI_INVOCATION_KIND='suite'
 if [ -z "$AAI_REPO_ROOT" ]; then
  AAI_ISO_STATUS='degraded'
  AAI_ISO_WHY='no repository root could be resolved'
 elif [ "${AAI_TEST_ISOLATION:-1}" = "0" ]; then
  AAI_ISO_STATUS='degraded'
  AAI_ISO_WHY='AAI_TEST_ISOLATION=0'
 elif ! git --no-optional-locks -C "$AAI_REPO_ROOT" rev-parse --verify -q HEAD >/dev/null 2>&1; then
  AAI_ISO_STATUS='degraded'
  AAI_ISO_WHY="$AAI_REPO_ROOT is not a git checkout with a commit to branch from"
 else
  # Inside the run's temp root when there is one: a killed run then leaves its
  # checkout where the next run finds it.
  AAI_ISO_BASE=$(mktemp -d "${AAI_TREE_ROOT:-${TMPDIR:-/tmp}}/aai-iso-wrap.XXXXXX" 2>/dev/null) || AAI_ISO_BASE=''
  # Symlinks resolved, and it is load-bearing: on macOS $TMPDIR lives under
  # /var, a symlink to /private/var, and every .mjs CLI here guards main() with
  # path.resolve(process.argv[1]) === fileURLToPath(import.meta.url). From an
  # unresolved checkout that guard is false, so the CLI prints nothing and exits
  # 0 - a silent no-op that reads as an assertion failure. No-op elsewhere.
  if [ -n "$AAI_ISO_BASE" ]; then
    AAI_ISO_BASE=$(cd "$AAI_ISO_BASE" 2>/dev/null && pwd -P) || AAI_ISO_BASE=''
  fi
  AAI_ISO_WT="$AAI_ISO_BASE/wt"
  # spec-isolation-shares-the-shipping-git D1: a per-suite `git clone --local
  # --no-hardlinks` OWNS its git administrative surface, instead of a linked
  # worktree, whose `git rev-parse --git-common-dir` resolves straight back
  # into the shipping `.git`. `--no-hardlinks` over the default (hardlinking)
  # form: hardlinking loose objects one at a time measured SLOWER on APFS, and
  # over the `--shared` form, which writes `objects/info/alternates` pointing
  # back into the shipping `.git` - a literal path back into the surface this
  # scope exists to remove. A clone lands ON a branch; today's worktree is
  # detached, so `checkout --detach` keeps `git rev-parse --abbrev-ref HEAD`
  # answering the literal `HEAD`.
  if [ -z "$AAI_ISO_BASE" ] ||
     ! git --no-optional-locks -C "$AAI_REPO_ROOT" clone --local --no-hardlinks --quiet "$AAI_REPO_ROOT" "$AAI_ISO_WT" >/dev/null 2>&1 ||
     ! git --no-optional-locks -C "$AAI_ISO_WT" checkout --detach --quiet HEAD >/dev/null 2>&1; then
    [ -n "$AAI_ISO_BASE" ] && rm -rf "$AAI_ISO_BASE"
    AAI_ISO_BASE=''
    # No separate NOTE here any more: this IS the degraded case, and the single
    # status line printed below says so once, in the shared vocabulary, instead
    # of twice in two different wordings.
    AAI_ISO_STATUS='degraded'
    AAI_ISO_WHY='no disposable checkout could be made'
  elif ! aai_iso_separated "$AAI_ISO_WT"; then
    # D3 THE GATE: `isolated` means the MEASURED property, not just "a
    # checkout was made". A checkout whose git surface still resolves to the
    # shipping repository is never counted isolated, however it got that way.
    rm -rf "$AAI_ISO_BASE"
    AAI_ISO_BASE=''
    AAI_ISO_STATUS='degraded'
    AAI_ISO_WHY="the disposable checkout's git surface still resolves to the shipping repository"
  elif ! git -C "$AAI_ISO_WT" remote set-url origin "$AAI_ISO_WT/.git/ORIGIN-DISABLED-BY-ISOLATION" >/dev/null 2>&1; then
    # spec-isolation-shares-the-shipping-git FINDING 1 (bot review, PR #299):
    # a clone's `origin` remote is the clone SOURCE - $AAI_REPO_ROOT, the
    # shipping repository - so a push to `origin` from inside the disposable
    # checkout writes straight into the shipping repository, bypassing the
    # separate common directory D1 otherwise delivers. Measured over the
    # whole suite corpus: every `git push origin` / `git fetch origin` /
    # `git ls-remote origin` runs inside a suite's OWN nested fixture (its
    # own `git init` plus its own `git remote add origin <bare>`), never
    # against "$AAI_ISO_WT" itself; the read-only `origin/main` /
    # `origin/HEAD` resolution six suites rely on (D1) reads the
    # `refs/remotes/origin/*` NAMESPACE the clone and the ref-parity fetch
    # below populate, which does not depend on `origin`'s URL at all. `git
    # remote remove origin` is rejected: it also PRUNES
    # `refs/remotes/origin/*`, which would break that resolution. Repointing
    # the URL to a path that cannot exist leaves the refs alone and turns any
    # push or fetch through `origin` into an immediate, loud failure instead
    # of a silent write into the shipping repository. Placed AFTER the D3
    # gate above, not folded into the clone/checkout condition: a linked
    # worktree that never configured `origin` at all (the TEST-203/210
    # regression shape) would fail `remote set-url` for an unrelated reason
    # (no such remote) and must not steal the gate's own named reason - the
    # gate is what proves "$AAI_ISO_WT" is an owned clone before this command
    # assumes it. A failure here cannot be trusted to keep `origin` from
    # reaching the shipping repository, so it is treated exactly like a gate
    # failure: degraded, same reason, checkout destroyed.
    rm -rf "$AAI_ISO_BASE"
    AAI_ISO_BASE=''
    AAI_ISO_STATUS='degraded'
    AAI_ISO_WHY="the disposable checkout's git surface still resolves to the shipping repository"
  elif ! cd "$AAI_ISO_WT"; then
    rm -rf "$AAI_ISO_BASE"
    AAI_ISO_BASE=''
    AAI_ISO_STATUS='degraded'
    AAI_ISO_WHY='no disposable checkout could be made'
  else
    AAI_ISO_STATUS='isolated'
    AAI_SEED_STATUS='seeded'
    # Ref parity, best-effort like the seeding steps below: a bare local clone
    # carries full history but only ONE local head and a rewritten `origin/*`,
    # which breaks the suites that resolve a base ref as `origin/main` falling
    # back to `main`. A checkout with fewer refs is still a separated
    # checkout, so a fetch failure here does not change the isolation verdict.
    git --no-optional-locks -C "$AAI_ISO_WT" fetch -q --no-tags "$AAI_REPO_ROOT" \
      "+refs/heads/*:refs/heads/*" "+refs/remotes/*:refs/remotes/*" >/dev/null 2>&1
    # Identity, also best-effort: a clone does not inherit the source
    # repository's LOCAL config, so on a host where identity is repo-local
    # only a fixture that commits inside the checkout would fail with "Please
    # tell me who you are" without this.
    ai_uname=$(git --no-optional-locks -C "$AAI_REPO_ROOT" config --get user.name 2>/dev/null)
    [ -z "$ai_uname" ] || git -C "$AAI_ISO_WT" config user.name "$ai_uname" >/dev/null 2>&1
    ai_uemail=$(git --no-optional-locks -C "$AAI_REPO_ROOT" config --get user.email 2>/dev/null)
    [ -z "$ai_uemail" ] || git -C "$AAI_ISO_WT" config user.email "$ai_uemail" >/dev/null 2>&1
    # A worktree checks out a COMMIT, so without the three steps below the copy
    # is HEAD: uncommitted edits and brand-new untracked suite files would be
    # invisible and a TDD RED could never go red. Each step may fail without
    # aborting - that tolerance is deliberate and is KEPT - but no step may fail
    # in SILENCE any more: each one names itself and downgrades the axis.
    # (1) the tracked diff, staged and unstaged, binary-safe.
    if ! git --no-optional-locks -C "$AAI_REPO_ROOT" diff HEAD --binary > "$AAI_ISO_BASE/wt.patch" 2>/dev/null; then
      echo "AAI-SEEDING: NOTE - the working-tree diff could not be captured; the command sees plain HEAD, not your uncommitted edits." >&2
      aai_seed_fail 'the working-tree diff could not be captured'
    elif [ -s "$AAI_ISO_BASE/wt.patch" ] &&
       ! git -C "$AAI_ISO_WT" apply --whitespace=nowarn "$AAI_ISO_BASE/wt.patch" >/dev/null 2>&1; then
      echo "AAI-SEEDING: NOTE - the working-tree diff could not be replayed; the command sees HEAD, not your uncommitted edits." >&2
      aai_seed_fail 'the working-tree diff could not be replayed'
    fi
    # (2) untracked-but-not-ignored files - a brand-new suite is exactly this.
    #
    # The failures are recorded in FILES, not variables, and that is load-bearing
    # rather than a style: a `cmd | while` loop runs in a SUBSHELL, so
    # `aai_seed_fail` called inside it would set the status in a child that then
    # exits and the whole step would report nothing. This is the identical
    # boundary tests/skills/test-aai-suite-isolation.sh documents for its own
    # registries. The markers live in the checkout's BASE directory, beside the
    # patch, never inside the checkout itself.
    # fu-seed-step2-enumeration-silent: ls-files stderr used to be discarded
    # outright, so an unreadable directory made the listing silently PARTIAL
    # (git still exits 0, with only a warning) and nothing below ever learned
    # a directory's worth of untracked content was skipped. Captured to a
    # file beside the other step-2 markers and checked once the pipeline
    # finishes.
    #
    # fu-marker-append-failure-discarded: each `>>` marker append below is now
    # followed by its own `||` fallback to a zero-byte, differently-named
    # marker (`*-append-broken`) written with `:` — the shell no-op builtin,
    # about as close to unfailable as a write gets. On a filesystem so full
    # that even THAT redirection cannot be created, nothing further can be
    # done and the run is degraded by other means first; short of that, the
    # `-s`/`-e` checks below can no longer read a lost `cp` failure as
    # "nothing to report" just because the marker that was meant to say so
    # failed to write.
    git --no-optional-locks -C "$AAI_REPO_ROOT" ls-files --others --exclude-standard 2>"$AAI_ISO_BASE/seedfail-lsfiles-stderr" |
      while IFS= read -r ai_f; do
        case "$ai_f" in
          \"*)
            printf '%s\n' "$ai_f" >> "$AAI_ISO_BASE/seedfail-quoted" 2>/dev/null ||
              : > "$AAI_ISO_BASE/seedfail-quoted-append-broken" 2>/dev/null
            continue ;;
        esac
        mkdir -p "$AAI_ISO_WT/$(dirname "$ai_f")" 2>/dev/null
        cp -p "$AAI_REPO_ROOT/$ai_f" "$AAI_ISO_WT/$ai_f" 2>/dev/null ||
          printf '%s\n' "$ai_f" >> "$AAI_ISO_BASE/seedfail-untracked" 2>/dev/null ||
          : > "$AAI_ISO_BASE/seedfail-untracked-append-broken" 2>/dev/null
      done
    if [ -s "$AAI_ISO_BASE/seedfail-quoted" ] || [ -e "$AAI_ISO_BASE/seedfail-quoted-append-broken" ]; then
      echo "AAI-SEEDING: NOTE - $(wc -l < "$AAI_ISO_BASE/seedfail-quoted" 2>/dev/null | tr -d ' ') untracked path(s) carry a character git quotes and were NOT seeded into the disposable checkout (first: $(head -n 1 "$AAI_ISO_BASE/seedfail-quoted" 2>/dev/null))." >&2
      aai_seed_fail 'an untracked path git quotes was not seeded into the disposable checkout'
    fi
    if [ -s "$AAI_ISO_BASE/seedfail-untracked" ] || [ -e "$AAI_ISO_BASE/seedfail-untracked-append-broken" ]; then
      echo "AAI-SEEDING: NOTE - $(wc -l < "$AAI_ISO_BASE/seedfail-untracked" 2>/dev/null | tr -d ' ') untracked file(s) could not be copied into the disposable checkout (first: $(head -n 1 "$AAI_ISO_BASE/seedfail-untracked" 2>/dev/null)); a brand-new suite lost here is missing from the copy the command runs in." >&2
      aai_seed_fail 'an untracked file could not be copied into the disposable checkout'
    fi
    if [ -s "$AAI_ISO_BASE/seedfail-lsfiles-stderr" ]; then
      echo "AAI-SEEDING: NOTE - the untracked-file enumeration could not read part of the working tree ($(head -n 1 "$AAI_ISO_BASE/seedfail-lsfiles-stderr")), so untracked content under it may be silently missing from the disposable checkout." >&2
      aai_seed_fail 'the untracked-file enumeration could not read part of the working tree'
    fi
    # (3) the gitignored per-dev files suites READ. Without these, four
    # assertion groups turn into PASSING SKIPS - a greener run that tests less.
    # This loop is NOT in a subshell, so it reports directly.
    ai_seedfail=0
    ai_seedfirst=''
    for ai_f in ${AAI_TEST_ISOLATION_SEED:-docs/ai/STATE.yaml docs/ai/LOOP_TICKS.jsonl docs/ai/hitl-channel.json}; do
      [ -f "$AAI_REPO_ROOT/$ai_f" ] || continue
      mkdir -p "$AAI_ISO_WT/$(dirname "$ai_f")" 2>/dev/null
      if ! cp -p "$AAI_REPO_ROOT/$ai_f" "$AAI_ISO_WT/$ai_f" 2>/dev/null; then
        ai_seedfail=$((ai_seedfail + 1))
        [ -n "$ai_seedfirst" ] || ai_seedfirst="$ai_f"
      fi
    done
    if [ "$ai_seedfail" -gt 0 ]; then
      echo "AAI-SEEDING: NOTE - $ai_seedfail seed path(s) could not be copied into the disposable checkout (first: $ai_seedfirst); a suite that reads one of them degrades to a passing skip." >&2
      aai_seed_fail 'a seed path could not be copied into the disposable checkout'
    fi
    # Absolute arguments pointing into the checkout are retargeted; relative
    # ones resolve against the new working directory by themselves. An existing
    # absolute path is NORMALISED before the prefix test, because a caller's
    # spelling need not match the root's: $TMPDIR ends in a slash on macOS, so
    # a path built from it carries a `//` that no prefix comparison against a
    # cd-normalised root can ever match. Measured - the un-normalised form left
    # an absolute suite path pointing back at the shipping repository while the
    # working directory had already moved, i.e. isolation that isolated nothing.
    ai_n=$#
    ai_i=0
    while [ "$ai_i" -lt "$ai_n" ]; do
      ai_a="$1"
      shift
      case "$ai_a" in
        /*)
          if [ -e "$ai_a" ]; then
            ai_p=$(cd "$(dirname "$ai_a")" 2>/dev/null && pwd)/$(basename "$ai_a")
            case "$ai_p" in
              "$AAI_REPO_ROOT"/*) ai_a="$AAI_ISO_WT/${ai_p#"$AAI_REPO_ROOT"/}" ;;
            esac
          fi
          ;;
      esac
      set -- "$@" "$ai_a"
      ai_i=$((ai_i + 1))
    done
  fi
 fi
fi

# The second half of D1's classification: this repository's own
# test-framework.sh is never a suite (the opt-out above already excludes it
# from `aai_iso_is_suite_run`), but it is not an ad-hoc probe either - it is
# the load-bearing funnel CI runs. Checked only when the invocation was not
# already classified `suite`, and read-only: `aai_iso_is_framework_script`
# only reads and `cd`s inside a subshell, so this cannot move a single
# invocation between isolation branches (SEAM-1). "$@" is unmodified here for
# a non-suite invocation - the retarget loop above only ever runs on the
# `isolated` path, which requires `suite`.
if [ "$AAI_INVOCATION_KIND" != 'suite' ] && aai_iso_is_framework_script "$@"; then
  AAI_INVOCATION_KIND='framework'
fi

# The status lines, on stderr, exactly once each, and only for an invocation
# isolation was meant to cover. Both vocabularies are the framework's own, so the
# two funnels cannot be read as disagreeing. The SEEDING notes above are
# deliberately NOT folded into the isolation line, because "the working-tree diff
# could not be replayed" describes an incomplete seed inside a checkout that WAS
# made - calling that `degraded` would make the word untrue. They get their own
# line instead, on their own axis.
case "$AAI_ISO_STATUS" in
  isolated)
    echo "AAI-ISOLATION: isolated - this suite run has its own disposable checkout; the shipping repository is not its working tree." >&2
    ;;
  degraded)
    echo "AAI-ISOLATION: degraded - $AAI_ISO_WHY; this suite run uses the shipping repository as its working tree." >&2
    ;;
  *)
    if [ "$AAI_INVOCATION_KIND" = 'ad-hoc' ] && aai_iso_hidden_suite_shape "$@"; then
      echo "AAI-ISOLATION: NOTE - an argument's TEXT names a tests/.../test-*.sh path that is not itself a file this run could classify (its command shape hides the suite path, e.g. inside 'sh -c'); it was NOT isolated. Name the suite as its own argument if this is meant to be a suite run." >&2
    fi
    ;;
esac
# The seeding line prints on EVERY suite run, including the all-clear and
# including the run that made no checkout at all. A line that appears only on
# failure is one a reader learns to expect the absence of, and a machine cannot
# tell "the seeding was fine" from "this build predates the line" - which is the
# defect this whole axis exists to remove, so it must not be reintroduced by the
# line's own shape.
if [ "$AAI_ISO_STATUS" != 'not-applicable' ]; then
  case "$AAI_SEED_STATUS" in
    seeded)
      echo "AAI-SEEDING: seeded - every seeding step completed; the disposable checkout carries your working tree." >&2
      ;;
    partial)
      echo "AAI-SEEDING: partial - $AAI_SEED_WHY; the disposable checkout is missing content, so a failure here can be unrelated to the command and a pass can be an assertion that skipped itself." >&2
      ;;
    *)
      # FINDING 2 (bot review, PR #299): this default also fires when the D3
      # gate destroys an ALREADY-MADE checkout (clone and checkout --detach
      # both succeeded) before any seeding step runs - AAI_SEED_STATUS is
      # never touched off its initial value on that path, so the original
      # "no disposable checkout was made" half of this sentence was false
      # there. Broadened rather than replaced, per TEST-113(c): that arm
      # greps the exact original substring for the genuine no-checkout path
      # (AAI_TEST_ISOLATION=0, no repo root, no HEAD to branch from - none of
      # which ever reach a clone), so the substring stays, and the second
      # clause covers the destroyed-checkout case truthfully instead of
      # needing a fourth AAI_SEED_STATUS value.
      echo "AAI-SEEDING: skipped - no disposable checkout was made, or one was made and then discarded before seeding could start (see the AAI-ISOLATION line above for why), so nothing was seeded." >&2
      ;;
  esac
fi

# aai_msys_winpid - print the Windows PID for an MSYS (Cygwin) pid, or print
# nothing and return 1 when there is none. MSYS pids are not Windows pids;
# MSYS exposes the mapping at /proc/<pid>/winpid, and only while the process
# exists. Never print the MSYS pid instead: the same number can belong to any
# other Windows process, which `taskkill //T //F` then ends with its children
# (win-test-run-kills-foreign-process).
aai_msys_winpid() {
  aai_wp_file="${AAI_PROC_ROOT:-/proc}/$1/winpid"
  aai_wp="$(cat "$aai_wp_file" 2>/dev/null)"
  case "$aai_wp" in
    ''|0|*[!0-9]*) return 1 ;;
  esac
  printf '%s\n' "$aai_wp"
}

# aai_msys_tree_kill - ONE forced tree kill on the translated Windows pid,
# BEFORE any leader-only kill: a leader killed first orphans its children out
# of the parent chain `taskkill //T` walks. The MSYS leader-only kill is only
# the fallback: no Windows pid (the command has already ended, the normal case
# after `wait`), or the forced tree kill failed. It takes an MSYS pid, so it
# cannot reach a process outside MSYS.
aai_msys_tree_kill() {
  if aai_tk_wp="$(aai_msys_winpid "$1")"; then
    taskkill //PID "$aai_tk_wp" //T //F >/dev/null 2>&1 && return 0
  fi
  kill -KILL "$1" 2>/dev/null
}

# aai_reap_group - TERM then, after a short grace, KILL the wrapped command's
# whole process group (or, degraded, the lone pid). Defined once and called
# from both the signal traps below and the always-reap step further down, so
# the two paths cannot drift apart. A no-op before CMD_PID exists (a signal
# delivered before the command is even launched has nothing to reap).
#
# fu-iso-wrapper-traps-dont-reap-group: the traps used to call aai_iso_cleanup
# directly and skip this step entirely, so Ctrl-C removed the disposable
# checkout out from under a suite that was still running in it - the group
# was never signalled, the suite kept executing with its cwd unlinked. Order
# now matches the always-reap path exactly: kill the group, wait out the
# grace, THEN let the caller clean up.
aai_reap_group() {
  [ -n "${CMD_PID:-}" ] || return 0
  if [ "$DEGRADED_MSYS" -eq 1 ]; then
    if command -v taskkill >/dev/null 2>&1; then
      aai_msys_tree_kill "$CMD_PID"
    else
      kill -TERM "$CMD_PID" 2>/dev/null
      sleep 1
      kill -KILL "$CMD_PID" 2>/dev/null
    fi
  else
    kill -TERM -"${PGID:-$CMD_PID}" 2>/dev/null
    # Grace only while a member survived the TERM: an already-empty group
    # (the common clean exit) has nothing to wait for. A survivor still gets
    # the full second before the KILL below.
    kill -0 -"${PGID:-$CMD_PID}" 2>/dev/null && sleep 1
    kill -KILL -"${PGID:-$CMD_PID}" 2>/dev/null
  fi
  return 0
}

# A pass and a failure both reach the removal after the group reap below; a
# hangup and a Ctrl-C do not, so they are trapped - and now reap the group
# FIRST, same as the always-reap step, before aai_iso_cleanup can pull the
# checkout out from under a command that is still alive. No EXIT trap: dash
# runs one inside a subshell, and this script forks the watchdog as a
# subshell.
# aai_tree_finish — once: terminate this run's leftover processes, report temp
# entries outside its root and remove the root, judged in this wrapper's own
# test context.
aai_tree_finish() {
  [ "$AAI_TREE_OWN" -eq 1 ] || return 0
  AAI_TREE_OWN=0
  AAI_RESIDUE_IN_TEST="$AAI_RES_CALLER_IN_TEST"
  aai_residue_proc_cleanup "$AAI_TEST_OWNER" "$AAI_TEST_OWNER_START" "$AAI_TREE_ROOT/.aai-test-run"
  aai_residue_tmp_cleanup "$AAI_TEST_OWNER" "$AAI_TEST_OWNER_START" "$AAI_TREE_BASE" "$AAI_TREE_ROOT" "$AAI_TREE_PIN" "$AAI_TREE_MARK_PIN"
  return 0
}

# aai_residue_finish — run the owned cleanup once (normal exit, watchdog or a
# signal), judged in this wrapper's own test context.
aai_residue_finish() {
  [ "$AAI_RES_OWN" -eq 1 ] || return 0
  AAI_RES_OWN=0
  AAI_RESIDUE_IN_TEST="$AAI_RES_CALLER_IN_TEST"
  aai_residue_cleanup "$AAI_TEST_RUN_ID" "$AAI_TEST_RUN_START"
  AAI_RES_RC=$?
  return 0
}

# Private XDG_CACHE_HOME (test-infra-p2-fixes D1): pwsh keeps its startup
# profile data under $XDG_CACHE_HOME/powershell (falling back to
# $HOME/.cache/powershell), so a caller's cache - usually the owner's real one -
# must never reach the wrapped command. A caller-provided value is NOT
# respected and there is no opt-out. An owned run keeps the cache inside its
# temp root (removed with it); otherwise it is a mktemp directory of its own.
# When neither can be made the wrapper refuses with exit 125 (the GNU-timeout
# code for "the wrapper itself failed") before the command starts: a fixed
# fallback path is shared by every such run and a root-run tool can create it
# (ci-flake-root-causes, fu-xdg-fallback-path-is-shared).
AAI_XDG_CACHE_OWN=0
AAI_XDG_CACHE_DIR=''
if [ "$AAI_TREE_OWN" -eq 1 ]; then
  AAI_XDG_CACHE_DIR="$AAI_TREE_ROOT/xdg-cache"
  mkdir -- "$AAI_XDG_CACHE_DIR" 2>/dev/null || AAI_XDG_CACHE_DIR=''
fi
if [ -z "$AAI_XDG_CACHE_DIR" ]; then
  AAI_XDG_CACHE_DIR=$(mktemp -d "${TMPDIR:-/tmp}/aai-xdg-cache.XXXXXX" 2>/dev/null) || AAI_XDG_CACHE_DIR=''
  if [ -n "$AAI_XDG_CACHE_DIR" ]; then AAI_XDG_CACHE_OWN=1; fi
fi
if [ -z "$AAI_XDG_CACHE_DIR" ]; then
  echo "AAI-XDG: REFUSED - no private XDG_CACHE_HOME could be made (no temp root of this run, and mktemp -d under ${TMPDIR:-/tmp} failed); the command was not run, so it cannot reach a shared or the real cache." >&2
  aai_iso_cleanup
  for aai_tw_f in "$AAI_TW_BEFORE" "$AAI_TW_AFTER"; do
    [ -z "$aai_tw_f" ] || rm -f -- "$aai_tw_f" 2>/dev/null
  done
  aai_tree_finish
  aai_residue_finish
  exit 125
fi
# Tool paths that follow XDG_CACHE_HOME: on Linux Playwright keeps its browsers
# under $XDG_CACHE_HOME/ms-playwright, so the private cache would hide the
# ones the caller installed. When PLAYWRIGHT_BROWSERS_PATH is unset it is
# pointed at the caller's own location (read-only pass-through: the wrapper
# never creates or changes that directory); a caller value is kept. Off Linux
# Playwright does not use XDG_CACHE_HOME, so nothing is exported there.
if [ -z "${PLAYWRIGHT_BROWSERS_PATH:-}" ] && [ "$UNAME_S" = Linux ]; then
  if [ -n "${XDG_CACHE_HOME:-}" ]; then
    PLAYWRIGHT_BROWSERS_PATH="$XDG_CACHE_HOME/ms-playwright"
    export PLAYWRIGHT_BROWSERS_PATH
  elif [ -n "${HOME:-}" ]; then
    PLAYWRIGHT_BROWSERS_PATH="$HOME/.cache/ms-playwright"
    export PLAYWRIGHT_BROWSERS_PATH
  fi
fi
XDG_CACHE_HOME="$AAI_XDG_CACHE_DIR"
export XDG_CACHE_HOME

# aai_xdg_cache_finish - once: remove the mktemp cache this wrapper made. Only
# an absolute path whose basename starts with aai-xdg-cache. is ever removed.
aai_xdg_cache_finish() {
  [ "$AAI_XDG_CACHE_OWN" -eq 1 ] || return 0
  AAI_XDG_CACHE_OWN=0
  case "$AAI_XDG_CACHE_DIR" in
    /*/aai-xdg-cache.*) rm -rf -- "$AAI_XDG_CACHE_DIR" 2>/dev/null ;;
  esac
  return 0
}

# The watchdog's ready file (set below) is removed on a signal exit too.
WATCHDOG_READY=""
aai_watchdog_ready_finish() {
  [ -n "$WATCHDOG_READY" ] && rm -f "$WATCHDOG_READY"
  return 0
}

trap 'aai_reap_group; aai_watchdog_ready_finish; aai_xdg_cache_finish; aai_tree_finish; aai_iso_cleanup; aai_residue_finish; exit 130' INT
trap 'aai_reap_group; aai_watchdog_ready_finish; aai_xdg_cache_finish; aai_tree_finish; aai_iso_cleanup; aai_residue_finish; exit 143' TERM
trap 'aai_reap_group; aai_watchdog_ready_finish; aai_xdg_cache_finish; aai_tree_finish; aai_iso_cleanup; aai_residue_finish; exit 129' HUP

# Launch the command as the leader of a NEW session / process group so that even
# descendants it REPARENTS away (double-fork, `( ... ) & exit 0`) stay inside one
# killable group (its pgid == its pid) and a single `kill -<sig> -<pgid>` reaps the
# whole tree. `set -m` ALONE is not enough: under a non-interactive POSIX shell
# (dash — the Linux /bin/sh) job control does NOT create the group, so a reparented
# child escapes and survives (SPEC-0009 P1). Portable precedence:
#   1. setsid(1)      — real new session leader (Linux; absent on macOS).
#   2. perl POSIX::setsid — present on macOS + Linux; perl setsid()s then exec()s
#      the command, so pid is unchanged (exit-code fidelity kept) and pgid == pid.
#   3. bash job control (set -m) — ONLY when the wrapper itself runs under bash.
#   4. bare background — last resort (no isolation) when none of the above exist.
# The owned run's command gets the temp root as TMPDIR and the marker on
# descriptor 9; the wrapper restores its own TMPDIR and closes 9 right after.
AAI_TREE_TMPDIR_SET=0
if [ "$AAI_TREE_OWN" -eq 1 ]; then
  [ -n "${TMPDIR+x}" ] && AAI_TREE_TMPDIR_SET=1
  AAI_TREE_TMPDIR_WAS="${TMPDIR:-}"
  # AAI_TEST_TMPDIR=keep: the command keeps the caller's TMPDIR (a cache keyed
  # on it survives); the root still carries the marker for the process check.
  if [ "${AAI_TEST_TMPDIR:-}" != keep ]; then
    TMPDIR="$AAI_TREE_ROOT"
    export TMPDIR
  fi
  exec 9<"$AAI_TREE_ROOT/.aai-test-run"
fi
if [ "$DEGRADED_MSYS" -eq 1 ]; then
  # Rewrite Windows absolute command arguments to Git Bash paths before
  # exec. Other arguments (including "sh" / "-c") stay byte-identical.
  if command -v aai_to_git_bash_path >/dev/null 2>&1; then
    _aai_n=$#
    _aai_i=0
    while [ "$_aai_i" -lt "$_aai_n" ]; do
      _aai_t=$(aai_to_git_bash_path "$1")
      shift
      set -- "$@" "$_aai_t"
      _aai_i=$((_aai_i + 1))
    done
    unset _aai_n _aai_i _aai_t
  fi
  if [ -n "$AAI_SELF_DIR" ] && [ -f "$AAI_SELF_DIR/lib/git-bash-path.sh" ]; then
    export BASH_ENV="$AAI_SELF_DIR/lib/git-bash-path.sh"
  fi
  "$@" &
  CMD_PID=$!
elif command -v setsid >/dev/null 2>&1; then
  setsid "$@" &
  CMD_PID=$!
elif command -v perl >/dev/null 2>&1; then
  # CHANGE-0133 Spec-AC-06: `exec @ARGV or exit 127` collapsed EVERY exec
  # failure to 127, including a non-executable file (EACCES), which should
  # report the shell's real 126 -- discovered via the TEST-024 characterization
  # guard on a setsid-less host (this branch is exactly where that host lands).
  # `exec` never returns on success; on failure $! carries the OS errno, so
  # ENOENT (not found) -> 127, anything else (not executable, etc.) -> 126,
  # matching native POSIX shell exec-failure semantics on the setsid(1) path.
  perl -e 'use POSIX qw(setsid); setsid(); exec @ARGV; exit($!{ENOENT} ? 127 : 126)' -- "$@" &
  CMD_PID=$!
elif [ -n "${BASH_VERSION:-}" ]; then
  set -m
  "$@" &
  CMD_PID=$!
else
  "$@" &
  CMD_PID=$!
fi
PGID="$CMD_PID"
if [ "$AAI_TREE_OWN" -eq 1 ]; then
  exec 9<&-
  if [ "$AAI_TREE_TMPDIR_SET" -eq 1 ]; then TMPDIR="$AAI_TREE_TMPDIR_WAS"; export TMPDIR; else unset TMPDIR; fi
fi

# Marker file the watchdog touches iff it fired (portable boolean across the
# subshell boundary).
TIMED_OUT_FILE="$(mktemp 2>/dev/null || echo "${TMPDIR:-/tmp}/aai-run-tests.$$.timeout")"
rm -f "$TIMED_OUT_FILE"

# Inline watchdog: poll the command once per second up to TIMEOUT, then TERM the
# whole group. Exits early (doing nothing) the moment the command finishes.
# Stopping it (TEST-4170): the subshell first installs its own TERM trap, which
# ends its background `sleep` by its pid (no orphan; `jobs -p` is empty inside a
# dash trap) and exits 0, then creates WATCHDOG_READY; the wrapper sends TERM
# only once that file exists. A TERM that lands before bash 3.2 has replaced
# the TERM trap the subshell inherited makes bash print "run_pending_traps: bad
# value in trap_list[15]" and "resending 15". `true`, not `:`, creates the file:
# a failed redirection on the special builtin `:` would end a POSIX-mode
# subshell, and with it the timeout.
WATCHDOG_READY="$TIMED_OUT_FILE.ready"
rm -f "$WATCHDOG_READY"
(
  wd_sleep=""
  trap '[ -n "$wd_sleep" ] && kill "$wd_sleep" 2>/dev/null; exit 0' TERM
  true > "$WATCHDOG_READY" 2>/dev/null
  i=0
  while [ "$i" -lt "$TIMEOUT" ]; do
    kill -0 "$CMD_PID" 2>/dev/null || exit 0
    sleep 1 &
    wd_sleep=$!
    wait "$wd_sleep"
    wd_sleep=""
    i=$((i + 1))
  done
  : > "$TIMED_OUT_FILE"
  if [ "$DEGRADED_MSYS" -eq 1 ]; then
    if command -v taskkill >/dev/null 2>&1; then
      aai_msys_tree_kill "$CMD_PID"
    else
      kill -TERM "$CMD_PID" 2>/dev/null
    fi
  else
    kill -TERM -"$PGID" 2>/dev/null || kill -TERM "$CMD_PID" 2>/dev/null
  fi
) &
WATCHDOG_PID=$!

# Wait for the command; capture its REAL exit status.
wait "$CMD_PID"
STATUS=$?

# Stop the watchdog (it may already have exited): wait until its own TERM trap
# is in place, then TERM it. The wait is bounded in time, not only in checks: 50
# quick checks, then up to 250 more 10 ms apart (about 2.5 s; a ready file that
# cannot be written only costs this bound).
wd_spin=0
while [ ! -f "$WATCHDOG_READY" ] && [ "$wd_spin" -lt 300 ] && kill -0 "$WATCHDOG_PID" 2>/dev/null; do
  wd_spin=$((wd_spin + 1))
  [ "$wd_spin" -le 50 ] || sleep 0.01
done
kill "$WATCHDOG_PID" 2>/dev/null
wait "$WATCHDOG_PID" 2>/dev/null
rm -f "$WATCHDOG_READY"

TIMED_OUT=0
if [ -f "$TIMED_OUT_FILE" ]; then
  TIMED_OUT=1
fi
rm -f "$TIMED_OUT_FILE"

# ALWAYS reap the whole group on every exit path (success / failure / timeout),
# so a descendant that outlived the group leader (the classic hung-vitest leak)
# is TERM'd, then KILL'd after a short grace - the same aai_reap_group the
# signal traps above now call, so this path and a Ctrl-C cannot disagree.
aai_reap_group
aai_xdg_cache_finish

# Leftover processes and the temp root of an owned run (after the group reap,
# so only what escaped the group is left to prove and signal).
aai_tree_finish

# The disposable checkout goes BEFORE the after-snapshot, so its removal falls
# inside the tripwire's window instead of after it. This is the removal that
# covers a pass, a failure and a watchdog kill alike; the signal traps above
# cover the paths that never reach here.
aai_iso_cleanup

# Container residue of an opted-in run (after the reap, so nothing the command
# started is still creating objects). Before the watchdog exit below, so a
# killed run is cleaned too.
aai_residue_finish
case "$AAI_RES_RC" in
  2 | 3)
    echo "AAI-RESIDUE: the cleanup refused to run (exit $AAI_RES_RC, reason above); container residue of this run was not removed." >&2
    [ "$STATUS" -eq 0 ] && STATUS=13
    ;;
esac

# Tripwire, second half — fires on EVERY exit path (success, failure, timeout),
# because a command killed at the watchdog is exactly the case most likely to
# have left the repository half-written.
if [ "$AAI_TW_ARMED" -eq 1 ]; then
  aai_tripwire_snapshot "$AAI_TW_ROOT" "$AAI_TW_AFTER"
  AAI_TW_STATE=$(aai_tripwire_state "$AAI_TW_BEFORE" "$AAI_TW_AFTER")
  case "$AAI_TW_STATE" in
    dirty)
      # The verb follows the exit code: FAIL only where this report makes the
      # run non-zero (the opt-in ad-hoc teeth below), WARNING everywhere else.
      AAI_TW_VERB='WARNING'
      if [ "$AAI_INVOCATION_KIND" = 'ad-hoc' ] && [ "${AAI_SHIPPING_WRITE_FATAL:-0}" = "1" ]; then
        AAI_TW_VERB='FAIL'
      fi
      if [ "$AAI_INVOCATION_KIND" = 'ad-hoc' ]; then
        # D3: the trailing remediation line names the REAL remedy for an
        # ad-hoc invocation (a disposable checkout is not made for this kind,
        # D2) and the opt-in below, instead of the suite/fixture sentence that
        # sends the reader looking for a fixture that does not exist here.
        aai_tripwire_report "$AAI_TW_BEFORE" "$AAI_TW_AFTER" \
          "the wrapped command [$AAI_CMD_DESC]" "AAI-TRIPWIRE" \
          "This command's working tree was the shipping repository, not a disposable checkout. Set AAI_SHIPPING_WRITE_FATAL=1 to fail this exit code the next time an ad-hoc command writes to it." \
          "$AAI_TW_VERB" >&2
        # Spec-AC-01/D1: exactly one line naming the shipping repository path
        # as this command's working tree, printed only here - a clean ad-hoc
        # run (Spec-AC-02) and a suite/framework run (D3) never print it.
        echo "AAI-ADHOC: $AAI_TW_ROOT was this command's working tree (the shipping repository, not a disposable checkout)." >&2
        # D5: opt-in teeth. A wrapped command that already failed keeps its own
        # non-zero status - a real failure outranks the guard. The watchdog
        # path never reaches here with TIMED_OUT=1 meaningfully affected: the
        # final exit sequence below checks TIMED_OUT before STATUS, so 124
        # still outranks 12 unconditionally.
        if [ "${AAI_SHIPPING_WRITE_FATAL:-0}" = "1" ] && [ "$STATUS" -eq 0 ]; then
          STATUS=12
        fi
      else
        aai_tripwire_report "$AAI_TW_BEFORE" "$AAI_TW_AFTER" \
          "the wrapped command [$AAI_CMD_DESC]" "AAI-TRIPWIRE" "" "$AAI_TW_VERB" >&2
      fi
      ;;
    unavailable)
      # Two opposite cases hide behind one `unavailable`, and the library keeps
      # them apart (aai_tripwire_usable). BEFORE taken, AFTER missing: the
      # wrapped command took the repository (or git) down with it — news about
      # THIS run, so it is reported (report-only, the exit code stays the
      # command's own). BEFORE already unusable: the tripwire could never arm in
      # this environment — a constant of the machine, not an observation of the
      # command — so the wrapper says nothing per run. Measured on the WSL1 CI
      # leg, where git cannot read the /mnt/d checkout: the note fired on EVERY
      # Windows invocation, and across the WSL1 boundary its stderr write
      # displaced aai-run-tests.ps1's own `AAI-BRANCH: WSL` diagnostic, so the
      # line's only lasting effect there was to destroy another one. The
      # load-bearing funnel still names the case where it costs nothing:
      # tests/skills/test-framework.sh prints `tripwire NOT ARMED` on the
      # suite's own progress line.
      if aai_tripwire_usable "$AAI_TW_BEFORE"; then
        echo "AAI-TRIPWIRE: NOTE - the after-snapshot of $AAI_TW_ROOT could not be taken; the wrapped command left the repository unreadable, so this run is NOT attested clean." >&2
      fi
      ;;
  esac
  rm -f "$AAI_TW_BEFORE" "$AAI_TW_AFTER"
fi

if [ "$TIMED_OUT" -eq 1 ]; then
  echo "aai-run-tests: TIMED OUT after ${TIMEOUT}s with no progress -- raise the ceiling with AAI_TEST_TIMEOUT=<seconds>" >&2
  aai_capture_friction 124 stalled_progress medium low
  exit 124
fi
exit "$STATUS"
