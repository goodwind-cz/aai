#!/usr/bin/env bash
#
# AAI Skills Test Framework
# Runs comprehensive tests for all AAI skills
#
# Usage:
#   bash tests/skills/test-framework.sh [OPTIONS]
#
# Options:
#   --skill SKILL    Test specific skill only (e.g., aai-share). Repeatable:
#                    `--skill a --skill b` runs both in one invocation so
#                    PARALLEL_WIDTH applies (CI selected mode uses this).
#   --fix            Auto-fix common issues
#   --verbose        Show detailed output
#   --help           Show this help message
#
# Exit codes:
#   0 - All tests passed
#   1 - Some tests failed
#   2 - Framework error (setup failed, invalid arguments)

set -euo pipefail

# Script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# qgrep / qhead: readers that consume stdin to EOF before grep/head sees it,
# so a producer is never SIGPIPE'd under `pipefail` (round 10). The runner is
# copied standalone into fixture trees by three suites, so it must not depend
# on its sibling lib being copied too: source it when present, else define
# the same two functions inline.
if [[ -f "$SCRIPT_DIR/lib/pipe-safe.sh" ]]; then
  . "$SCRIPT_DIR/lib/pipe-safe.sh"
else
  qgrep() { local _t _rc; _t="$(mktemp "${TMPDIR:-/tmp}/aai-qgrep.XXXXXX" 2>/dev/null || mktemp /tmp/aai-qgrep.XXXXXX)" || return 1; cat > "$_t"; _rc=0; command grep "$@" "$_t" || _rc=$?; rm -f "$_t"; return "$_rc"; }
  qhead() { local _t _rc; _t="$(mktemp "${TMPDIR:-/tmp}/aai-qhead.XXXXXX" 2>/dev/null || mktemp /tmp/aai-qhead.XXXXXX)" || return 1; cat > "$_t"; _rc=0; command head "$@" "$_t" || _rc=$?; rm -f "$_t"; return "$_rc"; }
fi
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Container daemon isolation (CHANGE test-residue-safe-cleanup). Every suite
# this framework runs, and everything those suites start, sees daemon
# addresses that do not exist, so no test can reach a real container daemon
# whatever it does. There is no opt-in here: no AAI suite needs a daemon.
# AAI_RESIDUE_IN_TEST marks the run as a test, so a nested aai-run-tests.sh
# cleanup refuses any CLI but the test stub; the wrapper's opt-in and run id
# are dropped so no suite inherits them from the caller.
SUITE_TEMP_CALLER_IN_TEST="${AAI_RESIDUE_IN_TEST:-}"
SUITE_TEMP_CALLER_TMPDIR="${TMPDIR:-}"
aai_isolate_container_daemon() {
  export DOCKER_HOST='unix:///nonexistent/aai-test-no-docker.sock'
  export CONTAINER_HOST='unix:///nonexistent/aai-test-no-docker.sock'
  export CONTAINERD_ADDRESS='/nonexistent/aai-test-no-containerd.sock'
  export DOCKER_CONTEXT='default'
  export AAI_RESIDUE_IN_TEST=1
  unset AAI_TEST_DOCKER AAI_TEST_RUN_ID AAI_TEST_RUN_START
}
aai_isolate_container_daemon

# Shipping-repository write tripwire (spec-suites-must-not-touch-the-shipping-repo).
# This is the funnel CI runs, so it is the load-bearing placement: a tripwire
# only in .aai/scripts/aai-run-tests.sh would miss CI entirely.
TRIPWIRE_LIB="$PROJECT_ROOT/.aai/scripts/lib/repo-tripwire.sh"
if [[ ! -f "$TRIPWIRE_LIB" ]]; then
  echo "[FAIL] tripwire library not found: $TRIPWIRE_LIB" >&2
  echo "       Refusing to run suites unguarded — a suite that writes to the" >&2
  echo "       shipping repository would pass quietly." >&2
  exit 2
fi
# shellcheck source=../../.aai/scripts/lib/repo-tripwire.sh
source "$TRIPWIRE_LIB"

# Serialised appends to the append-only run ledger. Required from the moment
# suites can run concurrently: see the library header for why the guarantee
# must belong to the FILE rather than to today's payload size. Absent library
# is fatal for the same reason the tripwire's is — a run that silently appends
# unlocked is a run whose ledger cannot be trusted afterwards.
APPEND_LOCK_LIB="$PROJECT_ROOT/.aai/scripts/lib/append-lock.sh"
if [[ ! -f "$APPEND_LOCK_LIB" ]]; then
  echo "[FAIL] append-lock library not found: $APPEND_LOCK_LIB" >&2
  echo "       Refusing to run: concurrent appends to the run ledger would" >&2
  echo "       interleave and no reader would notice." >&2
  exit 2
fi
# shellcheck source=../../.aai/scripts/lib/append-lock.sh
source "$APPEND_LOCK_LIB"

# Advisory progress heartbeat (Spec-AC-09, role-progress-heartbeat / seam 5).
# Deliberately NOT fatal when absent, unlike the two libraries above: a
# heartbeat's whole contract (heartbeat.mjs header) is that a role's — or
# here, a SWEEP's — own outcome must never move because of it. A missing
# script, a missing `node`, or a failing write must degrade to silence, never
# to a framework error.
HEARTBEAT_SCRIPT="$PROJECT_ROOT/.aai/scripts/heartbeat.mjs"

# Known-offender ratchet (D8). The tripwire landed on a tree that ALREADY had
# four suites writing to the shipping repository, so failing every one of them
# on day one would have made CI permanently red and the guard unlandable. The
# four were listed here instead, and the list is a RATCHET: it only shrinks.
#
# IT IS EMPTY, and that is the point. Disposable-worktree isolation
# (spec-suites-run-in-a-disposable-worktree) removed the cause; all four suites
# were then re-measured one at a time through the real framework and none of
# them reaches the shipping repository UNDER ISOLATION, so the four entries went
# and their four registry items were closed against the measurement
# (spec-drain-the-tripwire-known-offender-list). Every suite is now held to the
# same rule.
#
# Say exactly that and no more. An earlier version of this comment said the four
# "no longer write", which validation measured to be FALSE: at
# AAI_TEST_ISOLATION=0, aai-state and aai-token-capture still write the shipping
# tree. Isolation REDIRECTS those writes, it did not fix the suites, and the
# zero-ALLOWED evidence behind the drain proves unreachability rather than
# repair — the ALLOWED branch cannot be reached at all while isolation holds.
# The drain is still right, but on ONE argument only: removing an exemption can
# only make the guard stricter. Code review caught the other half of an earlier
# wording — "an exemption that cannot fire protects nothing" — contradicting the
# sentence above it. It CAN fire: at AAI_TEST_ISOLATION=0 the entry would have
# converted a FAIL into a green ALLOWED warning, which is exactly the state
# where it mattered. Tracked as fu-drained-suites-still-write-unisolated.
#
# The emptiness is not left to good intentions: it is a LENGTH RATCHET, asserted
# by tests/skills/test-aai-repo-tripwire.sh TEST-014 against a declared maximum
# of zero. What that buys over a bare emptiness assertion is a NAMED NUMBER in
# the diff and a failure that prints count, maximum and the offending entries.
# It does NOT buy a one-line legal edit: validation measured that raising the
# maximum leaves TEST-013 red, so an exemption costs two edits. The earlier
# claim that "the cheapest legal edit keeps the arm alive" overstated it.
#
# The format below is LIVE CODE, not history. tripwire_allowlist_entry splits on
# '|' and tripwire_ratchet_init strips two fields to reach the paths, so the
# parser demands all three fields whether or not an entry exists today. Write a
# two-field entry and its first path is silently eaten as the registry id.
#
# Format, one entry per line:  <suite>|<registry item id>|<path> [<path>...]
#
# Every rule this list obeys exists because the alternative is a hole:
#   - an entry names its registry item, so a suite cannot be exempted without a
#     filed reason somebody has to close;
#   - an entry lists the exact PATHS it covers, so an allowlisted suite that
#     dirties anything else still fails the run — an entry is not blanket
#     permission for the suite that holds it;
#   - a HEAD move is never covered, whoever the suite is (see
#     aai_tripwire_changed_paths);
#   - an allowlisted hit is reported loudly and counted separately, never
#     folded into the attested-clean count.
# A suite that is NOT on this list still fails the run. Nothing goes in here
# without a registry item id.
#
# The list is drained by HAND, deliberately. An earlier version printed a STALE
# line for any entry whose suite "changed nothing in this run", which is true of
# a suite that skipped (exit 42) or crashed — it told the operator to delete a
# live entry and close a real defect as fixed. Draining is a convenience, not
# part of the guard, so it was removed rather than conditioned.
# The multi-line form is deliberate on an empty table: every arm that needs the
# ratchet MECHANISM seeds its own entries by inserting lines after this anchor,
# so collapsing it to `=()` would put those lines outside the array.
TRIPWIRE_KNOWN_OFFENDERS=(
)

# The ratchet's own paths are additionally CONTENT-HASHED around EVERY suite,
# listed or not — the one place where the D7 status-class limit is closed rather
# than accepted, and it is closed here because the ratchet is what would
# otherwise manufacture the masking it is exempted under. Left status-only, the
# first allowlisted suite dirties docs/INDEX.md, and from that suite onward
# every later write to that same path leaves `git status --porcelain=v1`
# byte-identical: the writer prints a bare PASS and is counted attested clean.
# Measured, not feared — an
# UNLISTED suite writing docs/INDEX.md after aai-hitl-propagation had dirtied it
# passed a full framework run at exit 0 with the write landed. Hashing this
# fixed, tiny path set costs one read per ratchet path per suite, adds no `git`
# call (Spec-AC-05's pair budget is untouched), and makes Spec-AC-06's "a suite
# that is not on the list still fails" true for these paths instead of true only
# until the ratchet fires.
#
# With the table drained this set WOULD BE empty, and the D7 status-class blind
# spot would be back for those three paths — not because the ratchet still masks
# them, but because a FAILING suite does not revert its write either, so a second
# writer of the same path later in the same run still leaves porcelain
# byte-identical. Validation measured exactly that: without the floor below, the
# second same-run writer of docs/INDEX.md prints a bare PASS and is counted
# attested clean with the write landed.
# FIXED here rather than filed, because this scope CAUSED it. Deriving the
# hashed set from the exemption table coupled two unrelated questions — "which
# suite is forgiven" and "which path is worth hashing" — so draining the table
# silently emptied the hash half. The floor below decouples them: these three
# paths are hashed on every run whether or not anything is exempt. They are the
# three a suite has ever actually written (the four drained entries named these
# and nothing else), and they are the ones the D7 status-class blind spot hurts
# most, because they are regenerated artifacts a second writer can leave
# byte-identical in porcelain. The table's paths are still added on top.
TRIPWIRE_ALWAYS_WATCH=(
  "docs/INDEX.md"
  "docs/ai/overview.html"
  "docs/ai/overview-data.json"
)
TRIPWIRE_WATCH_PATHS=("${TRIPWIRE_ALWAYS_WATCH[@]}")
TRIPWIRE_HASH_DEGRADED=false

# tripwire_allowlist_entry <suite> — echoes "<id>|<paths>" for a listed suite,
# and returns 1 for an unlisted one.
tripwire_allowlist_entry() {
  local suite="$1" entry
  for entry in "${TRIPWIRE_KNOWN_OFFENDERS[@]:-}"; do
    if [[ -n "$entry" && "${entry%%|*}" == "$suite" ]]; then
      echo "${entry#*|}"
      return 0
    fi
  done
  return 1
}

# tripwire_path_listed <path> <space-separated allowlisted paths>
# The split of $2 runs under `set -f`: without it an entry path is a GLOB, and
# `docs/*` would silently cover whatever it happens to match in the framework's
# working directory. Entry paths are matched literally, always. The previous
# noglob state is restored, so this cannot leak into a suite's environment.
tripwire_path_listed() {
  local needle="$1" listed rc=1 tw_pl_reglob=false
  case $- in
    *f*) ;;
    *) tw_pl_reglob=true; set -f ;;
  esac
  for listed in $2; do
    if [[ "$needle" == "$listed" ]]; then
      rc=0
      break
    fi
  done
  if [[ "$tw_pl_reglob" == "true" ]]; then
    set +f
  fi
  return "$rc"
}

# tripwire_ratchet_init — validate the table once, and derive the set of paths
# whose CONTENT is watched. Two collisions the table cannot report on its own
# are named here rather than left to the first-match lookup:
#   - a second entry for the same suite is unreachable, so one of the two path
#     lists is not in force and nothing would otherwise say which;
#   - a path field carrying a glob metacharacter matches nothing (paths are
#     compared literally), so the entry exempts less than its author thinks.
tripwire_ratchet_init() {
  local entry suite paths p seen_suites="" seen_paths="" tw_ri_reglob=false
  # Seed the dedup set with the always-watch floor, or a table entry naming one
  # of those three would append it a second time and the path would be hashed
  # twice per snapshot.
  for p in "${TRIPWIRE_ALWAYS_WATCH[@]}"; do
    seen_paths="$seen_paths $p"
  done
  case $- in
    *f*) ;;
    *) tw_ri_reglob=true; set -f ;;
  esac
  for entry in "${TRIPWIRE_KNOWN_OFFENDERS[@]:-}"; do
    if [[ -z "$entry" ]]; then
      continue
    fi
    suite="${entry%%|*}"
    paths="${entry#*|}"
    paths="${paths#*|}"
    if [[ " $seen_suites " == *" $suite "* ]]; then
      log_warn "Tripwire: DUPLICATE ratchet entry for suite '$suite' — the FIRST entry wins and this one ('$entry') is dead code; its paths are NOT covered"
    else
      seen_suites="$seen_suites $suite"
    fi
    for p in $paths; do
      if [[ -z "$p" ]]; then
        continue
      fi
      case "$p" in
        *[\*\?\[]*)
          log_warn "Tripwire: ratchet entry for '$suite' names path '$p', which contains a glob metacharacter — entry paths are matched literally, so this path exempts nothing. Write the paths out."
          ;;
      esac
      if [[ " $seen_paths " != *" $p "* ]]; then
        seen_paths="$seen_paths $p"
        TRIPWIRE_WATCH_PATHS+=("$p")
      fi
    done
  done
  if [[ "$tw_ri_reglob" == "true" ]]; then
    set +f
  fi

  # Degrade with a NOTE, never silently: without a digest tool the ratchet paths
  # fall back to status-class comparison and D7 re-opens for exactly them.
  local tw_ri_probe="$RUN_DIR/ratchet-hash.probe"
  aai_tripwire_hash_snapshot "$PROJECT_ROOT" "$tw_ri_probe" "${TRIPWIRE_WATCH_PATHS[@]:-}"
  if ! aai_tripwire_hash_usable "$tw_ri_probe"; then
    TRIPWIRE_HASH_DEGRADED=true
    log_warn "Tripwire: no content hasher (shasum / sha256sum / cksum) on this machine — the ${#TRIPWIRE_WATCH_PATHS[@]} ratchet path(s) are compared by git status class only, so a SECOND write to one of them in the same run is invisible (D7)"
  fi
}

# tripwire_union_paths <newline list> <newline list> — one deduplicated,
# blank-free list. A path can arrive from the status comparison, from the
# content hash, or from both.
tripwire_union_paths() {
  printf '%s\n%s\n' "$1" "$2" | awk 'NF && !seen[$0]++'
}

# tripwire_hash_line <path> <newline list of status-changed paths> — the report
# line for one content-hash hit. "git status class unmoved" is a CLAIM about
# what the status comparison saw, so it is printed only for a path the status
# comparison did NOT report: a hash hit on a path whose class DID move (every
# ratchet path on a clean checkout, which is every real CI run) is named
# plainly, and appears in the `changed:` list as well.
tripwire_hash_line() {
  if tripwire_path_listed "$1" "$2"; then
    printf 'AAI-TRIPWIRE   content changed (caught by the ratchet-path hash): %s\n' "$1"
  else
    printf 'AAI-TRIPWIRE   content changed (git status class unmoved, caught by the ratchet-path hash): %s\n' "$1"
  fi
}

# --- DISPOSABLE-CHECKOUT ISOLATION (spec-isolation-shares-the-shipping-git) --
# Every suite runs in a throwaway checkout seeded from the WORKING TREE, so a
# suite's writes do not reach the shipping WORKING TREE by accident, and it is
# observable when they do. The checkout is built with `git clone --local
# --no-hardlinks` (D1), which gives it its OWN git administrative surface
# instead of a linked worktree's: `git -C <checkout> rev-parse
# --git-common-dir` resolves inside the checkout's own `.git`, never the
# shipping repository's, and `iso_separated` (D3, below) gates on exactly that
# property before a suite is ever counted isolated. Under the linked-worktree
# mechanism this replaced, refs, `.git/config` and `.git/hooks` were reachable
# from inside the checkout in ONE command (measured; the defect this scope
# closes). What this closes is the ordinary path — a suite resolving its own
# root and writing there — not a determined one. That is not closed here. The
# tripwire above is deliberately left armed on the real checkout: if isolation
# is complete it simply never fires, and if it fires that is information.
#
# KNOWN LIMIT, accepted by the owner on 2026-12-31 (hardcoded-path-defeats-
# suite-isolation). A suite that writes to a literal path in the shipping
# checkout is still counted isolated. The tripwire turns the run red when the
# file was clean before. It does NOT notice a write to a gitignored file, or to
# a file that was already modified, except the paths in TRIPWIRE_ALWAYS_WATCH.
# No suite is known to do this; none was searched for.
#
# Seeded from the working tree, not from HEAD, because the checkout is built
# from a COMMIT: uncommitted edits and brand-new untracked suite files
# would be invisible, and a TDD RED could never go red. Measured on the naive
# form: a new suite reports `No such file or directory` and is counted a test
# failure. Three things are therefore replayed into the checkout —
#   1. the tracked diff, staged and unstaged, binary-safe (`git diff HEAD`);
#   2. the untracked-but-not-ignored files (a brand-new suite is exactly this);
#   3. the gitignored per-dev files suites READ. Without (3) four assertion
#      groups silently become PASSING SKIPS — check-state TEST-010/TEST-002,
#      orchestration-mode TEST-016 and orchestration-dispatch's repo-wide gate
#      all skip when docs/ai/STATE.yaml is absent, which is a greener run that
#      tests less: the exact failure mode the tripwire exists to prevent.
# The seed list is overridable (AAI_TEST_ISOLATION_SEED) so a downstream project
# with different per-dev files does not have to fork this file.
ISOLATION_SEED_PATHS="${AAI_TEST_ISOLATION_SEED:-docs/ai/STATE.yaml docs/ai/LOOP_TICKS.jsonl docs/ai/hitl-channel.json}"
ISOLATION_ENABLED=true
ISOLATION_WHY=""
# At most one live disposable checkout at a time (each suite's is destroyed
# before the next is made); the array is what the signal traps below drain, so a
# watchdog kill or a Ctrl-C cannot leak one.
ISOLATION_BASES=()

iso_git() { git --no-optional-locks -C "$PROJECT_ROOT" "$@"; }

# iso_probe — decide ONCE whether isolation is possible, and name the reason
# when it is not (Constitution art. 4: degrade with a NOTE, never silently).
iso_probe() {
  if [[ "${AAI_TEST_ISOLATION:-1}" == "0" ]]; then
    ISOLATION_ENABLED=false
    ISOLATION_WHY="AAI_TEST_ISOLATION=0"
  elif ! command -v git >/dev/null 2>&1; then
    ISOLATION_ENABLED=false
    ISOLATION_WHY="git not found"
  elif ! iso_git rev-parse --verify -q HEAD >/dev/null 2>&1; then
    ISOLATION_ENABLED=false
    ISOLATION_WHY="$PROJECT_ROOT is not a git checkout with a commit to branch from"
  fi
}

# iso_note_reason <reason> — add one reason to the DISTINCT set the summary
# reports. Membership is tested against the delimited form ('; ' on both sides)
# so a reason that is a prefix or a substring of another still gets its own
# entry — "git not found" must not be swallowed by a longer reason containing
# those words.
iso_note_reason() {
  local r="$1"
  [[ -n "$r" ]] || return 0
  case "; $ISOLATION_REASONS; " in
    *"; $r; "*) return 0 ;;
  esac
  ISOLATION_REASONS="${ISOLATION_REASONS:+$ISOLATION_REASONS; }$r"
}

# seed_note_reason <reason> — the same DISTINCT set, for the seeding axis. A
# twin rather than a shared helper on purpose: bash 3.2.57 is a supported host,
# it has no name references, and the eval form that would be needed to write one
# generic function is a worse thing to have in a test funnel than six duplicated
# lines. Membership is tested against the delimited form for the same reason as
# above — a reason that is a substring of another must still get its own entry.
seed_note_reason() {
  local r="$1"
  [[ -n "$r" ]] || return 0
  case "; $SEEDING_REASONS; " in
    *"; $r; "*) return 0 ;;
  esac
  SEEDING_REASONS="${SEEDING_REASONS:+$SEEDING_REASONS; }$r"
}

# iso_seed_fail <reason> — one failing seeding step. It downgrades the PER-SUITE
# status and notes the run-level reason; it counts NOTHING, so however many steps
# fail for one suite that suite is still counted exactly once, at the single
# increment site in run_test.
#
# Noting the reason HERE rather than at the increment site is the one deliberate
# difference from the isolation axis, and it is safe by construction: a suite can
# fail two steps, so its reason is not one string, and every `return 1` path in
# iso_create is BEFORE the first seeding step — so a reason can only be recorded
# on a run of iso_create that goes on to succeed and therefore to be counted.
iso_seed_fail() {
  ISO_LAST_SEED="partial"
  seed_note_reason "$1"
}

# iso_create <skill> — make a fresh disposable checkout seeded from the working
# tree and publish it in ISO_LAST_WT, or return 1.
#
# It sets a global instead of echoing the path, and that is load-bearing: a
# command substitution runs in a SUBSHELL, so `ISOLATION_BASES+=(...)` inside
# one is invisible to the parent and the signal traps below would then drain an
# empty list. Measured — with the echoing form, a watchdog kill left both the
# directory and the `git worktree list` registration behind.
#
# ISO_LAST_SEED rides along for the same reason and by the same mechanism: the
# seeding steps below are the only place that knows a copy failed, and a caller
# cannot read a variable a subshell set.
ISO_LAST_WT=""
ISO_LAST_SEED="seeded"
# ISO_LAST_DEGRADED_WHY carries the D3 gate's own reason string out of
# iso_create when the gate fires INSIDE it (see the gate call below); empty
# whenever iso_create fails for any other reason, so run_test's caller-side
# fallback ("no disposable checkout could be made") is unchanged for those.
ISO_LAST_DEGRADED_WHY=""
iso_create() {
  local skill="$1" base wt patch f d uname uemail
  local n_untracked=0 n_untracked_fail=0 first_untracked_fail=""
  local n_seed=0 n_seed_fail=0 first_seed_fail=""
  ISO_LAST_WT=""
  ISO_LAST_SEED="seeded"
  ISO_LAST_DEGRADED_WHY=""
  base="$(mktemp -d "${TMPDIR:-/tmp}/aai-iso-${skill}.XXXXXX" 2>/dev/null)" || return 1
  [[ -n "$base" && "$base" == /* ]] || return 1
  # SYMLINKS RESOLVED, and this is load-bearing, not tidiness. On macOS $TMPDIR
  # is under /var, which is a symlink to /private/var. Every .mjs CLI in this
  # repository guards its entry point with
  # `path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)`;
  # path.resolve keeps the symlinked spelling while import.meta.url carries the
  # real one, so from an unresolved checkout the guard is FALSE, main() never
  # runs, and the CLI exits 0 having printed nothing. Measured: with the raw
  # mktemp path, tests/skills/test-aai-hitl-propagation.sh TEST-010/011/012 got
  # empty stdout at exit 0 from orchestration-dispatch.mjs and read as three
  # assertion failures. `pwd -P` is a no-op wherever TMPDIR is already real.
  base="$(cd "$base" 2>/dev/null && pwd -P)" || return 1
  [[ -n "$base" && "$base" == /* ]] || return 1
  wt="$base/wt"
  # spec-isolation-shares-the-shipping-git D1: a per-suite `git clone --local
  # --no-hardlinks` OWNS its git administrative surface, instead of a linked
  # worktree, whose `git rev-parse --git-common-dir` resolves straight back
  # into the shipping `.git` — measured reachable for refs, `.git/config` and
  # `.git/hooks` in one command from inside a linked checkout.
  # `--no-hardlinks` over the default (hardlinking) form: hardlinking loose
  # objects one at a time measured SLOWER on APFS, and over the `--shared`
  # form, which writes `objects/info/alternates` pointing back into the
  # shipping `.git` — a literal path back into the surface this scope exists
  # to remove.
  if ! iso_git clone --local --no-hardlinks --quiet "$PROJECT_ROOT" "$wt" >/dev/null 2>&1; then
    rm -rf "$base"
    return 1
  fi
  # A clone lands ON a branch; today's worktree is detached, so
  # `git rev-parse --abbrev-ref HEAD` must keep answering the literal `HEAD`.
  if ! git -C "$wt" checkout --detach --quiet HEAD >/dev/null 2>&1; then
    rm -rf "$base"
    return 1
  fi
  ISOLATION_BASES+=("$base")
  # D3 THE GATE (spec-isolation-shares-the-shipping-git) — the EARLY half,
  # evaluated HERE rather than only in run_test (review N-1): everything below
  # this point — the origin-defang below, the ref-parity fetch and the two
  # identity `config` calls — targets "$wt" on the assumption it is an owned
  # clone. Under the regression this gate exists to catch (a linked worktree
  # instead of a clone), those commands land in the SHIPPING `.git/config`,
  # once per suite, before a caller-side-only check would ever run — measured
  # (review N-1): `git -C "$wt" config user.name` from inside a linked
  # worktree wrote the source repository's local config. Gating first here
  # means no command below this line ever runs against a checkout that has
  # not already proven its own git surface is separated. run_test still runs
  # a LATE half of the same gate on ISO_LAST_WT after seeding, catching a
  # surface disturbed later than this early call can see (TEST-209/210).
  if ! iso_separated "$wt"; then
    ISO_LAST_DEGRADED_WHY="the disposable checkout's git surface still resolves to the shipping repository"
    iso_destroy "$base"
    iso_bases_forget "$base"
    return 1
  fi
  # spec-isolation-shares-the-shipping-git FINDING 1 (bot review, PR #299): a
  # clone's `origin` remote is the clone SOURCE — $PROJECT_ROOT, the shipping
  # repository — so a push to `origin` from inside the disposable checkout
  # (measured: the doc-number reservation push in allocate-doc-number.mjs, or
  # a bare `git push origin ...`) writes straight into the shipping
  # repository, bypassing the separate common directory D1 otherwise
  # delivers. Measured over the whole suite corpus: every `git push origin` /
  # `git fetch origin` / `git ls-remote origin` runs inside a suite's OWN
  # nested fixture (its own `git init` plus its own `git remote add origin
  # <bare>`), never against "$wt" itself; the read-only `origin/main` /
  # `origin/HEAD` resolution six suites rely on (D1) reads the
  # `refs/remotes/origin/*` NAMESPACE the clone and the ref-parity fetch below
  # populate, which does not depend on `origin`'s URL at all. `git remote
  # remove origin` is rejected: it also PRUNES `refs/remotes/origin/*`, which
  # would break that resolution. Repointing the URL to a path that cannot
  # exist leaves the refs alone and turns any push or fetch through `origin`
  # into an immediate, loud failure instead of a silent write into the
  # shipping repository. Placed AFTER the gate above, not before it: a linked
  # worktree of a fixture that never configured `origin` at all makes a
  # `remote set-url` fail for an unrelated reason (no such remote) and must
  # not be allowed to steal the gate's own named reason (TEST-203/210) — the
  # gate is what proves "$wt" is an owned clone before this command assumes
  # it. A failure here means the checkout cannot be trusted to keep `origin`
  # from reaching the shipping repository, so it is treated exactly like a
  # gate failure: degraded, same reason, checkout destroyed.
  if ! git -C "$wt" remote set-url origin "$wt/.git/ORIGIN-DISABLED-BY-ISOLATION" >/dev/null 2>&1; then
    ISO_LAST_DEGRADED_WHY="the disposable checkout's git surface still resolves to the shipping repository"
    iso_destroy "$base"
    iso_bases_forget "$base"
    return 1
  fi
  # Ref parity, best-effort like the seeding steps below: a bare local clone
  # carries full history but only ONE local head and a rewritten `origin/*`,
  # which breaks the suites that resolve a base ref as `origin/main` falling
  # back to `main`. A checkout with fewer refs is still a separated checkout,
  # so a fetch failure here does not change the isolation verdict.
  git -C "$wt" fetch -q --no-tags "$PROJECT_ROOT" \
    "+refs/heads/*:refs/heads/*" "+refs/remotes/*:refs/remotes/*" >/dev/null 2>&1 || true
  # Identity, also best-effort: a clone does not inherit the source
  # repository's LOCAL config, so on a host where identity is repo-local only
  # a fixture that commits inside the checkout would fail with "Please tell
  # me who you are" without this.
  uname="$(iso_git config --get user.name 2>/dev/null)"
  [[ -z "$uname" ]] || git -C "$wt" config user.name "$uname" >/dev/null 2>&1 || true
  uemail="$(iso_git config --get user.email 2>/dev/null)"
  [[ -z "$uemail" ]] || git -C "$wt" config user.email "$uemail" >/dev/null 2>&1 || true
  # THE THREE SEEDING STEPS. Each one may fail without aborting the run — that
  # tolerance is deliberate and is KEPT: a single unreadable file in someone's
  # working tree must not take out every suite. What changes is that the failure
  # is now named. Every step below branches instead of swallowing, so `|| true`
  # has become `else say so`.
  #
  # STEP 1 — replay the tracked working-tree diff. Two distinct failures, because
  # they mean different things: the diff could not be CAPTURED (git failed, or the
  # patch could not be written), and the diff could not be APPLIED. An empty patch
  # is neither — it means there was no work to do.
  patch="$base/working-tree.patch"
  if ! iso_git diff HEAD --binary > "$patch" 2>/dev/null; then
    iso_seed_fail "the working-tree diff could not be captured"
    log_warn "Seeding: '$skill' — the working-tree diff could not be captured, so its disposable checkout is plain HEAD and every uncommitted edit is invisible to it"
  elif [[ -s "$patch" ]] && ! git -C "$wt" apply --whitespace=nowarn "$patch" >/dev/null 2>&1; then
    iso_seed_fail "the working-tree diff could not be replayed"
    log_warn "Seeding: '$skill' — the working-tree diff could not be replayed into its disposable checkout, so it runs against HEAD and uncommitted edits are invisible to it"
  fi

  # STEP 2 — the untracked-but-not-ignored files. A brand-new suite file is
  # exactly this, so a failure here is the one that can remove a suite from its
  # own checkout. ONE note per suite naming the count and the first offender,
  # never one per file: 83 suites times N files is a flood, and a flood is the
  # other way to be unreadable.
  # fu-seed-step2-enumeration-silent: `ls-files` stderr used to be discarded
  # outright, so an unreadable directory (permission denied, mid-enumeration)
  # made the listing silently PARTIAL — git still exits 0 with only a
  # warning, so nothing below ever learned a directory's worth of untracked
  # content was skipped. That stderr is now captured to a file beside the
  # patch (same subshell boundary as the loop below: `cmd | <(...)` and the
  # loop itself both run detached from this function's own variables) and
  # checked once the enumeration finishes.
  ls_err="$base/ls-files-stderr"
  while IFS= read -r -d '' f; do
    n_untracked=$((n_untracked + 1))
    d="$(dirname "$f")"
    [[ "$d" == "." ]] || mkdir -p "$wt/$d" 2>/dev/null || true
    if ! cp -p "$PROJECT_ROOT/$f" "$wt/$f" 2>/dev/null; then
      n_untracked_fail=$((n_untracked_fail + 1))
      [[ -n "$first_untracked_fail" ]] || first_untracked_fail="$f"
    fi
  done < <(iso_git ls-files --others --exclude-standard -z 2>"$ls_err")
  if [[ "$n_untracked_fail" -gt 0 ]]; then
    iso_seed_fail "an untracked file could not be copied into the disposable checkout"
    log_warn "Seeding: '$skill' — $n_untracked_fail of $n_untracked untracked file(s) could not be copied into its disposable checkout (first: $first_untracked_fail); a brand-new suite lost here is missing from its own checkout"
  fi
  if [[ -s "$ls_err" ]]; then
    iso_seed_fail "the untracked-file enumeration could not read part of the working tree"
    log_warn "Seeding: '$skill' — the untracked-file enumeration could not read part of the working tree ($(head -n 1 "$ls_err")), so untracked content under it may be silently missing from its own checkout"
  fi
  rm -f "$ls_err" 2>/dev/null || true

  # STEP 3 — the gitignored per-dev files suites READ. A loss here is the
  # quietest failure of the three: the suite still runs, finds the file absent,
  # and turns its assertion into a passing skip.
  for f in $ISOLATION_SEED_PATHS; do
    [[ -f "$PROJECT_ROOT/$f" ]] || continue
    n_seed=$((n_seed + 1))
    d="$(dirname "$f")"
    [[ "$d" == "." ]] || mkdir -p "$wt/$d" 2>/dev/null || true
    if ! cp -p "$PROJECT_ROOT/$f" "$wt/$f" 2>/dev/null; then
      n_seed_fail=$((n_seed_fail + 1))
      [[ -n "$first_seed_fail" ]] || first_seed_fail="$f"
    fi
  done
  if [[ "$n_seed_fail" -gt 0 ]]; then
    iso_seed_fail "a seed path could not be copied into the disposable checkout"
    log_warn "Seeding: '$skill' — $n_seed_fail of $n_seed seed path(s) could not be copied into its disposable checkout (first: $first_seed_fail); a suite that reads one of them degrades to a passing skip"
  fi
  ISO_LAST_WT="$wt"
}

# iso_destroy <base> — remove the checkout. A clone never registers anything
# in the shipping repository (D1), so there is no admin entry to clear here:
# unlike a linked worktree, a plain `rm -rf` of the checkout's own directory
# is the whole cleanup. This also retires `iso_deregister`, the last code path
# in this harness that reached into `<shipping>/.git/worktrees/` and `rm -rf`d
# an entry there — the hazard it existed for (`git worktree prune`
# deregistering a live-but-unreachable operator worktree, measured on git
# 2.50.1) cannot occur when the harness never calls `git worktree` against the
# shipping repository at all.
iso_destroy() {
  local base="$1"
  [[ -n "$base" && "$base" == /* ]] || return 0
  rm -rf "$base" 2>/dev/null || true
  return 0
}

# iso_bases_forget <base> — drop exactly the ONE entry naming `base` from
# ISOLATION_BASES, never a wholesale `ISOLATION_BASES=()` reset.
# spec-test-framework-sweep Spec-AC-17 / fu-iso-bases-reset-discards-entries:
# this helper originally existed only so the D3 gate branch did not add a
# THIRD instance of the two pre-existing wholesale-reset sites; both of those
# (suite_prepare's seed-missed branch, suite_run's post-run destroy) now call
# this helper too, so every mid-run retirement of a base — not only the D3
# gate's — drops just its own entry.
iso_bases_forget() {
  local target="$1" b kept=()
  for b in "${ISOLATION_BASES[@]:-}"; do
    [[ -n "$b" && "$b" != "$target" ]] && kept+=("$b")
  done
  ISOLATION_BASES=("${kept[@]:-}")
}

# iso_separated <wt> — spec-isolation-shares-the-shipping-git D3: THE GATE.
# `isolated` means more than "a disposable checkout was made" — it means the
# checkout's own git administrative surface is not the shipping repository's.
# Both sides are resolved through `pwd -P` so a symlinked $TMPDIR (macOS:
# /var -> /private/var) cannot produce a false equal or a false prefix match.
# Not separated — including when either side cannot be resolved at all — is
# the fail-closed default (`return 1`), because a probe that cannot answer
# must never be read as a pass.
iso_separated() {
  local wt="$1" iso_gcd iso_common ship_gcd ship_common
  # HAZ-CD: the git-common-dir output is resolved into a variable and checked
  # non-empty BEFORE it is ever handed to `cd` — `cd ""` is a silent no-op that
  # returns 0 and leaves you where you already were (measured: bash, dash and
  # /bin/sh all agree), so letting a failed `git rev-parse` fall straight into
  # `cd "$(...)"` would leave `pwd -P` reporting the CALLER's own directory —
  # non-empty, not equal to the other side, not prefixed by $PROJECT_ROOT — and
  # a probe that could not answer would read as separated. Never let `cd`
  # decide the verdict by its own exit code alone.
  [[ -n "$wt" && "$wt" == /* ]] || return 1
  iso_gcd="$(cd "$wt" 2>/dev/null && git --no-optional-locks rev-parse --git-common-dir 2>/dev/null)"
  [[ -n "$iso_gcd" ]] || return 1
  iso_common="$(cd "$wt" 2>/dev/null && cd "$iso_gcd" 2>/dev/null && pwd -P 2>/dev/null)"
  [[ -n "$iso_common" ]] || return 1
  [[ -n "$PROJECT_ROOT" && "$PROJECT_ROOT" == /* ]] || return 1
  ship_gcd="$(cd "$PROJECT_ROOT" 2>/dev/null && git --no-optional-locks rev-parse --git-common-dir 2>/dev/null)"
  [[ -n "$ship_gcd" ]] || return 1
  ship_common="$(cd "$PROJECT_ROOT" 2>/dev/null && cd "$ship_gcd" 2>/dev/null && pwd -P 2>/dev/null)"
  [[ -n "$ship_common" ]] || return 1
  [[ "$iso_common" != "$ship_common" ]] || return 1
  case "$iso_common" in
    "$PROJECT_ROOT"/*) return 1 ;;
  esac
  return 0
}

iso_cleanup_all() {
  local b f
  for b in "${ISOLATION_BASES[@]:-}"; do
    [[ -n "$b" ]] && iso_destroy "$b"
  done
  ISOLATION_BASES=()
  # THE CONCURRENT HALF (spec-sweep-runs-in-parallel). A wave's checkouts are
  # made inside BACKGROUND CHILDREN, and a child's `ISOLATION_BASES+=(...)` is
  # invisible here for exactly the reason iso_create's own header names: a
  # subshell cannot write its parent's array. The array above would therefore
  # be empty at kill time and this trap would drain nothing while up to
  # PARALLEL_WIDTH checkouts were live on disk. Each child publishes its base
  # as a FILE the moment the checkout exists and deletes that file when it
  # destroys the checkout, so the live set is read from disk rather than from
  # an array that was never filled. Bash does not inherit traps into a
  # subshell, so the child cannot clean up after its own kill — the file is
  # the only channel that survives one.
  if [[ -n "${RUN_DIR:-}" && -d "${RUN_DIR:-}" ]]; then
    for f in "$RUN_DIR"/*.isobase; do
      [[ -f "$f" ]] || continue
      b="$(cat "$f" 2>/dev/null)" || b=""
      [[ -n "$b" ]] && iso_destroy "$b"
      rm -f "$f" 2>/dev/null || true
    done
  fi
}

# --- SUITE TEMP DIRECTORIES (test-temp-leftovers) ----------------------------
# Every suite gets a directory of its own as TMPDIR, removed when the suite
# ends. All of them, and the disposable checkouts, live in one root of this run
# with an owner record (.aai/scripts/lib/test-residue.sh), so the next run can
# remove what a killed one left. Started by aai-run-tests.sh, the run already
# has such a root in TMPDIR. A framework inside a test makes no root and sweeps
# nothing; its suites still get their own directories. KEEP_TEST_DIR switches
# all of it off, so that the kept fixtures stay in the caller's TMPDIR.
SUITE_TEMP_LIB="$PROJECT_ROOT/.aai/scripts/lib/test-residue.sh"
SUITE_TEMP_BASE=""
SUITE_TEMP_ROOT=""
SUITE_TEMP_ID=""
SUITE_TEMP_START=""
SUITE_TEMP_PIN=""
SUITE_TEMP_MARK_PIN=""

# suite_temp_lib <function> [args...] — one library call, in this framework's
# own test context and with the shell options the library is written for.
suite_temp_lib() (
  set +eu +o pipefail
  # shellcheck source=../../.aai/scripts/lib/test-residue.sh
  . "$SUITE_TEMP_LIB"
  AAI_RESIDUE_IN_TEST="$SUITE_TEMP_CALLER_IN_TEST"
  "$@"
)

# suite_temp_caller_env <command...> — run a command with the caller's TMPDIR.
# The reuse identity holds TMPDIR; with this run's own root in it no later run
# would ever match.
suite_temp_caller_env() (
  if [[ -n "$SUITE_TEMP_CALLER_TMPDIR" ]]; then export TMPDIR="$SUITE_TEMP_CALLER_TMPDIR"; else unset TMPDIR; fi
  "$@"
)

# suite_temp_names — the aai-* entries of this user in the shared temp
# directories a suite can reach past its TMPDIR (macOS mktemp without a
# template uses the system one). A framework inside a test looks only at the
# TMPDIR it was given.
suite_temp_names() {
  local d
  {
    printf '%s\n' "$SUITE_TEMP_BASE"
    if [[ "${SUITE_TEMP_CALLER_IN_TEST:-0}" == 0 || -f "$SUITE_TEMP_BASE/.aai-test-run" ]]; then
      [[ ! -f "$SUITE_TEMP_BASE/.aai-test-run" ]] || dirname "$SUITE_TEMP_BASE"
      (cd /tmp 2>/dev/null && pwd -P) || true
      (d="$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null)" && [[ -n "$d" ]] && cd "$d" 2>/dev/null && pwd -P) || true
    fi
  } | sort -u | while IFS= read -r d; do
    find "$d" -mindepth 1 -maxdepth 1 -user "$(id -u)" -name 'aai-*' ! -name 'aai-tr-*' -print 2>/dev/null || true
  done | sort
}

suite_temp_init() {
  SUITE_TEMP_BASE="$(cd "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P)" || SUITE_TEMP_BASE=""
  [[ -n "$SUITE_TEMP_BASE" ]] || return 0
  suite_temp_names > "$RUN_DIR/temp-names-before"
  [[ ! -f "$SUITE_TEMP_BASE/.aai-test-run" && -z "${KEEP_TEST_DIR:-}" ]] || return 0
  if [[ ! -f "$SUITE_TEMP_LIB" ]]; then
    log_warn "Temp root: $SUITE_TEMP_LIB not found; what a killed run leaves in $SUITE_TEMP_BASE will not be removed later"
    return 0
  fi
  [[ "$(suite_temp_lib aai_residue_tree_mode)" != off ]] || return 0
  suite_temp_lib aai_residue_stale_sweep "$SUITE_TEMP_BASE" || true
  SUITE_TEMP_ID="$(suite_temp_lib aai_residue_runid_new)" || SUITE_TEMP_ID=""
  SUITE_TEMP_START="$(date +%s)"
  local root
  root="$(suite_temp_lib aai_residue_tmp_create "$SUITE_TEMP_ID" "$SUITE_TEMP_START" "$SUITE_TEMP_BASE")" || root=""
  if [[ -z "$root" ]]; then
    log_warn "Temp root: none could be made in $SUITE_TEMP_BASE; what a killed run leaves there will not be removed later"
    return 0
  fi
  SUITE_TEMP_ROOT="$root"
  SUITE_TEMP_PIN="$(suite_temp_lib aai_residue_dir_identity "$root")" || true
  SUITE_TEMP_MARK_PIN="$(suite_temp_lib aai_residue_file_identity "$root/.aai-test-run")" || true
  # Held open here and in every suite: a root somebody still uses is seen.
  exec 8<"$root/.aai-test-run"
  export TMPDIR="$root"
}

suite_temp_finish() {
  local root="$SUITE_TEMP_ROOT"
  [[ -n "$root" ]] || return 0
  SUITE_TEMP_ROOT=""
  exec 8<&-
  export TMPDIR="$SUITE_TEMP_BASE"
  suite_temp_lib aai_residue_tmp_cleanup "$SUITE_TEMP_ID" "$SUITE_TEMP_START" "$SUITE_TEMP_BASE" "$root" \
    "$SUITE_TEMP_PIN" "$SUITE_TEMP_MARK_PIN" quiet || true
}

# suite_temp_remove <dir> — remove one suite's directory. A directory the suite
# closed to itself is opened first; another filesystem is never entered.
suite_temp_remove() {
  [[ "$1" == /*/aai-s.* && -d "$1" && ! -L "$1" ]] || return 0
  find "$1" -xdev -delete 2>/dev/null && return 0
  find "$1" -xdev -type d ! -perm -700 -exec chmod u+rwx {} \; 2>/dev/null || true
  find "$1" -xdev -delete 2>/dev/null || true
}

# suite_temp_warn — once per run, a warning and never a failure: other
# processes write to the same directories.
suite_temp_warn() {
  [[ -f "$RUN_DIR/temp-names-before" ]] || return 0
  local new n
  new="$(suite_temp_names | comm -13 "$RUN_DIR/temp-names-before" -)" || true
  [[ -n "$new" ]] || return 0
  n="$(printf '%s\n' "$new" | wc -l | tr -d ' ')"
  log_warn "Temp entries: $n new aai-* outside the suites' own temp directories, made by a suite or by another process and not removed: $(printf '%s\n' "$new" | awk 'NR <= 5 { printf "%s%s", (NR > 1 ? ", " : ""), $0 } END { if (NR > 5) printf ", ..." }')"
}

# suite_children_stop — a killed run ends its running suites before it removes
# their directories. Only this shell's own background jobs and what they started.
suite_children_stop() {
  local jobs_now tree i
  jobs_now="$(jobs -p | tr '\n' ' ')"
  [[ -n "${jobs_now// /}" ]] || return 0
  tree="$(ps -axo pid=,ppid= 2>/dev/null | awk -v seed="$jobs_now" '
    { up[$1] = $2 }
    END {
      n = split(seed, s, " "); for (i = 1; i <= n; i++) if (s[i] in up) own[s[i]] = 1
      do { more = 0; for (p in up) if (!(p in own) && (up[p] in own)) { own[p] = 1; more = 1 } } while (more)
      for (p in own) print p
    }')" || true
  [[ -n "$tree" ]] || tree="$jobs_now"
  # shellcheck disable=SC2086
  kill -TERM $tree 2>/dev/null || true
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    # shellcheck disable=SC2086
    kill -0 $tree 2>/dev/null || return 0
    sleep 0.1
  done
  # shellcheck disable=SC2086
  kill -KILL $tree 2>/dev/null || true
}

# A pass and a failure both fall through to the removal at the end of run_test;
# a watchdog kill, a hangup and a Ctrl-C do not, so they are trapped. Bash does
# not run an EXIT trap in a subshell or a command substitution, so this cannot
# fire mid-suite.
trap 'iso_cleanup_all; suite_temp_finish' EXIT
trap 'suite_children_stop; iso_cleanup_all; exit 130' INT
trap 'suite_children_stop; iso_cleanup_all; exit 143' TERM
trap 'suite_children_stop; iso_cleanup_all; exit 129' HUP

# Configuration
RESULTS_DIR="$SCRIPT_DIR/results"
RUN_ID="test-$(date -u +%Y%m%d-%H%M%S)"
RUN_DIR="$RESULTS_DIR/$RUN_ID"
VERBOSE=false
AUTO_FIX=false
SPECIFIC_SKILLS=()

# --- BOUNDED-WIDTH CONCURRENCY (spec-sweep-runs-in-parallel) ---------------
# The sweep was strictly sequential because every suite shared one `.git`.
# That constraint is gone — spec-isolation-shares-the-shipping-git D1 gives
# each suite its own `git clone --local --no-hardlinks` — so the only reasons
# left to run 83 suites one at a time are the tripwire's ATTRIBUTION window
# and the run-record append. Both are handled below rather than widened away.
#
# WHY THE WIDTH IS BOUNDED, and bounded at THIS number:
#   - The critical path of a concurrent sweep is max(longest suite, total/W).
#     Measured on this corpus the longest suite is 227 s and the whole sweep
#     1914 s, so at W=8 the two terms are already level (1914/8 = 239 s).
#     Anything wider buys nothing the longest suite does not already cost.
#   - Every concurrent slot holds a full `git clone --local --no-hardlinks` of
#     the repository on disk for the life of its suite. 83 at once is 83x the
#     .git size in flight and thrashes the disk; 8 is a bounded footprint.
#   - `cpus - 2` leaves the machine usable while a sweep runs and matches the
#     fan-out bound this repository already applies to itself. On a 4-core CI
#     runner it lands at 2, which is the safe default there.
# AAI_TEST_PARALLEL overrides it, and 1 is a FIRST-CLASS value: it takes the
# serial path, which is the pre-existing execution model unchanged, so a
# suspected concurrency effect can always be re-measured against the old model
# without editing anything.
PARALLEL_WIDTH=1
PARALLEL_WHY=""
WAVE_INDEX=0
TOTAL_DISCOVERED=0
# Set for the whole run when at least one attribution window had to be
# re-run serially to attribute a shipping-repository change (see run_queue).
# Reported in the summary so a reader is never left to infer it from
# scrollback.
WAVES_REATTRIBUTED=0
# Sibling of WAVES_REATTRIBUTED counting SUITES rather than windows: a rolling
# window's candidate count varies event to event (Spec-AC-07), so "N window(s)
# re-run" alone no longer says how much work that was.
WAVES_REATTRIBUTED_SUITES=0
# A wave whose change NO suite reproduced when re-run alone. Detection held;
# attribution did not. It is its own counter rather than a fake suite failure,
# because there is no suite to fail — and it gates the exit code beside
# FAILED_TESTS so a detected change can never leave a green run.
TRIPWIRE_WAVE_UNATTRIBUTED=0

parallel_probe() {
  local cpus="" want=""
  # ISOLATION OFF MEANS SERIAL, whatever anyone asked for. This is the boundary
  # of what concurrency can be made safe, and it is worth stating plainly.
  # With isolation ON, a suite runs in its own clone and CANNOT reach the
  # shipping tree by ordinary means; the tripwire is a backstop for the
  # extraordinary case, and run_queue's re-attribution handles it. With
  # isolation OFF, every suite runs directly against the shipping tree, and
  # per-suite attribution of a write is then the ONLY thing standing between
  # those suites and it — a guarantee that a shared window cannot give at any
  # width. So the run gives up the speed rather than the attribution.
  # Degrade with a NOTE, never silently: parallel_why is reported by main.
  if [[ "$ISOLATION_ENABLED" != "true" ]]; then
    PARALLEL_WIDTH=1
    PARALLEL_WHY="isolation is off (${ISOLATION_WHY:-unknown reason}), so every suite runs against the shipping repository and only a per-suite tripwire window can attribute a write to one of them"
    return 0
  fi
  if [[ -n "${AAI_TEST_PARALLEL:-}" ]]; then
    case "$AAI_TEST_PARALLEL" in
      ''|*[!0-9]*)
        PARALLEL_WIDTH=1
        PARALLEL_WHY="AAI_TEST_PARALLEL='$AAI_TEST_PARALLEL' is not a positive integer, so the sweep runs serially"
        return 0
        ;;
    esac
    if [[ "$AAI_TEST_PARALLEL" -lt 1 ]]; then
      PARALLEL_WIDTH=1
      PARALLEL_WHY="AAI_TEST_PARALLEL='$AAI_TEST_PARALLEL' is not a positive integer, so the sweep runs serially"
      return 0
    fi
    PARALLEL_WIDTH="$AAI_TEST_PARALLEL"
    PARALLEL_WHY="AAI_TEST_PARALLEL=$AAI_TEST_PARALLEL"
    return 0
  fi
  cpus="$(getconf _NPROCESSORS_ONLN 2>/dev/null)" || cpus=""
  case "$cpus" in
    ''|*[!0-9]*) cpus="$(sysctl -n hw.ncpu 2>/dev/null)" || cpus="" ;;
  esac
  case "$cpus" in
    ''|*[!0-9]*) cpus=1 ;;
  esac
  want=$(( cpus - 2 ))
  [[ "$want" -ge 1 ]] || want=1
  [[ "$want" -le 8 ]] || want=8
  PARALLEL_WIDTH="$want"
  PARALLEL_WHY="min(8, $cpus cpu(s) - 2)"
}

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Counters
TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0
SKIPPED_TESTS=0
# Evidence reuse (spec-precise-suite-evidence-reuse). A reused suite is reported
# but NOT executed, so it is counted here and nowhere else: TOTAL_TESTS, the
# pass/fail/skip counts and both accounting axes below cover executed suites
# only, which keeps their sum invariants true.
REUSED_TESTS=0
REUSE_HELPER="$PROJECT_ROOT/.aai/scripts/suite-reuse.mjs"
REUSE_HELPER_OK=false
REUSE_OUT=""
TRIPWIRE_FAILED=0
TRIPWIRE_UNATTESTED=0
TRIPWIRE_ALLOWED=0
# Isolation accounting (spec-a-run-must-say-whether-isolation-armed). Two
# counters and a reason set, because "how many suites ran isolated" is the
# question a reader and a CI check both have to be able to answer AFTER the run,
# and until now nothing counted it: the degrade paths were log_warn only, so a
# 1500-line log ended `Passed: 81 (100%)` with isolation off. Every suite lands
# in exactly one of the two — the invariant the summary line and the run ledger
# are both read by is ISOLATION_ISOLATED + ISOLATION_DEGRADED == TOTAL_TESTS.
ISOLATION_ISOLATED=0
ISOLATION_DEGRADED=0
# DISTINCT reasons only, joined with '; '. A fully degraded 83-suite run has one
# reason, not 83 copies of it. A plain string rather than an array: bash 3.2.57
# is a supported host and `local -a x=()` with `${#x[@]}` under `set -u` is a
# hard error there.
ISOLATION_REASONS=""
# Seeding accounting (spec-a-half-seeded-checkout-says-it-is-isolated). The
# SECOND axis, and deliberately not folded into the first: `isolated` says the
# suite ran in a disposable tree, which stays TRUE when that tree was only half
# built. These three say whether it was completely built. Same shape as the two
# above — one per-suite status, ONE increment site, an invariant the summary
# CHECKS: SEEDING_SEEDED + SEEDING_PARTIAL + SEEDING_SKIPPED == TOTAL_TESTS.
# `skipped` is a real state with its own name rather than an absent line:
# either no checkout was made (nothing to seed), or one WAS made and seeded
# but was then destroyed by the D3 gate before any suite could run in it —
# harmonised (review R2-2, 2026-08-28) so both halves of the gate report the
# seeding axis for what a degraded suite actually got, which is nothing.
SEEDING_SEEDED=0
SEEDING_PARTIAL=0
SEEDING_SKIPPED=0
SEEDING_REASONS=""

# Parse arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --skill)
      if [[ $# -lt 2 ]]; then
        echo "--skill requires a skill name"
        echo "Use --help for usage information"
        exit 2
      fi
      case "$2" in
        ''|*[!A-Za-z0-9_-]*)
          echo "Invalid --skill name: $2 (expected [A-Za-z0-9_-]+)"
          echo "Use --help for usage information"
          exit 2
          ;;
      esac
      # Repeatable: CI selected mode passes one --skill per suite so the
      # bounded-width wave path runs them concurrently. Dedup so CORE+SELECTED
      # overlap cannot run a suite twice.
      # bash 3.2.57 + set -u: ${#arr[@]} on an empty array is 0 (safe).
      # "${arr[@]}" on an empty array is unbound (hard error). Only expand
      # [@] after the length check.
      already=0
      if [[ ${#SPECIFIC_SKILLS[@]} -gt 0 ]]; then
        for existing in "${SPECIFIC_SKILLS[@]}"; do
          if [[ "$existing" == "$2" ]]; then already=1; break; fi
        done
      fi
      if [[ "$already" -eq 0 ]]; then
        SPECIFIC_SKILLS+=("$2")
      fi
      shift 2
      ;;
    --fix)
      AUTO_FIX=true
      shift
      ;;
    --verbose)
      VERBOSE=true
      shift
      ;;
    --help)
      grep '^#' "$0" | grep -v '#!/usr/bin/env' | sed 's/^# //'
      exit 0
      ;;
    *)
      echo "Unknown option: $1"
      echo "Use --help for usage information"
      exit 2
      ;;
  esac
done

# Logging functions
log() {
  echo -e "${BLUE}[INFO]${NC} $*"
}

log_success() {
  echo -e "${GREEN}[PASS]${NC} $*"
}

log_fail() {
  echo -e "${RED}[FAIL]${NC} $*" >&2
}

log_skip() {
  echo -e "${YELLOW}[SKIP]${NC} $*"
}

log_warn() {
  echo -e "${YELLOW}[WARN]${NC} $*"
}

log_verbose() {
  if [[ "$VERBOSE" == "true" ]]; then
    echo -e "${BLUE}[DEBUG]${NC} $*"
  fi
}

# Setup results directory
setup_results_dir() {
  # `fu-framework-rundir-same-second`: RUN_ID has SECOND resolution, so two
  # framework processes started inside the same second compute the SAME id,
  # share one RUN_DIR and silently overwrite each other's per-suite artifacts —
  # including the tripwire snapshots a verdict is computed from. Concurrency
  # makes that reachable by ordinary use rather than by a deliberate race.
  #
  # `mkdir` WITHOUT -p is the atomic test-and-set, and it has to be: an
  # `[[ -d ... ]]` check is itself the race — two processes both look, both see
  # nothing, and both proceed with the same id (measured; that is what this
  # code replaced). Exactly one of the two can create the directory; the loser
  # takes a suffixed id. The suffix is applied ONLY on a real collision, so the
  # RUN_ID shape every other reader knows stays `test-YYYYmmdd-HHMMSS`
  # whenever there is nothing to disambiguate.
  # ci-flake-root-causes: the mkdir COMMAND alone is not that test-and-set on
  # every host (two concurrent `mkdir` both exit 0 on the hosted ubuntu-26.04
  # runners, measured), so the claim is aai_claim_dir's O_EXCL owner file.
  mkdir -p "$RESULTS_DIR"
  if ! aai_claim_dir "$RUN_DIR" .run-owner; then
    RUN_ID="$RUN_ID-$$"
    RUN_DIR="$RESULTS_DIR/$RUN_ID"
    mkdir -p "$RUN_DIR"
  fi
  log "Setting up results directory: $RUN_DIR"
  echo "Test run started at $(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RUN_DIR/summary.txt"
}

# Discover all skill test files
discover_tests() {
  if [[ ${#SPECIFIC_SKILLS[@]} -gt 0 ]]; then
    local skill test_file
    for skill in "${SPECIFIC_SKILLS[@]}"; do
      test_file="$SCRIPT_DIR/test-${skill}.sh"
      if [[ -f "$test_file" ]]; then
        echo "$test_file"
      else
        log_fail "Test file not found: $test_file"
        exit 2
      fi
    done
  else
    # Find all test files
    find "$SCRIPT_DIR" -name "test-aai-*.sh" -type f | sort
  fi
}

# Check system dependencies
check_dependencies() {
  log "Checking system dependencies..."

  local deps_ok=true

  # Core dependencies
  for cmd in git bash; do
    if command -v "$cmd" &> /dev/null; then
      local version
      version=$("$cmd" --version 2>&1 | qhead -n1 || echo "unknown")
      log_verbose "$cmd: $version"
    else
      log_fail "Required dependency not found: $cmd"
      deps_ok=false
    fi
  done

  # Optional dependencies (check but don't fail)
  for cmd in npm wrangler pandoc pytest cargo; do
    if command -v "$cmd" &> /dev/null; then
      local version
      version=$("$cmd" --version 2>&1 | qhead -n1 || echo "unknown")
      log_verbose "$cmd: $version"
    else
      log_verbose "$cmd: not found (optional)"
    fi
  done

  if [[ "$deps_ok" == "false" ]]; then
    log_fail "Missing required dependencies"
    exit 2
  fi

  log_success "Dependencies checked"
}

# skill_of <test file> — the suite name a run is reported and filed under.
skill_of() {
  local n
  n="$(basename "$1" .sh)"
  printf '%s\n' "${n#test-}"
}

# reuse_check_run <test file>... — ask the helper which suites may be reported
# reused. Publishes REUSE_OUT (its stdout) and REUSE_HELPER_OK. A missing node or
# helper, or a helper that fails, means reuse is off and every suite executes.
REUSE_MODE=full
reuse_check_run() {
  local f iso=on t0 t1 args=()
  REUSE_OUT=""
  REUSE_HELPER_OK=false
  if ! command -v node >/dev/null 2>&1 || [[ ! -f "$REUSE_HELPER" ]]; then
    REUSE_OUT="OFF helper-missing"
    return 0
  fi
  if [[ ${#SPECIFIC_SKILLS[@]} -gt 0 ]]; then REUSE_MODE=selected; fi
  if [[ "$ISOLATION_ENABLED" != "true" ]]; then iso=off; fi
  for f in "$@"; do args+=(--suite "$(skill_of "$f")"); done
  t0=$(date +%s)
  if REUSE_OUT="$(suite_temp_caller_env node "$REUSE_HELPER" check --root "$PROJECT_ROOT" --run-dir "$RUN_DIR" \
      --mode "$REUSE_MODE" --isolation "$iso" --seed-paths "$ISOLATION_SEED_PATHS" "${args[@]}" 2>/dev/null)"; then
    REUSE_HELPER_OK=true
  else
    REUSE_OUT="OFF helper-failed"
    return 0
  fi
  t1=$(date +%s)
  REUSE_CHECK_SECONDS=$((t1 - t0))
}
REUSE_CHECK_SECONDS=0

# reuse_line <skill> — the helper's REUSE line for a suite, empty when it runs.
reuse_line() {
  local l
  while IFS= read -r l; do
    case "$l" in "REUSE $1 "*) printf '%s\n' "$l"; return 0 ;; esac
  done <<< "$REUSE_OUT"
  return 0
}

# reuse_traced <skill> — true when the helper's check listed a TRACE line for the suite.
reuse_traced() {
  local l
  while IFS= read -r l; do
    [[ "$l" == "TRACE $1" ]] && return 0
  done <<< "$REUSE_OUT"
  return 1
}

# reuse_trace_arm <skill> <iso base> <iso root> — for a declared suite in its own
# disposable checkout: list and hash the checkout and reset every access time
# (the helper's arm). Never touches the shipping repository, never changes a
# verdict: a failing arm only leaves no trace, so nothing is recorded.
reuse_trace_arm() {
  local skill="$1" base="$2" root="$3"
  [[ "$REUSE_HELPER_OK" == "true" && -n "$base" && "$root" != "$PROJECT_ROOT" ]] || return 0
  reuse_traced "$skill" || return 0
  node "$REUSE_HELPER" arm --dir "$root" --run-dir "$RUN_DIR" --suite "$skill" \
    --seed-paths "$ISOLATION_SEED_PATHS" >> "$RUN_DIR/reuse.log" 2>&1 || true
}

# reuse_trace_collect <skill> <iso base> <iso root> — right after the suite, before
# the checkout is destroyed: write which files the suite read, replaced or deleted.
reuse_trace_collect() {
  local skill="$1" base="$2" root="$3"
  [[ "$REUSE_HELPER_OK" == "true" && -n "$base" && "$root" != "$PROJECT_ROOT" ]] || return 0
  reuse_traced "$skill" || return 0
  node "$REUSE_HELPER" collect --dir "$root" --run-dir "$RUN_DIR" --suite "$skill" >> "$RUN_DIR/reuse.log" 2>&1 || true
}

# reuse_report <skill> <index> <total> <REUSE line> — a reused suite is reported
# as REUSED with provenance; it gets no checkout, no tripwire window and no
# PASS result file.
reuse_report() {
  local skill="$1" idx="$2" total="$3" line="$4" run at log ident=""
  run="${line#* run=}"; run="${run%% at=*}"
  at="${line#* at=}"; at="${at%% log=*}"
  log="${line#* log=}"
  if [[ -f "$RUN_DIR/${skill}.reuse-identity.json" ]]; then
    ident="$(sed -n 's/.*"identity":"\([0-9a-f]*\)".*/\1/p' "$RUN_DIR/${skill}.reuse-identity.json" | qhead -n 1)"
  fi
  printf "[%2d/%2d] %-20s ${BLUE}REUSED (run %s, %s, log %s)${NC}\n" "$idx" "$total" "$skill" "$run" "$at" "$log"
  echo "{\"skill\":\"$skill\",\"status\":\"REUSED\",\"reused_from_run\":\"$run\",\"reused_log\":\"$log\",\"identity\":\"$ident\"}" >> "$RUN_DIR/metrics.jsonl"
  REUSED_TESTS=$((REUSED_TESTS + 1))
}

# reuse_settle <skill> <iso status> <seed status> — after an EXECUTED suite is
# reported: a PASS is offered to the helper's record (which refuses unless the
# run was attested, isolated and its inputs did not move), a FAIL or SKIP
# deletes the suite's stale record. Never changes a verdict or the exit code.
reuse_settle() {
  local skill="$1" iso="$2" seed="$3" res=""
  [[ -f "$REUSE_HELPER" ]] && command -v node >/dev/null 2>&1 || return 0
  res="$(cat "$RUN_DIR/${skill}.result" 2>/dev/null)" || res=""
  case "$res" in
    PASS)
      [[ "$REUSE_HELPER_OK" == "true" ]] || return 0
      suite_temp_caller_env node "$REUSE_HELPER" record --root "$PROJECT_ROOT" --run-dir "$RUN_DIR" --suite "$skill" \
        --isolation "$iso" --seeding "$seed" --seed-paths "$ISOLATION_SEED_PATHS" >> "$RUN_DIR/reuse.log" 2>&1 || true
      ;;
    FAIL|SKIP)
      node "$REUSE_HELPER" forget --root "$PROJECT_ROOT" --suite "$skill" >> "$RUN_DIR/reuse.log" 2>&1 || true
      ;;
  esac
}

# suite_progress_line <skill> — the `[ n/ m] name ` prefix, printed WITHOUT a
# newline so a verdict completes the line. Serially it is printed before the
# suite runs (so a 227-second suite is visibly in flight); in a concurrent wave
# it is printed at report time, because W suites cannot share one line.
suite_progress_line() {
  printf "[%2d/%2d] %-20s " "$TOTAL_TESTS" "$TOTAL_DISCOVERED" "$1"
}

# suite_prepare <skill> <test file> — build the disposable checkout and CLASSIFY
# the run on both axes. Publishes its answers in SP_* rather than echoing them:
# a command substitution is a subshell, and the concurrent path calls this from
# inside a background child where a subshell's writes are already invisible
# enough. It counts NOTHING — the counters are bumped once, in suite_report, so
# that a suite prepared in a wave that is later discarded and re-run serially
# (see run_queue) is counted exactly once, for the run that is actually reported.
SP_ISO_BASE=""
SP_ISO_ROOT=""
SP_ISO_TARGET=""
SP_ISO_STATUS="isolated"
SP_ISO_WHY=""
SP_SEED_STATUS="skipped"
suite_prepare() {
  local skill_name="$1" test_file="$2"
  # The suite runs in its own disposable checkout, never in the shipping
  # repository. The framework's OWN artifacts stay behind: $log_file, the
  # snapshot files and metrics.jsonl all live under RUN_DIR in the real tree
  # (D5), so the operator finds the run ledger where it has always been, while
  # everything the SUITE writes under tests/skills/results/ goes with the copy.
  # ONE per-suite verdict, and exactly ONE increment site for it below. Every
  # degrade path assigns iso_status/iso_status_why and nothing else counts, so a
  # suite cannot be counted twice however many paths a later change adds inside
  # this block — the alternative (a counter bumped at each degrade path) breaks
  # the isolated + degraded == total invariant the ledger is read by the first
  # time two paths fire for one suite.
  #
  # The SEEDING verdict rides in the same block and is assigned the moment a
  # checkout EXISTS — before the "is the suite in it" question below, not after.
  # That ordering is the whole reason the denominator is TOTAL_TESTS: a failed
  # untracked copy is what REMOVES a brand-new suite from its own checkout, so
  # the degrade path below and a partial seed are the same event seen twice. A
  # seeding denominator of "isolated suites" would drop exactly that case.
  # 2026-08-28 (review R3-3): one exception to "not after" — the LATE D3 gate
  # branch below (the `iso_separated` failure arm) reassigns `seed_status` to
  # `skipped` AFTER a checkout was made and seeded, because a destroyed
  # checkout's seeding work never reaches the suite (review R2-2). See that
  # branch's own comment for why.
  local iso_base="" iso_root="$PROJECT_ROOT" iso_target="$test_file" iso_rel
  local iso_status="isolated" iso_status_why=""
  local seed_status="skipped"
  if [[ "$ISOLATION_ENABLED" == "true" ]]; then
    if iso_create "$skill_name" && [[ -n "$ISO_LAST_WT" ]]; then
      seed_status="$ISO_LAST_SEED"
      iso_base="$(dirname "$ISO_LAST_WT")"
      if ! iso_separated "$ISO_LAST_WT"; then
        # D3 THE GATE: `isolated` means the MEASURED property, not just "a
        # checkout was made". A checkout whose git surface still resolves to
        # the shipping repository is never counted isolated, however it got
        # that way — including a future mechanism regression, which is the
        # whole reason this probe outlives D1. This is the LATE half of the
        # gate — iso_create (review N-1) already ran the EARLY half right
        # after the checkout existed, before the ref-parity fetch and the two
        # identity `config` calls could reach the shipping repository. This
        # second call is the one that matches the spec's own wording ("after
        # the checkout is built and before the suite runs") and is what
        # catches a git surface disturbed later than the early half can see —
        # TEST-209/210 exercise exactly that.
        #
        # review R2-2: this branch is reached AFTER seeding already ran, so
        # `seed_status` above still carries whatever `ISO_LAST_SEED` recorded
        # for a checkout that is about to be destroyed. The suite that
        # actually executes below runs in `$PROJECT_ROOT`, not in that
        # checkout, so nothing the checkout received reaches it — reporting
        # `seeded` here would describe work done to a tree the suite never
        # sees. Reclassify to `skipped` so this half agrees with the EARLY
        # gate's `elif` below, which never reached the seeding steps at all:
        # both halves now report the seeding axis for what a degraded suite
        # actually got, which is nothing.
        seed_status="skipped"
        iso_status="degraded"
        iso_status_why="the disposable checkout's git surface still resolves to the shipping repository"
        log_warn "Isolation: '$skill_name' runs degraded — the disposable checkout's git surface still resolves to the shipping repository, so it runs against the shipping repository instead"
        iso_destroy "$iso_base"
        iso_bases_forget "$iso_base"
        iso_base=""
      else
        iso_rel="${test_file#"$PROJECT_ROOT"/}"
        if [[ -f "$ISO_LAST_WT/$iso_rel" ]]; then
          iso_root="$ISO_LAST_WT"
          iso_target="$ISO_LAST_WT/$iso_rel"
        else
          # The seeding missed this suite. Never let that read as a suite
          # failure: `No such file or directory` on a brand-new suite is
          # exactly the silent TDD failure this design exists to avoid.
          iso_status="degraded"
          iso_status_why="a suite was not in the disposable checkout"
          log_warn "Isolation: '$skill_name' ($iso_rel) runs degraded — it is not in the disposable checkout, so it runs against the shipping repository instead"
          iso_destroy "$iso_base"
          # fu-iso-bases-reset-discards-entries: this used to be a wholesale
          # `ISOLATION_BASES=()`, which discards every OTHER entry the array
          # holds along with this one. `iso_bases_forget` drops only this
          # base, so a base registered elsewhere still reaches the final EXIT
          # trap instead of leaking past this suite's own cleanup.
          iso_bases_forget "$iso_base"
          iso_base=""
        fi
      fi
    elif [[ -n "$ISO_LAST_DEGRADED_WHY" ]]; then
      # iso_create's EARLY gate fired (review N-1) — the checkout's git
      # surface was already found unseparated before any shipping-touching
      # command ran, so iso_create destroyed and forgot the base itself and
      # never reached the fetch/config lines at all.
      #
      # review R2-2: because iso_create returned before the three seeding
      # steps, `seed_status` keeps this function's initial "skipped" default
      # rather than being set from `ISO_LAST_SEED` — a change in classification
      # from before this gate existed, when a degraded suite here would have
      # already run (and counted) the seeding steps against a checkout that
      # was only discovered unseparated afterward. Left as `skipped`
      # deliberately: nothing was copied into this checkout, so `skipped` is
      # the true state, and the LATE gate branch above is now reclassified to
      # match for the same reason, so both halves of D3's gate agree.
      iso_status="degraded"
      iso_status_why="$ISO_LAST_DEGRADED_WHY"
      log_warn "Isolation: '$skill_name' runs degraded — $ISO_LAST_DEGRADED_WHY, so it runs against the shipping repository instead"
    else
      iso_status="degraded"
      iso_status_why="no disposable checkout could be made"
      log_warn "Isolation: '$skill_name' runs degraded — no disposable checkout could be made, so it runs against the shipping repository instead"
    fi
  else
    iso_status="degraded"
    iso_status_why="$ISOLATION_WHY"
  fi
  SP_ISO_BASE="$iso_base"
  SP_ISO_ROOT="$iso_root"
  SP_ISO_TARGET="$iso_target"
  SP_ISO_STATUS="$iso_status"
  SP_ISO_WHY="$iso_status_why"
  SP_SEED_STATUS="$seed_status"
}

# suite_execute <iso base> <iso root> <iso target> <log file> <tee?> — run ONE
# suite and return its exit code. The only thing in this file that runs a suite,
# so the serial path and a wave's children cannot drift in how they invoke one.
# `tee` is used only when a suite is the only thing running: W concurrent suites
# teeing to one terminal produce interleaved half-lines, so a wave's children
# always write to their log and the parent replays it in order.
#
# `tee?` is a POSITIONAL ARGUMENT, and that is load-bearing rather than style.
# It was a `SUITE_TEE=false suite_execute ...` prefix assignment first, and a
# prefix assignment is placed in the ENVIRONMENT of the command it precedes —
# so it reached `bash "$iso_target"`, i.e. the suite itself, and from there any
# nested framework the suite runs. Measured: tests/skills/test-aai-suite-isolation.sh
# runs a fixture framework with --verbose, that inner run inherited the flag,
# its `tee` never fired, and TEST-003 read the suite's missing output as an
# unseeded checkout. A framework must not leak its own internals into the
# processes it is measuring.
suite_execute() {
  local iso_base="$1" iso_root="$2" iso_target="$3" log_file="$4" use_tee="${5:-true}" rc=0
  # The state suite probes the canonical path in its checkout. Fresh CI
  # checkouts have no ignored runtime state, so provide it in this suite's copy.
  if [[ -n "$iso_base" && "${iso_target##*/}" == test-aai-state.sh &&
        ! -L "$iso_root/docs" && ! -L "$iso_root/docs/ai" &&
        ! -e "$iso_root/docs/ai/STATE.yaml" && ! -L "$iso_root/docs/ai/STATE.yaml" ]] &&
      command -v node >/dev/null 2>&1; then
    (
      cd "$iso_root" &&
        node .aai/scripts/check-state.mjs --repair docs/ai/STATE.yaml &&
        node .aai/scripts/check-state.mjs docs/ai/STATE.yaml
    ) > "$log_file" 2>&1 || return 1
  fi
  # Private XDG_CACHE_HOME per suite (test-infra-p2-fixes D2): pwsh keeps its
  # startup profile data there, so two suites in one wave must never share a
  # cache and none may reach the caller's. A disposable checkout carries it
  # (iso_destroy removes it); otherwise a mktemp directory removed below;
  # otherwise a directory of this run's own RUN_DIR, unique to the suite and
  # removed below. When none can be made the suite is not started and fails:
  # the fixed fallback path this replaced was shared by every such run and a
  # root-run tool could create it (ci-flake-root-causes,
  # fu-xdg-fallback-path-is-shared).
  local sx_cache="" sx_cache_tmp=0
  if [[ -n "$iso_base" ]] && mkdir -p "$iso_base/xdg-cache" 2>/dev/null; then
    sx_cache="$iso_base/xdg-cache"
  elif sx_cache="$(mktemp -d "${TMPDIR:-/tmp}/aai-xdg-cache.XXXXXX" 2>/dev/null)" && [[ -n "$sx_cache" ]]; then
    sx_cache_tmp=1
  elif [[ -n "${RUN_DIR:-}" && "$RUN_DIR" == /* ]] && sx_cache="$RUN_DIR/aai-xdg-cache.$(basename "$log_file" .log)" && mkdir "$sx_cache" 2>/dev/null; then
    sx_cache_tmp=1
  else
    echo "AAI-XDG: REFUSED - no private XDG_CACHE_HOME could be made for this suite (no disposable checkout, mktemp -d under ${TMPDIR:-/tmp} failed, and none could be made in the run directory); the suite was not run." > "$log_file"
    return 1
  fi
  # The suite's own TMPDIR, by its physical path: a tool that resolves /var to
  # /private/var must see the name the suite sees. When none can be made the
  # suite keeps the caller's.
  local sx_tmp="" sx_tmpdir
  if [[ -z "${KEEP_TEST_DIR:-}" ]]; then
    sx_tmp="$(mktemp -d "${TMPDIR:-/tmp}/aai-s.XXXXXX" 2>/dev/null)" && sx_tmp="$(cd "$sx_tmp" && pwd -P)" || sx_tmp=""
  fi
  sx_tmpdir="${sx_tmp:-${TMPDIR:-/tmp}}"
  if [[ "$VERBOSE" == "true" && "$use_tee" == "true" ]]; then
    ( [[ -z "$iso_base" ]] || cd "$iso_root"; TMPDIR="$sx_tmpdir" XDG_CACHE_HOME="$sx_cache" AAI_SUITE_REUSE=0 bash "$iso_target" ) 2>&1 | tee "$log_file" || rc=$?
  else
    ( [[ -z "$iso_base" ]] || cd "$iso_root"; TMPDIR="$sx_tmpdir" XDG_CACHE_HOME="$sx_cache" AAI_SUITE_REUSE=0 bash "$iso_target" ) &> "$log_file" || rc=$?
  fi
  if [[ "$sx_cache_tmp" -eq 1 && "$sx_cache" == /*/aai-xdg-cache.* ]]; then
    rm -rf "$sx_cache" 2>/dev/null || true
  fi
  suite_temp_remove "$sx_tmp"
  return "$rc"
}

# heartbeat_pulse — the ADVISORY progress signal Spec-AC-09 adds, called from
# the one place (suite_report, below) both execution paths end at, so it fires
# once per FINISHED suite whether the run is serial or concurrent — never
# once at the end, which is exactly the mutation the spec's Mutation checks
# names for TEST-416. TOTAL_TESTS is already this suite's finished count by
# the time suite_report runs it (both callers increment it immediately before
# calling suite_report, once the suite has actually completed), so the
# message needs no separate counter of its own.
#   Best-effort by construction: no script, no `node`, or a write that fails
# for any reason must never touch FAILED_TESTS or the run's exit code — the
# same discipline heartbeat.mjs's own header states for every one of its
# callers. AAI_TEST_REF_ID lets a dispatching role stamp the ride's own ref-id
# on the slot; an ad hoc or CI invocation with nothing to stamp still gets a
# slot, under the generic ref "sweep".
heartbeat_pulse() {
  [[ -f "$HEARTBEAT_SCRIPT" ]] || return 0
  command -v node >/dev/null 2>&1 || return 0
  node "$HEARTBEAT_SCRIPT" write \
    --ref "${AAI_TEST_REF_ID:-sweep}" --role Sweep \
    --message "$TOTAL_TESTS/$TOTAL_DISCOVERED suites finished" \
    >/dev/null 2>&1 || true
}

# suite_report <skill> <exit code> <duration> <tw before> <tw after>
#              <hash before> <hash after> <iso status> <iso why> <seed status>
# The ONE place a suite becomes a verdict, a counter and a ledger line. Both
# execution paths end here, so a concurrent run cannot report a suite by
# different rules than a serial one. The tripwire snapshot pair is a PARAMETER
# rather than a per-suite constant, because a wave's members are judged against
# the window's own snapshot (see run_queue) and a serially-run suite against its own.
suite_report() {
  local skill_name="$1" exit_code="$2" duration="$3"
  local tw_before="$4" tw_after="$5" tw_hash_before="$6" tw_hash_after="$7"
  local iso_status="$8" iso_status_why="$9" seed_status="${10}"
  local log_file="$RUN_DIR/${skill_name}.log"

  # PAIRED with the TOTAL_TESTS increment each caller performs immediately
  # before calling this function. Code review found the older comment
  # documented single-site-ness (nothing is counted TWICE) and said nothing
  # about reach (nothing is counted ZERO times). Both axes are now incremented
  # HERE, in the same function that bumps PASSED/FAILED/SKIPPED, so a path that
  # reports a suite without classifying it would have to skip this function
  # entirely — and if one ever does, generate_summary's invariant check says so
  # out loud.
  if [[ "$iso_status" == "degraded" ]]; then
    ISOLATION_DEGRADED=$((ISOLATION_DEGRADED + 1))
    iso_note_reason "$iso_status_why"
  else
    ISOLATION_ISOLATED=$((ISOLATION_ISOLATED + 1))
  fi
  # The seeding axis's ONE increment site, beside the isolation one and for the
  # same reason. Every failing step assigns `partial` and counts nothing, so a
  # suite that failed two steps is still one increment. The `*` arm is `skipped`
  # rather than an error: it is the state of a suite that never got a checkout.
  case "$seed_status" in
    seeded)  SEEDING_SEEDED=$((SEEDING_SEEDED + 1)) ;;
    partial) SEEDING_PARTIAL=$((SEEDING_PARTIAL + 1)) ;;
    *)       SEEDING_SKIPPED=$((SEEDING_SKIPPED + 1)) ;;
  esac

  local tw_state tw_hash_paths
  tw_state="$(aai_tripwire_state "$tw_before" "$tw_after")"
  tw_hash_paths="$(aai_tripwire_hash_changed "$tw_hash_before" "$tw_hash_after")"

  # fu-tripwire-degrade-not-on-suite-line: under the no-hasher degrade a
  # masked writer's own progress line used to be a bare PASS and
  # metrics.jsonl recorded tripwire_attested:true — only the two AGGREGATE
  # WARN lines (the startup probe, the run-end summary) said the ratchet
  # paths were class-only for this run. A reader of one suite's own line or
  # its own telemetry record had no way to tell a genuinely-clean attestation
  # from one the hasher could not have contradicted.
  local tw_hasher_degraded=false
  if [[ ${#TRIPWIRE_WATCH_PATHS[@]} -gt 0 ]] && ! aai_tripwire_hash_usable "$tw_hash_before"; then
    tw_hasher_degraded=true
  fi

  # A ratchet path whose CONTENT moved is a write, whatever `git status` says
  # about its class. This is the branch that stops the ratchet from masking its
  # own paths: the second and every later writer of docs/INDEX.md in one run is
  # seen here, not lost to a byte-identical porcelain comparison.
  if [[ -n "$tw_hash_paths" && "$tw_state" == "clean" ]]; then
    tw_state="dirty"
  fi

  # The known-offender ratchet (D8). A dirty suite escapes the run-killing
  # verdict only when it is on the seeded allowlist AND every path it moved is
  # one its own entry names. Anything else — an unlisted path, an unlisted
  # suite, a HEAD move — is still a failure.
  local tw_allowed=false tw_allow_id="" tw_allow_paths="" tw_dirty_paths="" tw_unlisted=""
  local tw_status_paths=""
  if [[ "$tw_state" == "dirty" ]]; then
    local tw_entry="" tw_path
    # Status-class changes and ratchet-path content changes are ONE list: a
    # suite that only rewrote an already-dirty ratchet path has an empty status
    # difference and a non-empty content difference, and it must be held to the
    # same path-subset test as any other writer. The status half is kept
    # separately as well, so the report can tell which half saw each path.
    tw_status_paths="$(aai_tripwire_changed_paths "$tw_before" "$tw_after")"
    tw_dirty_paths="$(tripwire_union_paths "$tw_status_paths" "$tw_hash_paths")"
    if tw_entry="$(tripwire_allowlist_entry "$skill_name")"; then
      tw_allow_id="${tw_entry%%|*}"
      tw_allow_paths="${tw_entry#*|}"
      while IFS= read -r tw_path; do
        if [[ -n "$tw_path" ]] && ! tripwire_path_listed "$tw_path" "$tw_allow_paths"; then
          tw_unlisted="${tw_unlisted:+$tw_unlisted }$tw_path"
        fi
      done <<< "$tw_dirty_paths"
      # fu-tripwire-allowed-ignores-pre-dirty: the path-subset test above only
      # sees paths that MOVED between this suite's own before/after snapshot
      # (aai_tripwire_changed_paths reports a CLASS change) — a path already
      # dirty when this suite STARTED stays byte-identical on both sides and
      # is invisible to it. An allowlisted suite writing its own listed path
      # plus an already-dirty non-ratchet path therefore used to read ALLOWED
      # with the out-of-entry write landed (repo-tripwire.sh's own documented
      # bound: "a caller that needs the bound closed must diff against its
      # own before-snapshot, which it holds"). $tw_before is exactly that
      # snapshot — already held, no extra git call — so every path it shows
      # dirty, outside this entry's own list, is folded into tw_unlisted the
      # same as a newly-moved one.
      local tw_pre_line tw_pre_path
      while IFS= read -r tw_pre_line; do
        case "$tw_pre_line" in
          'HEAD '*|'') continue ;;
        esac
        tw_pre_path="${tw_pre_line#???}"
        [[ -n "$tw_pre_path" ]] || continue
        if ! tripwire_path_listed "$tw_pre_path" "$tw_allow_paths"; then
          case " $tw_unlisted " in
            *" $tw_pre_path "*) ;;
            *) tw_unlisted="${tw_unlisted:+$tw_unlisted }$tw_pre_path" ;;
          esac
        fi
      done < <(tail -n +2 "$tw_before" 2>/dev/null)
      # A commit is never ratcheted, whoever the suite is: it moves HEAD, which
      # no path list can name. An empty path list on a dirty verdict is itself
      # a commit-shaped change, so both halves are required.
      local tw_head_moved=false
      if [[ "$(head -n 1 "$tw_before")" != "$(head -n 1 "$tw_after")" ]]; then
        tw_head_moved=true
        tw_unlisted="${tw_unlisted:+$tw_unlisted }(HEAD moved)"
      fi
      if [[ "$tw_head_moved" == "false" && -z "$tw_unlisted" && -n "$tw_dirty_paths" ]]; then
        tw_allowed=true
        TRIPWIRE_ALLOWED=$((TRIPWIRE_ALLOWED + 1))
      fi
    fi
  fi

  # An unchanged tree does NOT mean the suite ran: a skipped or crashed suite
  # touches nothing and is trivially clean. Keep the two apart (D4) so silence
  # is never mistaken for coverage.
  local tw_attested=false
  local tw_note
  local tw_fail_kind=""
  case "$tw_state" in
    clean)
      if [[ $exit_code -eq 0 ]]; then
        tw_attested=true
        tw_note="tripwire clean"
      elif [[ $exit_code -eq 42 ]]; then
        tw_note="tripwire NOT ATTESTED — suite skipped (exit 42), it never ran"
      else
        tw_note="tripwire NOT ATTESTED — suite exited $exit_code before completing"
      fi
      ;;
    dirty)
      if [[ "$tw_allowed" == "true" ]]; then
        tw_note="tripwire ALLOWED — known offender $tw_allow_id, inside its listed path(s)"
      else
        tw_note="tripwire FAIL — the shipping repository changed"
        tw_fail_kind="dirty"
      fi
      ;;
    *)
      if aai_tripwire_usable "$tw_before"; then
        # The tripwire WAS armed and the after-snapshot is gone: the suite took
        # the repository (or git) down with it. An unavailable snapshot is not
        # evidence of a clean tree, so this fails CLOSED — the alternative,
        # measured before this branch existed, is a green run with a PASS line
        # for a suite that had just deleted .git
        # (`fu-tripwire-unavailable-not-red`).
        tw_note="tripwire FAIL — the after-snapshot could not be taken; the suite left the repository unreadable"
        tw_fail_kind="lost"
      else
        tw_note="tripwire NOT ARMED — no usable git snapshot of $PROJECT_ROOT"
      fi
      ;;
  esac
  if [[ "$tw_attested" != "true" ]]; then
    TRIPWIRE_UNATTESTED=$((TRIPWIRE_UNATTESTED + 1))
  fi

  # A suite that changed the shipping repository FAILS and names itself,
  # whatever its own exit code said (D1).
  local outcome="$exit_code"
  if [[ -n "$tw_fail_kind" ]]; then
    outcome="tripwire"
  fi

  # Check result
  case $outcome in
    0)
      # An exit-0 suite whose tripwire did not attest carries the reason on its
      # OWN line, not only in the aggregate: a bare PASS beside an unarmed or
      # allowlisted tripwire is exactly the reading Spec-AC-04 forbids
      # (`fu-tripwire-unarmed-pass-line-unlabelled`).
      if [[ "$tw_attested" == "true" ]]; then
        if [[ "$tw_hasher_degraded" == "true" ]]; then
          printf "${GREEN}PASS${NC} (%.1fs) [tripwire DEGRADED — no content hasher; a second write to a ratchet path in this run would be invisible]\n" "$duration"
        else
          printf "${GREEN}PASS${NC} (%.1fs)\n" "$duration"
        fi
      else
        printf "${GREEN}PASS${NC} (%.1fs) [%s]\n" "$duration" "$tw_note"
      fi
      PASSED_TESTS=$((PASSED_TESTS + 1))
      echo "PASS" > "$RUN_DIR/${skill_name}.result"
      ;;
    42)
      printf "${YELLOW}SKIP${NC} (%.1fs) [%s]\n" "$duration" "$tw_note"
      SKIPPED_TESTS=$((SKIPPED_TESTS + 1))
      echo "SKIP" > "$RUN_DIR/${skill_name}.result"
      ;;
    tripwire)
      if [[ "$tw_fail_kind" == "lost" ]]; then
        printf "${RED}FAIL${NC} (%.1fs) [TRIPWIRE UNAVAILABLE]\n" "$duration"
      else
        printf "${RED}FAIL${NC} (%.1fs) [TRIPWIRE]\n" "$duration"
      fi
      FAILED_TESTS=$((FAILED_TESTS + 1))
      TRIPWIRE_FAILED=$((TRIPWIRE_FAILED + 1))
      echo "FAIL" > "$RUN_DIR/${skill_name}.result"

      # Name the suite AND what it touched, so the next reader does not have to
      # reproduce the run to find out (D2).
      echo "--- TRIPWIRE VIOLATION ($skill_name) ---"
      if [[ "$tw_fail_kind" == "lost" ]]; then
        echo "AAI-TRIPWIRE FAIL: test suite '$skill_name' (suite exit code $exit_code) left no readable snapshot of the shipping repository."
        echo "AAI-TRIPWIRE   The before-snapshot was taken; the after-snapshot was not — .git or git itself is gone, or the index is unreadable."
        echo "AAI-TRIPWIRE   An unavailable snapshot is not evidence of a clean tree, so this fails closed."
      else
        aai_tripwire_report "$tw_before" "$tw_after" \
          "test suite '$skill_name' (suite exit code $exit_code)" "AAI-TRIPWIRE"
        # A content-only write has NO status line to print — the path was
        # already dirty and its class did not move. Name it explicitly, or the
        # violation block would name a suite and no path at all.
        if [[ -n "$tw_hash_paths" ]]; then
          local tw_hp
          while IFS= read -r tw_hp; do
            if [[ -n "$tw_hp" ]]; then
              tripwire_hash_line "$tw_hp" "$tw_status_paths"
            fi
          done <<< "$tw_hash_paths"
        fi
        if [[ -n "$tw_allow_id" ]]; then
          echo "AAI-TRIPWIRE   NOTE: '$skill_name' is on the known-offender ratchet ($tw_allow_id) for: $tw_allow_paths"
          echo "AAI-TRIPWIRE   It also changed: $tw_unlisted — outside its entry, so the ratchet does not cover this run."
        fi
      fi
      echo "--- end tripwire ($skill_name) ---"

      # fu-tripwire-fail-hides-suite-log-tail: a suite that ALSO failed on its
      # own exit code (not merely dirtied the tree at exit 0/42) must not lose
      # the generic failure diagnostic to the tripwire block above. Before this,
      # the outcome switch treated `tripwire` as a terminal case and a reader
      # got the violation report with no idea why the suite's OWN exit code was
      # non-zero — exactly the CI-undiagnosable gap TEST-016 (repo-tripwire
      # suite) reproduces and this block closes, unconditionally paired with
      # the `*` branch's own dump below.
      #
      # Bot review (PR #317, Copilot + Codex, independently): the first cut
      # excluded tw_fail_kind == "lost" (the after-snapshot itself became
      # unreadable, e.g. a suite deleted .git) on the theory that nothing
      # useful survives — but $log_file is a fixed path written by the
      # framework itself (line ~1109), set BEFORE and independent of the
      # tripwire snapshot comparison, so it stays readable even when the
      # snapshot comparison cannot. Excluding "lost" reproduced the exact bug
      # this block exists to close, just for one tripwire outcome instead of
      # all of them.
      if [[ $exit_code -ne 0 && $exit_code -ne 42 ]]; then
        echo "--- Error Details ($skill_name) ---"
        echo "--- failure lines (whole log) ---"
        grep -nE '(^|[[:space:]])(FAIL|ERROR|not ok|✗)' "$log_file" 2>/dev/null | qhead -n 25 \
          || echo "(no explicit failure marker matched — see tail below)"
        echo "--- tail (last 30 lines) ---"
        tail -n 30 "$log_file"
        echo "--- end $skill_name ---"
      fi
      ;;
    *)
      printf "${RED}FAIL${NC} (%.1fs) [%s]\n" "$duration" "$tw_note"
      FAILED_TESTS=$((FAILED_TESTS + 1))
      echo "FAIL" > "$RUN_DIR/${skill_name}.result"

      # Always surface failure details (not just in --verbose): a non-verbose
      # aggregate run that only prints PASS/FAIL is undiagnosable in CI, which
      # is exactly how the Linux-only skill-suite reds stayed opaque. Dump the
      # failing suite's output tail so a CI log alone explains the failure.
      echo "--- Error Details ($skill_name) ---"
      # A plain tail is NOT enough: verbose suites (e.g. aai-test-canon) push the
      # failing assertion far above a 30-line window, so the CI log showed only a
      # "N/M passed" summary and the failure stayed undiagnosable. Surface every
      # failure line from the WHOLE log first, then the tail for surrounding
      # context. Portable: grep -E only (no -P), non-match tolerated.
      echo "--- failure lines (whole log) ---"
      grep -nE '(^|[[:space:]])(FAIL|ERROR|not ok|✗)' "$log_file" 2>/dev/null | qhead -n 25 \
        || echo "(no explicit failure marker matched — see tail below)"
      echo "--- tail (last 30 lines) ---"
      tail -n 30 "$log_file"
      echo "--- end $skill_name ---"
      ;;
  esac

  # An allowlisted write is a WARNING, never silence: it names the suite, the
  # paths it moved and the registry item that owes the fix, whatever the suite's
  # own exit code was.
  if [[ "$tw_allowed" == "true" ]]; then
    echo "--- TRIPWIRE ALLOWED ($skill_name) ---"
    echo "AAI-TRIPWIRE WARNING: test suite '$skill_name' changed the shipping repository."
    echo "AAI-TRIPWIRE   allowed by the known-offender ratchet: $tw_allow_id"
    echo "AAI-TRIPWIRE   entry covers: $tw_allow_paths"
    # Every path the suite moved is named EXACTLY once, and the two halves split
    # the list rather than overlapping it: the status half here, the content-only
    # half below. Printing the union in both loops named each hash-watched path
    # twice, under two different wordings, which reads as two separate writes.
    local tw_shown
    while IFS= read -r tw_shown; do
      if [[ -n "$tw_shown" ]]; then
        echo "AAI-TRIPWIRE   changed: $tw_shown"
      fi
    done <<< "$tw_status_paths"
    if [[ -n "$tw_hash_paths" ]]; then
      local tw_ahp
      while IFS= read -r tw_ahp; do
        if [[ -n "$tw_ahp" ]] && ! tripwire_path_listed "$tw_ahp" "$tw_status_paths"; then
          tripwire_hash_line "$tw_ahp" "$tw_status_paths"
        fi
      done <<< "$tw_hash_paths"
    fi
    echo "AAI-TRIPWIRE   This is a filed defect being ratcheted out, not permission. Fix the suite, then delete the entry."
    echo "--- end tripwire ($skill_name) ---"
  fi

  # Record metrics
  echo "{\"skill\":\"$skill_name\",\"status\":\"$(cat "$RUN_DIR/${skill_name}.result")\",\"duration_seconds\":$duration,\"exit_code\":$exit_code,\"tripwire\":\"$tw_state\",\"tripwire_attested\":$tw_attested,\"tripwire_allowed\":$tw_allowed,\"tripwire_hasher_degraded\":$tw_hasher_degraded,\"isolation\":\"$iso_status\",\"seeding\":\"$seed_status\"}" >> "$RUN_DIR/metrics.jsonl"

  # Evidence reuse: store a passing result, drop a stale one (after the metrics
  # line, which the helper reads as the suite's verdict).
  reuse_settle "$skill_name" "$iso_status" "$seed_status"

  # Spec-AC-09: pulse AFTER this suite is fully counted, so the slot's
  # finished count and TOTAL_TESTS never disagree. Never called anywhere
  # else — the LAST pulse is naturally this call for the last suite, which is
  # the whole mechanism behind "stops being refreshed when the run ends".
  heartbeat_pulse
}

# Run a single test file, SERIALLY: one suite in flight, one exact tripwire
# window around it, nothing else moving. This is the pre-existing execution
# model and it stays the fallback for everything the concurrent path cannot
# answer — a width of 1, a wave of 1, and the re-attribution re-run below.
run_test() {
  local test_file="$1" skill_name
  skill_name="$(skill_of "$test_file")"
  local log_file="$RUN_DIR/${skill_name}.log"

  TOTAL_TESTS=$((TOTAL_TESTS + 1))
  suite_progress_line "$skill_name"

  # TRIPWIRE, half one: snapshot the shipping repository BEFORE the suite runs.
  # Exactly one snapshot pair per suite (Spec-AC-05). The snapshot files live
  # under RUN_DIR (tests/skills/results/, .gitignore'd), so arming the tripwire
  # can never be the write the tripwire reports.
  local tw_before="$RUN_DIR/${skill_name}.tripwire-before"
  local tw_after="$RUN_DIR/${skill_name}.tripwire-after"
  aai_tripwire_snapshot "$PROJECT_ROOT" "$tw_before"
  # ...and one CONTENT snapshot of the ratchet's paths, for every suite. No git
  # call: a plain read per watched path.
  local tw_hash_before="$RUN_DIR/${skill_name}.tripwire-hash-before"
  local tw_hash_after="$RUN_DIR/${skill_name}.tripwire-hash-after"
  aai_tripwire_hash_snapshot "$PROJECT_ROOT" "$tw_hash_before" "${TRIPWIRE_WATCH_PATHS[@]:-}"

  suite_prepare "$skill_name" "$test_file"

  local start_time end_time exit_code=0
  reuse_trace_arm "$skill_name" "$SP_ISO_BASE" "$SP_ISO_ROOT"
  start_time=$(date +%s)
  suite_execute "$SP_ISO_BASE" "$SP_ISO_ROOT" "$SP_ISO_TARGET" "$log_file" true || exit_code=$?
  end_time=$(date +%s)
  reuse_trace_collect "$skill_name" "$SP_ISO_BASE" "$SP_ISO_ROOT"

  # Removed BEFORE the after-snapshot, so the removal itself is inside the
  # tripwire's window rather than after it.
  if [[ -n "$SP_ISO_BASE" ]]; then
    iso_destroy "$SP_ISO_BASE"
    # fu-iso-bases-reset-discards-entries: named removal, not a wholesale
    # reset — see the identical comment on suite_prepare's own retirement of
    # its base, a few hundred lines up.
    iso_bases_forget "$SP_ISO_BASE"
  fi

  # TRIPWIRE, half two.
  aai_tripwire_snapshot "$PROJECT_ROOT" "$tw_after"
  aai_tripwire_hash_snapshot "$PROJECT_ROOT" "$tw_hash_after" "${TRIPWIRE_WATCH_PATHS[@]:-}"

  suite_report "$skill_name" "$exit_code" "$((end_time - start_time))" \
    "$tw_before" "$tw_after" "$tw_hash_before" "$tw_hash_after" \
    "$SP_ISO_STATUS" "$SP_ISO_WHY" "$SP_SEED_STATUS"
}

# suite_child <test file> — ONE wave member, run in a background subshell.
# It prepares, runs and destroys its own disposable checkout, and leaves
# everything a verdict needs on disk: its log, the warnings its preparation
# emitted, and a key=value record of what happened. It prints NOTHING to the
# terminal — W children writing to one terminal is how a run log becomes
# unreadable — and it computes NO verdict, because a verdict needs the wave's
# tripwire answer, which does not exist until every child has exited.
suite_child() {
  local test_file="$1" skill_name
  skill_name="$(skill_of "$test_file")"
  local log_file="$RUN_DIR/${skill_name}.log"
  local notes_file="$RUN_DIR/${skill_name}.notes"
  local kv_file="$RUN_DIR/${skill_name}.child"
  local base_file="$RUN_DIR/${skill_name}.isobase"
  rm -f "$kv_file" "$base_file"

  # The seeding-reason SET is per-suite here, not per-run: this child inherited
  # whatever the parent had accumulated by fork time, and only the reasons THIS
  # suite produces may be reported back. Without the reset a child would hand
  # the parent reasons the parent already holds, and the dedup would be doing
  # work that the reset makes unnecessary.
  SEEDING_REASONS=""

  # Preparation warnings are CAPTURED, not printed, so the parent can replay
  # them beside the suite they belong to instead of scattering them across
  # whatever else was running at the time.
  suite_prepare "$skill_name" "$test_file" > "$notes_file" 2>&1

  # Publish the checkout for the parent's signal traps. A subshell cannot write
  # its parent's ISOLATION_BASES (the hazard iso_create's own header names), and
  # bash does not inherit traps into a subshell either, so this file is the ONLY
  # channel through which a killed wave's live checkouts can still be found.
  if [[ -n "$SP_ISO_BASE" ]]; then
    printf '%s\n' "$SP_ISO_BASE" > "$base_file"
  fi

  local start_time end_time rc=0
  reuse_trace_arm "$skill_name" "$SP_ISO_BASE" "$SP_ISO_ROOT"
  start_time=$(date +%s)
  suite_execute "$SP_ISO_BASE" "$SP_ISO_ROOT" "$SP_ISO_TARGET" "$log_file" false || rc=$?
  end_time=$(date +%s)
  reuse_trace_collect "$skill_name" "$SP_ISO_BASE" "$SP_ISO_ROOT"

  # Destroyed before this child exits, so every checkout is gone before the
  # parent takes the wave's after-snapshot — the same ordering the serial path
  # keeps for its own window.
  if [[ -n "$SP_ISO_BASE" ]]; then
    iso_destroy "$SP_ISO_BASE"
    rm -f "$base_file"
  fi

  # Written LAST and in one shot: the parent treats a missing or short record
  # as a framework failure rather than as a passing suite.
  # `seed_why` is not decoration. The seeding reasons are recorded by
  # iso_seed_fail INSIDE iso_create, which runs HERE, in a subshell — so the
  # parent's SEEDING_REASONS never sees them and the summary would print a
  # PARTIAL count beside "(none recorded — a seeding step failed without naming
  # its reason)". Measured: that is exactly what a concurrent run produced
  # before this line existed. The isolation axis has no twin of this problem,
  # because its reason travels as `iso_why` and is noted by the parent.
  {
    printf 'exit_code=%s\n' "$rc"
    printf 'duration=%s\n' "$(( end_time - start_time ))"
    printf 'iso_status=%s\n' "$SP_ISO_STATUS"
    printf 'seed_status=%s\n' "$SP_SEED_STATUS"
    printf 'iso_why=%s\n' "$SP_ISO_WHY"
    printf 'seed_why=%s\n' "$SEEDING_REASONS"
    printf 'end=1\n'
  } > "$kv_file"
}

# child_field <kv file> <key> — read one field back without eval. The record is
# written by this file for this file, but it is still parsed as data: an `eval`
# here would execute whatever a suite managed to write into a reason string.
child_field() {
  sed -n "s/^$2=//p" "$1" 2>/dev/null | qhead -n 1
}

# report_wave_child <file> <wb> <wa> <whb> <wha> — the verdict for ONE suite
# whose concurrent window (wb/wa, whb/wha) is already known CLEAN. Extracted
# from the old fixed-wave reporting loop so the refilling queue can call it
# the instant one suite's window closes clean, instead of batching a whole
# wave's worth of suites before reporting any of them.
report_wave_child() {
  local f="$1" wb="$2" wa="$3" whb="$4" wha="$5" skill
  skill="$(skill_of "$f")"
  local kv="$RUN_DIR/${skill}.child"
  local c_rc c_dur c_iso c_seed c_why c_seed_why="" c_seed_one
  if [[ -s "$kv" ]] && [[ -n "$(child_field "$kv" end)" ]]; then
    c_rc="$(child_field "$kv" exit_code)"
    c_dur="$(child_field "$kv" duration)"
    c_iso="$(child_field "$kv" iso_status)"
    c_seed="$(child_field "$kv" seed_status)"
    c_why="$(child_field "$kv" iso_why)"
    c_seed_why="$(child_field "$kv" seed_why)"
  else
    # A child that died before writing its record left no evidence that its
    # suite ran at all. Fail CLOSED (exit 2 is this framework's own
    # "framework error"), never as a pass.
    c_rc=2; c_dur=0; c_iso="degraded"; c_seed="skipped"
    c_why="a concurrent queue child left no result record"
    log_warn "Concurrency: '$skill' left no result record — its queue child died before it could write one. Counted as a framework failure (exit 2), never as a pass."
  fi
  # Replay the child's seeding reasons into the run-level DISTINCT set. The
  # child joined them with '; ', which is the set's own separator, so they are
  # split back out one at a time rather than noted as one long string.
  if [[ -n "$c_seed_why" ]]; then
    local c_seed_rest="$c_seed_why"
    while [[ -n "$c_seed_rest" ]]; do
      c_seed_one="${c_seed_rest%%; *}"
      if [[ "$c_seed_one" == "$c_seed_rest" ]]; then
        c_seed_rest=""
      else
        c_seed_rest="${c_seed_rest#*; }"
      fi
      seed_note_reason "$c_seed_one"
    done
  fi
  TOTAL_TESTS=$((TOTAL_TESTS + 1))
  if [[ -s "$RUN_DIR/${skill}.notes" ]]; then
    cat "$RUN_DIR/${skill}.notes"
  fi
  if [[ "$VERBOSE" == "true" && -s "$RUN_DIR/${skill}.log" ]]; then
    cat "$RUN_DIR/${skill}.log"
  fi
  suite_progress_line "$skill"
  suite_report "$skill" "$c_rc" "$c_dur" "$wb" "$wa" "$whb" "$wha" \
    "$c_iso" "$c_why" "$c_seed"
}

# run_queue <test file>... — THE REFILLING QUEUE (Spec-AC-06), replacing the
# fixed-wave barrier. A fixed wave of W leaves a slot idle for the rest of the
# wave whenever one suite finishes early; this queue starts the next suite
# from the discovery order the INSTANT a slot frees, so the width stays
# saturated until the corpus runs out. No duration-ordering hint file is
# shipped — refilling alone is 89.8 percent of the achievable gain on the
# measured corpus, and a duration table goes stale and is absent from a fresh
# CI clone (SPEC-0179-spec-test-framework-sweep.md D-decisions).
#
# Bash 3.2.57 is a supported host and has no `wait -n`, so a freed slot is
# noticed by POLLING each active child's pid with `kill -0`, not by a bash
# built-in that does not exist there.
#
# THE ATTRIBUTION WINDOW IS NOW ROLLING (Spec-AC-07), not one barrier per
# wave. A snapshot pair is taken at EVERY completion, under the same append
# lock the ledger itself uses, and compared against the last point the tree
# was known CLEAN. A dirty pair's candidate set is exactly the suites that
# overlapped that interval — whatever is still active plus the suite that
# just finished — never the whole corpus, and bounded at 2x PARALLEL_WIDTH:
# at most WIDTH suites can be "still active" at one completion, and this
# design checks at EVERY completion, so at most WIDTH more can have joined
# the window since the last check.
run_queue() {
  local files=("$@")
  local total=${#files[@]}
  local next=0
  local active_pids=() active_files=() window=()
  local clean_before clean_hash_before f

  WAVE_INDEX=$((WAVE_INDEX + 1))
  clean_before="$RUN_DIR/wave-${WAVE_INDEX}.tripwire-before"
  clean_hash_before="$RUN_DIR/wave-${WAVE_INDEX}.tripwire-hash-before"
  aai_tripwire_snapshot "$PROJECT_ROOT" "$clean_before"
  aai_tripwire_hash_snapshot "$PROJECT_ROOT" "$clean_hash_before" "${TRIPWIRE_WATCH_PATHS[@]:-}"

  while [[ $next -lt $total && ${#active_pids[@]} -lt $PARALLEL_WIDTH ]]; do
    f="${files[$next]}"
    suite_child "$f" &
    active_pids+=("$!")
    active_files+=("$f")
    window+=("$f")
    next=$((next + 1))
  done

  while [[ ${#active_pids[@]} -gt 0 ]]; do
    local done_idx=-1 i pid
    while [[ $done_idx -lt 0 ]]; do
      for i in "${!active_pids[@]}"; do
        pid="${active_pids[$i]}"
        if ! kill -0 "$pid" 2>/dev/null; then
          done_idx=$i
          break
        fi
      done
      [[ $done_idx -ge 0 ]] || sleep 0.2
    done

    local finished_file="${active_files[$done_idx]}"
    wait "${active_pids[$done_idx]}" 2>/dev/null || true

    local new_pids=() new_files=()
    for i in "${!active_pids[@]}"; do
      [[ $i -eq $done_idx ]] && continue
      new_pids+=("${active_pids[$i]}")
      new_files+=("${active_files[$i]}")
    done
    # Bash 3.2.57 treats a genuinely EMPTY array as unset for `[@]`
    # expansion under `set -u` (fixed upstream only in 4.4) — plain
    # `"${new_pids[@]}"` would abort the run the moment the last active
    # slot drains. The `+` form expands to nothing at all when the array
    # is empty, instead of `:-`'s one-word "" default, which would leave a
    # phantom empty-string element behind.
    active_pids=("${new_pids[@]+"${new_pids[@]}"}")
    active_files=("${new_files[@]+"${new_files[@]}"}")

    WAVE_INDEX=$((WAVE_INDEX + 1))
    local ca="$RUN_DIR/wave-${WAVE_INDEX}.tripwire-after"
    local cha="$RUN_DIR/wave-${WAVE_INDEX}.tripwire-hash-after"
    aai_tripwire_snapshot "$PROJECT_ROOT" "$ca"
    aai_tripwire_hash_snapshot "$PROJECT_ROOT" "$cha" "${TRIPWIRE_WATCH_PATHS[@]:-}"

    local win_state win_hash
    win_state="$(aai_tripwire_state "$clean_before" "$ca")"
    win_hash="$(aai_tripwire_hash_changed "$clean_hash_before" "$cha")"
    if [[ -n "$win_hash" && "$win_state" == "clean" ]]; then
      win_state="dirty"
    fi

    if [[ "$win_state" != "clean" ]]; then
      # Drain: whatever is still active right now overlapped the same dirty
      # interval and joins the candidate set too, rather than being judged
      # against a window a sibling has already moved. It is already IN
      # `window` — added the instant it was launched, initially or by a
      # refill — so this only waits for it to actually finish; appending it
      # again here would report it twice.
      local j
      for j in "${!active_pids[@]}"; do
        wait "${active_pids[$j]}" 2>/dev/null || true
      done
      active_pids=()
      active_files=()

      local cand=("${window[@]}")
      local max=$(( PARALLEL_WIDTH * 2 ))
      local clen=${#cand[@]}
      if [[ $clen -gt $max ]]; then
        cand=("${cand[@]:$((clen - max))}")
      fi
      local ncand=${#cand[@]}

      WAVES_REATTRIBUTED=$((WAVES_REATTRIBUTED + 1))
      WAVES_REATTRIBUTED_SUITES=$((WAVES_REATTRIBUTED_SUITES + ncand))
      log_warn "Tripwire: the shipping repository moved ($win_state) while $ncand suite(s) overlapped the concurrent window. One window shared by $ncand suites cannot say which of them did it, and naming a sibling would be a false accusation — so this window's results are DISCARDED and its suites are re-run SERIALLY, each with its own exact window. The serial verdicts below are the ones this run reports."

      # THE RE-RUN MUST NOT BE ABLE TO LOSE THE DETECTION, and without the
      # next few lines it CAN — measured, on the framework's own tripwire
      # fixture. `git status --porcelain=v1` reports a path's change CLASS.
      # The window has already dirtied whatever it dirtied, so a suite that
      # appends to the same file a second time leaves the status output
      # byte-identical and its own serial window reads CLEAN. The fix is the
      # mechanism the framework already owns: the paths the window moved are
      # added to the CONTENT-hashed set for the duration of the re-run, then
      # restored, because it is a per-contention widening, not a permanent
      # one.
      local tw_restore=("${TRIPWIRE_WATCH_PATHS[@]:-}")
      local win_paths wp
      win_paths="$(tripwire_union_paths "$(aai_tripwire_changed_paths "$clean_before" "$ca")" "$win_hash")"
      while IFS= read -r wp; do
        [[ -n "$wp" ]] || continue
        tripwire_path_listed "$wp" "${TRIPWIRE_WATCH_PATHS[*]:-}" || TRIPWIRE_WATCH_PATHS+=("$wp")
      done <<< "$win_paths"

      local tw_failed_before=$TRIPWIRE_FAILED
      for f in "${cand[@]}"; do
        rm -f "$RUN_DIR/$(skill_of "$f").child"
        run_test "$f"
      done

      TRIPWIRE_WATCH_PATHS=("${tw_restore[@]:-}")

      # ATTRIBUTION MAY FAIL; DETECTION MAY NOT.
      if [[ "$TRIPWIRE_FAILED" -eq "$tw_failed_before" ]]; then
        TRIPWIRE_WAVE_UNATTRIBUTED=$((TRIPWIRE_WAVE_UNATTRIBUTED + 1))
        echo "--- TRIPWIRE VIOLATION (unattributed concurrent wave) ---"
        echo "AAI-TRIPWIRE FAIL: the shipping repository changed while these $ncand suite(s) overlapped the concurrent window, and no suite reproduced the change when re-run alone:"
        for f in "${cand[@]}"; do
          echo "AAI-TRIPWIRE   candidate: $(skill_of "$f")"
        done
        aai_tripwire_report "$clean_before" "$ca" "a concurrent window of $ncand suite(s)" "AAI-TRIPWIRE"
        echo "AAI-TRIPWIRE   The run fails. Re-run with AAI_TEST_PARALLEL=1 to get one exact window per suite."
        echo "--- end tripwire (unattributed concurrent wave) ---"
      fi

      window=()
      WAVE_INDEX=$((WAVE_INDEX + 1))
      clean_before="$RUN_DIR/wave-${WAVE_INDEX}.tripwire-before"
      clean_hash_before="$RUN_DIR/wave-${WAVE_INDEX}.tripwire-hash-before"
      aai_tripwire_snapshot "$PROJECT_ROOT" "$clean_before"
      aai_tripwire_hash_snapshot "$PROJECT_ROOT" "$clean_hash_before" "${TRIPWIRE_WATCH_PATHS[@]:-}"
    else
      report_wave_child "$finished_file" "$clean_before" "$ca" "$clean_hash_before" "$cha"
      clean_before="$ca"
      clean_hash_before="$cha"
      window=("${active_files[@]+"${active_files[@]}"}")
    fi

    while [[ $next -lt $total && ${#active_pids[@]} -lt $PARALLEL_WIDTH ]]; do
      f="${files[$next]}"
      suite_child "$f" &
      active_pids+=("$!")
      active_files+=("$f")
      window+=("$f")
      next=$((next + 1))
    done
  done
}

# Generate summary report
generate_summary() {
  log ""
  log "========================================="
  log "Test Summary"
  log "========================================="
  log "Total:   $TOTAL_TESTS"
  log_success "Passed:  $PASSED_TESTS ($(( TOTAL_TESTS > 0 ? PASSED_TESTS * 100 / (TOTAL_TESTS > 0 ? TOTAL_TESTS : 1) : 0 ))%)"

  if [[ $FAILED_TESTS -gt 0 ]]; then
    log_fail "Failed:  $FAILED_TESTS ($(( TOTAL_TESTS > 0 ? FAILED_TESTS * 100 / (TOTAL_TESTS > 0 ? TOTAL_TESTS : 1) : 0 ))%)"
  fi

  if [[ $SKIPPED_TESTS -gt 0 ]]; then
    log_skip "Skipped: $SKIPPED_TESTS ($(( TOTAL_TESTS > 0 ? SKIPPED_TESTS * 100 / (TOTAL_TESTS > 0 ? TOTAL_TESTS : 1) : 0 ))%)"
  fi

  # Reused suites were not executed, so they sit outside Total and Passed.
  if [[ $REUSED_TESTS -gt 0 ]]; then
    log "Reused:  $REUSED_TESTS (not executed; matched the input identity of an earlier passing run)"
  fi

  # Tripwire accounting. "Attested" is deliberately narrower than "passed": it
  # counts only suites that RAN TO COMPLETION and left the shipping repository
  # untouched. A skipped, crashed or unguarded suite is reported as such, never
  # folded into the clean count.
  if [[ $TRIPWIRE_FAILED -gt 0 ]]; then
    log_fail "Tripwire: $TRIPWIRE_FAILED suite(s) failed the shipping-repository tripwire (changed it, or left it unreadable)"
  fi
  if [[ $TRIPWIRE_ALLOWED -gt 0 ]]; then
    log_warn "Tripwire: $TRIPWIRE_ALLOWED known-offender suite(s) changed the shipping repository inside their allowlisted paths (ratchet, not permission — see the WARNING blocks above)"
  fi
  log "Tripwire: $(( TOTAL_TESTS - TRIPWIRE_UNATTESTED ))/$TOTAL_TESTS suite(s) attested clean; $TRIPWIRE_UNATTESTED not attested (skipped, failed, allowlisted, or unguarded)"
  if [[ "$TRIPWIRE_HASH_DEGRADED" == "true" ]]; then
    log_warn "Tripwire: the count above is CLASS-ONLY for the ratchet's paths — no digest tool on this machine, so a second write to one of them in this run was invisible (D7)"
  fi

  # Isolation accounting, same two-line shape as the tripwire above: a warning
  # only when there is something to warn about, then an UNCONDITIONAL accounting
  # line. The unconditional line is the point — a line that appears only on
  # failure is one a reader learns to expect the absence of, and a machine
  # cannot tell "isolation was fine" from "this build predates the line".
  # Report-only by design: nothing here touches FAILED_TESTS or the exit code
  # (spec section "Why a degraded run does not fail the run").
  if [[ $ISOLATION_DEGRADED -gt 0 ]]; then
    # A degrade with no reason is worse than no line: code review MEASURED
    # "Reason(s): " with nothing after it when a path marks a suite degraded and
    # forgets to set the reason. Today's three paths all set one; a fourth might
    # not, and an empty tail reads as "no reason to give" rather than "the reason
    # was lost". Name the gap instead of trailing off.
    local iso_reasons_shown="$ISOLATION_REASONS"
    [[ -n "$iso_reasons_shown" ]] \
      || iso_reasons_shown="(none recorded — a degrade path did not name its reason; this is a defect in the framework, not in the suite)"
    log_warn "Isolation: $ISOLATION_DEGRADED suite(s) ran degraded — against the shipping repository, with only the tripwire between them and it. Reason(s): $iso_reasons_shown"
  fi
  log "Isolation: $ISOLATION_ISOLATED/$TOTAL_TESTS suite(s) isolated; $ISOLATION_DEGRADED degraded"
  # The invariant this number is read by, checked rather than assumed. It holds
  # only while every path that bumps TOTAL_TESTS also reaches the isolation
  # increment, and nothing structural enforces that — see the note at the
  # TOTAL_TESTS site. An under-count is otherwise a well-formed lie. Report
  # only: this must not change the exit code (Spec-AC-04).
  if [[ $(( ISOLATION_ISOLATED + ISOLATION_DEGRADED )) -ne "$TOTAL_TESTS" ]]; then
    log_warn "Isolation: ACCOUNTING BROKEN — $ISOLATION_ISOLATED + $ISOLATION_DEGRADED does not equal $TOTAL_TESTS. Some suite ran without being classified; treat both numbers above as unreliable."
  fi

  # Seeding accounting — the SECOND axis, in the same three-part shape: a warning
  # only when there is something to warn about, then an UNCONDITIONAL accounting
  # line, then the invariant CHECKED rather than assumed. `isolated` above and
  # `fully seeded` here answer two different questions, and a run can be 81/81 on
  # the first and 0/81 on the second.
  # Report-only by design: nothing here touches FAILED_TESTS or the exit code
  # (spec section "Why an incomplete seed does not fail the run").
  if [[ $SEEDING_PARTIAL -gt 0 ]]; then
    local seed_reasons_shown="$SEEDING_REASONS"
    [[ -n "$seed_reasons_shown" ]] \
      || seed_reasons_shown="(none recorded — a seeding step failed without naming its reason; this is a defect in the framework, not in the suite)"
    log_warn "Seeding: $SEEDING_PARTIAL suite(s) ran in a PARTLY SEEDED disposable checkout — the isolation held, but content they may read never arrived, so a failure can be unrelated to the suite and a pass can be an assertion that skipped itself. Reason(s): $seed_reasons_shown"
  fi
  log "Seeding: $SEEDING_SEEDED/$TOTAL_TESTS suite(s) fully seeded; $SEEDING_PARTIAL partial; $SEEDING_SKIPPED skipped"

  # Concurrency accounting, in the same unconditional shape as the two axes
  # above and for the same reason: a line that appears only when something went
  # wrong is a line a reader learns to expect the absence of. A re-attributed
  # wave is the one event that changes what this run MEASURED — its suites ran
  # twice, once concurrently and once alone — so it is stated rather than left
  # in the scrollback beside the warning that caused it.
  if [[ $WAVES_REATTRIBUTED -gt 0 ]]; then
    log_warn "Concurrency: $WAVES_REATTRIBUTED concurrent wave(s) moved the shipping repository and were DISCARDED and re-run serially to attribute the change. The verdicts above are the serial ones; the suites in those waves ran twice."
  fi
  log "Concurrency: width $PARALLEL_WIDTH; $WAVES_REATTRIBUTED wave(s) re-run serially ($WAVES_REATTRIBUTED_SUITES suite(s) total) to attribute a shipping-repository change"
  if [[ $TRIPWIRE_WAVE_UNATTRIBUTED -gt 0 ]]; then
    log_fail "Tripwire: $TRIPWIRE_WAVE_UNATTRIBUTED concurrent wave(s) changed the shipping repository and NO suite reproduced it alone. The change is real and unattributed; this run fails on it (see the violation block(s) above)."
  fi
  if [[ $(( SEEDING_SEEDED + SEEDING_PARTIAL + SEEDING_SKIPPED )) -ne "$TOTAL_TESTS" ]]; then
    log_warn "Seeding: ACCOUNTING BROKEN — $SEEDING_SEEDED + $SEEDING_PARTIAL + $SEEDING_SKIPPED does not equal $TOTAL_TESTS. Some suite ran without being classified; treat all three numbers above as unreliable."
  fi

  log ""
  log "Results saved to: $RUN_DIR"

  # Write summary file
  cat > "$RUN_DIR/summary.txt" <<EOF
AAI Skills Test Summary
=======================

Run ID: $RUN_ID
Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Environment: $(uname -s) $(uname -r)

Results:
--------
Total:   $TOTAL_TESTS
Passed:  $PASSED_TESTS ($(( TOTAL_TESTS > 0 ? PASSED_TESTS * 100 / (TOTAL_TESTS > 0 ? TOTAL_TESTS : 1) : 0 ))%)
Failed:  $FAILED_TESTS ($(( TOTAL_TESTS > 0 ? FAILED_TESTS * 100 / (TOTAL_TESTS > 0 ? TOTAL_TESTS : 1) : 0 ))%)
Skipped: $SKIPPED_TESTS ($(( TOTAL_TESTS > 0 ? SKIPPED_TESTS * 100 / (TOTAL_TESTS > 0 ? TOTAL_TESTS : 1) : 0 ))%)
EOF
  # Same condition as the console line, so an all-reused run is visible here too.
  if [[ $REUSED_TESTS -gt 0 ]]; then
    echo "Reused:  $REUSED_TESTS" >> "$RUN_DIR/summary.txt"
  fi
  printf '\nFailed Tests:\n' >> "$RUN_DIR/summary.txt"

  # List failed tests
  if [[ $FAILED_TESTS -gt 0 ]]; then
    for result_file in "$RUN_DIR"/*.result; do
      if grep -q "FAIL" "$result_file"; then
        local skill_name
        skill_name=$(basename "$result_file" .result)
        echo "  - $skill_name" >> "$RUN_DIR/summary.txt"
      fi
    done
  else
    echo "  (none)" >> "$RUN_DIR/summary.txt"
  fi

  # Record in project metrics.
  #
  # `suites_isolated` / `suites_degraded` carry the same two numbers as the
  # summary line for this RUN_ID, and `suites_seeded` / `suites_partly_seeded` /
  # `suites_seed_skipped` the same three from the seeding line, so both claims
  # survive the scrollback. There is
  # deliberately NO probe-state sentinel: iso_probe runs in main() before
  # discovery and this append runs only after the suite loop, so no record can
  # exist without a completed probe behind it. What a reader checks instead is
  # the invariant suites_isolated + suites_degraded == total, and its seeding
  # twin suites_seeded + suites_partly_seeded + suites_seed_skipped == total.
  #
  # NOT tripwire-covered, and that is pre-existing: this append writes to the
  # TRACKED docs/ai/tests/test-runs.jsonl AFTER the last suite's tripwire
  # snapshot, so the tripwire is structurally blind to it
  # (fu-framework-appends-tracked-testruns). All five accounting fields ride on
  # that one write; they add no new one.
  #
  # SERIALISED (spec-sweep-runs-in-parallel). The append goes through
  # aai_locked_append rather than a bare `>>`: the moment suites run
  # concurrently, a second framework process appending to this same ledger
  # stops being hypothetical, and an interleaved line is corruption no reader
  # detects until it parses. A lock that cannot be taken is reported, never
  # worked around — appending anyway is the exact failure the lock exists to
  # prevent, and a missing run record is recoverable where a broken line is not.
  #
  # DETACHED HEAD (spec-detached-sweep-test-runs D1). A checkout whose HEAD is
  # detached (the Validation proof, a CI pull-request checkout) has no branch
  # to commit a ledger line to, so appending to the TRACKED ledger there only
  # dirties a tree the proof handoff requires to stay clean. Such a run writes
  # the same record, through the same lock, to the ignored
  # $RESULTS_DIR/detached-runs.jsonl instead; the orchestrator carries that
  # line into publication's ledger (.aai/SUBAGENT_PROTOCOL.md merge step 1).
  local ledger_file="$PROJECT_ROOT/docs/ai/tests/test-runs.jsonl"
  if run_ledger_is_detached; then
    ledger_file="$RESULTS_DIR/detached-runs.jsonl"
    log "Run ledger: HEAD is detached, so this run is recorded in tests/skills/results/detached-runs.jsonl (ignored), not the tracked docs/ai/tests/test-runs.jsonl"
  fi
  if [[ -d "$(dirname "$ledger_file")" ]] || mkdir -p "$(dirname "$ledger_file")" 2>/dev/null; then
    if ! aai_locked_append "$ledger_file" \
      "{\"timestamp\":\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\",\"type\":\"skill_test\",\"run_id\":\"$RUN_ID\",\"total\":$TOTAL_TESTS,\"passed\":$PASSED_TESTS,\"failed\":$FAILED_TESTS,\"skipped\":$SKIPPED_TESTS,\"reused\":$REUSED_TESTS,\"suites_isolated\":$ISOLATION_ISOLATED,\"suites_degraded\":$ISOLATION_DEGRADED,\"suites_seeded\":$SEEDING_SEEDED,\"suites_partly_seeded\":$SEEDING_PARTIAL,\"suites_seed_skipped\":$SEEDING_SKIPPED,\"parallel_width\":$PARALLEL_WIDTH,\"waves_reattributed\":$WAVES_REATTRIBUTED,\"tree\":${RUN_TREE_JSON:-null}}"; then
      log_warn "Run ledger: the append to ${ledger_file#"$PROJECT_ROOT"/} could not take its lock within ${AAI_APPEND_LOCK_TIMEOUT}s, so THIS RUN IS NOT RECORDED there. Nothing was written unlocked — a missing record is recoverable, an interleaved line is not."
    fi
  fi
}

# run_tree_json — the "tree" field of this run's ledger record (CHANGE
# pr-fast-lane-existing-commit D1): HEAD's tree hash, quoted, when the checkout
# is clean at run start apart from the telemetry ledgers, else null. The rule
# lives in ONE place, `lane-gate.mjs --tree-if-clean`, which is also the reader
# that qualifies an existing commit against this field; without node or that
# script the field is null (never a guessed tree).
run_tree_json() {
  local t=''
  if command -v node >/dev/null 2>&1 && [[ -f "$PROJECT_ROOT/.aai/scripts/lane-gate.mjs" ]]; then
    t="$(node "$PROJECT_ROOT/.aai/scripts/lane-gate.mjs" --tree-if-clean --repo-root "$PROJECT_ROOT" 2>/dev/null)" || t=''
  fi
  if [[ "$t" =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]]; then
    printf '"%s"' "$t"
  else
    printf 'null'
  fi
}

# run_ledger_is_detached — true only when $PROJECT_ROOT is a Git checkout with a
# commit whose HEAD is detached (spec-detached-sweep-test-runs D1). Not a
# checkout, or no commit yet: false, and the tracked ledger is used as before.
run_ledger_is_detached() {
  git -C "$PROJECT_ROOT" rev-parse --verify -q HEAD >/dev/null 2>&1 || return 1
  ! git -C "$PROJECT_ROOT" symbolic-ref -q HEAD >/dev/null 2>&1
}

# Main execution
main() {
  echo ""
  echo "AAI Skills Test Framework"
  echo "========================="
  echo ""

  # Setup. The tested tree is read FIRST, before anything this run writes.
  RUN_TREE_JSON="$(run_tree_json)"
  setup_results_dir
  suite_temp_init
  check_dependencies
  tripwire_ratchet_init
  iso_probe
  if [[ "$ISOLATION_ENABLED" == "true" ]]; then
    log "Isolation: every suite runs isolated in a disposable git checkout (its own .git, D1) seeded from the working tree"
  else
    log_warn "Isolation: every suite runs degraded ($ISOLATION_WHY) — against the shipping repository, with only the tripwire between them and it"
  fi
  parallel_probe
  if [[ "$PARALLEL_WIDTH" -gt 1 ]]; then
    log "Concurrency: up to $PARALLEL_WIDTH suite(s) run at a time ($PARALLEL_WHY). Set AAI_TEST_PARALLEL=1 for the serial execution model."
  else
    log "Concurrency: suites run one at a time${PARALLEL_WHY:+ ($PARALLEL_WHY)}"
  fi

  # Discover tests
  log "Discovering skill tests..."
  local test_files=()
  # Captured in THIS shell, not a process substitution: the `exit 2` of a
  # missing selected suite must reach the run, not die in a subshell.
  local discovered discover_rc=0
  discovered="$(discover_tests)" || discover_rc=$?
  if [[ $discover_rc -ne 0 ]]; then
    exit "$discover_rc"
  fi
  while IFS= read -r test_file; do
    [[ -n "$test_file" ]] || continue
    test_files+=("$test_file")
  done <<< "$discovered"

  if [[ ${#test_files[@]} -eq 0 ]]; then
    log_fail "No tests to run"
    exit 2
  fi

  log "Found ${#test_files[@]} test(s)"

  # Evidence reuse: decide which discovered suites are reported REUSED instead
  # of executed (D1, D7). The decision is the helper's; the framework only
  # removes those suites from its execution list.
  reuse_check_run "${test_files[@]}"
  local run_files=() reused_files=() rf rl
  for rf in "${test_files[@]}"; do
    rl="$(reuse_line "$(skill_of "$rf")")"
    if [[ -n "$rl" ]]; then reused_files+=("$rf"); else run_files+=("$rf"); fi
  done
  case "$REUSE_OUT" in
    OFF*) reuse_first="${REUSE_OUT%%$'\n'*}"; log "Evidence reuse: off (${reuse_first#OFF })" ;;
    *)    log "Evidence reuse: on (${#reused_files[@]} of ${#test_files[@]} suites reused, check ${REUSE_CHECK_SECONDS}s)" ;;
  esac
  TOTAL_DISCOVERED=${#run_files[@]}

  # Run tests
  log ""
  log "Running tests..."
  log ""

  # A corpus of ONE is routed to run_test, not to run_queue: with a single
  # suite in flight the queue's window IS the suite window, so the concurrent
  # machinery would only add a fork and a file round-trip to buy the identical
  # answer. That also keeps `--skill <name>`, and every fixture that ships one
  # suite, on byte-for-byte the pre-existing path.
  if [[ ${#reused_files[@]} -gt 0 ]]; then
    local ri=0
    for rf in "${reused_files[@]}"; do
      ri=$((ri + 1))
      reuse_report "$(skill_of "$rf")" "$ri" "${#reused_files[@]}" "$(reuse_line "$(skill_of "$rf")")"
    done
  fi
  if [[ ${#run_files[@]} -eq 0 ]]; then
    log "Every selected suite was reused; nothing was executed (this is not a full sweep)."
  elif [[ "$PARALLEL_WIDTH" -le 1 || ${#run_files[@]} -eq 1 ]]; then
    for test_file in "${run_files[@]}"; do
      run_test "$test_file"
    done
  else
    run_queue "${run_files[@]}"
  fi

  # Generate summary
  log ""
  generate_summary
  suite_temp_warn

  # Determine exit code. An unattributed wave detection has no failing SUITE to
  # count, so it is checked here beside FAILED_TESTS — otherwise a real,
  # reported change to the shipping repository would exit 0.
  if [[ $FAILED_TESTS -gt 0 || $TRIPWIRE_WAVE_UNATTRIBUTED -gt 0 ]]; then
    exit 1
  else
    exit 0
  fi
}

# Run main
main "$@"
