#!/usr/bin/env bash
#
# Test: a suite must not be able to write to the shipping repository
# (spec-suites-must-not-touch-the-shipping-repo).
#
# Covers TEST-001..TEST-012 from
# docs/specs/SPEC-0137-spec-suites-must-not-touch-the-shipping-repo.md, plus
# TEST-013 and TEST-014 from
# docs/specs/SPEC-0146-spec-drain-the-tripwire-known-offender-list.md.
#
# The shipped known-offender table is EMPTY (that change drained it), so every
# arm that needs the ratchet MECHANISM seeds its own entries into its byte copy
# through inject_ratchet_entries and proves the seeding landed. Two arms read
# the SHIPPED table on purpose and must not seed: TEST-013 asserts the drained
# table exempts nobody, and TEST-014 ratchets its length.
#
# The tripwire under test lives in .aai/scripts/lib/repo-tripwire.sh and is
# armed at the two funnels every suite enters through: tests/skills/
# test-framework.sh (the one CI runs) and .aai/scripts/aai-run-tests.sh (the
# one roles invoke ad hoc).
#
# EVERY funnel arm here runs the REAL funnel file, byte-copied into a throwaway
# git repository, never a re-implementation of it: the fixture suites inside
# that repository deliberately commit, modify a tracked file and create an
# untracked one, which is exactly what cannot be rehearsed against the real
# checkout. The one arm that DOES use the real checkout (TEST-006) only reads
# it, and its whole assertion is that nothing changed.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -uo pipefail

TEST_NAME="aai-repo-tripwire"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_ROOT"

# The ONE thing disposable-worktree isolation
# (spec-suites-run-in-a-disposable-worktree) had to change in an existing suite.
# Every framework arm below runs a BYTE COPY of test-framework.sh over fixture
# suites whose whole job is to dirty their own fixture repository. With
# isolation on, those fixtures dirty a throwaway worktree instead and the
# tripwire never sees the write it exists to catch — which is the right
# behaviour and the wrong test. MEASURED, twice, rather than reasoned: remove
# this export and 6 of the 12 arms go RED (TEST-001, TEST-002, TEST-008,
# TEST-009, TEST-011, TEST-012) against a 12/12 green control. The other six
# stay green; whether any of those then passes for the wrong reason was not
# measured. Either way the suite stops testing the tripwire, so isolation is
# off for this suite's children only.
# It does not weaken the guard: nothing here writes to the real checkout, and
# the outer framework's own tripwire still watches this suite.
export AAI_TEST_ISOLATION=0

TRIPWIRE_LIB="$PROJECT_ROOT/.aai/scripts/lib/repo-tripwire.sh"
# The framework refuses to run without this one too (a run that appends to
# the run ledger unlocked is a run whose ledger cannot be trusted), so a
# fixture carrying a byte copy of the framework has to carry it as well.
APPEND_LOCK_LIB="$PROJECT_ROOT/.aai/scripts/lib/append-lock.sh"
FRAMEWORK="$PROJECT_ROOT/tests/skills/test-framework.sh"
WRAPPER="$PROJECT_ROOT/.aai/scripts/aai-run-tests.sh"

# The maximum number of entries the SHIPPED known-offender table may hold
# (TEST-014). It is zero: disposable-worktree isolation removed the cause of all
# four original exemptions and each was re-measured clean before its entry came
# out. Raising this number is how a new exemption is added — one line, in the
# same diff as the entry it admits, visible to a reviewer. Lowering it again is
# the ratchet working. Deleting the arm is not an option this file offers.
TRIPWIRE_RATCHET_MAX_ENTRIES=0

FAILED=0
# fu-tripwire-fixture-dirs-leak: every `new_fixture` call site is
# `d="$(new_fixture)"` — a command substitution, which runs in a SUBSHELL, so
# a plain array append here (`WORKDIRS+=(...)`) is invisible to the parent
# and the EXIT trap below drained an empty list — 13 fixture directories
# measured left behind after a full run. Identical shape and identical fix
# to tests/skills/test-aai-suite-isolation.sh's own WORKDIR_REGISTRY: a FILE,
# not an array, crosses the subshell boundary.
WORKDIR_REGISTRY="$(mktemp "${TMPDIR:-/tmp}/aai-tripwire-registry.XXXXXX")" \
  || { echo "FAIL $TEST_NAME: no workdir registry could be made; refusing to run a suite that would then leak every fixture it creates" >&2; exit 1; }
register_workdir() { printf '%s\n' "$1" >> "$WORKDIR_REGISTRY"; }

# drain_workdirs removes every directory the registry names. The EXIT trap
# calls it, and so does test_019 (TEST-437), which is how a full run's
# "leaves no temporary directory behind" claim is proven in-process instead of
# by running this whole suite a second time.
drain_workdirs() {
  local d
  while IFS= read -r d; do
    [[ -n "$d" && -d "$d" ]] || continue
    if [[ -d "$d/.git" ]]; then
      git -C "$d" worktree prune >/dev/null 2>&1 || true
    fi
    rm -rf "$d"
  done < "$WORKDIR_REGISTRY"
}

cleanup() {
  drain_workdirs
  rm -f "$WORKDIR_REGISTRY"
}
trap cleanup EXIT

log_pass() { echo "PASS $*"; }
log_fail() { echo "FAIL $*" >&2; FAILED=1; }
log_skip() { echo "SKIP $*"; exit 42; }
log_info() { echo "  $*"; }

check_deps() {
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  command -v bash >/dev/null 2>&1 || log_skip "bash not found"
  [[ -f "$TRIPWIRE_LIB" ]] || log_skip "$TRIPWIRE_LIB not found"
  [[ -f "$FRAMEWORK" ]] || log_skip "$FRAMEWORK not found"
  [[ -f "$WRAPPER" ]] || log_skip "$WRAPPER not found"
}

# strip_ansi — the framework colours its progress lines; assertions read text.
strip_ansi() { sed -E "s/$(printf '\033')\[[0-9;]*m//g"; }

new_fixture() {
  local d
  d="$(mktemp -d "${TMPDIR:-/tmp}/aai-tripwire-fixture.XXXXXX")"
  if [[ -z "$d" || "$d" != /* ]]; then
    log_fail "new_fixture: unsafe temp dir '$d'"
    return 1
  fi
  register_workdir "$d"
  echo "$d"
}

# write_fixture_suite <repo> <name> <body>
# Writes tests/skills/test-aai-<name>.sh. $R inside the body is the repo root.
write_fixture_suite() {
  local repo="$1" name="$2" body="$3"
  {
    echo '#!/usr/bin/env bash'
    echo 'set -uo pipefail'
    echo 'R="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"'
    echo "$body"
  } > "$repo/tests/skills/test-aai-$name.sh"
}

# build_framework_repo <dir> — a throwaway git repository carrying a BYTE COPY
# of the real framework and the real tripwire library, plus a tracked file the
# fixture suites can dirty. tests/skills/results/ is gitignored exactly as it
# is in the real repository: the framework writes each suite's log there
# BETWEEN the two snapshots, so an un-ignored results dir would make every
# suite read dirty. That coupling is asserted for the real tree in TEST-005.
build_framework_repo() {
  local d="$1"
  mkdir -p "$d/tests/skills" "$d/.aai/scripts/lib" "$d/docs/ai/tests"
  cp "$FRAMEWORK" "$d/tests/skills/test-framework.sh"
  cp "$TRIPWIRE_LIB" "$d/.aai/scripts/lib/repo-tripwire.sh"
  cp "$APPEND_LOCK_LIB" "$d/.aai/scripts/lib/append-lock.sh"
  printf 'baseline\n' > "$d/tracked.txt"
  printf 'tests/skills/results/\ndocs/ai/tests/test-runs.jsonl\n' > "$d/.gitignore"
}

# inject_ratchet_entries <framework copy> <entry> [<entry>...]
# Seed known-offender entries into a byte copy's table, at the
# `TRIPWIRE_KNOWN_OFFENDERS=(` anchor, and PROVE every one of them landed. The
# shipped table is empty by design, so an arm that needs the ratchet to fire
# must seed it; an arm whose seeding silently failed would be exercising the
# drained table and passing for the wrong reason, which is why the read-back
# below is not optional. Returns non-zero on any failure and logs nothing — the
# caller owns the message, and log_fail from inside a command substitution never
# reaches the parent anyway.
inject_ratchet_entries() {
  local fw="$1"; shift
  local ents="$fw.entries.tmp" out="$fw.injected.tmp" entry
  : > "$ents" || return 1
  for entry in "$@"; do
    # The injector writes SHELL SOURCE. A quote or a backslash in an entry would
    # change what the copy parses, so refuse rather than corrupt the fixture.
    case "$entry" in
      *\\*|*'"'*) rm -f "$ents"; return 1 ;;
    esac
    printf '  "%s"\n' "$entry" >> "$ents" || { rm -f "$ents"; return 1; }
  done
  # getline from a file, not `-v`: awk processes escape sequences in a `-v`
  # value, so a payload built that way is not the payload that was asked for.
  awk -v ents="$ents" '
    { print }
    /^TRIPWIRE_KNOWN_OFFENDERS=\(/ && !done {
      while ((getline line < ents) > 0) print line
      close(ents)
      done = 1
    }
  ' "$fw" > "$out" || { rm -f "$ents" "$out"; return 1; }
  mv "$out" "$fw" || { rm -f "$ents" "$out"; return 1; }
  rm -f "$ents"
  for entry in "$@"; do
    grep -qF -- "$entry" "$fw" || return 1
  done
  return 0
}

# count_ratchet_entries <framework path>
# Echo the number of entry lines in that file's TRIPWIRE_KNOWN_OFFENDERS table.
# Exit 2 when the anchor is missing, 3 when the table is never closed: an
# UNMEASURABLE table is not a table with nothing in it, and a caller that treats
# those two the same reports a clean ratchet for a file it could not parse.
# Pure awk, so there is no bash-3.2 empty-array or `$?`-after-a-pipe hazard, and
# nothing here logs (it runs inside a command substitution).
count_ratchet_entries() {
  awk '
    /^TRIPWIRE_KNOWN_OFFENDERS=\(/ { inside = 1; anchored = 1; next }
    inside && /^\)[[:space:]]*$/    { inside = 0; closed = 1; next }
    inside {
      line = $0
      sub(/^[[:space:]]+/, "", line)
      if (line != "" && line !~ /^#/) n++
    }
    END {
      if (!anchored) exit 2
      if (!closed) exit 3
      print n + 0
    }
  ' "$1"
}

commit_fixture_repo() {
  local d="$1"
  (
    cd "$d" &&
    git init -q -b main &&
    git config user.email 'tripwire-test@example.com' &&
    git config user.name 'tripwire-test' &&
    git add -A &&
    git commit -q -m 'fixture baseline'
  )
}

# ---------------------------------------------------------------------------
# TEST-001 (Spec-AC-01) — a deliberately dirty suite turns the framework run
# red, and the failure names the suite and the paths it touched. The same run
# carries a clean suite as the in-run green control.
# ---------------------------------------------------------------------------
test_001_framework_bites_on_a_dirty_suite() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  write_fixture_suite "$d" t-clean 'echo "clean fixture: writes nothing"; exit 0'
  write_fixture_suite "$d" t-dirty '
printf "dirt\n" >> "$R/tracked.txt"
printf "x\n" > "$R/untracked-dirt.txt"
echo "dirty fixture: wrote to the shipping repository"
exit 0'
  commit_fixture_repo "$d" || { log_fail "TEST-001 fixture repo init failed"; return; }

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?
  [[ "$rc" -eq 1 ]] || { log_info "TEST-001: framework exit=$rc (want 1)"; ok=0; }

  grep -qE '^\[ *1/ *2\] +aai-t-clean +PASS' <<<"$out" \
    || { log_info "TEST-001: the clean control suite did not PASS: $out"; ok=0; }
  grep -qE 'aai-t-dirty .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-001: the dirty suite was not marked FAIL [TRIPWIRE]: $out"; ok=0; }
  grep -qF "AAI-TRIPWIRE FAIL: test suite 'aai-t-dirty'" <<<"$out" \
    || { log_info "TEST-001: the violation report does not name the offending suite: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE   now:  M tracked.txt' <<<"$out" \
    || { log_info "TEST-001: the report does not name the modified tracked path: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE   now: ?? untracked-dirt.txt' <<<"$out" \
    || { log_info "TEST-001: the report does not name the created untracked path: $out"; ok=0; }
  grep -qF 'Tripwire: 1 suite(s) failed the shipping-repository tripwire' <<<"$out" \
    || { log_info "TEST-001: the summary does not count the violation: $out"; ok=0; }
  grep -qF 'Failed:  1' <<<"$out" \
    || { log_info "TEST-001: the aggregate does not count the tripwire failure as a failure: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-001 a dirty suite turns the framework run red, naming the suite and both changed paths; the clean suite in the same run still passes" \
    || log_fail "TEST-001 framework tripwire bite"
}

# ---------------------------------------------------------------------------
# TEST-002 (Spec-AC-01) — the P1 shape: a suite that COMMITS. The tripwire
# reports the HEAD move, not merely a working-tree difference (a commit leaves
# `git status` clean, so a status-only comparison would see nothing at all).
# ---------------------------------------------------------------------------
test_002_framework_bites_on_a_commit() {
  local d out rc=0 ok=1 head_before head_after
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  write_fixture_suite "$d" t-commit '
printf "committed dirt\n" >> "$R/tracked.txt"
git -C "$R" add -A >/dev/null 2>&1
git -C "$R" commit -q -m "a suite committed to main" >/dev/null 2>&1
echo "commit fixture: HEAD moved and the working tree is clean again"
exit 0'
  commit_fixture_repo "$d" || { log_fail "TEST-002 fixture repo init failed"; return; }
  head_before="$(git -C "$d" rev-parse HEAD)"

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?
  head_after="$(git -C "$d" rev-parse HEAD)"

  [[ "$rc" -eq 1 ]] || { log_info "TEST-002: framework exit=$rc (want 1)"; ok=0; }
  [[ "$head_before" != "$head_after" ]] \
    || { log_info "TEST-002: the fixture did not actually commit, so this arm proves nothing"; ok=0; }
  grep -qE 'aai-t-commit .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-002: a committing suite was not marked FAIL [TRIPWIRE]: $out"; ok=0; }
  grep -qF "AAI-TRIPWIRE   HEAD moved: $head_before -> $head_after" <<<"$out" \
    || { log_info "TEST-002: the report does not name both HEAD shas: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-002 a suite that commits is caught by the HEAD half of the snapshot and both shas are named" \
    || log_fail "TEST-002 framework tripwire HEAD arm"
}

# ---------------------------------------------------------------------------
# TEST-003 (Spec-AC-04) — a suite that never ran must not read as clean. The
# exit-42-is-SKIP contract is unchanged, and a skipped suite, a crashed suite
# and an unguarded snapshot are each reported as NOT ATTESTED rather than
# folded into the clean count.
# ---------------------------------------------------------------------------
test_003_skipped_and_crashed_are_not_clean() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  write_fixture_suite "$d" t-clean 'echo "clean"; exit 0'
  write_fixture_suite "$d" t-crash 'echo "crashed before completing" >&2; exit 3'
  write_fixture_suite "$d" t-skip 'echo "SKIP: dependency missing"; exit 42'
  commit_fixture_repo "$d" || { log_fail "TEST-003 fixture repo init failed"; return; }

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?
  # The crashed suite is a genuine failure, so the run is red for that reason.
  [[ "$rc" -eq 1 ]] || { log_info "TEST-003: framework exit=$rc (want 1, the crashed suite)"; ok=0; }

  grep -qE 'aai-t-skip +SKIP' <<<"$out" \
    || { log_info "TEST-003: exit 42 no longer maps to SKIP: $out"; ok=0; }
  grep -qF 'Skipped: 1' <<<"$out" \
    || { log_info "TEST-003: the skipped suite is not counted as skipped: $out"; ok=0; }
  grep -qE 'aai-t-skip .*\[tripwire NOT ATTESTED — suite skipped \(exit 42\), it never ran\]' <<<"$out" \
    || { log_info "TEST-003: a skipped suite is not reported as NOT ATTESTED: $out"; ok=0; }
  grep -qE 'aai-t-crash .*\[tripwire NOT ATTESTED — suite exited 3 before completing\]' <<<"$out" \
    || { log_info "TEST-003: a crashed suite is not reported as NOT ATTESTED: $out"; ok=0; }
  # Exactly one of the three suites ran to completion with the tree untouched.
  grep -qF 'Tripwire: 1/3 suite(s) attested clean; 2 not attested' <<<"$out" \
    || { log_info "TEST-003: the attested/not-attested accounting is wrong: $out"; ok=0; }
  grep -qF 'Tripwire: 1 suite(s) failed the shipping-repository tripwire' <<<"$out" \
    && { log_info "TEST-003: a run with no violation still reported one: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-003 exit-42-is-SKIP still holds, and a skipped or crashed suite is reported NOT ATTESTED rather than counted clean" \
    || log_fail "TEST-003 skipped/crashed are not clean"
}

# ---------------------------------------------------------------------------
# TEST-004 (Spec-AC-05) — the unmutated green control, and the cost bound. A
# run in which nothing touches the repository is green, every suite keeps its
# own exit code, and the tripwire spends EXACTLY one `git status` pair per
# suite (counted through a PATH shim, not read off the source).
# ---------------------------------------------------------------------------
test_004_clean_run_is_green_and_costs_one_status_pair() {
  local d out rc=0 ok=1 real_git trace n_status n_suites
  real_git="$(command -v git)"
  [[ -n "$real_git" ]] || { log_fail "TEST-004: cannot resolve the real git binary"; return; }

  d="$(new_fixture)" || return
  build_framework_repo "$d"
  write_fixture_suite "$d" t-clean 'echo "clean"; exit 0'
  write_fixture_suite "$d" t-clean-two 'echo "also clean"; exit 0'
  write_fixture_suite "$d" t-skip 'exit 42'
  commit_fixture_repo "$d" || { log_fail "TEST-004 fixture repo init failed"; return; }
  n_suites=3

  trace="$d/git-trace.log"
  mkdir -p "$d/shim"
  {
    echo '#!/bin/sh'
    echo "printf '%s\\n' \"\$*\" >> \"$trace\""
    echo "exec $real_git \"\$@\""
  } > "$d/shim/git"
  chmod +x "$d/shim/git"

  out="$(PATH="$d/shim:$PATH" bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?

  [[ "$rc" -eq 0 ]] || { log_info "TEST-004: a clean run exited $rc (want 0): $out"; ok=0; }
  grep -qF 'Passed:  2' <<<"$out" || { log_info "TEST-004: clean suites did not pass: $out"; ok=0; }
  grep -qF 'Skipped: 1' <<<"$out" || { log_info "TEST-004: exit 42 did not stay SKIP: $out"; ok=0; }
  grep -qF 'Failed:' <<<"$out" && { log_info "TEST-004: a clean run reported failures: $out"; ok=0; }
  grep -qF 'TRIPWIRE' <<<"$out" && { log_info "TEST-004: a clean run emitted a violation report: $out"; ok=0; }
  grep -qF 'Tripwire: 2/3 suite(s) attested clean; 1 not attested' <<<"$out" \
    || { log_info "TEST-004: clean-run attestation accounting wrong: $out"; ok=0; }

  n_status="$(grep -c -- '--no-optional-locks .* status --porcelain=v1' "$trace" 2>/dev/null || echo 0)"
  [[ "$n_status" -eq $((2 * n_suites)) ]] \
    || { log_info "TEST-004: tripwire spent $n_status status calls over $n_suites suites (want $((2 * n_suites)) — one pair each)"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-004 an untouched tree keeps the run green and every exit code intact, at exactly one git status pair per suite (measured: $n_status calls over $n_suites suites)" \
    || log_fail "TEST-004 clean-run control + status-pair bound"
}

# ---------------------------------------------------------------------------
# TEST-005 (Spec-AC-05) — the tripwire's own working files must be invisible
# to it. The framework writes each suite's log into tests/skills/results/
# BETWEEN the two snapshots, so if that directory ever stopped being ignored
# the tripwire would fire on every suite and mean nothing.
# ---------------------------------------------------------------------------
test_005_results_dir_is_ignored_in_the_real_repo() {
  local ok=1
  # Ask about the LOG PATH the framework actually writes, not about the bare
  # directory: a `dir/`-suffixed .gitignore pattern is directory-only, and
  # `git check-ignore` cannot tell that a path is a directory when the path
  # does not exist on disk, so `check-ignore tests/skills/results` reports
  # not-ignored on a fresh clone that has never run the suite. Measured
  # 2026-08-19; it made this arm fail in two unrelated mutation lanes.
  if ! (cd "$PROJECT_ROOT" && git check-ignore -q tests/skills/results/test-run-id/some-skill.log); then
    log_info "TEST-005: the framework's per-suite log path under tests/skills/results/ is NOT git-ignored in this repository — the log is written between the two snapshots, so every suite would trip the tripwire and the check would mean nothing"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-005 tests/skills/results is git-ignored, so the framework's own run artifacts cannot masquerade as a suite's write" \
    || log_fail "TEST-005 results dir ignored"
}

# ---------------------------------------------------------------------------
# TEST-006 (Spec-AC-03) — the two suites that used to rewrite tracked files run
# to completion against the REAL checkout and leave `git status --porcelain=v1`
# and HEAD byte-identical. Demonstrated by running them, per the AC.
# ---------------------------------------------------------------------------
test_006_fixed_suites_leave_the_real_tree_untouched() {
  local ok=1 suite rc before after state
  # shellcheck source=lib/../../.aai/scripts/lib/repo-tripwire.sh
  source "$TRIPWIRE_LIB"
  for suite in test-aai-doc-numbering test-aai-deslop; do
    before="$(mktemp "${TMPDIR:-/tmp}/aai-tripwire-b.XXXXXX")"; after="$(mktemp "${TMPDIR:-/tmp}/aai-tripwire-a.XXXXXX")"
    aai_tripwire_snapshot "$PROJECT_ROOT" "$before"
    rc=0
    (cd "$PROJECT_ROOT" && bash "tests/skills/$suite.sh") >/dev/null 2>&1 || rc=$?
    aai_tripwire_snapshot "$PROJECT_ROOT" "$after"
    state="$(aai_tripwire_state "$before" "$after")"
    if [[ "$state" != "clean" ]]; then
      log_info "TEST-006: $suite left the shipping repository $state (suite exit $rc)"
      aai_tripwire_report "$before" "$after" "$suite" "AAI-TRIPWIRE" | while IFS= read -r l; do log_info "$l"; done
      ok=0
    fi
    if [[ "$rc" -ne 0 && "$rc" -ne 42 ]]; then
      log_info "TEST-006: $suite exited $rc — it must run to COMPLETION against the real tree, not abort early"
      ok=0
    fi
    rm -f "$before" "$after"
  done
  [[ $ok -eq 1 ]] && log_pass "TEST-006 test-aai-doc-numbering and test-aai-deslop both run to completion against the real checkout leaving HEAD and git status --porcelain=v1 byte-identical" \
    || log_fail "TEST-006 fixed suites leave the real tree untouched"
}

# ---------------------------------------------------------------------------
# TEST-007 (Spec-AC-02) — the same violation is caught at the second funnel,
# .aai/scripts/aai-run-tests.sh. Report-only there by design: the wrapper's
# exit code is a pinned contract, so it is proven UNCHANGED in both the clean
# and the dirty case. A tripwire that could not arm because the INSTALLATION is
# broken (no library) says so; one that could never arm because the ENVIRONMENT
# has no usable git is silent per run, since that is not news about the run.
# ---------------------------------------------------------------------------
test_007_wrapper_reports_the_same_violation() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  mkdir -p "$d/.aai/scripts/lib"
  cp "$WRAPPER" "$d/.aai/scripts/aai-run-tests.sh"
  cp "$TRIPWIRE_LIB" "$d/.aai/scripts/lib/repo-tripwire.sh"
  printf 'baseline\n' > "$d/tracked.txt"
  # Each invocation must produce a DISTINCT porcelain line. `git status
  # --porcelain=v1` reports the change CLASS, not the content: a second append
  # to an already-" M" file leaves the status output byte-identical, so a
  # fixture that only appended twice would make arm (c) unfalsifiable. See the
  # spec's D7 for the same limitation stated as a shipped property.
  {
    echo '#!/usr/bin/env bash'
    echo "printf 'dirt\\n' >> \"$d/tracked.txt\""
    echo "printf 'x\\n' > \"$d/dirt-\$\$.txt\""
    echo 'exit "${1:-0}"'
  } > "$d/dirty.sh"
  commit_fixture_repo "$d" || { log_fail "TEST-007 fixture repo init failed"; return; }

  # (a) clean command: no tripwire output at all, exit code untouched.
  out="$(bash "$d/.aai/scripts/aai-run-tests.sh" true 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-007(a): clean run exit=$rc (want 0)"; ok=0; }
  grep -qF 'AAI-TRIPWIRE' <<<"$out" \
    && { log_info "TEST-007(a): a clean run emitted tripwire output: $out"; ok=0; }

  # (b) dirty command exiting 0: reported, exit code still 0.
  rc=0
  out="$(bash "$d/.aai/scripts/aai-run-tests.sh" bash "$d/dirty.sh" 0 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-007(b): exit=$rc (want the command's own 0 — the wrapper contract is report-only)"; ok=0; }
  # fu-tripwire-fail-with-rc0: this path is report-only, so it must not say
  # FAIL — a FAIL line next to exit 0 made a green sweep read as red.
  grep -qF 'AAI-TRIPWIRE WARNING: the wrapped command' <<<"$out" \
    || { log_info "TEST-007(b): the wrapper did not report the violation as a WARNING: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE FAIL' <<<"$out" \
    && { log_info "TEST-007(b): a report-only run at exit 0 printed a FAIL line: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE   now:  M tracked.txt' <<<"$out" \
    || { log_info "TEST-007(b): the wrapper report does not name the changed path: $out"; ok=0; }

  # (c) dirty command exiting 7: the real exit code still surfaces unchanged.
  rc=0
  out="$(bash "$d/.aai/scripts/aai-run-tests.sh" bash "$d/dirty.sh" 7 2>&1)" || rc=$?
  [[ "$rc" -eq 7 ]] || { log_info "TEST-007(c): exit=$rc (want the command's own 7)"; ok=0; }
  grep -qF 'AAI-TRIPWIRE WARNING: the wrapped command' <<<"$out" \
    || { log_info "TEST-007(c): the wrapper did not report the violation as a WARNING: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE FAIL' <<<"$out" \
    && { log_info "TEST-007(c): the tripwire did not set this exit code, so it must not claim a FAIL: $out"; ok=0; }

  # (d) library missing: the wrapper says it is unarmed instead of staying
  # silent, and still runs the command with its own exit code.
  local d2 out2 rc2=0
  d2="$(new_fixture)" || return
  mkdir -p "$d2/.aai/scripts/lib"
  cp "$WRAPPER" "$d2/.aai/scripts/aai-run-tests.sh"
  commit_fixture_repo "$d2" || { log_fail "TEST-007 second fixture repo init failed"; return; }
  out2="$(bash "$d2/.aai/scripts/aai-run-tests.sh" sh -c 'exit 5' 2>&1)" || rc2=$?
  [[ "$rc2" -eq 5 ]] || { log_info "TEST-007(d): exit=$rc2 (want 5)"; ok=0; }
  grep -qF 'AAI-TRIPWIRE: NOTE - not armed' <<<"$out2" \
    || { log_info "TEST-007(d): a missing tripwire library degraded SILENTLY: $out2"; ok=0; }

  # (e) an environment where the tripwire can NEVER arm (the checkout is not a
  # git repository at all, which is what the WSL1 CI leg looks like from inside
  # WSL: git cannot read /mnt/d) must not print a per-run note. The fact is a
  # constant of the machine, and on that boundary the line displaced
  # aai-run-tests.ps1's own AAI-BRANCH diagnostic on every invocation.
  local d3 out3 rc3=0
  d3="$(new_fixture)" || return
  mkdir -p "$d3/.aai/scripts/lib"
  cp "$WRAPPER" "$d3/.aai/scripts/aai-run-tests.sh"
  cp "$TRIPWIRE_LIB" "$d3/.aai/scripts/lib/repo-tripwire.sh"
  # Deliberately NOT a git repository: no commit_fixture_repo here.
  # AAI_RESIDUE_IN_TEST: this fixture ships no lib/test-residue.sh, and outside
  # a test the wrapper rightly says so. That note is not the tripwire's.
  out3="$(AAI_RESIDUE_IN_TEST=1 bash "$d3/.aai/scripts/aai-run-tests.sh" sh -c 'exit 0' 2>&1)" || rc3=$?
  [[ "$rc3" -eq 0 ]] || { log_info "TEST-007(e): exit=$rc3 (want 0)"; ok=0; }
  [[ -n "$out3" ]] && { log_info "TEST-007(e): a tripwire that could never arm still wrote to the wrapper's stderr: $out3"; ok=0; }

  # (f) the opposite case must stay loud: the before-snapshot WAS taken and the
  # command then made the repository unreadable. That is news about this run.
  local d4 out4 rc4=0
  d4="$(new_fixture)" || return
  mkdir -p "$d4/.aai/scripts/lib"
  cp "$WRAPPER" "$d4/.aai/scripts/aai-run-tests.sh"
  cp "$TRIPWIRE_LIB" "$d4/.aai/scripts/lib/repo-tripwire.sh"
  printf 'baseline\n' > "$d4/tracked.txt"
  commit_fixture_repo "$d4" || { log_fail "TEST-007 fourth fixture repo init failed"; return; }
  out4="$(bash "$d4/.aai/scripts/aai-run-tests.sh" sh -c "rm -rf '$d4/.git'; exit 9" 2>&1)" || rc4=$?
  [[ "$rc4" -eq 9 ]] || { log_info "TEST-007(f): exit=$rc4 (want the command's own 9)"; ok=0; }
  [[ -d "$d4/.git" ]] && { log_info "TEST-007(f): the fixture did not actually remove .git, so this arm proves nothing"; ok=0; }
  grep -qF 'the after-snapshot of' <<<"$out4" \
    || { log_info "TEST-007(f): a repository made unreadable mid-run was reported SILENTLY: $out4"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-007 the ad hoc funnel reports the same violation naming the command and the path, leaves every exit code untouched, is silent on a clean run and where the tripwire could never arm, and names both a missing library and a repository made unreadable mid-run" \
    || log_fail "TEST-007 wrapper funnel"
}

# ---------------------------------------------------------------------------
# TEST-008 (Spec-AC-06) — the known-offender ratchet MECHANISM. The arm used to
# read the SHIPPED allowlist, naming its fixture suites after the four real
# entries; draining that table (spec-drain-the-tripwire-known-offender-list)
# turned this arm red, which is the correct consequence and not a defect in it.
# It now seeds the entries it needs into its own byte copy, with fixture-scoped
# registry ids so nobody mistakes them for live items, and asserts the seeding
# landed before drawing any conclusion. What is covered is unchanged: the
# mechanism, not the contents of the shipped file — TEST-014 covers that, from
# the opposite direction. Three properties in one run: an entry inside its paths
# warns and does not fail, an entry OUTSIDE its paths still fails, and an
# unlisted suite still fails (Spec-AC-01 intact). The drain report that used to print STALE for an entry
# whose suite changed nothing is deleted (D8) — "changed nothing in this run" is
# also true of a suite that skipped or crashed, so the line told the operator to
# delete a live entry. NOTHING here asserts that absence: no arm constrains
# framework output for an unused entry, so reintroducing a drain would not turn
# this arm red. Left uncovered deliberately: this arm's OWN header once justified
# that with a since-withdrawn claim ("the ratchet is transitional… deleted once
# suites run in a disposable worktree", owner hitl_decision 2026-08-19). A later
# decision (owner hitl_decision 2026-08-23T20:05:00Z) supersedes it — the
# tripwire, its ratchet and its hashing are PERMANENT, not a mechanism being
# phased out. What actually shipped: disposable-worktree isolation removed the
# CAUSE of the four original exemptions (spec-drain-the-tripwire-known-offender-
# list), which is why the shipped table is empty; it did not, and does not,
# retire the ratchet MECHANISM this test seeds and exercises. The coverage gap
# this comment originally excused stands on its own now — re-argued rather than
# assumed away — tracked as fu-tripwire-suite-comment-transitional.
# ---------------------------------------------------------------------------
test_008_known_offender_ratchet() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  mkdir -p "$d/docs/ai"
  printf 'index\n' > "$d/docs/INDEX.md"
  printf '<html>\n' > "$d/docs/ai/overview.html"
  printf '{}\n' > "$d/docs/ai/overview-data.json"

  inject_ratchet_entries "$d/tests/skills/test-framework.sh" \
    "aai-metrics|fu-fixture-metrics-overview|docs/ai/overview.html docs/ai/overview-data.json" \
    "aai-state|fu-fixture-state-index|docs/INDEX.md" \
    "aai-hitl-propagation|fu-fixture-hitl-index|docs/INDEX.md" \
    || { log_fail "TEST-008 could not seed the ratchet entries into the byte copy"; return; }

  # On the list, and stays inside the two paths its entry names.
  write_fixture_suite "$d" metrics '
printf "regenerated\n" >> "$R/docs/ai/overview.html"
printf "regenerated\n" >> "$R/docs/ai/overview-data.json"
exit 0'
  # On the list for docs/INDEX.md only. It writes that path AND one its entry
  # does not name, which is the case an entry must not cover. The second path is
  # a NEW untracked file rather than one of the paths above: aai-metrics runs
  # first in the discovery order and has already dirtied those, and D7 means a
  # second write to an already-dirty path leaves porcelain byte-identical — a
  # fixture built that way reads clean and proves nothing (measured, first run).
  write_fixture_suite "$d" state '
printf "my own path\n" >> "$R/docs/INDEX.md"
printf "stray\n" > "$R/stray-from-state.txt"
exit 0'
  # Not on the list at all: the ratchet must not have relaxed the default.
  write_fixture_suite "$d" t-dirty '
printf "dirt\n" >> "$R/tracked.txt"
exit 0'
  # On the list, but writes nothing. It is one of the two suites the
  # attested-clean assertion below counts; nothing here asserts what the run
  # says ABOUT its unused entry (see the header note on the deleted drain
  # report).
  write_fixture_suite "$d" hitl-propagation 'echo "clean now"; exit 0'
  write_fixture_suite "$d" t-clean 'echo "clean"; exit 0'
  commit_fixture_repo "$d" || { log_fail "TEST-008 fixture repo init failed"; return; }

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?

  [[ "$rc" -eq 1 ]] || { log_info "TEST-008: framework exit=$rc (want 1 — two suites are outside the ratchet)"; ok=0; }

  # (a) allowlisted suite, listed paths: warns loudly, does not fail the run.
  grep -qE 'aai-metrics .*PASS.*\[tripwire ALLOWED' <<<"$out" \
    || { log_info "TEST-008(a): an allowlisted suite inside its paths did not pass with an ALLOWED label: $out"; ok=0; }
  grep -qF "AAI-TRIPWIRE WARNING: test suite 'aai-metrics' changed the shipping repository." <<<"$out" \
    || { log_info "TEST-008(a): no WARNING naming the allowlisted suite: $out"; ok=0; }
  grep -qF 'allowed by the known-offender ratchet: fu-fixture-metrics-overview' <<<"$out" \
    || { log_info "TEST-008(a): the WARNING does not name the registry item: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE   changed: docs/ai/overview.html' <<<"$out" \
    || { log_info "TEST-008(a): the WARNING does not name the changed path: $out"; ok=0; }
  grep -qF 'Tripwire: 1 known-offender suite(s) changed the shipping repository inside their allowlisted paths' <<<"$out" \
    || { log_info "TEST-008(a): the aggregate does not count allowlisted writes separately: $out"; ok=0; }

  # (b) allowlisted suite, UNLISTED path: still fails. An entry is scoped to
  # its paths, never blanket permission for the suite that holds it.
  grep -qE 'aai-state .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-008(b): an allowlisted suite dirtying an unlisted path did not fail: $out"; ok=0; }
  grep -qF "NOTE: 'aai-state' is on the known-offender ratchet (fu-fixture-state-index) for: docs/INDEX.md" <<<"$out" \
    || { log_info "TEST-008(b): the failure does not explain which entry was exceeded: $out"; ok=0; }
  grep -qF 'It also changed: stray-from-state.txt' <<<"$out" \
    || { log_info "TEST-008(b): the failure does not name the unlisted path: $out"; ok=0; }
  grep -qE 'aai-state .*PASS' <<<"$out" \
    && { log_info "TEST-008(b): writing one listed path bought a pass for an unlisted one: $out"; ok=0; }

  # (c) Spec-AC-01 intact: a suite that is not on the list still fails.
  grep -qE 'aai-t-dirty .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-008(c): a NON-allowlisted dirty suite no longer fails the run: $out"; ok=0; }
  grep -qF 'Failed:  2' <<<"$out" \
    || { log_info "TEST-008(c): the aggregate does not count exactly the two non-ratcheted failures: $out"; ok=0; }

  # An allowlisted write is never folded into the attested-clean count.
  grep -qF 'Tripwire: 2/5 suite(s) attested clean; 3 not attested' <<<"$out" \
    || { log_info "TEST-008: allowlisted/failed suites are miscounted in the attestation line: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-008 the seeded ratchet warns for a known offender inside its listed paths, still fails it outside them, and still fails an unlisted suite" \
    || log_fail "TEST-008 known-offender ratchet"
}

# ---------------------------------------------------------------------------
# TEST-009 (Spec-AC-04) — an unavailable after-snapshot must not read as clean.
# A suite that destroys .git leaves the tripwire with nothing to compare; before
# this branch existed the framework exited 0 with a PASS line for exactly this
# fixture (fu-tripwire-unavailable-not-red). It now fails closed.
# ---------------------------------------------------------------------------
test_009_unavailable_after_snapshot_fails_closed() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  write_fixture_suite "$d" t-nuke '
printf "dirt\n" >> "$R/tracked.txt"
rm -rf "$R/.git"
echo "nuke fixture: wrote to the repository, then removed .git"
exit 0'
  commit_fixture_repo "$d" || { log_fail "TEST-009 fixture repo init failed"; return; }

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?

  [[ "$rc" -eq 1 ]] || { log_info "TEST-009: framework exit=$rc (want 1 — an unreadable repository must not be green): $out"; ok=0; }
  [[ -d "$d/.git" ]] && { log_info "TEST-009: the fixture did not actually destroy .git, so this arm proves nothing"; ok=0; }
  grep -qE 'aai-t-nuke .*FAIL.*\[TRIPWIRE UNAVAILABLE\]' <<<"$out" \
    || { log_info "TEST-009: a suite that left no readable snapshot was not failed: $out"; ok=0; }
  grep -qF 'left no readable snapshot of the shipping repository' <<<"$out" \
    || { log_info "TEST-009: the failure does not say why it fired: $out"; ok=0; }
  grep -qF 'An unavailable snapshot is not evidence of a clean tree, so this fails closed.' <<<"$out" \
    || { log_info "TEST-009: the failure does not state the fail-closed rule: $out"; ok=0; }
  grep -qE 'aai-t-nuke .*PASS' <<<"$out" \
    && { log_info "TEST-009: the suite still reads as a PASS: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-009 a suite that leaves the repository unreadable fails closed instead of reading as clean" \
    || log_fail "TEST-009 unavailable after-snapshot fails closed"
}

# ---------------------------------------------------------------------------
# TEST-010 (Spec-AC-04) — the other half of the same honesty rule, and the
# reason TEST-009 keys on the BEFORE snapshot: a framework run in a directory
# that is not a git repository at all was never armed. That degrades with a
# named note on the suite's OWN progress line — it must not be a bare PASS, and
# it must not fail the run either.
# ---------------------------------------------------------------------------
test_010_unarmed_run_is_labelled_not_failed() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  write_fixture_suite "$d" t-clean 'echo "clean"; exit 0'
  # Deliberately NOT a git repository: no commit_fixture_repo here.

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?

  [[ "$rc" -eq 0 ]] || { log_info "TEST-010: an unarmed run exited $rc (want 0 — not being a git repository is not a suite failure): $out"; ok=0; }
  grep -qE 'aai-t-clean .*PASS.*\[tripwire NOT ARMED' <<<"$out" \
    || { log_info "TEST-010: an exit-0 suite with an unarmed tripwire printed a bare PASS instead of naming it: $out"; ok=0; }
  grep -qF 'Tripwire: 0/1 suite(s) attested clean; 1 not attested' <<<"$out" \
    || { log_info "TEST-010: an unarmed suite was folded into the attested count: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-010 a run whose tripwire could not arm at all labels every progress line NOT ARMED and stays green" \
    || log_fail "TEST-010 unarmed run labelled on its own line"
}

# ---------------------------------------------------------------------------
# TEST-011 (Spec-AC-06) — the ratchet must not manufacture the masking it is
# exempted under. D7 says a SECOND write to an already-dirty path leaves
# `git status --porcelain=v1` byte-identical; the ratchet is what produces the
# first write, so on a CLEAN checkout the first allowlisted suite dirties
# docs/INDEX.md and every later writer of that path — listed or not — used to
# read clean: a bare PASS and a place in the attested count. Three suites write
# ONE path in sequence, which is the only order in which the defect appears.
# Like TEST-008, this arm used to lean on the shipped table and now seeds its
# own two entries: the shipped table is empty, so a suite it does not seed would
# simply fail as an unlisted writer and the masking would never be reached.
# ---------------------------------------------------------------------------
test_011_ratchet_paths_are_content_watched() {
  local d out rc=0 ok=1 appended
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  mkdir -p "$d/docs/ai"
  printf 'index\n' > "$d/docs/INDEX.md"

  inject_ratchet_entries "$d/tests/skills/test-framework.sh" \
    "aai-hitl-propagation|fu-fixture-hitl-index|docs/INDEX.md" \
    "aai-state|fu-fixture-state-index|docs/INDEX.md" \
    || { log_fail "TEST-011 could not seed the ratchet entries into the byte copy"; return; }

  # Runs first (sort order): on the list, writes its listed path. From here on
  # docs/INDEX.md is ' M' and its status line can no longer move.
  write_fixture_suite "$d" hitl-propagation '
printf "first listed write\n" >> "$R/docs/INDEX.md"
exit 0'
  # On the list for the same path, and writes it SECOND. Its entry is live, so
  # it must read ALLOWED rather than the bare PASS the masking produced.
  write_fixture_suite "$d" state '
printf "second listed write\n" >> "$R/docs/INDEX.md"
exit 0'
  # Not on the list at all, writes the same path THIRD. Spec-AC-06's "a suite
  # that is not on the list still fails" has to survive the ratchet firing.
  write_fixture_suite "$d" zz-evil '
printf "unlisted write\n" >> "$R/docs/INDEX.md"
exit 0'
  commit_fixture_repo "$d" || { log_fail "TEST-011 fixture repo init failed"; return; }

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?

  # The fixture must really have written three times, or the arm proves nothing.
  appended="$(grep -c 'write$' "$d/docs/INDEX.md" 2>/dev/null || echo 0)"
  [[ "$appended" -eq 3 ]] \
    || { log_info "TEST-011: the three fixture suites appended $appended line(s), want 3 — the arm is not measuring what it claims"; ok=0; }

  [[ "$rc" -eq 1 ]] || { log_info "TEST-011: framework exit=$rc (want 1 — the unlisted third writer must turn the run red): $out"; ok=0; }
  grep -qE 'aai-zz-evil .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-011: an UNLISTED suite writing an already-dirty ratchet path did not fail: $out"; ok=0; }
  grep -qF "AAI-TRIPWIRE FAIL: test suite 'aai-zz-evil'" <<<"$out" \
    || { log_info "TEST-011: the violation block does not name the unlisted suite: $out"; ok=0; }
  grep -qF 'content changed (git status class unmoved, caught by the ratchet-path hash): docs/INDEX.md' <<<"$out" \
    || { log_info "TEST-011: the violation names no path, so the report is undiagnosable: $out"; ok=0; }
  grep -qE 'aai-state .*PASS.*\[tripwire ALLOWED' <<<"$out" \
    || { log_info "TEST-011: the SECOND listed writer did not read as ALLOWED (a bare PASS is the masked reading): $out"; ok=0; }
  grep -qF 'Tripwire: 0/3 suite(s) attested clean' <<<"$out" \
    || { log_info "TEST-011: a masked writer was folded into the attested-clean count: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-011 a second and a third write to one ratchet path are seen: the listed writer reads ALLOWED, the unlisted writer fails the run naming the path, and none of the three counts as attested clean" \
    || log_fail "TEST-011 ratchet paths are content-watched"
}

# ---------------------------------------------------------------------------
# TEST-012 (Spec-AC-06) — two ways the table itself can lie, both silent before
# this arm. A path field is matched LITERALLY: without `set -f` around the split
# it is a glob, and `docs/*` would exempt whatever it matches in the framework's
# working directory. A second entry for one suite is unreachable behind the
# first-match lookup. Both collisions have to be BUILT, so this arm seeds them —
# through the same injector TEST-008 and TEST-011 use now that the shipped table
# is empty.
# ---------------------------------------------------------------------------
test_012_ratchet_table_collisions_are_named() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  mkdir -p "$d/docs/ai"
  printf 'index\n' > "$d/docs/INDEX.md"
  printf '<html>\n' > "$d/docs/ai/overview.html"

  # Seed three colliding entries into the byte copy's table.
  inject_ratchet_entries "$d/tests/skills/test-framework.sh" \
    "aai-dup-victim|fu-dup-first-entry|docs/INDEX.md" \
    "aai-dup-victim|fu-dup-second-entry|docs/ai/overview.html" \
    "aai-glob-suite|fu-glob-entry|docs/*" \
    || { log_fail "TEST-012 could not inject the colliding entries"; return; }

  # Covered ONLY by the dead second entry, so it must still fail.
  write_fixture_suite "$d" dup-victim '
printf "dup\n" >> "$R/docs/ai/overview.html"
exit 0'
  # docs/INDEX.md is exactly what `docs/*` expands to in the framework's CWD, so
  # this suite passes if and only if the path field was glob-expanded.
  write_fixture_suite "$d" glob-suite '
printf "glob\n" >> "$R/docs/INDEX.md"
exit 0'
  commit_fixture_repo "$d" || { log_fail "TEST-012 fixture repo init failed"; return; }

  # Run WITH the fixture root as the working directory: a glob in an entry can
  # only widen against the CWD, so running from anywhere else would make the
  # arm pass for the wrong reason.
  out="$( cd "$d" && bash tests/skills/test-framework.sh 2>&1 | strip_ansi )" || rc=$?

  [[ -f "$d/docs/INDEX.md" ]] \
    || { log_info "TEST-012: docs/INDEX.md is absent, so 'docs/*' would have matched nothing anyway and the glob half proves nothing"; ok=0; }
  [[ "$rc" -eq 1 ]] || { log_info "TEST-012: framework exit=$rc (want 1 — neither suite is covered): $out"; ok=0; }
  grep -qF "DUPLICATE ratchet entry for suite 'aai-dup-victim'" <<<"$out" \
    || { log_info "TEST-012: a colliding second entry was dropped silently: $out"; ok=0; }
  grep -qE 'aai-dup-victim .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-012: the dead second entry still exempted its suite, so the warning describes the wrong behaviour: $out"; ok=0; }
  grep -qF "names path 'docs/*', which contains a glob metacharacter" <<<"$out" \
    || { log_info "TEST-012: a glob-shaped entry path was accepted without a word: $out"; ok=0; }
  grep -qE 'aai-glob-suite .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-012: 'docs/*' was expanded against the working directory and exempted a path it does not name: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-012 a duplicate ratchet entry is named and stays dead, and a glob-shaped entry path is named and matches nothing instead of silently widening to the working directory" \
    || log_fail "TEST-012 ratchet table collisions are named"
}

# ---------------------------------------------------------------------------
# TEST-013 (spec-drain-the-tripwire-known-offender-list Spec-AC-02) — the drain
# BITES. Four suites were exempt because they wrote to the shipping repository;
# disposable-worktree isolation fixed that and all four were re-measured clean,
# so the entries came out. This arm is the proof that removing them removed the
# exemption and not merely the paperwork: a suite carrying a formerly exempt
# NAME, writing a formerly exempt PATH, against a byte copy of the SHIPPED
# table, must now fail the run and be named.
#
# It deliberately seeds NOTHING. That makes its fixture the one place where an
# empty shipped table could make the arm pass for the wrong reason, so the
# vacuity guard below refuses to conclude anything from a byte copy that carries
# no table at all.
#
# The coupling that follows from that is deliberate too: the day someone
# legitimately raises TRIPWIRE_RATCHET_MAX_ENTRIES, this arm's premise is gone
# and it reports UNCOVERED rather than passing on a table it is not testing.
# Adding an exemption therefore costs two edits, in one diff — the number in
# TEST-014, and whatever this arm has to become. That is the price of an
# exemption, and it is meant to be paid in front of a reviewer.
# ---------------------------------------------------------------------------
test_013_drained_list_exempts_nobody() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  mkdir -p "$d/docs/ai"
  printf 'index\n' > "$d/docs/INDEX.md"
  printf '<html>\n' > "$d/docs/ai/overview.html"

  # Vacuity guard: no table in the copy means the fixture is broken, not that
  # the drained table exempts nobody. UNCOVERED fails; it never passes.
  local shipped_count="" shipped_rc=0
  shipped_count="$(count_ratchet_entries "$d/tests/skills/test-framework.sh")"
  shipped_rc=$?
  if [[ $shipped_rc -ne 0 ]]; then
    log_fail "TEST-013 UNCOVERED — the byte copy carries no readable TRIPWIRE_KNOWN_OFFENDERS table (count_ratchet_entries exit $shipped_rc), so 'the drained table exempts nobody' was never exercised"
    return
  fi
  # Spec-AC-13 (fu-test013-uncovered-on-legal-max-raise): this arm MEANS
  # "neither fixture suite it plants below is in the offender table", not
  # "the table has zero entries" — the two are the same thing only by
  # coincidence of when this was written. A `-ne 0` premise reddens the
  # cheapest legal repair a maintainer can make (a reviewed raise of
  # TRIPWIRE_RATCHET_MAX_ENTRIES to admit a genuinely new, reviewed
  # exemption unrelated to either name below), which is exactly D7's shape:
  # a COUNT pin standing in for a SUBSET claim. Checked against the actual
  # property instead.
  local table_body
  table_body="$(awk '
    /^TRIPWIRE_KNOWN_OFFENDERS=\(/ { inside = 1; next }
    inside && /^\)[[:space:]]*$/    { inside = 0; next }
    inside { print }
  ' "$d/tests/skills/test-framework.sh")"
  if grep -qE 'aai-hitl-propagation|aai-metrics' <<<"$table_body"; then
    log_fail "TEST-013 UNCOVERED — the shipped table already lists aai-hitl-propagation or aai-metrics as exempt, so this arm's fixture suites would not be proving a REMOVED exemption; use different fixture suite names or a different arm"
    return
  fi

  write_fixture_suite "$d" hitl-propagation '
printf "formerly exempt write\n" >> "$R/docs/INDEX.md"
exit 0'
  write_fixture_suite "$d" metrics '
printf "formerly exempt write\n" >> "$R/docs/ai/overview.html"
exit 0'
  commit_fixture_repo "$d" || { log_fail "TEST-013 fixture repo init failed"; return; }

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?

  [[ "$rc" -eq 1 ]] \
    || { log_info "TEST-013: framework exit=$rc (want 1 — neither suite is exempt any more): $out"; ok=0; }
  grep -qE 'aai-hitl-propagation .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-013: a formerly exempt suite writing docs/INDEX.md did not fail: $out"; ok=0; }
  grep -qE 'aai-metrics .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-013: a formerly exempt suite writing docs/ai/overview.html did not fail: $out"; ok=0; }
  grep -qF "AAI-TRIPWIRE FAIL: test suite 'aai-hitl-propagation'" <<<"$out" \
    || { log_info "TEST-013: the violation block does not name aai-hitl-propagation: $out"; ok=0; }
  grep -qF "AAI-TRIPWIRE FAIL: test suite 'aai-metrics'" <<<"$out" \
    || { log_info "TEST-013: the violation block does not name aai-metrics: $out"; ok=0; }
  grep -qF 'tripwire ALLOWED' <<<"$out" \
    && { log_info "TEST-013: something still reads ALLOWED, so an exemption survived the drain: $out"; ok=0; }
  grep -qF 'Failed:  2' <<<"$out" \
    || { log_info "TEST-013: the aggregate does not count both formerly exempt suites as failures: $out"; ok=0; }
  grep -qF 'Tripwire: 0/2 suite(s) attested clean' <<<"$out" \
    || { log_info "TEST-013: a formerly exempt writer was folded into the attested-clean count: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-013 with the known-offender table drained, a suite carrying a formerly exempt name and writing a formerly exempt path fails the run and is named, and nothing reads ALLOWED" \
    || log_fail "TEST-013 the drained list exempts nobody"
}

# ---------------------------------------------------------------------------
# TEST-014 (spec-drain-the-tripwire-known-offender-list Spec-AC-04) — a LENGTH
# RATCHET on the shipped table, not a bare emptiness assertion. At a maximum of
# zero the two accept exactly the same file, so the choice is not about
# detection power; it is about which edit the next engineer reaches for. Under a
# bare "must be empty" arm there is no legal edit that keeps the arm and admits a
# genuinely needed exemption, so the cheapest path is to delete the arm and the
# whole class of assertion vanishes silently. Under a ratchet the cheapest path
# is to raise the maximum by one: the arm survives, the number is in the diff,
# and the trend is legible. Legible erosion beats a silent hole.
# ---------------------------------------------------------------------------
# The absolute grep path, pinned for the arms below. This repository aliases
# grep to ugrep in interactive shells and a census shim has replaced it in
# non-interactive ones; an arm that reads the shipped framework must measure the
# POSIX grep CI resolves to, not whatever is in front of it.
TW_GREP=/usr/bin/grep
if [[ ! -x "$TW_GREP" ]]; then
  TW_GREP=grep
  echo "  NOTE: /usr/bin/grep is absent — TEST-015 falls back to the bare name, which this repository aliases; its reads are weaker on this machine" >&2
fi
# Honest boundary: this pins 7 of the 68 grep sites in this file. The other 61
# predate it and are unpinned. A half-pinned file advertises a guarantee it does
# not keep, which code review judged WORSE than a consistently unpinned one —
# filed rather than swept, because pinning 61 call sites is its own change.

# --- TEST-015 — the always-watch floor exists and is not derived from the table
# Validation of this scope found the floor shipped with ZERO coverage: deleting
# TRIPWIRE_ALWAYS_WATCH left the suite 14/14 green while a measured regression
# came back (the second same-run writer of docs/INDEX.md printed a bare PASS and
# was counted attested clean, with the write landed). The floor is the fix for
# fu-watch-paths-empty-reopens-d7, and a fix nothing asserts is a fix waiting to
# be deleted by someone tidying up.
test_015_always_watch_floor_is_declared() {
  local d="" fw="" floor_n=0 seeded_n=0

  d="$(new_fixture)" || return
  build_framework_repo "$d"
  fw="$d/tests/skills/test-framework.sh"
  [[ -f "$fw" ]] || { log_fail "TEST-015: the fixture has no framework copy to read"; return; }

  # The floor is DECLARED, and it holds THESE THREE PATHS BY NAME. Counting was
  # not enough: code review and Codex both broke the first version by swapping
  # two of the three for decoys — the count stayed at 3, the suite stayed green,
  # and the second same-run writer of docs/ai/overview.html went back to a bare
  # PASS with the write landed. A floor is an identity, not a quantity. Read
  # from the byte copy the fixture holds, so this reads what CI reads.
  "$TW_GREP" -q '^TRIPWIRE_ALWAYS_WATCH=(' "$fw" \
    || { log_fail "TEST-015: TRIPWIRE_ALWAYS_WATCH is gone — the D7 floor was removed; see fu-watch-paths-empty-reopens-d7 for what that reopens"; return; }
  local want p_missing=""
  for want in "docs/INDEX.md" "docs/ai/overview.html" "docs/ai/overview-data.json"; do
    "$TW_GREP" -qF "  \"$want\"" "$fw" || p_missing="$p_missing $want"
  done
  [[ -z "$p_missing" ]] \
    || { log_fail "TEST-015: the always-watch floor no longer names:$p_missing — every path it drops silently reopens the D7 blind spot for that path (fu-watch-paths-empty-reopens-d7)"; return; }
  floor_n="$("$TW_GREP" -c '^  "docs/' "$fw" || true)"
  [[ "$floor_n" -ge 3 ]] \
    || { log_fail "TEST-015: the always-watch floor declares $floor_n path(s), want at least 3 — a shrinking floor is the regression returning by instalments"; return; }

  # It SEEDS the watch set, rather than merely existing beside it. A floor that
  # is declared and then not used is the same hole with a comment on it.
  "$TW_GREP" -q '^TRIPWIRE_WATCH_PATHS=("\${TRIPWIRE_ALWAYS_WATCH\[@\]}")' "$fw" \
    || { log_fail "TEST-015: TRIPWIRE_WATCH_PATHS no longer starts from the floor, so the hashed set is derived from the exemption table again"; return; }

  # And the dedup set is seeded from it, so a table entry naming one of the
  # three cannot double-hash the path (measured both ways during validation).
  "$TW_GREP" -q 'for p in "\${TRIPWIRE_ALWAYS_WATCH\[@\]}"; do' "$fw" \
    || { log_fail "TEST-015: the dedup set is no longer seeded from the floor, so a table entry naming a floor path would hash it twice"; return; }

  # VACUITY GUARD: prove the grep can fail on this file at all, or every check
  # above passes on an unreadable path forever.
  if "$TW_GREP" -q 'TRIPWIRE_ALWAYS_WATCH_THIS_TOKEN_MUST_NOT_EXIST' "$fw"; then
    log_fail "TEST-015: the fixture framework matched an impossible token — the reads above prove nothing"
    return
  fi
  log_pass "TEST-015 the always-watch floor is declared ($floor_n paths), seeds the watch set, and seeds the dedup set — the D7 fix is asserted, not just present"
}

# ---------------------------------------------------------------------------
# TEST-016 (fu-tripwire-fail-hides-suite-log-tail) — a suite that fails on its
# OWN exit code AND dirties the shipping repository must get BOTH diagnostics:
# the TRIPWIRE VIOLATION block (which names the offending suite and the paths
# it touched) AND the generic failure-lines-plus-log-tail dump that makes a CI
# log diagnosable. Before the fix, suite_report's outcome switch routed a dirty
# suite straight to the `tripwire)` case regardless of its own exit code, and
# that case never ran the "failure lines (whole log)" / "tail (last 30 lines)"
# block the `*` (plain failure) case runs — so a suite that both crashed AND
# dirtied the tree left a reader with the tripwire report and no idea WHY the
# suite itself exited non-zero.
# ---------------------------------------------------------------------------
test_016_tripwire_failure_still_dumps_the_log_tail() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  write_fixture_suite "$d" t-dirty-and-failing '
printf "dirt\n" >> "$R/tracked.txt"
echo "AAI-DISTINCTIVE-ASSERTION-MARKER: expected 2, got 3"
echo "not ok 1 - the distinctive assertion"
exit 7'
  commit_fixture_repo "$d" || { log_fail "TEST-016 fixture repo init failed"; return; }

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?
  [[ "$rc" -eq 1 ]] || { log_info "TEST-016: framework exit=$rc (want 1)"; ok=0; }

  # Outcome is still reported as the tripwire violation (D1: a suite that
  # changed the shipping repository fails and names itself, whatever its own
  # exit code said) — this half is NOT the regression under test, it is the
  # pre-existing, correct behaviour this fix must not disturb.
  grep -qE 'aai-t-dirty-and-failing .*FAIL.*\[TRIPWIRE\]' <<<"$out" \
    || { log_info "TEST-016: the double-failing suite was not marked FAIL [TRIPWIRE]: $out"; ok=0; }
  grep -qF "AAI-TRIPWIRE FAIL: test suite 'aai-t-dirty-and-failing'" <<<"$out" \
    || { log_info "TEST-016: the tripwire violation block is missing: $out"; ok=0; }

  # THE BUG: the suite's own failure evidence must ALSO be present. Before the
  # fix these three greps fail — the tripwire branch returned before reaching
  # the generic diagnostic dump, so a reader gets the tripwire report and no
  # reason at all for the suite's own exit code.
  grep -qF -e '--- failure lines (whole log) ---' <<<"$out" \
    || { log_info "TEST-016: the failure-lines-whole-log header is missing for a suite that also tripped the tripwire: $out"; ok=0; }
  grep -qF -e 'AAI-DISTINCTIVE-ASSERTION-MARKER' <<<"$out" \
    || { log_info "TEST-016: the suite's own distinctive failure line never surfaced: $out"; ok=0; }
  grep -qF -e '--- tail (last 30 lines) ---' <<<"$out" \
    || { log_info "TEST-016: the log-tail dump is missing for a suite that also tripped the tripwire: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-016 a suite that fails on its own exit code AND trips the tripwire gets both the tripwire violation block and the failure-lines-plus-tail dump" \
    || log_fail "TEST-016 tripwire failure still dumps the log tail"
}

test_014_shipped_ratchet_length_is_ratcheted() {
  local d="" base_count="" base_rc=0 ctl_count="" ctl_rc=0 shipped_count="" shipped_rc=0

  # Vacuity guard, positive half: prove the counter can SEE entries before any
  # zero it reports is treated as evidence. A counter that always returns 0
  # would otherwise make this arm green forever. The assertion is on the DELTA,
  # not on an absolute 2 — the day the declared maximum is legitimately raised,
  # a control pinned to an empty shipped table would fail for the wrong reason
  # and read as a broken counter (measured, first run).
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  base_count="$(count_ratchet_entries "$d/tests/skills/test-framework.sh")"
  base_rc=$?
  if [[ $base_rc -ne 0 ]]; then
    log_fail "TEST-014 UNCOVERED — the counter could not read the byte copy's table before seeding (exit $base_rc), so its positive control cannot be built"
    return
  fi
  inject_ratchet_entries "$d/tests/skills/test-framework.sh" \
    "aai-ctl-one|fu-ctl-one|docs/INDEX.md" \
    "aai-ctl-two|fu-ctl-two|docs/ai/overview.html" \
    || { log_fail "TEST-014 could not seed the counter's positive control"; return; }
  ctl_count="$(count_ratchet_entries "$d/tests/skills/test-framework.sh")"
  ctl_rc=$?
  if [[ $ctl_rc -ne 0 || "$ctl_count" -ne $((base_count + 2)) ]]; then
    log_fail "TEST-014 UNCOVERED — the entry counter read '$ctl_count' (exit $ctl_rc) from a table that held $base_count entr(ies) before 2 were seeded into it, so any count it reports for the shipped table would prove nothing"
    return
  fi

  # Vacuity guard, negative half: prove the UNCOVERED path is reachable. A file
  # with the anchor removed must be REFUSED, never counted as zero.
  local noanchor="$d/tests/skills/framework-noanchor.tmp" na_count="" na_rc=0
  grep -v '^TRIPWIRE_KNOWN_OFFENDERS=($' "$d/tests/skills/test-framework.sh" > "$noanchor" \
    || { log_fail "TEST-014 could not build the anchorless control"; return; }
  na_count="$(count_ratchet_entries "$noanchor")"
  na_rc=$?
  if [[ $na_rc -eq 0 ]]; then
    log_fail "TEST-014 UNCOVERED — the entry counter returned success with '$na_count' for a file that has no TRIPWIRE_KNOWN_OFFENDERS anchor; an unmeasurable table would be reported as a clean one"
    return
  fi

  # The ratchet itself, against the SHIPPED framework.
  shipped_count="$(count_ratchet_entries "$FRAMEWORK")"
  shipped_rc=$?
  if [[ $shipped_rc -ne 0 ]]; then
    log_fail "TEST-014 UNCOVERED — the TRIPWIRE_KNOWN_OFFENDERS table in $FRAMEWORK could not be measured (count_ratchet_entries exit $shipped_rc: 2 means no anchor, 3 means no closing paren); the ratchet is not being enforced"
    return
  fi
  if [[ "$shipped_count" -gt "$TRIPWIRE_RATCHET_MAX_ENTRIES" ]]; then
    log_info "TEST-014: entries over the line:"
    awk '
      /^TRIPWIRE_KNOWN_OFFENDERS=\(/ { inside = 1; next }
      inside && /^\)[[:space:]]*$/    { exit }
      inside                          { print "    " $0 }
    ' "$FRAMEWORK"
    log_fail "TEST-014 the known-offender ratchet went the WRONG WAY: $shipped_count entr(ies) in the shipped table, declared maximum $TRIPWIRE_RATCHET_MAX_ENTRIES. An exemption is added by raising TRIPWIRE_RATCHET_MAX_ENTRIES in this file, in the same diff as the entry, with a registry item id in the entry — never by deleting this arm."
    return
  fi

  log_pass "TEST-014 the shipped known-offender table holds $shipped_count entr(ies), at or under the declared maximum of $TRIPWIRE_RATCHET_MAX_ENTRIES, measured by a counter proved able to see 2 seeded entries and to refuse an anchorless file"
}

# ---------------------------------------------------------------------------
# TEST-436 (Spec-AC-20, spec-test-framework-sweep) — two related fixes to the
# same ratchet-accounting code:
#
# (a) fu-tripwire-allowed-ignores-pre-dirty: the path-subset test only sees
#     paths that MOVED between a suite's own before/after snapshot, so a
#     path already dirty when a suite STARTS is invisible to it. An
#     allowlisted suite writing only its own listed path used to read
#     ALLOWED even while an EARLIER, unlisted suite's write sat there
#     untouched and unmentioned. `a-earlier` runs first (alphabetical suite
#     discovery), dirties a path nobody's entry names, and is not itself
#     allowlisted — the run already fails on that suite alone (D8's own
#     framing: this degrades a red run's offender list, it does not turn a
#     green run red). `a-listed` runs after it, allowlisted, and writes only
#     its own single listed path.
# (b) fu-tripwire-degrade-not-on-suite-line: under the no-hasher degrade
#     (AAI_TRIPWIRE_HASHER pointed at a command that does not exist) a
#     SECOND write to an already-dirty ratchet path is invisible to a
#     class-only comparison, so the writing suite's own progress line used
#     to be a bare PASS and its metrics.jsonl record read
#     tripwire_attested:true with nothing to tell a reader the hasher could
#     not have contradicted it. The unmutated control (hasher present) shows
#     the SAME fixture shape genuinely FAILS instead — the content hash
#     catches the second write outright — which is how the two are told
#     apart.
# ---------------------------------------------------------------------------
test_018_tripwire_allowed_accounts_for_pre_dirty_and_degrade_is_on_the_suite_line() {
  local ok=1

  # (a) pre-dirty accounting.
  local da outa rca=0
  da="$(new_fixture)" || return
  build_framework_repo "$da"
  mkdir -p "$da/docs/ai"
  printf 'index\n' > "$da/docs/INDEX.md"
  inject_ratchet_entries "$da/tests/skills/test-framework.sh" \
    "aai-a-listed|fu-fixture-pre-dirty-listed|docs/INDEX.md" \
    || { log_fail "TEST-436(a) could not seed the ratchet entry"; return; }
  write_fixture_suite "$da" a-earlier '
printf "stray\n" > "$R/pre-existing-stray.txt"
exit 0'
  write_fixture_suite "$da" a-listed '
printf "my own path\n" >> "$R/docs/INDEX.md"
exit 0'
  commit_fixture_repo "$da" || { log_fail "TEST-436(a) fixture repo init failed"; return; }

  outa="$(bash "$da/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rca=$?
  grep -qE 'a-listed +FAIL.*\[TRIPWIRE\]' <<<"$outa" \
    || { log_info "TEST-436(a): the allowlisted suite still read ALLOWED while an earlier suite's unlisted, already-dirty write sat untouched: $outa"; ok=0; }
  grep -qF 'pre-existing-stray.txt' <<<"$outa" \
    || { log_info "TEST-436(a): the failure did not name the pre-dirty out-of-entry path: $outa"; ok=0; }
  grep -qE 'a-listed .*ALLOWED' <<<"$outa" \
    && { log_info "TEST-436(a): the run still printed an ALLOWED verdict for a-listed: $outa"; ok=0; }

  # (b) hasher-degrade reporting, WITHOUT a hasher: the second write to an
  # already-dirty ratchet path is masked, and the masked suite's own PASS
  # line and metrics record must both say so.
  local db outb rcb=0
  db="$(new_fixture)" || return
  build_framework_repo "$db"
  mkdir -p "$db/docs/ai"
  printf 'index\n' > "$db/docs/INDEX.md"
  write_fixture_suite "$db" b-first '
printf "first write\n" >> "$R/docs/INDEX.md"
exit 0'
  write_fixture_suite "$db" b-second '
printf "second write, masked without a hasher\n" >> "$R/docs/INDEX.md"
exit 0'
  commit_fixture_repo "$db" || { log_fail "TEST-436(b) fixture repo init failed"; return; }

  outb="$(AAI_TRIPWIRE_HASHER='aai-no-such-hasher-436' bash "$db/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rcb=$?
  grep -qE 'b-second .*PASS.*DEGRADED — no content hasher' <<<"$outb" \
    || { log_info "TEST-436(b): the masked suite's own PASS line did not carry the hasher-degrade note: $outb"; ok=0; }
  local metricsb
  metricsb="$(find "$db/tests/skills/results" -name metrics.jsonl 2>/dev/null | qhead -n1)"
  [[ -n "$metricsb" ]] || { log_info "TEST-436(b): no metrics.jsonl produced"; ok=0; }
  if [[ -n "$metricsb" ]]; then
    grep -qF '"skill":"aai-b-second"' "$metricsb" 2>/dev/null && grep -qF '"tripwire_hasher_degraded":true' <<<"$(grep 'aai-b-second' "$metricsb")" \
      || { log_info "TEST-436(b): aai-b-second's metrics.jsonl record does not carry tripwire_hasher_degraded:true: $(grep 'aai-b-second' "$metricsb" 2>/dev/null)"; ok=0; }
  fi

  # Unmutated control: WITH a real hasher, the same fixture shape genuinely
  # FAILS (the content hash catches the second write) instead of passing
  # degraded — proving the degrade note above is not printed unconditionally.
  local dc outc rcc=0
  dc="$(new_fixture)" || return
  build_framework_repo "$dc"
  mkdir -p "$dc/docs/ai"
  printf 'index\n' > "$dc/docs/INDEX.md"
  write_fixture_suite "$dc" c-first '
printf "first write\n" >> "$R/docs/INDEX.md"
exit 0'
  write_fixture_suite "$dc" c-second '
printf "second write, caught by the real hasher\n" >> "$R/docs/INDEX.md"
exit 0'
  commit_fixture_repo "$dc" || { log_fail "TEST-436(control) fixture repo init failed"; return; }
  outc="$(bash "$dc/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rcc=$?
  grep -qE 'c-second .*FAIL.*\[TRIPWIRE\]' <<<"$outc" \
    || { log_info "TEST-436(control): with a real hasher available, a second write to an already-dirty ratchet path did not fail the run — the arm is not measuring what it claims: $outc"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-436 an ALLOWED verdict accounts for a path already dirty before the suite ran, and a hasher degrade that masks a write is named on the masked suite's own line and in its telemetry record (with a real hasher, the same shape genuinely fails instead)" \
    || log_fail "TEST-436 tripwire ALLOWED accounts for pre-dirty paths, and degrade is on the suite's own line"
}

# ---------------------------------------------------------------------------
# TEST-437 (Spec-AC-20, spec-test-framework-sweep) —
# fu-tripwire-fixture-dirs-leak: every `new_fixture` call site in THIS suite
# is `d="$(new_fixture)"`, a command substitution running in a SUBSHELL, so
# the old plain-array `WORKDIRS+=(...)` append was invisible to the parent
# and the EXIT trap drained an empty list — measured 13 fixture directories
# left behind after a full run. `new_fixture` now registers through a FILE
# (`register_workdir`), the identical fix already shipped for
# tests/skills/test-aai-suite-isolation.sh's own WORKDIR_REGISTRY.
#
# This used to run THIS ENTIRE SUITE a second time (about 80 s) to see whether
# a full run leaves anything behind. It now proves the same claim in-process
# (nested-suite-reruns-duplicate-sweep-time D5): it runs LAST in main, makes
# one fixture through the exact defect shape (a command substitution, i.e. a
# subshell) as a positive control, drains the registry with the very function
# the EXIT trap calls, and requires that nothing the registry named survives.
# A broken register_workdir leaves the registry without that entry and fails
# the positive control; a broken drain leaves directories behind and fails the
# survivor check.
# ---------------------------------------------------------------------------
test_019_full_run_leaves_no_temp_directory_behind() {
  local d held entry survivors=""
  d="$(new_fixture)" || return
  [[ -d "$d" ]] || { log_fail "TEST-437 (plan row TEST-010) positive control: the fixture made through a command substitution does not exist: $d"; return; }
  held="$(wc -l < "$WORKDIR_REGISTRY" | tr -d ' ')"
  if [[ "${held:-0}" -lt 1 ]] || ! grep -qxF -e "$d" "$WORKDIR_REGISTRY"; then
    log_fail "TEST-437 (plan row TEST-010) positive control: the registry holds ${held:-0} entries and does not name the fixture made through a command substitution ($d)"
    return
  fi
  drain_workdirs
  while IFS= read -r entry; do
    [[ -n "$entry" && -e "$entry" ]] && survivors="$survivors $entry"
  done < "$WORKDIR_REGISTRY"
  if [[ -n "$survivors" ]]; then
    log_info "TEST-437: directories named by the registry survived drain_workdirs:$survivors"
    log_fail "TEST-437 (plan row TEST-010) a full run of the tripwire suite leaves no temporary directory behind"
    return
  fi
  # The drain only matters if the EXIT trap still reaches it, and the registry
  # file must not outlive the run: assert the trap names cleanup, then run
  # cleanup itself (in a subshell) and require the registry to be gone.
  local trap_def
  trap_def="$(trap -p EXIT)"
  if [[ "$trap_def" != *cleanup* ]]; then
    log_fail "TEST-437 (plan row TEST-010) the EXIT trap no longer invokes cleanup (trap -p EXIT: ${trap_def:-<none>})"
    return
  fi
  declare -F cleanup >/dev/null && [[ "$(declare -f cleanup)" == *drain_workdirs* ]] \
    || { log_fail "TEST-437 (plan row TEST-010) cleanup, the EXIT trap handler, does not call drain_workdirs"; return; }
  ( cleanup ) || { log_fail "TEST-437 (plan row TEST-010) cleanup failed after the drain"; return; }
  if [[ -e "$WORKDIR_REGISTRY" ]]; then
    log_fail "TEST-437 (plan row TEST-010) the registry file survived cleanup: $WORKDIR_REGISTRY"
    return
  fi
  : > "$WORKDIR_REGISTRY"  # keep the real EXIT trap's drain readable
  log_pass "TEST-437 every one of the $held directories the registry names (including one made through a command substitution) is gone after drain_workdirs, the function the EXIT trap runs"
}

# ---------------------------------------------------------------------------
# TEST-6530 (spec-tripwire-rc-and-test008-base Spec-AC-01) — the measured case
# behind fu-tripwire-fail-with-rc0. The real framework under the real wrapper
# dirties nothing but its OWN end-of-run append to a TRACKED
# docs/ai/tests/test-runs.jsonl (SPEC-0137 fact 3). The wrapper is report-only
# there (SPEC-0137 D2), so it exits 0 — and before this scope it still printed
# `AAI-TRIPWIRE FAIL:`, a marker that elsewhere means exit 1. It must say
# WARNING, name the ledger, and print no FAIL line. aai-run-tests.ps1 has no
# tripwire of its own (it delegates here), pinned so a future PowerShell-side
# report has to choose its marker deliberately.
# ---------------------------------------------------------------------------
test_6530_framework_ledger_append_is_a_warning_not_a_fail() {
  local d out rc=0 ok=1 ps1_count
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  cp "$WRAPPER" "$d/.aai/scripts/aai-run-tests.sh"
  # Track the run ledger exactly as the real repository does.
  printf 'tests/skills/results/\n' > "$d/.gitignore"
  : > "$d/docs/ai/tests/test-runs.jsonl"
  write_fixture_suite "$d" t-clean6530 'echo "clean fixture: writes nothing"; exit 0'
  commit_fixture_repo "$d" || { log_fail "TEST-6530 fixture repo init failed"; return; }

  out="$(AAI_FRICTION_CAPTURE=0 bash "$d/.aai/scripts/aai-run-tests.sh" bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-6530: exit=$rc (want 0 — a clean suite and a report-only wrapper): $out"; ok=0; }
  if [[ -z "$(git -C "$d" status --porcelain=v1 -- docs/ai/tests/test-runs.jsonl 2>/dev/null)" ]]; then
    log_info "TEST-6530: the framework did not dirty the tracked run ledger, so this arm proves nothing: $out"; ok=0
  fi
  grep -qF 'AAI-TRIPWIRE WARNING: the wrapped command' <<<"$out" \
    || { log_info "TEST-6530: the report-only block is not a WARNING: $out"; ok=0; }
  grep -qF 'docs/ai/tests/test-runs.jsonl' <<<"$out" \
    || { log_info "TEST-6530: the report does not name the run ledger: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE FAIL' <<<"$out" \
    && { log_info "TEST-6530: a run that exits 0 printed an AAI-TRIPWIRE FAIL line: $out"; ok=0; }

  ps1_count="$(/usr/bin/grep -c 'AAI-TRIPWIRE' "$PROJECT_ROOT/.aai/scripts/aai-run-tests.ps1" 2>/dev/null || true)"
  [[ "$ps1_count" == 0 ]] \
    || { log_info "TEST-6530: aai-run-tests.ps1 carries $ps1_count AAI-TRIPWIRE occurrence(s) — a PowerShell-side tripwire must pick its marker under the same FAIL-means-non-zero rule"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-6530 the framework's own run-ledger append under the wrapper is a WARNING at exit 0, never a FAIL" \
    || log_fail "TEST-6530 framework ledger append is a warning, not a fail"
}

# ---------------------------------------------------------------------------
# TEST-6531 (spec-tripwire-rc-and-test008-base Spec-AC-02) — the ONE wrapper
# path the tripwire makes non-zero is an ad-hoc command under
# AAI_SHIPPING_WRITE_FATAL=1 (SPEC-0159 D5, exit 12). That path, and only that
# path, says FAIL. With the flag unset the same command is a WARNING at exit 0.
# ---------------------------------------------------------------------------
test_6531_adhoc_fatal_is_the_only_wrapper_fail() {
  local d out rc=0 ok=1 n
  d="$(new_fixture)" || return
  mkdir -p "$d/.aai/scripts/lib"
  cp "$WRAPPER" "$d/.aai/scripts/aai-run-tests.sh"
  cp "$TRIPWIRE_LIB" "$d/.aai/scripts/lib/repo-tripwire.sh"
  printf 'baseline\n' > "$d/tracked.txt"
  commit_fixture_repo "$d" || { log_fail "TEST-6531 fixture repo init failed"; return; }

  # (a) flag set: exit 12 and exactly one FAIL line.
  out="$(AAI_SHIPPING_WRITE_FATAL=1 AAI_FRICTION_CAPTURE=0 bash "$d/.aai/scripts/aai-run-tests.sh" sh -c "printf x > '$d/stray-6531a.txt'; exit 0" 2>&1)" || rc=$?
  [[ "$rc" -eq 12 ]] || { log_info "TEST-6531(a): exit=$rc (want 12): $out"; ok=0; }
  n="$(/usr/bin/grep -c '^AAI-TRIPWIRE FAIL: the wrapped command' <<<"$out" || true)"
  [[ "$n" == 1 ]] || { log_info "TEST-6531(a): want exactly one FAIL line on the exit-12 path, got $n: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE WARNING' <<<"$out" \
    && { log_info "TEST-6531(a): the exit-12 path printed a WARNING: $out"; ok=0; }

  # (b) flag unset: exit 0, WARNING, no FAIL.
  rc=0
  out="$(env -u AAI_SHIPPING_WRITE_FATAL AAI_FRICTION_CAPTURE=0 bash "$d/.aai/scripts/aai-run-tests.sh" sh -c "printf x > '$d/stray-6531b.txt'; exit 0" 2>&1)" || rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-6531(b): exit=$rc (want 0): $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE WARNING: the wrapped command' <<<"$out" \
    || { log_info "TEST-6531(b): the report-only ad-hoc block is not a WARNING: $out"; ok=0; }
  grep -qF 'AAI-TRIPWIRE FAIL' <<<"$out" \
    && { log_info "TEST-6531(b): a report-only ad-hoc run at exit 0 printed a FAIL line: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-6531 the wrapper says FAIL only on its exit-12 path, and WARNING at exit 0" \
    || log_fail "TEST-6531 ad-hoc fatal is the only wrapper fail"
}

# ---------------------------------------------------------------------------
# TEST-6535 (spec-tripwire-rc-and-test008-base Spec-AC-06) — the consumer-
# visible change is recorded once. Accepts the rolled `[vYYYY.MM.DD]` form so a
# release cut does not turn this row red.
# ---------------------------------------------------------------------------
test_6535_changelog_entry() {
  local n
  n="$(/usr/bin/grep -cE '^## (\[unreleased\]|\[v?[0-9]{4}\.[0-9]{2}\.[0-9]{2}\]) — fix: a tripwire FAIL line from the test wrapper now always means a non-zero exit$' "$PROJECT_ROOT/CHANGELOG.md" || true)"
  [[ "$n" == 1 ]] && log_pass "TEST-6535 CHANGELOG records the wrapper tripwire marker fix exactly once" \
    || log_fail "TEST-6535 want exactly one CHANGELOG heading for the wrapper tripwire marker fix, got $n"
}

main() {
  echo "=== Test: $TEST_NAME (spec-suites-must-not-touch-the-shipping-repo) ==="
  check_deps
  if [[ $# -ge 1 ]]; then
    declare -F "$1" >/dev/null 2>&1 || { echo "unknown test function: $1" >&2; exit 2; }
    "$1"
    if [[ $FAILED -ne 0 ]]; then echo "=== $TEST_NAME: SELECTED TEST FAILED ($1) ===" >&2; exit 1; fi
    echo "=== $TEST_NAME: SELECTED TEST PASSED ($1) ==="
    exit 0
  fi
  test_001_framework_bites_on_a_dirty_suite
  test_002_framework_bites_on_a_commit
  test_003_skipped_and_crashed_are_not_clean
  test_004_clean_run_is_green_and_costs_one_status_pair
  test_005_results_dir_is_ignored_in_the_real_repo
  test_006_fixed_suites_leave_the_real_tree_untouched
  test_007_wrapper_reports_the_same_violation
  test_008_known_offender_ratchet
  test_009_unavailable_after_snapshot_fails_closed
  test_010_unarmed_run_is_labelled_not_failed
  test_011_ratchet_paths_are_content_watched
  test_012_ratchet_table_collisions_are_named
  test_013_drained_list_exempts_nobody
  test_014_shipped_ratchet_length_is_ratcheted
  test_015_always_watch_floor_is_declared
# TEST-017 (bot review on PR #317, Copilot + Codex independently) — TEST-016
# only covered tw_fail_kind == "dirty" (the tree changed but is still
# readable). The OTHER tripwire-fail kind, "lost" (the suite left the
# repository unreadable — e.g. it deleted its own .git — so the after-
# snapshot cannot even be taken), was excluded from the same diagnostic dump
# by the first cut of the TEST-016 fix, reproducing the exact bug for one
# tripwire outcome instead of closing it for both. $log_file is a fixed path
# the framework writes independently of tripwire state, so it stays readable
# even when the snapshot comparison cannot run.
test_017_tripwire_lost_kind_still_dumps_the_log_tail() {
  local d out rc=0 ok=1
  d="$(new_fixture)" || return
  build_framework_repo "$d"
  write_fixture_suite "$d" t-lost-and-failing '
rm -rf "$R/.git"
echo "AAI-DISTINCTIVE-LOST-MARKER: expected 2, got 3"
echo "not ok 1 - the distinctive assertion"
exit 7'
  commit_fixture_repo "$d" || { log_fail "TEST-017 fixture repo init failed"; return; }

  out="$(bash "$d/tests/skills/test-framework.sh" 2>&1 | strip_ansi)" || rc=$?
  [[ "$rc" -eq 1 ]] || { log_info "TEST-017: framework exit=$rc (want 1)"; ok=0; }

  grep -qF "An unavailable snapshot is not evidence of a clean tree" <<<"$out" \
    || { log_info "TEST-017: the tripwire 'lost' report is missing: $out"; ok=0; }

  # THE BUG: the suite's own failure evidence must ALSO be present for the
  # "lost" kind, exactly as TEST-016 already requires for "dirty".
  grep -qF -e '--- failure lines (whole log) ---' <<<"$out" \
    || { log_info "TEST-017: the failure-lines-whole-log header is missing for a suite whose snapshot was lost: $out"; ok=0; }
  grep -qF -e 'AAI-DISTINCTIVE-LOST-MARKER' <<<"$out" \
    || { log_info "TEST-017: the suite's own distinctive failure line never surfaced: $out"; ok=0; }
  grep -qF -e '--- tail (last 30 lines) ---' <<<"$out" \
    || { log_info "TEST-017: the log-tail dump is missing for a suite whose snapshot was lost: $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-017 a suite whose after-snapshot was lost AND that failed on its own exit code gets both the tripwire report and the failure-lines-plus-tail dump" \
    || log_fail "TEST-017 tripwire lost-kind still dumps the log tail"
}

  test_016_tripwire_failure_still_dumps_the_log_tail
  test_017_tripwire_lost_kind_still_dumps_the_log_tail
  test_018_tripwire_allowed_accounts_for_pre_dirty_and_degrade_is_on_the_suite_line
  test_019_full_run_leaves_no_temp_directory_behind
  test_6530_framework_ledger_append_is_a_warning_not_a_fail
  test_6531_adhoc_fatal_is_the_only_wrapper_fail
  test_6535_changelog_entry
  echo ""
  if [[ $FAILED -eq 0 ]]; then
    echo "All tests passed!"
    exit 0
  fi
  echo "Some tests failed."
  exit 1
}

main "$@"
